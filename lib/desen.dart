import 'dart:math';

import 'package:flutter/material.dart' hide Text;

import 'data.dart';

/// Tek bir motifi orijin etrafında (yaklaşık ±40 px) çizen fonksiyon.
typedef Motif = void Function(Canvas c, Paint kalem, Paint dolgu, Color renk);

/// Bölüme özel arka plan deseni: motifler hafif dönük ve kaydırılmış bir ızgaraya dizilir.
class BolumDeseni extends CustomPainter {
  BolumDeseni({
    required this.bolumId,
    required this.renk,
    this.hucre = 120,
    this.kalinlik = 1.6,
  });

  final String bolumId;
  final Color renk;
  final double hucre;
  final double kalinlik;

  @override
  void paint(Canvas canvas, Size size) {
    final kalem = Paint()
      ..color = renk
      ..style = PaintingStyle.stroke
      ..strokeWidth = kalinlik
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final dolgu = Paint()
      ..color = renk
      ..style = PaintingStyle.fill;
    final motifler = _motifler[bolumId] ?? _motifler['ehm']!;
    // Her çalıştırmada aynı desen çıksın diye sabit tohum.
    final rnd = Random(bolumId.codeUnits.fold<int>(7, (a, b) => a * 31 + b));

    final satirlar = (size.height / hucre).ceil() + 1;
    final sutunlar = (size.width / hucre).ceil() + 1;
    for (var r = 0; r < satirlar; r++) {
      for (var c = 0; c < sutunlar; c++) {
        final kaydir = r.isOdd ? hucre / 2 : 0.0;
        final merkez = Offset(
          c * hucre + kaydir + rnd.nextDouble() * 24 - 12,
          r * hucre + hucre / 2 + rnd.nextDouble() * 24 - 12,
        );
        final motif = motifler[(r * 3 + c * 2) % motifler.length];
        canvas
          ..save()
          ..translate(merkez.dx, merkez.dy)
          ..rotate((rnd.nextDouble() - 0.5) * 0.6)
          ..scale(0.8 + rnd.nextDouble() * 0.4);
        motif(canvas, kalem, dolgu, renk);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(BolumDeseni eski) =>
      eski.bolumId != bolumId || eski.renk != renk || eski.hucre != hucre;
}

/// Ekranın arkasına serilen desen + hafif renk geçişi. Dokunmaları engellemez.
class BolumArkaPlani extends StatelessWidget {
  const BolumArkaPlani({super.key, this.bolumId, this.yogunluk = 1, this.gecis = true});

  /// null ise seçili bölüm (o da yoksa EHM).
  final String? bolumId;
  final double yogunluk;
  final bool gecis;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final id = bolumId ?? bolumAyari.secili?.id ?? 'ehm';
    final koyu = tema.brightness == Brightness.dark;
    final opaklik = (koyu ? 0.11 : 0.08) * yogunluk;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: gecis
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    tema.colorScheme.primaryContainer.withValues(alpha: koyu ? 0.35 : 0.55),
                    tema.colorScheme.surface,
                  ],
                )
              : null,
        ),
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: BolumDeseni(
              bolumId: id,
              renk: tema.colorScheme.primary.withValues(alpha: opaklik.clamp(0, 1).toDouble()),
            ),
          ),
        ),
      ),
    );
  }
}

// ======================================================================
// Motifler
// ======================================================================

Offset _kutupsal(double r, double aci) => Offset(r * cos(aci), r * sin(aci));

