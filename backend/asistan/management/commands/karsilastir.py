"""LLM karşılaştırması: aynı 20 senaryoyu birden fazla modele çözdürür, cevapları kodla puanlar.

  python manage.py karsilastir --modeller                      kullanılabilir modelleri listeler
  python manage.py karsilastir gemini:gemini-3.6-flash groq:openai/gpt-oss-120b
  python manage.py karsilastir ... --adet 2                    önce küçük bir deneme
  python manage.py karsilastir --rapor                         sadece raporu yeniden yazar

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
SONUC = KLASOR / "sonuclar.jsonl"


class Command(BaseCommand):
    help = "Çalışma koçunu farklı LLM'lerle 20 senaryoda dener ve karşılaştırır."

    def add_arguments(self, p):
        p.add_argument("model", nargs="*")
        p.add_argument("--modeller", action="store_true")
        p.add_argument("--rapor", action="store_true")
        p.add_argument("--adet", type=int, default=len(SENARYOLAR))
        p.add_argument("--bekle", type=float, default=7, help="istekler arası bekleme (sn)")

    def handle(self, *a, **o):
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
        if not SONUC.exists():
            return []
        return [json.loads(s) for s in SONUC.read_text(encoding="utf-8").splitlines() if s.strip()]

    def _kos(self, model: str, senaryolar: list[dict], bekle: float):
        bitmis = {r["senaryo"] for r in self._oku() if r["model"] == model}
        self.stdout.write(f"\n=== {model} ({len(bitmis)} senaryo zaten bitmiş) ===")
        KLASOR.mkdir(exist_ok=True)
        ust_uste = 0
        for s in senaryolar:
            if s["ad"] in bitmis:
                continue
            r = self._tek(model, s)
            if r is None:
                self.stdout.write("   Kota doldu. Aynı komutu sonra tekrar çalıştır, kaldığı yerden devam eder.")
                return
            if r.get("baglanti"):
                # Sunucu ya da ağ sorunu modelin hatası sayılmaz; kaydedilmez, sonra yeniden denenir.
                self.stdout.write(f"   !  {s['ad']:16} bağlantı/sunucu: {r['baglanti']}")
                ust_uste += 1
                if ust_uste == 3:
                    self.stdout.write("   Üst üste 3 hata, bu model atlandı.")
                    return
                continue
            ust_uste = 0
            with SONUC.open("a", encoding="utf-8") as f:
                f.write(json.dumps(r, ensure_ascii=False) + "\n")
            isaret = "✓" if r["anladi"] else "✗"
            self.stdout.write(f"   {isaret}  {s['ad']:16} {r['sure']:5.1f} sn  ilk hata: {r['ilk_hata']}  "
                              f"düzeltme: {r['duzeltme']}  {'; '.join(r['sorunlar'])[:90]}")
            time.sleep(bekle)

    def _tek(self, model: str, s: dict) -> dict | None:
        for deneme in range(4):
            try:
                p = planla(model, **girdi(s))
            except KotaHatasi as hata:
                if (hata.bekle and hata.bekle > 120) or deneme == 3:
                    return None
                sure = (hata.bekle or 30) + 2
                self.stdout.write(f"   …  dakikalık sınır, {sure:.0f} sn bekleniyor")
                time.sleep(sure)
                continue
            except RuntimeError as hata:
                if "okunabilir bir plan" not in str(hata):
                    return {"baglanti": str(hata)[:160]}
                return {"model": model, "senaryo": s["ad"], "anladi": False, "sorunlar": ["geçersiz JSON"],
                        "ilk_hata": 1, "duzeltme": 2, "atilan": 0, "sure": 0, "token": {"giris": 0, "cikis": 0}}
            except Exception as hata:  # noqa: BLE001
                if deneme < 1:
                    time.sleep(10)
                    continue
                return {"baglanti": str(hata)[:160]}
            k, sorunlar = p["kontrol"], puanla(s, p)
            return {"model": model, "senaryo": s["ad"], "anladi": not sorunlar, "sorunlar": sorunlar,
                    "ilk_hata": len(k["ilk_hatalar"]), "ilk_hatalar": k["ilk_hatalar"], "duzeltme": k["duzeltme"],
                    "atilan": k["atilan"], "sure": p["sure"], "token": p["token"], "cevap": p["cevap"], "gunler": p["gunler"]}
        return None

    def _rapor(self):
        gruplar: dict[str, list[dict]] = {}
        for r in self._oku():
            gruplar.setdefault(r["model"], []).append(r)
        if not gruplar:
            self.stdout.write("Henüz sonuç yok.")
            return
        satirlar = ["| Model | Scenarios | Understood the student | Valid plan, 1st try | Valid plan, after self-fix | Median time | Tokens / plan |",
                    "|---|---|---|---|---|---|---|"]
        for m, rs in sorted(gruplar.items(), key=lambda x: -sum(r["anladi"] for r in x[1]) / len(x[1])):
            n = len(rs)
            sureler = [r["sure"] for r in rs if r["sure"]]
            satirlar.append("| {} | {} | {} | {} | {} | {} s | {} |".format(
                m, n, f"{sum(r['anladi'] for r in rs)}/{n}", f"{sum(r['ilk_hata'] == 0 for r in rs)}/{n}",
                f"{sum(r['atilan'] == 0 and r['sorunlar'] != ['geçersiz JSON'] for r in rs)}/{n}",
                f"{statistics.median(sureler):.1f}" if sureler else "-",
                round(sum(r["token"]["giris"] + r["token"]["cikis"] for r in rs) / n)))
        metin = "\n".join(satirlar)
        KLASOR.mkdir(exist_ok=True)
        (KLASOR / "rapor.md").write_text("# LLM comparison: study coach\n\n" + metin + "\n", encoding="utf-8")
        self.stdout.write("\n" + metin + f"\n\nRapor: {KLASOR / 'rapor.md'}")
