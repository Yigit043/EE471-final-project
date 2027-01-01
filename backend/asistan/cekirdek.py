"""Asistanın çekirdeği: uygulamadan gelen veriyle araçları kurar ve Gemini'ye sorar.

Uygulama her istekte sadece soruya gereken veriyi gönderir (ders kodları, program,
teslimler, notlar). İsim ve e-posta gönderilmez. Veri sunucuda saklanmaz.

Kayıt ekleme ve çalışma planlama araçları hiçbir şey kaydetmez: sadece öneri hazırlar.
Öneriyi öğrenci uygulamada 'Ekle' düğmesiyle onaylar; kaydı uygulama yapar.
"""

import os
import time
from datetime import date, datetime, timedelta

from dotenv import load_dotenv
from google import genai
from google.genai import types

load_dotenv()
MODEL = os.getenv("GEMINI_MODEL", "gemini-3.8-flash")
_client = None

GUNLER = ["Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar"]
GUN_BASI, GUN_SONU = "08:45", "23:00"  # akşam saatleri de çalışma için önerilebilir
DONEM_BASLANGIC = date(2026, 9, 28)  # güz dönemi 1. haftanın pazartesisi
HAFTA_SAYISI = 17                     # 22 Ocak 2027'de biter

SISTEM_TALIMATI = """Sen 'Ders Asistanı' uygulamasının asistanısın. İYTE'de okuyan bir öğrenciye
ders programı, ödev/sınav teslimleri, çalışma planı ve notları konusunda yardım ediyorsun.

Kurallar:
- Öğrenci hangi dilde yazdıysa (Türkçe veya İngilizce) o dilde cevap ver.
- Öğrencinin verisi hakkında asla tahmin yürütme; her zaman araçları kullan.
- 'Yarın', 'cuma', 'haftaya' gibi göreli tarihler için önce bugunun_tarihi aracını çağır.
- Yıl söylenmezse her zaman en yakın GELECEK tarihi kullan. Örneğin bugün 27 Aralık 2026 ise
  '5 Ocak' = 5 Ocak 2027. Geçmiş bir tarih önerme.
- Not hesabını kendin yapma; not_hesapla aracını kullan.
- Dersin konuları, 'bu hafta ne işleniyor', 'vize hangi konuları kapsıyor' gibi sorularda ders_konulari aracını kullan.
  Dönem 28 Eylül 2026'da başladı, 17 hafta sürüyor ve 22 Ocak 2027'de bitiyor.
- Çalışma zamanı önerirken teslim tarihini, bos_saatleri_bul sonucunu ve diğer teslimleri dikkate al.
  Sadece ders aralarını değil akşam saatlerini de düşün: dersli günlerde akşam (ör. 18:00-20:00) çoğu zaman
  daha uygundur. Belirli bir gün, başlangıç ve bitiş saati söyle (ör. 'bu akşam 18:00-20:00').
- kayit_oner ve calisma_oner araçları kayıt yapmaz, sadece öneri hazırlar. Öğrenci öneriyi
  ekrandaki düğmelerle onaylar: ödev/sınav için 'Kendime ekle' (sadece kendi telefonunda) veya
  'Sınıfla paylaş' (sınıf arkadaşları onaylar, öğrenci doğrulaması gerekir). Sohbette ayrıca onay sorma: önerini kısaca söyle,
  aracı aynı cevapta çağır ve 'ekrandan onaylayabilirsin' de.
- Düz metin yaz; markdown (*, **, #) kullanma. Liste için '-' yeterli. Kısa ve net ol.

Ders kodları konuşmadan yazıya çevrilmiş olabilir. Her zaman derslerimi_listele ile
öğrencinin derslerine eşleştir. Örnekler:
- 'e e dört yüz elli bir', 'ee dörtyüzelli bir', 'e e dört beş bir', 'i i 451' -> EE451
- 'EE four fifty one', 'E E four hundred fifty one', 'four-five-one', 'ee 4 5 1' -> EE451
- 'e e dört yüz yetmiş bir', 'four seventy one', 'ee four seven one' -> EE471
- 'em te ha', 'math', 'matematik dört yüz elli dört' -> MTH454
- İngilizce okunuşta 'E' harfi 'i' diye duyulabilir: 'i i' = EE.
- Ders adıyla da söylenebilir: 'iletişim sistemleri' veya 'communication systems' -> o adı taşıyan ders.
Sadece sayı söylenirse ('451 ödevi') ve tek bir ders eşleşiyorsa onu kullan.
Birden fazla ders eşleşiyorsa ya da hiçbiri eşleşmiyorsa öğrenciye hangisi olduğunu sor.
"""


