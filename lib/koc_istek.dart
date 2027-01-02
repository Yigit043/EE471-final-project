import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'asistan.dart' show kAsistanAdresi;
import 'asistan_verisi.dart';
import 'ceviri.dart';
import 'data.dart';
import 'koc_deposu.dart';

/// Öğrenciye gösterilecek bir hata metni.
class KocHatasi implements Exception {
  KocHatasi(this.mesaj);

  final String mesaj;

  @override
  String toString() => mesaj;
}

/// Koçun ihtiyaç duyduğu veri. Notlar, isim ve e-posta gönderilmez.
Future<Map<String, dynamic>> kocVerisi(DersHavuzu havuz, Secimler secimler) async {
  final veri = await asistanVerisiTopla(havuz, secimler);
  veri.remove('notlar');
  return {
    'veri': veri,
    'durumlar': kocDeposu.durumlar,
    'tercihler': kocDeposu.tercihler,
    'takma_adlar': kocDeposu.takmaAdlar,
    'yapilanlar': kocDeposu.yapilanlar,
    'onceki': kocDeposu.gunler,
    'dil': dilAyari.ingilizce ? 'en' : 'tr',
  };
}

Future<Map<String, dynamic>> kocPost(String yol, Map<String, dynamic> govde) async {
  final http.Response yanit;
  try {
    yanit = await http
        .post(Uri.parse('$kAsistanAdresi$yol'),
            headers: {'Content-Type': 'application/json'}, body: jsonEncode(govde))
        .timeout(const Duration(seconds: 150));
  } catch (e) {
    debugPrint('Koç hatası: $e');
    throw KocHatasi('Koça ulaşılamadı. Sunucu çalışıyor mu?');
  }
  final Map<String, dynamic> j;
  try {
    j = jsonDecode(utf8.decode(yanit.bodyBytes)) as Map<String, dynamic>;
  } catch (_) {
    throw KocHatasi('Sunucu hatası (${yanit.statusCode})');
  }
  if (yanit.statusCode != 200) throw KocHatasi('${j['hata'] ?? 'Sunucu hatası (${yanit.statusCode})'}');
  return j;
}

/// Sohbetin son mesajını (öğrencinin yazdığı ya da söylediği) koça sorar, cevabı ve planı
/// depoya işler. Yazılı ve sesli koç aynı yolu kullanır.
Future<Map<String, dynamic>> kocaSor(String mesaj, DersHavuzu havuz, Secimler secimler) async {
  final gecmis = kocDeposu.sohbet.isEmpty
      ? const <Map<String, dynamic>>[]
      : kocDeposu.sohbet.sublist(0, kocDeposu.sohbet.length - 1);
  final govde = await kocVerisi(havuz, secimler);
  final j = await kocPost('/api/koc', {
    ...govde,
    'mesaj': mesaj,
    'sohbet': [
      for (final s in gecmis.length > 10 ? gecmis.sublist(gecmis.length - 10) : gecmis)
        {'rol': s['rol'], 'metin': s['metin']},
    ],
  });
  kocDeposu.cevabiIsle(j);
  await kocDeposu.kaydet();
  return j;
}
