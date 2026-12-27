import 'package:flutter/material.dart' hide Text;

import 'ceviri.dart';
import 'data.dart';
import 'home.dart' show TemaAnahtari;

// ------------------------------------------------------------ hazırlık verisi

/// YDYO hazırlık sınıflarının haftalık programı (kullanıcının gönderdiği
/// "Sınıf Ders Programları" PDF'i). Sınıf -> IS kodu -> hücreler ("gün-saat").
/// Saatler hazırlık düzenine göre: 1 = 09:00-10:00 … 6 = 14:50-15:50 (bkz. kHazirlikDilimleri).
/// IS-1/IS-2/IS-3 programda nasıl yazıyorsa öyle bırakıldı.
const Map<String, Map<String, List<String>>> kHazirlikProgrami = {
  'L1-01': {'IS-1': ['2-4', '2-5', '2-6', '3-4', '3-5', '3-6', '4-4', '5-4', '5-5', '5-6'], 'IS-2': ['1-4', '1-5', '1-6']},
  'L1-02': {'IS-1': ['1-4', '1-5', '1-6', '2-4', '3-4', '3-5', '3-6', '4-4', '4-5', '4-6'], 'IS-2': ['5-4', '5-5', '5-6']},
  'L1-03': {'IS-1': ['1-4', '1-5', '1-6', '3-4', '3-5', '3-6'], 'IS-2': ['2-4', '4-4', '4-5', '4-6'], 'IS-3': ['5-4', '5-5', '5-6']},
  'L1-04': {'IS-1': ['1-4', '1-5', '1-6', '2-4', '2-5', '2-6', '5-4', '5-5', '5-6'], 'IS-2': ['3-4', '3-5', '3-6', '4-5']},
  'L1-05': {'IS-1': ['2-4', '2-5', '2-6', '3-4', '3-5', '3-6', '5-4', '5-5', '5-6'], 'IS-2': ['1-4', '1-5', '1-6', '4-4']},
  'L1-06': {'IS-1': ['2-4', '2-5', '2-6', '3-4', '3-5', '3-6', '4-4', '4-5', '4-6'], 'IS-2': ['1-4', '1-5', '1-6', '5-4']},
  'L1-07': {'IS-1': ['1-4', '1-5', '1-6', '2-4', '2-5', '2-6', '3-4', '3-5', '3-6'], 'IS-2': ['4-4', '4-5', '4-6', '5-4']},
  'L1-08': {'IS-1': ['1-4', '1-5', '1-6', '3-4', '3-5', '3-6', '5-5', '5-6'], 'IS-2': ['2-4', '2-5', '4-4', '4-5', '4-6']},
  'L1-09': {'IS-1': ['1-4', '1-5', '1-6', '2-5', '2-6', '5-4', '5-5', '5-6'], 'IS-2': ['3-4', '3-5', '3-6'], 'IS-3': ['4-5', '4-6']},
  'L2-01': {'IS-1': ['1-4', '2-4', '2-5', '3-4', '3-5', '3-6'], 'IS-2': ['4-4', '4-5', '4-6', '5-4', '5-5', '5-6']},
  'L2-02': {'IS-1': ['1-4', '3-4', '3-5', '3-6', '4-4', '4-5', '4-6', '5-4', '5-5', '5-6'], 'IS-2': ['2-5', '2-6']},
  'L2-03': {'IS-1': ['2-4', '2-5', '2-6', '3-4', '4-4', '4-5', '4-6', '5-4', '5-5', '5-6'], 'IS-2': ['1-5', '1-6']},
  'L2-04': {'IS-1': ['1-5', '1-6', '5-4', '5-5', '5-6'], 'IS-2': ['2-4', '2-5', '4-4', '4-5', '4-6'], 'IS-3': ['3-5', '3-6']},
  'L2-05': {'IS-1': ['2-4', '2-5', '2-6', '3-4', '4-4', '4-5', '4-6', '5-5', '5-6'], 'IS-2': ['1-4', '1-5', '1-6']},
  'L2-06': {'IS-1': ['1-4', '1-5', '1-6', '2-4', '2-5', '2-6', '4-4', '4-5', '4-6'], 'IS-2': ['3-5', '3-6', '5-4']},
  'L3-01': {'IS-1': ['1-1', '1-2', '3-1', '4-1', '4-2', '4-3', '5-1', '5-2', '5-3'], 'IS-2': ['2-2', '2-3']},
  'L3-02': {'IS-1': ['1-1', '2-1', '2-2', '5-1', '5-2', '5-3'], 'IS-2': ['3-1', '3-2', '3-3', '4-1', '4-2']},
  'L3-03': {'IS-1': ['1-2', '1-3', '4-1', '4-2', '4-3'], 'IS-2': ['2-2', '2-3', '3-2', '3-3', '5-1', '5-2']},
  'L3-04': {'IS-1': ['3-1', '3-2', '4-1', '4-2'], 'IS-2': ['1-1', '1-2', '1-3', '5-1'], 'IS-3': ['2-1', '2-2', '2-3']},
  'L3-05': {'IS-1': ['2-1', '2-2', '2-3', '4-1', '4-2', '4-3', '5-1', '5-2'], 'IS-2': ['1-3', '3-2', '3-3']},
  'L3-06': {'IS-1': ['2-1', '2-2', '2-3', '3-3', '5-1', '5-2', '5-3'], 'IS-2': ['1-2', '1-3', '4-2', '4-3']},
  'L3-07': {'IS-1': ['1-1', '1-2', '1-3', '2-1', '2-2', '2-3', '4-3'], 'IS-2': ['3-1', '3-2', '3-3', '5-2']},
  'L3-08': {'IS-1': ['2-1', '2-2', '2-3', '4-1', '4-2', '4-3', '5-1', '5-2'], 'IS-2': ['1-2', '1-3', '3-1']},
  'L3-09': {'IS-1': ['1-1', '2-1', '2-2', '2-3', '3-2', '3-3', '4-1', '4-2'], 'IS-2': ['5-1', '5-2', '5-3']},
  'L3-10': {'IS-1': ['1-1', '1-2', '1-3', '4-1', '4-2', '4-3', '5-1', '5-2', '5-3'], 'IS-2': ['2-1', '3-1']},
  'L3-11': {'IS-1': ['1-1', '2-1', '2-2', '2-3', '3-1', '3-2', '3-3', '4-1'], 'IS-2': ['5-1', '5-2', '5-3']},
};

