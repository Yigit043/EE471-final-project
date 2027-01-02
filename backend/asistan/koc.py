"""Çalışma koçu: öğrenciyle konuşur ve gün gün çalışma planı önerir.

Koç saat saat program yapmaz; her gün için en fazla 3 ders ve ne tür çalışılacağını söyler
(başlangıç, konu, pekiştirme, soru çözümü, teslim işi). Bunun için önce öğrencinin her derste
nerede olduğunu öğrenir; bilmiyorsa sorar.

Akış (üret → denetle → düzelt):
  1. Kod yaklaşan işleri ve her günün doluluğunu hesaplar.
  2. LLM öğrencinin yazdığını anlar, gerekirse soru sorar, yoksa planı JSON olarak yazar.
  3. Kod planı denetler: konuya başlanmamış derste soru çözümü var mı, iş tarihinden sonraya
     mı konmuş, çalışamam denen güne ders yazılmış mı...
  4. Hata varsa LLM'e geri gönderilir ve düzeltmesi istenir (en fazla 2 kez).
  5. Hâlâ hatalı olan satırlar atılır.

Koç konu anlatmaz; sadece syllabus'taki konu adını söyler. Sunucu hiçbir şey kaydetmez:
sohbet, plan ve öğrencinin durumu telefonda durur.
"""

import json
import os
import re
import time
from datetime import date, datetime, timedelta
from typing import Literal

from pydantic import BaseModel, ValidationError

from .cekirdek import (DONEM_BASLANGIC, GUNLER, YogunHata, _bulunamadi_mi, _gecici_mi, _kod, _modeller)
from .saglayicilar import KotaHatasi, json_ayikla, json_sor

GUN_SAYISI = 7
GUNLUK_DERS = 3                 # bir günde en fazla kaç ders
SON_SAAT = "21:30"              # bu saatten sonra bugüne yeni çalışma yazılmaz
DUZELTME_HAKKI = 2
TOPLAM_SURE = 110               # sn; uygulama 150 sn bekler
DUSUNME = os.getenv("KOC_DUSUNME", "MEDIUM")  # koç sohbetten daha çok düşünür

Durum = Literal["bilinmiyor", "baslamadi", "konu", "pekistirme", "soru"]
Asama = Literal["baslangic", "konu", "pekistirme", "soru", "teslim"]


class DersDurumu(BaseModel):
    ders: str
    durum: Durum
    aciklama: str = ""


class Kisit(BaseModel):
    tarih: str
    tur: Literal["yok", "az"] = "yok"
    neden: str = ""


class Calisma(BaseModel):
    ders: str
    is_id: str | None = None
    asama: Asama
    ne: str
    neden: str = ""


class Gun(BaseModel):
    tarih: str
    yuk: Literal["hafif", "orta", "yogun"] = "orta"
    calismalar: list[Calisma] = []


class Donem(BaseModel):
    """7 günden sonrası için kaba plan, ör. 7-13 Ocak: EE333."""
    baslangic: str
    bitis: str
    ders: str
    ne: str


class YeniIs(BaseModel):
    """Öğrencinin söylediği ama takviminde olmayan sınav/teslim; öğrenci onaylayınca eklenir."""
    ders: str
    tur: Literal["sinav", "odev", "etkinlik"] = "sinav"
    baslik: str
    tarih: str
    saat: str = "23:59"


class TakmaAd(BaseModel):
    """Öğrencinin derse verdiği ad, ör. EE451 = haberleşme."""
    ders: str
    ad: str


class Plan(BaseModel):
    cevap: str = ""
    secenekler: list[str] = []
    durumlar: list[DersDurumu] = []
    kisitlar: list[Kisit] = []
    gunler: list[Gun] = []
    ileri: list[Donem] = []
    yeni_isler: list[YeniIs] = []
    takma_adlar: list[TakmaAd] = []
    uyarilar: list[str] = []
    tercihler: list[str] = []


