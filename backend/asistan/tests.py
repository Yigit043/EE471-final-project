import json
from unittest.mock import patch

from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import TestCase, override_settings

from hesaplar.tests import KISITSIZ

from . import canli, koc, syllabus_okuyucu
from .cekirdek import Araclar
from .management.commands import karsilastir
from .saglayicilar import KotaHatasi, Yanit, json_ayikla
from .senaryolar import SENARYOLAR, SIMDI, puanla, veri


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


def _c(ders="EE451", asama="konu", is_id="i1", ne="ders notunu oku"):
    return {"ders": ders, "asama": asama, "is_id": is_id, "ne": ne}


def _g(tarih, *calismalar, yuk="orta"):
    return {"tarih": tarih, "yuk": yuk, "calismalar": list(calismalar)}


def _plan(*gunler, **ek):
    return json.dumps({"cevap": "ok", "gunler": list(gunler), **ek})


SAL, CMT = "2026-11-10", "2026-11-14"
I2 = _c("EE471", "teslim", "i2")


class KocTesti(TestCase):
    """LLM'in yerine sahte cevap koyup denetleme ve düzeltme döngüsünü test eder."""

    def setUp(self):
        # i1 = EE451 ödevi (13 Kasım), i2 = EE471 projesi (15 Kasım)
        self.veri = veri(SENARYOLAR[0])

    def kos(self, *cevaplar, **ek):
        with patch.object(koc, "json_sor", side_effect=[Yanit(c, 1.0) for c in cevaplar]) as sahte:
            return koc.planla("gemini:x", self.veri, "planla", simdi=SIMDI, **ek), sahte

    def hatalar(self, *gunler, durumlar=None, **ek):
        return " ".join(koc.denetle(koc._coz(_plan(*gunler, **ek)), koc.Ortam(self.veri, SIMDI, durumlar))[0])

    def test_dogru_plan(self):
        self.assertEqual(self.hatalar(_g(SAL, _c())), "")

    def test_konu_bilinmeden_soru_cozumu_olmaz(self):
        soru = _c("EE333", "soru", None)
        self.assertIn("daha başlamadı", self.hatalar(_g(SAL, soru), durumlar={"EE333": "baslamadi"}))
        self.assertEqual(self.hatalar(_g(SAL, _c("EE333", "baslangic", None)), _g("2026-11-11", soru),
                                      durumlar={"EE333": "baslamadi"}), "")
        self.assertEqual(self.hatalar(_g(SAL, soru), durumlar={"EE333": "soru"}), "")

    def test_kurallar(self):
        self.assertIn("tarihinden sonra", self.hatalar(_g(CMT, _c())))
        self.assertIn("derslerinde yok", self.hatalar(_g(SAL, _c("EE999", is_id=None))))
        self.assertIn("saat verme", self.hatalar(_g(SAL, _c(ne="18:00'de başla"))))
        self.assertIn("çalışamayacağını", self.hatalar(_g(SAL, _c()), kisitlar=[{"tarih": SAL}]))
        self.assertIn("'hafif' olmalı", self.hatalar(_g(SAL, _c()), kisitlar=[{"tarih": SAL, "tur": "az"}]))
        self.assertIn("plan dışı gün", self.hatalar(_g("2026-11-20", _c(is_id=None))))
        dort = [_c(d, is_id=None) for d in ("EE451", "EE471", "EE333", "MTH454")]
        self.assertIn("en fazla 3 ders", self.hatalar(_g(SAL, *dort)))

    def test_soru_sorunca_plan_istenmez(self):
        r, sahte = self.kos(json.dumps({"cevap": "Başladın mı?", "secenekler": ["Evet", ""], "gunler": []}))
        self.assertEqual((sahte.call_count, r["gunler"], r["secenekler"]), (1, [], ["Evet"]))

    def test_kendini_duzeltir(self):
        r, sahte = self.kos(_plan(_g(CMT, _c(), I2)), _plan(_g(SAL, _c(), I2)))
        self.assertEqual(sahte.call_count, 2)
        self.assertIn("tarihinden sonra", sahte.call_args[0][2][-1]["metin"])
        self.assertEqual((len(r["gunler"][0]["calismalar"]), r["kontrol"]["duzeltme"], r["kontrol"]["atilan"]), (2, 1, 0))

    def test_duzeltilenler_ekranda(self):
        ilk, son = _plan(_g(CMT, _c())), _plan(_g(SAL, _c(), I2))
        r, _ = self.kos(ilk, son)
        self.assertEqual(r["kontrol"]["duzeltilenler"], [
            "EE451: Çalışmayı teslim ya da sınav tarihinden sonraya koymuştu", "EE471: 'Mini project 3' unutulmuştu"])
        self.assertIn("It forgot", self.kos(ilk, son, dil="en")[0]["kontrol"]["duzeltilenler"][1])
        self.assertEqual(self.kos(son)[0]["kontrol"]["duzeltilenler"], [])

    def test_her_hatanin_gorunen_hali_var(self):
        """denetle() içine yeni bir kural eklenirse ekran metni de eklensin."""
        soru, dort = _c("EE333", "soru", None), [_c(d, is_id=None) for d in ("EE451", "EE471", "EE333", "MTH454")]
        for gun, ek in [(_g(CMT, _c()), {}), (_g(SAL, _c("EE999", is_id=None)), {}), (_g(SAL, _c(ne="18:00'de")), {}),
                        (_g(SAL, _c()), {"kisitlar": [{"tarih": SAL}]}), (_g(SAL, *dort), {}), (_g("2026-11-20", _c()), {}),
                        (_g(SAL, _c()), {"kisitlar": [{"tarih": SAL, "tur": "az"}]}), (_g(SAL, _c(is_id="i9")), {}),
                        (_g(SAL, soru), {"durumlar": [{"ders": "EE333", "durum": "baslamadi"}]})]:
            hatalar = koc.denetle(koc._coz(_plan(gun, **ek)), koc.Ortam(self.veri, SIMDI))[0]
            self.assertTrue(hatalar and koc.gorunen_duzeltmeler(hatalar, [], "tr"), hatalar)

    def test_duzelmeyen_satir_atilir(self):
        kotu = _plan(_g(CMT, _c(), I2))
        r, sahte = self.kos(kotu, kotu, kotu)
        self.assertEqual(sahte.call_count, 3)
        self.assertEqual([c["ders"] for c in r["gunler"][0]["calismalar"]], ["EE471"])

    def test_bozuk_json_sonra_dogru(self):
        r, _ = self.kos("üzgünüm", "```json\n" + _plan(_g(SAL, _c(), I2)) + "\n```")
        self.assertEqual(len(r["gunler"]), 1)

    def test_ileri_ve_yeni_is(self):
        r, _ = self.kos(_plan(
            _g(SAL, _c(), I2),
            ileri=[{"baslangic": "2026-11-14", "bitis": "2026-11-20", "ders": "EE333", "ne": "konular"},
                   {"baslangic": "x", "bitis": "y", "ders": "EE333", "ne": "bozuk"}],
            yeni_isler=[{"ders": "EE333", "tur": "sinav", "baslik": "Final", "tarih": "2026-11-21"},
                        {"ders": "EE451", "tur": "odev", "baslik": "zaten var", "tarih": "2026-11-13"}]))
        self.assertEqual([(i["baslangic"], i["bitis"]) for i in r["ileri"]], [("2026-11-16", "2026-11-20")])
        self.assertEqual([y["ders"] for y in r["yeni_isler"]], ["EE333"])

    def test_yedek_model(self):
        cagri = []

        def sahte(model, *a, dusunme):
            cagri.append((model, dusunme))
            if model.startswith("gemini"):
                raise RuntimeError("503 UNAVAILABLE")
            return Yanit(_plan(_g(SAL, _c(), I2)), 1.0)

        with patch.object(koc, "_modeller", return_value=["a", "b"]), patch.object(koc, "json_sor", sahte), \
                patch.dict("os.environ", {"KOC_YEDEK": "groq:y", "KOC_MODELLER": "a"}):
            r = koc.planla_yedekli(veri=self.veri, simdi=SIMDI)
        self.assertEqual(cagri, [("gemini:a", koc.DUSUNME), ("groq:y", "LOW")])
        self.assertEqual(r["model"], "y")

    def test_takma_adlar(self):
        ek = {"takma_adlar": [{"ders": "ee 451", "ad": "haberleşme"}, {"ders": "EE471", "ad": "Haberleşme"},
                              {"ders": "EE333", "ad": "EE333"}, {"ders": "EE999", "ad": "x"}]}
        r, sahte = self.kos(_plan(_g(SAL, _c(), I2), **ek), takma_adlar={"MTH454": "numerik"})
        self.assertEqual(r["takma_adlar"], {"EE451": "haberleşme"})  # aynı ad ikinci derse verilmez
        self.assertIn("MTH454 = numerik", sahte.call_args[0][2][0]["metin"])
        self.assertNotIn("takma_adlar", self.kos(_plan(_g(SAL, _c(), I2)))[1].call_args[0][2][0]["metin"])

    def test_gece_bugune_yazmaz(self):
        o = koc.Ortam(self.veri, SIMDI.replace(hour=22))
        self.assertEqual(o.gunler[0].isoformat(), SAL)

    def test_json_ayikla(self):
        self.assertEqual(json_ayikla('<think>{x}</think> {"a":1} son'), '{"a":1}')

    def test_puanlama(self):
        hasta = next(s for s in SENARYOLAR if s["ad"] == "hasta")
        plan = {"cevap": "", "durumlar": [], "tercihler": ["hasta"],
                "gunler": [_g("2026-11-09", _c())]}
        self.assertEqual(len(puanla(hasta, plan)), 3)  # yasak gün, EE471 yok, geçici durum tercih sanılmış
        self.assertEqual(len(SENARYOLAR), 20)

    def test_biten_odev_puanlamasi(self):
        s = next(s for s in SENARYOLAR if s["ad"] == "odev_bitti")

        def puan(c):
            return puanla(s, {"cevap": "", "durumlar": [], "tercihler": [], "gunler": [_g(SAL, I2, c)]})
        self.assertEqual(puan(_c(asama="soru", is_id=None)), [])
        self.assertEqual(len(puan(_c(asama="teslim", is_id=None))), 1)
        self.assertEqual(len(puan({**_c(asama="konu"), "is": "Homework 3"})), 1)

    def test_rapor_sayaclari(self):
        r = {"senaryo": "basit_hafta", "anladi": True, "ilk_hata": 0, "duzeltme": 0, "atilan": 0, "gunler": [_g(SAL, _c())]}
        self.assertTrue(karsilastir.ilk_seferde(r))
        self.assertFalse(karsilastir.ilk_seferde({**r, "duzeltme": 1}))                    # eski kayıt, unutulan iş
        self.assertFalse(karsilastir.ilk_seferde({**r, "duzeltme": 1, "ilk_eksik": ["EE471"]}))
        self.assertTrue(karsilastir.ilk_seferde({**r, "senaryo": "tek_ders", "duzeltme": 1}))  # öğrenci istemedi
        bos = {**r, "gunler": []}
        self.assertFalse(karsilastir.ilk_seferde(bos) or karsilastir.sonunda_gecerli(bos))
        self.assertTrue(karsilastir.sonunda_gecerli({**bos, "senaryo": "once_sormali"}))

    def test_cok_buyuk_istek(self):
        self.assertTrue(KotaHatasi("Request too large for model").cok_buyuk)
        self.assertFalse(KotaHatasi("Rate limit reached").cok_buyuk)


