import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data.dart';

/// Uygulamanın veri katmanı. Arayüz sadece bu sınıfı bilir; arkada
/// demo (cihaz belleği) ya da Firebase olabilir.
abstract class Backend {
  bool get demoModu;

  /// Okul e-postasıyla doğrulanmış öğrenci mi? (ortak kayıtlara katkı için gerekli)
  bool get dogrulandi;

  /// Giriş/çıkışta tetiklenir.
  Listenable get oturumDegisti;

  /// Doğrulanmamışsa boş olabilir.
  String get uid;
  String get eposta;

  /// Seçili derslerin ödev, sınav ve etkinlikleri (bitenler hariç).
  Stream<List<Kayit>> izle(List<String> dersKodlari);
  Future<void> ekle({
    required KayitTuru tur,
    required String dersKodu,
    required String baslik,
    required String aciklama,
    required DateTime tarih,
    DateTime? bitis,
  });
  Future<void> onayla(String id);
  Future<void> itirazEt(String id);
  Future<void> oyuGeriAl(String id);
  Future<void> sil(String id);

  /// Programdaki dersler değişti. Sunucu bunu dersi kaç kişinin aldığını saymak (onay eşiği)
  /// ve yeni kayıtların onay bildirimini o dersi alanlara göndermek için kullanır.
  Future<void> derslerimDegisti(List<String> dersKodlari);

  /// Tek bir ortak kaydı getirir (onay bildirimine dokununca). Yoksa ya da silindiyse null.
  Future<Kayit?> kayitGetir(String id);

  /// İnternetteki ders havuzları: bölüm id -> {bolum, donem, surum, dersler}.
  Future<Map<String, Map<String, dynamic>>> havuzlariGetir();

  /// Ders listesi olmayan bir bölüm için programın linkini/açıklamasını yöneticiye iletir.
  /// Gönderenin kimliği gösterilmez; yönetici de kendi e-postasını paylaşmak zorunda kalmaz.
  Future<void> programIstegiGonder({required String bolumId, required String metin});

  /// Uygunsuz/sahte kaydı inceleme için bildirir.
  Future<void> bildir(String kayitId, String neden);

  /// Doğrulanmış kullanıcının cihaz verisi yedeği (bkz. yedek.dart). Yoksa null.
  Future<HesapYedegi?> yedekGetir();

  /// Yedeği kaydeder. [zaman]: cihazdaki son değişikliğin zamanı (ms).
  Future<void> yedekKaydet(Map<String, dynamic> veri, int zaman);
  Future<void> cikisYap();
  Future<void> hesabiSil(String sifre);
}

/// main.dart içinde ayarlanır.
late Backend backend;

/// Hesaptaki yedek: anahtar -> {t, v} ve son değişiklik zamanı.
class HesapYedegi {
  const HesapYedegi(this.veri, this.zaman);
  final Map<String, dynamic> veri;
  final int zaman;
}

/// Bitişinden 1 günden fazla geçmiş kayıtlar listede gösterilmez.
bool gosterilsinMi(Kayit k) =>
    k.sonAn.isAfter(DateTime.now().subtract(const Duration(days: 1)));

// ------------------------------------------------------------------- demo

class _DemoKayit {
  _DemoKayit(this.id, this.tur, this.dersKodu, this.baslik, this.aciklama, this.tarih,
      this.bitis, Iterable<String> onay, Iterable<String> itiraz, [this.olusturan = ''])
      : onaylayanlar = [...onay],
        itirazEdenler = [...itiraz];

  final String id;
  final KayitTuru tur;
  final String dersKodu;
  final String baslik;
  final String aciklama;
  final DateTime tarih;
  final DateTime? bitis;
  final List<String> onaylayanlar;
  final List<String> itirazEdenler;
  final String olusturan;

  Map<String, dynamic> toJson() => {
        'olusturan': olusturan,
        'id': id,
        'tur': tur.anahtar,
        'dersKodu': dersKodu,
        'baslik': baslik,
        'aciklama': aciklama,
        'tarih': tarih.toIso8601String(),
        'bitis': bitis?.toIso8601String(),
        'onaylayanlar': onaylayanlar,
        'itirazEdenler': itirazEdenler,
      };

