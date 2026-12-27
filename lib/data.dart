import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import 'ceviri.dart';

// ---------------------------------------------------------------- ayarlar

/// Sadece okul e-postaları: @iyte.edu.tr ve alt alan adları (ör. @std.iyte.edu.tr).
/// Firebase sürümünde firestore.rules içindeki ifadeyle aynı olmalı.
final RegExp kOkulEposta =
    RegExp(r'^[^@\s]+@([a-z0-9-]+\.)*iyte\.edu\.tr$', caseSensitive: false);

/// Google Play inceleme ekibi için okul dışı ama izin verilen hesaplar.
/// Kendi kontrolündeki bir adres yaz (ör. bir Gmail), Play Console'da "Uygulama erişimi"
/// bölümüne bu hesabın e-posta ve şifresini gir. firestore.rules içindeki listeyle aynı olmalı.
const List<String> kInceleyiciHesaplari = ['inceleme.dersasistani@gmail.com'];

/// Kayıt/girişte kabul edilen e-posta: okul adresi ya da inceleme hesabı.
bool epostaKabulEdilir(String eposta) {
  final e = eposta.trim().toLowerCase();
  return kOkulEposta.hasMatch(e) || kInceleyiciHesaplari.contains(e);
}

/// Kişisel ders kodu biçimi: 2-5 harf + 3 rakam (+ isteğe bağlı harf), ör. CE212, MATH141.
final RegExp kDersKodu = RegExp(r'^[A-ZÇĞİÖŞÜ]{2,5}\d{3}[A-Z]?$');

/// Bir kaydın kesinleşmesi için gereken farklı kişi sayısı (giren kişi dahil), eşik henüz
/// belirlenmemişse. Gerçek eşiği sunucu, dersi uygulamada alan kişi sayısına göre koyar
/// (onayEsigiHesapla, functions/index.js ile aynı olmalı).
const int kOnayEsigi = 3;

/// Dersi uygulamada programına eklemiş kişi sayısına göre onay eşiği.
/// Şimdilik az kişi kullanacağı için küçük sınıflarda 2 onay yeterli.
int onayEsigiHesapla(int kayitliKisi) {
  if (kayitliKisi <= 15) return 2;
  if (kayitliKisi <= 40) return 3;
  if (kayitliKisi <= 80) return 4;
  return 5;
}

/// En az bu kadar itiraz gelir VE itirazlar onaylardan az değilse kayıt gizlenir.
const int kItirazEsigi = 2;

/// GitHub Pages'te yayınlanan gizlilik politikası (docs/gizlilik.html). Kendi adresinle değiştir.
const String kGizlilikAdresi = 'https://KULLANICI_ADIN.github.io/ders-asistani/gizlilik.html';

/// Uygulama içinde gösterilen kısa gizlilik özeti. Tam metin docs/gizlilik.html'de.
const String kGizlilikOzeti = '''
Hangi bilgileri topluyoruz?
• Giriş yapmadan kullanırken sadece rastgele bir anonim kimlik oluşturulur (ortak takvimi okuyabilmen için); adın ya da e-postan alınmaz.
• Ödev/sınav eklemek ya da onaylamak istersen okul e-posta adresin (öğrenci olduğunun doğrulanması için).
• Girdiğin ödev, sınav, etkinlik, duyuru kayıtları ve onay/itirazların. Bu kayıtlar aynı dersi alan öğrencilere görünür; kaydı girenin adı gösterilmez.
• Bildirdiğin (şikâyet ettiğin) kayıtlar ve nedeni.
• Programındaki ders kodları (sadece kodlar): bir dersi uygulamada kaç kişinin aldığını saymak (onay eşiği) için. Doğrulanmış hesaplarda bu derslere yeni ödev/sınav eklenince sana "gerçek mi?" bildirimi gönderilir (Google Firebase Cloud Messaging).
• Gönderdiğin ders programı linki/açıklaması (bölüm eklenmesi için; kimin gönderdiği gösterilmez).

Telefonunda duranlar ve hesap yedeği:
• Ders programının saatleri, notların, "sadece ben" diye eklediğin ödev/sınavlar, kişisel notların, profil bilgilerin (öğrenci numarası, giriş yılı), gizlediğin kişiler ve tercihlerin telefonunda saklanır.
• Okul e-postanla giriş yaptıysan bunların bir kopyası telefon değiştirince kaybolmasın diye hesabına yedeklenir. Yedeği sadece sen görebilirsin, kimseyle paylaşılmaz; hesabını silince yedek de silinir.
• Giriş yapmadan kullanıyorsan bu bilgiler sadece telefonunda kalır, sunucuya gitmez.

Neden kullanıyoruz?
• Sadece uygulamanın çalışması ve sahte kayıtların önlenmesi için. Reklam yok, veriler satılmaz ya da üçüncü kişilerle paylaşılmaz.

Nerede saklanıyor?
• Google Firebase (Google LLC) sunucularında. Bu, KVKK kapsamında yurt dışına aktarım sayılır; kayıt olurken buna onay vermiş olursun.

Haklarım neler?
• Profil > Hesabımı sil ile hesabını, yedeğini ve sunucudaki verilerini istediğin an silebilirsin. Başkalarının da onayladığı kayıtlar silinmez ama seninle bağlantısı kaldırılır.
• Sorular ve KVKK başvuruları için: iletisim adresi gizlilik sayfasında.
''';

const String kKullanimKosullari = '''
• Bu uygulama resmi değildir. Ödev ve sınavların resmi kaynağı her zaman dersin Teams sayfası ve hocanın duyurularıdır.
• Ödev, sınav ve etkinlikleri öğrenciler girer. Bir kayıt, dersi alan öğrenci sayısına göre 2 ile 5 arasında farklı öğrenci onayladığında "kesinleşti" olarak işaretlenir.
• Sadece gerçekten duyurulmuş ödev, sınav ve etkinlikleri gir. Bilerek yanlış ya da sahte kayıt giren hesaplar kapatılabilir.
• Başlık ve açıklamalara kişiler hakkında yorum, hakaret ya da kişisel bilgi yazma.
• Kişisel derslerin, profil bilgilerin ve not takibin kimseyle paylaşılmaz. Giriş yaptıysan telefon değiştirdiğinde kaybolmasın diye sadece sana açık bir yedeği hesabında tutulur.
• Uygunsuz ya da sahte bir kaydı kartın ⋮ menüsünden bildirebilir, o kişinin kayıtlarını kendine gizleyebilirsin. Çok bildirilen kayıtlar gizlenir; kayıtları defalarca sahte çıkan hesaplar yeni kayıt giremez. Bir kişi günde en fazla 10 kayıt girebilir.
• Hesabını istediğin zaman "Profil > Hesabımı sil" bölümünden silebilirsin. Hesabınla birlikte onayların ve tek başına girdiğin kayıtlar da silinir.
''';

// ------------------------------------------------------------ tarih/saat

