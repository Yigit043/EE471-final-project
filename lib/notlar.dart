import 'package:flutter/material.dart' hide Text;

import 'ceviri.dart';
import 'data.dart';
import 'program.dart';
import 'syllabus.dart';

/// Derslerim'de bir derse dokununca açılan sayfa: ders bilgisi, saatler ve not takibi.
class DersDetaySayfasi extends StatelessWidget {
  const DersDetaySayfasi({
    super.key,
    required this.havuz,
    required this.secimler,
    required this.kod,
  });

  final DersHavuzu havuz;
  final Secimler secimler;
  final String kod;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final ders = havuz.bul(kod);
    return Scaffold(
      appBar: AppBar(title: Text(kod)),
      body: ListenableBuilder(
        listenable: Listenable.merge([secimler, notDefteri, syllabusDeposu]),
        builder: (context, _) {
          final kalemler = notDefteri.kalemler(kod);
          final saatler = secimler.saatler(kod);
          final etiketler = dersEtiketleri(havuz, secimler, kod);
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
            children: [
              // ---- ders bilgisi
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(dersAdi(havuz, secimler, kod), style: tema.textTheme.titleMedium),
                      if (etiketler.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final e in etiketler)
                              Chip(label: Text(e), visualDensity: VisualDensity.compact),
                          ],
                        ),
                      ],
                      if (ders != null && ders.not.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(ders.not, style: TextStyle(color: tema.colorScheme.error)),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Icon(Icons.schedule, size: 18),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(saatler.isEmpty ? 'Saat seçilmedi' : saatOzeti(saatler)),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) =>
                                  SaatSeciciSayfasi(havuz: havuz, secimler: secimler, kod: kod),
                            )),
                            child: const Text('Düzenle'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              // ---- syllabus
              const SizedBox(height: 8),
              SyllabusKarti(kod: kod, ad: dersAdi(havuz, secimler, kod)),
              // ---- not takibi
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 20, 0, 8),
                child: Row(
                  children: [
                    Expanded(child: Text('Not takibi', style: tema.textTheme.titleLarge)),
                    TextButton.icon(
                      icon: const Icon(Icons.percent),
                      label: const Text('Ağırlıklar'),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => _AgirlikDialogu(kod: kod),
                      ),
                    ),
                  ],
                ),
              ),
              _OzetKarti(kod: kod),
              const SizedBox(height: 8),
              if (kalemler.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
                  child: Text(
                    'Bu derste hangi notlandırmalar varsa aşağıdan ekle. Her birine beklediğin notu, '
                    'açıklanınca da gerçek notu yaz; ortalamaların otomatik hesaplanır. '
                    '"Ağırlıklar"dan syllabus\'taki yüzdeleri girersen (ör. 8 quiz toplam %20, '
                    'vize %30) ağırlıklı ortalama hesaplanır.',
                    style: tema.textTheme.bodyMedium,
                  ),
                ),
              for (final k in kalemler) _KalemKarti(key: ValueKey(k.id), kod: kod, kalem: k),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in NotTuru.values)
                    ActionChip(
                      avatar: Icon(t.ikon, size: 18),
                      label: Text('${t.ad} ekle'),
                      onPressed: () => notDefteri.ekle(kod, t),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Genel ortalamalar + her tür için (Quiz, Vize...) ayrı ortalama ve ağırlık.
class _OzetKarti extends StatelessWidget {
  const _OzetKarti({required this.kod});
  final String kod;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final kalemler = notDefteri.kalemler(kod);
    final agirlikli = notDefteri.agirlikliMi(kod);
    final turler = NotTuru.values
        .where((t) =>
            kalemler.any((k) => k.tur == t) || (notDefteri.turAyari(kod, t).agirlik ?? 0) > 0)
        .toList();
    final toplamAgirlik = notDefteri.agirlikToplami(kod);
    final agirlikTamam = (toplamAgirlik - 100).abs() < 0.01;

    Widget kutu(String baslik, double? deger, String alt) => Expanded(
          child: Column(
            children: [
              Text(baslik, style: tema.textTheme.labelMedium, textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(notYaz(deger),
                  style: tema.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.bold, color: tema.colorScheme.primary)),
              Text(alt, style: tema.textTheme.labelSmall, textAlign: TextAlign.center),
            ],
          ),
        );

    return Card(
      color: tema.colorScheme.primaryContainer.withValues(alpha: 0.45),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                kutu('Şu ana kadar', notDefteri.gercekOrtalama(kod), 'açıklanan notlar'),
                kutu('Tahmini', notDefteri.tahminiOrtalama(kod), 'gerçek + tahmin'),
                if (agirlikli)
                  kutu('Toplanan puan', notDefteri.toplananPuan(kod), '100 üzerinden'),
              ],
            ),
            if (turler.isNotEmpty) ...[
              const Divider(height: 24),
              for (final t in turler)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Icon(t.ikon, size: 18),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_turEtiketi(t, kalemler))),
                      Text('G ${notYaz(notDefteri.gercekOrtalama(kod, t))}'
                          '  T ${notYaz(notDefteri.tahminiOrtalama(kod, t))}'),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              if (agirlikli)
                Row(
                  children: [
                    Icon(agirlikTamam ? Icons.check_circle_outline : Icons.warning_amber_rounded,
                        size: 16,
                        color: agirlikTamam ? tema.colorScheme.primary : tema.colorScheme.error),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        agirlikTamam
                            ? 'Ağırlıklar toplamı %100 · G: gerçek, T: tahmin'
                            : 'Ağırlıklar toplamı %${toplamAgirlik.toStringAsFixed(0)} '
                                '(100 olmalı) · G: gerçek, T: tahmin',
                        style: tema.textTheme.labelSmall?.copyWith(
                            color: agirlikTamam ? null : tema.colorScheme.error),
                      ),
                    ),
                  ],
                )
              else
                Text(
                  'Ağırlık girilmediği için düz ortalama gösteriliyor · G: gerçek, T: tahmin',
                  style: tema.textTheme.labelSmall,
                  textAlign: TextAlign.center,
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// "Quiz · %20 · 3/8" gibi.
  String _turEtiketi(NotTuru t, List<NotKalemi> kalemler) {
    final ayar = notDefteri.turAyari(kod, t);
    final girilen = kalemler.where((k) => k.tur == t && k.gercek != null).length;
    final toplam = ayar.adet ?? kalemler.where((k) => k.tur == t).length;
    return [
      t.ad,
      if ((ayar.agirlik ?? 0) > 0) '%${_sayi(ayar.agirlik)}',
      '$girilen/$toplam açıklandı',
    ].join(' · ');
  }
}