void _yazi(Canvas c, String metin, Color renk, double boyut) {
  final tp = TextPainter(
    text: TextSpan(
      text: metin,
      style: TextStyle(
        color: renk,
        fontSize: boyut,
        fontWeight: FontWeight.bold,
        fontFamily: 'monospace',
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
}

Path _cokgen(int kenar, double r, {double baslangic = -pi / 2}) {
  final p = Path();
  for (var i = 0; i < kenar; i++) {
    final nokta = _kutupsal(r, baslangic + i * 2 * pi / kenar);
    i == 0 ? p.moveTo(nokta.dx, nokta.dy) : p.lineTo(nokta.dx, nokta.dy);
  }
  return p..close();
}

// ----------------------------------------------------------- elektronik

void _direnc(Canvas c, Paint k, Paint d, Color r) {
  final p = Path()
    ..moveTo(-40, 0)
    ..lineTo(-20, 0)
    ..lineTo(-16, -9)
    ..lineTo(-8, 9)
    ..lineTo(0, -9)
    ..lineTo(8, 9)
    ..lineTo(16, -9)
    ..lineTo(20, 0)
    ..lineTo(40, 0);
  c.drawPath(p, k);
}

void _kondansator(Canvas c, Paint k, Paint d, Color r) {
  c
    ..drawLine(const Offset(-36, 0), const Offset(-5, 0), k)
    ..drawLine(const Offset(5, 0), const Offset(36, 0), k)
    ..drawLine(const Offset(-5, -15), const Offset(-5, 15), k)
    ..drawLine(const Offset(5, -15), const Offset(5, 15), k);
}

void _bjt(Canvas c, Paint k, Paint d, Color r) {
  c
    ..drawCircle(Offset.zero, 22, k)
    ..drawLine(const Offset(-38, 0), const Offset(-8, 0), k)
    ..drawLine(const Offset(-8, -13), const Offset(-8, 13), k)
    ..drawLine(const Offset(-8, -5), const Offset(12, -18), k)
    ..drawLine(const Offset(12, -18), const Offset(12, -38), k)
    ..drawLine(const Offset(-8, 5), const Offset(12, 18), k)
    ..drawLine(const Offset(12, 18), const Offset(12, 38), k);
  // Emetör oku (NPN)
  final ok = Path()
    ..moveTo(10, 16.7)
    ..lineTo(2, 16.3)
    ..lineTo(6.3, 9.6)
    ..close();
  c.drawPath(ok, d);
}

void _simsek(Canvas c, Paint k, Paint d, Color r) {
  final p = Path()
    ..moveTo(6, -32)
    ..lineTo(-14, 4)
    ..lineTo(0, 4)
    ..lineTo(-6, 32)
    ..lineTo(16, -8)
    ..lineTo(2, -8)
    ..lineTo(12, -32)
    ..close();
  c.drawPath(p, k);
}

void _devreYolu(Canvas c, Paint k, Paint d, Color r) {
  final p = Path()
    ..moveTo(-40, -18)
    ..lineTo(-10, -18)
    ..lineTo(-10, 8)
    ..lineTo(34, 8)
    ..moveTo(-40, 18)
    ..lineTo(8, 18)
    ..lineTo(8, 30);
  c.drawPath(p, k);
  for (final o in const [Offset(-40, -18), Offset(34, 8), Offset(-40, 18), Offset(8, 30)]) {
    c.drawCircle(o, 3.5, d);
  }
  c.drawRect(const Rect.fromLTWH(10, -30, 20, 20), k);
}

void _toprak(Canvas c, Paint k, Paint d, Color r) {
  c
    ..drawLine(const Offset(0, -24), const Offset(0, 0), k)
    ..drawLine(const Offset(-16, 0), const Offset(16, 0), k)
    ..drawLine(const Offset(-10, 7), const Offset(10, 7), k)
    ..drawLine(const Offset(-4, 14), const Offset(4, 14), k);
}

void _acKaynak(Canvas c, Paint k, Paint d, Color r) {
  c
    ..drawCircle(Offset.zero, 18, k)
    ..drawLine(const Offset(0, -18), const Offset(0, -34), k)
    ..drawLine(const Offset(0, 18), const Offset(0, 34), k);
  final p = Path()..moveTo(-11, 0);
  for (var x = -11.0; x <= 11; x += 1) {
    p.lineTo(x, -6 * sin(x / 11 * pi));
  }
  c.drawPath(p, k);
}

// ------------------------------------------------------------ bilgisayar

void _cip(Canvas c, Paint k, Paint d, Color r) {
  c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-18, -18, 36, 36), const Radius.circular(4)), k);
  for (final i in const [-10.0, 0.0, 10.0]) {
    c
      ..drawLine(Offset(-18, i), Offset(-27, i), k)
      ..drawLine(Offset(18, i), Offset(27, i), k)
      ..drawLine(Offset(i, -18), Offset(i, -27), k)
      ..drawLine(Offset(i, 18), Offset(i, 27), k);
  }
  c.drawCircle(const Offset(-10, -10), 2.5, d);
}

