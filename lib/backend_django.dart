import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'asistan.dart' show kAsistanAdresi;
import 'backend.dart';
import 'data.dart';

/// Sunucunun döndüğü hata mesajı (ör. "Kod yanlış ya da süresi dolmuş.").
class SunucuHatasi implements Exception {
  SunucuHatasi(this.mesaj, {this.kod = 0});

  final String mesaj;
  final int kod;

  /// Giriş yapılmak istendi ama hesap henüz doğrulanmamış (sunucu yeni kod gönderdi).
  bool get dogrulamaGerekli => kod == 403;

  @override
  String toString() => mesaj;
}

/// Django REST API ile çalışan gerçek veri katmanı.
///
/// - Hesap: okul e-postası + şifre, e-postaya gelen 6 haneli kodla doğrulama, token.
/// - Ortak kayıtlar sunucuda; onay sayısını ve eşiği sunucu hesaplar.
/// - Kimin ne eklediği gösterilmez: sunucu sadece "benim mi" ve sayıları döner.
class DjangoBackend implements Backend {
  DjangoBackend({String? adres}) : _adres = adres ?? kAsistanAdresi;

  final String _adres;
  static const _tokenAnahtari = 'django_token';
  static const _epostaAnahtari = 'django_eposta';

  String? _token;

  /// Doğrulanmış kullanıcının e-postası; null ise giriş yapılmamış.
  final ValueNotifier<String?> oturum = ValueNotifier<String?>(null);

  /// Ekleme/oy gibi değişikliklerden sonra listeleri hemen yenilemek için.
  final StreamController<void> _degisti = StreamController<void>.broadcast();

  @override
  bool get demoModu => false;

  @override
  bool get dogrulandi => _token != null && oturum.value != null;

  @override
  Listenable get oturumDegisti => oturum;

  /// Uygulama "benim oyum / benim kaydım" kontrolünü bu kimlikle yapar.
  @override
  String get uid => dogrulandi ? 'ben' : '';

  @override
  String get eposta => oturum.value ?? '';

