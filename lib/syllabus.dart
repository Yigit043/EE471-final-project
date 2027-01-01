import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'asistan.dart' show kAsistanAdresi;
import 'ceviri.dart';
import 'data.dart';

/// 2026-2027 güz dönemi: 28 Eylül 2026 pazartesi başlar, 17 hafta sürer, 22 Ocak 2027'de biter.
final DateTime kDonemBaslangic = DateTime(2026, 9, 28);
const int kHaftaSayisi = 17;

/// Bugün dönemin kaçıncı haftası? Dönem dışındaysa null. Hafta sonu da o haftaya sayılır.
int? buHafta([DateTime? gun]) {
  final g = gun ?? DateTime.now();
  final fark = DateTime(g.year, g.month, g.day).difference(kDonemBaslangic).inDays;
  if (fark < 0 || fark >= kHaftaSayisi * 7) return null;
  return fark ~/ 7 + 1;
}

String _kisaTarih(String iso) {
  final t = DateTime.parse(iso);
  return '${t.day} ${ayKisaAdlari[t.month]}';
}

/// Okunan syllabus'lar: ders kodu -> sunucudan gelen JSON. Sadece bu telefonda saklanır.
class SyllabusDeposu extends ChangeNotifier {
  static const _anahtar = 'syllabuslar_v1';
  final Map<String, Map<String, dynamic>> _veri = {};

  Map<String, dynamic>? getir(String kod) => _veri[kod];

  Future<void> yukle() async {
    final prefs = await SharedPreferences.getInstance();
    final ham = prefs.getString(_anahtar);
    if (ham == null) return;
    _veri
      ..clear()
      ..addAll((jsonDecode(ham) as Map<String, dynamic>)
          .map((k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map))));
    notifyListeners();
  }

  Future<void> kaydet(String kod, Map<String, dynamic> veri) async {
    _veri[kod] = veri;
    await _yaz();
  }

  Future<void> sil(String kod) async {
    _veri.remove(kod);
    await _yaz();
  }

  Future<void> _yaz() async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_anahtar, jsonEncode(_veri));
  }
}

final SyllabusDeposu syllabusDeposu = SyllabusDeposu();

/// Syllabus türü -> not takibindeki tür. Sunum not takibinde "Proje" sayılır;
/// katılım ve diğer türlerin karşılığı yok, listede görünür ama uygulanmaz.
const Map<String, NotTuru> _notTurleri = {
  'quiz': NotTuru.quiz,
  'vize': NotTuru.vize,
  'final': NotTuru.finalSinavi,
  'odev': NotTuru.odev,
  'proje': NotTuru.proje,
  'sunum': NotTuru.proje,
  'lab': NotTuru.lab,
};

const Map<String, String> _turAdlari = {'sunum': 'Sunum', 'katilim': 'Katılım', 'diger': 'Diğer'};

// ------------------------------------------------------------ ders sayfasındaki kart

/// Ders detay sayfasında: syllabus yoksa "yükle", varsa bu haftanın konusu.
class SyllabusKarti extends StatelessWidget {
  const SyllabusKarti({super.key, required this.kod, required this.ad});

  final String kod;
  final String ad;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final sy = syllabusDeposu.getir(kod);
    final hafta = buHafta();
    String alt;
    if (sy == null) {
      alt = cevir('PDF, Excel ya da fotoğraf yükle; konular haftalara, sınavlar takvime, ağırlıklar not takibine yerleşsin.');
    } else {
      final konu = (sy['haftalar'] as List).cast<Map>().where((h) => h['hafta'] == hafta).firstOrNull;
      final basliklar = (sy['basliklar'] as List? ?? const []).length;
      alt = basliklar > 0
          ? '$basliklar ${cevir('konu başlığı')}'
          : hafta == null
          ? cevir('Dönem dışındayız.')
          : '${cevir('Bu hafta')} ($hafta. ${cevir('hafta')}): ${konu?['konu'] ?? cevir('konu yazmıyor')}';
    }
    return Card(
      child: ListTile(
        leading: Icon(sy == null ? Icons.upload_file : Icons.menu_book_outlined, color: tema.colorScheme.primary),
        title: const Text('Syllabus'),
        subtitle: m.Text(alt),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => SyllabusSayfasi(kod: kod, ad: ad),
        )),
      ),
    );
  }
}