void _ikili(Canvas c, Paint k, Paint d, Color r) => _yazi(c, '1010', r, 18);
void _etiket(Canvas c, Paint k, Paint d, Color r) => _yazi(c, '</>', r, 24);
void _suslu(Canvas c, Paint k, Paint d, Color r) => _yazi(c, '{ }', r, 26);
void _imlec(Canvas c, Paint k, Paint d, Color r) => _yazi(c, '>_', r, 24);

void _ekran(Canvas c, Paint k, Paint d, Color r) {
  c
    ..drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-28, -22, 56, 36), const Radius.circular(4)), k)
    ..drawLine(const Offset(0, 14), const Offset(0, 24), k)
    ..drawLine(const Offset(-14, 24), const Offset(14, 24), k);
}

// ----------------------------------------------------------------- enerji

void _turbin(Canvas c, Paint k, Paint d, Color r) {
  c.drawLine(const Offset(0, 0), const Offset(0, 42), k);
  c.drawLine(const Offset(-8, 42), const Offset(8, 42), k);
  for (var i = 0; i < 3; i++) {
    final aci = -pi / 2 + i * 2 * pi / 3;
    final uc = _kutupsal(30, aci);
    final yan = _kutupsal(6, aci + pi / 2);
    final orta = _kutupsal(14, aci);
    final p = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(orta.dx + yan.dx, orta.dy + yan.dy, uc.dx, uc.dy)
      ..quadraticBezierTo(orta.dx - yan.dx * 0.3, orta.dy - yan.dy * 0.3, 0, 0);
    c.drawPath(p, k);
  }
  c.drawCircle(Offset.zero, 3.5, d);
}

void _gunes(Canvas c, Paint k, Paint d, Color r) {
  c.drawCircle(Offset.zero, 11, k);
  for (var i = 0; i < 8; i++) {
    final aci = i * pi / 4;
    c.drawLine(_kutupsal(16, aci), _kutupsal(24, aci), k);
  }
}

void _batarya(Canvas c, Paint k, Paint d, Color r) {
  c
    ..drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-14, -22, 28, 46), const Radius.circular(4)), k)
    ..drawRect(const Rect.fromLTWH(-5, -27, 10, 5), d)
    ..drawLine(const Offset(-6, -8), const Offset(6, -8), k)
    ..drawLine(const Offset(0, -14), const Offset(0, -2), k)
    ..drawLine(const Offset(-6, 12), const Offset(6, 12), k);
}

void _yaprak(Canvas c, Paint k, Paint d, Color r) {
  final p = Path()
    ..moveTo(-20, 20)
    ..quadraticBezierTo(-22, -18, 22, -22)
    ..quadraticBezierTo(18, 20, -20, 20);
  c
    ..drawPath(p, k)
    ..drawLine(const Offset(-20, 20), const Offset(10, -10), k);
}

void _panel(Canvas c, Paint k, Paint d, Color r) {
  final p = Path()
    ..moveTo(-26, 12)
    ..lineTo(-16, -14)
    ..lineTo(26, -14)
    ..lineTo(16, 12)
    ..close();
  c
    ..drawPath(p, k)
    ..drawLine(const Offset(-21, -1), const Offset(21, -1), k)
    ..drawLine(const Offset(2, -14), const Offset(-2, 12), k)
    ..drawLine(const Offset(0, 12), const Offset(0, 26), k);
}

// ----------------------------------------------------------------- kimya

void _benzen(Canvas c, Paint k, Paint d, Color r) {
  c
    ..drawPath(_cokgen(6, 22), k)
    ..drawCircle(Offset.zero, 12, k);
}

void _erlenmeyer(Canvas c, Paint k, Paint d, Color r) {
  final p = Path()
    ..moveTo(-6, -30)
    ..lineTo(-6, -10)
    ..lineTo(-22, 26)
    ..lineTo(22, 26)
    ..lineTo(6, -10)
    ..lineTo(6, -30);
  c
    ..drawPath(p, k)
    ..drawLine(const Offset(-10, -30), const Offset(10, -30), k)
    ..drawLine(const Offset(-16, 12), const Offset(16, 12), k)
    ..drawCircle(const Offset(-4, 4), 2.5, k)
    ..drawCircle(const Offset(5, -2), 2, k);
}

