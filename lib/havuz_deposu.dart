import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backend.dart';
import 'data.dart';

/// Bölümlerin ders havuzları.
///
/// Nereden gelir (öncelik sırasıyla):
/// 1. İnternetten (Firestore `havuzlar` koleksiyonu). Uygulama her açıldığında bakılır;
///    daha yeni bir sürüm varsa indirilir ve telefona kaydedilir.
/// 2. Telefona daha önce kaydedilmiş son sürüm (internet yokken).
/// 3. Uygulamanın içine gömülü dosya (sadece EHM; ilk açılışta internet yoksa diye).
///
/// Böylece yeni bir bölüm eklemek ya da dönem başında saatleri güncellemek için
/// Play'e yeni sürüm yüklemek gerekmez: `araclar/havuz_yukle.js` ile yüklemek yeter.
class HavuzDeposu extends ChangeNotifier {
  static const _onbellekOneki = 'havuz_onbellek_';

  final Map<String, DersHavuzu> _havuzlar = {};
  final Map<String, int> _surumler = {};

  Map<String, DersHavuzu> get havuzlar => Map.unmodifiable(_havuzlar);

  /// Bölümün kendi dersleri + ortak seçmeliler.
  DersHavuzu havuz(String bolumId) => sadeceBolum(bolumId).ortakla(sadeceBolum(kOrtakHavuz.id));

  /// Sadece bölümün kendi listesi (ortak seçmeliler hariç).
  DersHavuzu sadeceBolum(String bolumId) =>
      _havuzlar[bolumId] ?? DersHavuzu(bolum: bolumId, donem: '', dersler: const []);

  /// Gömülü dosyalar + telefondaki son sürümler. İnternet gerektirmez.
  Future<void> baslat() async {
    for (final b in kTumHavuzlar) {
      _havuzlar[b.id] = await DersHavuzu.yukle(b);
      _surumler[b.id] = 0;
    }
    final prefs = await SharedPreferences.getInstance();
    for (final b in kTumHavuzlar) {
      final metin = prefs.getString('$_onbellekOneki${b.id}');
      if (metin == null) continue;
      try {
        final j = jsonDecode(metin) as Map<String, dynamic>;
        _havuzlar[b.id] = DersHavuzu.jsondan(b, j);
        _surumler[b.id] = (j['surum'] as num?)?.toInt() ?? 0;
      } catch (e) {
        debugPrint('Kayıtlı havuz okunamadı (${b.id}): $e');
      }
    }
  }

  /// İnternetten daha yeni havuz var mı bakar. Hata olursa sessizce eskisiyle devam eder.
  Future<void> uzaktanGuncelle() async {
    try {
      final uzak = await backend.havuzlariGetir();
      final prefs = await SharedPreferences.getInstance();
      var degisti = false;
      for (final b in kTumHavuzlar) {
        final j = uzak[b.id];
        if (j == null) continue;
        final surum = (j['surum'] as num?)?.toInt() ?? 0;
        if (surum <= (_surumler[b.id] ?? 0)) continue;
        final havuz = DersHavuzu.jsondan(b, j);
        if (havuz.dersler.isEmpty) continue; // boş/bozuk yüklemeyle eldekini silme
        _havuzlar[b.id] = havuz;
        _surumler[b.id] = surum;
        await prefs.setString('$_onbellekOneki${b.id}', jsonEncode(j));
        degisti = true;
      }
      if (degisti) notifyListeners();
    } catch (e) {
      debugPrint('Havuzlar güncellenemedi: $e');
    }
  }
}

final HavuzDeposu havuzDeposu = HavuzDeposu();
