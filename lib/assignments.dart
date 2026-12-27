import 'package:flutter/material.dart' hide Text;

import 'ceviri.dart';
import 'backend.dart';
import 'data.dart';
import 'dogrulama.dart';
import 'home.dart';

/// Ödev & Sınav sekmesinde görünen türler (duyurular ayrı sekmede).
const List<KayitTuru> kOdevSinavTurleri = [
  KayitTuru.odev,
  KayitTuru.sinav,
  KayitTuru.etkinlik,
  KayitTuru.kisisel,
];

// ------------------------------------------------- ödev & sınav listesi

class OdevlerSekmesi extends StatefulWidget {
  const OdevlerSekmesi({super.key, required this.havuz, required this.secimler});

  final DersHavuzu havuz;
  final Secimler secimler;

  @override
  State<OdevlerSekmesi> createState() => _OdevlerSekmesiState();
}

class _OdevlerSekmesiState extends State<OdevlerSekmesi> {
  String _akisAnahtari = '';
  Stream<List<Kayit>>? _akis;
  List<Kayit> _sonListe = const [];

  /// null = hepsi
  KayitTuru? _filtre;

  /// Ders seçimi değişmedikçe aynı aboneliği kullan.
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
        ikon: Icons.event_busy_outlined,
        mesaj: 'Ödev ve sınavları görmek için önce "Derslerim" sekmesinden derslerini seç.',
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Ekle'),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => KayitEkleSayfasi(
            havuz: widget.havuz,
            secimler: widget.secimler,
            mevcutKayitlar: _sonListe,
            ilkTur: _filtre ?? KayitTuru.odev,
          ),
        )),
      ),
      body: StreamBuilder<List<Kayit>>(
        stream: _akisiAl(),
        builder: (context, snap) {
          if (snap.hasError) {
            return BosDurum(
              ikon: Icons.cloud_off_outlined,
              mesaj: 'Kayıtlar yüklenemedi.\n${snap.error}',
            );
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          _sonListe = snap.data!;

          final gorunen = [
            ...engelListesi.suz(_sonListe),
            ...kisiselNotlar.gosterilecekler(widget.secimler.dersKodlari),
          ]
              .where((k) => k.tur != KayitTuru.duyuru)
              .where((k) => _filtre == null || k.tur == _filtre)
              .toList()
            ..sort((a, b) => a.tarih.compareTo(b.tarih));
          final notlar = gorunen.where((k) => k.ozel).toList();
          gorunen.removeWhere((k) => k.ozel);
          final kesin = gorunen.where((k) => k.durum == KayitDurumu.kesin).toList();
          final bekleyen = gorunen.where((k) => k.durum == KayitDurumu.bekliyor).toList();
          final gizliSayisi = gorunen.where((k) => k.durum == KayitDurumu.gizli).length;

          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            children: [
              const _BilgiKarti(),
              const SizedBox(height: 4),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _filtreCipi(null, 'Hepsi', Icons.all_inbox_outlined),
                    for (final t in kOdevSinavTurleri) _filtreCipi(t, t.ad, t.ikon),
                  ],
                ),
              ),
              if (kesin.isEmpty && bekleyen.isEmpty && notlar.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 32),
                  child: BosDurum(
                    ikon: Icons.celebration_outlined,
                    mesaj: 'Seçtiğin derslerde yaklaşan bir şey yok.',
                  ),
                ),
              if (notlar.isNotEmpty) ...[
                const _Baslik('Sadece bana özel'),
                for (final k in notlar)
                  KayitKarti(kayit: k, havuz: widget.havuz, secimler: widget.secimler),
              ],
              if (kesin.isNotEmpty) ...[
                const _Baslik('Kesinleşenler'),
                for (final k in kesin)
                  KayitKarti(kayit: k, havuz: widget.havuz, secimler: widget.secimler),
              ],
              if (bekleyen.isNotEmpty) ...[
                const _Baslik('Onay bekleyenler'),
                for (final k in bekleyen)
                  KayitKarti(kayit: k, havuz: widget.havuz, secimler: widget.secimler),
              ],
              if (gizliSayisi > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    '$gizliSayisi kayıt, itirazlar nedeniyle gizlendi.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _filtreCipi(KayitTuru? tur, String etiket, IconData ikon) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: FilterChip(
          avatar: Icon(ikon, size: 18),
          label: Text(etiket),
          selected: _filtre == tur,
          showCheckmark: false,
          onSelected: (_) => setState(() => _filtre = tur),
        ),
      );
}

