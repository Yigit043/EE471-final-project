import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import 'ceviri.dart';
import 'asistan.dart';
import 'calisma_kocu.dart';
import 'assignments.dart';
import 'backend.dart';
import 'bildirim.dart';
import 'data.dart';
import 'desen.dart';
import 'dogrulama.dart';
import 'duyurular.dart';
import 'hazirlik.dart';
import 'notlar.dart';
import 'mufredat.dart';
import 'profil.dart';
import 'program.dart';
import 'takvim.dart';

void kosullariGoster(BuildContext context) {
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Kullanım koşulları'),
      content: const SingleChildScrollView(child: Text(kKullanimKosullari)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Tamam')),
      ],
    ),
  );
}

void gizlilikGoster(BuildContext context) {
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Gizlilik politikası'),
      content: const SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(kGizlilikOzeti),
            SizedBox(height: 8),
            Text('Tam metin:'),
            SelectableText(kGizlilikAdresi),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Tamam')),
      ],
    ),
  );
}

/// Gece/gündüz anahtarı: gündüzde güneş, gecede ay.
class TemaAnahtari extends StatelessWidget {
  const TemaAnahtari({super.key});

  @override
  Widget build(BuildContext context) {
    final koyu = Theme.of(context).brightness == Brightness.dark;
    // Köşedeki düğmeler: dil (bayrak + ad) ve gece/gündüz.
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const DilSecici(),
        Tooltip(
          message: cevir(koyu ? 'Gündüz moduna geç' : 'Gece moduna geç'),
          child: Switch(
            value: koyu,
            onChanged: (v) => temaAyari.ayarla(v),
            thumbIcon: WidgetStateProperty.resolveWith(
              (states) => Icon(
                states.contains(WidgetState.selected) ? Icons.dark_mode : Icons.light_mode,
                size: 16,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class AnaEkran extends StatefulWidget {
  const AnaEkran({super.key, required this.havuz, required this.secimler});

  final DersHavuzu havuz;
  final Secimler secimler;

  @override
  State<AnaEkran> createState() => _AnaEkranState();
}

class _AnaEkranState extends State<AnaEkran> {
  int _sekme = 0;

  // --- bildirimler: ortak kayıtları dinleyip hatırlatmaları telefonda kurar
  StreamSubscription<List<Kayit>>? _abonelik;
  List<Kayit> _paylasilan = const [];
  String _kodImzasi = '';
  late final Listenable _dinlenen = Listenable.merge(
      [widget.secimler, kisiselNotlar, engelListesi, bildirimler, backend.oturumDegisti]);

  @override
  void initState() {
    super.initState();
    _dinlenen.addListener(_bildirimleriGuncelle);
    _bildirimleriGuncelle();
    bildirimler.ilkKezIzinIste();
    // Uygulama bir onay bildirimine dokunularak açıldıysa onay sayfasını göster.
    WidgetsBinding.instance.addPostFrameCallback((_) => bildirimler.acilisBildiriminiIsle());
  }

  @override
  void dispose() {
    _dinlenen.removeListener(_bildirimleriGuncelle);
    _abonelik?.cancel();
    bildirimler.hepsiniIptal(); // çıkış yapınca ya da bölüm değişince
    super.dispose();
  }

  void _bildirimleriGuncelle() {
    final kodlar = widget.secimler.dersKodlari;
    // Sunucuya sadece ders kodları gider: kişi sayısı (onay eşiği) ve onay bildirimleri için.
    backend.derslerimDegisti(kodlar).catchError((Object _) {});
    if (!bildirimler.destekleniyor) return;
    final imza = kodlar.join(',');
    if (_abonelik == null || imza != _kodImzasi) {
      _kodImzasi = imza;
      _abonelik?.cancel();
      _abonelik = backend.izle(kodlar).listen((liste) {
        _paylasilan = liste;
        _planla();
      }, onError: (Object _) {});
    }
    _planla();
  }

  void _planla() => bildirimler.planla(
        kayitlar: [
          ...engelListesi.suz(_paylasilan),
          ...kisiselNotlar.gosterilecekler(widget.secimler.dersKodlari),
        ],
        havuz: widget.havuz,
        secimler: widget.secimler,
      );
  static const _basliklar = [
    'Ders Programı',
    'Akademik Takvim',
    'Ödev & Sınav',
    'Duyurular',
    'Derslerim',
  ];

  void _asistaniAc() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => AsistanSayfasi(havuz: widget.havuz, secimler: widget.secimler),
      ));

  void _kocuAc() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => CalismaKocuSayfasi(havuz: widget.havuz, secimler: widget.secimler),
      ));

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final bolum = bolumAyari.secili;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: tema.colorScheme.primaryContainer,
        foregroundColor: tema.colorScheme.onPrimaryContainer,
        flexibleSpace: const ClipRect(child: BolumArkaPlani(yogunluk: 1.6, gecis: false)),
        title: Row(
          children: [
            if (bolum != null) ...[
              Icon(bolum.ikon, size: 22),
              const SizedBox(width: 8),
            ],
            Flexible(child: Text(_basliklar[_sekme], overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: cevir('Asistan'),
            icon: const Icon(Icons.auto_awesome),
            onPressed: _asistaniAc,
          ),
          const TemaAnahtari(),
          IconButton(
            tooltip: cevir('Profil'),
            icon: const ProfilSimgesi(),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const HesapSayfasi())),
          ),
        ],
      ),
      body: Stack(
        children: [
          const Positioned.fill(child: BolumArkaPlani()),
          ListenableBuilder(
        listenable: Listenable.merge([widget.secimler, notDefteri, kisiselNotlar, engelListesi]),
        builder: (context, _) {
          switch (_sekme) {
            case 0:
              return ProgramSekmesi(havuz: widget.havuz, secimler: widget.secimler);
            case 1:
              return TakvimSekmesi(havuz: widget.havuz, secimler: widget.secimler);
            case 2:
              return OdevlerSekmesi(havuz: widget.havuz, secimler: widget.secimler);
            case 3:
              return DuyurularSekmesi(havuz: widget.havuz, secimler: widget.secimler);
            default:
              return DerslerimSekmesi(havuz: widget.havuz, secimler: widget.secimler);
          }
        },
          ),
        ],
      ),
      // Ödev ve Duyuru sekmelerinin kendi "ekle" düğmesi var, takvimde düğmeler günleri kapatıyordu;
      // bu sekmelerde asistan üst çubukta.
      floatingActionButton: (_sekme == 1 || _sekme == 2 || _sekme == 3)
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.extended(
                  heroTag: 'koc',
                  onPressed: _kocuAc,
                  icon: const Icon(Icons.route_outlined),
                  label: const Text('Çalışma koçu'),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.extended(
                  heroTag: 'asistan',
                  onPressed: _asistaniAc,
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('Asistan'),
                ),
              ],
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _sekme,
        onDestinationSelected: (i) => setState(() => _sekme = i),
        destinations: [
          NavigationDestination(icon: Icon(Icons.calendar_view_week_outlined), label: cevir('Program')),
          NavigationDestination(icon: Icon(Icons.calendar_month_outlined), label: cevir('Takvim')),
          NavigationDestination(icon: Icon(Icons.event_note_outlined), label: cevir('Ödev/Sınav')),
          NavigationDestination(icon: Icon(Icons.campaign_outlined), label: cevir('Duyuru')),
          NavigationDestination(icon: Icon(Icons.list_alt_outlined), label: cevir('Derslerim')),
        ],
      ),
    );
  }
}

