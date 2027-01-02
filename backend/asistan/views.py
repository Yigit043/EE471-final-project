"""Yapay zekâ uç noktaları (Gemini). Anahtar sadece sunucuda, .env dosyasında durur.

POST /api/asistan   {mesaj, gecmis, veri}  -> {cevap, oneriler, araclar, model, sure}
POST /api/koc       {mesaj, veri, sohbet, durumlar, ...} -> koçun cevabı ve gün gün plan
POST /api/syllabus  multipart: dosya, ders_kodu, ders_adi -> hafta hafta konular, tarihler, ağırlıklar

Asistan hesap istemez: öğrencinin kişisel verisi her istekte telefondan gelir, sunucuda saklanmaz.
"""

from rest_framework import status
from rest_framework.decorators import api_view, parser_classes, throttle_classes
from rest_framework.parsers import FormParser, JSONParser, MultiPartParser
from rest_framework.response import Response
from rest_framework.throttling import AnonRateThrottle

from . import canli, koc, syllabus_okuyucu
from .cekirdek import MODEL, YogunHata, cevapla

YOGUN = "Asistan şu an çok yoğun. Birkaç saniye sonra tekrar dener misin?"


class AsistanKisitlamasi(AnonRateThrottle):
    """Gemini kotasını korumak için: aynı kişi dakikada en fazla 20 soru."""

    scope = "asistan"


@api_view(["GET"])
def saglik(request):
    return Response({"durum": "ok", "model": MODEL})


@api_view(["POST"])
@throttle_classes([AsistanKisitlamasi])
def asistan(request):
    mesaj = (request.data.get("mesaj") or "").strip()
    if not mesaj:
        return Response({"hata": "mesaj boş olamaz"}, status=status.HTTP_400_BAD_REQUEST)
    if len(mesaj) > 1000:
        return Response({"hata": "mesaj çok uzun"}, status=status.HTTP_400_BAD_REQUEST)
    try:
        sonuc = cevapla(mesaj, request.data.get("gecmis") or [], request.data.get("veri") or {})
    except YogunHata:
        return Response({"hata": YOGUN}, status=status.HTTP_503_SERVICE_UNAVAILABLE)
    except Exception as hata:  # noqa: BLE001
        print("Asistan hatası:", hata)
        return Response({"hata": str(hata)}, status=status.HTTP_502_BAD_GATEWAY)
    print(f"Soru: {mesaj!r} → {sonuc['araclar']} · öneri: {len(sonuc['oneriler'])} · {sonuc['model']} · {sonuc['sure']} sn")
    return Response(sonuc)


@api_view(["POST"])
@parser_classes([MultiPartParser, FormParser, JSONParser])
@throttle_classes([AsistanKisitlamasi])
def syllabus(request):
    dosyalar = request.FILES.getlist("dosya")
    kod = (request.data.get("ders_kodu") or "").strip()
    if not dosyalar or not kod:
        return Response({"hata": "dosya ve ders_kodu gerekli"}, status=status.HTTP_400_BAD_REQUEST)
    if len(dosyalar) > 5:
        return Response({"hata": "En fazla 5 fotoğraf yüklenebilir."}, status=status.HTTP_400_BAD_REQUEST)
    if sum(d.size for d in dosyalar) > 14 * 1024 * 1024:  # Gemini isteği 20 MB'ı geçemez
        return Response({"hata": "Dosyalar toplam en fazla 14 MB olabilir."}, status=status.HTTP_400_BAD_REQUEST)
    try:
        sonuc = syllabus_okuyucu.oku([(d.name or "", d.read()) for d in dosyalar], kod, request.data.get("ders_adi", ""))
    except ValueError as hata:
        return Response({"hata": str(hata)}, status=status.HTTP_400_BAD_REQUEST)
    except YogunHata:
        return Response({"hata": YOGUN}, status=status.HTTP_503_SERVICE_UNAVAILABLE)
    except Exception as hata:  # noqa: BLE001
        print("Syllabus hatası:", hata)
        return Response({"hata": str(hata)}, status=status.HTTP_502_BAD_GATEWAY)
    print(f"Syllabus: {kod} · {len(sonuc['haftalar'])} hafta · {len(sonuc['basliklar'])} başlık · {len(sonuc['tarihler'])} tarih · {sonuc['model']} · {sonuc['sure']} sn")
    return Response(sonuc)