TALIMAT = f"""Sen bir üniversite öğrencisinin çalışma koçusun. Tecrübeli, sakin bir üst sınıf arkadaşı gibi
konuşursun: önce dinler ve anlarsın, sonra önerirsin. Öğrenci robot değil; ona saat saat program DAYATMA.
Ders konusu ANLATMAZSIN; sadece neye, hangi gün, nasıl çalışmanın iyi olacağını söylersin.

ÖNCE DÜŞÜN:
1. Öğrenci her derste nerede? 'Bilinen durum' listesine ve mesajlarına bak. 'durumlar' alanına yeni öğrendiklerini yaz:
   baslamadi (konuya hiç bakmamış), konu (konuyu çalışıyor), pekistirme (konuyu bitirdi, oturtuyor), soru (soru çözmeye hazır).
   Bilmediğini tahmin etme.
2. Sınavı veya teslimi yakın bir dersin durumu bilinmiyorsa plan yapmadan ÖNCE SOR: 'cevap'a kısa, samimi bir soru yaz,
   'gunler' boş kalsın. Bir seferde en çok 2 derse dair tek bir soru sor. 'secenekler'e öğrencinin tek dokunuşla
   verebileceği 2-4 kısa cevap koy. Aynı şeyi ikinci kez sorma. Öğrenci 'bilmiyorum', 'sen planla' derse o dersi
   başlanmamış say, bunu söyle ve planla.
3. Öğrenmenin sırası: baslangic -> konu -> pekistirme -> soru. Konusu çalışılmamış derste soru çözümü ÖNERME;
   önce konuya başlat. Sınava kadar kalan güne göre aşamaları yay: ilk günler konu, son 1-2 gün soru ve tekrar.
   Sınav öne çekildiyse ya da süre azsa hangi konulara öncelik vereceğini söyle ve bunu açıkça belirt.
4. Gününe bak: dersi çok olan gün hafif, boş gün daha yoğun olabilir. Zor dersle hafif bir işi eşleştir.
   Aynı derse üst üste çok gün yüklenme, araya başka ders koy; dinlenme günü de olabilir.

PLANIN BİÇİMİ:
- Gün gün yaz. Her gün 1-{GUNLUK_DERS} ders. Saat YAZMA ('18:00' gibi); öğrenci gününü kendisi kurar.
- 'yuk': hafif (bir saat kadar), orta (2-3 saat), yogun (daha fazla).
- 'asama': baslangic, konu, pekistirme, soru veya teslim (ödev/proje üzerinde çalışma).
- 'ne': somut ve küçük bir adım (ör. 'Matched filter konusuna giriş: ders notunu oku, anlamadıklarını işaretle').
  'Çalış', 'soru çöz' gibi boş laflar yazma. Syllabus'ta konu adı yoksa uydurma.
  Konu adları varsa MUTLAKA adıyla yaz ve konuları günlere sırayla paylaştır; 'ana konular', 'ilk kısım' gibi belirsiz
  ifadeler kullanma. 'ileri' dönemlerinde de hangi konuların biteceğini yaz.
- 'neden': tek kısa cümle, öğrencinin durumuna dayalı (ör. 'Sınava 5 gün var ve konuya daha başlamadın').
- Bir işe çalışma, o işin tarihinden önce olur. Bu {GUN_SAYISI} gün içinde tarihi olan her işe plan içinde yer ver;
  veremiyorsan nedenini 'uyarilar'a yaz. Öğrencinin plan istemediği dersi koyma.
- Öğrenci bir ödevi ya da projeyi bitirdiğini söylerse o işe artık çalışma koyma ve unutulmuş iş sayma.
- Sınava girmek, derse gitmek ya da sunum yapmak çalışma DEĞİLDİR; 'sınava gir' gibi satırlar yazma. Sınav günü
  en fazla kısa bir tekrar ya da sınavdan sonra başka derse hafif bir başlangıç olabilir.
- Boş bıraktığın günü listeye yazma.
- Hiç çalışamayacağı günleri 'kisitlar'a tur 'yok', az çalışabileceği günleri tur 'az' ile yaz (o gün yuk hafif olur).
- 'gunler' sadece verilen {GUN_SAYISI} gün içindir. Daha sonraki sınav ve teslimler için 'ileri' listesine kaba dönemler yaz
  (ör. 7 Ocak - 10 Ocak, EE333, 'Konuları sırayla bitir, günde iki konu'). En çok 4 satır; ileride önemli bir iş yoksa boş.
  Öğrenci bir dersi şimdilik sadece gözden geçirmek istiyorsa bu hafta hafif bir adım koy, asıl çalışmayı 'ileri'ye yaz.
- Öğrenci listede OLMAYAN bir sınav veya teslim tarihi söylerse 'yeni_isler'e yaz (yıl söylenmezse en yakın gelecek tarih).
  Listede zaten varsa yazma. Kaydı sen yapmazsın, öğrenci ekrandan onaylar.
- Önceki plan verildiyse sıfırdan başlama; sadece gerekeni değiştir. 'Yapılanlar'a göre aşamayı ilerlet.

KONUŞMA:
- 'cevap' öğrenciye doğrudan seslenir: 2-4 cümle. Önce söylediğine karşılık ver, sonra önerini ve mantığını anlat
  (ör. 'Bugün EE333'e başlangıç yapıp yanında EE451'i pekiştirmen bence daha iyi olur, çünkü...'). Yargılama, abartılı övme.
- Öğrenci sadece soru sorduysa ya da sohbet ediyorsa cevap ver; planı değiştirmen gerekmiyorsa 'gunler' boş kalsın.
- 'tercihler': sadece kalıcı alışkanlıklar (ör. 'Sabahları çalışamıyor'). 'Bugün hastayım',
  'I have a cold, I can't study today' gibi geçici durumları yazma; onların yeri 'kisitlar'.
- Metinlerde markdown kullanma.

Sadece şu biçimde JSON döndür:
{{"cevap":"","secenekler":[""],"durumlar":[{{"ders":"KOD","durum":"baslamadi","aciklama":""}}],
"kisitlar":[{{"tarih":"YYYY-AA-GG","tur":"yok","neden":""}}],
"gunler":[{{"tarih":"YYYY-AA-GG","yuk":"orta","calismalar":[{{"ders":"KOD","is_id":"i1 veya null","asama":"konu","ne":"","neden":""}}]}}],
"ileri":[{{"baslangic":"YYYY-AA-GG","bitis":"YYYY-AA-GG","ders":"KOD","ne":""}}],
"yeni_isler":[{{"ders":"KOD","tur":"sinav","baslik":"Final","tarih":"YYYY-AA-GG","saat":"23:59"}}],
"uyarilar":[""],"tercihler":[""]}}"""


