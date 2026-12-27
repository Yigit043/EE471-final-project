from datetime import timedelta

from django.contrib.auth import get_user_model
from django.db import IntegrityError
from django.test import TestCase, override_settings
from django.utils import timezone
from rest_framework.authtoken.models import Token
from rest_framework.test import APIClient

from hesaplar.models import Profil
from hesaplar.tests import KISITSIZ

from .models import DersUyeligi, Kayit, Oy, onay_esigi_hesapla

User = get_user_model()


def ogrenci(ad: str, dogrulandi: bool = True) -> APIClient:
    u = User.objects.create_user(username=f"{ad}@std.iyte.edu.tr", email=f"{ad}@std.iyte.edu.tr", password="gizli123")
    Profil.objects.create(kullanici=u, dogrulandi=dogrulandi)
    c = APIClient()
    c.credentials(HTTP_AUTHORIZATION="Token " + Token.objects.create(user=u).key)
    c.kullanici = u
    return c


class EsikTesti(TestCase):
    def test_sinirlar(self):
        self.assertEqual([onay_esigi_hesapla(n) for n in (1, 15, 16, 40, 41, 80, 81)], [2, 2, 3, 3, 4, 4, 5])


@override_settings(REST_FRAMEWORK=KISITSIZ)
class KayitAkisiTesti(TestCase):
    def setUp(self):
        self.ali, self.ayse, self.can = ogrenci("ali"), ogrenci("ayse"), ogrenci("can")
        self.tarih = (timezone.now() + timedelta(days=3)).isoformat()

    def ekle(self, c=None, **ek):
        veri = {"tur": "odev", "dersKodu": "ee451", "baslik": "3. ödev", "tarih": self.tarih, **ek}
        return (c or self.ali).post("/api/kayitlar", veri, format="json")

    def test_ekleyen_ilk_onay_ve_kesinlesme(self):
        r = self.ekle()
        self.assertEqual(r.status_code, 201)
        self.assertEqual(r.data["dersKodu"], "EE451")
        self.assertEqual((r.data["onaySayisi"], r.data["esik"], r.data["durum"]), (1, 2, "bekliyor"))
        r = self.ayse.post(f"/api/kayitlar/{r.data['id']}/onayla")
        self.assertEqual((r.data["onaySayisi"], r.data["durum"]), (2, "kesin"))

    def test_iki_kez_onay_tek_sayilir(self):
        kid = self.ekle().data["id"]
        self.ayse.post(f"/api/kayitlar/{kid}/onayla")
        r = self.ayse.post(f"/api/kayitlar/{kid}/onayla")
        self.assertEqual(r.data["onaySayisi"], 2)

    def test_veritabani_cift_oya_izin_vermez(self):
        kid = self.ekle().data["id"]
        with self.assertRaises(IntegrityError):
            Oy.objects.create(kayit_id=kid, kullanici=self.ali.kullanici, tur=Oy.Tur.ONAY)

    def test_itirazla_gizlenir(self):
        kid = self.ekle().data["id"]
        self.ayse.post(f"/api/kayitlar/{kid}/itiraz")
        self.can.post(f"/api/kayitlar/{kid}/itiraz")
        r = self.ayse.get("/api/kayitlar?dersler=EE451")
        self.assertEqual(r.data, [])

    def test_dogrulanmamis_ekleyemez(self):
        r = self.ekle(ogrenci("yeni", dogrulandi=False))
        self.assertEqual(r.status_code, 403)
        r = APIClient().post("/api/kayitlar", {}, format="json")
        self.assertEqual(r.status_code, 403)

    def test_sadece_ekleyen_siler(self):
        kid = self.ekle().data["id"]
        self.assertEqual(self.ayse.delete(f"/api/kayitlar/{kid}").status_code, 403)
        self.assertEqual(self.ali.delete(f"/api/kayitlar/{kid}").status_code, 204)

    def test_ekleyen_gizli_kalir(self):
        r = self.ayse.get(f"/api/kayitlar/{self.ekle().data['id']}")
        self.assertNotIn("ali", str(r.data))
        self.assertFalse(r.data["benimMi"])

    def test_esik_ders_uyeligine_gore(self):
        for i in range(20):
            DersUyeligi.objects.create(kullanici=ogrenci(f"o{i}").kullanici, ders_kodu="EE451")
        self.assertEqual(self.ekle().data["esik"], 3)

    def test_yonetici_onayi_kesinlestirir(self):
        kid = self.ekle().data["id"]
        Kayit.objects.filter(id=kid).update(yonetici_onayladi=True)
        r = self.ayse.get(f"/api/kayitlar/{kid}")
        self.assertEqual((r.data["onaySayisi"], r.data["durum"]), (1, "kesin"))

    def test_gecmis_tarih_reddedilir(self):
        r = self.ekle(tarih=(timezone.now() - timedelta(days=5)).isoformat())
        self.assertEqual(r.status_code, 400)

    def test_derslerim(self):
        self.ali.put("/api/derslerim", {"dersler": ["ee451", "EE333"]}, format="json")
        self.ali.put("/api/derslerim", {"dersler": ["EE333"]}, format="json")
        self.assertEqual(list(DersUyeligi.objects.filter(kullanici=self.ali.kullanici).values_list("ders_kodu", flat=True)),
                         ["EE333"])
