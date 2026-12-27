# Ders havuzlarının kaynakları

Her dönem başında bu sayfalara bakıp yeni programla havuzu güncelle (Claude'a "havuzları güncelle" demen yeterli).
Kural: dosyada ya da sayfada dönem açıkça yazmıyorsa (ör. "2026-2027 Güz") kullanılmaz.

| Bölüm | Dosya | Kaynak | Dönem nerede yazıyor |
|---|---|---|---|
| EHM | `ehm.json` | Kullanıcının verdiği ders programı Excel'i + Genel Kültür Excel'i | Programda dönem yazmıyor; Genel Kültür dosyası "2025-2026 Güz" (bkz. not) |
| BM | `bm.json` | ceng.iyte.edu.tr → Weekly Course Schedules (HTML tablo), adlar: müfredat + Teams kodları sayfası | Sayfa başlığı: "Weekly Course Schedules for 2026-2027 Fall" |
| KM | `km.json` | che.iyte.edu.tr → 2026 – 2027 Güz Dönemi Ders Programı → `2026_2027_Fall_Undergraduate_Class_Schedule.pdf` | PDF başlığı: "SCHEDULE FOR COURSES IN FALL SEMESTER 2026-2027" |
| MBG | `mbg.json` | mbg.iyte.edu.tr → Ders Programı → `2026-2027-Güz-MBG-Lisans-Ders-Programı.pdf` | PDF başlığı: "SCHEDULE FOR COURSES IN FALL SEMESTER 2026-2027" |
| ESM | `esm.json` | ese.iyte.edu.tr → 2026–2027 Eğitim-Öğretim Yılı Ders Programı → `2026-2027-Güz-Yarıyılı-Ders-Programı-v2.0` PDF; adlar ve krediler: `2026-27Guz_ESE_AcilacakDersler.pdf` | PDF başlığı: "2026-2027 FALL SEMESTER COURSE SCHEDULE" |
| GM | `gm.json` | food.iyte.edu.tr → "2026-2027 Güz Dönemi N. Sınıf Haftalık Ders Programı" duyuruları → `2026_27_Fall_Sch_1st/3rd/5th_rev/7th_rev.pdf`; adlar: Teams kodları + ders içerikleri PDF'i | PDF başlıkları: "WEEKLY SCHEDULE OF THE COURSES TO BE OFFERED IN FALL SEMESTER 2026-2027" |
| MM | `mm.json` | me.iyte.edu.tr → Ders Programı → `Lisans.pdf` (saatler PDF görüntüsünden okundu) | PDF'te dönem yok; sayfa metni: "2026-2027 Güz dönemine ait ders programları … 29 Eylül 2026 itibari ile günceldir" |

Notlar:
- Lab saatleri `lab` alanında; uygulama lab hatırlatması için bunları kullanır.
- Aynı hücredeki farklı şubeler tek derste birleştirildi (öğrenci kendi şubesini saat seçicide seçer).
- ESM: ESE410 ve ESE420 bölümün listesinde aynı adla ("Introduction to Wind Energy") geçiyor.
- EHM: TURK201, HIST201, HIST203, TURK203 saatleri 2026-2027 Güz BM/KM/ESM tablolarıyla aynı çıktı.
  MAN211 (diğer bölümler için açılan Genel Kültür dersi) EHM havuzundan çıkarıldı.

## ortak (Ortak seçmeliler — her bölümün listesine eklenir)
- **Teknik olmayan seçmeliler (Genel Kültür Dersleri Bölümü):** gk.iyte.edu.tr → Duyuru "2026-2027 Güz Dönemi Dersleri Hakkında" (14.09.2026) → "2026-2027 Güz Ders Programı – Seçmeli Dersler" (xlsx, son güncelleme 02.10.2026). Dosyanın sayfa adı "GKDB SEÇMELİ 26-27 GÜZ", başlığı "2026 - 2027 GÜZ DÖNEMİ". 19 ders / 27 şube. Duyurunun adresinde (slug) 2025-2026 yazıyor ama başlık ve metin 2026-2027 Güz.
  - 09:45-12:30 → 2-3-4. saat, 13:30-16:15 → 5-6-7. saat.
- **Seçmeli yabancı diller (YDYO Modern Diller):** ydyo.iyte.edu.tr → Duyuru "2026-2027 Eğitim-Öğretim Yılı Fakülte İngilizce ve Modern Diller Ders Programları" (22.09.2026) → PDF "2026-2027 EĞİTİM-ÖĞRETİM YILI GÜZ DÖNEMİ". GER, CHN, JAP, SPAN; 9 ders / 23 şube.
  - Ders adları YDYO'nun 2023-2024 "açılacak dersler" listesinden (Temel Almanca I vb.); orada olmayan JAP203 ve SPAN201/202 adları bu düzene göre yazıldı.
  - JAP202: PDF'te iki şubenin ikisi de "SEC 2" yazıyor (2023 listesi "2 section" diyor) → "Çarşamba şubesi" / "Perşembe şubesi" olarak ayrıldı.
- Şubeli derslerde `subeler: [{ad, saatler}]` var; uygulama ders eklerken şubeyi sorar.

## Hazırlık (YDYO) — lib/hazirlik.dart
- Kaynak: kullanıcının gönderdiği "İSİMSİZ-Sınıf-Ders-Programları.pdf" (UZEM-YDYO çıktısı, 26 sayfa: L1-01…L1-09, L2-01…L2-06, L3-01…L3-11). PDF'te dönem yazmıyor; kullanıcı kendisi verdiği için alındı.
- Saatler hazırlık düzeninde: 1 = 09:00-10:00, 2 = 10:10-11:10, 3 = 11:20-12:20, 4 = 12:30-13:30, 5 = 13:40-14:40, 6 = 14:50-15:50.
- IS-1/IS-2/IS-3 PDF'teki gibi bırakıldı; blok/derslik bilgisi alınmadı (kullanıcı istemedi).
- Uygulamadaki ders kodu sınıf + IS: "L1-03-IS-1" (paylaşım ve bildirim sadece aynı sınıfa); program hücresinde "IS-1" görünür.

## Mezuniyet müfredatları (lib/mufredatlar.dart, EHM lib/mufredat.dart)
Her bölümün kendi sitesindeki eğitim planlarından; plan giriş yılına göre otomatik seçilir (profilden değiştirilebilir). Toplam AKTS'ler sitedeki toplamlarla karşılaştırıldı.
- **BM:** ceng.iyte.edu.tr → Undergraduate Curriculum (tek güncel plan, 250 AKTS). Kısıtlı ve teknik seçmeli listeleri de alındı.
- **KM:** che.iyte.edu.tr → Undergraduate Curriculum 2026 (Actively Used, 248), 2025 (246), 2024 (243), 2022 (247). 2022 planındaki HISTG20X/TURKG20X kodları HIST/TURK 201-202 sayıldı.
- **MM:** me.iyte.edu.tr → Güncel (2026-27'den itibaren), 2025-2026 ve 2024-2025 Lisans Eğitim Planı. Not: sitedeki 7. yarıyıl toplamı derslerin AKTS toplamından 2 eksik yazılmış; derslerin kendi AKTS'leri kullanıldı.
- **ESM:** ese.iyte.edu.tr → Lisans Eğitim Planları PDF'leri (2026-27, 2025-26 sonrası, 2025-26 öncesi; 244/242/243). Kredisiz "Zorunlu Seçmeli" yuvaları planın listesindeki ESE300/ESE400 yaz stajları olarak alındı.
- **MBG:** mbg.iyte.edu.tr → MBG Lisans 2026/2025/2023/2022 Eğitim Planı PDF'leri (242/240/240/240).
- **GM:** food.iyte.edu.tr → Giriş Dönemine Göre Ders Planları (2026-27, 2025-26, 2024-25, 2024-25 öncesi; 248/246/246/246). Eski planlardaki "Seçmeli" (3 AKTS) yuvaları türü belirtilmediği için "Seçmeli" olarak bırakıldı.
- Yabancı uyruklu öğrenciler için TURK203/204 ve HIST203/204 planda yoksa TURK/HIST 201-202 yerine eklendi.