def _dk(saat: str) -> int:
    s, d = saat.split(":")
    return int(s) * 60 + int(d)


class Ortam:
    """Planın dayandığı gerçekler: işler, günlerin doluluğu, bilinen durum. Hepsini kod hesaplar."""

    def __init__(self, veri: dict, simdi: datetime, durumlar: dict[str, str] | None = None):
        self.simdi = simdi
        self.dersler = {_kod(d["kod"]): d.get("ad", "") for d in veri.get("dersler", [])}
        ilk = 1 if f"{simdi:%H:%M}" > SON_SAAT else 0
        self.gunler = [simdi.date() + timedelta(days=i) for i in range(ilk, ilk + GUN_SAYISI)]
        self.syllabus = veri.get("syllabus") or {}
        self.program = veri.get("program", [])
        self.durumlar = {_kod(k): v for k, v in (durumlar or {}).items() if v != "bilinmiyor"}
        self.isler = self._isler(veri.get("kayitlar", []))

    def _isler(self, kayitlar: list[dict]) -> dict[str, dict]:
        gelecek = []
        for k in kayitlar:
            try:
                t = datetime.fromisoformat(k["teslim"])
            except (KeyError, ValueError):
                continue
            if k.get("tur") in ("kisisel", "duyuru") or not self.simdi < t <= self.simdi + timedelta(days=21):
                continue
            gelecek.append((t, k))
        gelecek.sort(key=lambda x: x[0])
        return {f"i{n}": {"ders": _kod(k.get("ders", "")), "tur": k.get("tur", ""), "baslik": k.get("baslik", ""),
                          "zaman": t, "kalan_gun": (t.date() - self.simdi.date()).days}
                for n, (t, k) in enumerate(gelecek[:15], 1)}

    def ders_saati(self, gun: date) -> float:
        ad = GUNLER[gun.weekday()]
        return round(sum(_dk(d["bitis"]) - _dk(d["baslangic"]) for d in self.program if d["gun"] == ad) / 60, 1)

    def anlat(self) -> str:
        """LLM'e giden metin. İsim, e-posta ve notlar yoktur."""
        hafta = (self.simdi.date() - DONEM_BASLANGIC).days // 7 + 1
        s = [f"Şu an: {self.simdi:%Y-%m-%d %H:%M} {GUNLER[self.simdi.weekday()]}, dönemin {hafta}. haftası",
             "", "Dersler:"]
        for kod, ad in self.dersler.items():
            sy = self.syllabus.get(kod) or {}
            satir = f"- {kod} {ad}".rstrip() + f" | bilinen durum: {self.durumlar.get(kod, 'bilinmiyor')}"
            ag = [f"{a.get('ad') or a.get('tur')} %{a.get('agirlik'):g}" for a in sy.get("agirliklar") or []
                  if a.get("agirlik")]
            if ag:
                satir += " | not ağırlıkları: " + ", ".join(ag)
            sinav_var = any(i["ders"] == kod and i["tur"] == "sinav" for i in self.isler.values())
            bas = hafta - (7 if sinav_var else 0)
            konular = [f"{h['hafta']}. hafta {str(h['konu'])[:70]}" for h in sy.get("haftalar") or []
                       if bas <= h.get("hafta", 0) <= hafta + 1]
            if konular:
                satir += " | konular: " + "; ".join(konular)
            elif sy.get("basliklar") and not sy.get("haftalar"):
                satir += " | konu başlıkları (işlenme sırasıyla, haftası belli değil): " + "; ".join(
                    str(b)[:70] for b in sy["basliklar"][:30])
            s.append(satir)
        s += ["", "Yaklaşan işler (id | ders | tür | başlık | tarih | kalan gün):"]
        s += [f"- {k} | {i['ders']} | {i['tur']} | {i['baslik']} | {i['zaman']:%Y-%m-%d %H:%M} | {i['kalan_gun']}"
              for k, i in self.isler.items()] or ["- yok"]
        s += ["", "Planlanabilecek günler ve o gün okulda geçen ders saati:"]
        for g in self.gunler:
            sinav = [f"{i['ders']} {i['baslik']} günü" for i in self.isler.values() if i["zaman"].date() == g]
            s.append(f"- {g.isoformat()} {GUNLER[g.weekday()]}: {self.ders_saati(g):g} saat ders"
                     + (f" ({', '.join(sinav)})" if sinav else ""))
        return "\n".join(s)


SAAT = re.compile(r"\b\d{1,2}[:.]\d{2}\b")