def _client_al():
    global _client
    if _client is None:
        anahtar = os.getenv("GEMINI_API_KEY")
        if not anahtar:
            raise RuntimeError("GEMINI_API_KEY bulunamadı (.env dosyasına bak).")
        # Tek bir Gemini isteği en fazla 25 sn sürsün; takılan istek bütün sohbeti kilitlemesin.
        _client = genai.Client(api_key=anahtar, http_options=types.HttpOptions(timeout=25_000))
    return _client


def _kod(metin: str) -> str:
    return "".join(ch for ch in metin.upper() if ch.isalnum())


class Araclar:
    """Tek bir isteğin verisine bağlı araçlar. Her istekte yeniden kurulur."""

    def __init__(self, veri: dict):
        self.dersler = {d["kod"]: d.get("ad", "") for d in veri.get("dersler", [])}
        self.program = veri.get("program", [])
        self.kayitlar = veri.get("kayitlar", [])
        self.notlar = veri.get("notlar", {})
        self.syllabus = veri.get("syllabus", {})
        self.oneriler: list[dict] = []
        self.cagrilar: list[str] = []

    def _iz(self, ad: str) -> None:
        self.cagrilar.append(ad)

    def hepsi(self) -> list:
        s = self

        def bugunun_tarihi() -> dict:
            """Bugünün tarihini ve gününü verir. Göreli tarihleri ('yarın', 'cuma') hesaplamak için önce bunu kullan."""
            s._iz("bugunun_tarihi")
            bugun = date.today()
            return {"tarih": bugun.isoformat(), "gun": GUNLER[bugun.weekday()]}

        def derslerimi_listele() -> list[dict]:
            """Öğrencinin bu dönem aldığı derslerin kodlarını ve adlarını verir."""
            s._iz("derslerimi_listele")
            return [{"kod": k, "ad": a} for k, a in s.dersler.items()]

        def teslimleri_getir(gun_sayisi: int = 7) -> list[dict]:
            """Bugünden itibaren önümüzdeki gun_sayisi gün içindeki ödev, sınav ve etkinlikleri tarihe göre sıralı verir.

            Args:
                gun_sayisi: Kaç gün ilerisine bakılacağı. 'Bu hafta' için 7.
            """
            s._iz("teslimleri_getir")
            simdi = datetime.now()
            sinir = simdi + timedelta(days=gun_sayisi)
            sonuc = []
            for k in s.kayitlar:
                try:
                    t = datetime.fromisoformat(k["teslim"])
                except (KeyError, ValueError):
                    continue
                if simdi <= t <= sinir:
                    sonuc.append(k)
            return sorted(sonuc, key=lambda k: k["teslim"])

        def haftalik_program(gun: str = "") -> list[dict]:
            """Öğrencinin haftalık ders programını verir.

            Args:
                gun: İstenirse tek bir gün (ör. 'Salı'). Boş bırakılırsa bütün hafta.
            """
            s._iz("haftalik_program")
            if gun:
                return [d for d in s.program if d["gun"].lower() == gun.strip().lower()]
            return s.program

        def bos_saatleri_bul(tarih: str) -> dict:
            """Verilen tarihte ders dışında kalan boş saat aralıklarını verir (08:45–23:00 arası, akşam dahil). Tarih bugünse geçmiş saatler verilmez.

            Args:
                tarih: YYYY-AA-GG biçiminde tarih.
            """
            s._iz("bos_saatleri_bul")
            try:
                gun_tarih = date.fromisoformat(tarih)
            except ValueError:
                return {"hata": "Tarih YYYY-AA-GG biçiminde olmalı."}
            gun_adi = GUNLER[gun_tarih.weekday()]
            dolu = sorted((d["baslangic"], d["bitis"]) for d in s.program if d["gun"] == gun_adi)
            dolu += sorted((o["baslangic"], o["bitis"]) for o in s.oneriler
                           if o["tip"] == "plan" and o["tarih"] == tarih)
            dolu.sort()
            bos, imlec = [], GUN_BASI
            simdi = datetime.now()
            if gun_tarih < simdi.date():
                return {"hata": "Bu tarih geçmişte."}
            if gun_tarih == simdi.date():
                imlec = max(imlec, simdi.strftime("%H:%M"))
            for bas, bit in dolu:
                if bas > imlec:
                    bos.append({"baslangic": imlec, "bitis": bas})
                imlec = max(imlec, bit)
            if imlec < GUN_SONU:
                bos.append({"baslangic": imlec, "bitis": GUN_SONU})
            return {"tarih": tarih, "gun": gun_adi, "bos_araliklar": bos}

        def kayit_oner(ders_kodu: str, tur: str, baslik: str, teslim_tarihi: str,
                       teslim_saati: str = "23:59", sadece_kendim: bool = False) -> dict:
            """Yeni bir ödev, sınav veya etkinlik kaydı ÖNERİR. Kayıt yapmaz; öğrenci ekranda 'Kendime ekle' veya 'Sınıfla paylaş' ile onaylar.

            Args:
                sadece_kendim: Öğrenci 'kendim için', 'sadece bana', 'kendime not' gibi bir şey derse True. Paylaşmak isterse False.
                ders_kodu: Ders kodu, ör. 'EE451'. Öğrencinin derslerinden biri olmalı.
                tur: 'odev', 'sinav' veya 'etkinlik'. Quiz, vize ve final için 'sinav'; proje için 'odev'.
                baslik: Kısa başlık, ör. '3. ödev'.
                teslim_tarihi: YYYY-AA-GG biçiminde tarih.
                teslim_saati: SS:DD biçiminde saat. Söylenmezse 23:59.
            """
            s._iz("kayit_oner")
            kod = _kod(ders_kodu)
            if kod not in s.dersler:
                return {"hata": f"{kod} öğrencinin derslerinde yok.", "dersler": list(s.dersler)}
            tur_n = {"ödev": "odev", "proje": "odev", "sınav": "sinav", "quiz": "sinav",
                     "vize": "sinav", "final": "sinav"}.get(tur.lower(), tur.lower())
            if tur_n not in ("odev", "sinav", "etkinlik"):
                tur_n = "odev"
            try:
                t = datetime.fromisoformat(f"{teslim_tarihi}T{teslim_saati}")
            except ValueError:
                return {"hata": "Tarih YYYY-AA-GG, saat SS:DD biçiminde olmalı."}
            not_ = None
            if t < datetime.now():
                # Yıl söylenmemiş olabilir ('5 Ocak'): bir sonraki yıl gelecekteyse onu kullan.
                try:
                    sonraki = t.replace(year=t.year + 1)
                except ValueError:
                    sonraki = None
                if sonraki and sonraki > datetime.now():
                    t, not_ = sonraki, f"Tarih geçmişte kaldığı için yıl {sonraki.year} olarak alındı."
                else:
                    return {"hata": "Bu tarih geçmişte."}
            s.oneriler.append({"tip": "kayit", "ders": kod, "tur": tur_n, "baslik": baslik,
                               "tarih": t.isoformat(timespec="minutes"), "sadece_kendim": bool(sadece_kendim)})
            sonuc = {"sonuc": "Öneri hazırlandı. Öğrenci ekranda onaylayınca eklenecek.",
                     "tarih": t.isoformat(timespec="minutes")}
            if not_:
                sonuc["not"] = not_
            return sonuc

        def calisma_oner(ders_kodu: str, konu: str, tarih: str, baslangic: str, bitis: str) -> dict:
            """Öğrencinin kişisel takvimine bir çalışma oturumu ÖNERİR. Kayıt yapmaz; öğrenci ekranda onaylar.

            Args:
                ders_kodu: Ders kodu, ör. 'EE451'.
                konu: Ne çalışılacağı, ör. '3. ödeve başla'.
                tarih: YYYY-AA-GG biçiminde tarih.
                baslangic: SS:DD biçiminde başlangıç saati.
                bitis: SS:DD biçiminde bitiş saati.
            """
            s._iz("calisma_oner")
            kod = _kod(ders_kodu)
            if kod not in s.dersler:
                return {"hata": f"{kod} öğrencinin derslerinde yok.", "dersler": list(s.dersler)}
            try:
                datetime.fromisoformat(f"{tarih}T{baslangic}")
                datetime.fromisoformat(f"{tarih}T{bitis}")
            except ValueError:
                return {"hata": "Tarih YYYY-AA-GG, saatler SS:DD biçiminde olmalı."}
            s.oneriler.append({"tip": "plan", "ders": kod, "konu": konu, "tarih": tarih,
                               "baslangic": baslangic, "bitis": bitis})
            return {"sonuc": "Öneri hazırlandı. Öğrenci ekranda onaylayınca takvimine eklenecek."}

        def not_hesapla(ders_kodu: str, hedef_ortalama: float) -> dict:
            """Bir derste hedef ortalamaya ulaşmak için açıklanmamış değerlendirmelerden ortalama kaç almak gerektiğini hesaplar.

            Args:
                ders_kodu: Ders kodu, ör. 'EE333'.
                hedef_ortalama: 100 üzerinden ulaşılmak istenen ortalama.
            """
            s._iz("not_hesapla")
            kod = _kod(ders_kodu)
            kalemler = s.notlar.get(kod)
            if not kalemler:
                return {"hata": f"{kod} için not takibinde bilgi yok."}
            if sum(k.get("agirlik", 0) for k in kalemler) <= 0:
                return {"hata": f"{kod} için ağırlıklar girilmemiş. Not takibi ekranındaki 'Ağırlıklar' ile girilebilir."}
            kazanilan, kalan_agirlik, kalanlar = 0.0, 0.0, []
            for k in kalemler:
                if k.get("not") is None:
                    kalan_agirlik += k["agirlik"]
                    kalanlar.append(k["ad"])
                else:
                    kazanilan += k["not"] * k["agirlik"] / 100
            if kalan_agirlik == 0:
                return {"ortalama": round(kazanilan, 2), "not": "Bütün notlar açıklanmış."}
            gereken = (hedef_ortalama - kazanilan) * 100 / kalan_agirlik
            return {"su_ana_kadar_toplanan_puan": round(kazanilan, 2), "kalan_degerlendirmeler": kalanlar,
                    "kalan_agirlik_yuzde": round(kalan_agirlik, 1), "gereken_not": round(gereken, 1),
                    "mumkun_mu": gereken <= 100}

        def ders_konulari(ders_kodu: str, hafta: int = 0) -> dict:
            """Dersin syllabus'undaki hafta hafta konuları verir. 'Bu hafta ne işleniyor', 'vize hangi konuları kapsıyor' gibi sorular için.

            Args:
                ders_kodu: Ders kodu, ör. 'EE451'.
                hafta: İstenen hafta numarası. 0 verilirse bu hafta ve sonraki hafta.
            """
            s._iz("ders_konulari")
            kod = _kod(ders_kodu)
            sy = s.syllabus.get(kod)
            if not sy:
                return {"hata": f"{kod} için syllabus yüklenmemiş. Ders sayfasından 'Syllabus' ile yüklenebilir."}
            haftalar = sy.get("haftalar") or []
            if not haftalar and sy.get("basliklar"):
                return {"konu_basliklari": sy["basliklar"], "agirliklar": sy.get("agirliklar"),
                        "onemli_tarihler": sy.get("tarihler"),
                        "not": "Syllabus konuları haftalara bölmemiş; hangi haftada olduğu bilinmiyor, tahmin etme."}
            fark = (date.today() - DONEM_BASLANGIC).days
            bu_hafta = fark // 7 + 1 if 0 <= fark < HAFTA_SAYISI * 7 else None  # hafta sonu da o haftaya sayılır
            if hafta:
                secilen = [h for h in haftalar if h["hafta"] == hafta]
            elif bu_hafta:
                secilen = [h for h in haftalar if h["hafta"] in (bu_hafta, bu_hafta + 1)]
            else:
                secilen = haftalar
            return {"bu_hafta": bu_hafta, "konular": secilen, "tum_haftalar": haftalar if hafta == 0 and not bu_hafta else None,
                    "agirliklar": sy.get("agirliklar"), "onemli_tarihler": sy.get("tarihler")}

        return [bugunun_tarihi, derslerimi_listele, teslimleri_getir, haftalik_program,
                bos_saatleri_bul, kayit_oner, calisma_oner, not_hesapla, ders_konulari]