// Dile göre değişir (ceviri.dart).
List<String> get kGunAdlari => gunAdlari;
List<String> get kGunKisa => gunKisaAdlari;
List<String> get kAyAdlari => ayAdlari;
List<String> get _ayKisa => ayKisaAdlari;

String saatMetni(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// "8 Ara Pzt"
String gunYaz(DateTime d) => '${d.day} ${_ayKisa[d.month]} ${kGunKisa[d.weekday]}';

/// "8 Ara Pzt 23:59"
String tarihYaz(DateTime d) => '${gunYaz(d)} ${saatMetni(d)}';

DateTime gunBasi(DateTime d) => DateTime(d.year, d.month, d.day);

String kalanSureYaz(DateTime hedef) {
  final fark = hedef.difference(DateTime.now());
  if (fark.isNegative) return 'Süresi geçti';
  if (fark.inHours < 1) return '${fark.inMinutes} dk kaldı';
  if (fark.inHours < 24) return '${fark.inHours} saat kaldı';
  return '${fark.inDays} gün kaldı';
}

// ------------------------------------------------------ ders saatleri

/// Bir ders saati (dilim). 45 dk ders, 15 dk mola.
class Dilim {
  const Dilim(this.no, this.bas, this.bit);
  final int no;
  final String bas;
  final String bit;

  /// Şu an bu dilimin içinde miyiz? ("HH:MM" metinleri sırayla karşılaştırılabilir)
  bool icinde(String saat) => saat.compareTo(bas) >= 0 && saat.compareTo(bit) < 0;
}

/// Fakülte ders saatleri. 4. ve 5. dilim arasında öğle arası var.
const List<Dilim> kFakulteDilimleri = [
  Dilim(1, '08:45', '09:30'),
  Dilim(2, '09:45', '10:30'),
  Dilim(3, '10:45', '11:30'),
  Dilim(4, '11:45', '12:30'),
  Dilim(5, '13:30', '14:15'),
  Dilim(6, '14:30', '15:15'),
  Dilim(7, '15:30', '16:15'),
  Dilim(8, '16:30', '17:15'),
];

/// YDYO hazırlık ders saatleri: 60 dk ders, 10 dk mola, ayrı öğle arası yok.
const List<Dilim> kHazirlikDilimleri = [
  Dilim(1, '09:00', '10:00'),
  Dilim(2, '10:10', '11:10'),
  Dilim(3, '11:20', '12:20'),
  Dilim(4, '12:30', '13:30'),
  Dilim(5, '13:40', '14:40'),
  Dilim(6, '14:50', '15:50'),
];

/// Şu an kullanılan saat düzeni (hazırlık öğrencisinde hazırlık saatleri).
/// Program hücreleri "gün-dilim no" olarak saklandığı için anlamları bu listeye göredir.
List<Dilim> kDilimler = kFakulteDilimleri;

/// Öğle arası bu dilimden hemen önce gösterilir (hazırlıkta yok).
int? kOgleArasiSonrakiDilim = 5;
const String kOgleArasiMetni = 'Öğle arası · 12:30 – 13:30';

void dilimleriAyarla({required bool hazirlik}) {
  kDilimler = hazirlik ? kHazirlikDilimleri : kFakulteDilimleri;
  kOgleArasiSonrakiDilim = hazirlik ? null : 5;
}

/// Pazartesi (1) – Cuma (5)
const int kIlkGun = 1;
const int kSonGun = 5;

Dilim dilim(int no) => kDilimler.firstWhere((d) => d.no == no);

/// Programdaki bir hücrenin anahtarı: "gün-dilim", ör. Salı 3. saat = "2-3".
String hucreAnahtari(int gun, int dilimNo) => '$gun-$dilimNo';

/// "2-3" -> "Sal 10:45"
String hucreMetni(String anahtar) {
  final p = anahtar.split('-');
  return '${kGunKisa[int.parse(p[0])]} ${dilim(int.parse(p[1])).bas}';
}

/// Bir dersin saatlerini kısa metne çevirir: "Pzt 08:45–10:30 · Per 13:30–14:15"
String saatOzeti(Iterable<String> hucreler) {
  final gunler = <int, List<int>>{};
  for (final h in hucreler) {
    final parca = h.split('-');
    gunler.putIfAbsent(int.parse(parca[0]), () => []).add(int.parse(parca[1]));
  }
  final parcalar = <String>[];
  for (final gun in gunler.keys.toList()..sort()) {
    final nolar = gunler[gun]!..sort();
    final araliklar = <String>[];
    var bas = nolar.first;
    var onceki = nolar.first;
    for (final no in nolar.skip(1)) {
      // Ardışık dilimleri birleştir (öğle arasının iki yanı hariç).
      if (no == onceki + 1 && no != kOgleArasiSonrakiDilim) {
        onceki = no;
        continue;
      }
      araliklar.add('${dilim(bas).bas}–${dilim(onceki).bit}');
      bas = no;
      onceki = no;
    }
    araliklar.add('${dilim(bas).bas}–${dilim(onceki).bit}');
    parcalar.add('${kGunKisa[gun]} ${araliklar.join(', ')}');
  }
  return parcalar.join(' · ');
}

// ------------------------------------------------------------ ders havuzu

/// Stajlar: mezuniyet için zorunlu, AKTS'li ama kredisiz; programda saati yok.
const Set<String> kStajKodlari = {'EE300', 'EE400'};

/// EHM havuzuna eklenen stajlar (ders programı Excel'inde yer almıyorlar).
const List<Ders> kEhmStajlari = [
  Ders(kod: 'EE300', ad: 'Staj I', sinif: 3, kredi: '0', not: 'Kredisiz zorunlu staj · programda saati yok'),
  Ders(kod: 'EE400', ad: 'Staj II', sinif: 4, kredi: '0', not: 'Kredisiz zorunlu staj · programda saati yok'),
];

class Ders {
  const Ders({
    required this.kod,
    required this.ad,
    this.sinif,
    this.kredi = '',
    this.saatler = const [],
    this.lab = const {},
    this.uzaktan = false,
    this.not = '',
    this.grup = '',
    this.subeler = const [],
  });

  final String kod;
  final String ad;

  /// 1-4. sınıf; kişisel derslerde null.
  final int? sinif;
  final String kredi;

  /// Bölüm programındaki saatleri (hücre anahtarları). Boşsa kullanıcı seçer.
  final List<String> saatler;

  /// [saatler] içindeki lab saatleri.
  final Set<String> lab;

  /// Ders uzaktan (Teams) işleniyor.
  final bool uzaktan;

  /// Ders hakkında önemli not (ör. senato kararı).
  final String not;

  /// Ders ekleme listesinde sınıf yerine gösterilen başlık
  /// (ör. "Teknik olmayan seçmeli (Genel Kültür)"). Boşsa sınıfa göre gruplanır.
  final String grup;

  /// Farklı saatlerde açılan şubeler. Doluysa ders eklenirken şube sorulur
  /// ve [saatler] yerine seçilen şubenin saatleri kullanılır.
  final List<Sube> subeler;

  bool get staj => kStajKodlari.contains(kod);

  factory Ders.fromJson(Map<String, dynamic> j) => Ders(
        kod: j['kod'] as String,
        ad: j['ad'] as String,
        sinif: (j['sinif'] as num?)?.toInt(),
        kredi: (j['kredi'] ?? '') as String,
        saatler: List<String>.from((j['saatler'] ?? const []) as List),
        lab: Set<String>.from((j['lab'] ?? const []) as List),
        uzaktan: (j['uzaktan'] ?? false) as bool,
        not: (j['not'] ?? '') as String,
        grup: (j['grup'] ?? '') as String,
        subeler: [
          for (final x in (j['subeler'] ?? const []) as List)
            Sube.fromJson(Map<String, dynamic>.from(x as Map)),
        ],
      );
}

/// Bir dersin tek bir şubesi (ad + haftalık saatleri).
class Sube {
  const Sube({required this.ad, required this.saatler});

  final String ad;
  final List<String> saatler;

  factory Sube.fromJson(Map<String, dynamic> j) => Sube(
        ad: (j['ad'] ?? '') as String,
        saatler: List<String>.from((j['saatler'] ?? const []) as List),
      );
}

/// Bölümün bütün dersleri. assets/dersler.json dosyasından okunur
/// (dosya bölümün Excel ders programından üretildi).
class DersHavuzu {
  DersHavuzu({required this.bolum, required this.donem, required this.dersler});

  final String bolum;
  final String donem;
  final List<Ders> dersler;

  Ders? bul(String kod) {
    for (final d in dersler) {
      if (d.kod == kod) return d;
    }
    return null;
  }

  /// Uygulamanın içine gömülü havuz (internetten gelen yoksa kullanılır, bkz. havuz_deposu.dart).
  static Future<DersHavuzu> yukle(Bolum bolum) async {
    final dosya = bolum.havuzDosyasi;
    if (dosya == null) {
      return DersHavuzu(bolum: bolum.ad, donem: '', dersler: const []);
    }
    final metin = await rootBundle.loadString(dosya);
    return jsondan(bolum, jsonDecode(metin) as Map<String, dynamic>);
  }

  /// {bolum, donem, dersler:[...]} biçimindeki havuz verisini okur.
  static DersHavuzu jsondan(Bolum bolum, Map<String, dynamic> j) {
    final dersler = ((j['dersler'] ?? const []) as List)
        .map((d) => Ders.fromJson(Map<String, dynamic>.from(d as Map)))
        .toList();
    if (bolum.id == 'ehm') {
      for (final s in kEhmStajlari) {
        if (!dersler.any((d) => d.kod == s.kod)) dersler.add(s);
      }
    }
    return DersHavuzu(
      bolum: (j['bolum'] ?? bolum.ad) as String,
      donem: (j['donem'] ?? '') as String,
      dersler: dersler,
    );
  }

  /// Bölüm havuzuna bütün bölümlerin alabildiği ortak seçmelileri ekler.
  /// Aynı kod bölüm havuzunda varsa bölümünki kalır.
  DersHavuzu ortakla(DersHavuzu ortak) {
    if (ortak.dersler.isEmpty) return this;
    final kodlar = {for (final d in dersler) d.kod};
    return DersHavuzu(
      bolum: bolum,
      donem: donem,
      dersler: [...dersler, ...ortak.dersler.where((d) => !kodlar.contains(d.kod))],
    );
  }
}

/// Bir derse başka bir dersle çakışmasına rağmen eklenirken seçilen neden.
enum CakismaCozumu { devamSartiYok, cakismaGozetilmiyor, uzaktan, yerineKoy, yineDeEkle }

extension CakismaCozumuBilgi on CakismaCozumu {
  String get baslik => switch (this) {
        CakismaCozumu.devamSartiYok => 'Devam şartı aranmıyor',
        CakismaCozumu.cakismaGozetilmiyor => 'Çakışma gözetilmiyor',
        CakismaCozumu.uzaktan => 'Ders uzaktan (remote) işleniyor',
        CakismaCozumu.yerineKoy => 'Eski dersi kaldır, yerine bunu koy',
        CakismaCozumu.yineDeEkle => 'Yine de ekle',
      };

  String get aciklama => switch (this) {
        CakismaCozumu.devamSartiYok => 'Derslerden birine girmek zorunlu değil, ikisi de programda kalsın.',
        CakismaCozumu.cakismaGozetilmiyor => 'Hoca / bölüm çakışmaya izin veriyor.',
        CakismaCozumu.uzaktan => 'Derslerden biri kayıttan izlenebiliyor.',
        CakismaCozumu.yerineKoy => 'Çakışan eski ders(ler) derslerinden tamamen çıkarılır.',
        CakismaCozumu.yineDeEkle => 'Neden belirtmeden, iki ders üst üste kalır.',
      };

  IconData get ikon => switch (this) {
        CakismaCozumu.devamSartiYok => Icons.event_available_outlined,
        CakismaCozumu.cakismaGozetilmiyor => Icons.verified_outlined,
        CakismaCozumu.uzaktan => Icons.videocam_outlined,
        CakismaCozumu.yerineKoy => Icons.swap_horiz,
        CakismaCozumu.yineDeEkle => Icons.warning_amber_rounded,
      };

  /// Ders kartında gösterilen kısa etiket.
  String get etiket => switch (this) {
        CakismaCozumu.devamSartiYok => 'Devam şartı yok',
        CakismaCozumu.cakismaGozetilmiyor => 'Çakışma gözetilmiyor',
        CakismaCozumu.uzaktan => 'Uzaktan işleniyor',
        CakismaCozumu.yerineKoy => '',
        CakismaCozumu.yineDeEkle => 'Çakışmalı eklendi',
      };
}

/// Kullanıcının dersleri, programdaki saatleri ve kişisel dersleri.
/// Hepsi sadece bu cihazda saklanır. Bir saatte birden fazla ders olabilir
/// (kullanıcı çakışmaya izin verdiyse).
class Secimler extends ChangeNotifier {
  static const _programAnahtari = 'program_v2';
  static const _ozelAnahtari = 'ozel_dersler_v1';
  static const _notAnahtari = 'cakisma_notlari_v1';

  final Map<String, Set<String>> _dersler = {}; // ders kodu -> hücre anahtarları
  final Map<String, String> _ozelDersler = {}; // kişisel ders kodu -> ad
  final Map<String, CakismaCozumu> _cakismaNotlari = {}; // ders kodu -> neden

  bool get bos => _dersler.isEmpty;

  List<String> get dersKodlari => _dersler.keys.toList()..sort();

  bool secili(String kod) => _dersler.containsKey(kod);

  bool ozelMi(String kod) => _ozelDersler.containsKey(kod);

  String? ozelDersAdi(String kod) => _ozelDersler[kod];

  CakismaCozumu? cakismaNotu(String kod) => _cakismaNotlari[kod];

  Set<String> saatler(String kod) => Set.unmodifiable(_dersler[kod] ?? const <String>{});

  /// Bu hücredeki dersler (çakışma varsa birden fazla).
  List<String> hucredekiDersler(int gun, int dilimNo) => hucredekiler(hucreAnahtari(gun, dilimNo));

  List<String> hucredekiler(String anahtar) => [
        for (final e in _dersler.entries)
          if (e.value.contains(anahtar)) e.key,
      ]..sort();

  /// Bu saatler başka hangi derslerle çakışıyor? (hücre -> ders kodları)
  Map<String, List<String>> cakismalar(String kod, Iterable<String> hucreler) {
    final sonuc = <String, List<String>>{};
    for (final h in hucreler) {
      final diger = hucredekiler(h).where((k) => k != kod).toList();
      if (diger.isNotEmpty) sonuc[h] = diger;
    }
    return sonuc;
  }

  /// Program bölüme göre ayrı saklanır: bölüm değişince o bölümün programı açılır
  /// (hiç yoksa boş), eski bölüme dönünce eski program geri gelir.
  String? _bolumId;
  bool _yuklendi = false;

  String? get bolumId => _bolumId;

  String _anahtar(String temel) => '${temel}_$_bolumId';

  /// [zorla]: aynı bölüm olsa da tercihlerden yeniden oku (yedek geri yüklenince).
  Future<void> bolumeGec(String? bolumId, {bool zorla = false}) async {
    if (_yuklendi && bolumId == _bolumId && !zorla) return;
    _yuklendi = true;
    _bolumId = bolumId;
    _dersler.clear();
    _ozelDersler.clear();
    _cakismaNotlari.clear();
    notifyListeners();
    if (bolumId == null) return;

    final prefs = await SharedPreferences.getInstance();
    if (_bolumId != bolumId) return; // bu arada başka bölüme geçildi
    await _eskiKaydiTasi(prefs);
    final program = prefs.getString(_anahtar(_programAnahtari));
    if (program != null) {
      final j = jsonDecode(program) as Map<String, dynamic>;
      _dersler.addAll(j.map((k, v) => MapEntry(k, Set<String>.from(v as List))));
    }
    final ozel = prefs.getString(_anahtar(_ozelAnahtari));
    if (ozel != null) {
      _ozelDersler.addAll(Map<String, String>.from(jsonDecode(ozel) as Map));
    }
    final notlar = prefs.getString(_anahtar(_notAnahtari));
    if (notlar != null) {
      (jsonDecode(notlar) as Map<String, dynamic>).forEach((k, v) {
        for (final c in CakismaCozumu.values) {
          if (c.name == v) _cakismaNotlari[k] = c;
        }
      });
    }
    notifyListeners();
  }

  /// Eski sürümde program bölümsüz tek anahtarda duruyordu. Güncellemeden sonra ilk
  /// açılan bölüme (o an seçili olan bölüm) taşınır.
  Future<void> _eskiKaydiTasi(SharedPreferences prefs) async {
    for (final temel in [_programAnahtari, _ozelAnahtari, _notAnahtari]) {
      final eski = prefs.getString(temel);
      if (eski == null) continue;
      if (prefs.getString(_anahtar(temel)) == null) {
        await prefs.setString(_anahtar(temel), eski);
      }
      await prefs.remove(temel);
    }
  }

  Future<void> dersEkle(String kod) async {
    _dersler.putIfAbsent(kod, () => <String>{});
    await _kaydet();
  }

  /// Sadece bu cihazda duran kişisel ders (ör. bölüm dışı seçmeli).
  Future<void> ozelDersEkle(String kod, String ad) async {
    _ozelDersler[kod] = ad;
    _dersler.putIfAbsent(kod, () => <String>{});
    await _kaydet();
  }

  Future<void> dersCikar(String kod) async {
    _dersler.remove(kod);
    _ozelDersler.remove(kod);
    _cakismaNotlari.remove(kod);
    await _kaydet();
  }

  /// Dersin saatlerini baştan ayarlar. [digerleriniCikar] içindeki hücrelerden
  /// diğer dersler çıkarılır; geri kalan hücrelerde dersler üst üste kalabilir.
  Future<void> saatleriAyarla(String kod, Set<String> hucreler,
      {Set<String> digerleriniCikar = const {}}) async {
    for (final e in _dersler.entries) {
      if (e.key != kod) e.value.removeAll(digerleriniCikar);
    }
    _dersler[kod] = {...hucreler};
    await _kaydet();
  }

  Future<void> cakismaNotuAyarla(String kod, CakismaCozumu? not) async {
    if (not == null || not == CakismaCozumu.yerineKoy) {
      _cakismaNotlari.remove(kod);
    } else {
      _cakismaNotlari[kod] = not;
    }
    await _kaydet();
  }

  /// Hücreye ders koyar (hücrede başka ders varsa yanına eklenir).
  Future<void> hucreyeEkle(int gun, int dilimNo, String kod) async {
    _dersler.putIfAbsent(kod, () => <String>{}).add(hucreAnahtari(gun, dilimNo));
    await _kaydet();
  }

  /// Dersi bu hücreden çıkarır (kod null ise hücredeki bütün dersleri).
  Future<void> hucredenCikar(int gun, int dilimNo, [String? kod]) async {
    final anahtar = hucreAnahtari(gun, dilimNo);
    _dersler.forEach((k, hucreler) {
      if (kod == null || k == kod) hucreler.remove(anahtar);
    });
    await _kaydet();
  }

  Future<void> _kaydet() async {
    notifyListeners();
    if (_bolumId == null) return; // bölüm seçilmeden program olmaz
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _anahtar(_programAnahtari),
      jsonEncode(_dersler.map((k, v) => MapEntry(k, v.toList()))),
    );
    await prefs.setString(_anahtar(_ozelAnahtari), jsonEncode(_ozelDersler));
    await prefs.setString(_anahtar(_notAnahtari),
        jsonEncode(_cakismaNotlari.map((k, v) => MapEntry(k, v.name))));
  }
}

