import 'package:flutter/material.dart' hide Text;

import 'ceviri.dart';
import 'assignments.dart';
import 'backend.dart';
import 'data.dart';
import 'home.dart';

/// Akademik takvim: haftalık ders programından ayrı, sınav / ödev / etkinlik
/// (isteğe bağlı duyuru) tarihlerini aylık takvimde ya da liste halinde gösterir.
class TakvimSekmesi extends StatefulWidget {
  const TakvimSekmesi({super.key, required this.havuz, required this.secimler});

  final DersHavuzu havuz;
  final Secimler secimler;

  @override
  State<TakvimSekmesi> createState() => _TakvimSekmesiState();
}

class _TakvimSekmesiState extends State<TakvimSekmesi> {
  late DateTime _ay = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _secili = gunBasi(DateTime.now());
  bool _listeGorunumu = false;
  final Set<KayitTuru> _turler = {
    KayitTuru.sinav,
    KayitTuru.odev,
    KayitTuru.etkinlik,
    KayitTuru.kisisel,
  };

  String _akisAnahtari = '';
  Stream<List<Kayit>>? _akis;

  Stream<List<Kayit>> _akisiAl() {
    final kodlar = widget.secimler.dersKodlari;
    final anahtar = kodlar.join(',');
    if (_akis == null || anahtar != _akisAnahtari) {
      _akisAnahtari = anahtar;
      _akis = backend.izle(kodlar);
    }
    return _akis!;
  }

  /// Her günün kayıtları; etkinlik ise aralıktaki her güne yazılır.
  Map<DateTime, List<Kayit>> _gunlereDagit(List<Kayit> kayitlar) {
    final sonuc = <DateTime, List<Kayit>>{};
    for (final k in kayitlar) {
      var gun = gunBasi(k.tarih);
      final son = gunBasi(k.bitis ?? k.tarih);
      while (!gun.isAfter(son)) {
        sonuc.putIfAbsent(gun, () => []).add(k);
        gun = DateTime(gun.year, gun.month, gun.day + 1);
      }
    }
    // Önce sınavlar, sonra ödevler, etkinlikler, duyurular.
    const sira = [
      KayitTuru.sinav,
      KayitTuru.odev,
      KayitTuru.etkinlik,
      KayitTuru.duyuru,
      KayitTuru.kisisel,
    ];
    for (final liste in sonuc.values) {
      liste.sort((a, b) => sira.indexOf(a.tur).compareTo(sira.indexOf(b.tur)));
    }
    return sonuc;
  }

  void _ayDegistir(int fark) => setState(() => _ay = DateTime(_ay.year, _ay.month + fark));

  void _bugune() => setState(() {
        final simdi = DateTime.now();
        _ay = DateTime(simdi.year, simdi.month);
        _secili = gunBasi(simdi);
      });

