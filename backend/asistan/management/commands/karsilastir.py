"""LLM karşılaştırması: aynı 20 senaryoyu birden fazla modele çözdürür, cevapları kodla puanlar.

  python manage.py karsilastir --modeller                      kullanılabilir modelleri listeler
  python manage.py karsilastir gemini:gemini-3.6-flash groq:openai/gpt-oss-120b
  python manage.py karsilastir ... --adet 2                    önce küçük bir deneme
  python manage.py karsilastir --rapor                         sadece raporu yeniden yazar
  python manage.py karsilastir --rapor --klasor ilk_tur        eski turun raporu

Talimat (koc.TALIMAT) değişirse eski ve yeni sonuçlar karışmasın: sonuclar.jsonl'i bir alt klasöre taşı.

Sonuçlar karsilastirma/sonuclar.jsonl dosyasına tek tek yazılır. Kota dolarsa aynı komut
ertesi gün kaldığı yerden devam eder; biten senaryolar tekrar sorulmaz.
"""

import json
import os
import statistics
import time
from pathlib import Path

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError

from asistan import saglayicilar
from asistan.koc import planla
from asistan.saglayicilar import UYUMLU, KotaHatasi, modelleri_listele
from asistan.senaryolar import SENARYOLAR, girdi, puanla

KLASOR = Path(settings.BASE_DIR) / "karsilastirma"
SENARYO = {s["ad"]: s for s in SENARYOLAR}


def istenmeyen(ad: str) -> list[str]:
    """Öğrencinin istemediği için planda olmaması doğru olan dersler; bunlar unutulmuş sayılmaz."""
    b = SENARYO[ad]["beklenen"]
    return [*b.get("ders_yok", []), *b.get("is_yok", ())[:1]]


def anladi_mi(r: dict) -> bool:
    """Cevabı güncel puanlamayla yeniden değerlendirir; kayıtta gereken bilgi yoksa eski puan kalır."""
    s = SENARYO[r["senaryo"]]
    eksik_kayit = "durumlar" not in r and {"durum", "tercih", "sormali"} & set(s["beklenen"])
    if "gunler" not in r or eksik_kayit:
        return r["anladi"]
    return not puanla(s, {"durumlar": [], "tercihler": [], **r})


def bos_mu(r: dict) -> bool:
    """Plan gerekirken plan yok. Koçun soru sorması beklenen senaryoda boş plan doğrudur."""
    return not r.get("gunler") and not SENARYO[r["senaryo"]]["beklenen"].get("sormali")


def ilk_seferde(r: dict) -> bool:
    """İlk cevap kurallara uyuyor, boş değil ve yaklaşan bir işi unutmamış."""
    if "ilk_eksik" in r:
        unutmus = bool(r["ilk_eksik"])
    else:  # eski kayıt: kural hatası yokken düzeltme istendiyse sebep unutulan iştir
        unutmus = r["duzeltme"] > 0 and not istenmeyen(r["senaryo"])
    return r["ilk_hata"] == 0 and not unutmus and not bos_mu(r)


def sonunda_gecerli(r: dict) -> bool:
    return r["atilan"] == 0 and not bos_mu(r)


