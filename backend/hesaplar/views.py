"""Hesap uç noktaları: kayıt, e-posta doğrulama, giriş, çıkış, hesap silme, yedek.

Akış:
  1. POST /api/hesap/kayit    {eposta, sifre}  -> hesap açılır, okul adresine 6 haneli kod gider
  2. POST /api/hesap/dogrula  {eposta, kod}    -> kod doğruysa hesap doğrulanır, token döner
  3. Sonraki her istekte:  Authorization: Token <token>
"""

from django.conf import settings
from django.contrib.auth import authenticate, get_user_model
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError
from django.core.mail import send_mail
from django.db import transaction
from django.utils import timezone
from rest_framework import status
from rest_framework.authtoken.models import Token
from rest_framework.decorators import api_view, permission_classes, throttle_classes
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.throttling import AnonRateThrottle

from .models import DogrulamaKodu, Profil, Yedek

User = get_user_model()


class DogrulamaKisitlamasi(AnonRateThrottle):
    """Kod isteyen uç noktalar: aynı IP saatte en fazla 10 kez (kaba kuvveti ve spam'i önler)."""

    scope = "dogrulama"


def okul_epostasi_mi(eposta: str) -> bool:
    """@iyte.edu.tr ve alt alanları (@std.iyte.edu.tr) kabul edilir."""
    if eposta.count("@") != 1:
        return False
    yerel, alan = eposta.split("@")
    kok = settings.OKUL_ALAN_ADI
    return bool(yerel) and (alan == kok or alan.endswith("." + kok))


def _kod_gonder(kullanici) -> None:
    kod = DogrulamaKodu.olustur(kullanici)
    send_mail(
        subject=f"Ders Asistanı doğrulama kodun: {kod}",
        message=(f"Doğrulama kodun: {kod}\n\n"
                 f"Kod {settings.DOGRULAMA_KODU_DAKIKA} dakika geçerli. Bu isteği sen yapmadıysan bu e-postayı yok say."),
        from_email=settings.DEFAULT_FROM_EMAIL,
        recipient_list=[kullanici.email],
    )


def _hata(mesaj: str, kod=status.HTTP_400_BAD_REQUEST) -> Response:
    return Response({"hata": mesaj}, status=kod)


def _oturum_cevabi(kullanici) -> dict:
    token, _ = Token.objects.get_or_create(user=kullanici)
    return {"token": token.key, "eposta": kullanici.email, "dogrulandi": True}


@api_view(["POST"])
@throttle_classes([DogrulamaKisitlamasi])
def kayit(request):
    eposta = (request.data.get("eposta") or "").strip().lower()
    sifre = request.data.get("sifre") or ""
    if not okul_epostasi_mi(eposta):
        return _hata("Okul e-postanla kayıt olmalısın (@std.iyte.edu.tr).")
    try:
        validate_password(sifre)
    except ValidationError as e:
        return _hata(" ".join(e.messages))

    with transaction.atomic():
        kullanici = User.objects.filter(username=eposta).first()
        if kullanici and kullanici.profil.dogrulandi:
            return _hata("Bu e-postayla zaten bir hesap var. Giriş yap.", status.HTTP_409_CONFLICT)
        if kullanici is None:
            kullanici = User.objects.create_user(username=eposta, email=eposta, password=sifre)
            Profil.objects.create(kullanici=kullanici)
        else:
            kullanici.set_password(sifre)  # doğrulanmamış hesap: yeniden kayıt şifreyi günceller
            kullanici.save(update_fields=["password"])
    _kod_gonder(kullanici)
    return Response({"mesaj": "Doğrulama kodu e-postana gönderildi."}, status=status.HTTP_201_CREATED)


@api_view(["POST"])
@throttle_classes([DogrulamaKisitlamasi])
def kodu_tekrar_gonder(request):
    eposta = (request.data.get("eposta") or "").strip().lower()
    kullanici = User.objects.filter(username=eposta).first()
    # Hesap olup olmadığını belli etmemek için her durumda aynı cevap.
    if kullanici and not kullanici.profil.dogrulandi:
        _kod_gonder(kullanici)
    return Response({"mesaj": "Hesap varsa yeni kod gönderildi."})


@api_view(["POST"])
def dogrula(request):
    eposta = (request.data.get("eposta") or "").strip().lower()
    kod = str(request.data.get("kod") or "")
    kullanici = User.objects.filter(username=eposta).first()
    son_kod = kullanici.kodlar.filter(kullanildi=False).first() if kullanici else None
    if son_kod is None or not son_kod.kontrol_et(kod):
        return _hata("Kod yanlış ya da süresi dolmuş. Yeni kod isteyebilirsin.")
    profil = kullanici.profil
    profil.dogrulandi = True
    profil.dogrulama_zamani = timezone.now()
    profil.save(update_fields=["dogrulandi", "dogrulama_zamani"])
    return Response(_oturum_cevabi(kullanici))


@api_view(["POST"])
@throttle_classes([DogrulamaKisitlamasi])
def giris(request):
    eposta = (request.data.get("eposta") or "").strip().lower()
    kullanici = authenticate(username=eposta, password=request.data.get("sifre") or "")
    if kullanici is None:
        return _hata("E-posta ya da şifre yanlış.", status.HTTP_401_UNAUTHORIZED)
    if not kullanici.profil.dogrulandi:
        _kod_gonder(kullanici)
        return _hata("Hesabın henüz doğrulanmadı. E-postana yeni kod gönderdik.", status.HTTP_403_FORBIDDEN)
    return Response(_oturum_cevabi(kullanici))


@api_view(["GET"])
@permission_classes([IsAuthenticated])
def ben(request):
    return Response({"eposta": request.user.email, "dogrulandi": request.user.profil.dogrulandi})


@api_view(["POST"])
@permission_classes([IsAuthenticated])
def cikis(request):
    Token.objects.filter(user=request.user).delete()
    return Response(status=status.HTTP_204_NO_CONTENT)


@api_view(["POST"])
@permission_classes([IsAuthenticated])
def hesabi_sil(request):
    """Şifreyle onaylanır. Hesap, token, yedek ve oylar silinir; eklediği kayıtlar anonim kalır."""
    if not request.user.check_password(request.data.get("sifre") or ""):
        return _hata("Şifre yanlış.", status.HTTP_403_FORBIDDEN)
    request.user.delete()
    return Response(status=status.HTTP_204_NO_CONTENT)


@api_view(["GET", "PUT"])
@permission_classes([IsAuthenticated])
def yedek(request):
    if request.method == "GET":
        y = Yedek.objects.filter(kullanici=request.user).first()
        return Response({"veri": y.veri, "zaman": y.zaman} if y else None)
    veri, zaman = request.data.get("veri"), request.data.get("zaman")
    if not isinstance(veri, dict) or not isinstance(zaman, int):
        return _hata("veri (nesne) ve zaman (sayı) gerekli")
    Yedek.objects.update_or_create(kullanici=request.user, defaults={"veri": veri, "zaman": zaman})
    return Response(status=status.HTTP_204_NO_CONTENT)