@override_settings(REST_FRAMEWORK=KISITSIZ)
class KocUcNoktaTesti(TestCase):
    def test_ders_yoksa(self):
        r = self.client.post("/api/koc", {"veri": {}}, content_type="application/json")
        self.assertEqual(r.status_code, 400)

    def test_uctan_uca(self):
        with patch.object(koc, "_modeller", return_value=["m"]), \
                patch.object(koc, "json_sor", return_value=Yanit(_plan(_g("2000-01-01")), 1.0)):
            r = self.client.post("/api/koc", {"veri": veri(SENARYOLAR[0])}, content_type="application/json")
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.json()["cevap"], "ok")


@override_settings(REST_FRAMEWORK=KISITSIZ)
class SyllabusFotoTesti(TestCase):
    def yukle(self, adlar, cevap):
        dosyalar = [SimpleUploadedFile(a, b"x") for a in adlar]
        with patch.object(syllabus_okuyucu, "_modeller", return_value=["m"]), \
                patch.object(syllabus_okuyucu, "_client_al") as istemci:
            uret = istemci.return_value.models.generate_content
            uret.return_value.parsed = None
            uret.return_value.text = json.dumps(cevap)
            return self.client.post("/api/syllabus", {"ders_kodu": "EE333", "dosya": dosyalar}), uret

    def test_iki_fotograf_birlikte_gider(self):
        r, uret = self.yukle(["a.JPG", "b.png"], {"haftalar": [{"hafta": 1, "konu": "Maxwell"}]})
        self.assertEqual((r.status_code, r.json()["haftalar"][0]["konu"]), (200, "Maxwell"))
        turler = [p.inline_data.mime_type for p in uret.call_args.kwargs["contents"][1:3]]
        self.assertEqual(turler, ["image/jpeg", "image/png"])

    def test_okunmayan_foto_ve_yanlis_tur(self):
        self.assertIn("okunamadı", self.yukle(["a.jpg"], {})[0].json()["hata"])
        self.assertEqual(self.yukle(["a.docx"], {})[0].status_code, 400)

    def test_haftasiz_basliklar(self):
        r, _ = self.yukle(["a.jpg"], {"basliklar": ["Maxwell equations", " ", "Plane waves"]})
        self.assertEqual((r.json()["haftalar"], r.json()["basliklar"]), ([], ["Maxwell equations", "Plane waves"]))
        v = {"dersler": [{"kod": "EE333"}], "syllabus": {"EE333": r.json()}}
        self.assertIn("Maxwell equations; Plane waves", koc.Ortam(v, SIMDI).anlat())
        araclar = {f.__name__: f for f in Araclar(v).hepsi()}
        self.assertEqual(len(araclar["ders_konulari"]("EE333")["konu_basliklari"]), 2)