String _sayi(double? d) {
  if (d == null) return '';
  return d == d.roundToDouble() ? d.toStringAsFixed(0) : d.toString();
}

/// Her not türü için toplam ağırlık (%) ve adet girilen pencere.
class _AgirlikDialogu extends StatefulWidget {
  const _AgirlikDialogu({required this.kod});
  final String kod;

  @override
  State<_AgirlikDialogu> createState() => _AgirlikDialoguState();
}

class _AgirlikDialoguState extends State<_AgirlikDialogu> {
  late final Map<NotTuru, TextEditingController> _agirlik = {
    for (final t in NotTuru.values)
      t: TextEditingController(text: _sayi(notDefteri.turAyari(widget.kod, t).agirlik)),
  };
  late final Map<NotTuru, TextEditingController> _adet = {
    for (final t in NotTuru.values)
      t: TextEditingController(text: notDefteri.turAyari(widget.kod, t).adet?.toString() ?? ''),
  };
  String? _hata;

  @override
  void dispose() {
    for (final c in [..._agirlik.values, ..._adet.values]) {
      c.dispose();
    }
    super.dispose();
  }

  double get _toplam => _agirlik.values
      .map((c) => double.tryParse(c.text.trim().replaceAll(',', '.')) ?? 0)
      .fold<double>(0, (a, b) => a + b);

