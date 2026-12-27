import 'package:flutter/material.dart' hide Text;

import 'ceviri.dart';
import 'backend.dart';

/// Uygulama girişsiz açılır. Ders programı, notlar, kişisel notlar, staj ve mezuniyet
/// takibi için hesap gerekmez. Ortak kayıtlara (ödev/sınav/duyuru ekleme, onaylama,
/// itiraz, bildirme) katkı yapmadan önce okul e-postasıyla doğrulama istenir.

const String kDogrulamaAciklamasi =
    'Bu uygulama, kişisel ders takibinin yanında bölümdeki öğrencilerin ödev ve sınavları '
    'birlikte onaylamasını sağlar. Var olmayan bir ödev ya da sınav girilip panik yaratılmasını '
    'önlemek için ortak kayıtlara katkı yapmadan önce gerçek bir öğrenci olduğunu okul '
    'e-postanla doğrulaman gerekiyor.';

/// main.dart'ta ayarlanır: demoda DemoGirisEkrani, gerçek sürümde Firebase giriş akışı.
/// Sayfa, doğrulama tamamlanınca kendini kapatmalıdır.
late Widget Function() girisSayfasiOlustur;

/// Doğrulanmışsa hemen true döner; değilse giriş sayfasını açar.
Future<bool> dogrulamaIste(BuildContext context) async {
  if (backend.dogrulandi) return true;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => girisSayfasiOlustur()),
  );
  return backend.dogrulandi;
}

/// Giriş sayfalarının ve ekleme ekranının üstündeki açıklama kartı.
class DogrulamaAciklamasi extends StatelessWidget {
  const DogrulamaAciklamasi({super.key, this.dugme = false});

  /// true ise kartta "Doğrula" düğmesi de gösterilir (ekleme ekranı için).
  final bool dugme;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final renk = tema.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: renk.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.verified_user_outlined, color: renk.onSecondaryContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Neden öğrenci doğrulaması?',
                      style: tema.textTheme.titleSmall
                          ?.copyWith(color: renk.onSecondaryContainer)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(kDogrulamaAciklamasi,
                style: tema.textTheme.bodyMedium?.copyWith(color: renk.onSecondaryContainer)),
            const SizedBox(height: 6),
            Text(
              'Ders programın, notların, kişisel notların ve staj takibin için giriş gerekmez; '
              'onlar sadece senin telefonunda durur.',
              style: tema.textTheme.bodySmall?.copyWith(color: renk.onSecondaryContainer),
            ),
            if (dugme) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  icon: const Icon(Icons.school_outlined),
                  label: const Text('Okul e-postamla doğrula'),
                  onPressed: () => dogrulamaIste(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
