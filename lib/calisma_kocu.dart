import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import 'ceviri.dart';
import 'data.dart';
import 'koc_deposu.dart';
import 'koc_istek.dart';
import 'sesli_koc.dart';

// Çalışma koçu: öğrenciyle konuşur, derslerin neresinde olduğunu öğrenir ve gün gün
// hangi dersi nasıl çalışmanın iyi olacağını önerir. Saat saat program yapmaz.
// Sohbet, plan ve koçun öğrendikleri sadece bu cihazda durur.

const List<String> _hazirMesajlar = [
  'Bu haftayı planla',
  'Bugün ne çalışsam?',
  'Bugün hiç çalışamadım',
  'Sınavım öne çekildi',
];

const Map<String, String> _durumAdlari = {
  'baslamadi': 'konuya başlamadı',
  'konu': 'konuyu çalışıyor',
  'pekistirme': 'pekiştiriyor',
  'soru': 'soru çözüyor',
};

class CalismaKocuSayfasi extends StatefulWidget {
  const CalismaKocuSayfasi({super.key, required this.havuz, required this.secimler});

  final DersHavuzu havuz;
  final Secimler secimler;

  @override
  State<CalismaKocuSayfasi> createState() => _CalismaKocuSayfasiState();
}

class _CalismaKocuSayfasiState extends State<CalismaKocuSayfasi> {
  final _depo = kocDeposu;

  /// Sesli görüşmenin notları sayfa kapandıktan sonra da gelebilir.
  void _depoDegisti() {
    if (mounted) setState(() {});
  }

  final _girdi = TextEditingController();
  final _kaydirma = ScrollController();
  bool _hazir = false;
  bool _bekliyor = false;
  String? _hata;
  String _sonMesaj = '';

  @override
  void initState() {
    super.initState();
    _depo.yukle().then((_) {
      if (!mounted) return;
      setState(() => _hazir = true);
      _depo.addListener(_depoDegisti);
      _asagiKaydir();
    });
  }

  @override
  void dispose() {
    _depo.removeListener(_depoDegisti);
    _girdi.dispose();
    _kaydirma.dispose();
    super.dispose();
  }

