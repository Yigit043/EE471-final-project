import 'backend.dart';
import 'data.dart';
import 'syllabus.dart';

const List<String> _gunAdlari = [
  'Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'
];

/// Soruya gereken veriyi toplar. İsim ve e-posta gönderilmez.
Future<Map<String, dynamic>> asistanVerisiTopla(DersHavuzu havuz, Secimler secimler) async {
  final kodlar = secimler.dersKodlari;

  final program = <Map<String, String>>[];
  for (final kod in kodlar) {
    for (final h in secimler.saatler(kod)) {
      final p = h.split('-');
      if (p.length != 2) continue;
      final gun = int.tryParse(p[0]);
      final no = int.tryParse(p[1]);
      if (gun == null || no == null || gun < 1 || gun > 7) continue;
      if (!kDilimler.any((d) => d.no == no)) continue;
      final d = dilim(no);
      program.add({'gun': _gunAdlari[gun - 1], 'baslangic': d.bas, 'bitis': d.bit, 'ders': kod});
    }
  }
  program.sort((a, b) => _gunAdlari.indexOf(a['gun']!) != _gunAdlari.indexOf(b['gun']!)
      ? _gunAdlari.indexOf(a['gun']!).compareTo(_gunAdlari.indexOf(b['gun']!))
      : a['baslangic']!.compareTo(b['baslangic']!));

  var paylasilan = <Kayit>[];
  try {
    paylasilan = await backend.izle(kodlar).first.timeout(const Duration(seconds: 3));
  } catch (_) {}
  final kayitlar = <Map<String, String>>[
    for (final k in [...engelListesi.suz(paylasilan), ...kisiselNotlar.gosterilecekler(kodlar)])
      if (k.durum != KayitDurumu.gizli && k.tur != KayitTuru.duyuru)
        {
          'ders': k.dersKodu,
          'tur': k.tur.name,
          'baslik': k.baslik,
          'teslim': k.tarih.toIso8601String().substring(0, 16),
          'durum': k.ozel || k.tur == KayitTuru.kisisel
              ? 'kişisel'
              : (k.durum == KayitDurumu.kesin ? 'resmi' : 'onay bekliyor'),
        },
  ];

  final notlar = <String, List<Map<String, dynamic>>>{};
  for (final kod in kodlar) {
    final kalemler = notDefteri.kalemler(kod);
    if (kalemler.isEmpty) continue;
    notlar[kod] = [
      for (final k in kalemler)
        {
          'ad': k.ad,
          'agirlik': _kalemAgirligi(kod, k.tur, kalemler),
          'not': k.gercek,
        },
    ];
  }

  return {
    'dersler': [for (final kod in kodlar) {'kod': kod, 'ad': dersAdi(havuz, secimler, kod)}],
    'program': program,
    'kayitlar': kayitlar,
    'notlar': notlar,
    'syllabus': {
      for (final kod in kodlar)
        if (syllabusDeposu.getir(kod) case final sy?)
          kod: {'haftalar': sy['haftalar'], 'basliklar': sy['basliklar'], 'agirliklar': sy['agirliklar'], 'tarihler': sy['tarihler']},
    },
  };
}

/// Türün toplam ağırlığı, o türdeki kalemlere eşit bölünür (ör. 2 quiz %10 → her biri %5).
double _kalemAgirligi(String kod, NotTuru tur, List<NotKalemi> kalemler) {
  final ayar = notDefteri.turAyari(kod, tur);
  final toplam = ayar.agirlik ?? 0;
  if (toplam <= 0) return 0;
  final adet = ayar.adet ?? kalemler.where((k) => k.tur == tur).length;
  return adet == 0 ? 0 : toplam / adet;
}