/// Havuzda ya da kişisel derslerde dersin adı.
String dersAdi(DersHavuzu havuz, Secimler secimler, String kod) =>
    havuz.bul(kod)?.ad ?? secimler.ozelDersAdi(kod) ?? '';

// ------------------------------------------------------------ bölüm

class Bolum {
  const Bolum(this.id, this.ad, this.kisa, this.ikon, this.renk,
      {this.havuzDosyasi, this.numaraKodu});
  final String id;
  final String ad;
  final String kisa;
  final IconData ikon;

  /// Uygulamanın bu bölümdeki ana rengi (tema bu renkten türetilir).
  final Color renk;

  /// Ders havuzu dosyası; null ise havuz henüz boş (kullanıcı kendi derslerini ekler).
  final String? havuzDosyasi;

  /// Öğrenci numarasının 4-6. haneleri (ör. 300206012 → 206 = EHM). Bilinmiyorsa null.
  final String? numaraKodu;
}

/// 9 haneli öğrenci numarasının bölüm kodu (4-6. haneler). Numara geçersizse null.
String? numaraBolumKodu(String numara) {
  final n = numara.trim();
  if (!RegExp(r'^\d{9}$').hasMatch(n)) return null;
  return n.substring(3, 6);
}

/// Bölüm kodu bilinen bir bölümse onu döndürür.
Bolum? numaradanBolum(String numara) {
  final kod = numaraBolumKodu(numara);
  if (kod == null) return null;
  for (final b in kBolumler) {
    if (b.numaraKodu == kod) return b;
  }
  return null;
}