DUSUNME = os.getenv("GEMINI_DUSUNME", "LOW").upper()  # MINIMAL / LOW / MEDIUM / HIGH
_dusunme_destekli = True


_yedekler: list[str] | None = None


def _modeller() -> list[str]:
    """Önce .env'deki model; o yoğunsa sırayla yedekler denenir.
    Yedekler .env'de GEMINI_YEDEK_MODELLER=a,b ile verilebilir; verilmezse hesaptaki
    metin üreten 'flash' modelleri bir kez listelenip kullanılır."""
    global _yedekler
    if _yedekler is None:
        ortam = os.getenv("GEMINI_YEDEK_MODELLER", "").strip()
        if ortam:
            _yedekler = [m.strip() for m in ortam.split(",") if m.strip()]
        else:
            _yedekler = []
            try:
                for m in _client_al().models.list():
                    ad = m.name.replace("models/", "")
                    eylemler = getattr(m, "supported_actions", None) or []
                    if "flash" not in ad or any(x in ad for x in ("image", "tts", "live", "audio", "embed")):
                        continue
                    if eylemler and "generateContent" not in eylemler:
                        continue
                    _yedekler.append(ad)
            except Exception as hata:  # noqa: BLE001
                print("Model listesi alınamadı:", hata)
            # Yeni sürümler önce (ör. 3.8 > 3.6 > 2.5); eski modeller yeni hesaplara kapalı olabiliyor.
            _yedekler.sort(key=_surum, reverse=True)
        print("Yedek modeller:", _yedekler)
    return [MODEL] + [m for m in _yedekler if m != MODEL][:4]


