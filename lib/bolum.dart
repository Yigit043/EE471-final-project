import 'package:flutter/material.dart' hide Text;

import 'ceviri.dart';
import 'backend.dart';
import 'data.dart';
import 'desen.dart';
import 'home.dart' show TemaAnahtari;

/// Girişten sonra, bölüm seçilmemişse gösterilir.
class BolumSecEkrani extends StatelessWidget {
  const BolumSecEkrani({super.key, required this.havuzlar});

  final Map<String, DersHavuzu> havuzlar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bölümünü seç'),
        actions: const [TemaAnahtari(), SizedBox(width: 8)],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Ders havuzu ve ders saatleri bölümüne göre gelir. '
            'Bölümünü sonra "Profil" sayfasından değiştirebilirsin.',
            style: tema.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          for (final b in kBolumler) _BolumKarti(bolum: b, havuz: havuzlar[b.id]),
        ],
      ),
    );
  }
}

/// Her bölüm kendi renginde, sağında kendi deseniyle.
class _BolumKarti extends StatelessWidget {
  const _BolumKarti({required this.bolum, required this.havuz});

  final Bolum bolum;
  final DersHavuzu? havuz;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final renkler = ColorScheme.fromSeed(seedColor: bolum.renk, brightness: tema.brightness);
    final dersSayisi = havuz?.dersler.length ?? 0;
    final hazir = dersSayisi > 0;
    return Card(
      clipBehavior: Clip.antiAlias,
      color: renkler.primaryContainer.withValues(alpha: hazir ? 0.85 : 0.45),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        onTap: () => bolumAyari.sec(bolum.id),
        child: Stack(
          children: [
            Positioned(
              right: -30,
              top: -20,
              bottom: -20,
              width: 200,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: BolumDeseni(
                    bolumId: bolum.id,
                    renk: renkler.primary.withValues(alpha: 0.28),
                    hucre: 64,
                    kalinlik: 1.4,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: renkler.primary,
                    child: Icon(bolum.ikon, color: renkler.onPrimary, size: 28),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(bolum.ad,
                            style: tema.textTheme.titleMedium?.copyWith(
                                color: renkler.onPrimaryContainer, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(
                          hazir
                              ? '$dersSayisi ders · ${havuz!.donem}'
                              : 'Ders listesi yakında · kendi derslerini ekleyebilirsin',
                          style: tema.textTheme.bodySmall
                              ?.copyWith(color: renkler.onPrimaryContainer),
                        ),
                        if (!hazir)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: renkler.onPrimaryContainer,
                              padding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(Icons.upload_file, size: 18),
                            label: const Text('Ders programını gönder'),
                            onPressed: () => programGonderGoster(context, bolum),
                          ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: renkler.onPrimaryContainer),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ders listesi olmayan bölümler için: öğrenci bölümünün güncel ders programının linkini
/// ya da kısa bir açıklamasını uygulama içinden gönderir. E-posta adresi gösterilmez;
/// istekler yöneticinin Firebase konsoluna düşer, gönderenin adı görünmez.
void programGonderGoster(BuildContext context, Bolum bolum) {
  showDialog<void>(context: context, builder: (_) => _ProgramIstegiDialogu(bolum: bolum));
}

class _ProgramIstegiDialogu extends StatefulWidget {
  const _ProgramIstegiDialogu({required this.bolum});
  final Bolum bolum;

  @override
  State<_ProgramIstegiDialogu> createState() => _ProgramIstegiDialoguState();
}

class _ProgramIstegiDialoguState extends State<_ProgramIstegiDialogu> {
  final _metin = TextEditingController();
  bool _gonderiliyor = false;
  String? _hata;

  @override
  void dispose() {
    _metin.dispose();
    super.dispose();
  }

  Future<void> _gonder() async {
    final metin = _metin.text.trim();
    if (metin.length < 5) {
      setState(() => _hata = 'Programın linkini ya da nerede bulunacağını yaz.');
      return;
    }
    setState(() {
      _gonderiliyor = true;
      _hata = null;
    });
    try {
      await backend.programIstegiGonder(bolumId: widget.bolum.id, metin: metin);
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gönderildi, teşekkürler! Program eklenince listede görünecek.')),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _gonderiliyor = false;
          _hata = '$e'.replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return AlertDialog(
      icon: const Icon(Icons.upload_file),
      title: Text('${widget.bolum.kisa} ders programını ekleyelim'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${widget.bolum.ad} için ders listesi henüz yok. Bölüm sitesindeki bu dönemin '
                'ders programı linkini yapıştırman yeterli; birkaç gün içinde eklenir, '
                'uygulamayı güncellemen gerekmez.'),
            const SizedBox(height: 12),
            TextField(
              controller: _metin,
              maxLines: 3,
              maxLength: 500,
              decoration: InputDecoration(
                labelText: cevir('Program linki veya açıklama'),
                hintText: cevir('ör. https://xxx.iyte.edu.tr/... (2026-2027 Güz)'),
                border: OutlineInputBorder(),
              ),
            ),
            Text('Kim gönderdiği gösterilmez.', style: tema.textTheme.bodySmall),
            if (_hata != null) ...[
              const SizedBox(height: 8),
              Text(_hata!, style: TextStyle(color: tema.colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        FilledButton(
          onPressed: _gonderiliyor ? null : _gonder,
          child: const Text('Gönder'),
        ),
      ],
    );
  }
}