// ------------------------------------------------------------ syllabus sayfası

class SyllabusSayfasi extends StatefulWidget {
  const SyllabusSayfasi({super.key, required this.kod, required this.ad});

  final String kod;
  final String ad;

  @override
  State<SyllabusSayfasi> createState() => _SyllabusSayfasiState();
}

class _SyllabusSayfasiState extends State<SyllabusSayfasi> {
  bool _yukleniyor = false;
  String? _hata;
  final Set<int> _secili = {};
  final Set<int> _eklenen = {};
  bool _agirlikUygulandi = false;

  Future<void> _dosyaSec() async {
    const grup = XTypeGroup(
      label: 'Syllabus',
      extensions: ['pdf', 'xlsx', 'txt', 'jpg', 'jpeg', 'png', 'webp', 'heic'],
      mimeTypes: [
        'application/pdf',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'text/plain',
        'image/jpeg',
        'image/png',
        'image/webp',
        'image/heic',
      ],
      uniformTypeIdentifiers: ['com.adobe.pdf', 'org.openxmlformats.spreadsheetml.sheet', 'public.plain-text', 'public.image'],
    );
    // Fotoğraf birden fazla sayfa olabilir; hepsi birlikte tek syllabus olarak okunur.
    final dosyalar = await openFiles(acceptedTypeGroups: [grup]);
    if (dosyalar.isEmpty) return;
    setState(() {
      _yukleniyor = true;
      _hata = null;
    });
    try {
      final istek = http.MultipartRequest('POST', Uri.parse('$kAsistanAdresi/api/syllabus'))
        ..fields['ders_kodu'] = widget.kod
        ..fields['ders_adi'] = widget.ad;
      for (final d in dosyalar) {
        istek.files.add(http.MultipartFile.fromBytes('dosya', await d.readAsBytes(), filename: d.name));
      }
      final yanit = await http.Response.fromStream(await istek.send().timeout(const Duration(seconds: 150)));
      final j = jsonDecode(utf8.decode(yanit.bodyBytes)) as Map<String, dynamic>;
      if (yanit.statusCode != 200) throw Exception(j['hata'] ?? 'Sunucu hatası (${yanit.statusCode})');
      await syllabusDeposu.kaydet(widget.kod, j);
      setState(() {
        _secili
          ..clear()
          ..addAll(List.generate((j['tarihler'] as List).length, (i) => i));
        _eklenen.clear();
        _agirlikUygulandi = false;
      });
    } catch (e) {
      setState(() => _hata = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _yukleniyor = false);
    }
  }