  @override
  Widget build(BuildContext context) {
    if (widget.secimler.bos) {
      return const BosDurum(
        ikon: Icons.calendar_month_outlined,
        mesaj: 'Takvimde sınav ve ödevlerini görmek için önce "Derslerim" sekmesinden derslerini seç.',
      );
    }
    final tema = Theme.of(context);

    return StreamBuilder<List<Kayit>>(
      stream: _akisiAl(),
      builder: (context, snap) {
        final kayitlar = [
          ...engelListesi.suz(snap.data ?? const <Kayit>[]),
          ...kisiselNotlar.gosterilecekler(widget.secimler.dersKodlari),
        ].where((k) => k.durum != KayitDurumu.gizli && _turler.contains(k.tur)).toList();

        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                          value: false, label: Text('Ay'), icon: Icon(Icons.calendar_month)),
                      ButtonSegment(
                          value: true, label: Text('Liste'), icon: Icon(Icons.view_agenda_outlined)),
                    ],
                    selected: {_listeGorunumu},
                    onSelectionChanged: (s) => setState(() => _listeGorunumu = s.first),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final t in KayitTuru.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        avatar: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: t.renk(tema.brightness),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        label: Text(t.ad),
                        selected: _turler.contains(t),
                        showCheckmark: false,
                        onSelected: (secildi) => setState(() {
                          secildi ? _turler.add(t) : _turler.remove(t);
                        }),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (_listeGorunumu)
              ..._liste(tema, kayitlar)
            else
              ..._ayGorunumu(tema, kayitlar),
          ],
        );
      },
    );
  }

  // ------------------------------------------------------------ ay görünümü

  List<Widget> _ayGorunumu(ThemeData tema, List<Kayit> kayitlar) {
    final gunler = _gunlereDagit(kayitlar);
    final seciliKayitlar = gunler[_secili] ?? const <Kayit>[];
    return [
      Row(
        children: [
          IconButton(
            tooltip: cevir('Önceki ay'),
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _ayDegistir(-1),
          ),
          Expanded(
            child: Text('${kAyAdlari[_ay.month]} ${_ay.year}',
                textAlign: TextAlign.center, style: tema.textTheme.titleMedium),
          ),
          IconButton(
            tooltip: cevir('Sonraki ay'),
            icon: const Icon(Icons.chevron_right),
            onPressed: () => _ayDegistir(1),
          ),
          TextButton(onPressed: _bugune, child: const Text('Bugün')),
        ],
      ),
      Row(
        children: [
          for (var g = 1; g <= 7; g++)
            Expanded(
              child: Center(
                child: Text(
                  kGunKisa[g],
                  style: tema.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: g >= 6 ? tema.colorScheme.outline : null,
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 4),
      _ayIzgarasi(tema, gunler),
      const SizedBox(height: 4),
      Text('Dolu renk: kesinleşti · Çerçeveli: onay bekliyor · Yeşil: kişisel notun',
          textAlign: TextAlign.center, style: tema.textTheme.labelSmall),
      const Divider(height: 28),
      Text(
        '${_secili.day} ${kAyAdlari[_secili.month]} ${kGunAdlari[_secili.weekday]}',
        style: tema.textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      if (seciliKayitlar.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text('Bu gün için kayıt yok.', style: tema.textTheme.bodyMedium),
        )
      else
        for (final k in seciliKayitlar)
          KayitKarti(kayit: k, havuz: widget.havuz, secimler: widget.secimler),
    ];
  }

  Widget _ayIzgarasi(ThemeData tema, Map<DateTime, List<Kayit>> gunler) {
    final ilk = DateTime(_ay.year, _ay.month, 1);
    final bosluk = ilk.weekday - 1;
    final gunSayisi = DateTime(_ay.year, _ay.month + 1, 0).day;
    final satirSayisi = ((bosluk + gunSayisi) / 7).ceil();
    final bugun = gunBasi(DateTime.now());

    return Column(
      children: [
        for (var satir = 0; satir < satirSayisi; satir++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var sutun = 0; sutun < 7; sutun++)
                  Expanded(
                    child: _gunHucresi(
                        tema, satir * 7 + sutun - bosluk + 1, gunSayisi, bugun, gunler),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _gunHucresi(ThemeData tema, int gunNo, int gunSayisi, DateTime bugun,
      Map<DateTime, List<Kayit>> gunler) {
    if (gunNo < 1 || gunNo > gunSayisi) return const SizedBox(height: 74);
    final tarih = DateTime(_ay.year, _ay.month, gunNo);
    final secili = tarih == _secili;
    final bugunMu = tarih == bugun;
    final kayitlar = gunler[tarih] ?? const <Kayit>[];
    final haftaSonu = tarih.weekday >= 6;
    const enFazla = 2;

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() => _secili = tarih),
      child: Container(
        constraints: const BoxConstraints(minHeight: 74),
        margin: const EdgeInsets.all(1.5),
        padding: const EdgeInsets.fromLTRB(2, 4, 2, 4),
        decoration: BoxDecoration(
          color: secili
              ? tema.colorScheme.primaryContainer
              : haftaSonu
                  ? tema.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5)
                  : tema.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(8),
          border: bugunMu
              ? Border.all(color: tema.colorScheme.primary, width: 2)
              : Border.all(color: tema.colorScheme.outlineVariant.withValues(alpha: 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '$gunNo',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: bugunMu || secili ? FontWeight.bold : FontWeight.w500,
                color: secili
                    ? tema.colorScheme.onPrimaryContainer
                    : haftaSonu
                        ? tema.colorScheme.outline
                        : null,
              ),
            ),
            const SizedBox(height: 3),
            for (final k in kayitlar.take(enFazla)) _etiket(tema, k),
            if (kayitlar.length > enFazla)
              Text('+${kayitlar.length - enFazla}',
                  textAlign: TextAlign.center,
                  style: tema.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  /// Gün hücresindeki renkli ders kodu etiketi.
  Widget _etiket(ThemeData tema, Kayit k) {
    final renk = k.tur.renk(tema.brightness);
    final kesin = k.durum == KayitDurumu.kesin;
    return Container(
      margin: const EdgeInsets.only(top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
      decoration: BoxDecoration(
        color: kesin ? renk : null,
        border: Border.all(color: renk, width: 1.5),
        borderRadius: BorderRadius.circular(4),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          k.dersKodu.isEmpty ? 'Not' : k.dersKodu,
          maxLines: 1,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: kesin ? k.tur.yaziRengi(tema.brightness) : renk,
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------------- liste görünümü

  /// Bugünden itibaren kayıtlar, günlere göre gruplu. Devam eden etkinlikler bugünde.
  List<Widget> _liste(ThemeData tema, List<Kayit> kayitlar) {
    final bugun = gunBasi(DateTime.now());
    final gruplar = <DateTime, List<Kayit>>{};
    for (final k in kayitlar) {
      if (gunBasi(k.sonAn).isBefore(bugun)) continue;
      var gun = gunBasi(k.tarih);
      if (gun.isBefore(bugun)) gun = bugun;
      gruplar.putIfAbsent(gun, () => []).add(k);
    }
    if (gruplar.isEmpty) {
      return [
        const Padding(
          padding: EdgeInsets.only(top: 32),
          child: BosDurum(ikon: Icons.event_available_outlined, mesaj: 'Yaklaşan kayıt yok.'),
        ),
      ];
    }
    final gunler = gruplar.keys.toList()..sort();
    return [
      for (final gun in gunler) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
          child: Text(
            '${gun.day} ${kAyAdlari[gun.month]} ${kGunAdlari[gun.weekday]}'
            '${gun == bugun ? ' · Bugün' : gun.difference(bugun).inDays == 1 ? ' · Yarın' : ''}',
            style: tema.textTheme.titleSmall?.copyWith(
              color: gun == bugun ? tema.colorScheme.primary : null,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        for (final k in gruplar[gun]!)
          KayitKarti(kayit: k, havuz: widget.havuz, secimler: widget.secimler),
      ],
    ];
  }
}
