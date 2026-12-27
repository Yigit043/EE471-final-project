from django.contrib import admin

from .models import DogrulamaKodu, Profil, Yedek


@admin.register(Profil)
class ProfilAdmin(admin.ModelAdmin):
    list_display = ("kullanici", "dogrulandi", "dogrulama_zamani")
    list_filter = ("dogrulandi",)
    search_fields = ("kullanici__username",)


@admin.register(DogrulamaKodu)
class DogrulamaKoduAdmin(admin.ModelAdmin):
    list_display = ("kullanici", "olusturma", "son_gecerlilik", "deneme", "kullanildi")
    readonly_fields = ("kod_ozeti",)


admin.site.register(Yedek)