  void _asagiKaydir() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_kaydirma.hasClients) {
        _kaydirma.animateTo(_kaydirma.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  // ------------------------------------------------------------ istek

  Future<void> _gonder([String? hazir]) async {
    final mesaj = (hazir ?? _girdi.text).trim();
    if (mesaj.isEmpty || _bekliyor || !_hazir) return;
    _girdi.clear();
    setState(() => _depo.sohbet.add({'rol': 'user', 'metin': mesaj}));
    await _depo.kaydet(); // cevap gelmese de mesaj kaybolmasın
    await _sor(mesaj);
  }

  Future<void> _sor(String mesaj) async {
    setState(() {
      _sonMesaj = mesaj;
      _bekliyor = true;
      _hata = null;
    });
    _asagiKaydir();
    try {
      await kocaSor(mesaj, widget.havuz, widget.secimler);
    } on KocHatasi catch (e) {
      if (mounted) setState(() => _hata = e.mesaj);
    } finally {
      if (mounted) setState(() => _bekliyor = false);
      _asagiKaydir();
    }
  }

  // ------------------------------------------------------------ plan

  /// Koçun takvimdeki eski önerilerini siler, yeni planı gün gün yazar.
  Future<void> _takvimeEkle() async {
    final simdi = DateTime.now();
    final eskiler = kisiselNotlar
        .gosterilecekler(widget.secimler.dersKodlari)
        .where((k) => k.aciklama.endsWith(kKocIzi) && k.tarih.isAfter(simdi))
        .toList();
    for (final k in eskiler) {
      await kisiselNotlar.sil(k.id);
    }
    for (final g in _depo.gunler) {
      for (final c in KocDeposu.liste(g['calismalar'])) {
        await kisiselNotlar.ekle(
          dersKodu: c['ders'] as String,
          baslik: 'Çalışma: ${c['ne']}',
          aciklama: 'gün içinde · $kKocIzi',
          tarih: DateTime.parse('${g['tarih']}T23:59'), // belirli bir saati yok
        );
        // Kayıt kimliği zamandan üretiliyor; aynı ana denk gelmesin.
        await Future<void>.delayed(const Duration(milliseconds: 3));
      }
    }
    _depo.takvimde = true;
    await _depo.kaydet();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Plan takvimine eklendi.')));
  }

  Future<void> _sesliAc() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SesliKocSayfasi(havuz: widget.havuz, secimler: widget.secimler),
    ));
    if (!mounted) return;
    setState(() {}); // konuşmada değişen plan ve sohbet burada da görünsün
    _asagiKaydir();
  }

  Future<void> _temizle() async {
    final emin = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sohbet silinsin mi?'),
        content: const Text('Sohbet ve plan silinir. Koçun senden öğrendikleri kalır.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sil')),
        ],
      ),
    );
    if (emin != true) return;
    setState(() {
      _depo.sohbet = [];
      _depo.gunler = [];
      _depo.ileri = [];
      _depo.takvimde = false;
      _hata = null;
    });
    await _depo.kaydet();
  }

  // ------------------------------------------------------------ arayüz

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final sonPlan = _depo.sohbet.lastIndexWhere((s) => s['plan'] == true);
    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          Icon(Icons.route_outlined, size: 22),
          SizedBox(width: 8),
          Text('Çalışma koçu'),
        ]),
        actions: [
          TextButton.icon(
            onPressed: _bekliyor ? null : _sesliAc,
            icon: const Icon(Icons.call_outlined, size: 20),
            label: const Text('Konuş'),
          ),
          if (_depo.sohbet.isNotEmpty)
            IconButton(
              tooltip: cevir('Sohbeti sil'),
              onPressed: _bekliyor ? null : _temizle,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  controller: _kaydirma,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  children: [
                    if (_depo.durumlar.isNotEmpty || _depo.tercihler.isNotEmpty || _depo.takmaAdlar.isNotEmpty) _bilinenler(tema),
                    if (_hazir && _depo.sohbet.isEmpty) const _Karsilama(),
                    for (var i = 0; i < _depo.sohbet.length; i++) ...[
                      _Balon(mesaj: _depo.sohbet[i]),
                      for (final y in _depo.sohbet[i]['yeni_isler'] as List? ?? const [])
                        _yeniIsKarti(tema, y as Map<String, dynamic>),
                      if (i == sonPlan) ..._planGorunumu(tema, _depo.sohbet[i]),
                    ],
                    if (!_bekliyor && _depo.sohbet.isNotEmpty) _secenekler(),
                    if (_bekliyor)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Row(children: [
                          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                          SizedBox(width: 10),
                          Expanded(child: Text('Koç durumunu düşünüyor…')),
                        ]),
                      ),
                    if (_hata != null)
                      Card(
                        color: tema.colorScheme.errorContainer,
                        child: ListTile(
                          title: Text(_hata!),
                          trailing: TextButton(
                            onPressed: () => _sor(_sonMesaj),
                            child: const Text('Tekrar dene'),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          _altBolum(tema),
        ],
      ),
    );
  }

  /// Koçun sorusuna tek dokunuşla cevap.
  Widget _secenekler() {
    final son = _depo.sohbet.last;
    final liste = List<String>.from(son['secenekler'] as List? ?? const []);
    if (son['rol'] != 'model' || liste.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        for (final s in liste) ActionChip(label: m.Text(s), onPressed: () => _gonder(s)),
      ]),
    );
  }

  Widget _bilinenler(ThemeData tema) => Card(
        child: ExpansionTile(
          shape: const Border(),
          leading: const Icon(Icons.psychology_alt_outlined),
          title: Text('Koçun senden öğrendikleri', style: tema.textTheme.labelLarge),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in _depo.takmaAdlar.entries)
                InputChip(
                  avatar: const Icon(Icons.record_voice_over_outlined, size: 16),
                  label: m.Text('${t.key} = ${t.value}'),
                  onDeleted: () {
                    setState(() => _depo.takmaAdlar.remove(t.key));
                    _depo.kaydet();
                  },
                ),
              for (final d in _depo.durumlar.entries)
                InputChip(
                  label: m.Text('${d.key}: ${cevir(_durumAdlari[d.value] ?? d.value)}'),
                  onDeleted: () {
                    setState(() => _depo.durumlar.remove(d.key));
                    _depo.kaydet();
                  },
                ),
              for (final t in _depo.tercihler)
                InputChip(
                  label: m.Text(t),
                  onDeleted: () {
                    setState(() => _depo.tercihler.remove(t));
                    _depo.kaydet();
                  },
                ),
            ]),
          ],
        ),
      );

  List<Widget> _planGorunumu(ThemeData tema, Map<String, dynamic> mesaj) => [
        for (final u in List<String>.from(mesaj['uyarilar'] as List? ?? const []))
          Card(
            color: tema.colorScheme.tertiaryContainer,
            child: ListTile(
              dense: true,
              leading: Icon(Icons.warning_amber_rounded, color: tema.colorScheme.onTertiaryContainer),
              title: m.Text(u, style: TextStyle(color: tema.colorScheme.onTertiaryContainer)),
            ),
          ),
        for (final g in _depo.gunler) KocGunKarti(gun: g),
        if (_depo.ileri.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Sonraki günler', style: tema.textTheme.titleSmall?.copyWith(color: tema.colorScheme.primary)),
                for (final d in _depo.ileri)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: m.Text('${_kisaTarih('${d['baslangic']}')} – ${_kisaTarih('${d['bitis']}')} · '
                        '${d['ders']}\n${d['ne']}'),
                  ),
              ]),
            ),
          ),
        KontrolKarti(mesaj: mesaj),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.tonalIcon(
            onPressed: _bekliyor || _depo.takvimde ? null : _takvimeEkle,
            icon: Icon(_depo.takvimde ? Icons.check : Icons.event_available_outlined, size: 18),
            label: Text(_depo.takvimde ? 'Takvimine eklendi' : 'Planı takvimime ekle'),
          ),
        ),
        const SizedBox(height: 12),
      ];

  /// Öğrencinin sohbette söylediği, takvimde olmayan sınav/teslim.
  Widget _yeniIsKarti(ThemeData tema, Map<String, dynamic> y) {
    final eklendi = y['eklendi'] == true;
    final tur = KayitTuru.values.byName(y['tur'] as String);
    return Card(
      child: ListTile(
        leading: Icon(Icons.event_note_outlined, color: tema.colorScheme.primary),
        title: m.Text('${y['ders']} · ${y['baslik']}'),
        subtitle: m.Text('${_kisaTarih('${y['tarih']}')} · ${cevir(tur.ad)}'),
        trailing: eklendi
            ? const Icon(Icons.check_circle, color: Colors.green)
            : FilledButton.tonal(
                onPressed: () async {
                  setState(() => y['eklendi'] = true);
                  await kisiselNotlar.ekle(
                    tur: tur,
                    dersKodu: y['ders'] as String,
                    baslik: y['baslik'] as String,
                    aciklama: 'Koçla konuşurken eklendi',
                    tarih: DateTime.parse(y['tarih'] as String),
                  );
                  await _depo.kaydet();
                },
                child: const Text('Kendime ekle'),
              ),
      ),
    );
  }

  Widget _altBolum(ThemeData tema) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final s in _hazirMesajlar)
                  Padding(
                    padding: const EdgeInsets.only(right: 6, bottom: 8),
                    child: ActionChip(label: Text(s), onPressed: _bekliyor ? null : () => _gonder(cevir(s))),
                  ),
              ]),
            ),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _girdi,
                  enabled: !_bekliyor,
                  maxLength: 1000,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _gonder(),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: cevir('Koça durumunu anlat…'),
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
              ),
            ]),
          ]),
        ),
      );
}