/// L1, L2, L3
List<String> get hazirlikSeviyeleri =>
    {for (final s in kHazirlikProgrami.keys) s.split('-').first}.toList()..sort();

/// Seviyedeki sınıflar (ör. L1 → L1-01 … L1-09).
List<String> hazirlikSiniflari(String seviye) =>
    kHazirlikProgrami.keys.where((s) => s.startsWith('$seviye-')).toList()..sort();

/// Uygulamadaki ders kodu: sınıf + IS (ör. "L1-03-IS-1"). Sınıfı içerdiği için
/// ödev/sınav paylaşımı ve bildirimler sadece aynı sınıftakilere gider.
String hazirlikDersKodu(String sinif, String isKodu) => '$sinif-$isKodu';

final RegExp _hazirlikKodu = RegExp(r'^(L\d-\d{2})-(IS-\d)$');

bool hazirlikKoduMu(String kod) => _hazirlikKodu.hasMatch(kod);

/// Program hücrelerinde kısa gösterim: "L1-03-IS-1" → "IS-1". Diğer kodlar aynen.
String gorunenKod(String kod) => _hazirlikKodu.firstMatch(kod)?.group(2) ?? kod;

/// Hazırlık öğrencisinin ders listesi (sadece kendi sınıfının IS dersleri).
DersHavuzu hazirlikHavuzu(String sinif) {
  final program = kHazirlikProgrami[sinif] ?? const {};
  return DersHavuzu(
    bolum: 'Hazırlık $sinif',
    donem: '',
    dersler: [
      for (final e in program.entries)
        Ders(
          kod: hazirlikDersKodu(sinif, e.key),
          ad: 'İngilizce hazırlık · ${e.key}',
          saatler: e.value,
          grup: 'Hazırlık $sinif',
        ),
    ],
  );
}

/// Seçilen hazırlık sınıfının derslerini programa koyar. Başka sınıfın hazırlık
/// derslerini çıkarır; bu sınıfın dersi zaten varsa (saatleri elle düzenlenmiş
/// olabilir) dokunmaz. Kendi eklediği kişisel derslere de dokunmaz.
Future<void> hazirlikPrograminiKur(Secimler secimler, String sinif) async {
  final havuz = hazirlikHavuzu(sinif);
  final kodlar = {for (final d in havuz.dersler) d.kod};
  for (final k in secimler.dersKodlari) {
    if (hazirlikKoduMu(k) && !kodlar.contains(k)) await secimler.dersCikar(k);
  }
  for (final d in havuz.dersler) {
    if (secimler.secili(d.kod)) continue;
    await secimler.dersEkle(d.kod);
    await secimler.saatleriAyarla(d.kod, d.saatler.toSet());
  }
}

/// Bölüm ya da hazırlık sınıfı değişince saat düzenini ve programı ayarlar.
/// main'de bolumAyari'nı dinler.
Future<void> programAlaniniGuncelle(Secimler secimler, {bool zorla = false}) async {
  dilimleriAyarla(hazirlik: bolumAyari.hazirlikta);
  await secimler.bolumeGec(bolumAyari.programAlani, zorla: zorla);
  final sinif = bolumAyari.hazirlikSinifi;
  if (sinif != null && secimler.bolumId == 'hazirlik') {
    await hazirlikPrograminiKur(secimler, sinif);
  }
}