class Command(BaseCommand):
    help = "Çalışma koçunu farklı LLM'lerle 20 senaryoda dener ve karşılaştırır."

    def add_arguments(self, p):
        p.add_argument("model", nargs="*")
        p.add_argument("--modeller", action="store_true")
        p.add_argument("--rapor", action="store_true")
        p.add_argument("--klasor", default="", help="karsilastirma altındaki alt klasör")
        p.add_argument("--adet", type=int, default=len(SENARYOLAR))
        p.add_argument("--bekle", type=float, help="senaryolar arası bekleme (sn)")

    def handle(self, *a, **o):
        self.klasor = KLASOR / o["klasor"]
        self.sonuc = self.klasor / "sonuclar.jsonl"
        saglayicilar.ZAMAN_ASIMI = 120  # yavaş model elenmesin, süresi ölçülsün
        if o["modeller"]:
            for s in ["gemini", *UYUMLU]:
                if s != "gemini" and not os.getenv(UYUMLU[s][1]):
                    continue
                self.stdout.write(f"\n{s}:")
                for m in modelleri_listele(s):
                    self.stdout.write(f"  {s}:{m}")
            return
        if not o["rapor"]:
            if not o["model"]:
                raise CommandError("En az bir model ver, ör. gemini:gemini-3.6-flash")
            for m in o["model"]:
                self._kos(m, SENARYOLAR[:o["adet"]], o["bekle"])
        self._rapor()

    def _oku(self) -> list[dict]:
        if not self.sonuc.exists():
            return []
        return [json.loads(s) for s in self.sonuc.read_text(encoding="utf-8").splitlines() if s.strip()]

    def _kos(self, model: str, senaryolar: list[dict], bekle: float | None):
        self.klasor.mkdir(parents=True, exist_ok=True)
        if bekle is None:
            bekle = 7 if model.startswith("gemini:") else 40  # Groq: dakikada 8.000 token
        ust_uste = 0
        for tur in range(3):  # sunucu hatası yüzünden atlananlar sonraki turda yeniden denenir
            bitmis = {r["senaryo"] for r in self._oku() if r["model"] == model}
            kalan = [s for s in senaryolar if s["ad"] not in bitmis]
            if not kalan:
                break
            self.stdout.write(f"\n=== {model}: {len(kalan)} senaryo kaldı ===")
            for s in kalan:
                try:
                    r = self._tek(model, s)
                except KotaHatasi as hata:
                    if hata.cok_buyuk:
                        self.stdout.write("   İstek bu modelin ücretsiz dakikalık sınırından büyük. Beklemek ya da "
                                          "tekrar çalıştırmak çözmez, model atlandı.")
                        return
                    self.stdout.write(f"   Kota doldu: {str(hata)[:260]}\n   Aynı komutu sonra tekrar çalıştır, "
                                      "kaldığı yerden devam eder.")
                    return
                if r.get("baglanti"):
                    # Sunucu ya da ağ sorunu modelin hatası sayılmaz; kaydedilmez.
                    self.stdout.write(f"   !  {s['ad']:16} sunucu/bağlantı: {r['baglanti'][:110]}")
                    ust_uste += 1
                    if ust_uste == 5:
                        self.stdout.write("   Üst üste 5 hata, bu model şimdilik atlandı.")
                        return
                    time.sleep(20)
                    continue
                ust_uste = 0
                with self.sonuc.open("a", encoding="utf-8") as f:
                    f.write(json.dumps(r, ensure_ascii=False) + "\n")
                isaret = "✓" if r["anladi"] else "✗"
                self.stdout.write(f"   {isaret}  {s['ad']:16} {r['sure']:5.1f} sn  ilk hata: {r['ilk_hata']}  "
                                  f"düzeltme: {r['duzeltme']}  {'; '.join(r['sorunlar'])[:90]}")
                time.sleep(bekle)

    def _bekleyen_sor(self, *a, **k):
        """Dakikalık sınır dolunca bekler. Bekleme süresi modelin süresine eklenmez."""
        for deneme in range(6):
            try:
                return saglayicilar.json_sor(*a, **k)
            except KotaHatasi as hata:
                if deneme == 5 or (hata.cok_buyuk and deneme) or (hata.bekle or 0) > 120:
                    raise
                sure = max((hata.bekle or 0) + 2, 15 * (deneme + 1))
                self.stdout.write(f"   …  dakikalık sınır, {sure:.0f} sn bekleniyor")
                time.sleep(sure)

    def _tek(self, model: str, s: dict) -> dict:
        try:
            p = planla(model, **girdi(s), sor=self._bekleyen_sor)
        except KotaHatasi:
            raise
        except Exception as hata:  # noqa: BLE001
            if "okunabilir bir plan" not in str(hata):
                return {"baglanti": str(hata)}
            return {"model": model, "senaryo": s["ad"], "anladi": False, "sorunlar": ["geçersiz JSON"],
                    "ilk_hata": 1, "duzeltme": 2, "atilan": 0, "sure": 0, "token": {"giris": 0, "cikis": 0}}
        k, sorunlar = p["kontrol"], puanla(s, p)
        return {"model": model, "senaryo": s["ad"], "anladi": not sorunlar, "sorunlar": sorunlar,
                "ilk_hata": len(k["ilk_hatalar"]), "ilk_hatalar": k["ilk_hatalar"], "duzeltme": k["duzeltme"],
                "ilk_eksik": [d for d in k["ilk_eksik_dersler"] if d not in istenmeyen(s["ad"])],
                "durumlar": p["durumlar"], "tercihler": p["tercihler"],
                "atilan": k["atilan"], "sure": p["sure"], "token": p["token"], "cevap": p["cevap"], "gunler": p["gunler"]}

    def _rapor(self):
        gruplar: dict[str, list[dict]] = {}
        for r in self._oku():
            gruplar.setdefault(r["model"], []).append(r)
        if not gruplar:
            self.stdout.write("Henüz sonuç yok.")
            return
        satirlar = ["| Model | Scenarios | Understood the student | Valid plan, 1st try | Valid plan, after self-fix | Median time | Tokens / plan |",
                    "|---|---|---|---|---|---|---|"]
        for m, rs in sorted(gruplar.items(), key=lambda x: (-len(x[1]), -sum(map(anladi_mi, x[1])))):
            n = len(rs)
            ad = m if n == len(SENARYOLAR) else f"{m} (incomplete, not ranked)"
            sureler = [r["sure"] for r in rs if r["sure"]]
            satirlar.append("| {} | {} | {} | {} | {} | {} s | {} |".format(
                ad, n, f"{sum(map(anladi_mi, rs))}/{n}", f"{sum(map(ilk_seferde, rs))}/{n}",
                f"{sum(map(sonunda_gecerli, rs))}/{n}",
                f"{statistics.median(sureler):.1f}" if sureler else "-",
                round(sum(r["token"]["giris"] + r["token"]["cikis"] for r in rs) / n)))
        metin = "\n".join(satirlar)
        (self.klasor / "rapor.md").write_text("# LLM comparison: study coach\n\n" + metin + "\n", encoding="utf-8")
        self.stdout.write("\n" + metin + f"\n\nRapor: {self.klasor / 'rapor.md'}")
