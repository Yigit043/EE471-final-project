# Ders Asistanı — backend

Django REST API: öğrenci hesapları (okul e-postasıyla doğrulama), ortak kayıtlar ve onay sistemi,
yapay zekâ asistanı ve syllabus okuyucu (Gemini).

## Geliştirme (bilgisayarda, SQLite)

```bash
pip install -r requirements.txt
copy .env.example .env        # sonra GEMINI_API_KEY'i doldur
python manage.py migrate
python manage.py createsuperuser
python manage.py runserver 0.0.0.0:8000
```

- Yönetim paneli: http://localhost:8000/admin
- Doğrulama kodları geliştirmede terminale yazılır.
- Testler: `python manage.py test`

## Sunucu (Docker, PostgreSQL)

```bash
docker compose up -d --build
```

## Uç noktalar

| Yöntem | Adres | Açıklama |
|---|---|---|
| POST | `/api/hesap/kayit` | `{eposta, sifre}` — okul adresine 6 haneli kod gider |
| POST | `/api/hesap/dogrula` | `{eposta, kod}` — token döner |
| POST | `/api/hesap/giris` | `{eposta, sifre}` — token döner |
| POST | `/api/hesap/kodu-tekrar-gonder` | `{eposta}` |
| GET | `/api/hesap/ben` | oturumdaki kullanıcı |
| POST | `/api/hesap/cikis`, `/api/hesap/sil` | çıkış, hesap silme (`{sifre}`) |
| GET/PUT | `/api/hesap/yedek` | cihaz verisi yedeği |
| GET | `/api/kayitlar?dersler=EE451,EE333` | seçili derslerin kayıtları |
| POST | `/api/kayitlar` | `{tur, dersKodu, baslik, aciklama, tarih, bitis}` |
| GET/DELETE | `/api/kayitlar/<id>` | tek kayıt / sil (sadece ekleyen) |
| POST | `/api/kayitlar/<id>/onayla`, `/itiraz`, `/oyu-geri-al`, `/bildir` | oylar ve bildirim |
| PUT | `/api/derslerim` | `{dersler: [...]}` — onay eşiği için |
| POST | `/api/asistan` | `{mesaj, gecmis, veri}` — Gemini asistanı |
| POST | `/api/syllabus` | multipart `dosya`, `ders_kodu` — syllabus okuma |
| GET | `/api/saglik` | sunucu ayakta mı |

Kimlik doğrulama: `Authorization: Token <token>` başlığı.
