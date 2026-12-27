import 'package:flutter/material.dart' hide Text;

import 'ceviri.dart';
import 'backend.dart';
import 'data.dart';
import 'dogrulama.dart';

/// "EE333 dersine bir ödev eklendi" bildirimine dokununca açılır.
/// Kimin eklediği gösterilmez; kullanıcı "Evet, gerçek" ya da "Böyle bir şey yok" der.
class KayitOnaySayfasi extends StatefulWidget {
  const KayitOnaySayfasi({super.key, required this.kayitId});
  final String kayitId;

  @override
  State<KayitOnaySayfasi> createState() => _KayitOnaySayfasiState();
}

class _KayitOnaySayfasiState extends State<KayitOnaySayfasi> {
  late Future<Kayit?> _kayit = backend.kayitGetir(widget.kayitId);
  bool _isleniyor = false;

  Future<void> _oyla(bool gercek) async {
    if (!await dogrulamaIste(context)) return;
    setState(() => _isleniyor = true);
    try {
      gercek ? await backend.onayla(widget.kayitId) : await backend.itirazEt(widget.kayitId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(gercek ? 'Teşekkürler, onayladın.' : 'Teşekkürler, itiraz ettin.'),
      ));
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isleniyor = false;
        _kayit = backend.kayitGetir(widget.kayitId);
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('İşlem yapılamadı: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Bu kayıt gerçek mi?')),
      body: FutureBuilder<Kayit?>(
        future: _kayit,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final k = snap.data;
          if (k == null) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('Bu kayıt silinmiş ya da gizlenmiş.', textAlign: TextAlign.center),
              ),
            );
          }
          final uid = backend.uid;
          final oyVerdim = k.onaylayanlar.contains(uid) || k.itirazEdenler.contains(uid);
          final renk = k.tur.renk(tema.brightness);
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                children: [
                  Icon(k.tur.ikon, color: renk),
                  const SizedBox(width: 8),
                  Text('${k.dersKodu} · ${k.tur.ad}', style: tema.textTheme.titleMedium),
                ],
              ),
              const SizedBox(height: 12),
              Text(k.baslik, style: tema.textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(k.zamanMetni, style: tema.textTheme.bodyLarge),
              if (k.aciklama.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(k.aciklama),
              ],
              const SizedBox(height: 16),
              Text(
                '${k.onaylayanlar.length}/${k.esik} onay'
                '${k.itirazEdenler.isEmpty ? '' : ' · ${k.itirazEdenler.length} itiraz'}'
                ' · Kimin eklediği gösterilmez.',
                style: tema.textTheme.bodySmall,
              ),
              const SizedBox(height: 28),
              if (oyVerdim)
                const Card(
                  child: ListTile(
                    leading: Icon(Icons.check_circle_outline),
                    title: Text('Bu kayıt için zaten oy verdin.'),
                  ),
                )
              else ...[
                FilledButton.icon(
                  onPressed: _isleniyor ? null : () => _oyla(true),
                  icon: const Icon(Icons.check),
                  label: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Evet, bu gerçek'),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _isleniyor ? null : () => _oyla(false),
                  icon: const Icon(Icons.block),
                  label: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Böyle bir şey yok'),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Emin değilsen hiçbir şeye basma; Teams\'ten ya da hocanın duyurusundan kontrol edebilirsin.',
                  style: tema.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