String _kisaTarih(String iso) {
  final t = DateTime.parse(iso);
  return '${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')}';
}

class _Balon extends StatelessWidget {
  const _Balon({required this.mesaj});

  final Map<String, dynamic> mesaj;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final ben = mesaj['rol'] == 'user';
    return Align(
      alignment: ben ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 540),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: ben ? tema.colorScheme.primaryContainer : tema.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(16),
        ),
        child: SelectableText('${mesaj['metin']}', style: tema.textTheme.bodyMedium),
      ),
    );
  }
}

/// Planın denetlendiğini gösterir; koç ilk taslağında hata yaptıysa dokununca hangileri olduğu açılır.
class KontrolKarti extends StatelessWidget {
  const KontrolKarti({super.key, required this.mesaj});

  final Map<String, dynamic> mesaj;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final liste = List<String>.from(mesaj['duzeltilenler'] as List? ?? const []);
    if (liste.isEmpty) {
      return Card(
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.verified_outlined, color: Colors.green),
          title: Text(mesaj['duzeltti'] == true ? 'Kontrol edildi, koç hatasını düzeltti' : 'Kontrol edildi, hata yok'),
        ),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        leading: Icon(Icons.auto_fix_high, color: tema.colorScheme.primary),
        title: m.Text('${liste.length} ${cevir('hata bulundu, koç düzeltti')}', style: tema.textTheme.titleSmall),
        subtitle: Text('İlk taslakta ne yanlıştı?', style: tema.textTheme.bodySmall),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          for (final d in liste)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.check_circle, size: 18, color: Colors.green),
                const SizedBox(width: 8),
                Expanded(child: m.Text(d, style: tema.textTheme.bodyMedium)),
              ]),
            ),
        ],
      ),
    );
  }
}

