import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:shared_preferences/shared_preferences.dart';

import 'ceviri_en.dart';

// Uygulamanın dili (Türkçe / İngilizce).
//
// Arayüz metinleri kodda Türkçe yazılı. İngilizce seçilince [cevir] her metni
// ceviri_en.dart içindeki tablodan bulup değiştirir. Dosyalar Flutter'ın Text'i
// yerine aşağıdaki [Text]'i kullanır (`import 'package:flutter/material.dart' hide Text;`
// + `import 'ceviri.dart';`), böylece `const Text('...')` yazımları olduğu gibi kalır.
// Tabloda olmayan metin (ders kodu, kullanıcının yazdığı başlık vb.) aynen görünür.

enum Dil { tr, en }

class DilAyari extends ChangeNotifier {
  static const _anahtar = 'dil';
  Dil _dil = Dil.tr;

  Dil get dil => _dil;
  bool get ingilizce => _dil == Dil.en;
  Locale get locale => Locale(_dil.name);

  Future<void> yukle() async {
    final prefs = await SharedPreferences.getInstance();
    _dil = prefs.getString(_anahtar) == 'en' ? Dil.en : Dil.tr;
    _onbellek.clear();
    notifyListeners();
  }

  Future<void> sec(Dil dil) async {
    if (dil == _dil) return;
    _dil = dil;
    _onbellek.clear();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_anahtar, dil.name);
  }
}

final DilAyari dilAyari = DilAyari();

// ------------------------------------------------------------ çeviri

final Map<String, String> _onbellek = {};
List<(RegExp, String)>? _kaliplar;

/// Metni seçili dile çevirir. Türkçede ya da tabloda yoksa aynen döner.
String cevir(String metin) {
  if (!dilAyari.ingilizce || metin.trim().isEmpty) return metin;
  return _onbellek.putIfAbsent(metin, () => _bul(metin) ?? _parcala(metin) ?? metin);
}

String? _bul(String metin) {
  final tam = kIngilizce[metin];
  if (tam != null) return tam;
  _kaliplar ??= [
    for (final e in kIngilizceKaliplar.entries) (_kalipRegex(e.key), e.value),
  ];
  for (final (regex, ingilizce) in _kaliplar!) {
    final eslesme = regex.firstMatch(metin);
    if (eslesme == null) continue;
    final parcalar = [
      for (var i = 1; i <= eslesme.groupCount; i++)
        // "ödev" gibi parçalar da tablodaysa çevrilsin.
        kIngilizce[eslesme.group(i)!] ?? eslesme.group(i)!,
    ];
    return _doldur(ingilizce, parcalar);
  }
  return null;
}

/// "Teslim: 8 Ara · 2 gün kaldı" gibi birleşik metinleri parça parça çevirir.
String? _parcala(String metin) {
  for (final ayirici in const ['\n', ' · ']) {
    if (!metin.contains(ayirici)) continue;
    final parcalar = metin.split(ayirici);
    var degisti = false;
    final cevrilen = [
      for (final p in parcalar)
        () {
          final c = _bul(p) ?? _parcala(p);
          if (c != null) degisti = true;
          return c ?? p;
        }(),
    ];
    if (degisti) return cevrilen.join(ayirici);
  }
  return null;
}

RegExp _kalipRegex(String kalip) {
  final parcalar = kalip.split('{}').map(RegExp.escape).join('(.+?)');
  return RegExp('^$parcalar\$', dotAll: true);
}

String _doldur(String sablon, List<String> parcalar) {
  var sonuc = sablon;
  for (var i = 0; i < parcalar.length; i++) {
    sonuc = sonuc.replaceAll('{$i}', parcalar[i]);
  }
  var sira = 0;
  return sonuc.replaceAllMapped('{}', (_) => sira < parcalar.length ? parcalar[sira++] : '');
}