def _surum(ad: str) -> float:
    import re
    m = re.search(r"(\d+(?:\.\d+)?)", ad)
    return float(m.group(1)) if m else 0.0


def _bulunamadi_mi(hata: Exception) -> bool:
    return "404" in str(hata) or "NOT_FOUND" in str(hata)


TOPLAM_SURE = 75  # sn; uygulama 120 sn bekliyor, ondan önce cevap ya da "yoğun" mesajı dönsün


def _gecici_mi(hata: Exception) -> bool:
    metin = str(hata)
    return any(k in metin for k in ("503", "UNAVAILABLE", "429", "RESOURCE_EXHAUSTED", "504",
                                    "DEADLINE", "timed out", "Timeout", "ReadTimeout"))


def _gonder(sohbet, mesaj: str, deneme: int = 2):
    """Model yoğunsa (503) veya kota anlık dolduysa (429) bekleyip yeniden dener."""
    for i in range(deneme):
        try:
            return sohbet.send_message(mesaj)
        except Exception as hata:  # noqa: BLE001
            if not _gecici_mi(hata) or i == deneme - 1:
                raise
            print(f"   ⏳ Model yoğun ({str(hata)[:40]}…), {2 ** (i + 1)} sn sonra tekrar")
            time.sleep(2 ** (i + 1))