/// Numara seçili bölümle çelişiyor mu? Ancak bir taraf kesin biliniyorsa çelişki sayılır:
/// seçili bölümün kodu biliniyor ve farklıysa, ya da numaranın kodu başka bir bölümünse.
bool numaraBolumleCelisiyor(String numara, Bolum bolum) {
  final kod = numaraBolumKodu(numara);
  if (kod == null) return false;
  if (bolum.numaraKodu != null) return bolum.numaraKodu != kod;
  final diger = numaradanBolum(numara);
  return diger != null && diger.id != bolum.id;
}

/// Bölümler. havuzDosyasi uygulamaya gömülü yedek liste; asıl liste internetten gelir
/// (havuz_deposu.dart). Yeni bir bölüm havuzsuz eklenebilir, liste sonra yüklenir.
const List<Bolum> kBolumler = [
  Bolum('ehm', 'Elektronik ve Haberleşme Mühendisliği', 'EHM', Icons.bolt, Color(0xFF3F51B5),
      havuzDosyasi: 'assets/dersler.json', numaraKodu: '206'),
  Bolum('bm', 'Bilgisayar Mühendisliği', 'BM', Icons.computer, Color(0xFF00897B),
      havuzDosyasi: 'assets/havuzlar/bm.json', numaraKodu: '201'),
  Bolum('esm', 'Enerji Sistemleri Mühendisliği', 'ESM', Icons.wind_power, Color(0xFF43A047),
      havuzDosyasi: 'assets/havuzlar/esm.json'),
  Bolum('km', 'Kimya Mühendisliği', 'KM', Icons.science, Color(0xFFE65100),
      havuzDosyasi: 'assets/havuzlar/km.json'),
  Bolum('mm', 'Makine Mühendisliği', 'MM', Icons.settings, Color(0xFF546E7A),
      havuzDosyasi: 'assets/havuzlar/mm.json', numaraKodu: '203'),
  Bolum('mbg', 'Moleküler Biyoloji ve Genetik', 'MBG', Icons.biotech, Color(0xFFD81B60),
      havuzDosyasi: 'assets/havuzlar/mbg.json'),
  Bolum('gm', 'Gıda Mühendisliği', 'GM', Icons.bakery_dining, Color(0xFFF9A825),
      havuzDosyasi: 'assets/havuzlar/gm.json'),
];

