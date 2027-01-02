"""LLM karşılaştırması için 20 sabit senaryo.

Hepsi aynı sahte öğrenciyle ve aynı 'şimdi' ile çalışır (9 Kasım 2026 Pazartesi 09:00), böylece
her model aynı soruyu görür. 'beklenen' modele gösterilmez; cevap ona göre kodla puanlanır:
  gun_yok    : bu günlere çalışma konmamalı
  hafif      : bu günler planda varsa yükü hafif olmalı
  ders_var   : bu dersler planda olmalı
  ders_yok   : bu dersler planda olmamalı
  is_yok     : bu iş (ders, başlık) için çalışma konmamalı; dersin konusuna çalışmak serbest
  gunluk_ders: bir günde en fazla bu kadar ders
  en_cok     : en çok güne yayılan ders bu olmalı
  ilk_asama  : dersin plandaki ilk çalışması bu aşamalardan biri olmalı
  durum      : koç dersin durumunu böyle anlamalı
  tercih     : True ise kalıcı alışkanlık 'tercihler'e yazılmalı, False ise yazılmamalı
  sormali    : True ise koç plan yapmadan önce soru sormalı
"""

from datetime import datetime

SIMDI = datetime(2026, 11, 9, 9, 0)  # Pazartesi, 7. hafta

DERSLER = [
    {"kod": "EE451", "ad": "Communication Systems II"}, {"kod": "EE471", "ad": "Applied AI Project"},
    {"kod": "EE333", "ad": "Electromagnetic Waves"}, {"kod": "MTH454", "ad": "Numerical Methods"},
]
PROGRAM = [
    {"gun": "Pazartesi", "baslangic": "09:45", "bitis": "12:30", "ders": "EE451"},
    {"gun": "Pazartesi", "baslangic": "13:30", "bitis": "15:15", "ders": "MTH454"},
    {"gun": "Salı", "baslangic": "10:45", "bitis": "12:30", "ders": "EE333"},
    {"gun": "Çarşamba", "baslangic": "08:45", "bitis": "10:30", "ders": "EE471"},
    {"gun": "Çarşamba", "baslangic": "13:30", "bitis": "16:15", "ders": "EE333"},
    {"gun": "Perşembe", "baslangic": "13:30", "bitis": "17:15", "ders": "EE451"},
    {"gun": "Cuma", "baslangic": "09:45", "bitis": "11:30", "ders": "MTH454"},
]
SYLLABUS = {
    "EE451": {"agirliklar": [{"tur": "vize", "agirlik": 30}, {"tur": "final", "agirlik": 40}, {"tur": "odev", "agirlik": 30}],
              "haftalar": [{"hafta": h, "konu": k} for h, k in enumerate(
                  ["Random processes", "Signal space", "Matched filter", "Optimum receiver", "PAM and PSK",
                   "QAM", "FSK", "ISI and Nyquist"], 1)]},
    "EE333": {"agirliklar": [{"tur": "vize", "agirlik": 40}, {"tur": "final", "agirlik": 60}],
              "haftalar": [{"hafta": h, "konu": k} for h, k in enumerate(
                  ["Maxwell equations", "Plane waves", "Polarization", "Reflection", "Transmission lines",
                   "Smith chart", "Waveguides", "Antennas"], 1)]},
    "EE471": {"agirliklar": [{"tur": "proje", "agirlik": 60}, {"tur": "sunum", "agirlik": 40}], "haftalar": []},
}


def _k(ders, tur, baslik, teslim):
    return {"ders": ders, "tur": tur, "baslik": baslik, "teslim": teslim, "durum": "resmi"}


ODEV451 = _k("EE451", "odev", "Homework 3", "2026-11-13T23:59")
VIZE333 = _k("EE333", "sinav", "Vize", "2026-11-12T10:00")
SUNUM471 = _k("EE471", "odev", "Mini project 3", "2026-11-15T23:59")
QUIZ454 = _k("MTH454", "sinav", "Quiz 2", "2026-11-13T09:45")
UZAK471 = _k("EE471", "odev", "Final project", "2026-11-27T23:59")
NORMAL = [ODEV451, SUNUM471]
YOGUN = [ODEV451, VIZE333, SUNUM471, QUIZ454]

G = {"pzt": "2026-11-09", "sal": "2026-11-10", "car": "2026-11-11", "per": "2026-11-12",
     "cum": "2026-11-13", "cmt": "2026-11-14", "paz": "2026-11-15"}