  Future<void> baslat() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString(_tokenAnahtari);
    oturum.value = _token == null ? null : prefs.getString(_epostaAnahtari);
  }

  // ------------------------------------------------------------ http

  Map<String, String> get _basliklar => {
        'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Token $_token',
      };

  Future<dynamic> _istek(String yontem, String yol, [Object? govde]) async {
    final uri = Uri.parse('$_adres$yol');
    final body = govde == null ? null : jsonEncode(govde);
    late http.Response r;
    try {
      final Future<http.Response> istek = switch (yontem) {
        'GET' => http.get(uri, headers: _basliklar),
        'POST' => http.post(uri, headers: _basliklar, body: body),
        'PUT' => http.put(uri, headers: _basliklar, body: body),
        'DELETE' => http.delete(uri, headers: _basliklar),
        _ => throw ArgumentError(yontem),
      };
      r = await istek.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw SunucuHatasi('Sunucu cevap vermedi. İnternet bağlantını kontrol et.');
    } on http.ClientException {
      throw SunucuHatasi('Sunucuya ulaşılamadı. İnternet bağlantını kontrol et.');
    }
    if (r.statusCode == 401 && _token != null) {
      await _oturumuKapat(); // token geçersiz (ör. başka cihazdan çıkış yapıldı)
    }
    final metin = utf8.decode(r.bodyBytes);
    final veri = metin.isEmpty ? null : jsonDecode(metin);
    if (r.statusCode >= 400) {
      final mesaj = veri is Map ? (veri['hata'] ?? veri['detail'] ?? 'Hata (${r.statusCode})') : 'Hata (${r.statusCode})';
      throw SunucuHatasi('$mesaj', kod: r.statusCode);
    }
    return veri;
  }

  // ------------------------------------------------------------ hesap

  /// Hesap açar; okul adresine doğrulama kodu gider.
  Future<void> kayitOl(String eposta, String sifre) =>
      _istek('POST', '/api/hesap/kayit', {'eposta': eposta, 'sifre': sifre});

  /// Giriş yapar. Hesap doğrulanmamışsa [SunucuHatasi.dogrulamaGerekli] true olur
  /// ve sunucu yeni bir kod gönderir.
  Future<void> girisYap(String eposta, String sifre) async {
    final j = await _istek('POST', '/api/hesap/giris', {'eposta': eposta, 'sifre': sifre});
    await _oturumuAc(j as Map<String, dynamic>);
  }

  /// E-postaya gelen kodu doğrular ve oturum açar.
  Future<void> dogrula(String eposta, String kod) async {
    final j = await _istek('POST', '/api/hesap/dogrula', {'eposta': eposta, 'kod': kod});
    await _oturumuAc(j as Map<String, dynamic>);
  }

  Future<void> koduTekrarGonder(String eposta) =>
      _istek('POST', '/api/hesap/kodu-tekrar-gonder', {'eposta': eposta});

  Future<void> _oturumuAc(Map<String, dynamic> j) async {
    _token = j['token'] as String;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenAnahtari, _token!);
    await prefs.setString(_epostaAnahtari, j['eposta'] as String);
    oturum.value = j['eposta'] as String;
    _degisti.add(null);
  }

  Future<void> _oturumuKapat() async {
    _token = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenAnahtari);
    await prefs.remove(_epostaAnahtari);
    oturum.value = null;
    _degisti.add(null);
  }

  @override
  Future<void> cikisYap() async {
    try {
      await _istek('POST', '/api/hesap/cikis');
    } catch (_) {}
    await _oturumuKapat();
  }

  @override
  Future<void> hesabiSil(String sifre) async {
    await _istek('POST', '/api/hesap/sil', {'sifre': sifre});
    await _oturumuKapat();
  }

  // ------------------------------------------------------------ kayıtlar

  /// Sunucudaki sayıları uygulamanın Kayit modeline çevirir. Kimlikler gerçek kişiler değil:
  /// kendi oyum 'ben', diğerleri sadece sayıyı doldurmak için yer tutucu.
  Kayit _cevir(Map<String, dynamic> j) {
    final benimOyum = j['benimOyum'] as String?;
    final onay = (j['onaySayisi'] as num).toInt();
    final itiraz = (j['itirazSayisi'] as num).toInt();
    List<String> liste(int sayi, bool benDahil) => [
          if (benDahil) 'ben',
          for (var i = benDahil ? 1 : 0; i < sayi; i++) 'kisi$i',
        ];
    return Kayit(
      id: j['id'] as String,
      tur: KayitTuruBilgi.coz(j['tur']),
      dersKodu: j['dersKodu'] as String,
      baslik: j['baslik'] as String,
      aciklama: (j['aciklama'] ?? '') as String,
      tarih: DateTime.parse(j['tarih'] as String).toLocal(),
      bitis: j['bitis'] == null ? null : DateTime.parse(j['bitis'] as String).toLocal(),
      onaylayanlar: liste(onay, benimOyum == 'onay'),
      itirazEdenler: liste(itiraz, benimOyum == 'itiraz'),
      olusturan: j['benimMi'] == true ? 'ben' : (j['olusturan'] ?? '') as String,
      // Yönetici admin panelinden onayladıysa onay sayısı beklenmez: eşik 0 = kesinleşmiş.
      esik: j['yoneticiOnayli'] == true ? 0 : (j['esik'] as num).toInt(),
    );
  }

  Future<List<Kayit>> _liste(List<String> kodlar) async {
    if (kodlar.isEmpty) return const [];
    final j = await _istek('GET', '/api/kayitlar?dersler=${Uri.encodeQueryComponent(kodlar.join(','))}') as List;
    final liste = [for (final k in j) _cevir(k as Map<String, dynamic>)]..sort((a, b) => a.tarih.compareTo(b.tarih));
    return liste.where(gosterilsinMi).toList();
  }

  /// İlk liste hemen gelir; sonra her değişiklikte ve 20 saniyede bir yenilenir
  /// (başkalarının eklediği ya da onayladığı kayıtlar için).
  @override
  Stream<List<Kayit>> izle(List<String> dersKodlari) {
    late StreamController<List<Kayit>> kontrol;
    Timer? zamanlayici;
    StreamSubscription<void>? abonelik;
    Future<void> yenile() async {
      try {
        final liste = await _liste(dersKodlari);
        if (!kontrol.isClosed) kontrol.add(liste);
      } catch (e) {
        if (!kontrol.isClosed) kontrol.addError(e);
      }
    }

    kontrol = StreamController<List<Kayit>>(
      onListen: () {
        yenile();
        zamanlayici = Timer.periodic(const Duration(seconds: 20), (_) => yenile());
        abonelik = _degisti.stream.listen((_) => yenile());
      },
      onCancel: () {
        zamanlayici?.cancel();
        abonelik?.cancel();
      },
    );
    return kontrol.stream;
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
    await _istek('POST', '/api/kayitlar', {
      'tur': tur.anahtar,
      'dersKodu': dersKodu,
      'baslik': baslik,
      'aciklama': aciklama,
      'tarih': tarih.toUtc().toIso8601String(),
      if (bitis != null) 'bitis': bitis.toUtc().toIso8601String(),
    });
    _degisti.add(null);
  }

  Future<void> _oy(String id, String yol) async {
    await _istek('POST', '/api/kayitlar/$id/$yol');
    _degisti.add(null);
  }

  @override
  Future<void> onayla(String id) => _oy(id, 'onayla');

  @override
  Future<void> itirazEt(String id) => _oy(id, 'itiraz');

  @override
  Future<void> oyuGeriAl(String id) => _oy(id, 'oyu-geri-al');

  @override
  Future<void> sil(String id) async {
    await _istek('DELETE', '/api/kayitlar/$id');
    _degisti.add(null);
  }

  @override
  Future<void> derslerimDegisti(List<String> dersKodlari) async {
    if (!dogrulandi) return; // sunucu sadece doğrulanmış öğrencilerin derslerini sayar
    await _istek('PUT', '/api/derslerim', {'dersler': dersKodlari});
  }

  @override
  Future<Kayit?> kayitGetir(String id) async {
    try {
      return _cevir(await _istek('GET', '/api/kayitlar/$id') as Map<String, dynamic>);
    } on SunucuHatasi catch (e) {
      if (e.kod == 404) return null;
      rethrow;
    }
  }

  @override
  Future<void> bildir(String kayitId, String neden) =>
      _istek('POST', '/api/kayitlar/$kayitId/bildir', {'neden': neden});

  // ------------------------------------------------------------ diğer

  /// Ders havuzları şimdilik uygulamaya gömülü; dönem güncellemesi gelince sunucudan gelecek.
  @override
  Future<Map<String, Map<String, dynamic>>> havuzlariGetir() async => const {};

  @override
  Future<void> programIstegiGonder({required String bolumId, required String metin}) async {
    final prefs = await SharedPreferences.getInstance();
    final liste = prefs.getStringList('program_istekleri') ?? [];
    liste.add('$bolumId|$metin');
    await prefs.setStringList('program_istekleri', liste);
  }

  @override
  Future<HesapYedegi?> yedekGetir() async {
    if (!dogrulandi) return null;
    final j = await _istek('GET', '/api/hesap/yedek');
    if (j == null) return null;
    return HesapYedegi(Map<String, dynamic>.from(j['veri'] as Map), (j['zaman'] as num).toInt());
  }

  @override
  Future<void> yedekKaydet(Map<String, dynamic> veri, int zaman) async {
    if (!dogrulandi) return;
    await _istek('PUT', '/api/hesap/yedek', {'veri': veri, 'zaman': zaman});
  }
}