class _BilgiKarti extends StatelessWidget {
  const _BilgiKarti();

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Card(
      color: tema.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(Icons.info_outline, color: tema.colorScheme.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Kayıtları öğrenciler girer. Dersi alan kişi sayısına göre 2-5 kişi onaylayınca kesinleşir. '
                'Resmi kaynak her zaman Teams ve hocanın duyurularıdır.',
                style: TextStyle(color: tema.colorScheme.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Baslik extends StatelessWidget {
  const _Baslik(this.metin);
  final String metin;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: Text(metin, style: Theme.of(context).textTheme.titleMedium),
      );
}

// ------------------------------------------------------------ kayıt kartı

class KayitKarti extends StatelessWidget {
  const KayitKarti({
    super.key,
    required this.kayit,
    required this.havuz,
    required this.secimler,
  });

  final Kayit kayit;
  final DersHavuzu havuz;
  final Secimler secimler;

  Future<void> _calistir(BuildContext context, Future<void> Function() islem) async {
    // Onay/itiraz için öğrenci doğrulaması gerekir.
    if (!await dogrulamaIste(context)) return;
    try {
      await islem();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('İşlem yapılamadı: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = backend.uid;
    final tema = Theme.of(context);
    final kesin = kayit.durum == KayitDurumu.kesin;
    final onayladim = kayit.onaylayanlar.contains(uid);
    final itirazEttim = kayit.itirazEdenler.contains(uid);
    final ad = kayit.dersKodu.isEmpty ? '' : dersAdi(havuz, secimler, kayit.dersKodu);
    final turRengi = kayit.tur.renk(tema.brightness);
    final kisisel = kayit.ozel;

    final kart = Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: kesin ? turRengi : tema.colorScheme.outlineVariant,
          width: kesin ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(kayit.tur.ikon, size: 18, color: turRengi),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    [
                      kayit.tur == KayitTuru.kisisel ? 'Kişisel not' : kayit.tur.ad,
                      if (kayit.dersKodu.isNotEmpty) kayit.dersKodu,
                      if (ad.isNotEmpty) ad,
                    ].join(' · '),
                    style: tema.textTheme.labelMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (kisisel)
                  Icon(Icons.lock_outline, size: 16, color: tema.colorScheme.outline)
                else ...[
                  _DurumEtiketi(kayit: kayit),
                  _KayitMenusu(kayit: kayit),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Text(kayit.baslik, style: tema.textTheme.titleMedium),
            if (kayit.aciklama.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(kayit.aciklama),
            ],
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(Icons.schedule, size: 16),
                ),
                const SizedBox(width: 4),
                Expanded(child: Text(kayit.zamanMetni)),
              ],
            ),
            const SizedBox(height: 4),
            if (kisisel)
              Row(
                children: [
                  Expanded(
                    child: Text('Sadece sen görürsün',
                        style: tema.textTheme.labelSmall?.copyWith(color: tema.colorScheme.outline)),
                  ),
                  TextButton(
                    child: const Text('Sil'),
                    onPressed: () => _calistir(context, () => kisiselNotlar.sil(kayit.id)),
                  ),
                ],
              )
            else
            Wrap(
              spacing: 8,
              children: [
                if (onayladim || itirazEttim)
                  TextButton.icon(
                    icon: Icon(onayladim ? Icons.check : Icons.block),
                    label: Text(onayladim ? 'Onayladın · geri al' : 'İtiraz ettin · geri al'),
                    onPressed: () => _calistir(context, () => backend.oyuGeriAl(kayit.id)),
                  )
                else ...[
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.check),
                    label: const Text('Ben de gördüm'),
                    onPressed: () => _calistir(context, () => backend.onayla(kayit.id)),
                  ),
                  TextButton(
                    child: const Text('Böyle bir şey yok'),
                    onPressed: () => _calistir(context, () => backend.itirazEt(kayit.id)),
                  ),
                ],
                if (kayit.silebilir(uid))
                  TextButton(
                    child: const Text('Sil'),
                    onPressed: () => _calistir(context, () => backend.sil(kayit.id)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );

    // Kesinleşmemiş kayıtlar soluk gösterilir: panik yaratmasın.
    // Senin girdiğin/onayladığın kayıt sana soluk görünmez (zaten kendi programında).
    return kesin || onayladim ? kart : Opacity(opacity: 0.75, child: kart);
  }
}

/// Kart menüsü: Bildir ve bu kişinin kayıtlarını gizle (Google Play kullanıcı içeriği şartı).
class _KayitMenusu extends StatelessWidget {
  const _KayitMenusu({required this.kayit});
  final Kayit kayit;

  Future<void> _bildir(BuildContext context) async {
    if (!await dogrulamaIste(context)) return;
    if (!context.mounted) return;
    final neden = await showDialog<String>(
      context: context,
      builder: (_) => const _BildirDialogu(),
    );
    if (neden == null || !context.mounted) return;
    try {
      await backend.bildir(kayit.id, neden);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bildirimin alındı, incelenecek. Teşekkürler.')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gönderilemedi: $e')));
    }
  }

  Future<void> _gizle(BuildContext context) async {
    final emin = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bu kişinin kayıtları gizlensin mi?'),
        content: const Text('Bu kaydı giren kişinin ödev, sınav ve duyuruları artık sana '
            'gösterilmez. Profil sayfasından geri alabilirsin.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Gizle')),
        ],
      ),
    );
    if (emin == true) await engelListesi.ekle(kayit.olusturan);
  }

  @override
  Widget build(BuildContext context) {
    final kendiKaydim = kayit.olusturan == backend.uid;
    return PopupMenuButton<String>(
      tooltip: cevir('Diğer'),
      icon: const Icon(Icons.more_vert, size: 20),
      padding: EdgeInsets.zero,
      onSelected: (secim) => secim == 'bildir' ? _bildir(context) : _gizle(context),
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: 'bildir',
          child: ListTile(leading: Icon(Icons.flag_outlined), title: Text('Bildir')),
        ),
        if (kayit.olusturan.isNotEmpty && !kendiKaydim)
          const PopupMenuItem(
            value: 'gizle',
            child: ListTile(
              leading: Icon(Icons.person_off_outlined),
              title: Text('Bu kişinin kayıtlarını gizle'),
            ),
          ),
      ],
    );
  }
}