  Future<void> _kaydet() async {
    final yeni = <NotTuru, TurAyari>{};
    for (final t in NotTuru.values) {
      final a = _agirlik[t]!.text.trim().replaceAll(',', '.');
      final n = _adet[t]!.text.trim();
      final agirlik = a.isEmpty ? null : double.tryParse(a);
      final adet = n.isEmpty ? null : int.tryParse(n);
      if ((a.isNotEmpty && (agirlik == null || agirlik < 0 || agirlik > 100)) ||
          (n.isNotEmpty && (adet == null || adet < 0 || adet > 30))) {
        setState(() => _hata = '${t.ad}: ağırlık 0-100, adet 0-30 arası bir sayı olmalı.');
        return;
      }
      yeni[t] = TurAyari(agirlik: agirlik, adet: adet);
    }
    await notDefteri.turAyarlariniKaydet(widget.kod, yeni);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final toplam = _toplam;
    return AlertDialog(
      title: const Text('Ağırlıklar'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Syllabus\'taki yüzdeleri gir. Ör. 8 quiz toplam %20 ise '
                  'Quiz satırına 20 ve 8 yaz; her quiz %2,5 sayılır. '
                  'Adet girersen eksik kalemler otomatik eklenir.'),
              const SizedBox(height: 12),
              for (final t in NotTuru.values)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(t.ikon, size: 20),
                      const SizedBox(width: 8),
                      SizedBox(width: 56, child: Text(t.ad)),
                      Expanded(
                        child: TextField(
                          controller: _agirlik[t],
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          textAlign: TextAlign.center,
                          decoration: InputDecoration(
                            labelText: cevir('Ağırlık'),
                            suffixText: '%',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _adet[t],
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          decoration: InputDecoration(
                            labelText: cevir('Adet'),
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                'Toplam: %${toplam.toStringAsFixed(toplam == toplam.roundToDouble() ? 0 : 1)}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: (toplam - 100).abs() < 0.01 || toplam == 0
                      ? null
                      : tema.colorScheme.error,
                ),
              ),
              if (_hata != null) ...[
                const SizedBox(height: 8),
                Text(_hata!, style: TextStyle(color: tema.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        FilledButton(onPressed: _kaydet, child: const Text('Kaydet')),
      ],
    );
  }
}

/// Tek bir notlandırma kalemi (ad, tahmin, gerçek). Yazdıkça kaydedilir.
class _KalemKarti extends StatefulWidget {
  const _KalemKarti({super.key, required this.kod, required this.kalem});

  final String kod;
  final NotKalemi kalem;

  @override
  State<_KalemKarti> createState() => _KalemKartiState();
}

class _KalemKartiState extends State<_KalemKarti> {
  late final _ad = TextEditingController(text: widget.kalem.ad);
  late final _tahmin = TextEditingController(text: _sayi(widget.kalem.tahmin));
  late final _gercek = TextEditingController(text: _sayi(widget.kalem.gercek));
  String? _hata;

  /// Boşsa null; 0-100 dışıysa hata.
  double? _oku(String metin) {
    final t = metin.trim().replaceAll(',', '.');
    if (t.isEmpty) return null;
    final d = double.parse(t);
    if (d < 0 || d > 100) throw const FormatException('aralık');
    return d;
  }

  void _kaydet() {
    try {
      final k = widget.kalem;
      k.ad = _ad.text.trim().isEmpty ? k.tur.ad : _ad.text.trim();
      k.tahmin = _oku(_tahmin.text);
      k.gercek = _oku(_gercek.text);
      setState(() => _hata = null);
      notDefteri.guncellendi();
    } on FormatException {
      setState(() => _hata = 'Not 0 ile 100 arasında bir sayı olmalı.');
    }
  }

  @override
  void dispose() {
    _ad.dispose();
    _tahmin.dispose();
    _gercek.dispose();
    super.dispose();
  }

  Widget _alan(TextEditingController c, String etiket) => Expanded(
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textAlign: TextAlign.center,
          decoration: InputDecoration(
            labelText: cevir(etiket),
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => _kaydet(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final k = widget.kalem;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
        child: Column(
          children: [
            Row(
              children: [
                Icon(k.tur.ikon, size: 20, color: tema.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _ad,
                    style: tema.textTheme.titleSmall,
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: cevir('Adı'),
                    ),
                    onChanged: (_) => _kaydet(),
                  ),
                ),
                IconButton(
                  tooltip: cevir('Sil'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => notDefteri.sil(widget.kod, k.id),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                children: [
                  _alan(_tahmin, 'Tahmin'),
                  const SizedBox(width: 8),
                  _alan(_gercek, 'Gerçek'),
                ],
              ),
            ),
            if (_hata != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 8),
                child: Text(_hata!, style: TextStyle(color: tema.colorScheme.error, fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }
}
