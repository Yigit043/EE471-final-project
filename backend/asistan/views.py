"""Yapay zekâ uç noktaları (Gemini). Anahtar sadece sunucuda, .env dosyasında durur.

POST /api/asistan   {mesaj, gecmis, veri}  -> {cevap, oneriler, araclar, model, sure}
POST /api/syllabus  multipart: dosya, ders_kodu, ders_adi -> hafta hafta konular, tarihler, ağırlıklar

Asistan hesap istemez: öğrencinin kişisel verisi her istekte telefondan gelir, sunucuda saklanmaz.
"""

from rest_framework import status
from rest_framework.decorators import api_view, parser_classes, throttle_classes
from rest_framework.parsers import FormParser, JSONParser, MultiPartParser
from rest_framework.response import Response
from rest_framework.throttling import AnonRateThrottle

from . import syllabus_okuyucu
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
    dosya = request.FILES.get("dosya")
    kod = (request.data.get("ders_kodu") or "").strip()
    if dosya is None or not kod:
        return Response({"hata": "dosya ve ders_kodu gerekli"}, status=status.HTTP_400_BAD_REQUEST)
    if dosya.size > 10 * 1024 * 1024:
        return Response({"hata": "Dosya en fazla 10 MB olabilir."}, status=status.HTTP_400_BAD_REQUEST)
    try:
        sonuc = syllabus_okuyucu.oku(dosya.name or "", dosya.read(), kod, request.data.get("ders_adi", ""))
    except ValueError as hata:
        return Response({"hata": str(hata)}, status=status.HTTP_400_BAD_REQUEST)
    except YogunHata:
        return Response({"hata": YOGUN}, status=status.HTTP_503_SERVICE_UNAVAILABLE)
    except Exception as hata:  # noqa: BLE001
        print("Syllabus hatası:", hata)
        return Response({"hata": str(hata)}, status=status.HTTP_502_BAD_GATEWAY)
    print(f"Syllabus: {kod} · {len(sonuc['haftalar'])} hafta · {len(sonuc['tarihler'])} tarih · {sonuc['model']} · {sonuc['sure']} sn")
    return Response(sonuc)
