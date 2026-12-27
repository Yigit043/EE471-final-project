from django.test import TestCase, override_settings

from hesaplar.tests import KISITSIZ

from .cekirdek import Araclar


class AracTesti(TestCase):
    """Gemini'ye bağlanmadan araçların kendisini test eder."""

    def setUp(self):
        self.a = {f.__name__: f for f in Araclar({
            "dersler": [{"kod": "EE333", "ad": "EM Waves"}],
            "notlar": {"EE333": [{"ad": "Vize", "agirlik": 40, "not": 60}, {"ad": "Final", "agirlik": 60, "not": None}]},
        }).hepsi()}

    def test_not_hesabi(self):
        r = self.a["not_hesapla"]("ee 333", 70)
        self.assertEqual(r["gereken_not"], 76.7)

    def test_bilinmeyen_ders(self):
        self.assertIn("hata", self.a["kayit_oner"]("EE999", "odev", "x", "2030-01-01"))


@override_settings(REST_FRAMEWORK=KISITSIZ)
class UcNoktaTesti(TestCase):
    def test_bos_mesaj(self):
        self.assertEqual(self.client.post("/api/asistan", {}, content_type="application/json").status_code, 400)

    def test_saglik(self):
        self.assertEqual(self.client.get("/api/saglik").json()["durum"], "ok")