/// Boş liste durumlarında gösterilen ikon + mesaj.
class BosDurum extends StatelessWidget {
  const BosDurum({super.key, required this.ikon, required this.mesaj});

  final IconData ikon;
  final String mesaj;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(ikon, size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(mesaj, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- derslerim

class DerslerimSekmesi extends StatelessWidget {
  const DerslerimSekmesi({super.key, required this.havuz, required this.secimler});

  final DersHavuzu havuz;
  final Secimler secimler;

  void _detay(BuildContext context, String kod) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => DersDetaySayfasi(havuz: havuz, secimler: secimler, kod: kod),
    ));
  }

  void _saatSec(BuildContext context, String kod) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SaatSeciciSayfasi(havuz: havuz, secimler: secimler, kod: kod),
    ));
  }

  Future<void> _dersEkle(BuildContext context) async {
    final kod = await Navigator.of(context).push<String>(MaterialPageRoute(
      builder: (_) => DersEkleSayfasi(havuz: havuz, secimler: secimler),
    ));
    // Bölüm dersleri saatlerine otomatik yerleşir; saati olmayan (kişisel) ders için
    // hemen saat seçme sayfasına geç.
    if (kod != null &&
        context.mounted &&
        secimler.saatler(kod).isEmpty &&
        !kStajKodlari.contains(kod)) {
      _saatSec(context, kod);
    }
  }

  Future<void> _dersCikar(BuildContext context, String kod) async {
    final emin = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$kod derslerinden çıkarılsın mı?'),
        content: const Text('Programdaki saatleri de silinir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Çıkar')),
        ],
      ),
    );
    if (emin == true) await secimler.dersCikar(kod);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text('${havuz.bolum} · ${havuz.donem}', style: tema.textTheme.bodyMedium),
        ),
        if (secimler.bos)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: BosDurum(
              ikon: Icons.library_add_outlined,
              mesaj: 'Henüz ders eklemedin. Aşağıdaki butonla bu dönem aldığın dersleri ekle; '
                  'bölüm derslerinin saatleri programına otomatik yerleşir.',
            ),
          ),
        for (final kod in secimler.dersKodlari)
          if (kStajKodlari.contains(kod))
            _StajKarti(
              kod: kod,
              ad: dersAdi(havuz, secimler, kod),
              onCikar: () => _dersCikar(context, kod),
            )
          else
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: dersRengi(kod).arka,
                child: Icon(Icons.book_outlined, color: dersRengi(kod).yazi, size: 20),
              ),
              title: Text('$kod · ${dersAdi(havuz, secimler, kod)}'),
              subtitle: Text([
                [
                  ...dersEtiketleri(havuz, secimler, kod),
                  secimler.saatler(kod).isEmpty
                      ? 'Saat seçilmedi'
                      : saatOzeti(secimler.saatler(kod)),
                ].join(' · '),
                notDefteri.kalemler(kod).isEmpty
                    ? 'Not takibi için dokun'
                    : 'Tahmini not: ${notYaz(notDefteri.tahminiOrtalama(kod))}'
                        ' · Şu ana kadar: ${notYaz(notDefteri.gercekOrtalama(kod))}',
              ].join('\n')),
              isThreeLine: true,
              onTap: () => _detay(context, kod),
              trailing: IconButton(
                tooltip: cevir('Dersi çıkar'),
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => _dersCikar(context, kod),
              ),
            ),
          ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          icon: const Icon(Icons.add),
          label: const Text('Ders ekle'),
          onPressed: () => _dersEkle(context),
        ),
      ],
    );
  }
}