/// Bölüm değil: her bölümün ders listesine eklenen ortak seçmeliler
/// (Genel Kültür teknik olmayan seçmelileri + YDYO seçmeli yabancı dilleri).
const Bolum kOrtakHavuz = Bolum('ortak', 'Ortak seçmeliler', 'Ortak', Icons.public,
    Color(0xFF6D4C41),
    havuzDosyasi: 'assets/havuzlar/ortak.json');

/// Havuz deposunun yönettiği bütün listeler (bölümler + ortak).
const List<Bolum> kTumHavuzlar = [...kBolumler, kOrtakHavuz];

/// Kullanıcının seçtiği bölüm. Seçilmemişse girişten sonra bölüm seçme ekranı gelir.
class BolumAyari extends ChangeNotifier {
  static const _anahtar = 'bolum';
  static const _hazirlikAnahtari = 'hazirlik_sinifi';
  static const _soruldiAnahtari = 'hazirlik_soruldu';
  String? _id;
  String? _hazirlikSinifi;
  bool _hazirlikSoruldu = false;

  /// Hazırlık sınıfı (ör. "L1-03"); hazırlıkta değilse null.
  String? get hazirlikSinifi => _hazirlikSinifi;
  bool get hazirlikta => _hazirlikSinifi != null;

  /// Bölüm seçildikten sonra "hazırlıkta mısın?" ekranı geçildi mi?
  bool get hazirlikSoruldu => _hazirlikSoruldu;

  /// Programın saklandığı alan: hazırlık öğrencisinde ayrı ("hazirlik"), değilse bölüm.
  String? get programAlani => _id == null ? null : (hazirlikta ? 'hazirlik' : _id);

  Bolum? get secili {
    for (final b in kBolumler) {
      if (b.id == _id) return b;
    }
    return null;
  }

  Future<void> yukle() async {
    final prefs = await SharedPreferences.getInstance();
    _id = prefs.getString(_anahtar);
    _hazirlikSinifi = prefs.getString(_hazirlikAnahtari);
    _hazirlikSoruldu = prefs.getBool(_soruldiAnahtari) ?? false;
    notifyListeners();
  }

  /// Bölüm seçince (ya da değiştirmek için null yapınca) hazırlık sorusu yeniden gelir;
  /// önceki cevap ekranda seçili durur.
  Future<void> sec(String? id) async {
    _id = id;
    _hazirlikSoruldu = false;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_soruldiAnahtari, false);
    if (id == null) {
      await prefs.remove(_anahtar);
    } else {
      await prefs.setString(_anahtar, id);
    }
  }

  /// null: hazırlıkta değil.
  Future<void> hazirlikAyarla(String? sinif) async {
    _hazirlikSinifi = sinif;
    _hazirlikSoruldu = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_soruldiAnahtari, true);
    if (sinif == null) {
      await prefs.remove(_hazirlikAnahtari);
    } else {
      await prefs.setString(_hazirlikAnahtari, sinif);
    }
  }
}

final BolumAyari bolumAyari = BolumAyari();

// ------------------------------------------------------------ tema

/// Gece/gündüz modu tercihi. İlk açılışta telefonun ayarını izler.
class TemaAyari extends ChangeNotifier {
  static const _anahtar = 'tema';
  ThemeMode _mod = ThemeMode.system;

  ThemeMode get mod => _mod;

  Future<void> yukle() async {
    final prefs = await SharedPreferences.getInstance();
    final kayit = prefs.getString(_anahtar);
    _mod = kayit == 'koyu'
        ? ThemeMode.dark
        : kayit == 'acik'
            ? ThemeMode.light
            : ThemeMode.system;
    notifyListeners();
  }

  Future<void> ayarla(bool koyu) async {
    _mod = koyu ? ThemeMode.dark : ThemeMode.light;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_anahtar, koyu ? 'koyu' : 'acik');
  }
}

final TemaAyari temaAyari = TemaAyari();

// ------------------------------------------- ödev / sınav / etkinlik

enum KayitTuru { odev, sinav, etkinlik, duyuru, kisisel }

extension KayitTuruBilgi on KayitTuru {
  String get ad => switch (this) {
        KayitTuru.odev => 'Ödev',
        KayitTuru.sinav => 'Sınav',
        KayitTuru.etkinlik => 'Etkinlik',
        KayitTuru.duyuru => 'Duyuru',
        KayitTuru.kisisel => 'Not',
      };