/// Gün ve ay adları (data.dart bunları kullanır).
List<String> get gunAdlari => dilAyari.ingilizce
    ? const ['', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']
    : const ['', 'Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];

List<String> get gunKisaAdlari => dilAyari.ingilizce
    ? const ['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
    : const ['', 'Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];

List<String> get ayAdlari => dilAyari.ingilizce
    ? const ['', 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
        'September', 'October', 'November', 'December']
    : const ['', 'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos',
        'Eylül', 'Ekim', 'Kasım', 'Aralık'];

List<String> get ayKisaAdlari => dilAyari.ingilizce
    ? const ['', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
    : const ['', 'Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'];

// ------------------------------------------------------------ Text

/// Flutter'ın Text'i ile aynı kullanım; metni seçili dile çevirerek gösterir.
class Text extends StatelessWidget {
  const Text(
    String this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.selectionColor,
  }) : textSpan = null;

  const Text.rich(
    InlineSpan this.textSpan, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.selectionColor,
  }) : data = null;

  final String? data;
  final InlineSpan? textSpan;
  final TextStyle? style;
  final StrutStyle? strutStyle;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final bool? softWrap;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final TextWidthBasis? textWidthBasis;
  final Color? selectionColor;

  @override
  Widget build(BuildContext context) {
    // Dil değişince (MaterialApp'in locale'i değişir) const Text'ler de yeniden çizilsin.
    Localizations.maybeLocaleOf(context);
    if (textSpan != null) {
      return m.Text.rich(
        textSpan!,
        style: style,
        strutStyle: strutStyle,
        textAlign: textAlign,
        textDirection: textDirection,
        softWrap: softWrap,
        overflow: overflow,
        textScaler: textScaler,
        maxLines: maxLines,
        semanticsLabel: semanticsLabel,
        textWidthBasis: textWidthBasis,
        selectionColor: selectionColor,
      );
    }
    return m.Text(
      cevir(data!),
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: semanticsLabel,
      textWidthBasis: textWidthBasis,
      selectionColor: selectionColor,
    );
  }
}

// ------------------------------------------------------------ dil seçici

/// Köşedeki dil düğmesi: bayrak + dil adı; dokununca Türkçe / English.
class DilSecici extends StatelessWidget {
  const DilSecici({super.key});

  static String _ad(Dil d) => d == Dil.tr ? 'Türkçe' : 'English';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: dilAyari,
      builder: (context, _) => PopupMenuButton<Dil>(
        tooltip: cevir('Dil'),
        initialValue: dilAyari.dil,
        onSelected: dilAyari.sec,
        itemBuilder: (context) => [
          for (final d in Dil.values)
            PopupMenuItem(
              value: d,
              child: Row(children: [Bayrak(d), const SizedBox(width: 10), m.Text(_ad(d))]),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Bayrak(dilAyari.dil),
              const SizedBox(width: 6),
              m.Text(_ad(dilAyari.dil), style: Theme.of(context).textTheme.labelLarge),
              const Icon(Icons.arrow_drop_down, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

/// Küçük bayrak (emoji bayraklar Windows'ta görünmediği için çiziliyor).
class Bayrak extends StatelessWidget {
  const Bayrak(this.dil, {super.key});

  final Dil dil;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        width: 24,
        height: 16,
        child: CustomPaint(painter: dil == Dil.tr ? _TurkBayragi() : _IngilizBayragi()),
      ),
    );
  }
}

class _TurkBayragi extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final g = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFE30A17));
    final beyaz = Paint()..color = Colors.white;
    final kirmizi = Paint()..color = const Color(0xFFE30A17);
    // Ay: dış beyaz daire, içine kaydırılmış kırmızı daire.
    canvas.drawCircle(Offset(0.5 * g, 0.5 * g), 0.25 * g, beyaz);
    canvas.drawCircle(Offset(0.5625 * g, 0.5 * g), 0.2 * g, kirmizi);
    // Yıldız: beş köşeli, bir köşesi aya bakar.
    final merkez = Offset(0.9 * g, 0.5 * g);
    final dis = 0.125 * g, ic = dis * 0.382;
    final yol = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? dis : ic;
      final aci = math.pi + i * math.pi / 5; // ilk köşe sola
      final p = merkez + Offset(r * math.cos(aci), r * math.sin(aci));
      if (i == 0) {
        yol.moveTo(p.dx, p.dy);
      } else {
        yol.lineTo(p.dx, p.dy);
      }
    }
    yol.close();
    canvas.drawPath(yol, beyaz);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _IngilizBayragi extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF012169));
    final kosegen = [Offset.zero, Offset(w, h), Offset(w, 0), Offset(0, h)];
    final beyazCapraz = Paint()
      ..color = Colors.white
      ..strokeWidth = h * 0.2;
    final kirmiziCapraz = Paint()
      ..color = const Color(0xFFC8102E)
      ..strokeWidth = h * 0.07;
    canvas.drawLine(kosegen[0], kosegen[1], beyazCapraz);
    canvas.drawLine(kosegen[2], kosegen[3], beyazCapraz);
    canvas.drawLine(kosegen[0], kosegen[1], kirmiziCapraz);
    canvas.drawLine(kosegen[2], kosegen[3], kirmiziCapraz);
    final beyaz = Paint()..color = Colors.white;
    final kirmizi = Paint()..color = const Color(0xFFC8102E);
    canvas.drawRect(Rect.fromCenter(center: Offset(w / 2, h / 2), width: w, height: h / 3), beyaz);
    canvas.drawRect(Rect.fromCenter(center: Offset(w / 2, h / 2), width: h / 3, height: h), beyaz);
    canvas.drawRect(Rect.fromCenter(center: Offset(w / 2, h / 2), width: w, height: h / 5), kirmizi);
    canvas.drawRect(Rect.fromCenter(center: Offset(w / 2, h / 2), width: h / 5, height: h), kirmizi);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
