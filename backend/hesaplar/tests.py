import re

from django.core import mail
from django.test import TestCase, override_settings
from rest_framework.test import APIClient

from .views import okul_epostasi_mi

KISITSIZ = {"DEFAULT_THROTTLE_CLASSES": [], "DEFAULT_THROTTLE_RATES": {"dogrulama": None, "asistan": None,
                                                                        "anon": None, "user": None},
            "DEFAULT_AUTHENTICATION_CLASSES": ["rest_framework.authentication.TokenAuthentication"]}


def kod_bul() -> str:
    return re.search(r"\b(\d{6})\b", mail.outbox[-1].subject).group(1)


class OkulEpostasiTesti(TestCase):
    def test_alan_adlari(self):
        self.assertTrue(okul_epostasi_mi("ali@std.iyte.edu.tr"))
        self.assertTrue(okul_epostasi_mi("hoca@iyte.edu.tr"))
        self.assertFalse(okul_epostasi_mi("ali@gmail.com"))
        self.assertFalse(okul_epostasi_mi("ali@sahteiyte.edu.tr"))
        self.assertFalse(okul_epostasi_mi("@std.iyte.edu.tr"))


@override_settings(REST_FRAMEWORK=KISITSIZ)
class DogrulamaAkisiTesti(TestCase):
    def setUp(self):
        self.c = APIClient()

    def test_kayit_dogrulama_giris(self):
        r = self.c.post("/api/hesap/kayit", {"eposta": "Ali@std.iyte.edu.tr", "sifre": "gizli123"}, format="json")
        self.assertEqual(r.status_code, 201)
        self.assertEqual(len(mail.outbox), 1)
        # Doğrulanmadan giriş yok
        r = self.c.post("/api/hesap/giris", {"eposta": "ali@std.iyte.edu.tr", "sifre": "gizli123"}, format="json")
        self.assertEqual(r.status_code, 403)
        r = self.c.post("/api/hesap/dogrula", {"eposta": "ali@std.iyte.edu.tr", "kod": kod_bul()}, format="json")
        self.assertEqual(r.status_code, 200)
        self.assertIn("token", r.data)
        r = self.c.post("/api/hesap/giris", {"eposta": "ali@std.iyte.edu.tr", "sifre": "gizli123"}, format="json")
        self.assertEqual(r.status_code, 200)

    def test_okul_disi_eposta_reddedilir(self):
        r = self.c.post("/api/hesap/kayit", {"eposta": "ali@gmail.com", "sifre": "gizli123"}, format="json")
        self.assertEqual(r.status_code, 400)
        self.assertEqual(len(mail.outbox), 0)

    def test_yanlis_kod_ve_deneme_hakki(self):
        self.c.post("/api/hesap/kayit", {"eposta": "ali@std.iyte.edu.tr", "sifre": "gizli123"}, format="json")
        dogru = kod_bul()
        yanlis = "000000" if dogru != "000000" else "111111"
        for _ in range(5):
            r = self.c.post("/api/hesap/dogrula", {"eposta": "ali@std.iyte.edu.tr", "kod": yanlis}, format="json")
            self.assertEqual(r.status_code, 400)
        # 5 yanlış denemeden sonra doğru kod da kabul edilmez
        r = self.c.post("/api/hesap/dogrula", {"eposta": "ali@std.iyte.edu.tr", "kod": dogru}, format="json")
        self.assertEqual(r.status_code, 400)
