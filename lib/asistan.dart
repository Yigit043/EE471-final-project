import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart' as stt;

import 'backend.dart';
import 'ceviri.dart';
import 'data.dart';
import 'dogrulama.dart';
import 'syllabus.dart';

/// Asistan sunucusunun adresi. Chrome'da çalışırken bilgisayardaki sunucu.
/// Telefonda denemek için: flutter run --dart-define=ASISTAN_ADRESI=http://<bilgisayar-ip>:8000
const String kAsistanAdresi =
    String.fromEnvironment('ASISTAN_ADRESI', defaultValue: 'http://localhost:8000');

const List<String> _gunAdlari = [
  'Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'
];

const List<String> _ornekSorular = [
  'Bu hafta neyim var?',
  'EE451 dersinde bu hafta hangi konu var?',
  'EE451 ödevine ne zaman başlamalıyım?',
  'EE333 finalinden kaç almam lazım ki ortalamam 70 olsun?',
  "What's due this week?",
];

class _Mesaj {
  _Mesaj(this.rol, this.metin, {this.araclar = const [], this.oneriler = const [], this.hata = false});

  final String rol; // 'user' | 'model'
  final String metin;
  final List<String> araclar;
  final List<_Oneri> oneriler;
  final bool hata;
}

class _SunucuHatasi implements Exception {
  _SunucuHatasi(this.mesaj);

  final String mesaj;
}

class _Oneri {
  _Oneri(this.veri);

  final Map<String, dynamic> veri;
  String durum = 'bekliyor'; // bekliyor | eklendi | vazgecildi

  bool get kayitMi => veri['tip'] == 'kayit';

  bool get sadeceKendim => veri['sadece_kendim'] == true;
}

/// Uygulamanın verisiyle çalışan LLM asistanı (Gemini, araç kullanma).
class AsistanSayfasi extends StatefulWidget {
  const AsistanSayfasi({super.key, required this.havuz, required this.secimler});

  final DersHavuzu havuz;
  final Secimler secimler;

  @override
  State<AsistanSayfasi> createState() => _AsistanSayfasiState();
}

class _AsistanSayfasiState extends State<AsistanSayfasi> {
  final _girdi = TextEditingController();
  final _kaydirma = ScrollController();
  final List<_Mesaj> _mesajlar = [];
  bool _bekliyor = false;

  // Sesli giriş: konuşma telefonun/tarayıcının kendi tanıyıcısıyla yazıya çevrilir.
  final stt.SpeechToText _ses = stt.SpeechToText();
  bool _sesHazir = false;
  bool _dinliyor = false;

