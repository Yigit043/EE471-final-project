"""Ortak kayıt uç noktaları.

GET    /api/kayitlar?dersler=EE451,EE333   seçili derslerin kayıtları (gizlenenler ve bitenler hariç)
POST   /api/kayitlar                        yeni kayıt (doğrulanmış öğrenci)
GET    /api/kayitlar/<id>                   tek kayıt
DELETE /api/kayitlar/<id>                   sadece ekleyen silebilir
POST   /api/kayitlar/<id>/onayla | itiraz | oyu-geri-al
POST   /api/kayitlar/<id>/bildir            {neden}
PUT    /api/derslerim                       {dersler: [...]}  programdaki dersler (eşik için)
"""

import hashlib
import hmac
from datetime import timedelta

from django.conf import settings
from django.db import transaction
from django.shortcuts import get_object_or_404
from django.utils import timezone
from django.utils.dateparse import parse_datetime
from rest_framework import status
from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import BasePermission, IsAuthenticated
from rest_framework.response import Response

from .models import Bildirim, DersUyeligi, Kayit, Oy


class DogrulanmisOgrenci(BasePermission):
    message = "Bu işlem için okul e-postanla doğrulanmış olmalısın."

    def has_permission(self, request, view):
        u = request.user
        return bool(u and u.is_authenticated and hasattr(u, "profil") and u.profil.dogrulandi)


def _anonim_kimlik(kullanici_id) -> str:
    """Ekleyeni göstermeden engelleme yapılabilsin diye: kişiye özel ama geri çözülemeyen kısa kimlik."""
    if kullanici_id is None:
        return ""
    return hmac.new(settings.SECRET_KEY.encode(), str(kullanici_id).encode(), hashlib.sha256).hexdigest()[:12]


def _json(k: Kayit, kullanici, esikler: dict) -> dict:
    esik = esikler.setdefault(k.ders_kodu, DersUyeligi.esik(k.ders_kodu))
    onay, itiraz = k.sayilar()
    benim = next((o.tur for o in k.oylar.all() if kullanici.is_authenticated and o.kullanici_id == kullanici.id), None)
    return {
        "id": str(k.id),
        "tur": k.tur,
        "dersKodu": k.ders_kodu,
        "baslik": k.baslik,
        "aciklama": k.aciklama,
        "tarih": timezone.localtime(k.tarih).isoformat(),
        "bitis": timezone.localtime(k.bitis).isoformat() if k.bitis else None,
        "esik": esik,
        "onaySayisi": onay,
        "itirazSayisi": itiraz,
        "benimOyum": benim,
        "benimMi": kullanici.is_authenticated and k.olusturan_id == kullanici.id,
        "olusturan": _anonim_kimlik(k.olusturan_id),
        "yoneticiOnayli": k.yonetici_onayladi,
        "durum": k.durum(esik),
    }


def _dersler(metin: str) -> list[str]:
    return sorted({d.strip().upper() for d in metin.split(",") if d.strip()})[:30]


@api_view(["GET", "POST"])
def kayitlar(request):
    if request.method == "GET":
        dersler = _dersler(request.query_params.get("dersler", ""))
        sorgu = Kayit.objects.filter(ders_kodu__in=dersler).prefetch_related("oylar")
        esikler: dict = {}
        sonuc = [_json(k, request.user, esikler) for k in sorgu if k.gosterilsin_mi()]
        return Response([k for k in sonuc if k["durum"] != "gizli"])

    if not DogrulanmisOgrenci().has_permission(request, None):
        return Response({"hata": DogrulanmisOgrenci.message}, status=status.HTTP_403_FORBIDDEN)
    d = request.data
    tur, ders = d.get("tur"), (d.get("dersKodu") or "").strip().upper()
    baslik = (d.get("baslik") or "").strip()
    tarih = parse_datetime(d.get("tarih") or "")
    bitis = parse_datetime(d.get("bitis") or "") if d.get("bitis") else None
    if tur not in Kayit.Tur.values or not ders or not baslik or tarih is None:
        return Response({"hata": "tur, dersKodu, baslik ve tarih gerekli"}, status=status.HTTP_400_BAD_REQUEST)
    if timezone.is_naive(tarih):
        tarih = timezone.make_aware(tarih)
    if bitis is not None and timezone.is_naive(bitis):
        bitis = timezone.make_aware(bitis)
    if tarih < timezone.now() - timedelta(days=1):
        return Response({"hata": "Tarih geçmişte olamaz."}, status=status.HTTP_400_BAD_REQUEST)
    with transaction.atomic():
        k = Kayit.objects.create(tur=tur, ders_kodu=ders, baslik=baslik[:120],
                                 aciklama=(d.get("aciklama") or "")[:1000], tarih=tarih, bitis=bitis,
                                 olusturan=request.user)
        Oy.objects.create(kayit=k, kullanici=request.user, tur=Oy.Tur.ONAY)  # ekleyen ilk onay
        DersUyeligi.objects.get_or_create(kullanici=request.user, ders_kodu=ders)
    return Response(_json(k, request.user, {}), status=status.HTTP_201_CREATED)


@api_view(["GET", "DELETE"])
def kayit(request, kayit_id):
    k = get_object_or_404(Kayit.objects.prefetch_related("oylar"), id=kayit_id)
    if request.method == "GET":
        return Response(_json(k, request.user, {}))
    if not request.user.is_authenticated or k.olusturan_id != request.user.id:
        return Response({"hata": "Sadece kaydı ekleyen silebilir."}, status=status.HTTP_403_FORBIDDEN)
    k.delete()
    return Response(status=status.HTTP_204_NO_CONTENT)


def _oyla(request, kayit_id, tur):
    k = get_object_or_404(Kayit, id=kayit_id)
    if tur is None:
        Oy.objects.filter(kayit=k, kullanici=request.user).delete()
    else:
        Oy.objects.update_or_create(kayit=k, kullanici=request.user, defaults={"tur": tur})
    k = Kayit.objects.prefetch_related("oylar").get(id=k.id)
    return Response(_json(k, request.user, {}))


@api_view(["POST"])
@permission_classes([DogrulanmisOgrenci])
def onayla(request, kayit_id):
    return _oyla(request, kayit_id, Oy.Tur.ONAY)


@api_view(["POST"])
@permission_classes([DogrulanmisOgrenci])
def itiraz(request, kayit_id):
    return _oyla(request, kayit_id, Oy.Tur.ITIRAZ)


@api_view(["POST"])
@permission_classes([DogrulanmisOgrenci])
def oyu_geri_al(request, kayit_id):
    return _oyla(request, kayit_id, None)


@api_view(["POST"])
@permission_classes([IsAuthenticated])
def bildir(request, kayit_id):
    k = get_object_or_404(Kayit, id=kayit_id)
    neden = (request.data.get("neden") or "").strip()[:300]
    if not neden:
        return Response({"hata": "neden gerekli"}, status=status.HTTP_400_BAD_REQUEST)
    Bildirim.objects.create(kayit=k, kullanici=request.user, neden=neden)
    return Response(status=status.HTTP_201_CREATED)


@api_view(["PUT"])
@permission_classes([IsAuthenticated])
def derslerim(request):
    dersler = [str(d).strip().upper() for d in (request.data.get("dersler") or []) if str(d).strip()][:30]
    with transaction.atomic():
        DersUyeligi.objects.filter(kullanici=request.user).exclude(ders_kodu__in=dersler).delete()
        for d in dersler:
            DersUyeligi.objects.get_or_create(kullanici=request.user, ders_kodu=d)
    return Response({"dersler": dersler})