void _tup(Canvas c, Paint k, Paint d, Color r) {
  final p = Path()
    ..moveTo(-7, -30)
    ..lineTo(-7, 20)
    ..arcToPoint(const Offset(7, 20), radius: const Radius.circular(7), clockwise: false)
    ..lineTo(7, -30);
  c
    ..drawPath(p, k)
    ..drawLine(const Offset(-10, -30), const Offset(10, -30), k)
    ..drawLine(const Offset(-7, 6), const Offset(7, 6), k);
}

void _molekul(Canvas c, Paint k, Paint d, Color r) {
  const a = Offset(-18, 10), b = Offset(0, -14), cc = Offset(20, 8), e = Offset(2, 28);
  c
    ..drawLine(a, b, k)
    ..drawLine(b, cc, k)
    ..drawLine(b, e, k)
    ..drawCircle(a, 6, k)
    ..drawCircle(b, 8, k)
    ..drawCircle(cc, 6, k)
    ..drawCircle(e, 5, k);
}

void _damla(Canvas c, Paint k, Paint d, Color r) {
  final p = Path()
    ..moveTo(0, -24)
    ..quadraticBezierTo(18, 2, 0, 18)
    ..quadraticBezierTo(-18, 2, 0, -24);
  c.drawPath(p, k);
}

// ----------------------------------------------------------------- makine

void _disli(Canvas c, Paint k, Paint d, Color r) {
  const dis = 10;
  const adim = 2 * pi / dis;
  final p = Path();
  for (var i = 0; i < dis; i++) {
    final a = i * adim;
    final noktalar = [
      _kutupsal(17, a),
      _kutupsal(24, a + adim * 0.15),
      _kutupsal(24, a + adim * 0.45),
      _kutupsal(17, a + adim * 0.6),
    ];
    for (var j = 0; j < noktalar.length; j++) {
      final n = noktalar[j];
      i == 0 && j == 0 ? p.moveTo(n.dx, n.dy) : p.lineTo(n.dx, n.dy);
    }
  }
  p.close();
  c
    ..drawPath(p, k)
    ..drawCircle(Offset.zero, 7, k);
}

void _somun(Canvas c, Paint k, Paint d, Color r) {
  c
    ..drawPath(_cokgen(6, 18, baslangic: 0), k)
    ..drawCircle(Offset.zero, 8, k);
}

void _anahtar(Canvas c, Paint k, Paint d, Color r) {
  final kalin = Paint()
    ..color = r
    ..style = PaintingStyle.stroke
    ..strokeWidth = k.strokeWidth * 2.2
    ..strokeCap = StrokeCap.round;
  c
    ..drawLine(const Offset(-24, 24), const Offset(6, -6), kalin)
    ..drawArc(Rect.fromCircle(center: const Offset(14, -14), radius: 11), pi * 0.9, pi * 1.5, false, k);
}

void _yay(Canvas c, Paint k, Paint d, Color r) {
  final p = Path()..moveTo(0, -32);
  for (var i = 0; i < 8; i++) {
    p.lineTo(i.isEven ? 12 : -12, -26 + i * 7.5);
  }
  p.lineTo(0, 32);
  c.drawPath(p, k);
}

void _piston(Canvas c, Paint k, Paint d, Color r) {
  c
    ..drawRect(const Rect.fromLTWH(-14, -28, 28, 22), k)
    ..drawLine(const Offset(-14, -20), const Offset(14, -20), k)
    ..drawLine(const Offset(0, -6), const Offset(10, 22), k)
    ..drawCircle(const Offset(10, 26), 5, k);
}

// --------------------------------------------------------------- moleküler

void _dna(Canvas c, Paint k, Paint d, Color r) {
  final ust = Path(), alt = Path();
  for (var x = -36.0; x <= 36; x += 1.5) {
    final y = 13 * sin(x / 36 * 2 * pi);
    x == -36 ? ust.moveTo(x, y) : ust.lineTo(x, y);
    x == -36 ? alt.moveTo(x, -y) : alt.lineTo(x, -y);
  }
  c
    ..drawPath(ust, k)
    ..drawPath(alt, k);
  for (var x = -31.5; x <= 32; x += 6) {
    final y = 13 * sin(x / 36 * 2 * pi);
    c.drawLine(Offset(x, y), Offset(x, -y), k);
  }
}

