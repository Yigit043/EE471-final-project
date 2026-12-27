import 'package:flutter/material.dart' hide Text;

import 'ceviri.dart';
import 'data.dart';
import 'mufredat.dart';

String basHarfler(String adSoyad) {
  final parcalar = adSoyad.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parcalar.isEmpty) return '';
  final ilk = parcalar.first[0];
  final son = parcalar.length > 1 ? parcalar.last[0] : '';
  return (ilk + son).toUpperCase();
}

/// AppBar'daki profil simgesi: ad girilmişse baş harfler.
class ProfilSimgesi extends StatelessWidget {
  const ProfilSimgesi({super.key});

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return ListenableBuilder(
      listenable: profil,
      builder: (context, _) {
        final harfler = basHarfler(profil.adSoyad);
        if (harfler.isEmpty) return const Icon(Icons.account_circle_outlined);
        return CircleAvatar(
          radius: 15,
          backgroundColor: tema.colorScheme.primary,
          child: Text(harfler,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: tema.colorScheme.onPrimary)),
        );
      },
    );
  }
}

/// Profil sayfasının üstündeki kart: kişisel bilgiler + (EHM ise) mezuniyet barı.
class ProfilKarti extends StatelessWidget {
  const ProfilKarti({super.key});

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([profil, bolumAyari]),
      builder: (context, _) {
        final harfler = basHarfler(profil.adSoyad);
        final giris = profil.girisYili;
        final ehm = bolumAyari.secili?.id == 'ehm';
        return Column(
          children: [
            Card(
              margin: const EdgeInsets.fromLTRB(12, 12, 12, 6),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 28,
                          backgroundColor: tema.colorScheme.primaryContainer,
                          child: harfler.isEmpty
                              ? Icon(Icons.person, color: tema.colorScheme.onPrimaryContainer)
                              : Text(harfler,
                                  style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                      color: tema.colorScheme.onPrimaryContainer)),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(profil.adSoyad.isEmpty ? 'Adını ekle' : profil.adSoyad,
                                  style: tema.textTheme.titleMedium),
                              Text(profil.numara.isEmpty ? 'Öğrenci no girilmedi' : profil.numara),
                              if (bolumAyari.secili != null)
                                Row(
                                  children: [
                                    Icon(bolumAyari.secili!.ikon,
                                        size: 14, color: tema.colorScheme.primary),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(bolumAyari.secili!.ad,
                                          style: tema.textTheme.bodySmall),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: cevir('Düzenle'),
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => const ProfilDuzenleSayfasi())),
                        ),
                      ],
                    ),
                    if (giris != null) ...[
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          _bilgi(tema, 'Giriş yılı', '$giris'),
                          _bilgi(tema, 'Tahmini mezuniyet', '${profil.mezuniyetYili}'),
                          _bilgi(
                              tema,
                              'Sınıf',
                              bolumAyari.hazirlikta
                                  ? 'Hazırlık ${bolumAyari.hazirlikSinifi}'
                                  : profil.sinif == null
                                      ? '–'
                                      : sinifMetni(profil.sinif!)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (ehm) const _MezuniyetOzeti(),
          ],
        );
      },
    );
  }

  Widget _bilgi(ThemeData tema, String baslik, String deger) => Expanded(
        child: Column(
          children: [
            Text(baslik, style: tema.textTheme.labelSmall, textAlign: TextAlign.center),
            const SizedBox(height: 2),
            Text(deger,
                style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          ],
        ),
      );
}