  Future<void> _agirliklariUygula(List<Map> agirliklar) async {
    // Aynı not türüne düşenler (ör. proje + sunum) toplanır.
    final yeni = <NotTuru, TurAyari>{};
    for (final a in agirliklar) {
      final tur = _notTurleri[a['tur']];
      if (tur == null) continue;
      final onceki = yeni[tur];
      final agirlik = (a['agirlik'] as num?)?.toDouble() ?? 0;
      final adet = (a['adet'] as num?)?.toInt() ?? 1;
      yeni[tur] = onceki == null
          ? TurAyari(agirlik: agirlik, adet: (a['adet'] as num?)?.toInt())
          : TurAyari(agirlik: (onceki.agirlik ?? 0) + agirlik, adet: (onceki.adet ?? 1) + adet);
    }
    await notDefteri.turAyarlariniKaydet(widget.kod, yeni);
    setState(() => _agirlikUygulandi = true);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ağırlıklar not takibine eklendi.')));
    }
  }

  Future<void> _tarihleriEkle(List<Map> tarihler) async {
    var sayi = 0;
    for (final i in _secili.toList()..sort()) {
      if (_eklenen.contains(i) || i >= tarihler.length) continue;
      final t = tarihler[i];
      final tur = KayitTuru.values.byName(t['tur'] as String);
      final gun = DateTime.parse(t['tarih'] as String);
      final tahmini = t['tahmini'] == true;
      await kisiselNotlar.ekle(
        tur: tur,
        dersKodu: widget.kod,
        baslik: tahmini ? '${t['baslik']} (${t['hafta']}. hafta)' : t['baslik'] as String,
        aciklama: tahmini ? 'Syllabus: tarih yazmıyor, haftanın pazartesine kondu' : 'Syllabus',
        tarih: DateTime(gun.year, gun.month, gun.day, tur == KayitTuru.odev ? 23 : 9, tur == KayitTuru.odev ? 59 : 0),
      );
      _eklenen.add(i);
      sayi++;
    }
    setState(() {});
    if (mounted && sayi > 0) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: m.Text('$sayi ${cevir('tarih takvimine eklendi.')}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return ListenableBuilder(
      listenable: syllabusDeposu,
      builder: (context, _) {
        final sy = syllabusDeposu.getir(widget.kod);
        return Scaffold(
          appBar: AppBar(
            title: m.Text('${widget.kod} · Syllabus'),
            actions: [
              if (sy != null && !_yukleniyor)
                IconButton(
                  tooltip: cevir('Yeni syllabus yükle'),
                  icon: const Icon(Icons.upload_file),
                  onPressed: _dosyaSec,
                ),
              if (sy != null && !_yukleniyor)
                IconButton(
                  tooltip: cevir('Sil'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => syllabusDeposu.sil(widget.kod),
                ),
            ],
          ),
          body: _yukleniyor
              ? const Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text('Syllabus okunuyor…'),
                  ]),
                )
              : (sy == null ? _bos(tema) : _icerik(tema, sy)),
        );
      },
    );
  }

  Widget _bos(ThemeData tema) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.menu_book_outlined, size: 56, color: tema.colorScheme.primary),
            const SizedBox(height: 16),
            Text('Bu dersin syllabus dosyasını yükle (PDF, Excel ya da fotoğraf).',
                textAlign: TextAlign.center, style: tema.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'Yapay zekâ dosyayı okur: konuları dönemin haftalarına, sınav ve teslimleri takvime, '
              'not ağırlıklarını not takibine yerleştirir. Hiçbir şey sen onaylamadan eklenmez.',
              textAlign: TextAlign.center,
              style: tema.textTheme.bodyMedium,
            ),
            if (_hata != null) ...[
              const SizedBox(height: 16),
              m.Text(_hata!, textAlign: TextAlign.center, style: TextStyle(color: tema.colorScheme.error)),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _dosyaSec,
              icon: const Icon(Icons.upload_file),
              label: const Text('Dosya seç'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _baslik(ThemeData tema, String metin, {Widget? sag}) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 0, 8),
        child: Row(children: [
          Expanded(child: Text(metin, style: tema.textTheme.titleLarge)),
          if (sag != null) sag,
        ]),
      );

  Widget _icerik(ThemeData tema, Map<String, dynamic> sy) {
    final agirliklar = (sy['agirliklar'] as List? ?? const []).cast<Map>();
    final tarihler = (sy['tarihler'] as List? ?? const []).cast<Map>();
    final haftalar = (sy['haftalar'] as List? ?? const []).cast<Map>();
    final basliklar = (sy['basliklar'] as List? ?? const []);
    final simdi = buHafta();
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
      children: [
        if (_hata != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: m.Text(_hata!, style: TextStyle(color: tema.colorScheme.error)),
          ),
        if (sy['hoca'] != null || sy['kitap'] != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (sy['hoca'] != null)
                  Row(children: [
                    const Icon(Icons.person_outline, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: m.Text('${sy['hoca']}')),
                  ]),
                if (sy['kitap'] != null) ...[
                  const SizedBox(height: 6),
                  Row(children: [
                    const Icon(Icons.book_outlined, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: m.Text('${sy['kitap']}')),
                  ]),
                ],
              ]),
            ),
          ),

        // ---- ağırlıklar
        if (agirliklar.isNotEmpty) ...[
          _baslik(tema, 'Not ağırlıkları',
              sag: _agirlikUygulandi
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(Icons.check_circle, color: Colors.green),
                    )
                  : TextButton.icon(
                      onPressed: () => _agirliklariUygula(agirliklar),
                      icon: const Icon(Icons.percent),
                      label: const Text('Not takibine uygula'),
                    )),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(children: [
                for (final a in agirliklar)
                  ListTile(
                    dense: true,
                    leading: Icon(_notTurleri[a['tur']]?.ikon ?? Icons.grade_outlined),
                    title: m.Text(a['ad'] as String? ??
                        cevir(_turAdlari[a['tur']] ?? _notTurleri[a['tur']]?.ad ?? '${a['tur']}')),
                    subtitle: m.Text([
                      if (a['adet'] != null) '${a['adet']} ${cevir('adet')}',
                      if (_notTurleri[a['tur']] == null) cevir('not takibinde karşılığı yok'),
                    ].join(' · ')),
                    trailing: m.Text('%${(a['agirlik'] as num).toStringAsFixed((a['agirlik'] as num) % 1 == 0 ? 0 : 1)}',
                        style: tema.textTheme.titleMedium),
                  ),
              ]),
            ),
          ),
        ],

        // ---- tarihler
        if (tarihler.isNotEmpty) ...[
          _baslik(tema, 'Sınav ve teslimler',
              sag: TextButton.icon(
                onPressed: _secili.difference(_eklenen).isEmpty ? null : () => _tarihleriEkle(tarihler),
                icon: const Icon(Icons.event_available),
                label: const Text('Takvime ekle'),
              )),
          Card(
            child: Column(children: [
              for (var i = 0; i < tarihler.length; i++)
                CheckboxListTile(
                  value: _eklenen.contains(i) || _secili.contains(i),
                  onChanged: _eklenen.contains(i)
                      ? null
                      : (v) => setState(() => v == true ? _secili.add(i) : _secili.remove(i)),
                  secondary: Icon(KayitTuru.values.byName(tarihler[i]['tur'] as String).ikon),
                  title: m.Text('${tarihler[i]['baslik']}'),
                  subtitle: m.Text([
                    _kisaTarih(tarihler[i]['tarih'] as String),
                    if (tarihler[i]['hafta'] != null) '${tarihler[i]['hafta']}. ${cevir('hafta')}',
                    if (tarihler[i]['tahmini'] == true) cevir('tarih yazmıyor, haftanın başı'),
                    if (_eklenen.contains(i)) cevir('takvimde'),
                  ].join(' · ')),
                ),
            ]),
          ),
        ],

        // ---- haftalar
        if (haftalar.isNotEmpty) ...[
          _baslik(tema, 'Haftalık plan'),
          Card(
            child: Column(children: [
              for (final h in haftalar)
                Container(
                  color: h['hafta'] == simdi ? tema.colorScheme.primaryContainer : null,
                  child: ListTile(
                    leading: CircleAvatar(
                      radius: 16,
                      backgroundColor: h['hafta'] == simdi ? tema.colorScheme.primary : tema.colorScheme.surfaceContainerHighest,
                      foregroundColor: h['hafta'] == simdi ? tema.colorScheme.onPrimary : tema.colorScheme.onSurface,
                      child: m.Text('${h['hafta']}', style: const TextStyle(fontSize: 13)),
                    ),
                    title: m.Text('${h['konu']}'),
                    subtitle: m.Text('${_kisaTarih(h['baslangic'] as String)} – ${_kisaTarih(h['bitis'] as String)}'
                        '${h['hafta'] == simdi ? ' · ${cevir('bu hafta')}' : ''}'),
                  ),
                ),
            ]),
          ),
        ],

        // ---- haftalara bölünmemiş konular
        if (basliklar.isNotEmpty) ...[
          _baslik(tema, 'Konular'),
          Card(
            child: Column(children: [
              for (var i = 0; i < basliklar.length; i++)
                ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 14,
                    backgroundColor: tema.colorScheme.surfaceContainerHighest,
                    foregroundColor: tema.colorScheme.onSurface,
                    child: m.Text('${i + 1}', style: const TextStyle(fontSize: 12)),
                  ),
                  title: m.Text('${basliklar[i]}', style: tema.textTheme.bodyLarge),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text('Bu syllabus konuları haftalara bölmemiş, o yüzden sırayla listelendi.',
                style: tema.textTheme.bodySmall),
          ),
        ],
        if (haftalar.isEmpty && basliklar.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Konular bulunamadı. Konuların olduğu sayfayı da ekleyip yeniden yükle.',
                textAlign: TextAlign.center, style: tema.textTheme.bodyMedium),
          ),
        const SizedBox(height: 12),
        m.Text('${cevir('Okuyan model')}: ${sy['model'] ?? '-'} · ${sy['sure'] ?? '-'} sn',
            style: tema.textTheme.bodySmall, textAlign: TextAlign.center),
      ],
    );
  }
}