void _hucre(Canvas c, Paint k, Paint d, Color r) {
  c
    ..drawOval(const Rect.fromLTWH(-26, -20, 52, 40), k)
    ..drawCircle(const Offset(-4, -2), 8, k)
    ..drawCircle(const Offset(-4, -2), 2.5, d)
    ..drawCircle(const Offset(14, 8), 2, d)
    ..drawCircle(const Offset(10, -10), 1.6, d);
}

void _kromozom(Canvas c, Paint k, Paint d, Color r) {
  final kalin = Paint()
    ..color = r
    ..style = PaintingStyle.stroke
    ..strokeWidth = k.strokeWidth * 4
    ..strokeCap = StrokeCap.round;
  final p = Path()
    ..moveTo(-12, -24)
    ..quadraticBezierTo(0, 0, -12, 24)
    ..moveTo(12, -24)
    ..quadraticBezierTo(0, 0, 12, 24);
  c.drawPath(p, kalin);
}

void _petri(Canvas c, Paint k, Paint d, Color r) {
  c
    ..drawCircle(Offset.zero, 24, k)
    ..drawCircle(Offset.zero, 19, k)
    ..drawCircle(const Offset(-6, -4), 3, d)
    ..drawCircle(const Offset(7, 5), 2.2, d)
    ..drawCircle(const Offset(2, -9), 1.8, d);
}

// ------------------------------------------------------------------- gıda

void _bugday(Canvas c, Paint k, Paint d, Color r) {
  c.drawLine(const Offset(0, 34), const Offset(0, -30), k);
  for (var i = 0; i < 4; i++) {
    final y = -24.0 + i * 11;
    c
      ..drawOval(Rect.fromCenter(center: Offset(-6, y), width: 9, height: 15), k)
      ..drawOval(Rect.fromCenter(center: Offset(6, y), width: 9, height: 15), k);
  }
}

void _sise(Canvas c, Paint k, Paint d, Color r) {
  final p = Path()
    ..moveTo(-5, -32)
    ..lineTo(5, -32)
    ..lineTo(5, -20)
    ..quadraticBezierTo(15, -12, 15, 0)
    ..lineTo(15, 30)
    ..lineTo(-15, 30)
    ..lineTo(-15, 0)
    ..quadraticBezierTo(-15, -12, -5, -20)
    ..close();
  c
    ..drawPath(p, k)
    ..drawLine(const Offset(-15, 8), const Offset(15, 8), k);
}

void _peynir(Canvas c, Paint k, Paint d, Color r) {
  final p = Path()
    ..moveTo(-28, 16)
    ..lineTo(26, 16)
    ..lineTo(26, -2)
    ..lineTo(-28, -18)
    ..close();
  c
    ..drawPath(p, k)
    ..drawCircle(const Offset(-6, 4), 4, k)
    ..drawCircle(const Offset(12, 8), 2.5, k)
    ..drawCircle(const Offset(10, -2), 2, d);
}

void _elma(Canvas c, Paint k, Paint d, Color r) {
  final p = Path()
    ..moveTo(0, -14)
    ..cubicTo(-30, -26, -32, 18, -8, 26)
    ..quadraticBezierTo(0, 22, 8, 26)
    ..cubicTo(32, 18, 30, -26, 0, -14);
  c
    ..drawPath(p, k)
    ..drawLine(const Offset(0, -14), const Offset(3, -26), k)
    ..drawOval(Rect.fromCenter(center: const Offset(11, -24), width: 14, height: 7), k);
}

final Map<String, List<Motif>> _motifler = {
  'ehm': [_direnc, _bjt, _simsek, _devreYolu, _kondansator, _toprak, _acKaynak],
  'bm': [_cip, _etiket, _ikili, _suslu, _imlec, _ekran],
  'esm': [_turbin, _gunes, _batarya, _yaprak, _panel, _simsek],
  'km': [_benzen, _erlenmeyer, _molekul, _tup, _damla],
  'mm': [_disli, _somun, _anahtar, _yay, _piston],
  'mbg': [_dna, _hucre, _kromozom, _molekul, _petri],
  'gm': [_bugday, _sise, _peynir, _elma, _erlenmeyer, _petri],
};