class _MezuniyetOzeti extends StatelessWidget {
  const _MezuniyetOzeti();

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final durum = MezuniyetDurumu(profil);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const MezuniyetSayfasi())),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.school_outlined, color: tema.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Mezuniyet ilerlemesi', style: tema.textTheme.titleMedium)),
                  Text('%${durum.yuzde.toStringAsFixed(0)}',
                      style: tema.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold, color: tema.colorScheme.primary)),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(value: durum.akts.oran, minHeight: 12),
              ),
              const SizedBox(height: 8),
              Text(
                'Kredi ${durum.kredi.tamam}/${durum.kredi.gerekli} · '
                'Zorunlu ${durum.zorunlu.tamam}/${durum.zorunlu.gerekli} · '
                'Seçmeli ${durum.secmeliToplam.tamam}/${durum.secmeliToplam.gerekli} · '
                'Staj ${durum.staj.tamam}/${durum.staj.gerekli}'
                '${durum.stajDevam > 0 ? ' (${durum.stajDevam} devam ediyor)' : ''}',
                style: tema.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text('Verdiğin dersleri işaretlemek için dokun',
                  style: tema.textTheme.labelSmall?.copyWith(color: tema.colorScheme.primary)),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ düzenleme

class ProfilDuzenleSayfasi extends StatefulWidget {
  const ProfilDuzenleSayfasi({super.key});

  @override
  State<ProfilDuzenleSayfasi> createState() => _ProfilDuzenleSayfasiState();
}

class _ProfilDuzenleSayfasiState extends State<ProfilDuzenleSayfasi> {
  late final _ad = TextEditingController(text: profil.adSoyad);
  late final _numara = TextEditingController(text: profil.numara);
  late bool _hazirlik = profil.hazirlik;
  late bool _yabanci = profil.yabanci;
  late bool _duzenli = profil.duzenli;
  late int? _elleSinif = profil.elleSinif ?? profil.otomatikSinif?.clamp(0, 4);

  @override
  void dispose() {
    _ad.dispose();
    _numara.dispose();
    super.dispose();
  }

  Future<void> _kaydet() async {
    final bolum = bolumAyari.secili;
    final numara = _numara.text.trim();
    if (bolum != null && numaraBolumleCelisiyor(numara, bolum)) {
      final kod = numaraBolumKodu(numara)!;
      final numaraninBolumu = numaradanBolum(numara);
      final devam = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.warning_amber),
          title: const Text('Numaran bölüm kodunla uyuşmuyor'),
          content: Text(
            'Numarandaki bölüm kodu $kod'
            '${numaraninBolumu == null ? '' : ' (${numaraninBolumu.ad})'}, '
            'seçtiğin bölüm ise ${bolum.ad}'
            '${bolum.numaraKodu == null ? '' : ' (${bolum.numaraKodu})'}. Emin misin?',
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Numarayı düzelt')),
            FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Eminim, kaydet')),
          ],
        ),
      );
      if (devam != true || !mounted) return;
    }
    profil
      ..adSoyad = _ad.text.trim()
      ..numara = _numara.text.trim()
      ..hazirlik = _hazirlik
      ..yabanci = _yabanci
      ..duzenli = _duzenli
      ..elleSinif = _duzenli ? null : _elleSinif;
    await profil.kaydet();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    // Numaradan anlık hesap (kaydetmeden önce göstermek için geçici profil).
    final onizleme = Profil()
      ..numara = _numara.text
      ..hazirlik = _hazirlik
      ..duzenli = _duzenli
      ..elleSinif = _elleSinif;
    final otomatik = onizleme.otomatikSinif;
    final giris = onizleme.girisYili;
    final numaraMetni = _numara.text.trim();
    final bolum = bolumAyari.secili;
    final kod = numaraBolumKodu(numaraMetni);
    final numaraninBolumu = numaradanBolum(numaraMetni);
    final celiski = bolum != null && numaraBolumleCelisiyor(numaraMetni, bolum);
    final yardim = <String>[
      if (numaraMetni.isEmpty)
        '9 hane: ilk 3 giriş yılı, sonraki 3 bölüm kodu, son 3 bölüme giriş sıran.'
      else if (kod == null)
        'Öğrenci numarası 9 haneli olmalı (şu an ${numaraMetni.length}).',
      if (giris != null)
        'Giriş yılı $giris · tahmini mezuniyet ${onizleme.mezuniyetYili}',
      if (kod != null)
        'Bölüm kodu $kod${numaraninBolumu == null ? '' : ' → ${numaraninBolumu.ad}'}',
      if (celiski) 'Seçtiğin bölüm (${bolum.kisa}) ile uyuşmuyor!',
    ].join('\n');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profili düzenle'),
        actions: [TextButton(onPressed: _kaydet, child: const Text('Kaydet'))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _ad,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: cevir('Ad soyad (isteğe bağlı)'),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _numara,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: cevir('Öğrenci numarası'),
              hintText: cevir('ör. 300206012'),
              border: const OutlineInputBorder(),
              helperText: cevir(yardim),
              helperMaxLines: 4,
              helperStyle: celiski ? TextStyle(color: tema.colorScheme.error) : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('İngilizce hazırlık okudum'),
            subtitle: const Text('Mezuniyet yılına 1 yıl eklenir.'),
            value: _hazirlik,
            onChanged: (v) => setState(() => _hazirlik = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Düzenli öğrenciyim'),
            subtitle: Text(_duzenli
                ? (otomatik == null
                    ? 'Sınıf tekrarı ya da uzatma yok. Sınıfın numarandan hesaplanır.'
                    : 'Numarana göre: ${sinifMetni(otomatik)}. '
                        'Sınıf tekrarı ya da uzatma varsa kapat, sınıfını kendin seç.')
                : 'Sınıfını aşağıdan kendin seç.'),
            value: _duzenli,
            onChanged: (v) => setState(() => _duzenli = v),
          ),
          if (!_duzenli)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (var s = 0; s <= 4; s++)
                    ChoiceChip(
                      label: Text(sinifMetni(s)),
                      selected: _elleSinif == s,
                      onSelected: (_) => setState(() => _elleSinif = s),
                    ),
                ],
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Yabancı uyrukluyum'),
            subtitle: const Text('Türk dili ve tarih yerine yabancı öğrenci dersleri sayılır.'),
            value: _yabanci,
            onChanged: (v) => setState(() => _yabanci = v),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(Icons.lock_outline, size: 18, color: tema.colorScheme.outline),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    'Bu bilgiler kimseyle paylaşılmaz. Okul e-postanla giriş yaptıysan '
                    'telefon değiştirince kaybolmasın diye hesabına yedeklenir.',
                    style: tema.textTheme.bodySmall),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------- mezuniyet sayfası

