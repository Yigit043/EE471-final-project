"""Syllabus okuyucu: PDF veya Excel syllabus'u Gemini'ye okutup yapılandırılmış veriye çevirir.

Çıkan veri: hoca, kitap, not ağırlıkları, hafta hafta konular, önemli tarihler.
Sadece hafta numarası verilen tarihler (ör. "Midterm: Week 8") dönem başlangıcına göre
gerçek tarihe çevrilir. Syllabus herkese açık bir ders belgesidir; kişisel veri içermez.
"""

import io
import time
from datetime import date, timedelta
from typing import Literal, Optional

from google.genai import types
from pydantic import BaseModel, Field

from .cekirdek import (DONEM_BASLANGIC, HAFTA_SAYISI, MODEL, YogunHata, _bulunamadi_mi,
                              _client_al, _gecici_mi, _modeller)


class Agirlik(BaseModel):
    tur: Literal["quiz", "vize", "final", "odev", "proje", "sunum", "lab", "katilim", "diger"] = Field(
        description="katilim = devam/derse katılım (participation, attendance); başka bir şeyse 'diger'")
    ad: Optional[str] = Field(default=None, description="Syllabus'taki adı, ör. 'Paper presentation', 'Lab reports'")
    agirlik: float = Field(description="Bu türün toplam yüzdesi, ör. 8 quiz toplam %20 ise 20")
    adet: Optional[int] = Field(default=None, description="Dönem boyunca kaç tane olduğu, belli değilse boş")


class HaftaKonusu(BaseModel):
    hafta: int = Field(description="1'den başlayan hafta numarası")
    konu: str = Field(description="O haftanın konusu, kısa")


class OnemliTarih(BaseModel):
    tur: Literal["sinav", "odev", "etkinlik"] = Field(
        description="Quiz, vize, final için 'sinav'; ödev, rapor ve proje teslimi için 'odev'; sunum ve diğerleri için 'etkinlik'")
    baslik: str = Field(description="Kısa başlık, ör. 'Vize', 'Proje teslimi', 'Quiz 3'")
    tarih: Optional[str] = Field(default=None, description="Syllabus'ta tam tarih varsa YYYY-AA-GG, yoksa boş")
    hafta: Optional[int] = Field(default=None, description="Sadece hafta yazıyorsa hafta numarası")


class Syllabus(BaseModel):
    hoca: Optional[str] = None
    kitap: Optional[str] = None
    agirliklar: list[Agirlik] = []
    haftalar: list[HaftaKonusu] = []
    tarihler: list[OnemliTarih] = []


TALIMAT = f"""Bu bir üniversite dersinin syllabus'u. İçinden şu bilgileri çıkar:
- Dersi veren öğretim üyesi ve ders kitabı (varsa).
- Not ağırlıkları: syllabus'ta ne varsa onu yaz. Türler: quiz, vize (midterm), final, ödev
  (homework/assignment/report), proje, sunum (presentation), lab, katılım (participation/attendance),
  diğer. Midterm = vize. Birden fazla vize varsa toplam ağırlığı ve adedi yaz.
  Her dersin sınavı olmak zorunda değil: sadece ödev, proje veya sunumdan oluşan derslerde
  sınav uydurma.
- Hafta hafta işlenecek konular (en fazla {HAFTA_SAYISI} hafta). Konuları kısa yaz.
- Önemli tarihler: sınavlar ve teslimler. Tam tarih yazıyorsa tarih alanına, sadece hafta yazıyorsa
  hafta alanına yaz. Akademik yıl 2026-2027 güz dönemi; yıl yazmayan tarihler eylül-aralık için 2026,
  ocak için 2027'dir.
Syllabus'ta olmayan bir şeyi uydurma; bilmediğin alanı boş bırak. Konu başlıklarını syllabus'un dilinde bırak."""


def hafta_tarihleri(hafta: int) -> tuple[date, date]:
    """Haftanın pazartesi ve cuma günü."""
    pzt = DONEM_BASLANGIC + timedelta(weeks=hafta - 1)
    return pzt, pzt + timedelta(days=4)