class _Karsilama extends StatelessWidget {
  const _Karsilama();

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(children: [
        Icon(Icons.route_outlined, size: 48, color: tema.colorScheme.primary),
        const SizedBox(height: 12),
        Text('Haftanı birlikte planlayalım.', style: tema.textTheme.titleMedium),
        const SizedBox(height: 6),
        const Text('Bana derslerinde nerede olduğunu anlat. Hangi gün neye çalışman iyi olur, birlikte bakalım.',
            textAlign: TextAlign.center),
      ]),
    );
  }
}

/// Planın bir günü. baslik verilmezse gün adı ve tarih yazılır.
class KocGunKarti extends StatelessWidget {
  const KocGunKarti({super.key, required this.gun, this.baslik});

  final Map<String, dynamic> gun;
  final String? baslik;

  static const _asamalar = {
    'baslangic': ('Başlangıç', Icons.flag_outlined),
    'konu': ('Konu', Icons.menu_book_outlined),
    'pekistirme': ('Pekiştirme', Icons.repeat),
    'soru': ('Soru çözümü', Icons.edit_note),
    'teslim': ('Ödev/proje', Icons.construction_outlined),
  };
  static const _yukler = {'hafif': 'Hafif gün', 'orta': 'Orta yoğunluk', 'yogun': 'Yoğun gün'};

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: kocDeposu, builder: (context, _) => _kart(context));

  Widget _kart(BuildContext context) {
    final tema = Theme.of(context);
    final tarih = _kisaTarih(gun['tarih'] as String);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            m.Text(baslik == null ? '${cevir('${gun['gun']}')} · $tarih' : cevir(baslik!),
                style: tema.textTheme.titleSmall?.copyWith(color: tema.colorScheme.primary)),
            const Spacer(),
            Text(_yukler[gun['yuk']] ?? '', style: tema.textTheme.labelSmall),
            const SizedBox(width: 8),
          ]),
          for (final c in gun['calismalar'] as List) _satir(tema, c as Map<String, dynamic>),
        ]),
      ),
    );
  }

  Widget _satir(ThemeData tema, Map<String, dynamic> c) {
    final (ad, ikon) = _asamalar[c['asama']] ?? ('Konu', Icons.menu_book_outlined);
    final tamam = c['tamam'] == true;
    final neden = '${c['neden'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 2, right: 10),
          child: Icon(ikon, size: 20, color: tema.colorScheme.secondary),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            m.Text('${c['ders']} · ${cevir(ad)}', style: tema.textTheme.labelLarge),
            m.Text('${c['ne']}',
                style: tema.textTheme.bodyMedium
                    ?.copyWith(decoration: tamam ? TextDecoration.lineThrough : null)),
            if (neden.isNotEmpty)
              m.Text(neden, style: tema.textTheme.bodySmall?.copyWith(color: tema.colorScheme.onSurfaceVariant)),
          ]),
        ),
        Checkbox(value: tamam, onChanged: (_) => kocDeposu.isaretle(gun, c)),
      ]),
    );
  }
}
