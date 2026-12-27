import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ders_asistani/ceviri.dart';
import 'package:ders_asistani/data.dart';
import 'package:ders_asistani/hazirlik.dart';
import 'package:ders_asistani/mufredat.dart';

Kayit _kayit(List<String> onay, List<String> itiraz) => Kayit(
      id: 'x',
      tur: KayitTuru.odev,
      dersKodu: 'EE451',
      baslik: 'Deneme',
      aciklama: '',
      tarih: DateTime.now().add(const Duration(days: 1)),
      onaylayanlar: onay,
      itirazEdenler: itiraz,
    );

void main() {
  test('3 onayla kayıt kesinleşir', () {
    expect(_kayit(['a', 'b', 'c'], []).durum, KayitDurumu.kesin);
  });

  test('itirazlar çoğunluktaysa kayıt gizlenir', () {
    expect(_kayit(['a'], ['b', 'c']).durum, KayitDurumu.gizli);
  });

  test('duyuru ilgili günden 1 hafta sonra listeden kalkar', () {
    final k = Kayit(
      id: 'd',
      tur: KayitTuru.duyuru,
      dersKodu: 'EE451',
      baslik: 'Ders iptal',
      aciklama: '',
      tarih: DateTime(2026, 12, 7),
      onaylayanlar: const [],
      itirazEdenler: const [],
    );
    expect(k.sonAn, DateTime(2026, 12, 15));
  });

  test('saat özeti ardışık dersleri birleştirir', () {
    expect(saatOzeti({'1-1', '1-2', '4-5'}), 'Pzt 08:45–10:30 · Per 13:30–14:15');
  });

  test('öğrenci numarasından giriş ve mezuniyet yılı', () {
    final p = Profil()..numara = '300206012';
    expect(p.girisYili, 2022);
    expect(p.mezuniyetYili, 2027); // hazırlık dahil
    p.hazirlik = false;
    expect(p.mezuniyetYili, 2026);
    expect((Profil()..numara = '28').girisYili, 2020);
    expect((Profil()..numara = '32').girisYili, 2024);
  });

  test('her şey verilince mezuniyet %100', () {
    final p = Profil()..numara = '320000000';
    p.verilenZorunlular.addAll(p.zorunlular.map((d) => d.kod));
    for (var i = 0; i < 10; i++) {
      p.secmeliler.add(VerilenSecmeli(kod: 'EE4${i}0', ad: 'x', tur: 'elektrik'));
    }
    p.secmeliler.add(VerilenSecmeli(kod: 'NT101', ad: 'x', tur: 'teknikOlmayan'));
    p.secmeliler.add(VerilenSecmeli(kod: 'NT102', ad: 'x', tur: 'teknikOlmayan'));
    final d = MezuniyetDurumu(p);
    expect(d.yuzde, 100);
    expect(d.kredi.gerekli, 144); // 2024 girişi -> 2023 planı
  });

  test('onay eşiği kişi sayısına göre', () {
    expect(onayEsigiHesapla(3), 2);
    expect(onayEsigiHesapla(15), 2);
    expect(onayEsigiHesapla(16), 3);
    expect(onayEsigiHesapla(41), 4);
    expect(onayEsigiHesapla(200), 5);
    final k = Kayit(
      id: 'x', tur: KayitTuru.odev, dersKodu: 'EE333', baslik: 'HW', aciklama: '',
      tarih: DateTime.now().add(const Duration(days: 3)),
      onaylayanlar: const ['a', 'b'], itirazEdenler: const [], esik: 2,
    );
    expect(k.durum, KayitDurumu.kesin);
  });

  test('devam eden staj tamamlanmış sayılmaz', () async {
    SharedPreferences.setMockInitialValues({});
    final p = Profil()..numara = '300201001';
    await p.stajDurumuAyarla('EE300', StajDurumu.devamEdiyor);
    var d = MezuniyetDurumu(p);
    expect(d.staj.tamam, 0);
    expect(d.stajDevam, 1);
    await p.stajDurumuAyarla('EE300', StajDurumu.tamamlandi);
    d = MezuniyetDurumu(p);
    expect(d.staj.tamam, 1);
    expect(d.stajDevam, 0);
    expect(p.stajDurumu('EE300'), StajDurumu.tamamlandi);
  });

  test('ağırlıklı ortalama ve toplanan puan', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final d = NotDefteri();
    await d.turAyarlariniKaydet('EE451', {
      NotTuru.quiz: TurAyari(agirlik: 20, adet: 8),
      NotTuru.vize: TurAyari(agirlik: 30, adet: 1),
      NotTuru.finalSinavi: TurAyari(agirlik: 50, adet: 1),
    });
    final k = d.kalemler('EE451');
    expect(k.where((x) => x.tur == NotTuru.quiz).length, 8); // adet kadar oluştu
    k.firstWhere((x) => x.tur == NotTuru.quiz).gercek = 100; // 1 quiz: 100
    k.firstWhere((x) => x.tur == NotTuru.vize).gercek = 60;
    expect(d.gercekOrtalama('EE451'), closeTo((20 * 100 + 30 * 60) / 50, 0.001));
    expect(d.toplananPuan('EE451'), closeTo(2.5 + 18, 0.001));
  });

  test('ortak seçmeliler bölüm listesine şubeleriyle eklenir', () {
    final bolum = DersHavuzu(bolum: 'EHM', donem: '', dersler: const [
      Ders(kod: 'EE451', ad: 'Communication Systems II', saatler: ['1-2']),
      Ders(kod: 'HUM203', ad: 'Bölümün kendi HUM203 kaydı'),
    ]);
    final ortak = DersHavuzu.jsondan(kOrtakHavuz, {
      'dersler': [
        {
          'kod': 'HUM203',
          'ad': 'Introduction to Social Anthropology',
          'subeler': [
            {'ad': 'Şube 1', 'saatler': ['1-2', '1-3', '1-4']},
          ],
        },
        {
          'kod': 'GER201',
          'ad': 'Temel Almanca I',
          'grup': 'Seçmeli yabancı dil (YDYO)',
          'subeler': [
            {'ad': 'Şube 1', 'saatler': ['1-2', '1-3', '1-4']},
            {'ad': 'Şube 2', 'saatler': ['1-5', '1-6', '1-7']},
          ],
        },
      ],
    });
    final h = bolum.ortakla(ortak);
    expect(h.dersler.length, 3);
    expect(h.bul('HUM203')!.ad, 'Bölümün kendi HUM203 kaydı'); // bölümünki kalır
    final ger = h.bul('GER201')!;
    expect(ger.subeler.length, 2);
    expect(ger.subeler[1].saatler, ['1-5', '1-6', '1-7']);
    expect(ger.grup, 'Seçmeli yabancı dil (YDYO)');
  });

  test('her bölümün programı ayrı saklanır, eski kayıt taşınır', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({
      'program_v2': '{"CENG111":["5-5"]}', // eski sürümden kalan bölümsüz kayıt
    });
    final s = Secimler();
    await s.bolumeGec('bm');
    expect(s.dersKodlari, ['CENG111']); // eski kayıt o anki bölüme geçti
    await s.bolumeGec('mm');
    expect(s.dersKodlari, isEmpty); // makinede bilgisayar dersleri yok
    await s.dersEkle('ME201');
    await s.bolumeGec('bm');
    expect(s.dersKodlari, ['CENG111']); // geri dönünce eski program
    await s.bolumeGec('mm');
    expect(s.dersKodlari, ['ME201']);
  });

  test('öğrenci numarasındaki bölüm kodu', () {
    final ehm = kBolumler.firstWhere((b) => b.id == 'ehm');
    final km = kBolumler.firstWhere((b) => b.id == 'km');
    expect(numaraBolumKodu('300206012'), '206');
    expect(numaraBolumKodu('30020601'), isNull); // 9 hane değil
    expect(numaradanBolum('300201045')!.id, 'bm');
    expect(numaraBolumleCelisiyor('300206012', ehm), isFalse);
    expect(numaraBolumleCelisiyor('300201012', ehm), isTrue); // bilgisayar kodu
    expect(numaraBolumleCelisiyor('300209012', ehm), isTrue); // EHM'nin kodu 206
    expect(numaraBolumleCelisiyor('300209012', km), isFalse); // KM kodu bilinmiyor
    expect(numaraBolumleCelisiyor('300203012', km), isTrue); // makinenin kodu
  });

  test('düzenli değilse sınıf elle seçilir', () {
    final simdi = DateTime.now();
    final akademikYil = simdi.month >= 9 ? simdi.year : simdi.year - 1;
    final p = Profil()..numara = '${akademikYil - 1992 - 3}0206012'; // 4 yıl önce giriş
    expect(p.sinif, 3); // hazırlık dahil düzenli: 4. yıl = 3. sınıf
    p
      ..duzenli = false
      ..elleSinif = 2; // sınıf tekrarı
    expect(p.sinif, 2);
    expect(p.mezuniyetYili, akademikYil + 3);
    p.duzenli = true;
    expect(p.sinif, 3); // düzenliye dönünce otomatik
  });

  test('hazırlık sınıfı programı ve saatleri', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    expect(hazirlikSeviyeleri, ['L1', 'L2', 'L3']);
    expect(hazirlikSiniflari('L1').length, 9);
    expect(gorunenKod('L1-09-IS-3'), 'IS-3');
    expect(gorunenKod('EE451'), 'EE451');

    final s = Secimler();
    await s.bolumeGec('hazirlik');
    await hazirlikPrograminiKur(s, 'L1-09');
    expect(s.dersKodlari, ['L1-09-IS-1', 'L1-09-IS-2', 'L1-09-IS-3']);
    expect(s.saatler('L1-09-IS-3'), {'4-5', '4-6'}); // Perşembe 5-6. saat
    await s.ozelDersEkle('KULUP', 'Kulüp');
    await hazirlikPrograminiKur(s, 'L3-04'); // sınıf değişti
    expect(s.dersKodlari, ['KULUP', 'L3-04-IS-1', 'L3-04-IS-2', 'L3-04-IS-3']);

    dilimleriAyarla(hazirlik: true);
    expect(saatOzeti({'1-4', '1-5', '1-6'}), 'Pzt 12:30–15:50'); // öğle arası yok
    dilimleriAyarla(hazirlik: false);
    expect(saatOzeti({'1-4', '1-5'}), 'Pzt 11:45–12:30, 13:30–14:15');
  });

  test('İngilizce çeviri: birebir, kalıplı ve parçalı metinler', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await dilAyari.yukle();
    expect(cevir('Ders ekle'), 'Ders ekle'); // Türkçede aynen
    await dilAyari.sec(Dil.en);
    expect(cevir('Ders ekle'), 'Add course');
    expect(cevir('EE451 dersine bir ödev eklendi'), 'New assignment added to EE451');
    expect(cevir('3 gün kaldı'), '3 days left');
    expect(cevir('Kişisel ders · Uzaktan'), 'Personal course · Remote');
    expect(cevir('EE451'), 'EE451'); // tabloda yok
    expect(kGunAdlari[1], 'Monday');
    await dilAyari.sec(Dil.tr);
    expect(kGunAdlari[1], 'Pazartesi');
  });

  test('her bölümün eğitim planı var ve giriş yılına göre seçilir', () {
    for (final b in kBolumler) {
      expect(bolumPlanlari(b.id), isNotEmpty, reason: b.id);
    }
    final km = bolumPlanlari('km');
    expect(km.first.id, 'km2026'); // yeniden eskiye
    // KM 2026 planı bölüm sitesindeki toplamla aynı: 248 AKTS.
    final p = km.first;
    final zorunlu = p.zorunlular
        .where((d) => d.sadece != 'yabanci')
        .fold<int>(0, (t, d) => t + d.akts);
    final secmeli = p.yuvaAkts.values.expand((l) => l).fold<int>(0, (t, a) => t + a);
    expect(zorunlu + secmeli, 248);
    expect(p.zorunlular.where((d) => d.staj()).map((d) => d.kod), ['CHE300', 'CHE400']);
  });
}