@override_settings(REST_FRAMEWORK=KISITSIZ)
class SesliKocTesti(TestCase):
    def test_jeton_ve_kurulum(self):
        govde = {"veri": veri(SENARYOLAR[0]), "onceki": [_g(SAL, _c())], "tercihler": ["Sabah çalışamıyor"], "sira": 0,
                 "takma_adlar": {"EE451": "haberleşme"}}
        with patch.object(canli, "_client_al") as istemci:
            istemci.return_value.auth_tokens.create.return_value.name = "auth_tokens/abc"
            r = self.client.post("/api/canli", govde, content_type="application/json").json()
            kisit = istemci.return_value.auth_tokens.create.call_args.kwargs["config"].live_connect_constraints
        self.assertTrue(r["adres"].startswith("wss://") and r["adres"].endswith("auth_tokens/abc"))
        self.assertEqual(r["kurulum"]["setup"]["model"], "models/" + canli.MODELLER[0])
        talimat = r["kurulum"]["setup"]["systemInstruction"]["parts"][0]["text"]
        self.assertEqual(talimat, kisit.config.system_instruction)
        for parca in ("EE451", "ders notunu oku", "Sabah çalışamıyor", "EE451 = haberleşme"):
            self.assertIn(parca, talimat)
        araclar = r["kurulum"]["setup"]["tools"][0]["functionDeclarations"]
        self.assertEqual([(a["name"], a["behavior"]) for a in araclar], [("plani_guncelle", "NON_BLOCKING")])

    def test_gorusmeden_hafiza(self):
        cevap = json.dumps({"takma_adlar": [{"ders": "EE451", "ad": "haberleşme"}, {"ders": "EE999", "ad": "x"}],
                            "durumlar": [{"ders": "EE333", "durum": "baslamadi"}],
                            "ekle": ["Salı akşamları kursu var", "Sabah çalışamıyor"], "sil": ["eski", "listede yok"]})
        with patch.object(koc, "json_sor", return_value=Yanit(cevap, 1.0)) as sahte:
            r = self.client.post("/api/koc-hafiza", {
                "dersler": veri(SENARYOLAR[0])["dersler"], "tercihler": ["Sabah çalışamıyor", "eski"],
                "konusma": [{"rol": "user", "metin": "451'e haberleşme diyorum"}]}, content_type="application/json").json()
        self.assertEqual(r, {"takma_adlar": {"EE451": "haberleşme"}, "durumlar": {"EE333": "baslamadi"},
                             "ekle": ["Salı akşamları kursu var"], "sil": ["eski"]})
        self.assertIn("Öğrenci: 451'e haberleşme diyorum", sahte.call_args[0][2][0]["metin"])

    def test_ders_yoksa(self):
        self.assertEqual(self.client.post("/api/canli", {}, content_type="application/json").status_code, 400)