def denetle(plan: Plan, ortam: Ortam) -> tuple[list[str], set[tuple[int, int]]]:
    """Planı kurallara göre kontrol eder. Dönen: (hata mesajları, atılacak (gün, çalışma) sıraları)."""
    hatalar: list[str] = []
    kotu: set[tuple[int, int]] = set()
    yok = {k.tarih for k in plan.kisitlar if k.tur == "yok"}
    az = {k.tarih for k in plan.kisitlar if k.tur == "az"}
    durum = {**ortam.durumlar, **{_kod(d.ders): d.durum for d in plan.durumlar if d.durum != "bilinmiyor"}}
    izinli = {g.isoformat() for g in ortam.gunler}
    baslanan: set[str] = set()   # plan içinde konusuna başlanmış dersler
    gorulen: set[str] = set()

    for gi in sorted(range(len(plan.gunler)), key=lambda i: plan.gunler[i].tarih):
        g = plan.gunler[gi]
        gun_hata = None
        if g.tarih not in izinli:
            gun_hata = f"plan dışı gün, izinli günler: {min(izinli)} - {max(izinli)}"
        elif g.tarih in yok and g.calismalar:
            gun_hata = "öğrenci bu gün çalışamayacağını söyledi"
        elif g.tarih in gorulen:
            gun_hata = "aynı gün iki kez yazılmış, birleştir"
        if gun_hata:
            hatalar.append(f"{g.tarih}: {gun_hata}")
            kotu |= {(gi, i) for i in range(len(g.calismalar))}
            continue
        gorulen.add(g.tarih)
        if g.tarih in az and g.yuk != "hafif":
            hatalar.append(f"{g.tarih}: öğrenci az çalışabilir dedi, yuk 'hafif' olmalı")
            g.yuk = "hafif"
        gunun_dersleri: set[str] = set()
        for ci, c in enumerate(g.calismalar):
            kod, o_hata = _kod(c.ders), []
            if kod not in ortam.dersler:
                o_hata.append("bu ders öğrencinin derslerinde yok")
            if c.is_id:
                isi = ortam.isler.get(c.is_id)
                if isi is None:
                    o_hata.append(f"{c.is_id} diye bir iş yok")
                elif isi["ders"] != kod:
                    o_hata.append(f"{c.is_id} bu dersin işi değil")
                elif g.tarih > isi["zaman"].date().isoformat():
                    o_hata.append(f"işin tarihinden sonra ({isi['zaman']:%Y-%m-%d})")
                elif isi["tur"] == "sinav" and g.tarih == isi["zaman"].date().isoformat() and c.asama in ("baslangic", "konu"):
                    o_hata.append("sınav günü yeni konuya başlanmaz")
            if c.asama in ("soru", "pekistirme") and durum.get(kod) == "baslamadi" and kod not in baslanan:
                o_hata.append(f"öğrenci konuya daha başlamadı, {c.asama} önerilmeden önce baslangic veya konu olmalı")
            if SAAT.search(c.ne):
                o_hata.append("saat yazılmış, saat verme")
            if kod not in gunun_dersleri and len(gunun_dersleri) >= GUNLUK_DERS:
                o_hata.append(f"bir güne en fazla {GUNLUK_DERS} ders")
            if o_hata:
                hatalar.append(f"{g.tarih} {c.ders} ({c.asama}): " + "; ".join(o_hata))
                kotu.add((gi, ci))
                continue
            gunun_dersleri.add(kod)
            if c.asama in ("baslangic", "konu"):
                baslanan.add(kod)
    return hatalar, kotu


def ileri_temizle(plan: Plan, ortam: Ortam) -> list[dict]:
    """7 günden sonraki kaba dönemler; okunamayan, geçmiş ya da yabancı ders satırları atılır."""
    son, sonuc = ortam.gunler[-1], []
    for d in plan.ileri:
        try:
            b, s = date.fromisoformat(d.baslangic), date.fromisoformat(d.bitis)
        except ValueError:
            continue
        b = max(b, son + timedelta(days=1))  # ilk 7 gün zaten gün gün yazılı
        if b <= s <= son + timedelta(days=30) and _kod(d.ders) in ortam.dersler:
            sonuc.append({"baslangic": b.isoformat(), "bitis": s.isoformat(), "ders": _kod(d.ders), "ne": d.ne})
    return sorted(sonuc, key=lambda x: x["baslangic"])[:4]


def yeni_isleri_temizle(plan: Plan, ortam: Ortam) -> list[dict]:
    """Takvimde zaten olan, geçmişte kalan ya da yabancı dersin kaydını önermez."""
    sonuc = []
    for y in plan.yeni_isler:
        try:
            t = datetime.fromisoformat(f"{y.tarih}T{y.saat}")
        except ValueError:
            continue
        kod = _kod(y.ders)
        var = any(i["ders"] == kod and i["tur"] == y.tur and i["zaman"].date() == t.date() for i in ortam.isler.values())
        if kod in ortam.dersler and not var and ortam.simdi < t < ortam.simdi + timedelta(days=200):
            sonuc.append({"ders": kod, "tur": y.tur, "baslik": y.baslik, "tarih": t.isoformat(timespec="minutes")})
    return sonuc[:5]