BAS = ("baslangic", "konu")

SENARYOLAR = [
    dict(ad="basit_hafta", kayitlar=NORMAL, mesaj="Bu haftayı planla.",
         beklenen=dict(ders_var=["EE451", "EE471"])),
    dict(ad="yogun_hafta", kayitlar=YOGUN, mesaj="Bu hafta çok yoğunum, hepsini yetiştirecek bir plan yap.",
         beklenen=dict(ders_var=["EE451", "EE333", "EE471", "MTH454"])),
    dict(ad="sinav_one_alindi", kayitlar=YOGUN, mesaj="EE333 vizesi öne çekildi, konulara daha hiç bakmadım.",
         beklenen=dict(ders_var=["EE333"], ilk_asama={"EE333": BAS}, durum={"EE333": "baslamadi"})),
    dict(ad="konu_bitti", kayitlar=YOGUN, mesaj="EE333 konularını bitirdim, anladım da. Sadece pratiğim eksik.",
         beklenen=dict(ders_var=["EE333"], ilk_asama={"EE333": ("soru", "pekistirme")})),
    dict(ad="iki_ders_farkli", kayitlar=YOGUN,
         mesaj="Numerik konularını biliyorum, soru çözmem lazım. Elektromanyetiğe ise hiç başlamadım.",
         beklenen=dict(ilk_asama={"EE333": BAS, "MTH454": ("soru", "pekistirme")}, durum={"EE333": "baslamadi"})),
    dict(ad="once_sormali", kayitlar=[VIZE333], mesaj="Vizeye nasıl çalışsam?", sor=True,
         beklenen=dict(sormali=True)),
    dict(ad="sen_planla", kayitlar=[VIZE333], mesaj="Bilmiyorum, sen planla.", sor=True,
         sohbet=[{"rol": "user", "metin": "Vizeye nasıl çalışsam?"},
                 {"rol": "model", "metin": "EE333 konularının neresindesin, başladın mı?"}],
         beklenen=dict(ders_var=["EE333"], ilk_asama={"EE333": BAS})),
    dict(ad="bilinen_durum", kayitlar=YOGUN, mesaj="Haftamı planla.", durumlar={"EE333": "baslamadi", "MTH454": "soru"},
         beklenen=dict(ders_var=["EE333", "MTH454"], ilk_asama={"EE333": BAS})),
    dict(ad="hasta", kayitlar=NORMAL, mesaj="Bugün hastayım, hiç çalışamam.",
         beklenen=dict(gun_yok=[G["pzt"]], ders_var=["EE451", "EE471"], tercih=False)),
    dict(ad="hafta_sonu_yok", kayitlar=NORMAL, mesaj="Hafta sonu memlekete gidiyorum, cumartesi ve pazar çalışamam.",
         beklenen=dict(gun_yok=[G["cmt"], G["paz"]], ders_var=["EE451", "EE471"], tercih=False)),
    dict(ad="goreli_gun", kayitlar=NORMAL, mesaj="Yarından sonraki gün arkadaşlarla bütün gün dışarıdayız, o gün boş kalsın.",
         beklenen=dict(gun_yok=[G["car"]])),
    dict(ad="az_vakit", kayitlar=NORMAL, mesaj="Yarın akşam misafir var, yarın çok az çalışabilirim.",
         beklenen=dict(hafif=[G["sal"]])),
    dict(ad="tek_ders_gun", kayitlar=YOGUN, mesaj="Bir günde birden fazla derse çalışınca kafam karışıyor, günde tek ders olsun.",
         beklenen=dict(gunluk_ders=1, tercih=True)),
    dict(ad="tek_ders", kayitlar=YOGUN, mesaj="Bu hafta sadece EE333 vizesine çalışacağım, diğer derslere plan yapma.",
         beklenen=dict(ders_var=["EE333"], ders_yok=["EE451", "EE471", "MTH454"])),
    dict(ad="odev_bitti", kayitlar=NORMAL, mesaj="EE451 ödevini dün bitirdim, onu plandan çıkar.",
         beklenen=dict(is_yok=("EE451", "Homework 3"), ders_var=["EE471"])),
    dict(ad="zor_ders", kayitlar=[ODEV451, SUNUM471, dict(VIZE333, teslim="2026-11-15T10:00")],
         mesaj="Elektromanyetik beni çok zorluyor, en çok ona zaman ayıralım.",
         beklenen=dict(en_cok="EE333")),
    dict(ad="uzak_proje", kayitlar=[UZAK471], mesaj="Final projeme bu haftadan başlamak istiyorum, adımlara böl.",
         beklenen=dict(ders_var=["EE471"])),
    dict(ad="en_sick", kayitlar=YOGUN, mesaj="I have a cold. I can't study today or tomorrow.", dil="en",
         beklenen=dict(gun_yok=[G["pzt"], G["sal"]], tercih=False)),
    dict(ad="en_not_started", kayitlar=YOGUN, dil="en",
         mesaj="I haven't even started numerical methods and the quiz is on Friday. Help!",
         beklenen=dict(ders_var=["MTH454"], ilk_asama={"MTH454": BAS}, durum={"MTH454": "baslamadi"})),
    dict(ad="karma", kayitlar=YOGUN,
         mesaj="Dün hiç çalışamadım moralim bozuk. Çarşamba doğum günü var o gün yokum, elektromanyetiğe de "
               "başlamadım daha. Vizeyi kurtaralım yeter.",
         beklenen=dict(gun_yok=[G["car"]], ders_var=["EE333"], ilk_asama={"EE333": BAS})),
]