class MezuniyetSayfasi extends StatelessWidget {
  const MezuniyetSayfasi({super.key});

  Future<void> _secmeliEkle(BuildContext context, EgitimPlani plan, String tur) async {
    final sonuc = await showDialog<VerilenSecmeli>(
      context: context,
      builder: (_) => _SecmeliDialogu(tur: tur, liste: plan.secmeliListesi[tur] ?? const []),
    );
    if (sonuc == null) return;
    profil.secmeliler.add(sonuc);
    await profil.kaydet();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Mezuniyet ilerlemesi')),
      body: ListenableBuilder(
        listenable: profil,
        builder: (context, _) {
          final durum = MezuniyetDurumu(profil);
          final plan = profil.plan;
          final zorunlular = profil.zorunlular;
          final yariyillar = zorunlular.map((d) => d.yariyil).toSet().toList()..sort();

          Widget satir(String ad, Ilerleme i, {String? alt}) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(ad)),
                        Text('${i.tamam}/${i.gerekli}${alt ?? ''}',
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(value: i.oran, minHeight: 6),
                    ),
                  ],
                ),
              );

          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text('Genel ilerleme', style: tema.textTheme.titleMedium),
                          ),
                          Text('%${durum.yuzde.toStringAsFixed(1)}',
                              style: tema.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold, color: tema.colorScheme.primary)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(value: durum.akts.oran, minHeight: 16),
                      ),
                      const SizedBox(height: 4),
                      Text('${durum.akts.tamam} / ${durum.akts.gerekli} AKTS',
                          style: tema.textTheme.bodySmall),
                      const SizedBox(height: 12),
                      satir('Zorunlu dersler', durum.zorunlu),
                      for (final e in durum.secmeli.entries) satir(secmeliAdi(e.key), e.value),
                      satir('Stajlar', durum.staj),
                      satir('Kredi', durum.kredi),
                      const SizedBox(height: 8),
                      Text(
                        'Yüzde AKTS\'ye göre hesaplanır; böylece kredisiz ama zorunlu olan staj, '
                        'Türk dili, tarih ve kariyer dersleri de sayılır.',
                        style: tema.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: plan.id,
                decoration: InputDecoration(
                  labelText: cevir('Eğitim planı'),
                  border: OutlineInputBorder(),
                  helperText: cevir('Giriş yılına göre otomatik seçilir; farklıysa değiştir.'),
                ),
                items: [
                  for (final p in bolumPlanlari(bolumAyari.secili?.id))
                    DropdownMenuItem(value: p.id, child: Text(p.ad)),
                ],
                onChanged: (v) {
                  profil.planId = v;
                  profil.kaydet();
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 20, 4, 4),
                child: Text('Zorunlu dersler', style: tema.textTheme.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text('Başarıyla verdiğin dersleri işaretle.', style: tema.textTheme.bodySmall),
              ),
              for (final y in yariyillar)
                Card(
                  child: ExpansionTile(
                    title: Text('$y. yarıyıl'),
                    subtitle: Text(() {
                      final liste = zorunlular.where((d) => d.yariyil == y).toList();
                      final tamam =
                          liste.where((d) => profil.verilenZorunlular.contains(d.kod)).length;
                      return '$tamam / ${liste.length} ders';
                    }()),
                    children: [
                      for (final d in zorunlular.where((d) => d.yariyil == y))
                        if (d.staj())
                          _StajSatiri(ders: d)
                        else
                        CheckboxListTile(
                          dense: true,
                          value: profil.verilenZorunlular.contains(d.kod),
                          onChanged: (v) => profil.zorunluIsaretle(d.kod, v ?? false),
                          title: Text('${d.kod} · ${d.ad}'),
                          subtitle: Text(d.kredi == 0
                              ? 'Kredisiz · ${d.akts} AKTS'
                              : '${d.kredi} kredi · ${d.akts} AKTS'),
                        ),
                      TextButton(
                        onPressed: () async {
                          for (final d in zorunlular.where((d) => d.yariyil == y)) {
                            profil.verilenZorunlular.add(d.kod);
                          }
                          await profil.kaydet();
                        },
                        child: const Text('Bu yarıyılın hepsini işaretle'),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
                child: Text('Seçmeli dersler', style: tema.textTheme.titleLarge),
              ),
              for (final tur in plan.secmeliTurleri) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                  child: Text(
                    '${cevir(secmeliAdi(tur))} (${profil.secmeliler.where((s) => s.tur == tur).length}/'
                    '${plan.yuvaSayisi(tur)})',
                    style: tema.textTheme.titleSmall,
                  ),
                ),
                for (final s in profil.secmeliler.where((s) => s.tur == tur))
                  Card(
                    child: ListTile(
                      dense: true,
                      title: Text('${s.kod} · ${s.ad}'),
                      trailing: IconButton(
                        tooltip: cevir('Kaldır'),
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () {
                          profil.secmeliler.remove(s);
                          profil.kaydet();
                        },
                      ),
                    ),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Ekle'),
                    onPressed: () => _secmeliEkle(context, plan, tur),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                plan.tasma.isNotEmpty
                    ? 'Fazla Elektrik Müh. seçmelisi, Mat/Fen/Müh yuvasına sayılır. '
                        'Müfredat bölümün sitesindeki eğitim planından alındı; '
                        'resmi durumun için öğrenci bilgi sistemine bak.'
                    : 'Müfredat bölümün sitesindeki eğitim planından alındı; '
                        'resmi durumun için öğrenci bilgi sistemine bak.',
                style: tema.textTheme.bodySmall,
              ),
              if (plan.kaynak.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: SelectableText(plan.kaynak, style: tema.textTheme.bodySmall),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Seçmeli ekleme: planda o türün listesi varsa listeden seçilir, yoksa kod + ad yazılır.
class _SecmeliDialogu extends StatefulWidget {
  const _SecmeliDialogu({required this.tur, required this.liste});
  final String tur;
  final List<(String, String, int, int)> liste;

  @override
  State<_SecmeliDialogu> createState() => _SecmeliDialoguState();
}

class _SecmeliDialoguState extends State<_SecmeliDialogu> {
  final _kod = TextEditingController();
  final _ad = TextEditingController();
  String _arama = '';
  String? _hata;

  @override
  void dispose() {
    _kod.dispose();
    _ad.dispose();
    super.dispose();
  }

  bool _ekliMi(String kod) => profil.secmeliler.any((s) => s.kod == kod);

  void _elleEkle() {
    final kod = _kod.text.toUpperCase().replaceAll(RegExp(r'\s+'), '');
    final ad = _ad.text.trim();
    if (!kDersKodu.hasMatch(kod)) {
      setState(() => _hata = 'Ders kodu harf + 3 rakam olmalı (ör. MATH316).');
      return;
    }
    if (ad.isEmpty) {
      setState(() => _hata = 'Dersin adını yaz.');
      return;
    }
    if (_ekliMi(kod)) {
      setState(() => _hata = '$kod zaten ekli.');
      return;
    }
    Navigator.pop(context, VerilenSecmeli(kod: kod, ad: ad, tur: widget.tur));
  }

  @override
  Widget build(BuildContext context) {
    final elektrik = widget.liste.isNotEmpty;
    final q = _arama.toLowerCase().replaceAll(' ', '');
    final liste = widget.liste
        .where((d) => !_ekliMi(d.$1))
        .where((d) =>
            q.isEmpty ||
            d.$1.toLowerCase().contains(q) ||
            d.$2.toLowerCase().replaceAll(' ', '').contains(q))
        .toList();

    return AlertDialog(
      title: Text(secmeliAdi(widget.tur)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (elektrik) ...[
                TextField(
                  decoration: InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: cevir('Bölüm seçmelilerinde ara'),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _arama = v),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 220,
                  child: ListView(
                    children: [
                      for (final d in liste)
                        ListTile(
                          dense: true,
                          title: Text('${d.$1} · ${d.$2}'),
                          onTap: () => Navigator.pop(
                              context, VerilenSecmeli(kod: d.$1, ad: d.$2, tur: widget.tur)),
                        ),
                    ],
                  ),
                ),
                const Divider(),
                const Text('Listede yoksa (ör. başka bölümden):'),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: _kod,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: cevir('Ders kodu'),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _ad,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: cevir('Dersin adı'),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _elleEkle(),
              ),
              if (_hata != null) ...[
                const SizedBox(height: 8),
                Text(_hata!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        FilledButton(onPressed: _elleEkle, child: const Text('Ekle')),
      ],
    );
  }
}

/// Mezuniyet listesinde staj satırı: Yapılmadı / Devam ediyor / Tamamlandı.
class _StajSatiri extends StatelessWidget {
  const _StajSatiri({required this.ders});
  final MufredatDersi ders;

  @override
  Widget build(BuildContext context) {
    final durum = profil.stajDurumu(ders.kod);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.work_outline, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text('${ders.kod} · ${ders.ad}')),
              Text('Kredisiz · ${ders.akts} AKTS', style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
          const SizedBox(height: 6),
          SegmentedButton<StajDurumu>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              for (final s in StajDurumu.values) ButtonSegment(value: s, label: Text(s.ad)),
            ],
            selected: {durum},
            onSelectionChanged: (s) => profil.stajDurumuAyarla(ders.kod, s.first),
          ),
        ],
      ),
    );
  }
}

/// 0 → "Hazırlık", 3 → "3. sınıf".
String sinifMetni(int sinif) => sinif == 0 ? 'Hazırlık' : '$sinif. sınıf';