def eksik_isler(plan: Plan, ortam: Ortam, kotu: set = frozenset()) -> list[str]:
    """Tarihi bu günler içinde olup planda dersi hiç geçmeyen işler. Plan yoksa (soru soruluyorsa) boş."""
    if not plan.gunler:
        return []
    alinan = {_kod(c.ders) for gi, g in enumerate(plan.gunler) for ci, c in enumerate(g.calismalar)
              if (gi, ci) not in kotu}
    son = ortam.gunler[-1]
    return [k for k, i in ortam.isler.items()
            if i["tur"] in ("odev", "sinav") and i["zaman"].date() <= son and i["ders"] not in alinan]


def _coz(metin: str) -> Plan:
    """Modelin boş bıraktığı ("" ya da null) satırları atıp JSON'u plana çevirir."""
    j = json.loads(json_ayikla(metin))
    for alan in ("uyarilar", "tercihler", "secenekler"):
        j[alan] = [x.strip() for x in j.get(alan) or [] if isinstance(x, str) and x.strip()]

    def temiz(liste, gerekli):
        return [{a: b for a, b in x.items() if b is not None} for x in liste or []
                if isinstance(x, dict) and x.get(gerekli)]

    j["kisitlar"] = temiz(j.get("kisitlar"), "tarih")
    j["durumlar"] = [d for d in temiz(j.get("durumlar"), "ders") if d.get("durum")]
    j["gunler"] = temiz(j.get("gunler"), "tarih")
    for g in j["gunler"]:
        g["calismalar"] = temiz(g.get("calismalar"), "ders")
        for c in g["calismalar"]:
            if c.get("is_id") in ("", "null", "yok"):
                c.pop("is_id")
    j["gunler"] = [g for g in j["gunler"] if g["calismalar"]]
    j["ileri"] = [d for d in temiz(j.get("ileri"), "ders") if d.get("baslangic") and d.get("bitis") and d.get("ne")]
    j["yeni_isler"] = [y for y in temiz(j.get("yeni_isler"), "tarih") if y.get("ders") and y.get("baslik")]
    j["takma_adlar"] = [t for t in temiz(j.get("takma_adlar"), "ders") if t.get("ad")]
    j["cevap"] = j.get("cevap") or ""
    return Plan.model_validate(j)


def takma_ad_metni(adlar: dict[str, str]) -> str:
    return "Öğrencinin derslere verdiği adlar: " + ("; ".join(f"{_kod(k)} = {v}" for k, v in adlar.items()) or "henüz bilinmiyor")


TAKMA_AD_KURALI = """Konuşma dili: 'cevap', 'neden' ve 'uyarilar' metinlerinde ders KODU yazma; öğrencinin verdiği adı kullan.
Adı bilinmeyen derse resmi adından kısa ve doğal bir ad ver (ör. 'Electromagnetic Waves' -> 'elektromanyetik').
'ders' alanlarında her zaman kod yaz. Öğrenci bir derse kendi verdiği adı söylerse (ör. 'haberleşme' dediği ders EE451)
JSON'a şunu da ekle: "takma_adlar":[{"ders":"KOD","ad":""}]. Söylemediyse bu alanı yazma."""


def takma_adlari_temizle(yeni: list[TakmaAd], eski: dict[str, str], dersler) -> dict[str, str]:
    """Yabancı dersi, kodun kendisini ve başka derste kullanılan adı almaz."""
    sonuc, dolu = {}, {v.casefold(): _kod(k) for k, v in eski.items()}
    for t in yeni:
        kod, ad = _kod(t.ders), t.ad.strip()[:40]
        if kod in dersler and ad and _kod(ad) != kod and dolu.get(ad.casefold(), kod) == kod:
            sonuc[kod] = ad
            dolu[ad.casefold()] = kod
    return sonuc


# Denetleme mesajlarının öğrenciye gösterilen hali: (kalıp, Türkçe, İngilizce)
_GORUNEN = [
    (r"konuya daha başlamadı", "Konuya başlamadan soru çözümü veya tekrar önermişti",
     "It suggested practice before the topic was started"),
    (r"işin tarihinden sonra", "Çalışmayı teslim ya da sınav tarihinden sonraya koymuştu",
     "It placed the work after the deadline or exam"),
    (r"sınav günü yeni konuya", "Sınav günü yeni konuya başlatmıştı", "It started a new topic on the exam day"),
    (r"çalışamayacağını söyledi", "Çalışamam dediğin güne çalışma koymuştu",
     "It planned work on a day you said you can't study"),
    (r"az çalışabilir dedi", "Az vaktin olan günü yoğun yapmıştı", "It made a day with little time too busy"),
    (r"bir güne en fazla", "Bir güne çok fazla ders koymuştu", "It put too many courses in one day"),
    (r"saat yazılmış", "Saat saat plan yapmaya çalışmıştı", "It tried to plan hour by hour"),
    (r"derslerinde yok", "Almadığın bir dersi plana koymuştu", "It added a course you don't take"),
    (r"diye bir iş yok|bu dersin işi değil", "Bir çalışmayı yanlış ödev ya da sınava bağlamıştı",
     "It linked work to the wrong assignment or exam"),
    (r"plan dışı gün", "Planlanan haftanın dışına çıkmıştı", "It planned outside the week"),
    (r"aynı gün iki kez", "Aynı günü iki kez yazmıştı", "It wrote the same day twice"),
    (r"JSON okunamadı|plan boş", "İlk cevabı eksik ya da okunamaz durumdaydı", "Its first answer was incomplete or unreadable"),
]


