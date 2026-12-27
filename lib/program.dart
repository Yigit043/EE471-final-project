import 'package:flutter/material.dart' hide Text;

import 'ceviri.dart';
import 'bolum.dart' show programGonderGoster;
import 'data.dart';
import 'havuz_deposu.dart';
import 'hazirlik.dart';
import 'mufredat.dart';

/// Ders koduna göre her zaman aynı renk çifti (arka plan, yazı).
({Color arka, Color yazi}) dersRengi(String kod) {
  const renkler = <MaterialColor>[
    Colors.indigo, Colors.teal, Colors.orange, Colors.pink, Colors.green,
    Colors.purple, Colors.blue, Colors.brown, Colors.red, Colors.cyan,
  ];
  final toplam = kod.codeUnits.fold<int>(0, (a, b) => a + b);
  final r = renkler[toplam % renkler.length];
  return (arka: r.shade100, yazi: r.shade900);
}

/// Ders kartlarında gösterilen ek bilgiler (kişisel, uzaktan, çakışma nedeni).
List<String> dersEtiketleri(DersHavuzu havuz, Secimler secimler, String kod) {
  final ders = havuz.bul(kod);
  final not = secimler.cakismaNotu(kod);
  return [
    if (secimler.ozelMi(kod)) 'Kişisel ders',
    if (ders != null && ders.uzaktan) 'Uzaktan',
    if (not != null && not.etiket.isNotEmpty) not.etiket,
  ];
}

// ------------------------------------------------------- haftalık tablo

/// Pazartesi–Cuma, 8 ders saati + öğle arası. Her hücreyi [hucre] çizer.
class HaftalikTablo extends StatelessWidget {
  const HaftalikTablo({super.key, required this.hucre, this.satirYuksekligi = 56});

  /// [simdi]: bugün ve şu anki ders saati ise true.
  final Widget Function(BuildContext context, int gun, Dilim dilim, bool simdi) hucre;
  final double satirYuksekligi;

  static const double _saatSutunu = 50;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final now = DateTime.now();
    final bugun = now.weekday;
    final saat = saatMetni(now);

    final satirlar = <Widget>[
      Row(
        children: [
          const SizedBox(width: _saatSutunu),
          for (var g = kIlkGun; g <= kSonGun; g++)
            Expanded(
              child: Container(
                margin: const EdgeInsets.all(2),
                padding: const EdgeInsets.symmetric(vertical: 8),
                alignment: Alignment.center,
                decoration: g == bugun
                    ? BoxDecoration(
                        color: tema.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      )
                    : null,
                child: Text(
                  kGunKisa[g],
                  style: TextStyle(
                    fontWeight: g == bugun ? FontWeight.bold : FontWeight.w500,
                    color: g == bugun ? tema.colorScheme.onPrimaryContainer : null,
                  ),
                ),
              ),
            ),
        ],
      ),
    ];

    for (final d in kDilimler) {
      if (d.no == kOgleArasiSonrakiDilim) {
        satirlar.add(Container(
          height: 30,
          margin: const EdgeInsets.fromLTRB(_saatSutunu + 2, 4, 2, 4),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tema.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(kOgleArasiMetni, style: tema.textTheme.labelMedium),
        ));
      }
      final buSaat = d.icinde(saat);
      satirlar.add(SizedBox(
        height: satirYuksekligi,
        child: Row(
          children: [
            SizedBox(
              width: _saatSutunu,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(d.bas,
                      style: tema.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: buSaat ? tema.colorScheme.primary : null,
                      )),
                  Text(d.bit, style: tema.textTheme.labelSmall),
                ],
              ),
            ),
            for (var g = kIlkGun; g <= kSonGun; g++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: hucre(context, g, d, g == bugun && buSaat),
                ),
              ),
          ],
        ),
      ));
    }
    return Column(children: satirlar);
  }
}

