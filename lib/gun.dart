import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import 'assignments.dart';
import 'backend.dart';
import 'calisma_kocu.dart';
import 'ceviri.dart';
import 'data.dart';
import 'koc_deposu.dart';

/// Takvimde bir güne basınca açılan geniş gün sayfası: o günün sınav ve teslimleri,
/// koçun planı, kişisel notlar ve dersler. Oklarla önceki / sonraki güne geçilir.
class GunSayfasi extends StatefulWidget {
  const GunSayfasi({
    super.key,
    required this.havuz,
    required this.secimler,
    required this.tarih,
    required this.paylasilan,
  });

  final DersHavuzu havuz;
  final Secimler secimler;
  final DateTime tarih;

  /// Takvimin elindeki kayıtlar: sayfa açılır açılmaz dolu gelsin.
  final List<Kayit> paylasilan;

  @override
  State<GunSayfasi> createState() => _GunSayfasiState();
}

class _GunSayfasiState extends State<GunSayfasi> {
  late DateTime _gun = gunBasi(widget.tarih);
  late final Stream<List<Kayit>> _akis = backend.izle(widget.secimler.dersKodlari);

  @override
  void initState() {
    super.initState();
    kocDeposu.yukle().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _git(int fark) => setState(() => _gun = DateTime(_gun.year, _gun.month, _gun.day + fark));

  bool _buGunde(Kayit k) =>
      !gunBasi(k.tarih).isAfter(_gun) && !gunBasi(k.bitis ?? k.tarih).isBefore(_gun);

  /// O günün dersleri; art arda gelen saatler tek satırda birleşir.
  List<({String kod, String bas, String bit})> _dersler() {
    final sonuc = <({String kod, String bas, String bit})>[];
    for (final kod in widget.secimler.dersKodlari) {
      final nolar = <int>[];
      for (final h in widget.secimler.saatler(kod)) {
        final p = h.split('-');
        if (p.length != 2 || int.tryParse(p[0]) != _gun.weekday) continue;
        final no = int.tryParse(p[1]);
        if (no != null && kDilimler.any((d) => d.no == no)) nolar.add(no);
      }
      nolar.sort();
      for (var i = 0; i < nolar.length; i++) {
        final ilk = nolar[i];
        while (i + 1 < nolar.length && nolar[i + 1] == nolar[i] + 1) {
          i++;
        }
        sonuc.add((kod: kod, bas: dilim(ilk).bas, bit: dilim(nolar[i]).bit));
      }
    }
    sonuc.sort((a, b) => a.bas.compareTo(b.bas));
    return sonuc;
  }

  String _baslik() {
    final fark = DateTime.utc(_gun.year, _gun.month, _gun.day)
        .difference(DateTime.utc(DateTime.now().year, DateTime.now().month, DateTime.now().day))
        .inDays;
    final yakin = switch (fark) { 0 => ' · Bugün', 1 => ' · Yarın', _ => '' };
    return '${_gun.day} ${kAyAdlari[_gun.month]} ${kGunAdlari[_gun.weekday]}$yakin';
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_baslik()),
        actions: [
          IconButton(
              tooltip: cevir('Önceki gün'), onPressed: () => _git(-1), icon: const Icon(Icons.chevron_left)),
          IconButton(
              tooltip: cevir('Sonraki gün'), onPressed: () => _git(1), icon: const Icon(Icons.chevron_right)),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'gun-koc',
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => CalismaKocuSayfasi(havuz: widget.havuz, secimler: widget.secimler),
        )),
        icon: const Icon(Icons.route_outlined),
        label: const Text('Koça sor'),
      ),
      body: StreamBuilder<List<Kayit>>(
        stream: _akis,
        initialData: widget.paylasilan,
        builder: (context, snap) => ListenableBuilder(
          listenable: Listenable.merge([kisiselNotlar, kocDeposu, engelListesi]),
          builder: (context, _) => _icerik(tema, snap.data ?? const []),
        ),
      ),
    );
  }

  Widget _icerik(ThemeData tema, List<Kayit> paylasilan) {
    final kocGunu = kocDeposu.gun(_gun);
    final donemler = kocDeposu.donemler(_gun);
    final kayitlar = [
      ...engelListesi.suz(paylasilan),
      ...kisiselNotlar.gosterilecekler(widget.secimler.dersKodlari),
    ].where((k) => k.durum != KayitDurumu.gizli && _buGunde(k)).toList();
    final onemli = [
      for (final t in const [KayitTuru.sinav, KayitTuru.odev, KayitTuru.etkinlik, KayitTuru.duyuru])
        ...kayitlar.where((k) => k.tur == t),
    ];
    // Koçun planı aşağıda ayrıntılı gösterildiği için takvimdeki kopyası tekrar yazılmaz.
    final notlar = kayitlar
        .where((k) => k.tur == KayitTuru.kisisel && !(kocGunu != null && k.aciklama.endsWith(kKocIzi)))
        .toList();
    final dersler = _dersler();
    final bos = onemli.isEmpty && notlar.isEmpty && dersler.isEmpty && kocGunu == null && donemler.isEmpty;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            if (bos)
              Padding(
                padding: const EdgeInsets.only(top: 64),
                child: Column(children: [
                  Icon(Icons.wb_sunny_outlined, size: 48, color: tema.colorScheme.outline),
                  const SizedBox(height: 12),
                  const Text('Bu gün boş. Dinlen ya da koçtan bir öneri al.', textAlign: TextAlign.center),
                ]),
              ),
            if (onemli.isNotEmpty) ...[
              _bolum(tema, Icons.priority_high, 'Sınav ve teslimler'),
              for (final k in onemli) KayitKarti(kayit: k, havuz: widget.havuz, secimler: widget.secimler),
            ],
            if (kocGunu != null || donemler.isNotEmpty) ...[
              _bolum(tema, Icons.route_outlined, 'Çalışma planın'),
              if (kocGunu != null) KocGunKarti(gun: kocGunu, baslik: 'Koçun önerisi'),
              for (final d in donemler)
                Card(
                  child: ListTile(
                    leading: Icon(Icons.timelapse, color: tema.colorScheme.secondary),
                    title: m.Text('${d['ders']}'),
                    subtitle: m.Text('${d['ne']}'),
                  ),
                ),
            ],
            if (dersler.isNotEmpty) ...[
              _bolum(tema, Icons.school_outlined, 'Dersler'),
              Card(
                child: Column(children: [
                  for (final d in dersler)
                    ListTile(
                      leading: SizedBox(
                        width: 52,
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          m.Text(d.bas, style: tema.textTheme.titleSmall),
                          m.Text(d.bit, style: tema.textTheme.bodySmall),
                        ]),
                      ),
                      title: m.Text(d.kod),
                      subtitle: Text(dersAdi(widget.havuz, widget.secimler, d.kod)),
                    ),
                ]),
              ),
            ],
            if (notlar.isNotEmpty) ...[
              _bolum(tema, Icons.sticky_note_2_outlined, 'Kişisel notların'),
              for (final k in notlar) KayitKarti(kayit: k, havuz: widget.havuz, secimler: widget.secimler),
            ],
          ],
        ),
      ),
    );
  }

  Widget _bolum(ThemeData tema, IconData ikon, String ad) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: Row(children: [
          Icon(ikon, size: 20, color: tema.colorScheme.primary),
          const SizedBox(width: 8),
          Text(ad, style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        ]),
      );
}