/// Derslerim'de staj kartı: not takibi yerine staj durumu.
class _StajKarti extends StatelessWidget {
  const _StajKarti({required this.kod, required this.ad, required this.onCikar});

  final String kod;
  final String ad;
  final VoidCallback onCikar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return ListenableBuilder(
      listenable: profil,
      builder: (context, _) {
        final durum = profil.stajDurumu(kod);
        return Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: tema.colorScheme.tertiaryContainer,
                      child: Icon(Icons.work_outline,
                          color: tema.colorScheme.onTertiaryContainer, size: 20),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$kod · $ad', style: tema.textTheme.titleMedium),
                          Text('Kredisiz zorunlu staj · programda saati yok',
                              style: tema.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: cevir('Çıkar'),
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: onCikar,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SegmentedButton<StajDurumu>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: [
                    for (final s in StajDurumu.values) ButtonSegment(value: s, label: Text(s.ad)),
                  ],
                  selected: {durum},
                  onSelectionChanged: (s) => profil.stajDurumuAyarla(kod, s.first),
                ),
                const SizedBox(height: 6),
                Text(
                  'Staj defteri/rapor teslim tarihini Ödev & Sınav sekmesinden $kod dersine ekleyebilirsin.',
                  style: tema.textTheme.bodySmall?.copyWith(color: tema.colorScheme.outline),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- hesap

class HesapSayfasi extends StatefulWidget {
  const HesapSayfasi({super.key});

  @override
  State<HesapSayfasi> createState() => _HesapSayfasiState();
}

class _HesapSayfasiState extends State<HesapSayfasi> {
  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: ListenableBuilder(
        listenable: backend.oturumDegisti,
        builder: (context, _) => ListView(
        children: [
          const ProfilKarti(),
          if (backend.demoModu)
            Card(
              margin: const EdgeInsets.all(12),
              color: tema.colorScheme.tertiaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Demo modundasın: girdiğin ödev ve sınavlar sadece bu cihazda saklanıyor, '
                  'başkaları görmüyor.',
                  style: TextStyle(color: tema.colorScheme.onTertiaryContainer),
                ),
              ),
            ),
          if (backend.dogrulandi)
            ListTile(
              leading: const Icon(Icons.verified_user_outlined),
              title: Text(backend.eposta),
              subtitle: const Text('Hesap · çıkış yap, hesabı sil'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const HesapAyarlariSayfasi())),
            )
          else
            ListTile(
              leading: const Icon(Icons.school_outlined),
              title: const Text('Öğrenci doğrulaması yapılmadı'),
              subtitle: const Text('Ödev/sınav eklemek ve onaylamak için okul e-postanla doğrula'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => dogrulamaIste(context),
            ),
          ListTile(
            leading: Icon(bolumAyari.secili?.ikon ?? Icons.school_outlined),
            title: Text(bolumAyari.secili?.ad ?? 'Bölüm seçilmedi'),
            subtitle: const Text('Bölüm · değiştirmek için dokun'),
            onTap: () async {
              await bolumAyari.sec(null);
              if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
            },
          ),
          ListTile(
            leading: const Icon(Icons.translate),
            title: Text(bolumAyari.hazirlikta
                ? 'Hazırlık · ${bolumAyari.hazirlikSinifi}'
                : 'Hazırlıkta değilim'),
            subtitle: const Text('Hazırlık sınıfı · değiştirmek için dokun'),
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const HazirlikEkrani())),
          ),
          ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: const Text('Bildirimler'),
            subtitle: const Text('Sınav, ödev ve lab hatırlatmaları'),
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const BildirimAyarlariSayfasi())),
          ),
          ListenableBuilder(
            listenable: engelListesi,
            builder: (context, _) => engelListesi.sayi == 0
                ? const SizedBox.shrink()
                : ListTile(
                    leading: const Icon(Icons.person_off_outlined),
                    title: Text('Gizlediğin kişiler: ${engelListesi.sayi}'),
                    subtitle: const Text('Kayıtları tekrar görmek için dokun'),
                    onTap: () async {
                      final emin = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Gizleme kaldırılsın mı?'),
                          content: const Text('Gizlediğin tüm kişilerin kayıtları tekrar görünür.'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: const Text('Vazgeç')),
                            FilledButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: const Text('Kaldır')),
                          ],
                        ),
                      );
                      if (emin == true) await engelListesi.temizle();
                    },
                  ),
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Kullanım koşulları'),
            onTap: () => kosullariGoster(context),
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('Gizlilik politikası'),
            subtitle: const SelectableText(kGizlilikAdresi),
            onTap: () => gizlilikGoster(context),
          ),
        ],
        ),
      ),
    );
  }
}