class _BildirDialogu extends StatefulWidget {
  const _BildirDialogu();

  @override
  State<_BildirDialogu> createState() => _BildirDialoguState();
}

class _BildirDialoguState extends State<_BildirDialogu> {
  String _neden = kBildirimNedenleri.first;
  final _aciklama = TextEditingController();

  @override
  void dispose() {
    _aciklama.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Kaydı bildir'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RadioGroup<String>(
              groupValue: _neden,
              onChanged: (v) => setState(() => _neden = v ?? _neden),
              child: Column(
                children: [
                  for (final n in kBildirimNedenleri)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: n,
                      title: Text(n),
                    ),
                ],
              ),
            ),
            TextField(
              controller: _aciklama,
              maxLength: 200,
              decoration: InputDecoration(
                labelText: cevir('Açıklama (isteğe bağlı)'),
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        FilledButton(
          onPressed: () {
            final ek = _aciklama.text.trim();
            Navigator.pop(context, ek.isEmpty ? _neden : '$_neden: $ek');
          },
          child: const Text('Gönder'),
        ),
      ],
    );
  }
}

class _DurumEtiketi extends StatelessWidget {
  const _DurumEtiketi({required this.kayit});
  final Kayit kayit;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final kesin = kayit.durum == KayitDurumu.kesin;
    final metin = kesin
        ? 'Kesinleşti · ${kayit.onaylayanlar.length} onay'
        : '${kayit.onaylayanlar.length}/${kayit.esik} onay';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: kesin ? tema.colorScheme.primaryContainer : tema.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        metin,
        style: tema.textTheme.labelSmall?.copyWith(
          color: kesin ? tema.colorScheme.onPrimaryContainer : tema.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

// ----------------------------------------------------------- kayıt ekleme

class KayitEkleSayfasi extends StatefulWidget {
  const KayitEkleSayfasi({
    super.key,
    required this.havuz,
    required this.secimler,
    required this.mevcutKayitlar,
    this.ilkTur = KayitTuru.odev,
  });

  final DersHavuzu havuz;
  final Secimler secimler;
  final List<Kayit> mevcutKayitlar;
  final KayitTuru ilkTur;

  @override
  State<KayitEkleSayfasi> createState() => _KayitEkleSayfasiState();
}

class _KayitEkleSayfasiState extends State<KayitEkleSayfasi> {
  final _baslik = TextEditingController();
  final _aciklama = TextEditingController();
  late KayitTuru _tur = widget.ilkTur;
  String? _dersKodu;
  DateTime? _tarih; // ödev/sınav günü ya da etkinliğin ilk günü
  DateTime? _bitis; // etkinliğin son günü
  TimeOfDay? _saat;
  bool _kaydediliyor = false;
  String? _hata;

  @override
  void dispose() {
    _baslik.dispose();
    _aciklama.dispose();
    super.dispose();
  }

  bool get _duyuru => _tur == KayitTuru.duyuru;
  bool get _kisisel => _tur == KayitTuru.kisisel;

  /// Ödev/sınav/etkinlik: bölümle paylaşılsın mı (onaya düşer) yoksa sadece bende mi kalsın?
  /// Giriş yapmamış kişi için varsayılan "sadece ben".
  late bool _paylas = backend.dogrulandi;

  /// Paylaşım seçimi gösterilecek mi? (kişisel not hep özel, duyuru hep paylaşılır)
  bool get _paylasimSecilebilir => !_kisisel && !_duyuru;

  /// Bu kayıt ortak (onaylı) sisteme mi gidecek?
  bool get _ortakKayit => _duyuru || (_paylasimSecilebilir && _paylas);

  /// Duyuru şablonları: dokununca başlık doldurulur.
  static const _duyuruSablonlari = [
    'Bu haftaki ders iptal',
    'Ders telafisi yapılacak',
    'Derslik değişti',
    'Konu sınavdan çıkarıldı',
    'Sınav tarihi değişti',
    'Ödev teslim tarihi uzatıldı',
  ];

  TimeOfDay get _varsayilanSaat => switch (_tur) {
        KayitTuru.sinav => const TimeOfDay(hour: 13, minute: 30),
        KayitTuru.kisisel => const TimeOfDay(hour: 9, minute: 0),
        _ => const TimeOfDay(hour: 23, minute: 59),
      };

  TimeOfDay get _gecerliSaat => _saat ?? _varsayilanSaat;

  /// Kaydedilecek başlangıç anı.
  DateTime? get _anlik {
    final t = _tarih ?? (_duyuru || _kisisel ? DateTime.now() : null);
    if (t == null) return null;
    if (_tur == KayitTuru.etkinlik || _duyuru) return gunBasi(t);
    return DateTime(t.year, t.month, t.day, _gecerliSaat.hour, _gecerliSaat.minute);
  }

  String _tarihEtiketi(DateTime d) => '${d.day}.${d.month}.${d.year}';

  Future<void> _tarihSec() async {
    final simdi = DateTime.now();
    final secilen = await showDatePicker(
      context: context,
      initialDate: _tarih ?? (_duyuru || _kisisel ? simdi : simdi.add(const Duration(days: 7))),
      firstDate: gunBasi(simdi).subtract(Duration(days: _duyuru ? 7 : 0)),
      lastDate: simdi.add(const Duration(days: 200)),
    );
    if (secilen != null) setState(() => _tarih = secilen);
  }

  Future<void> _aralikSec() async {
    final simdi = DateTime.now();
    final secilen = await showDateRangePicker(
      context: context,
      firstDate: gunBasi(simdi),
      lastDate: simdi.add(const Duration(days: 200)),
      initialDateRange: _tarih != null && _bitis != null
          ? DateTimeRange(start: _tarih!, end: _bitis!)
          : null,
      helpText: cevir('Etkinliğin ilk ve son gününü seç'),
    );
    if (secilen != null) {
      setState(() {
        _tarih = secilen.start;
        _bitis = secilen.end;
      });
    }
  }

  Future<void> _saatSec() async {
    final secilen = await showTimePicker(context: context, initialTime: _gecerliSaat);
    if (secilen != null) setState(() => _saat = secilen);
  }

  /// Aynı derste, aynı türde ve tarihi 2 gün yakınlığında girilmiş kayıtlar.
  List<Kayit> _benzerler(String dersKodu, DateTime tarih) => widget.mevcutKayitlar
      .where((k) =>
          k.dersKodu == dersKodu &&
          k.tur == _tur &&
          k.durum != KayitDurumu.gizli &&
          k.tarih.difference(tarih).inHours.abs() <= 48)
      .toList();

  Future<void> _kaydet() async {
    final baslik = _baslik.text.trim();
    final tarih = _anlik;
    if (_kisisel) {
      if (baslik.isEmpty || tarih == null) {
        setState(() => _hata = 'Başlık ve tarih zorunlu.');
        return;
      }
      await _islem(
        () => kisiselNotlar.ekle(
          dersKodu: _dersKodu ?? '',
          baslik: baslik,
          aciklama: _aciklama.text.trim(),
          tarih: tarih,
        ),
        'Not eklendi. Sadece sen görürsün.',
      );
      return;
    }
    if (_dersKodu == null || baslik.isEmpty || tarih == null) {
      setState(() => _hata = 'Ders, başlık ve tarih zorunlu.');
      return;
    }
    if (_tur == KayitTuru.etkinlik && _bitis == null) {
      setState(() => _hata = 'Etkinliğin son gününü seç.');
      return;
    }
    if (_tur != KayitTuru.etkinlik && !_duyuru && tarih.isBefore(DateTime.now())) {
      setState(() => _hata = 'Tarih geçmişte olamaz.');
      return;
    }

    // "Sadece kendim için": giriş ve onay yok, sadece bu telefonda durur.
    if (!_ortakKayit) {
      await _islem(
        () => kisiselNotlar.ekle(
          tur: _tur,
          dersKodu: _dersKodu!,
          baslik: baslik,
          aciklama: _aciklama.text.trim(),
          tarih: tarih,
          bitis: _tur == KayitTuru.etkinlik ? gunBasi(_bitis!) : null,
        ),
        '${_tur.ad} sadece senin programına eklendi.',
      );
      return;
    }

    // Ortak kayıt: önce öğrenci doğrulaması (girilen bilgiler kaybolmaz).
    if (!await dogrulamaIste(context)) {
      if (mounted) setState(() => _hata = 'Kaydetmek için öğrenci doğrulaması gerekiyor.');
      return;
    }
    if (!mounted) return;

    // Aynı kayıt zaten girilmişse yenisini açmak yerine onaylamayı öner.
    final benzerler = _benzerler(_dersKodu!, tarih);
    if (benzerler.isNotEmpty) {
      final secim = await showDialog<Object>(
        context: context,
        builder: (context) => _BenzerKayitDialogu(benzerler: benzerler),
      );
      if (secim == null || !mounted) return; // vazgeçti
      if (secim is Kayit) {
        await _islem(() => backend.onayla(secim.id), 'Onayladın.');
        return;
      }
      // secim == 'yeni' ise devam edip yeni kayıt oluştur
    }

    await _islem(
      () => backend.ekle(
        tur: _tur,
        dersKodu: _dersKodu!,
        baslik: baslik,
        aciklama: _aciklama.text.trim(),
        tarih: tarih,
        bitis: _tur == KayitTuru.etkinlik ? gunBasi(_bitis!) : null,
      ),
      backend.demoModu
          ? 'Demo: birkaç saniye içinde iki sanal sınıf arkadaşın onaylayacak.'
          : 'Eklendi. Dersi alan arkadaşların onaylayınca kesinleşecek.',
    );
  }

  Future<void> _islem(Future<void> Function() islem, String basariMesaji) async {
    setState(() {
      _kaydediliyor = true;
      _hata = null;
    });
    try {
      await islem();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(basariMesaji)));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _hata = 'Kaydedilemedi: $e');
    } finally {
      if (mounted) setState(() => _kaydediliyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final dersler = widget.secimler.dersKodlari;

    final baslikIpucu = switch (_tur) {
      KayitTuru.odev => 'ör. Homework 3: FIR filtre tasarımı',
      KayitTuru.sinav => 'ör. Vize, Final, Quiz 2',
      KayitTuru.etkinlik => 'ör. Dönem sonu sunumları',
      KayitTuru.duyuru => 'ör. Bu haftaki ders iptal',
      KayitTuru.kisisel => 'ör. Kütüphaneye kitap iadesi',
    };
    final aciklamaIpucu = switch (_tur) {
      KayitTuru.odev => 'ör. Teams > Ödevler, rapor + MATLAB kodu',
      KayitTuru.sinav => 'ör. Yer: Derslik 1, konular 1-5. hafta',
      KayitTuru.etkinlik => 'ör. Herkes bu günlerden birinde sunum yapacak',
      KayitTuru.duyuru => 'ör. Hoca Fourier dönüşümü konusunu vizeden çıkardı',
      KayitTuru.kisisel => 'ör. Ofis saatinde soruları sor',
    };

    return Scaffold(
      appBar: AppBar(title: Text('${_tur.ad} ekle')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Doğrulanmamış kişiye ortak kayıt eklerken neden giriş istendiğini anlat.
          ListenableBuilder(
            listenable: backend.oturumDegisti,
            builder: (context, _) => !_ortakKayit
                ? const SizedBox.shrink()
                : backend.dogrulandi
                    ? Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          children: [
                            Icon(Icons.verified_user_outlined,
                                size: 18, color: tema.colorScheme.primary),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text('Doğrulanmış öğrenci: ${backend.eposta}',
                                  style: tema.textTheme.bodySmall),
                            ),
                          ],
                        ),
                      )
                    : const Padding(
                        padding: EdgeInsets.only(bottom: 16),
                        child: DogrulamaAciklamasi(dugme: true),
                      ),
          ),
          if (!_duyuru) ...[
            SegmentedButton<KayitTuru>(
              segments: [
                for (final t in kOdevSinavTurleri) ButtonSegment(value: t, label: Text(t.ad)),
              ],
              selected: {_tur},
              onSelectionChanged: (s) => setState(() {
                _tur = s.first;
                _saat = null;
                if (_tur != KayitTuru.etkinlik) _bitis = null;
              }),
            ),
            const SizedBox(height: 12),
            if (_paylasimSecilebilir) ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                      value: false, icon: Icon(Icons.lock_outline), label: Text('Sadece ben')),
                  ButtonSegment(
                      value: true, icon: Icon(Icons.groups_outlined), label: Text('Bölümle paylaş')),
                ],
                selected: {_paylas},
                onSelectionChanged: (s) => setState(() => _paylas = s.first),
              ),
              const SizedBox(height: 6),
              Text(
                _paylas
                    ? 'Senin programına hemen eklenir; dersi alan arkadaşlarına onay için sorulur. '
                        'Kimin eklediği gösterilmez.'
                    : 'Sadece bu telefonda durur. Giriş ve onay gerekmez, kimse görmez.',
                style: tema.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 20),
          ],
          Text(_kisisel ? 'Ders (isteğe bağlı)' : 'Ders', style: tema.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final kod in dersler)
                ChoiceChip(
                  label: Text(kod),
                  tooltip: dersAdi(widget.havuz, widget.secimler, kod),
                  selected: _dersKodu == kod,
                  onSelected: (s) => setState(() => _dersKodu = s ? kod : null),
                ),
            ],
          ),
          const SizedBox(height: 20),
          if (_duyuru) ...[
            Text('Hazır başlıklar', style: tema.textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final sablon in _duyuruSablonlari)
                  ActionChip(
                    label: Text(sablon),
                    onPressed: () => setState(() => _baslik.text = sablon),
                  ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _baslik,
            maxLength: 80,
            decoration: InputDecoration(
              labelText: cevir('Başlık'),
              hintText: cevir(baslikIpucu),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _aciklama,
            maxLength: 300,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: cevir('Açıklama (isteğe bağlı)'),
              hintText: cevir(aciklamaIpucu),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            switch (_tur) {
              KayitTuru.odev => 'Teslim',
              KayitTuru.sinav => 'Sınav zamanı',
              KayitTuru.etkinlik => 'Tarih aralığı',
              KayitTuru.duyuru => 'Duyurunun ilgili olduğu gün',
              KayitTuru.kisisel => 'Tarih ve saat',
            },
            style: tema.textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          if (_tur == KayitTuru.etkinlik)
            OutlinedButton.icon(
              icon: const Icon(Icons.date_range_outlined),
              label: Text(_tarih == null || _bitis == null
                  ? 'İlk ve son günü seç'
                  : '${_tarihEtiketi(_tarih!)} – ${_tarihEtiketi(_bitis!)} '
                      '(${gunBasi(_bitis!).difference(gunBasi(_tarih!)).inDays + 1} gün)'),
              onPressed: _aralikSec,
            )
          else if (_duyuru)
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(_tarih == null ? 'Bugün (değiştirmek için dokun)' : _tarihEtiketi(_tarih!)),
              onPressed: _tarihSec,
            )
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text(_tarih == null
                        ? (_kisisel ? 'Bugün' : 'Tarih seç')
                        : _tarihEtiketi(_tarih!)),
                    onPressed: _tarihSec,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.schedule),
                    label: Text(_gecerliSaat.format(context)),
                    onPressed: _saatSec,
                  ),
                ),
              ],
            ),
          if (_hata != null) ...[
            const SizedBox(height: 12),
            Text(_hata!, style: TextStyle(color: tema.colorScheme.error)),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _kaydediliyor ? null : _kaydet,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Kaydet'),
            ),
          ),
          const SizedBox(height: 8),
          if (_kisisel)
            Text('Kişisel notlar sadece bu cihazda saklanır, kimse görmez ve onay gerektirmez.',
                style: tema.textTheme.bodySmall)
          else
          Text(
            'Lütfen sadece gerçekten duyurulmuş şeyleri gir. '
            'Kayıt, dersi alan kişi sayısına göre 2-5 farklı öğrenci onaylayana kadar "onay bekliyor" olarak görünür.',
            style: tema.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _BenzerKayitDialogu extends StatelessWidget {
  const _BenzerKayitDialogu({required this.benzerler});
  final List<Kayit> benzerler;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Bu zaten girilmiş olabilir'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Aşağıdakilerden biriyse yeni kayıt açmak yerine onu onayla:'),
            const SizedBox(height: 12),
            for (final k in benzerler)
              Card(
                child: ListTile(
                  title: Text(k.baslik),
                  subtitle: Text('${k.zamanMetni}\n${k.onaylayanlar.length} onay'),
                  isThreeLine: true,
                  trailing: TextButton(
                    onPressed: () => Navigator.pop(context, k),
                    child: const Text('Bu'),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        TextButton(
          onPressed: () => Navigator.pop(context, 'yeni'),
          child: const Text('Hayır, farklı bir şey'),
        ),
      ],
    );
  }
}