  factory _DemoKayit.fromJson(Map<String, dynamic> j) => _DemoKayit(
        j['id'] as String,
        KayitTuruBilgi.coz(j['tur']),
        j['dersKodu'] as String,
        j['baslik'] as String,
        (j['aciklama'] ?? '') as String,
        DateTime.parse(j['tarih'] as String),
        j['bitis'] == null ? null : DateTime.parse(j['bitis'] as String),
        List<String>.from(j['onaylayanlar'] as List),
        List<String>.from(j['itirazEdenler'] as List),
        (j['olusturan'] ?? '') as String,
      );

  Kayit get kayit => Kayit(
        id: id,
        tur: tur,
        dersKodu: dersKodu,
        baslik: baslik,
        aciklama: aciklama,
        tarih: tarih,
        bitis: bitis,
        onaylayanlar: List.unmodifiable(onaylayanlar),
        itirazEdenler: List.unmodifiable(itirazEdenler),
        olusturan: olusturan,
        // Demoda sınıf küçük (sen + 2 sanal arkadaş): az kişide 2 onay yeter.
        esik: onayEsigiHesapla(3),
      );
}

/// İnternetsiz demo: kayıtlar sadece bu cihazda saklanır (başkaları görmez).
/// Sen kayıt ekleyince iki "sanal sınıf arkadaşı" birkaç saniye içinde onaylar,
/// böylece kesinleşmeyi tek başına görebilirsin.
class DemoBackend implements Backend {
  /// Doğrulanan kişinin e-postası; null ise henüz doğrulanmadı (uygulama yine de açılır).
  final ValueNotifier<String?> oturum = ValueNotifier<String?>(null);
  static const _oturumAnahtari = 'demo_oturum';
  static const _kayitAnahtari = 'demo_kayitlar_v1';

  final Map<String, _DemoKayit> _kayitlar = {};
  final StreamController<void> _degisti = StreamController<void>.broadcast();

  @override
  bool get demoModu => true;

  @override
  bool get dogrulandi => oturum.value != null;

  @override
  Listenable get oturumDegisti => oturum;

  @override
  String get uid => dogrulandi ? 'ben' : '';

  @override
  String get eposta => oturum.value ?? '';

  /// Önceki oturumu ve girilmiş kayıtları yükle.
  Future<void> baslat() async {
    final prefs = await SharedPreferences.getInstance();
    oturum.value = prefs.getString(_oturumAnahtari);
    final ham = prefs.getString(_kayitAnahtari);
    if (ham != null) {
      for (final j in jsonDecode(ham) as List) {
        final k = _DemoKayit.fromJson(j as Map<String, dynamic>);
        _kayitlar[k.id] = k;
      }
    }
  }

