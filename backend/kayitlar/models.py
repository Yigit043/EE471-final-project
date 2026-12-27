"""Ortak kayıtlar (ödev, sınav, etkinlik), oylar ve ders üyelikleri.

Kurallar (uygulamadaki data.dart ile aynı):
- Onay eşiği, dersi programına eklemiş kişi sayısına göre: <=15 -> 2, <=40 -> 3, <=80 -> 4, üstü -> 5.
  Kaydı ekleyen kişi ilk onay sayılır.
- En az 2 itiraz gelir VE itirazlar onaylardan az değilse kayıt gizlenir.
"""

import uuid
from datetime import timedelta

from django.conf import settings
from django.db import models
from django.utils import timezone

ITIRAZ_ESIGI = 2


def onay_esigi_hesapla(kayitli_kisi: int) -> int:
    if kayitli_kisi <= 15:
        return 2
    if kayitli_kisi <= 40:
        return 3
    if kayitli_kisi <= 80:
        return 4
    return 5


class DersUyeligi(models.Model):
    """Öğrencinin programındaki dersler. Sadece ders kodu tutulur; eşiği ve bildirimleri belirler."""

    kullanici = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="dersler")
    ders_kodu = models.CharField(max_length=10, db_index=True)

    class Meta:
        constraints = [models.UniqueConstraint(fields=["kullanici", "ders_kodu"], name="tek_ders_uyeligi")]
        verbose_name_plural = "ders üyelikleri"

    @staticmethod
    def esik(ders_kodu: str) -> int:
        return onay_esigi_hesapla(DersUyeligi.objects.filter(ders_kodu=ders_kodu).count())


class Kayit(models.Model):
    class Tur(models.TextChoices):
        ODEV = "odev", "Ödev"
        SINAV = "sinav", "Sınav"
        ETKINLIK = "etkinlik", "Etkinlik"

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    tur = models.CharField(max_length=10, choices=Tur.choices)
    ders_kodu = models.CharField(max_length=10, db_index=True)
    baslik = models.CharField(max_length=120)
    aciklama = models.TextField(blank=True, max_length=1000)
    tarih = models.DateTimeField(help_text="Ödev: teslim anı. Sınav: sınav anı. Etkinlik: ilk gün.")
    bitis = models.DateTimeField(null=True, blank=True, help_text="Sadece etkinlikte: son gün")
    # Ekleyen kişi diğer öğrencilere gösterilmez. Hesabı silinirse kayıt anonim kalır.
    olusturan = models.ForeignKey(settings.AUTH_USER_MODEL, null=True, on_delete=models.SET_NULL,
                                  related_name="kayitlari")
    olusturma = models.DateTimeField(auto_now_add=True)
    # Yönetici admin panelinden doğruladıysa (ör. hoca duyurusuyla karşılaştırdı) onay sayısı beklenmez.
    yonetici_onayladi = models.BooleanField("yönetici onayladı", default=False)

    class Meta:
        ordering = ["tarih"]
        verbose_name_plural = "kayıtlar"

    def __str__(self) -> str:
        return f"{self.ders_kodu} · {self.get_tur_display()} · {self.baslik}"

    @property
    def son_an(self):
        """Etkinlikte son günün sonu, diğerlerinde tarihin kendisi."""
        if self.bitis:
            yerel = timezone.localtime(self.bitis)
            return yerel.replace(hour=23, minute=59)
        return self.tarih

    def gosterilsin_mi(self) -> bool:
        return self.son_an > timezone.now() - timedelta(days=1)

    def sayilar(self) -> tuple[int, int]:
        onay = sum(1 for o in self.oylar.all() if o.tur == Oy.Tur.ONAY)
        itiraz = sum(1 for o in self.oylar.all() if o.tur == Oy.Tur.ITIRAZ)
        return onay, itiraz

    def durum(self, esik: int) -> str:
        if self.yonetici_onayladi:
            return "kesin"
        onay, itiraz = self.sayilar()
        if itiraz >= ITIRAZ_ESIGI and itiraz >= onay:
            return "gizli"
        return "kesin" if onay >= esik else "bekliyor"


class Oy(models.Model):
    """Bir öğrencinin bir kayda verdiği onay ya da itiraz. Kişi başına tek oy (veritabanı kuralı)."""

    class Tur(models.TextChoices):
        ONAY = "onay", "Onay"
        ITIRAZ = "itiraz", "İtiraz"

    kayit = models.ForeignKey(Kayit, on_delete=models.CASCADE, related_name="oylar")
    kullanici = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="oylar")
    tur = models.CharField(max_length=6, choices=Tur.choices)
    zaman = models.DateTimeField(auto_now=True)

    class Meta:
        constraints = [models.UniqueConstraint(fields=["kayit", "kullanici"], name="kisi_basina_tek_oy")]
        verbose_name_plural = "oylar"


class Bildirim(models.Model):
    """Uygunsuz ya da yanlış kayıt bildirimi. Yönetici admin panelinden inceler."""

    kayit = models.ForeignKey(Kayit, on_delete=models.CASCADE, related_name="bildirimler")
    kullanici = models.ForeignKey(settings.AUTH_USER_MODEL, null=True, on_delete=models.SET_NULL)
    neden = models.CharField(max_length=300)
    zaman = models.DateTimeField(auto_now_add=True)
    incelendi = models.BooleanField(default=False)

    class Meta:
        ordering = ["-zaman"]
        verbose_name_plural = "bildirimler"
