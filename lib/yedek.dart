import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:shared_preferences/shared_preferences.dart';

import 'backend.dart';
import 'bildirim.dart' show navigatorKey;
import 'ceviri.dart';
import 'data.dart';
import 'hazirlik.dart' show programAlaniniGuncelle;
import 'mufredat.dart' show profil;

/// Okul e-postasıyla giriş yapmış kullanıcının cihazdaki verilerini hesabına yedekler.
///
/// - Bir şey değişince birkaç saniye sonra yedek güncellenir.
/// - Aynı hesapla yeni bir cihazda giriş yapınca yedek geri gelir.
/// - Aynı cihazda çıkış/giriş yapınca hiçbir şey kaybolmaz (çıkış verileri silmez;
///   girişte hangisi daha yeniyse o geçerli olur).
/// - Giriş yapmayan kullanıcının verisi sadece cihazda kalır.
class BulutYedek {
  /// Yedeklenen anahtarlar. Programlar bölüme göre ayrı anahtarlarda: program_v2_ehm vb.
  static const _tamAnahtarlar = {
    'bolum',
    'hazirlik_sinifi',
    'hazirlik_soruldu',
    'tema',
    'dil',
    'kisisel_notlar_v1',
    'engellenenler_v1',
    'not_defteri_v1',
    'not_turu_ayarlari_v1',
    'profil_v1',
  };
  static const _onekler = ['program_v2_', 'ozel_dersler_v1_', 'cakisma_notlari_v1_'];

  static const _zamanAnahtari = 'yedek_yerel_zaman'; // son yerel değişiklik (ms)
  static const _hesapAnahtari = 'yedek_hesap'; // bu cihazın en son eşitlendiği hesap

  static bool yedeklenir(String anahtar) =>
      _tamAnahtarlar.contains(anahtar) || _onekler.any(anahtar.startsWith);

  late Future<void> Function() _yenidenYukle;
  Timer? _zamanlayici;
  String? _sonAnlik;
  bool _mesgul = false;
  String _sonOturum = '';

  /// [izlenenler] değişince yedek güncellenir. [yenidenYukle] geri yüklemeden sonra
  /// bütün verileri tercihlerden yeniden okur.
  Future<void> baslat({
    required List<Listenable> izlenenler,
    required Future<void> Function() yenidenYukle,
  }) async {
    _yenidenYukle = yenidenYukle;
    _sonAnlik = jsonEncode(await anlik());
    for (final l in izlenenler) {
      l.addListener(_degisti);
    }
    backend.oturumDegisti.addListener(_oturumDegisti);
    _oturumDegisti();
  }