/// Tablodaki tek bir kutu. Çakışma varsa birden fazla ders üst üste gösterilir.
class DersHucresi extends StatelessWidget {
  const DersHucresi({
    super.key,
    this.kodlar = const [],
    this.alt,
    this.soluk = false,
    this.vurgulu = false,
    this.onTap,
  });

  final List<String> kodlar;

  /// Tek ders varken kodun altındaki küçük yazı (ör. "lab").
  final String? alt;

  /// Başka derslere ait, gri gösterilen hücre.
  final bool soluk;

  /// Şu an bu derste olmalısın.
  final bool vurgulu;
  final VoidCallback? onTap;

  Widget _serit(ThemeData tema, String kod, {String? altYazi}) {
    final renk = dersRengi(kod);
    final arka = soluk ? tema.colorScheme.surfaceContainerHighest : renk.arka;
    final yazi = soluk ? tema.colorScheme.onSurfaceVariant : renk.yazi;
    return Container(
      color: arka,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(gorunenKod(kod),
                style: tema.textTheme.labelMedium
                    ?.copyWith(color: yazi, fontWeight: FontWeight.bold)),
            if (altYazi != null)
              Text(altYazi, style: tema.textTheme.labelSmall?.copyWith(color: yazi)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cakisma = kodlar.length > 1;
    final Border? kenar = vurgulu
        ? Border.all(color: tema.colorScheme.primary, width: 2.5)
        : kodlar.isEmpty
            ? Border.all(color: tema.colorScheme.outlineVariant)
            : cakisma && !soluk
                ? Border.all(color: tema.colorScheme.error, width: 1.5)
                : null;

    Widget? icerik;
    if (kodlar.length == 1) {
      icerik = _serit(tema, kodlar.first, altYazi: alt);
    } else if (cakisma) {
      icerik = Column(
        children: [for (final k in kodlar) Expanded(child: _serit(tema, k))],
      );
    }

    return Material(
      color: tema.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: kenar),
          child: icerik == null
              ? null
              : ClipRRect(borderRadius: BorderRadius.circular(7), child: icerik),
        ),
      ),
    );
  }
}

// ------------------------------------------------------- çakışma penceresi

/// Yeni ders başka derslerle çakışınca seçenekleri gösterir.
/// Vazgeçilirse null döner.
Future<CakismaCozumu?> cakismaSor(
  BuildContext context, {
  required DersHavuzu havuz,
  required Secimler secimler,
  required String kod,
  required Map<String, List<String>> cakisan,
}) {
  final eskiDersler = {for (final l in cakisan.values) ...l}.toList()..sort();
  final notlar = [
    for (final k in [kod, ...eskiDersler])
      if ((havuz.bul(k)?.not ?? '').isNotEmpty) '$k: ${havuz.bul(k)!.not}',
  ];

  return showDialog<CakismaCozumu>(
    context: context,
    builder: (context) {
      final tema = Theme.of(context);
      Widget secenek(CakismaCozumu c, {bool tehlikeli = false}) {
        final renk = tehlikeli ? tema.colorScheme.error : null;
        return ListTile(
          leading: Icon(c.ikon, color: renk),
          title: Text(
            c == CakismaCozumu.yerineKoy
                ? 'Eski dersi kaldır (${eskiDersler.join(', ')}), yerine $kod koy'
                : c.baslik,
            style: TextStyle(color: renk, fontWeight: tehlikeli ? FontWeight.bold : null),
          ),
          subtitle: Text(c.aciklama),
          onTap: () => Navigator.pop(context, c),
        );
      }

      return Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('Saat çakışması', style: tema.textTheme.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$kod şu saatlerde başka derslerinle çakışıyor:'),
                    const SizedBox(height: 4),
                    for (final e in cakisan.entries)
                      Text('• ${hucreMetni(e.key)} – ${e.value.join(', ')}'),
                    for (final n in notlar) ...[
                      const SizedBox(height: 8),
                      Text(n, style: TextStyle(color: tema.colorScheme.error)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.close),
                title: const Text('Vazgeç'),
                onTap: () => Navigator.pop(context),
              ),
              const Divider(height: 1),
              secenek(CakismaCozumu.devamSartiYok),
              secenek(CakismaCozumu.cakismaGozetilmiyor),
              secenek(CakismaCozumu.uzaktan),
              secenek(CakismaCozumu.yerineKoy),
              const Divider(height: 1),
              secenek(CakismaCozumu.yineDeEkle, tehlikeli: true),
            ],
          ),
        ),
      );
    },
  );
}