  /// Demo girişi: şifre kontrol edilmez, sadece e-posta biçimine bakılır.
  Future<void> girisYap(String eposta) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_oturumAnahtari, eposta);
    oturum.value = eposta;
  }

  /// Değişikliği ekrana bildir ve cihaza kaydet.
  void _bildir() {
    _degisti.add(null);
    SharedPreferences.getInstance().then((prefs) => prefs.setString(
        _kayitAnahtari, jsonEncode(_kayitlar.values.map((k) => k.toJson()).toList())));
  }

  List<Kayit> _liste(List<String> kodlar) {
    final liste = _kayitlar.values
        .where((k) => kodlar.contains(k.dersKodu))
        .map((k) => k.kayit)
        .where(gosterilsinMi)
        .toList();
    liste.sort((a, b) => a.tarih.compareTo(b.tarih));
    return liste;
  }

  @override
  Stream<List<Kayit>> izle(List<String> dersKodlari) async* {
    yield _liste(dersKodlari);
    await for (final _ in _degisti.stream) {
      yield _liste(dersKodlari);
    }
  }

  @override
  Future<void> ekle({
    required KayitTuru tur,
    required String dersKodu,
    required String baslik,
    required String aciklama,
    required DateTime tarih,
    DateTime? bitis,
  }) async {
    final id = 'd${DateTime.now().microsecondsSinceEpoch}';
    _kayitlar[id] =
        _DemoKayit(id, tur, dersKodu, baslik, aciklama, tarih, bitis, [uid], const [], uid);
    _bildir();
    // Sanal sınıf arkadaşları onaylıyor
    Timer(const Duration(seconds: 3), () => _sanalOnay(id, 'zeynep'));
    Timer(const Duration(seconds: 6), () => _sanalOnay(id, 'can'));
  }

  void _sanalOnay(String id, String kisi) {
    final k = _kayitlar[id];
    if (k == null || k.onaylayanlar.contains(kisi)) return;
    k.onaylayanlar.add(kisi);
    _bildir();
  }

  @override
  Future<void> onayla(String id) async {
    final k = _kayitlar[id];
    if (k == null) return;
    k.itirazEdenler.remove(uid);
    if (!k.onaylayanlar.contains(uid)) k.onaylayanlar.add(uid);
    _bildir();
  }

  @override
  Future<void> itirazEt(String id) async {
    final k = _kayitlar[id];
    if (k == null) return;
    k.onaylayanlar.remove(uid);
    if (!k.itirazEdenler.contains(uid)) k.itirazEdenler.add(uid);
    _bildir();
  }

  @override
  Future<void> oyuGeriAl(String id) async {
    final k = _kayitlar[id];
    if (k == null) return;
    k.onaylayanlar.remove(uid);
    k.itirazEdenler.remove(uid);
    _bildir();
  }

  @override
  Future<void> sil(String id) async {
    _kayitlar.remove(id);
    _bildir();
  }

  @override
  Future<void> derslerimDegisti(List<String> dersKodlari) async {}

  @override
  Future<Kayit?> kayitGetir(String id) async {
    return _kayitlar[id]?.kayit;
  }

  /// Demoda internet yok: sadece uygulamaya gömülü havuzlar kullanılır.
  @override
  Future<Map<String, Map<String, dynamic>>> havuzlariGetir() async => const {};

  @override
  Future<void> programIstegiGonder({required String bolumId, required String metin}) async {
    final prefs = await SharedPreferences.getInstance();
    final liste = prefs.getStringList('demo_program_istekleri') ?? [];
    liste.add('$bolumId|$metin');
    await prefs.setStringList('demo_program_istekleri', liste);
  }

  /// Demoda bildirimler sadece cihazda tutulur (gerçek sürümde Firestore'a gider).
  @override
  Future<void> bildir(String kayitId, String neden) async {
    final prefs = await SharedPreferences.getInstance();
    final liste = prefs.getStringList('demo_bildirimler') ?? [];
    liste.add('$kayitId|$neden|${DateTime.now().toIso8601String()}');
    await prefs.setStringList('demo_bildirimler', liste);
  }

  // Demoda yedek aynı tarayıcıda e-postaya göre ayrı bir anahtarda tutulur.
  String get _yedekAnahtari => 'demo_yedek_$eposta';

  @override
  Future<HesapYedegi?> yedekGetir() async {
    final prefs = await SharedPreferences.getInstance();
    final ham = prefs.getString(_yedekAnahtari);
    if (ham == null) return null;
    final j = jsonDecode(ham) as Map<String, dynamic>;
    return HesapYedegi(
        Map<String, dynamic>.from(j['veri'] as Map), (j['zaman'] as num).toInt());
  }

  @override
  Future<void> yedekKaydet(Map<String, dynamic> veri, int zaman) async {
    if (!dogrulandi) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_yedekAnahtari, jsonEncode({'veri': veri, 'zaman': zaman}));
  }

  @override
  Future<void> cikisYap() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_oturumAnahtari);
    oturum.value = null;
  }

  /// Demoda hesap silme: girilen bütün kayıtları siler ve çıkış yapar.
  @override
  Future<void> hesabiSil(String sifre) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_yedekAnahtari);
    _kayitlar.clear();
    _bildir();
    await cikisYap();
  }
}
