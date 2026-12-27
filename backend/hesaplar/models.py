"""Öğrenci hesapları ve e-posta doğrulama kodları.

Kullanıcı olarak Django'nun kendi User modeli kullanılır: kullanıcı adı = okul e-postası.
Şifreyi Django hash'leyerek saklar (PBKDF2), açık metin hiçbir yerde durmaz.
"""

import hashlib
import secrets
from datetime import timedelta

from django.conf import settings
from django.db import models
from django.utils import timezone


class Profil(models.Model):
    kullanici = models.OneToOneField(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="profil")
    dogrulandi = models.BooleanField(default=False)
    dogrulama_zamani = models.DateTimeField(null=True, blank=True)

    class Meta:
        verbose_name_plural = "profiller"

    def __str__(self) -> str:
        return f"{self.kullanici.username} ({'doğrulandı' if self.dogrulandi else 'bekliyor'})"


def _ozet(kod: str) -> str:
    return hashlib.sha256(kod.encode()).hexdigest()


class DogrulamaKodu(models.Model):
    """E-postaya gönderilen 6 haneli kod. Kodun kendisi değil, özeti (hash) saklanır."""

    kullanici = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="kodlar")
    kod_ozeti = models.CharField(max_length=64)
    olusturma = models.DateTimeField(auto_now_add=True)
    son_gecerlilik = models.DateTimeField()
    deneme = models.PositiveSmallIntegerField(default=0)
    kullanildi = models.BooleanField(default=False)

    class Meta:
        verbose_name_plural = "doğrulama kodları"
        ordering = ["-olusturma"]

    @classmethod
    def olustur(cls, kullanici) -> str:
        """Eski kodları geçersiz kılar, yeni kod üretir ve kodun kendisini döner (e-postaya yazmak için)."""
        cls.objects.filter(kullanici=kullanici, kullanildi=False).update(kullanildi=True)
        kod = f"{secrets.randbelow(1_000_000):06d}"
        cls.objects.create(
            kullanici=kullanici,
            kod_ozeti=_ozet(kod),
            son_gecerlilik=timezone.now() + timedelta(minutes=settings.DOGRULAMA_KODU_DAKIKA),
        )
        return kod

    def kontrol_et(self, kod: str) -> bool:
        """Deneme sayısını artırır; kod doğru, süresi geçmemiş ve hak bitmemişse True."""
        if self.kullanildi or timezone.now() > self.son_gecerlilik:
            return False
        if self.deneme >= settings.DOGRULAMA_DENEME_HAKKI:
            return False
        self.deneme += 1
        dogru = secrets.compare_digest(self.kod_ozeti, _ozet(kod.strip()))
        if dogru:
            self.kullanildi = True
        self.save(update_fields=["deneme", "kullanildi"])
        return dogru


class Yedek(models.Model):
    """Doğrulanmış öğrencinin cihaz verisi yedeği (program, notlar...). Sadece sahibi okuyabilir."""

    kullanici = models.OneToOneField(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="yedek")
    veri = models.JSONField(default=dict)
    zaman = models.BigIntegerField(default=0, help_text="Cihazdaki son değişikliğin zamanı (ms)")

    class Meta:
        verbose_name_plural = "yedekler"
