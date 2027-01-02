from django.contrib import admin
from django.urls import path

from asistan import views as asistan
from hesaplar import views as hesap
from kayitlar import views as kayit

admin.site.site_header = "Ders Asistanı yönetim"
admin.site.site_title = "Ders Asistanı"

urlpatterns = [
    path("admin/", admin.site.urls),
    # hesap
    path("api/hesap/kayit", hesap.kayit),
    path("api/hesap/dogrula", hesap.dogrula),
    path("api/hesap/kodu-tekrar-gonder", hesap.kodu_tekrar_gonder),
    path("api/hesap/giris", hesap.giris),
    path("api/hesap/ben", hesap.ben),
    path("api/hesap/cikis", hesap.cikis),
    path("api/hesap/sil", hesap.hesabi_sil),
    path("api/hesap/yedek", hesap.yedek),
    # ortak kayıtlar
    path("api/kayitlar", kayit.kayitlar),
    path("api/kayitlar/<uuid:kayit_id>", kayit.kayit),
    path("api/kayitlar/<uuid:kayit_id>/onayla", kayit.onayla),
    path("api/kayitlar/<uuid:kayit_id>/itiraz", kayit.itiraz),
    path("api/kayitlar/<uuid:kayit_id>/oyu-geri-al", kayit.oyu_geri_al),
    path("api/kayitlar/<uuid:kayit_id>/bildir", kayit.bildir),
    path("api/derslerim", kayit.derslerim),
    # yapay zekâ
    path("api/saglik", asistan.saglik),
    path("api/asistan", asistan.asistan),
    path("api/koc", asistan.calisma_kocu),
    path("api/canli", asistan.canli_oturum),
    path("api/koc-hafiza", asistan.koc_hafiza),
    path("api/syllabus", asistan.syllabus),
]