  IconData get ikon => switch (this) {
        KayitTuru.odev => Icons.assignment_outlined,
        KayitTuru.sinav => Icons.quiz_outlined,
        KayitTuru.etkinlik => Icons.date_range_outlined,
        KayitTuru.duyuru => Icons.campaign_outlined,
        KayitTuru.kisisel => Icons.sticky_note_2_outlined,
      };

  /// Takvim ve kartlarda kullanılan, her iki temada da belirgin renk.
  Color renk(Brightness parlaklik) {
    final koyu = parlaklik == Brightness.dark;
    return switch (this) {
      KayitTuru.sinav => koyu ? Colors.red.shade300 : Colors.red.shade600,
      KayitTuru.odev => koyu ? Colors.lightBlue.shade300 : Colors.blue.shade700,
      KayitTuru.etkinlik => koyu ? Colors.purple.shade200 : Colors.purple.shade600,
      KayitTuru.duyuru => koyu ? Colors.orange.shade300 : Colors.orange.shade800,
      KayitTuru.kisisel => koyu ? Colors.teal.shade200 : Colors.teal.shade700,
    };
  }

  /// [renk] üzerindeki yazı rengi.
  Color yaziRengi(Brightness parlaklik) =>
      parlaklik == Brightness.dark ? Colors.black : Colors.white;

  /// Firestore'da saklanan değer.
  String get anahtar => name;

  static KayitTuru coz(Object? deger) => KayitTuru.values.firstWhere(
        (t) => t.name == deger,
        orElse: () => KayitTuru.odev,
      );
}

enum KayitDurumu { bekliyor, kesin, gizli }

/// Öğrencilerin girdiği ödev, sınav ya da çok günlük etkinlik.
class Kayit {
  Kayit({
    required this.id,
    required this.tur,
    required this.dersKodu,
    required this.baslik,
    required this.aciklama,
    required this.tarih,
    this.bitis,
    required this.onaylayanlar,
    required this.itirazEdenler,
    this.olusturan = '',
    this.esik = kOnayEsigi,
    this.ozel = false,
  });

  /// Sadece bu cihazda duran, kimseyle paylaşılmayan kayıt (kişisel not ya da
  /// "sadece kendim için" eklenen ödev/sınav). Onay gerektirmez.
  final bool ozel;

  final String id;
  final KayitTuru tur;

  /// Bu kaydın kesinleşmesi için gereken onay sayısı (sunucu, dersi alan kişi sayısına göre koyar).
  final int esik;

  /// Kaydı giren kişinin kimliği (engelleme için). Hesabı silinmişse boş.
  final String olusturan;
  final String dersKodu;
  final String baslik;
  final String aciklama;

  /// Ödev: teslim anı. Sınav: sınav anı. Etkinlik: ilk gün.
  final DateTime tarih;

  /// Sadece etkinlikte: son gün.
  final DateTime? bitis;
  final List<String> onaylayanlar;
  final List<String> itirazEdenler;

  /// Kaydın bittiği an (etkinlikte son günün sonu; duyuru ilgili günden 7 gün sonra).
  DateTime get sonAn {
    if (tur == KayitTuru.duyuru) return gunBasi(tarih).add(const Duration(days: 8));
    return bitis == null ? tarih : DateTime(bitis!.year, bitis!.month, bitis!.day, 23, 59);
  }

  KayitDurumu get durum {
    // Kişisel/özel kayıtlar onay gerektirmez.
    if (ozel || tur == KayitTuru.kisisel) return KayitDurumu.kesin;
    if (itirazEdenler.length >= kItirazEsigi &&
        itirazEdenler.length >= onaylayanlar.length) {
      return KayitDurumu.gizli;
    }
    if (onaylayanlar.length >= esik) return KayitDurumu.kesin;
    return KayitDurumu.bekliyor;
  }

  /// Kaydı sadece bu kişi girdiyse ve kimse itiraz etmediyse silebilir.
  bool silebilir(String uid) =>
      onaylayanlar.length == 1 && onaylayanlar.first == uid && itirazEdenler.isEmpty;

  /// Kartta gösterilen zaman metni.
  String get zamanMetni {
    switch (tur) {
      case KayitTuru.odev:
        return 'Teslim: ${tarihYaz(tarih)} · ${kalanSureYaz(tarih)}';
      case KayitTuru.sinav:
        return 'Sınav: ${tarihYaz(tarih)} · ${kalanSureYaz(tarih)}';
      case KayitTuru.kisisel:
        return '${tarihYaz(tarih)} · ${kalanSureYaz(tarih)}';
      case KayitTuru.duyuru:
        final fark = gunBasi(tarih).difference(gunBasi(DateTime.now())).inDays;
        final ne = fark == 0
            ? 'bugün'
            : fark == 1
                ? 'yarın'
                : fark == -1
                    ? 'dün'
                    : fark > 0
                        ? '$fark gün sonra'
                        : '${-fark} gün önce';
        return 'İlgili gün: ${gunYaz(tarih)} ($ne)';
      case KayitTuru.etkinlik:
        final bugun = gunBasi(DateTime.now());
        final bas = gunBasi(tarih);
        final son = gunBasi(bitis ?? tarih);
        final gunSayisi = son.difference(bas).inDays + 1;
        final aralik = '${gunYaz(bas)} – ${gunYaz(son)} ($gunSayisi gün)';
        if (bugun.isBefore(bas)) {
          final kalan = bas.difference(bugun).inDays;
          return '$aralik · ${kalan == 1 ? 'yarın' : '$kalan gün sonra'} başlıyor';
        }
        if (!bugun.isAfter(son)) {
          final kalan = son.difference(bugun).inDays;
          return '$aralik · devam ediyor${kalan == 0 ? ', bugün son gün' : ''}';
        }
        return '$aralik · bitti';
    }
  }
}

// ---------------------------------------------------------- kişisel notlar

/// Sadece bu cihazda duran, kimseyle paylaşılmayan notlar (takvimde ve listede görünür).
class KisiselNotlar extends ChangeNotifier {
  static const _anahtar = 'kisisel_notlar_v1';
  final List<Kayit> _notlar = [];

  /// Bitişinden 1 günden fazla geçmemiş notlar. Dersli notlar sadece o ders seçiliyse.
  List<Kayit> gosterilecekler(List<String> dersKodlari) {
    final sinir = DateTime.now().subtract(const Duration(days: 1));
    return _notlar
        .where((n) => n.sonAn.isAfter(sinir))
        .where((n) => n.dersKodu.isEmpty || dersKodlari.contains(n.dersKodu))
        .toList();
  }

