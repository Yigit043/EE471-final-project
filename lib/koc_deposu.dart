import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Koçun takvime eklediği kayıtları ayırt eden iz (açıklamanın sonunda durur).
const String kKocIzi = 'çalışma koçu';

/// Çalışma koçunun sohbeti, planı ve öğrendikleri. Sadece bu cihazda durur.
class KocDeposu extends ChangeNotifier {
  static const _anahtar = 'koc_v2';

  /// {rol: 'user'|'model', metin, secenekler?, uyarilar?, plan?: true, duzeltti?: true}
  List<Map<String, dynamic>> sohbet = [];
  List<Map<String, dynamic>> gunler = []; // son plan
  List<Map<String, dynamic>> ileri = []; // 7 günden sonrası, kaba
  Map<String, String> durumlar = {}; // ders kodu -> durum
  List<String> tercihler = [];
  Map<String, String> takmaAdlar = {}; // ders kodu -> öğrencinin dediği ad
  List<String> yapilanlar = [];
  bool takvimde = false;
  bool _yuklendi = false;

  static List<Map<String, dynamic>> liste(Object? l) =>
      [for (final x in (l as List? ?? const [])) Map<String, dynamic>.from(x as Map)];

  Future<void> yukle() async {
    if (_yuklendi) return;
    _yuklendi = true;
    final ham = (await SharedPreferences.getInstance()).getString(_anahtar);
    if (ham == null) return;
    try {
      final j = jsonDecode(ham) as Map<String, dynamic>;
      sohbet = liste(j['sohbet']);
      gunler = liste(j['gunler']);
      ileri = liste(j['ileri']);
      durumlar = Map<String, String>.from(j['durumlar'] as Map? ?? const {});
      takmaAdlar = Map<String, String>.from(j['takma_adlar'] as Map? ?? const {});
      tercihler = List<String>.from(j['tercihler'] as List? ?? const []);
      yapilanlar = List<String>.from(j['yapilanlar'] as List? ?? const []);
      takvimde = j['takvimde'] == true;
    } catch (_) {
      // Bozuk kayıt: boş başla.
    }
  }

  /// Koçun cevabını sohbete ekler; plan, durum ve tercihleri günceller.
  void cevabiIsle(Map<String, dynamic> j) {
    for (final t in List<String>.from(j['tercihler'] as List? ?? const [])) {
      if (!tercihler.contains(t)) tercihler.add(t);
    }
    for (final d in liste(j['durumlar'])) {
      durumlar['${d['ders']}'] = '${d['durum']}';
    }
    for (final t in (j['takma_adlar'] as Map? ?? const {}).entries) {
      takmaAdVer('${t.key}', '${t.value}');
    }
    final yeniGunler = liste(j['gunler']);
    if (yeniGunler.isNotEmpty) {
      gunler = yeniGunler;
      ileri = liste(j['ileri']);
      takvimde = false;
    }
    final kontrol = j['kontrol'] as Map? ?? const {};
    sohbet.add({
      'rol': 'model',
      'metin': '${j['cevap'] ?? ''}'.trim().isEmpty ? '…' : '${j['cevap']}'.trim(),
      'secenekler': j['secenekler'] ?? const <String>[],
      'uyarilar': j['uyarilar'] ?? const <String>[],
      'yeni_isler': liste(j['yeni_isler']),
      'plan': yeniGunler.isNotEmpty,
      'duzeltti': ((kontrol['duzeltme'] as num?) ?? 0) > 0,
      'duzeltilenler': kontrol['duzeltilenler'] ?? const <String>[],
    });
  }

  /// Sesli görüşmeden çıkan notları işler. Dönen: kaç şey değişti.
  int hafizayaEkle(Map<String, dynamic> j) {
    var adet = 0;
    for (final t in (j['takma_adlar'] as Map? ?? const {}).entries) {
      if (takmaAdVer('${t.key}', '${t.value}') == null) adet++;
    }
    for (final d in (j['durumlar'] as Map? ?? const {}).entries) {
      durumlar['${d.key}'] = '${d.value}';
      adet++;
    }
    for (final s in List<String>.from(j['sil'] as List? ?? const [])) {
      if (tercihler.remove(s)) adet++;
    }
    for (final e in List<String>.from(j['ekle'] as List? ?? const [])) {
      if (!tercihler.contains(e)) {
        tercihler.add(e);
        adet++;
      }
    }
    return adet;
  }

  /// Derse takma ad verir. Ad başka bir derste kullanılıyorsa o dersin kodunu döner, kaydetmez.
  String? takmaAdVer(String kod, String ad) {
    for (final t in takmaAdlar.entries) {
      if (t.key != kod && t.value.toLowerCase() == ad.toLowerCase()) return t.key;
    }
    takmaAdlar[kod] = ad;
    return null;
  }

  /// Takvime eklenmiş planın verilen güne düşen kısmı.
  Map<String, dynamic>? gun(DateTime tarih) {
    if (!takvimde) return null;
    final iso = tarih.toIso8601String().substring(0, 10);
    for (final g in gunler) {
      if (g['tarih'] == iso) return g;
    }
    return null;
  }

  /// O günü kapsayan kaba dönemler (ilk 7 günden sonrası).
  List<Map<String, dynamic>> donemler(DateTime tarih) {
    if (!takvimde) return const [];
    final iso = tarih.toIso8601String().substring(0, 10);
    return [
      for (final d in ileri)
        if ('${d['baslangic']}'.compareTo(iso) <= 0 && '${d['bitis']}'.compareTo(iso) >= 0) d,
    ];
  }

  /// Çalışmayı yapıldı / yapılmadı diye işaretler; koç sonraki planda bunu dikkate alır.
  Future<void> isaretle(Map<String, dynamic> gun, Map<String, dynamic> calisma) async {
    final satir = '${gun['tarih']} ${calisma['ders']} (${calisma['asama']}): ${calisma['ne']}';
    final yapildi = calisma['tamam'] != true;
    calisma['tamam'] = yapildi;
    if (yapildi) {
      yapilanlar.add(satir);
    } else {
      yapilanlar.remove(satir);
    }
    await kaydet();
  }

  Future<void> kaydet() async {
    notifyListeners();
    if (sohbet.length > 60) sohbet = sohbet.sublist(sohbet.length - 60);
    if (yapilanlar.length > 30) yapilanlar = yapilanlar.sublist(yapilanlar.length - 30);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _anahtar,
        jsonEncode({
          'sohbet': sohbet,
          'gunler': gunler,
          'ileri': ileri,
          'durumlar': durumlar,
          'tercihler': tercihler,
          'takma_adlar': takmaAdlar,
          'yapilanlar': yapilanlar,
          'takvimde': takvimde,
        }));
  }
}

final KocDeposu kocDeposu = KocDeposu();