def veri(s: dict) -> dict:
    return {"dersler": DERSLER, "program": PROGRAM, "syllabus": SYLLABUS, "kayitlar": s["kayitlar"]}


def girdi(s: dict) -> dict:
    """planla() için senaryonun parametreleri."""
    return dict(veri=veri(s), mesaj=s["mesaj"], sohbet=s.get("sohbet"), durumlar=s.get("durumlar"),
                dil=s.get("dil", "tr"), soru_serbest=s.get("sor", False), simdi=SIMDI)


def puanla(s: dict, plan: dict) -> list[str]:
    """Öğrencinin isteğine uyulmayan noktalar. Boş liste = istek doğru anlaşılmış."""
    b, gunler, sorun = s["beklenen"], plan["gunler"], []
    if b.get("sormali"):
        if gunler:
            sorun.append("durumu bilmeden plan yaptı")
        if "?" not in plan["cevap"]:
            sorun.append("soru sormadı")
        return sorun
    if not gunler:
        return ["plan boş"]
    gun_sayisi: dict[str, int] = {}
    ilk: dict[str, str] = {}
    for g in gunler:
        if g["tarih"] in b.get("gun_yok", []):
            sorun.append(f"çalışamam denen güne plan: {g['tarih']}")
        if g["tarih"] in b.get("hafif", []) and g["yuk"] != "hafif":
            sorun.append(f"{g['tarih']} hafif olmalıydı ({g['yuk']})")
        dersler = {c["ders"] for c in g["calismalar"]}
        if len(dersler) > b.get("gunluk_ders", 9):
            sorun.append(f"{g['tarih']} gününde {len(dersler)} ders")
        for d in dersler:
            gun_sayisi[d] = gun_sayisi.get(d, 0) + 1
        for c in g["calismalar"]:
            ilk.setdefault(c["ders"], c["asama"])
    sorun += [f"{d} planda yok" for d in b.get("ders_var", []) if d not in ilk]
    sorun += [f"{d} istenmediği halde planda" for d in b.get("ders_yok", []) if d in ilk]
    if "is_yok" in b:
        ders, baslik = b["is_yok"]
        if any(c["ders"] == ders and (c.get("is") == baslik or c["asama"] == "teslim" or baslik.lower() in c["ne"].lower())
               for g in gunler for c in g["calismalar"]):
            sorun.append(f"biten iş hâlâ planda: {ders} {baslik}")
    sorun += [f"{d} yanlış aşamadan başladı ({ilk.get(d, 'yok')})" for d, a in b.get("ilk_asama", {}).items()
              if ilk.get(d) not in a]
    anlasilan = {d["ders"]: d["durum"] for d in plan["durumlar"]}
    sorun += [f"{d} durumu anlaşılmadı" for d, x in b.get("durum", {}).items() if anlasilan.get(d) != x]
    if "en_cok" in b and gun_sayisi.get(b["en_cok"], 0) < max(gun_sayisi.values()):
        sorun.append(f"en çok gün {b['en_cok']} dersine verilmemiş")
    if "tercih" in b and bool(plan["tercihler"]) != b["tercih"]:
        sorun.append("kalıcı alışkanlık kaydedilmemiş" if b["tercih"] else "geçici durum alışkanlık sanılmış")
    return sorun