def _excel_metne(veri: bytes) -> str:
    import openpyxl
    kitap = openpyxl.load_workbook(io.BytesIO(veri), read_only=True, data_only=True)
    satirlar = []
    for sayfa in kitap.worksheets:
        satirlar.append(f"## {sayfa.title}")
        for satir in sayfa.iter_rows(values_only=True):
            hucreler = [str(h).strip() for h in satir if h is not None and str(h).strip()]
            if hucreler:
                satirlar.append(" | ".join(hucreler))
    return "\n".join(satirlar)[:60_000]


def oku(dosya_adi: str, veri: bytes, ders_kodu: str, ders_adi: str = "") -> dict:
    ad = dosya_adi.lower()
    if ad.endswith(".pdf"):
        icerik = types.Part.from_bytes(data=veri, mime_type="application/pdf")
    elif ad.endswith((".xlsx", ".xlsm")):
        icerik = types.Part(text="Syllabus (Excel'den metne çevrildi):\n" + _excel_metne(veri))
    elif ad.endswith(".txt"):
        icerik = types.Part(text=veri.decode("utf-8", errors="ignore")[:60_000])
    else:
        raise ValueError("Sadece PDF, Excel (.xlsx) veya metin (.txt) dosyası okunabilir.")

    ayar = types.GenerateContentConfig(
        response_mime_type="application/json",
        response_schema=Syllabus,
        http_options=types.HttpOptions(timeout=90_000),  # PDF okumak sohbetten uzun sürebilir
    )
    basla, son_hata = time.time(), None
    for model in _modeller():
        try:
            yanit = _client_al().models.generate_content(
                model=model,
                contents=[f"Ders: {ders_kodu} {ders_adi}".strip(), icerik, TALIMAT],
                config=ayar,
            )
        except Exception as hata:  # noqa: BLE001
            if _gecici_mi(hata) or (_bulunamadi_mi(hata) and model != MODEL):
                print(f"   ↪ {model} kullanılamadı, sıradaki model")
                son_hata = hata
                continue
            raise
        sonuc: Syllabus = yanit.parsed if isinstance(yanit.parsed, Syllabus) else Syllabus.model_validate_json(yanit.text)
        return _zenginlestir(sonuc, model, round(time.time() - basla, 1))
    raise YogunHata(str(son_hata))


def _zenginlestir(s: Syllabus, model: str, sure: float) -> dict:
    """Haftalara tarih aralığı ekler, sadece hafta verilen tarihleri gerçek tarihe çevirir."""
    haftalar = []
    for h in sorted(s.haftalar, key=lambda x: x.hafta):
        if not 1 <= h.hafta <= HAFTA_SAYISI:
            continue
        pzt, cuma = hafta_tarihleri(h.hafta)
        haftalar.append({"hafta": h.hafta, "konu": h.konu, "baslangic": pzt.isoformat(), "bitis": cuma.isoformat()})

    tarihler = []
    for t in s.tarihler:
        gun, tahmini = None, False
        if t.tarih:
            try:
                gun = date.fromisoformat(t.tarih)
            except ValueError:
                gun = None
        if gun is None and t.hafta and 1 <= t.hafta <= HAFTA_SAYISI:
            gun, tahmini = hafta_tarihleri(t.hafta)[0], True  # haftanın pazartesi
        if gun is None:
            continue
        tarihler.append({"tur": t.tur, "baslik": t.baslik, "tarih": gun.isoformat(),
                         "hafta": t.hafta, "tahmini": tahmini})
    tarihler.sort(key=lambda x: x["tarih"])

    return {
        "hoca": s.hoca, "kitap": s.kitap,
        "agirliklar": [a.model_dump() for a in s.agirliklar],
        "haftalar": haftalar, "tarihler": tarihler,
        "donem": {"baslangic": DONEM_BASLANGIC.isoformat(), "hafta_sayisi": HAFTA_SAYISI},
        "model": model, "sure": sure,
    }
