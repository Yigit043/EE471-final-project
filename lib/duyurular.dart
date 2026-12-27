import 'package:flutter/material.dart' hide Text;

import 'ceviri.dart';
import 'assignments.dart';
import 'backend.dart';
import 'data.dart';
import 'home.dart';

/// Ders duyuruları: "bu hafta ders iptal", "konu sınavdan çıkarıldı" gibi.
/// Ödevlerle aynı onay mekanizması: 3 kişi onaylayınca kesinleşir.
class DuyurularSekmesi extends StatefulWidget {
  const DuyurularSekmesi({super.key, required this.havuz, required this.secimler});

  final DersHavuzu havuz;
  final Secimler secimler;

  @override
  State<DuyurularSekmesi> createState() => _DuyurularSekmesiState();
}

class _DuyurularSekmesiState extends State<DuyurularSekmesi> {
  String _akisAnahtari = '';
  Stream<List<Kayit>>? _akis;
  List<Kayit> _sonListe = const [];

  Stream<List<Kayit>> _akisiAl() {
    final kodlar = widget.secimler.dersKodlari;
    final anahtar = kodlar.join(',');
    if (_akis == null || anahtar != _akisAnahtari) {
      _akisAnahtari = anahtar;
      _akis = backend.izle(kodlar);
    }
    return _akis!;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.secimler.bos) {
      return const BosDurum(
        ikon: Icons.campaign_outlined,
        mesaj: 'Duyuruları görmek için önce "Derslerim" sekmesinden derslerini seç.',
      );
    }
    final tema = Theme.of(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.campaign_outlined),
        label: const Text('Duyuru yap'),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => KayitEkleSayfasi(
            havuz: widget.havuz,
            secimler: widget.secimler,
            mevcutKayitlar: _sonListe,
            ilkTur: KayitTuru.duyuru,
          ),
        )),
      ),
      body: StreamBuilder<List<Kayit>>(
        stream: _akisiAl(),
        builder: (context, snap) {
          if (snap.hasError) {
            return BosDurum(
              ikon: Icons.cloud_off_outlined,
              mesaj: 'Duyurular yüklenemedi.\n${snap.error}',
            );
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          _sonListe = snap.data!;

          // En yakın tarihli duyuru en üstte.
          final duyurular = engelListesi.suz(_sonListe).where((k) => k.tur == KayitTuru.duyuru).toList()
            ..sort((a, b) => b.tarih.compareTo(a.tarih));
          final kesin = duyurular.where((k) => k.durum == KayitDurumu.kesin).toList();
          final bekleyen = duyurular.where((k) => k.durum == KayitDurumu.bekliyor).toList();
          final gizliSayisi = duyurular.where((k) => k.durum == KayitDurumu.gizli).length;

          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            children: [
              Card(
                color: tema.colorScheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, color: tema.colorScheme.onSecondaryContainer),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Hocanın sınıfta ya da Teams\'te yaptığı duyuruları buraya gir. '
                          'Duyurular da yeterli sayıda kişi onaylayınca kesinleşir; '
                          'ilgili günden 1 hafta sonra listeden kalkar.',
                          style: TextStyle(color: tema.colorScheme.onSecondaryContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (kesin.isEmpty && bekleyen.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 32),
                  child: BosDurum(
                    ikon: Icons.notifications_none,
                    mesaj: 'Seçtiğin derslerde güncel duyuru yok.',
                  ),
                ),
              if (kesin.isNotEmpty) ...[
                _baslik(tema, 'Kesinleşen duyurular'),
                for (final k in kesin)
                  KayitKarti(kayit: k, havuz: widget.havuz, secimler: widget.secimler),
              ],
              if (bekleyen.isNotEmpty) ...[
                _baslik(tema, 'Onay bekleyenler'),
                for (final k in bekleyen)
                  KayitKarti(kayit: k, havuz: widget.havuz, secimler: widget.secimler),
              ],
              if (gizliSayisi > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text('$gizliSayisi duyuru, itirazlar nedeniyle gizlendi.',
                      textAlign: TextAlign.center, style: tema.textTheme.bodySmall),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _baslik(ThemeData tema, String metin) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: Text(metin, style: tema.textTheme.titleMedium),
      );
}