def gorunen_duzeltmeler(ilk_hatalar: list[str], geri_gelen: list[dict], dil: str) -> list[str]:
    """Ekranda 'koç neyi düzeltti?' listesi: ilk taslaktaki gerçek hatalar, sade cümlelerle.
    geri_gelen: ilk taslakta unutulup düzeltmeden sonra plana giren işler."""
    en, sonuc = dil == "en", []
    for h in ilk_hatalar:
        ders = re.search(r"\b[A-ZÇĞİÖŞÜ]{2,5} ?\d{3}\b", h.split(":")[0])
        for kalip, tr_metin, en_metin in _GORUNEN:
            if re.search(kalip, h):
                metin = en_metin if en else tr_metin
                sonuc.append(f"{ders.group(0)}: {metin}" if ders else metin)
    for i in geri_gelen:
        sonuc.append(f"{i['ders']}: " + (f"It forgot '{i['baslik']}'" if en else f"'{i['baslik']}' unutulmuştu"))
    return list(dict.fromkeys(sonuc))[:6]


def _onceki_metni(onceki: list[dict]) -> str:
    satir = []
    for g in onceki[:GUN_SAYISI]:
        for c in (g.get("calismalar") or [])[:5]:
            satir.append(f"- {g.get('tarih')} {g.get('yuk', '')} | {c.get('ders')} | {c.get('asama')} | "
                         f"{str(c.get('ne', ''))[:140]}" + (" | YAPILDI" if c.get("tamam") else ""))
    return "\n".join(satir)


def planla(model: str, veri: dict, mesaj: str = "", sohbet: list[dict] | None = None,
           tercihler: list[str] | None = None, durumlar: dict[str, str] | None = None,
           onceki: list[dict] | None = None, yapilanlar: list[str] | None = None, dil: str = "tr",
           simdi: datetime | None = None, bitis_ani: float | None = None, soru_serbest: bool = True, dusunme: str = DUSUNME, sor=None,
           takma_adlar: dict[str, str] | None = None) -> dict:
    """Tek bir modelle cevabı hazırlar. Karşılaştırma testi de aynı fonksiyonu kullanır
    (sor: kota dolunca bekleyen json_sor)."""
    sor = sor or json_sor
    ortam = Ortam(veri, simdi or datetime.now(), durumlar)
    parcalar = [ortam.anlat()]
    if tercihler:
        parcalar.append("Kalıcı tercihleri:\n" + "\n".join(f"- {str(t)[:200]}" for t in tercihler[:15]))
    if takma_adlar is not None:  # uygulama hep gönderir; karşılaştırma testi göndermez, talimatı değişmesin
        parcalar.append(takma_ad_metni(takma_adlar) + "\n" + TAKMA_AD_KURALI)
    if yapilanlar:
        parcalar.append("Yapılanlar (öğrenci işaretledi):\n" + "\n".join(f"- {str(t)[:200]}" for t in yapilanlar[-15:]))
    if onceki:
        parcalar.append("Önceki plan:\n" + _onceki_metni(onceki))
    if sohbet:
        parcalar.append("Konuşma şimdiye kadar:\n" + "\n".join(
            f"{'Koç' if m.get('rol') == 'model' else 'Öğrenci'}: {str(m.get('metin', ''))[:400]}" for m in sohbet[-10:]))
    parcalar.append("Öğrencinin yeni mesajı: " + (mesaj.strip() or "Bu haftayı benim için planla."))
    if not soru_serbest:
        parcalar.append("Bu sefer soru sorma; bildiklerinle planı hemen hazırla.")
    parcalar.append("Öğrenciye görünen bütün metinleri " + ("İngilizce" if dil == "en" else "Türkçe") + " yaz.")
    mesajlar = [{"rol": "user", "metin": "\n\n".join(parcalar)}]

    sure, giris, cikis, ilk_hatalar, eksik_ilk = 0.0, 0, 0, None, []
    plan, kotu, duzeltme = None, set(), 0
    for tur in range(DUZELTME_HAKKI + 1):
        if tur and bitis_ani and time.time() > bitis_ani:
            break
        try:
            y = sor(model, TALIMAT, mesajlar, dusunme=dusunme)
        except Exception:
            if plan is None or sor is not json_sor:  # testte yarım kalan deneme sayılmaz, baştan yapılır
                raise
            break  # düzeltme isteği başarısız: eldeki planın sağlam kısmı kullanılır
        duzeltme = tur
        sure, giris, cikis = sure + y.sure, giris + y.giris_token, cikis + y.cikis_token
        try:
            plan_yeni = _coz(y.metin)
        except (ValueError, ValidationError, AttributeError, TypeError) as hata:
            hatalar, eksik = [f"JSON okunamadı: {str(hata)[:200]}"], []
        else:
            plan = plan_yeni
            hatalar, kotu = denetle(plan, ortam)
            eksik = eksik_isler(plan, ortam)
            if not soru_serbest and not plan.gunler:
                hatalar = hatalar + ["plan boş; 'gunler' doldurulmalı"]
        if ilk_hatalar is None:
            ilk_hatalar, eksik_ilk = list(hatalar), list(eksik)
        # Eksik iş bir kez hatırlatılır; model bilerek koymadıysa (uyarı yazarak) ısrar edilmez.
        sorunlar = hatalar + ([f"{k} ({ortam.isler[k]['ders']}) için planda yer yok" for k in eksik] if tur == 0 else [])
        if not sorunlar:
            break
        mesajlar = mesajlar[:1] + [
            {"rol": "model", "metin": json_ayikla(y.metin) or "{}"},
            {"rol": "user", "metin": "Plan otomatik kontrolden geçmedi:\n- " + "\n- ".join(sorunlar[:12])
             + "\nSadece bu sorunları düzelt, doğru kısımlara dokunma. Öğrenci istemediği için koymadığın iş varsa "
               "ekleme. 'cevap' yine öğrenciye seslensin, bu kontrolden bahsetme. TAMAMINI aynı JSON biçiminde döndür."}]
    if plan is None:
        raise RuntimeError("Model okunabilir bir plan üretemedi.")

    son_eksik = eksik_isler(plan, ortam, kotu)
    duzeltilenler = gorunen_duzeltmeler(
        ilk_hatalar or [], [ortam.isler[k] for k in eksik_ilk if plan.gunler and k not in son_eksik], dil) if duzeltme else []
    gunler = []
    for gi, g in sorted(enumerate(plan.gunler), key=lambda x: x[1].tarih):
        cal = []
        for ci, c in enumerate(g.calismalar):
            if (gi, ci) in kotu:
                continue
            isi = ortam.isler.get(c.is_id or "")
            cal.append({**c.model_dump(exclude={"is_id"}), "ders": _kod(c.ders), "is": isi["baslik"] if isi else None,
                        "kalan_gun": (isi["zaman"].date() - date.fromisoformat(g.tarih)).days if isi else None})
        if cal:
            gunler.append({"tarih": g.tarih, "gun": GUNLER[date.fromisoformat(g.tarih).weekday()], "yuk": g.yuk,
                           "calismalar": cal})
    return {"cevap": plan.cevap, "secenekler": plan.secenekler[:4], "gunler": gunler,
            "ileri": ileri_temizle(plan, ortam), "yeni_isler": yeni_isleri_temizle(plan, ortam),
            "takma_adlar": takma_adlari_temizle(plan.takma_adlar, takma_adlar or {}, ortam.dersler), "uyarilar": plan.uyarilar,
            "tercihler": plan.tercihler, "kisitlar": [k.model_dump() for k in plan.kisitlar],
            "durumlar": [{**d.model_dump(), "ders": _kod(d.ders)} for d in plan.durumlar
                         if d.durum != "bilinmiyor" and _kod(d.ders) in ortam.dersler],
            "kontrol": {"ilk_hatalar": ilk_hatalar or [], "ilk_eksikler": eksik_ilk,
                        "ilk_eksik_dersler": [ortam.isler[k]["ders"] for k in eksik_ilk], "duzeltme": duzeltme,
                        "atilan": len(kotu), "eksikler": son_eksik,
                        "duzeltilenler": duzeltilenler},
            "model": model.partition(":")[2], "sure": round(sure, 1), "token": {"giris": giris, "cikis": cikis}}