/// Seçilen çözüme göre dersi saatleriyle ekler.
Future<void> cozumuUygula(
  Secimler secimler, {
  required String kod,
  required Set<String> hucreler,
  required Map<String, List<String>> cakisan,
  required CakismaCozumu? cozum,
}) async {
  if (cozum == CakismaCozumu.yerineKoy) {
    for (final eski in {for (final l in cakisan.values) ...l}) {
      await secimler.dersCikar(eski);
    }
  }
  await secimler.dersEkle(kod);
  await secimler.saatleriAyarla(kod, hucreler);
  await secimler.cakismaNotuAyarla(kod, cakisan.isEmpty ? null : cozum);
}

/// Havuzdaki dersi ekler ve bölüm programındaki saatlerine yerleştirir.
/// Başka derslerle çakışırsa seçenekleri sorar. Eklendiyse true döner.
Future<bool> havuzDersiniEkle(
    BuildContext context, DersHavuzu havuz, Secimler secimler, Ders ders) async {
  var saatler = ders.saatler;
  if (ders.subeler.isNotEmpty) {
    final sube = await subeSor(context, secimler, ders);
    if (sube == null) return false;
    saatler = sube.saatler;
  }
  if (!context.mounted) return false;
  final cakisan = secimler.cakismalar(ders.kod, saatler);
  CakismaCozumu? cozum;
  if (cakisan.isNotEmpty) {
    cozum = await cakismaSor(context,
        havuz: havuz, secimler: secimler, kod: ders.kod, cakisan: cakisan);
    if (cozum == null) return false;
  }
  await cozumuUygula(secimler,
      kod: ders.kod, hucreler: saatler.toSet(), cakisan: cakisan, cozum: cozum);
  return true;
}

/// Şubeli bir ders için hangi şubeyi aldığını sorar. Her şubenin yanında
/// programındaki derslerle çakışıp çakışmadığı yazar.
Future<Sube?> subeSor(BuildContext context, Secimler secimler, Ders ders) {
  return showModalBottomSheet<Sube>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      final tema = Theme.of(context);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${ders.kod} · hangi şubedesin?', style: tema.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text('Bu ders ${ders.subeler.length} şube halinde, farklı saatlerde açılıyor.',
                  style: tema.textTheme.bodySmall),
              if (ders.not.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(ders.not, style: tema.textTheme.bodySmall),
              ],
              const SizedBox(height: 8),
              for (final sube in ders.subeler)
                Builder(builder: (context) {
                  final cakisan = secimler.cakismalar(ders.kod, sube.saatler);
                  final cakisanlar = {for (final l in cakisan.values) ...l};
                  return Card(
                    child: ListTile(
                      title: Text(sube.ad),
                      subtitle: Text([
                        saatOzeti(sube.saatler),
                        if (cakisanlar.isNotEmpty) 'Çakışıyor: ${cakisanlar.join(', ')}',
                      ].join('\n')),
                      trailing: Icon(
                        cakisanlar.isEmpty ? Icons.check_circle_outline : Icons.warning_amber,
                        color: cakisanlar.isEmpty ? tema.colorScheme.primary : tema.colorScheme.error,
                      ),
                      onTap: () => Navigator.of(context).pop(sube),
                    ),
                  );
                }),
            ],
          ),
        ),
      );
    },
  );
}

