"""Yönetici paneli: kayıtları, oyları ve bildirimleri incelemek, gerekirse silmek için."""

from django.contrib import admin

from .models import Bildirim, DersUyeligi, Kayit, Oy


class OyInline(admin.TabularInline):
    model = Oy
    extra = 0
    readonly_fields = ("kullanici", "tur", "zaman")


@admin.register(Kayit)
class KayitAdmin(admin.ModelAdmin):
    list_display = ("ders_kodu", "tur", "baslik", "tarih", "onay", "itiraz", "yonetici_onayladi", "olusturma")
    list_filter = ("tur", "ders_kodu", "yonetici_onayladi")
    search_fields = ("baslik", "ders_kodu")
    inlines = [OyInline]
    actions = ["yonetici_olarak_onayla", "yonetici_onayini_kaldir"]

    @admin.action(description="Seçilenleri yönetici olarak onayla")
    def yonetici_olarak_onayla(self, request, queryset):
        sayi = queryset.update(yonetici_onayladi=True)
        self.message_user(request, f"{sayi} kayıt onaylandı; öğrencilerde kesinleşmiş görünecek.")

    @admin.action(description="Yönetici onayını kaldır")
    def yonetici_onayini_kaldir(self, request, queryset):
        sayi = queryset.update(yonetici_onayladi=False)
        self.message_user(request, f"{sayi} kaydın yönetici onayı kaldırıldı.")

    @admin.display(description="onay")
    def onay(self, obj):
        return obj.sayilar()[0]

    @admin.display(description="itiraz")
    def itiraz(self, obj):
        return obj.sayilar()[1]


@admin.register(Bildirim)
class BildirimAdmin(admin.ModelAdmin):
    list_display = ("kayit", "neden", "zaman", "incelendi")
    list_filter = ("incelendi",)
    list_editable = ("incelendi",)


@admin.register(DersUyeligi)
class DersUyeligiAdmin(admin.ModelAdmin):
    list_display = ("ders_kodu", "kullanici")
    list_filter = ("ders_kodu",)