/// Profil > e-posta satırı. Çıkış ve hesap silme burada; silme en altta ve
/// iki kez onay (uyarı + şifre) ister. Google Play, hesap silmenin uygulama içinden
/// bulunabilir olmasını şart koşuyor; bu yüzden tamamen gizlemiyoruz.
class HesapAyarlariSayfasi extends StatefulWidget {
  const HesapAyarlariSayfasi({super.key});

  @override
  State<HesapAyarlariSayfasi> createState() => _HesapAyarlariSayfasiState();
}

class _HesapAyarlariSayfasiState extends State<HesapAyarlariSayfasi> {
  bool _siliniyor = false;

  Future<void> _hesabiSil() async {
    final emin = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded),
        title: const Text('Hesabın kalıcı olarak silinsin mi?'),
        content: const Text(
          'Hesabın, onayların, itirazların ve tek başına girdiğin kayıtlar silinir. '
          'Bu cihazdaki profil, not takibi ve kişisel notların da silinir. '
          'Bu işlem geri alınamaz.\n\n'
          'Sadece bu cihazdan çıkmak istiyorsan "Çıkış yap" yeterli.',
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Devam et'),
          ),
        ],
      ),
    );
    if (emin != true || !mounted) return;
    final sifre = await showDialog<String>(
      context: context,
      builder: (context) => _SifreOnayDialogu(eposta: backend.eposta),
    );
    if (sifre == null || !mounted) return;

    setState(() => _siliniyor = true);
    try {
      await backend.hesabiSil(sifre);
      // Cihazdaki kişisel veriler de silinsin.
      await profil.temizle();
      await notDefteri.temizle();
      await kisiselNotlar.temizle();
      await engelListesi.temizle();
      await bildirimler.hepsiniIptal();
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Hesap silinemedi: $e')));
    } finally {
      if (mounted) setState(() => _siliniyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Hesap')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.verified_user_outlined),
            title: Text(backend.eposta),
            subtitle: const Text('Doğrulanmış öğrenci hesabı'),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Çıkış yap'),
            subtitle: const Text('Programın ve notların telefonda kalır'),
            onTap: () async {
              await backend.cikisYap();
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
          const SizedBox(height: 48),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('Tehlikeli bölge',
                style: tema.textTheme.labelLarge?.copyWith(color: tema.colorScheme.error)),
          ),
          ListTile(
            leading: Icon(Icons.delete_forever_outlined, color: tema.colorScheme.error),
            title: Text('Hesabımı sil', style: TextStyle(color: tema.colorScheme.error)),
            subtitle: const Text('Kalıcıdır, geri alınamaz'),
            enabled: !_siliniyor,
            onTap: _hesabiSil,
          ),
          if (_siliniyor) const LinearProgressIndicator(),
        ],
      ),
    );
  }
}

class _SifreOnayDialogu extends StatefulWidget {
  const _SifreOnayDialogu({required this.eposta});

  final String eposta;

  @override
  State<_SifreOnayDialogu> createState() => _SifreOnayDialoguState();
}

class _SifreOnayDialoguState extends State<_SifreOnayDialogu> {
  final _sifre = TextEditingController();

  @override
  void dispose() {
    _sifre.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Hesabı sil'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Bu işlem geri alınamaz. Onaylamak için ${widget.eposta} hesabının şifresini gir.'),
          const SizedBox(height: 12),
          TextField(
            controller: _sifre,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(labelText: cevir('Şifre'), border: OutlineInputBorder()),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
          onPressed: () {
            if (_sifre.text.isEmpty) return;
            Navigator.pop(context, _sifre.text);
          },
          child: const Text('Kalıcı olarak sil'),
        ),
      ],
    );
  }
}