/// Ana sayfa seçimi: bölüm → hazırlık sorusu → ana ekran.
Widget anaSayfaSec({
  required Map<String, DersHavuzu> havuzlar,
  required DersHavuzu Function(String bolumId) bolumHavuzu,
  required Widget Function(Key key, DersHavuzu havuz) anaEkran,
  required Widget Function(Map<String, DersHavuzu> havuzlar) bolumSec,
}) {
  final bolum = bolumAyari.secili;
  if (bolum == null) return bolumSec(havuzlar);
  if (!bolumAyari.hazirlikSoruldu) return const HazirlikEkrani();
  final sinif = bolumAyari.hazirlikSinifi;
  return anaEkran(
    ValueKey('${bolum.id}/${sinif ?? '-'}'),
    sinif != null ? hazirlikHavuzu(sinif) : bolumHavuzu(bolum.id),
  );
}

// ------------------------------------------------------------ hazırlık ekranı

/// Bölüm seçiminden sonra: hazırlıkta mısın? Evetse seviye (L1/L2/L3) ve sınıf.
/// Profil sayfasından da açılır (o zaman kaydedince geri döner).
class HazirlikEkrani extends StatefulWidget {
  const HazirlikEkrani({super.key});

  @override
  State<HazirlikEkrani> createState() => _HazirlikEkraniState();
}

class _HazirlikEkraniState extends State<HazirlikEkrani> {
  late bool? _hazirlikta =
      bolumAyari.hazirlikSoruldu ? bolumAyari.hazirlikSinifi != null : null;
  late String? _seviye = bolumAyari.hazirlikSinifi?.split('-').first;
  late String? _sinif = bolumAyari.hazirlikSinifi;

  bool get _hazir => _hazirlikta == false || (_hazirlikta == true && _sinif != null);

  Future<void> _kaydet() async {
    final geriDon = Navigator.of(context).canPop();
    await bolumAyari.hazirlikAyarla(_hazirlikta == true ? _sinif : null);
    if (geriDon && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final ilkKurulum = !Navigator.of(context).canPop();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hazırlık'),
        leading: ilkKurulum
            ? IconButton(
                tooltip: cevir('Bölüm seçimine dön'),
                icon: const Icon(Icons.arrow_back),
                onPressed: () => bolumAyari.sec(null),
              )
            : null,
        actions: const [TemaAnahtari(), SizedBox(width: 8)],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Hazırlık sınıfında mısın?', style: tema.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Hazırlıktaysan sınıfını seç, haftalık programın hazırlık saatleriyle '
            '(09:00-15:50) otomatik gelsin. Sonra Profil sayfasından değiştirebilirsin.',
            style: tema.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          _secenek(tema,
              ikon: Icons.school_outlined,
              baslik: 'Hayır, bölüm derslerini alıyorum',
              secili: _hazirlikta == false,
              onTap: () => setState(() => _hazirlikta = false)),
          _secenek(tema,
              ikon: Icons.translate,
              baslik: 'Evet, hazırlık sınıfındayım',
              secili: _hazirlikta == true,
              onTap: () => setState(() => _hazirlikta = true)),
          if (_hazirlikta == true) ...[
            const SizedBox(height: 20),
            Text('Seviyen', style: tema.textTheme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              emptySelectionAllowed: true,
              segments: [
                for (final s in hazirlikSeviyeleri) ButtonSegment(value: s, label: Text(s)),
              ],
              selected: {if (_seviye != null) _seviye!},
              onSelectionChanged: (s) => setState(() {
                _seviye = s.isEmpty ? null : s.first;
                if (_sinif != null && !_sinif!.startsWith('$_seviye-')) _sinif = null;
              }),
            ),
            if (_seviye != null) ...[
              const SizedBox(height: 20),
              Text('Sınıfın', style: tema.textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in hazirlikSiniflari(_seviye!))
                    ChoiceChip(
                      label: Text(s),
                      selected: _sinif == s,
                      onSelected: (_) => setState(() => _sinif = s),
                    ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _hazir ? _kaydet : null,
            child: Text(ilkKurulum ? 'Devam' : 'Kaydet'),
          ),
        ],
      ),
    );
  }

  Widget _secenek(ThemeData tema,
      {required IconData ikon,
      required String baslik,
      required bool secili,
      required VoidCallback onTap}) {
    return Card(
      color: secili ? tema.colorScheme.primaryContainer : null,
      child: ListTile(
        leading: Icon(ikon),
        title: Text(baslik),
        trailing: Icon(secili ? Icons.radio_button_checked : Icons.radio_button_off),
        onTap: onTap,
      ),
    );
  }
}