  Future<void> _mikrofon() async {
    if (_dinliyor) {
      await _ses.stop();
      setState(() => _dinliyor = false);
      return;
    }
    if (!_sesHazir) {
      _sesHazir = await _ses.initialize(
        onStatus: (durum) {
          if ((durum == 'done' || durum == 'notListening') && mounted) setState(() => _dinliyor = false);
        },
        onError: (_) {
          if (mounted) setState(() => _dinliyor = false);
        },
      );
      if (!_sesHazir) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Mikrofon kullanılamıyor. İzin verdiğinden emin ol.')));
        }
        return;
      }
    }
    setState(() => _dinliyor = true);
    await _ses.listen(
      localeId: dilAyari.ingilizce ? 'en_US' : 'tr_TR',
      listenFor: const Duration(seconds: 20),
      pauseFor: const Duration(seconds: 3),
      onResult: (sonuc) {
        // Söylenen yazıya dökülür ama gönderilmez: öğrenci kontrol edip düzeltir, sonra Gönder'e basar.
        setState(() {
          _girdi.text = sonuc.recognizedWords;
          _girdi.selection = TextSelection.collapsed(offset: _girdi.text.length);
          if (sonuc.finalResult) _dinliyor = false;
        });
      },
    );
  }

  @override
  void dispose() {
    _ses.cancel();
    _girdi.dispose();
    _kaydirma.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ veri

  /// Soruya gereken veriyi toplar. İsim ve e-posta gönderilmez.
  Future<Map<String, dynamic>> _veriTopla() async {
    final secimler = widget.secimler;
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
      'dersler': [for (final kod in kodlar) {'kod': kod, 'ad': dersAdi(widget.havuz, secimler, kod)}],
      'program': program,
      'kayitlar': kayitlar,
      'notlar': notlar,
      'syllabus': {
        for (final kod in kodlar)
          if (syllabusDeposu.getir(kod) case final sy?)
            kod: {'haftalar': sy['haftalar'], 'agirliklar': sy['agirliklar'], 'tarihler': sy['tarihler']},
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

  // ------------------------------------------------------------ istek

  Future<void> _gonder([String? hazir]) async {
    final metin = (hazir ?? _girdi.text).trim();
    if (metin.isEmpty || _bekliyor) return;
    _girdi.clear();
    final gecmis = [
      for (final m in _mesajlar)
        if (!m.hata) {'rol': m.rol, 'metin': m.metin},
    ];
    setState(() {
      _mesajlar.add(_Mesaj('user', metin));
      _bekliyor = true;
    });
    _asagiKaydir();

    try {
      final veri = await _veriTopla();
      final yanit = await http
          .post(
            Uri.parse('$kAsistanAdresi/api/asistan'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'mesaj': metin, 'gecmis': gecmis, 'veri': veri}),
          )
          .timeout(const Duration(seconds: 120));
      final j = jsonDecode(utf8.decode(yanit.bodyBytes)) as Map<String, dynamic>;
      if (yanit.statusCode != 200) throw _SunucuHatasi('${j['hata'] ?? 'Sunucu hatası (${yanit.statusCode})'}');
      setState(() => _mesajlar.add(_Mesaj(
            'model',
            (j['cevap'] as String?)?.trim().isNotEmpty == true ? j['cevap'] as String : '…',
            araclar: List<String>.from(j['araclar'] as List? ?? const []),
            oneriler: [
              for (final o in (j['oneriler'] as List? ?? const [])) _Oneri(Map<String, dynamic>.from(o as Map)),
            ],
          )));
    } on _SunucuHatasi catch (e) {
      setState(() => _mesajlar.add(_Mesaj('model', e.mesaj, hata: true)));
    } catch (e) {
      setState(() => _mesajlar.add(_Mesaj(
            'model',
            'Asistana ulaşılamadı. Sunucu çalışıyor mu? ($e)',
            hata: true,
          )));
    } finally {
      if (mounted) setState(() => _bekliyor = false);
      _asagiKaydir();
    }
  }

  void _asagiKaydir() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_kaydirma.hasClients) {
        _kaydirma.animateTo(_kaydirma.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  // ------------------------------------------------------------ öneriler

  Future<void> _uygula(_Oneri o, {bool paylas = false}) async {
    final v = o.veri;
    try {
      if (o.kayitMi && !paylas) {
        // Sadece kendim için: giriş ve onay yok, sadece bu telefonda durur.
        await kisiselNotlar.ekle(
          tur: KayitTuru.values.byName(v['tur'] as String),
          dersKodu: v['ders'] as String,
          baslik: v['baslik'] as String,
          aciklama: 'Asistan ile eklendi',
          tarih: DateTime.parse(v['tarih'] as String),
        );
      } else if (o.kayitMi) {
        // Ortak kayıt: önce öğrenci doğrulaması (uygulamanın normal akışı).
        if (!await dogrulamaIste(context)) return;
        await backend.ekle(
          tur: KayitTuru.values.byName(v['tur'] as String),
          dersKodu: v['ders'] as String,
          baslik: v['baslik'] as String,
          aciklama: 'Asistan ile eklendi',
          tarih: DateTime.parse(v['tarih'] as String),
        );
      } else {
        await kisiselNotlar.ekle(
          dersKodu: v['ders'] as String,
          baslik: 'Çalışma: ${v['konu']}',
          aciklama: '${v['baslangic']}–${v['bitis']} · asistan önerisi',
          tarih: DateTime.parse('${v['tarih']}T${v['baslangic']}'),
        );
      }
      setState(() => o.durum = 'eklendi');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(!o.kayitMi
              ? 'Çalışma takvime eklendi.'
              : (paylas ? 'Kayıt eklendi.' : 'Sadece sana eklendi.')),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: m.Text('Eklenemedi: $e')));
      }
    }
  }

  // ------------------------------------------------------------ arayüz

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          Icon(Icons.auto_awesome, size: 22),
          SizedBox(width: 8),
          Text('Asistan'),
        ]),
      ),
      body: Column(
        children: [
          Expanded(
            child: _mesajlar.isEmpty
                ? _BosEkran(onSec: _gonder)
                : ListView.builder(
                    controller: _kaydirma,
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    itemCount: _mesajlar.length + (_bekliyor ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i == _mesajlar.length) return const _Yaziyor();
                      final mesaj = _mesajlar[i];
                      return _Balon(mesaj: mesaj, onUygula: _uygula, onVazgec: (o) => setState(() => o.durum = 'vazgecildi'));
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Row(
                children: [
                  IconButton.filledTonal(
                    tooltip: cevir(_dinliyor ? 'Dinlemeyi durdur' : 'Sesle sor'),
                    onPressed: _bekliyor ? null : _mikrofon,
                    icon: Icon(_dinliyor ? Icons.stop : Icons.mic),
                    style: _dinliyor
                        ? IconButton.styleFrom(
                            backgroundColor: tema.colorScheme.error, foregroundColor: tema.colorScheme.onError)
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _girdi,
                      enabled: !_bekliyor,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _gonder(),
                      decoration: InputDecoration(
                        hintText: cevir(_dinliyor ? 'Dinliyorum…' : 'Bir şey sor…'),
                        filled: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: cevir('Gönder'),
                    onPressed: _bekliyor ? null : () => _gonder(),
                    icon: const Icon(Icons.send),
                    style: IconButton.styleFrom(backgroundColor: tema.colorScheme.primary),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BosEkran extends StatelessWidget {
  const _BosEkran({required this.onSec});

  final void Function(String) onSec;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome, size: 48, color: tema.colorScheme.primary),
            const SizedBox(height: 12),
            Text('Programın, ödevlerin ve notların hakkında sor.',
                textAlign: TextAlign.center, style: tema.textTheme.titleMedium),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final s in _ornekSorular)
                  ActionChip(label: m.Text(s), onPressed: () => onSec(s)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Yaziyor extends StatelessWidget {
  const _Yaziyor();

  @override
  Widget build(BuildContext context) {
    return const Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 10),
          Text('Düşünüyor…'),
        ]),
      ),
    );
  }
}

class _Balon extends StatelessWidget {
  const _Balon({required this.mesaj, required this.onUygula, required this.onVazgec});

  final _Mesaj mesaj;
  final Future<void> Function(_Oneri, {bool paylas}) onUygula;
  final void Function(_Oneri) onVazgec;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final ben = mesaj.rol == 'user';
    final renk = mesaj.hata
        ? tema.colorScheme.errorContainer
        : (ben ? tema.colorScheme.primaryContainer : tema.colorScheme.surfaceContainerHigh);
    return Align(
      alignment: ben ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          crossAxisAlignment: ben ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (mesaj.araclar.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 2),
                child: Wrap(spacing: 4, runSpacing: 4, children: [
                  for (final a in mesaj.araclar)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: tema.colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: m.Text('🔧 $a',
                          style: tema.textTheme.labelSmall?.copyWith(color: tema.colorScheme.onSecondaryContainer)),
                    ),
                ]),
              ),
            Container(
              margin: const EdgeInsets.symmetric(vertical: 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: renk, borderRadius: BorderRadius.circular(16)),
              child: SelectableText(mesaj.metin, style: tema.textTheme.bodyMedium),
            ),
            for (final o in mesaj.oneriler) _OneriKarti(oneri: o, onUygula: onUygula, onVazgec: onVazgec),
          ],
        ),
      ),
    );
  }
}