  Future<void> yukle() async {
    final prefs = await SharedPreferences.getInstance();
    final ham = prefs.getString(_anahtar);
    if (ham == null) return;
    _notlar
      ..clear()
      ..addAll([
        for (final j in jsonDecode(ham) as List)
          Kayit(
            id: j['id'] as String,
            tur: j['tur'] == null ? KayitTuru.kisisel : KayitTuruBilgi.coz(j['tur']),
            dersKodu: (j['dersKodu'] ?? '') as String,
            baslik: j['baslik'] as String,
            aciklama: (j['aciklama'] ?? '') as String,
            tarih: DateTime.parse(j['tarih'] as String),
            bitis: j['bitis'] == null ? null : DateTime.parse(j['bitis'] as String),
            onaylayanlar: const [],
            itirazEdenler: const [],
            ozel: true,
          ),
      ]);
    notifyListeners();
  }

  /// tur: kişisel not ya da "sadece kendim için" eklenen ödev/sınav/etkinlik.
  Future<void> ekle({
    KayitTuru tur = KayitTuru.kisisel,
    required String dersKodu,
    required String baslik,
    required String aciklama,
    required DateTime tarih,
    DateTime? bitis,
  }) async {
    _notlar.add(Kayit(
      id: 'not${DateTime.now().microsecondsSinceEpoch}',
      tur: tur,
      dersKodu: dersKodu,
      baslik: baslik,
      aciklama: aciklama,
      tarih: tarih,
      bitis: bitis,
      onaylayanlar: const [],
      itirazEdenler: const [],
      ozel: true,
    ));
    await _kaydet();
  }

  Future<void> sil(String id) async {
    _notlar.removeWhere((n) => n.id == id);
    await _kaydet();
  }

  Future<void> temizle() async {
    _notlar.clear();
    await _kaydet();
  }

  Future<void> _kaydet() async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _anahtar,
      jsonEncode([
        for (final n in _notlar)
          {
            'id': n.id,
            'dersKodu': n.dersKodu,
            'baslik': n.baslik,
            'aciklama': n.aciklama,
            'tarih': n.tarih.toIso8601String(),
            'tur': n.tur.anahtar,
            if (n.bitis != null) 'bitis': n.bitis!.toIso8601String(),
          },
      ]),
    );
  }
}

final KisiselNotlar kisiselNotlar = KisiselNotlar();

// ---------------------------------------------------------- engellenenler

/// Kullanıcının "bu kişinin kayıtlarını gizle" dediği kişiler. Sadece bu cihazda.
class EngelListesi extends ChangeNotifier {
  static const _anahtar = 'engellenenler_v1';
  final Set<String> _uidler = {};

  int get sayi => _uidler.length;

  bool engelliMi(String uid) => uid.isNotEmpty && _uidler.contains(uid);

  /// Engellenen kişilerin kayıtlarını listeden çıkarır.
  List<Kayit> suz(Iterable<Kayit> kayitlar) =>
      kayitlar.where((k) => !engelliMi(k.olusturan)).toList();

  Future<void> yukle() async {
    final prefs = await SharedPreferences.getInstance();
    _uidler
      ..clear()
      ..addAll(prefs.getStringList(_anahtar) ?? const []);
    notifyListeners();
  }

  Future<void> ekle(String uid) async {
    if (uid.isEmpty) return;
    _uidler.add(uid);
    await _kaydet();
  }

  Future<void> temizle() async {
    _uidler.clear();
    await _kaydet();
  }

  Future<void> _kaydet() async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_anahtar, _uidler.toList());
  }
}

final EngelListesi engelListesi = EngelListesi();

/// Bildirim (şikâyet) nedenleri.
const List<String> kBildirimNedenleri = [
  'Sahte ya da yanlış bilgi',
  'Hakaret veya uygunsuz içerik',
  'Kişisel bilgi içeriyor',
  'Spam / tekrar eden kayıt',
  'Diğer',
];

// ------------------------------------------------------------ not takibi

enum NotTuru { quiz, vize, finalSinavi, odev, proje, lab }

extension NotTuruBilgi on NotTuru {
  String get ad => switch (this) {
        NotTuru.quiz => 'Quiz',
        NotTuru.vize => 'Vize',
        NotTuru.finalSinavi => 'Final',
        NotTuru.odev => 'Ödev',
        NotTuru.proje => 'Proje',
        NotTuru.lab => 'Lab',
      };

  /// Yeni kalem eklenince önerilen ağırlık (%); kullanıcı değiştirebilir.
  double get varsayilanAgirlik => switch (this) {
        NotTuru.quiz => 5,
        NotTuru.vize => 30,
        NotTuru.finalSinavi => 40,
        NotTuru.odev => 5,
        NotTuru.proje => 15,
        NotTuru.lab => 10,
      };

  IconData get ikon => switch (this) {
        NotTuru.quiz => Icons.bolt_outlined,
        NotTuru.vize => Icons.quiz_outlined,
        NotTuru.finalSinavi => Icons.school_outlined,
        NotTuru.odev => Icons.assignment_outlined,
        NotTuru.proje => Icons.engineering_outlined,
        NotTuru.lab => Icons.science_outlined,
      };
}

/// Bir dersteki tek bir notlandırma (ör. Quiz 2). Notlar 0-100.
class NotKalemi {
  NotKalemi({
    required this.id,
    required this.tur,
    required this.ad,
    required this.agirlik,
    this.tahmin,
    this.gercek,
  });

  final String id;
  final NotTuru tur;
  String ad;

  /// Eski sürümlerden kalan ağırlık alanı; şimdilik kullanılmıyor.
  double agirlik;
  double? tahmin;
  double? gercek;

  Map<String, dynamic> toJson() => {
        'id': id,
        'tur': tur.name,
        'ad': ad,
        'agirlik': agirlik,
        'tahmin': tahmin,
        'gercek': gercek,
      };

  factory NotKalemi.fromJson(Map<String, dynamic> j) => NotKalemi(
        id: j['id'] as String,
        tur: NotTuru.values.firstWhere((t) => t.name == j['tur'], orElse: () => NotTuru.quiz),
        ad: j['ad'] as String,
        agirlik: (j['agirlik'] as num).toDouble(),
        tahmin: (j['tahmin'] as num?)?.toDouble(),
        gercek: (j['gercek'] as num?)?.toDouble(),
      );
}

/// Bir not türünün (ör. Quiz) dersteki toplam ağırlığı ve beklenen adedi.
class TurAyari {
  TurAyari({this.agirlik, this.adet});

  /// Türün toplam yüzdesi (ör. 8 quiz toplam %20 → 20).
  double? agirlik;

  /// Dönem boyunca kaç tane olacağı (ör. 8). Boşsa girilen kalem sayısı kullanılır.
  int? adet;

  Map<String, dynamic> toJson() => {'agirlik': agirlik, 'adet': adet};

  factory TurAyari.fromJson(Map<String, dynamic> j) => TurAyari(
        agirlik: (j['agirlik'] as num?)?.toDouble(),
        adet: (j['adet'] as num?)?.toInt(),
      );
}

/// Ders ders not takibi. Sadece bu cihazda saklanır.
class NotDefteri extends ChangeNotifier {
  static const _anahtar = 'not_defteri_v1';
  static const _ayarAnahtari = 'not_turu_ayarlari_v1';
  final Map<String, List<NotKalemi>> _dersler = {};
  final Map<String, Map<NotTuru, TurAyari>> _ayarlar = {};