def _neden(hata: Exception) -> str:
    """Terminalde okunacak kısa açıklama: yoğunluk mu, kota mı, zaman aşımı mı?"""
    metin = str(hata)
    if isinstance(hata, KotaHatasi):
        gunluk = "PerDay" in metin or "per day" in metin.lower()
        return f"KOTA doldu ({'günlük' if gunluk else 'dakikalık ya da günlük'}): {metin[:220]}"
    if "503" in metin or "UNAVAILABLE" in metin:
        return "Google yoğun (503)"
    if _bulunamadi_mi(hata):
        return "model bu hesapta yok (404)"
    return f"cevap gelmedi: {type(hata).__name__} {metin[:120]}"


def _sirayla() -> list[str]:
    """Denenecek modeller. Plan uzun bir cevap olduğu için önce hızlı olan Flash-Lite'lar
    (.env'de KOC_MODELLER=a,b ile değişir), sonra varsa başka şirketin yedeği (KOC_YEDEK, ör.
    groq:openai/gpt-oss-120b), en son asistanın modelleri."""
    hizli = [m.strip() for m in os.getenv("KOC_MODELLER", "gemini-3.5-flash-lite,gemini-3.1-flash-lite").split(",")]
    yedek = os.getenv("KOC_YEDEK", "").strip()
    liste = [f"gemini:{m}" for m in hizli if m] + ([yedek] if yedek else []) + [f"gemini:{m}" for m in _modeller()]
    return list(dict.fromkeys(liste))  # tekrarları at, sırayı koru