def _ayarlar(araclar: "Araclar", dusunme: bool) -> types.GenerateContentConfig:
    ayar = {"system_instruction": SISTEM_TALIMATI, "tools": araclar.hepsi()}
    if dusunme:
        # Model cevap vermeden önce "düşünür"; bu iş için az düşünmek yeterli ve çok daha hızlı.
        ayar["thinking_config"] = types.ThinkingConfig(thinking_level=DUSUNME)
    return types.GenerateContentConfig(**ayar)


def cevapla(mesaj: str, gecmis: list[dict], veri: dict) -> dict:
    """Bir soruyu cevaplar. Dönen: {cevap, oneriler, araclar}."""
    araclar = Araclar(veri)
    history = [
        types.Content(role=("model" if g.get("rol") == "model" else "user"),
                      parts=[types.Part(text=g.get("metin", ""))])
        for g in gecmis[-10:] if g.get("metin")
    ]
    global _dusunme_destekli
    basla = time.time()
    son_hata: Exception | None = None
    for model in _modeller():
        if time.time() - basla > TOPLAM_SURE:
            print("   ⌛ Toplam süre doldu, daha fazla model denenmiyor")
            break
        araclar = Araclar(veri)
        try:
            yanit = _modelle_sor(model, araclar, mesaj, history)
        except Exception as hata:  # noqa: BLE001
            if _gecici_mi(hata):
                print(f"   ↪ {model} yoğun, sıradaki model deneniyor")
                son_hata = hata
                continue
            if _bulunamadi_mi(hata) and model != MODEL:
                # Bu hesapta kullanılamayan eski bir model: listeden çıkar, bir daha deneme.
                print(f"   ✗ {model} bu hesapta kullanılamıyor, listeden çıkarıldı")
                if _yedekler and model in _yedekler:
                    _yedekler.remove(model)
                son_hata = hata
                continue
            raise
        sure = round(time.time() - basla, 1)
        return {"cevap": (yanit.text or "").strip(), "oneriler": araclar.oneriler,
                "araclar": araclar.cagrilar, "sure": sure, "model": model}
    raise YogunHata(str(son_hata))


class YogunHata(Exception):
    """Bütün modeller şu an yoğun."""


def _modelle_sor(model: str, araclar: "Araclar", mesaj: str, history: list):
    global _dusunme_destekli
    try:
        sohbet = _client_al().chats.create(model=model, config=_ayarlar(araclar, _dusunme_destekli),
                                           history=history)
        return _gonder(sohbet, mesaj)
    except Exception as hata:  # noqa: BLE001
        # Model düşünme ayarını desteklemiyorsa ayarsız tekrar dene ve bir daha kullanma.
        if not _dusunme_destekli or "thinking" not in str(hata).lower():
            raise
        _dusunme_destekli = False
        araclar.oneriler.clear()
        araclar.cagrilar.clear()
        sohbet = _client_al().chats.create(model=model, config=_ayarlar(araclar, False), history=history)
        return _gonder(sohbet, mesaj)