  TurAyari turAyari(String kod, NotTuru tur) =>
      _ayarlar[kod]?[tur] ?? TurAyari();

  /// Bu derste en az bir türe ağırlık verilmiş mi?
  bool agirlikliMi(String kod) =>
      (_ayarlar[kod]?.values ?? const <TurAyari>[]).any((a) => (a.agirlik ?? 0) > 0);

  double agirlikToplami(String kod) => (_ayarlar[kod]?.values ?? const <TurAyari>[])
      .fold<double>(0, (t, a) => t + (a.agirlik ?? 0));

  /// Ağırlık ve adetleri kaydeder; adet, girilmiş kalemden fazlaysa eksikler oluşturulur.
  Future<void> turAyarlariniKaydet(String kod, Map<NotTuru, TurAyari> yeni) async {
    _ayarlar[kod] = {
      for (final e in yeni.entries)
        if (e.value.agirlik != null || e.value.adet != null) e.key: e.value,
    };
    final liste = _dersler.putIfAbsent(kod, () => []);
    for (final e in yeni.entries) {
      final adet = e.value.adet ?? 0;
      var mevcut = liste.where((k) => k.tur == e.key).length;
      while (mevcut < adet) {
        mevcut++;
        final tekil = adet == 1;
        liste.add(NotKalemi(
          id: '${DateTime.now().microsecondsSinceEpoch}-${e.key.name}-$mevcut',
          tur: e.key,
          ad: tekil ? e.key.ad : '${e.key.ad} $mevcut',
          agirlik: 0,
        ));
      }
    }
    await _kaydet();
  }

  List<NotKalemi> kalemler(String kod) => List.unmodifiable(_dersler[kod] ?? const []);

  Future<void> yukle() async {
    final prefs = await SharedPreferences.getInstance();
    final ham = prefs.getString(_anahtar);
    if (ham != null) {
      _dersler.clear();
      (jsonDecode(ham) as Map<String, dynamic>).forEach((kod, liste) {
        _dersler[kod] = [
          for (final j in liste as List) NotKalemi.fromJson(j as Map<String, dynamic>),
        ];
      });
    }
    final ayarlar = prefs.getString(_ayarAnahtari);
    if (ayarlar != null) {
      _ayarlar.clear();
      (jsonDecode(ayarlar) as Map<String, dynamic>).forEach((kod, m) {
        _ayarlar[kod] = {
          for (final e in (m as Map<String, dynamic>).entries)
            for (final t in NotTuru.values)
              if (t.name == e.key) t: TurAyari.fromJson(e.value as Map<String, dynamic>),
        };
      });
    }
    notifyListeners();
  }

  /// Yeni kalem ekler; adı türüne göre numaralanır (Quiz 1, Quiz 2...).
  Future<void> ekle(String kod, NotTuru tur) async {
    final liste = _dersler.putIfAbsent(kod, () => []);
    final ayniTur = liste.where((k) => k.tur == tur).length;
    final tekil = tur == NotTuru.vize || tur == NotTuru.finalSinavi || tur == NotTuru.proje;
    liste.add(NotKalemi(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      tur: tur,
      ad: tekil && ayniTur == 0 ? tur.ad : '${tur.ad} ${ayniTur + 1}',
      agirlik: tur.varsayilanAgirlik,
    ));
    await _kaydet();
  }

  /// Kalem nesnesi yerinde değiştirildikten sonra çağrılır.
  Future<void> guncellendi() => _kaydet();

  Future<void> sil(String kod, String id) async {
    _dersler[kod]?.removeWhere((k) => k.id == id);
    await _kaydet();
  }

  /// Açıklanan notların ortalaması. Türlere ağırlık verilmişse ağırlıklı,
  /// verilmemişse düz ortalama. [tur] verilirse sadece o türün düz ortalaması.
  double? gercekOrtalama(String kod, [NotTuru? tur]) => tur != null || !agirlikliMi(kod)
      ? _ortalama(_filtre(kod, tur), (k) => k.gercek)
      : _agirlikli(kod, (k) => k.gercek);

  /// Tahmini ortalama: gerçek not varsa o, yoksa tahmin.
  double? tahminiOrtalama(String kod, [NotTuru? tur]) => tur != null || !agirlikliMi(kod)
      ? _ortalama(_filtre(kod, tur), (k) => k.gercek ?? k.tahmin)
      : _agirlikli(kod, (k) => k.gercek ?? k.tahmin);

  /// Her türün ortalaması türün ağırlığıyla çarpılır; notu olmayan türler hesaba girmez.
  double? _agirlikli(String kod, double? Function(NotKalemi) deger) {
    var agirlik = 0.0;
    var toplam = 0.0;
    for (final t in NotTuru.values) {
      final w = turAyari(kod, t).agirlik ?? 0;
      if (w <= 0) continue;
      final ort = _ortalama(_filtre(kod, t), deger);
      if (ort == null) continue;
      agirlik += w;
      toplam += w * ort;
    }
    return agirlik == 0 ? null : toplam / agirlik;
  }

  /// Ağırlıklar varken açıklanan notlardan toplanan puan (100 üzerinden).
  /// Her kalem, türünün ağırlığının adede bölünmüşü kadar değerlidir (8 quiz %20 → her biri %2,5).
  double? toplananPuan(String kod) {
    if (!agirlikliMi(kod)) return null;
    var puan = 0.0;
    var notVar = false;
    for (final t in NotTuru.values) {
      final ayar = turAyari(kod, t);
      final w = ayar.agirlik ?? 0;
      final liste = _filtre(kod, t);
      final adet = ayar.adet ?? liste.length;
      if (w <= 0 || adet == 0) continue;
      for (final k in liste.where((k) => k.gercek != null)) {
        puan += (w / adet) * k.gercek! / 100;
        notVar = true;
      }
    }
    return notVar ? puan : null;
  }

  List<NotKalemi> _filtre(String kod, NotTuru? tur) =>
      kalemler(kod).where((k) => tur == null || k.tur == tur).toList();

  static double? _ortalama(List<NotKalemi> liste, double? Function(NotKalemi) deger) {
    final degerler = liste.map(deger).whereType<double>().toList();
    if (degerler.isEmpty) return null;
    return degerler.reduce((a, b) => a + b) / degerler.length;
  }

  /// Hesap silinirken.
  Future<void> temizle() async {
    _dersler.clear();
    _ayarlar.clear();
    await _kaydet();
  }

  Future<void> _kaydet() async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _anahtar,
      jsonEncode(_dersler.map((k, v) => MapEntry(k, v.map((n) => n.toJson()).toList()))),
    );
    await prefs.setString(
      _ayarAnahtari,
      jsonEncode(_ayarlar.map(
          (kod, m) => MapEntry(kod, m.map((t, a) => MapEntry(t.name, a.toJson()))))),
    );
  }
}

final NotDefteri notDefteri = NotDefteri();

String notYaz(double? n) => n == null ? '–' : n.toStringAsFixed(1);