@api_view(["POST"])
@throttle_classes([AsistanKisitlamasi])
def calisma_kocu(request):
    d = request.data
    mesaj = (d.get("mesaj") or "").strip()
    veri = d.get("veri") or {}
    if len(mesaj) > 1000:
        return Response({"hata": "mesaj çok uzun"}, status=status.HTTP_400_BAD_REQUEST)
    if not veri.get("dersler"):
        return Response({"hata": "Önce derslerini seçmelisin."}, status=status.HTTP_400_BAD_REQUEST)
    try:
        sonuc = koc.planla_yedekli(
            veri=veri, mesaj=mesaj, sohbet=d.get("sohbet") or [], tercihler=d.get("tercihler") or [],
            durumlar=d.get("durumlar") or {}, onceki=d.get("onceki") or [],
            yapilanlar=d.get("yapilanlar") or [], dil=d.get("dil") or "tr",
            takma_adlar=d.get("takma_adlar") or {})
    except YogunHata:
        return Response({"hata": YOGUN}, status=status.HTTP_503_SERVICE_UNAVAILABLE)
    except Exception as hata:  # noqa: BLE001
        print("Koç hatası:", hata)
        return Response({"hata": "Plan hazırlanamadı. Tekrar dener misin?"}, status=status.HTTP_502_BAD_GATEWAY)
    k = sonuc["kontrol"]
    print(f"Koç: {len(sonuc['gunler']) or 'plan yok, sohbet'}{' günlük plan' if sonuc['gunler'] else ''} · ilk denemede {len(k['ilk_hatalar'])} hata · "
          f"{k['duzeltme']} düzeltme · {k['atilan']} atılan · {sonuc['model']} · {sonuc['sure']} sn")
    for h in k["ilk_hatalar"]:
        print("   ✗", h)
    return Response(sonuc)


@api_view(["POST"])
@throttle_classes([AsistanKisitlamasi])
def canli_oturum(request):
    """Sesli koç için kısa ömürlü jeton. Ses bu sunucudan geçmez."""
    d = request.data
    if not (d.get("veri") or {}).get("dersler"):
        return Response({"hata": "Önce derslerini seçmelisin."}, status=status.HTTP_400_BAD_REQUEST)
    try:
        sonuc = canli.oturum_ac(d["veri"], onceki=d.get("onceki") or [], durumlar=d.get("durumlar") or {},
                                tercihler=d.get("tercihler") or [], dil=d.get("dil") or "tr", sira=int(d.get("sira") or 0),
                                takma_adlar=d.get("takma_adlar") or {})
    except Exception as hata:  # noqa: BLE001
        print("Sesli koç hatası:", hata)
        return Response({"hata": "Sesli görüşme başlatılamadı."}, status=status.HTTP_502_BAD_GATEWAY)
    print(f"Sesli koç: {sonuc['model']} için jeton verildi")
    return Response(sonuc)


@api_view(["POST"])
@throttle_classes([AsistanKisitlamasi])
def koc_hafiza(request):
    """Biten sesli görüşmeden hatırlanması gerekenleri çıkarır. Konuşma sunucuda saklanmaz."""
    d = request.data
    try:
        sonuc = koc.hafiza_cikar(d.get("dersler") or [], d.get("konusma") or [], d.get("takma_adlar") or {},
                                 d.get("tercihler") or [], d.get("dil") or "tr")
    except Exception as hata:  # noqa: BLE001
        print("Koç hafıza hatası:", hata)
        return Response({"hata": "Konuşma kaydedilemedi."}, status=status.HTTP_502_BAD_GATEWAY)
    print(f"Koç hafızası: {sonuc}")
    return Response(sonuc)