  /// Yedeklenecek bütün değerler: anahtar -> {t: tür, v: değer}.
  static Future<Map<String, dynamic>> anlik() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final sonuc = <String, dynamic>{};
    for (final k in prefs.getKeys().where(yedeklenir).toList()..sort()) {
      final v = prefs.get(k);
      if (v is String) {
        sonuc[k] = {'t': 's', 'v': v};
      } else if (v is bool) {
        sonuc[k] = {'t': 'b', 'v': v};
      } else if (v is int) {
        sonuc[k] = {'t': 'i', 'v': v};
      } else if (v is double) {
        sonuc[k] = {'t': 'd', 'v': v};
      } else if (v is List) {
        sonuc[k] = {'t': 'l', 'v': v.map((e) => '$e').toList()};
      }
    }
    return sonuc;
  }

  static Future<void> _yaz(SharedPreferences prefs, Map<String, dynamic> veri) async {
    for (final k in prefs.getKeys().where(yedeklenir).toList()) {
      if (!veri.containsKey(k)) await prefs.remove(k);
    }
    for (final e in veri.entries) {
      if (!yedeklenir(e.key)) continue;
      final d = Map<String, dynamic>.from(e.value as Map);
      final v = d['v'];
      switch (d['t']) {
        case 's':
          await prefs.setString(e.key, v as String);
        case 'b':
          await prefs.setBool(e.key, v as bool);
        case 'i':
          await prefs.setInt(e.key, (v as num).toInt());
        case 'd':
          await prefs.setDouble(e.key, (v as num).toDouble());
        case 'l':
          await prefs.setStringList(e.key, List<String>.from(v as List));
      }
    }
  }

  void _degisti() {
    if (_mesgul) return;
    _zamanlayici?.cancel();
    _zamanlayici = Timer(const Duration(seconds: 4), () async {
      final simdi = jsonEncode(await anlik());
      if (simdi == _sonAnlik) return; // gerçekte bir şey değişmedi
      _sonAnlik = simdi;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_zamanAnahtari, DateTime.now().millisecondsSinceEpoch);
      await _gonder();
    });
  }

  Future<void> _gonder() async {
    if (!backend.dogrulandi) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final zaman = prefs.getInt(_zamanAnahtari) ?? DateTime.now().millisecondsSinceEpoch;
      await backend.yedekKaydet(await anlik(), zaman);
      await prefs.setInt(_zamanAnahtari, zaman);
      await prefs.setString(_hesapAnahtari, backend.eposta);
    } catch (e) {
      debugPrint('Yedek gönderilemedi: $e');
    }
  }

  Future<void> _oturumDegisti() async {
    final oturum = backend.dogrulandi ? backend.eposta : '';
    if (oturum == _sonOturum) return;
    _sonOturum = oturum;
    if (oturum.isEmpty || _mesgul) return;
    _mesgul = true;
    try {
      await _giristeEsitle(oturum);
    } catch (e) {
      debugPrint('Yedek eşitlenemedi: $e');
    } finally {
      _mesgul = false;
    }
  }

  Future<void> _giristeEsitle(String hesap) async {
    final prefs = await SharedPreferences.getInstance();
    final uzak = await backend.yedekGetir();
    final yerelZaman = prefs.getInt(_zamanAnahtari);
    final sonHesap = prefs.getString(_hesapAnahtari);

    if (uzak == null) {
      await _gonder(); // hesabın ilk yedeği
      return;
    }
    if (sonHesap == hesap) {
      // Aynı cihaz, aynı hesap: hangisi yeniyse o.
      if (yerelZaman == null || uzak.zaman > yerelZaman) {
        await _geriYukle(uzak, sessiz: true);
      } else if (yerelZaman > uzak.zaman) {
        await _gonder();
      }
      return;
    }
    // Bu cihaz bu hesapla ilk kez eşitleniyor (yeni telefon ya da başka hesap).
    if (yerelZaman == null) {
      await _geriYukle(uzak);
      return;
    }
    final hesaptaki = await _sor(uzak.zaman);
    if (hesaptaki == null) return; // karar verilmedi: dokunma, sonra tekrar sorulur
    if (hesaptaki) {
      await _geriYukle(uzak);
    } else {
      await _gonder();
    }
  }

  Future<void> _geriYukle(HesapYedegi uzak, {bool sessiz = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await _yaz(prefs, uzak.veri);
    await prefs.setInt(_zamanAnahtari, uzak.zaman);
    await prefs.setString(_hesapAnahtari, backend.eposta);
    await _yenidenYukle();
    _sonAnlik = jsonEncode(await anlik());
    if (sessiz) return;
    final context = navigatorKey.currentContext;
    if (context != null && context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Hesabındaki programın ve notların geri yüklendi.')),
      );
    }
  }

  /// true: hesaptakini getir, false: bu cihazdakini kullan, null: karar yok.
  Future<bool?> _sor(int uzakZaman) async {
    final context = navigatorKey.currentContext;
    if (context == null || !context.mounted) return null;
    final t = DateTime.fromMillisecondsSinceEpoch(uzakZaman);
    final tarih = '${t.day}.${t.month}.${t.year} '
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.cloud_sync_outlined),
        title: const Text('Hesabında kayıtlı veriler var'),
        content: Text(
          'Bu hesabın son yedeği: $tarih.\n\n'
          'Bu cihazda da program ve notlar var. Hangisini kullanalım? '
          'Seçmediğin taraftaki veriler silinir.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Bu cihazdakini')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Hesabımdakini')),
        ],
      ),
    );
  }
}

final BulutYedek bulutYedek = BulutYedek();

/// main'den çağrılır (ilk kare çizildikten sonra, soru penceresi açılabilsin diye).
Future<void> yedeklemeyiBaslat(Secimler secimler) => bulutYedek.baslat(
      izlenenler: [
        secimler,
        profil,
        notDefteri,
        kisiselNotlar,
        engelListesi,
        bolumAyari,
        temaAyari,
        dilAyari,
      ],
      yenidenYukle: () async {
        await temaAyari.yukle();
        await dilAyari.yukle();
        await bolumAyari.yukle();
        await notDefteri.yukle();
        await profil.yukle();
        await kisiselNotlar.yukle();
        await engelListesi.yukle();
        await programAlaniniGuncelle(secimler, zorla: true);
      },
    );
