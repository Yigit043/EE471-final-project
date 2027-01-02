import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import 'calisma_kocu.dart';
import 'canli_ses.dart';
import 'ceviri.dart';
import 'data.dart';
import 'koc_deposu.dart';
import 'koc_istek.dart';

/// Koçla gerçek zamanlı sesli konuşma. Gemini Live dinler ve konuşur; plan gerekince
/// 'plani_guncelle' aracıyla yazılı koç çağrılır ve yeni plan bu ekranda belirir.
class SesliKocSayfasi extends StatefulWidget {
  const SesliKocSayfasi({super.key, required this.havuz, required this.secimler});

  final DersHavuzu havuz;
  final Secimler secimler;

  @override
  State<SesliKocSayfasi> createState() => _SesliKocSayfasiState();
}

class _SesliKocSayfasiState extends State<SesliKocSayfasi> {
  final _seviye = ValueNotifier<double>(0);
  final _kaydirma = ScrollController();
  final List<({bool ben, String metin})> _yazilar = [];
  bool _satirAcik = false; // son satıra eklemeye devam mı
  bool _ogrenciAcik = false; // bu turda öğrencinin satırı var mı
  String _gecici = '';
  int _okunan = 0; // kaçıncı satıra kadar not alındı
  String? _hafiza;
  bool _kapaniyor = false;
  String _durum = 'baglaniyor'; // baglaniyor | dinliyor | konusuyor | bitti
  bool _planliyor = false;
  bool _sessiz = false;
  bool _baskaModel = false;
  int _sira = 0;
  String? _hata;
  Map<String, dynamic>? _planMesaji; // bu görüşmede değişen planın kontrol bilgisi

  @override
  void initState() {
    super.initState();
    _baslat(0);
  }

  @override
  void dispose() {
    _kapaniyor = true;
    canliSesBitir();
    unawaited(_hafizayaYaz()); // geri tuşuyla çıkılsa da notlar kaydedilir
    _seviye.dispose();
    _kaydirma.dispose();
    super.dispose();
  }

  Future<void> _baslat(int sira) async {
    setState(() {
      _sira = sira;
      _durum = 'baglaniyor';
      _hata = null;
      _hafiza = null;
      _sessiz = false;
      _satirAcik = _ogrenciAcik = false;
      _gecici = '';
    });
    if (!canliSesVar) {
      setState(() {
        _durum = 'bitti';
        _hata = 'Sesli görüşme şimdilik sadece tarayıcıda çalışıyor.';
      });
      return;
    }
    try {
      await kocDeposu.yukle();
      final govde = await kocVerisi(widget.havuz, widget.secimler);
      final oturum = await kocPost('/api/canli', {...govde, 'sira': sira});
      if (!mounted) return;
      _baskaModel = oturum['baska_model'] == true;
      canliSesBaslat(jsonEncode(oturum), _olay);
    } on KocHatasi catch (e) {
      if (mounted) {
        setState(() {
          _durum = 'bitti';
          _hata = e.mesaj;
        });
      }
    }
  }

  void _olay(String tur, String json) {
    if (!mounted || _kapaniyor) return;
    final v = jsonDecode(json) as Map<String, dynamic>;
    switch (tur) {
      case 'seviye':
        _seviye.value = (v['s'] as num).toDouble();
      case 'durum':
        setState(() => _durum = v['d'] as String);
      case 'yazi':
        v['gecici'] == true ? _geciciYaz(v['metin'] as String) : _yaz(v['kim'] == 'user', v['metin'] as String);
      case 'tur' || 'sustu':
        _satirAcik = _ogrenciAcik = false;
      case 'arac':
        unawaited(_arac(v));
      case 'bitti':
        _bitti(v);
    }
  }

  /// Öğrenci konuşurken anlık yazı; kesin yazı gelince yerini ona bırakır.
  void _geciciYaz(String metin) {
    setState(() => _gecici = metin);
    _asagiKaydir();
  }

  void _yaz(bool ben, String metin) {
    setState(() {
      if (ben) _gecici = '';
      final son = _yazilar.length - 1;
      if (_satirAcik && son >= 0 && _yazilar[son].ben == ben) {
        _yazilar[son] = (ben: ben, metin: _yazilar[son].metin + metin);
      } else if (ben && _satirAcik && son >= 0) {
        // Öğrencinin yazısı bazen koç konuşmaya başladıktan sonra gelir: koçun cevabının üstüne yaz.
        if (_ogrenciAcik && son > 0 && _yazilar[son - 1].ben) {
          _yazilar[son - 1] = (ben: true, metin: _yazilar[son - 1].metin + metin);
        } else {
          _yazilar.insert(son, (ben: true, metin: metin.trimLeft()));
        }
      } else {
        _yazilar.add((ben: ben, metin: metin.trimLeft()));
      }
      if (ben) _ogrenciAcik = true;
      _satirAcik = true;
    });
    _asagiKaydir();
  }