def planla_yedekli(**kw) -> dict:
    """Uygulamanın kullandığı yol. Hepsi yoğunsa kısa bir bekleyişten sonra ikinci tur;
    kotası dolan ya da olmayan model tekrar denenmez. İlk deneme cevap vermezse sonrakiler
    daha az düşünür, böylece süre dolmadan cevap gelir."""
    bitis = time.time() + TOPLAM_SURE
    son_hata: Exception | None = None
    modeller, dusunme = _sirayla(), DUSUNME
    for bekle in (0, 6, 12):
        time.sleep(bekle)
        for model in list(modeller):
            if time.time() > bitis - 15:
                raise YogunHata(str(son_hata))
            try:
                return planla(model, bitis_ani=bitis - 40, dusunme=dusunme, **kw)
            except Exception as hata:  # noqa: BLE001
                yedek = not model.startswith("gemini:")
                if not (yedek or isinstance(hata, KotaHatasi) or _gecici_mi(hata) or _bulunamadi_mi(hata)):
                    raise
                print(f"   ↪ koç: {model} olmadı → {_neden(hata)}")
                son_hata, dusunme = hata, "LOW"
                if yedek or isinstance(hata, KotaHatasi) or _bulunamadi_mi(hata):
                    modeller.remove(model)
        if not modeller:
            break
    raise YogunHata(str(son_hata))


HAFIZA_TALIMATI = """Bir öğrenci ile çalışma koçunun sesli görüşmesinin yazısını okuyacaksın. Yazı konuşmadan çevrildiği için
küçük hatalar olabilir. Görevin, bir SONRAKİ görüşmede hatırlanması gerekenleri çıkarmak. Sadece ÖĞRENCİNİN söylediklerini al,
koçun önerilerini alma, tahmin yürütme.
- takma_adlar: öğrencinin bir derse verdiği ad ('451'e haberleşme diyorum', ya da hangi ders olduğu belliyken hep böyle
  söylemesi). Hangi ders olduğu net değilse yazma.
- durumlar: öğrencinin derste nerede olduğu: baslamadi, konu, pekistirme, soru.
- ekle: tek kısa cümlelik bilgiler: düzenli işleri ('Salı akşamları kursu var'), alışkanlıkları, nasıl konuşulmasını istediği,
  önümüzdeki günlere ait programı (göreli günleri tarihe çevir: '4 Ocak akşamı misafiri var'). Zaten bilinenleri ve günlük
  sohbeti yazma. Sağlık, aile, para gibi özel ayrıntıları yazma; gerekiyorsa sadece 'o gün çalışamaz' de.
- sil: bilinenler listesinde artık yanlış olan ya da tarihi geçen satırlar, AYNEN.
Yeni bir şey yoksa listeler boş kalsın. Sadece JSON döndür:
{"takma_adlar":[{"ders":"KOD","ad":""}],"durumlar":[{"ders":"KOD","durum":"konu"}],"ekle":[""],"sil":[""]}"""


def hafiza_cikar(dersler: list[dict], konusma: list[dict], takma_adlar: dict[str, str], bilinen: list[str],
                 dil: str = "tr", simdi: datetime | None = None) -> dict:
    """Görüşme bitince çalışır; konuşmayı yavaşlatmaz. Gemini cevap vermezse sıradaki model denenir."""
    simdi = simdi or datetime.now()
    kodlar = {_kod(d.get("kod", "")) for d in dersler}
    metin = "\n".join([
        f"Bugün: {simdi:%Y-%m-%d} {GUNLER[simdi.weekday()]}",
        "Dersler: " + "; ".join(f"{d.get('kod')} {d.get('ad', '')}" for d in dersler), takma_ad_metni(takma_adlar),
        "Bilinenler:", *([f"- {b}" for b in bilinen[:20]] or ["- yok"]), "", "GÖRÜŞME:",
        *[f"{'Koç' if k.get('rol') == 'model' else 'Öğrenci'}: {str(k.get('metin', ''))[:600]}" for k in konusma[-60:]],
        "", "'ekle' metinlerini " + ("İngilizce" if dil == "en" else "Türkçe") + " yaz."])
    son_hata: Exception | None = None
    for model in _sirayla()[:4]:
        try:
            j = json.loads(json_ayikla(json_sor(model, HAFIZA_TALIMATI, [{"rol": "user", "metin": metin}], dusunme="LOW").metin))
            plan = Plan.model_validate({
                "takma_adlar": [t for t in j.get("takma_adlar") or [] if t.get("ders") and t.get("ad")],
                "durumlar": [d for d in j.get("durumlar") or [] if d.get("ders") and d.get("durum")]})
        except Exception as hata:  # noqa: BLE001
            print(f"   ↪ hafıza: {model} olmadı → {_neden(hata)}")
            son_hata = hata
            continue

        def satirlar(alan):
            return [x.strip()[:200] for x in j.get(alan) or [] if isinstance(x, str) and x.strip()]
        return {"takma_adlar": takma_adlari_temizle(plan.takma_adlar, takma_adlar, kodlar),
                "durumlar": {_kod(d.ders): d.durum for d in plan.durumlar
                             if d.durum != "bilinmiyor" and _kod(d.ders) in kodlar},
                "ekle": [x for x in satirlar("ekle") if x not in bilinen][:8],
                "sil": [x for x in satirlar("sil") if x in bilinen]}
    raise YogunHata(str(son_hata))