class _OneriKarti extends StatelessWidget {
  const _OneriKarti({required this.oneri, required this.onUygula, required this.onVazgec});

  Widget _secenek(bool birincil, String etiket, IconData ikon, VoidCallback bas) => birincil
      ? FilledButton.icon(onPressed: bas, icon: Icon(ikon, size: 18), label: Text(etiket))
      : OutlinedButton.icon(onPressed: bas, icon: Icon(ikon, size: 18), label: Text(etiket));

  final _Oneri oneri;
  final Future<void> Function(_Oneri, {bool paylas}) onUygula;
  final void Function(_Oneri) onVazgec;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final v = oneri.veri;
    final baslik = oneri.kayitMi
        ? '${v['ders']} · ${v['baslik']}'
        : '${v['ders']} · ${v['konu']}';
    final alt = oneri.kayitMi
        ? '${(v['tarih'] as String).replaceFirst('T', ' ')} · ${KayitTuru.values.byName(v['tur'] as String).ad}'
        : '${v['tarih']} · ${v['baslangic']}–${v['bitis']} · Çalışma';
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(oneri.kayitMi ? Icons.event_note_outlined : Icons.schedule, size: 20, color: tema.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(child: m.Text(baslik, style: tema.textTheme.titleSmall)),
            ]),
            Padding(
              padding: const EdgeInsets.only(left: 28, top: 2),
              child: m.Text(alt, style: tema.textTheme.bodySmall),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: switch (oneri.durum) {
                'eklendi' => const Padding(
                    padding: EdgeInsets.all(8),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.check_circle, size: 18, color: Colors.green),
                      SizedBox(width: 6),
                      Text('Eklendi'),
                    ]),
                  ),
                'vazgecildi' => const Padding(padding: EdgeInsets.all(8), child: Text('Vazgeçildi')),
                _ => Wrap(spacing: 4, alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    TextButton(onPressed: () => onVazgec(oneri), child: const Text('Vazgeç')),
                    if (!oneri.kayitMi)
                      FilledButton.icon(
                        onPressed: () => onUygula(oneri),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Ekle'),
                      )
                    else ...[
                      // Öğrenci "kendim için" dediyse önce o, yoksa paylaşmak öne çıkar.
                      _secenek(oneri.sadeceKendim, 'Kendime ekle', Icons.person_outline,
                          () => onUygula(oneri, paylas: false)),
                      _secenek(!oneri.sadeceKendim, 'Sınıfla paylaş', Icons.groups_outlined,
                          () => onUygula(oneri, paylas: true)),
                    ],
                  ]),
              },
            ),
          ],
        ),
      ),
    );
  }
}