  /// Görüşme bitince konuşmayı okutur: takma adlar, program ve alışkanlıklar cihaza yazılır.
  /// Görüşme sırasında yapılmaz, sesli koçun dikkati konuşmada kalsın.
  Future<void> _hafizayaYaz() async {
    final yeni = _yazilar.sublist(_okunan);
    _okunan = _yazilar.length;
    if (!yeni.any((y) => y.ben)) return;
    if (!_kapaniyor && mounted) setState(() => _hafiza = 'Konuştuklarımızı not alıyorum…');
    String sonuc;
    try {
      final j = await kocPost('/api/koc-hafiza', {
        'dersler': [
          for (final kod in widget.secimler.dersKodlari)
            {'kod': kod, 'ad': dersAdi(widget.havuz, widget.secimler, kod)},
        ],
        'konusma': [for (final y in yeni) {'rol': y.ben ? 'user' : 'model', 'metin': y.metin}],
        'takma_adlar': kocDeposu.takmaAdlar,
        'tercihler': kocDeposu.tercihler,
        'dil': dilAyari.ingilizce ? 'en' : 'tr',
      });
      final adet = kocDeposu.hafizayaEkle(j);
      await kocDeposu.kaydet();
      sonuc = adet == 0 ? 'Yeni not yok.' : 'Not aldım. "Koçun senden öğrendikleri" bölümünde görebilirsin.';
    } on KocHatasi {
      sonuc = 'Konuşma not alınamadı.';
    }
    if (!_kapaniyor && mounted) setState(() => _hafiza = sonuc);
  }

  /// Live model planın değişmesini istedi: yazılı koç hazırlar, sonuç sese geri verilir.
  Future<void> _arac(Map<String, dynamic> v) async {
    final id = '${v['id']}', ad = '${v['ad']}';
    final girdi = v['girdi'] as Map? ?? const {};
    final mesaj = '${girdi['mesaj'] ?? ''}'.trim();
    if (ad != 'plani_guncelle' || mesaj.isEmpty) {
      canliSesAracCevabi(id, ad, jsonEncode({'hata': 'Bilinmeyen istek.'}));
      return;
    }
    setState(() => _planliyor = true);
    kocDeposu.sohbet.add({'rol': 'user', 'metin': mesaj});
    Map<String, dynamic> sonuc;
    try {
      final j = await kocaSor(mesaj, widget.havuz, widget.secimler);
      final gunler = KocDeposu.liste(j['gunler']);
      sonuc = {
        'cevap': j['cevap'],
        'uyarilar': j['uyarilar'],
        'plan_degisti': gunler.isNotEmpty,
        'plan': [
          for (final g in gunler)
            '${g['gun']} ${g['tarih']}: ${[for (final c in KocDeposu.liste(g['calismalar'])) '${c['ders']} ${c['ne']}'].join('; ')}',
        ],
      };
      if (mounted && gunler.isNotEmpty) setState(() => _planMesaji = kocDeposu.sohbet.last);
    } on KocHatasi catch (e) {
      await kocDeposu.kaydet();
      sonuc = {'hata': e.mesaj};
    }
    if (!mounted) return;
    setState(() => _planliyor = false);
    canliSesAracCevabi(id, ad, jsonEncode(sonuc));
    _asagiKaydir();
  }

  void _bitti(Map<String, dynamic> v) {
    final neden = '${v['neden']}';
    debugPrint('Sesli koç bitti (${_sira + 1}. model): $neden');
    if (v['kuruldu'] != true && _baskaModel) {
      unawaited(_baslat(_sira + 1)); // bu model bağlanmadı, sıradakini dene
      return;
    }
    _seviye.value = 0;
    unawaited(_hafizayaYaz());
    setState(() {
      _durum = 'bitti';
      _hata = switch (neden) {
        'kullanici' || '' => null,
        'mikrofon' => 'Mikrofon kullanılamıyor. İzin verdiğinden emin ol.',
        _ => v['kuruldu'] == true ? 'Görüşme sona erdi. Devam etmek için yeniden başlat.' : 'Sesli görüşme başlatılamadı.',
      };
    });
  }