// --------------------------------------------------------- program sekmesi

class ProgramSekmesi extends StatelessWidget {
  const ProgramSekmesi({super.key, required this.havuz, required this.secimler});

  final DersHavuzu havuz;
  final Secimler secimler;

  void _saatleriDuzenle(BuildContext context, String kod) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SaatSeciciSayfasi(havuz: havuz, secimler: secimler, kod: kod),
    ));
  }

  Future<void> _hucreyeDokun(BuildContext context, int gun, Dilim d, List<String> kodlar) async {
    final zaman = '${kGunAdlari[gun]} ${d.bas} – ${d.bit}';
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        if (kodlar.isNotEmpty) {
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: Text(zaman),
                  subtitle: kodlar.length > 1
                      ? Text('Bu saatte ${kodlar.length} ders çakışıyor.',
                          style: TextStyle(color: Theme.of(context).colorScheme.error))
                      : null,
                ),
                for (final kod in kodlar)
                  ListTile(
                    leading: CircleAvatar(backgroundColor: dersRengi(kod).arka, radius: 10),
                    title: Text('$kod · ${dersAdi(havuz, secimler, kod)}'),
                    subtitle: Text([
                      ...dersEtiketleri(havuz, secimler, kod),
                      'Dokun: saatlerini düzenle',
                    ].join(' · ')),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _saatleriDuzenle(context, kod);
                    },
                    trailing: IconButton(
                      tooltip: cevir('Bu saatten çıkar'),
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () {
                        secimler.hucredenCikar(gun, d.no, kod);
                        Navigator.pop(sheetContext);
                      },
                    ),
                  ),
              ],
            ),
          );
        }
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(title: const Text('Bu saate ders ekle'), subtitle: Text(zaman)),
              for (final k in secimler.dersKodlari)
                ListTile(
                  leading: CircleAvatar(backgroundColor: dersRengi(k).arka, radius: 10),
                  title: Text('$k · ${dersAdi(havuz, secimler, k)}'),
                  onTap: () {
                    secimler.hucreyeEkle(gun, d.no, k);
                    Navigator.pop(sheetContext);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('Yeni ders ekle'),
                subtitle: const Text('Bölüm dersi ya da kendi dersin'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final yeni = await Navigator.of(context).push<String>(MaterialPageRoute(
                    builder: (_) => DersEkleSayfasi(havuz: havuz, secimler: secimler),
                  ));
                  // Bölüm dersleri kendi saatlerine yerleşti; saati olmayan derse bu hücreyi ver.
                  if (yeni != null &&
                      secimler.saatler(yeni).isEmpty &&
                      !kStajKodlari.contains(yeni)) {
                    await secimler.hucreyeEkle(gun, d.no, yeni);
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
      children: [
        if (secimler.bos)
          Card(
            color: tema.colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Programın boş. "Derslerim" sekmesinden aldığın dersleri seç, '
                'saatleri otomatik yerleşsin. Bir saate dokunarak da ders ekleyebilirsin.',
                style: TextStyle(color: tema.colorScheme.onSecondaryContainer),
              ),
            ),
          ),
        HaftalikTablo(
          hucre: (context, gun, d, simdi) {
            final kodlar = secimler.hucredekiDersler(gun, d.no);
            final labMi = kodlar.length == 1 &&
                (havuz.bul(kodlar.first)?.lab.contains(hucreAnahtari(gun, d.no)) ?? false);
            return DersHucresi(
              kodlar: kodlar,
              alt: labMi ? 'lab' : null,
              vurgulu: simdi,
              onTap: () => _hucreyeDokun(context, gun, d, kodlar),
            );
          },
        ),
        if (!secimler.bos) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in secimler.dersKodlari)
                Chip(
                  avatar: CircleAvatar(backgroundColor: dersRengi(k).arka),
                  label: Text(hazirlikKoduMu(k)
                      ? dersAdi(havuz, secimler, k)
                      : '$k · ${dersAdi(havuz, secimler, k)}'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// ------------------------------------------------------- saat seçme sayfası

/// Bir dersin haftalık saatlerini tablodan işaretleme.
class SaatSeciciSayfasi extends StatefulWidget {
  const SaatSeciciSayfasi({
    super.key,
    required this.havuz,
    required this.secimler,
    required this.kod,
  });

  final DersHavuzu havuz;
  final Secimler secimler;
  final String kod;

  @override
  State<SaatSeciciSayfasi> createState() => _SaatSeciciSayfasiState();
}

class _SaatSeciciSayfasiState extends State<SaatSeciciSayfasi> {
  late final Set<String> _secili = {...widget.secimler.saatler(widget.kod)};

  /// Kaydedince diğer derslerin çıkarılacağı hücreler.
  final Set<String> _digerleriniCikar = {};

  List<String> _digerleri(String anahtar) => _digerleriniCikar.contains(anahtar)
      ? const []
      : widget.secimler.hucredekiler(anahtar).where((k) => k != widget.kod).toList();

  Future<void> _dokun(int gun, Dilim d) async {
    final anahtar = hucreAnahtari(gun, d.no);
    if (_secili.contains(anahtar)) {
      setState(() {
        _secili.remove(anahtar);
        _digerleriniCikar.remove(anahtar);
      });
      return;
    }
    final digerleri = _digerleri(anahtar);
    if (digerleri.isNotEmpty) {
      final secim = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Bu saat dolu'),
          content: Text('${kGunAdlari[gun]} ${d.bas} saatinde ${digerleri.join(', ')} var.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
            TextButton(
                onPressed: () => Navigator.pop(context, 'ust'),
                child: const Text('Üst üste koy')),
            FilledButton(
                onPressed: () => Navigator.pop(context, 'degistir'),
                child: Text('${digerleri.join(', ')} yerine koy')),
          ],
        ),
      );
      if (secim == null) return;
      if (secim == 'degistir') _digerleriniCikar.add(anahtar);
    }
    setState(() => _secili.add(anahtar));
  }

  Future<void> _kaydet() async {
    await widget.secimler.saatleriAyarla(widget.kod, _secili,
        digerleriniCikar: _digerleriniCikar.intersection(_secili));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final ad = dersAdi(widget.havuz, widget.secimler, widget.kod);
    final havuzDersi = widget.havuz.bul(widget.kod);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.kod),
        actions: [
          TextButton(onPressed: _kaydet, child: const Text('Kaydet')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
            child: Text(
              '$ad dersinin olduğu saatlere dokun. '
              'Gri kutular başka derslerine ait.\n'
              '${_secili.isEmpty ? 'Henüz saat seçilmedi.' : saatOzeti(_secili)}',
            ),
          ),
          if (havuzDersi != null && havuzDersi.saatler.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.restart_alt),
                label: const Text('Bölüm programındaki saatlere dön'),
                onPressed: () => setState(() {
                  _secili
                    ..clear()
                    ..addAll(havuzDersi.saatler);
                  _digerleriniCikar.clear();
                }),
              ),
            ),
          if (havuzDersi != null && havuzDersi.subeler.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final sube in havuzDersi.subeler)
                    ActionChip(
                      avatar: const Icon(Icons.swap_horiz, size: 18),
                      label: Text(sube.ad),
                      tooltip: saatOzeti(sube.saatler),
                      onPressed: () => setState(() {
                        _secili
                          ..clear()
                          ..addAll(sube.saatler);
                        _digerleriniCikar.clear();
                      }),
                    ),
                ],
              ),
            ),
          HaftalikTablo(
            hucre: (context, gun, d, simdi) {
              final anahtar = hucreAnahtari(gun, d.no);
              final digerleri = _digerleri(anahtar);
              if (_secili.contains(anahtar)) {
                return DersHucresi(
                    kodlar: [widget.kod, ...digerleri], onTap: () => _dokun(gun, d));
              }
              return DersHucresi(kodlar: digerleri, soluk: true, onTap: () => _dokun(gun, d));
            },
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------------- ders ekleme

/// Ders havuzundan ders seçme (sınıflara göre, arama kutulu) ya da kişisel ders ekleme.
/// Eklenen dersin kodunu döndürür.
class DersEkleSayfasi extends StatefulWidget {
  const DersEkleSayfasi({super.key, required this.havuz, required this.secimler});

  final DersHavuzu havuz;
  final Secimler secimler;

  @override
  State<DersEkleSayfasi> createState() => _DersEkleSayfasiState();
}

class _DersEkleSayfasiState extends State<DersEkleSayfasi> {
  String _arama = '';

  Future<void> _havuzdanEkle(Ders ders) async {
    final eklendi = await havuzDersiniEkle(context, widget.havuz, widget.secimler, ders);
    // Staj eklendiyse mezuniyet listesinde "devam ediyor" olarak işaretle.
    if (eklendi && ders.staj && profil.stajDurumu(ders.kod) == StajDurumu.yapilmadi) {
      await profil.stajDurumuAyarla(ders.kod, StajDurumu.devamEdiyor);
    }
    if (eklendi && mounted) Navigator.of(context).pop(ders.kod);
  }

  Future<void> _kisiselEkle() async {
    final sonuc = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _KisiselDersDialogu(havuz: widget.havuz, secimler: widget.secimler),
    );
    if (sonuc == null || !mounted) return;
    await widget.secimler.ozelDersEkle(sonuc.$1, sonuc.$2);
    if (mounted) Navigator.of(context).pop(sonuc.$1);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final q = _arama.toLowerCase().replaceAll(' ', '');
    final liste = widget.havuz.dersler
        .where((d) => !widget.secimler.secili(d.kod))
        .where((d) =>
            q.isEmpty ||
            d.kod.toLowerCase().contains(q) ||
            d.ad.toLowerCase().replaceAll(' ', '').contains(q))
        .toList();

    // Bölüm dersleri sınıfa göre, ortak seçmeliler kendi başlıklarıyla gruplanır.
    final gruplar = <String, List<Ders>>{};
    final sira = <String, int>{};
    for (final d in liste) {
      final baslik = d.grup.isNotEmpty
          ? d.grup
          : (d.sinif == null ? 'Diğer' : '${d.sinif}. sınıf');
      sira[baslik] ??= d.grup.isNotEmpty ? 200 + sira.length : (d.sinif ?? 99);
      gruplar.putIfAbsent(baslik, () => []).add(d);
    }
    final siraliGruplar = gruplar.keys.toList()..sort((a, b) => sira[a]!.compareTo(sira[b]!));
    final bolumBos = !bolumAyari.hazirlikta &&
        (bolumAyari.secili == null ||
            havuzDeposu.sadeceBolum(bolumAyari.secili!.id).dersler.isEmpty);

    return Scaffold(
      appBar: AppBar(title: const Text('Ders ekle')),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: cevir('Ders kodu ya da adı (ör. EE451)'),
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _arama = v),
            ),
          ),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            color: tema.colorScheme.secondaryContainer,
            child: ListTile(
              leading: Icon(Icons.edit_note, color: tema.colorScheme.onSecondaryContainer),
              title: Text('Listede olmayan bir ders ekle',
                  style: TextStyle(color: tema.colorScheme.onSecondaryContainer)),
              subtitle: Text('Bölüm dışı seçmeli gibi. Sadece senin cihazında durur.',
                  style: TextStyle(color: tema.colorScheme.onSecondaryContainer)),
              onTap: _kisiselEkle,
            ),
          ),
          if (liste.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                children: [
                  Text(
                    widget.havuz.dersler.isEmpty
                        ? 'Bu bölümün ders listesi henüz eklenmedi. '
                            'Yukarıdan kendi derslerini ekleyebilirsin.'
                        : 'Eşleşen ders yok.',
                    textAlign: TextAlign.center,
                  ),
                  if (bolumBos && bolumAyari.secili != null) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.upload_file),
                      label: const Text('Bölümünün ders programını gönder'),
                      onPressed: () => programGonderGoster(context, bolumAyari.secili!),
                    ),
                  ],
                ],
              ),
            ),
          if (bolumBos && liste.isNotEmpty && bolumAyari.secili != null)
            Card(
              margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: ListTile(
                leading: const Icon(Icons.upload_file),
                title: const Text('Bölümünün ders listesi henüz yok'),
                subtitle: const Text('Aşağıda sadece bütün bölümlerin alabildiği ortak seçmeliler var. '
                    'Ders programını gönderirsen bölüm dersleri de eklenir.'),
                onTap: () => programGonderGoster(context, bolumAyari.secili!),
              ),
            ),
          for (final baslik in siraliGruplar) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
              child: Text(baslik,
                  style: tema.textTheme.titleSmall?.copyWith(color: tema.colorScheme.primary)),
            ),
            for (final d in gruplar[baslik]!)
              ListTile(
                leading: d.staj
                    ? const Icon(Icons.work_outline)
                    : CircleAvatar(backgroundColor: dersRengi(d.kod).arka, radius: 10),
                title: Text('${d.kod} · ${d.ad}'),
                subtitle: Text([
                  if (d.staj) 'Staj · programda saati yok',
                  if (d.saatler.isNotEmpty) saatOzeti(d.saatler),
                  if (d.subeler.isNotEmpty) '${d.subeler.length} şube · farklı saatler',
                  if (d.uzaktan) 'Uzaktan',
                ].join(' · ')),
                trailing: const Icon(Icons.add_circle_outline),
                onTap: () => _havuzdanEkle(d),
              ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _KisiselDersDialogu extends StatefulWidget {
  const _KisiselDersDialogu({required this.havuz, required this.secimler});

  final DersHavuzu havuz;
  final Secimler secimler;

  @override
  State<_KisiselDersDialogu> createState() => _KisiselDersDialoguState();
}

class _KisiselDersDialoguState extends State<_KisiselDersDialogu> {
  final _kod = TextEditingController();
  final _ad = TextEditingController();
  String? _hata;

  @override
  void dispose() {
    _kod.dispose();
    _ad.dispose();
    super.dispose();
  }

  void _kaydet() {
    final kod = _kod.text.toUpperCase().replaceAll(RegExp(r'\s+'), '');
    final ad = _ad.text.trim();
    if (!kDersKodu.hasMatch(kod)) {
      setState(() => _hata = 'Ders kodu harf + 3 rakam olmalı (ör. CE212).');
      return;
    }
    if (ad.isEmpty) {
      setState(() => _hata = 'Dersin adını yaz.');
      return;
    }
    if (widget.havuz.bul(kod) != null) {
      setState(() => _hata = '$kod zaten bölüm listesinde var, oradan seçebilirsin.');
      return;
    }
    if (widget.secimler.secili(kod)) {
      setState(() => _hata = '$kod zaten derslerinde var.');
      return;
    }
    Navigator.pop(context, (kod, ad));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Kendi dersini ekle'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _kod,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: cevir('Ders kodu'),
              hintText: 'CE212',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ad,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: cevir('Dersin adı'),
              hintText: 'Data Structures',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _kaydet(),
          ),
          if (_hata != null) ...[
            const SizedBox(height: 8),
            Text(_hata!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 8),
          const Text('Sonraki adımda dersin saatlerini seçeceksin.'),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        FilledButton(onPressed: _kaydet, child: const Text('Devam')),
      ],
    );
  }
}