  void _asagiKaydir() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_kaydirma.hasClients) {
          _kaydirma.animateTo(_kaydirma.position.maxScrollExtent,
              duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      });

  // ------------------------------------------------------------ arayüz

  String get _durumYazisi => _planliyor
      ? 'Planına bakıyorum…'
      : switch (_durum) {
          'baglaniyor' => 'Bağlanıyor…',
          'konusuyor' => 'Koç konuşuyor',
          'bitti' => 'Görüşme bitti',
          _ => _sessiz ? 'Mikrofon kapalı' : 'Seni dinliyorum',
        };

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final acik = _durum == 'dinliyor' || _durum == 'konusuyor';
    return Scaffold(
      appBar: AppBar(title: const Text('Koçla konuş')),
      body: LayoutBuilder(builder: (context, c) {
        final genis = c.maxWidth >= 900; // geniş ekranda konuşma solda, plan sağda
        final plan = _planMesaji == null ? null : _planBolumu(tema);
        final konusma = _konusmaBolumu(tema);
        return Column(children: [
            const SizedBox(height: 8),
            // Plan çıkınca küre küçülür, yer yazılara kalır.
            _Kure(seviye: _seviye, durum: _durum, planliyor: _planliyor, boy: plan == null ? 1 : 0.6),
            Text(_durumYazisi, style: tema.textTheme.titleMedium),
            if (_hata != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Text(_hata!, textAlign: TextAlign.center, style: TextStyle(color: tema.colorScheme.error)),
              ),
            if (_hafiza != null) Text(_hafiza!, textAlign: TextAlign.center, style: tema.textTheme.bodySmall),
            const SizedBox(height: 8),
            Expanded(
              child: plan == null
                  ? Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680), child: konusma))
                  : genis
                      ? Row(children: [Expanded(child: konusma), const VerticalDivider(width: 1), Expanded(child: plan)])
                      : Column(children: [
                          Expanded(child: konusma),
                          const Divider(height: 1),
                          Expanded(child: plan),
                        ]),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (acik) ...[
                    IconButton.filledTonal(
                      iconSize: 28,
                      tooltip: cevir(_sessiz ? 'Mikrofonu aç' : 'Mikrofonu kapat'),
                      onPressed: () {
                        setState(() => _sessiz = !_sessiz);
                        canliSesSessiz(_sessiz);
                      },
                      icon: Icon(_sessiz ? Icons.mic_off : Icons.mic),
                    ),
                    const SizedBox(width: 24),
                    IconButton.filled(
                      iconSize: 28,
                      tooltip: cevir('Görüşmeyi bitir'),
                      style: IconButton.styleFrom(
                          backgroundColor: tema.colorScheme.error, foregroundColor: tema.colorScheme.onError),
                      onPressed: canliSesBitir,
                      icon: const Icon(Icons.call_end),
                    ),
                  ] else if (_durum == 'bitti')
                    FilledButton.icon(
                      onPressed: () => _baslat(0),
                      icon: const Icon(Icons.call),
                      label: const Text('Yeniden başlat'),
                    ),
                ]),
              ),
            ),
          ]);
      }),
    );
  }

  Widget _konusmaBolumu(ThemeData tema) {
    final satirlar = [..._yazilar, if (_gecici.isNotEmpty) (ben: true, metin: _gecici)];
    return ListView(
      controller: _kaydirma,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      children: [
        for (final y in satirlar)
          Align(
            alignment: y.ben ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 520),
              margin: const EdgeInsets.symmetric(vertical: 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: y.ben ? tema.colorScheme.primaryContainer : tema.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(y.ben ? 'Sen' : 'Koç',
                    style: tema.textTheme.labelSmall?.copyWith(color: tema.colorScheme.primary)),
                m.Text(y.metin, style: tema.textTheme.titleMedium),
              ]),
            ),
          ),
      ],
    );
  }

  Widget _planBolumu(ThemeData tema) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        children: [
          Text('Yeni planın', style: tema.textTheme.titleMedium),
          KontrolKarti(mesaj: _planMesaji!),
          for (final g in kocDeposu.gunler) KocGunKarti(gun: g),
        ],
      );
}

/// Sesle birlikte büyüyüp küçülen daire.
class _Kure extends StatelessWidget {
  const _Kure({required this.seviye, required this.durum, required this.planliyor, this.boy = 1});

  final ValueNotifier<double> seviye;
  final String durum;
  final bool planliyor;
  final double boy;

  @override
  Widget build(BuildContext context) {
    final renkler = Theme.of(context).colorScheme;
    final renk = switch (durum) {
      'konusuyor' => renkler.primary,
      'dinliyor' => renkler.tertiary,
      _ => renkler.outline,
    };
    return SizedBox(
      width: 168 * boy,
      height: 168 * boy,
      child: Stack(alignment: Alignment.center, children: [
        ValueListenableBuilder<double>(
          valueListenable: seviye,
          builder: (context, s, _) => AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: (104 + 60 * s) * boy,
            height: (104 + 60 * s) * boy,
            decoration: BoxDecoration(shape: BoxShape.circle, color: renk.withValues(alpha: 0.25)),
          ),
        ),
        Container(
          width: 96 * boy,
          height: 96 * boy,
          decoration: BoxDecoration(shape: BoxShape.circle, color: renk),
          child: Icon(durum == 'konusuyor' ? Icons.graphic_eq : Icons.mic, size: 40 * boy, color: renkler.surface),
        ),
        if (planliyor || durum == 'baglaniyor')
          SizedBox(
              width: 116 * boy, height: 116 * boy, child: const CircularProgressIndicator(strokeWidth: 3)),
      ]),
    );
  }
}
