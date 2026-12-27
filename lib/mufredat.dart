import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data.dart' show bolumAyari;
import 'mufredatlar.dart';

// Kaynak: eee.iyte.edu.tr "Eğitim Planı" PDF'leri (2023 ve 2026 planları).
// Kredisiz zorunlu dersler (staj, Türk dili, tarih, kariyer) kredi = 0 ama AKTS'li;
// bu yüzden ilerleme AKTS'ye göre hesaplanıyor.

/// Eğitim planındaki bir zorunlu ders.
class MufredatDersi {
  const MufredatDersi(this.kod, this.ad, this.kredi, this.akts, this.yariyil,
      {this.sadece, this.stajMi = false});

  final String kod;
  final String ad;
  final int kredi;
  final int akts;
  final int yariyil;

  /// null: herkes; 'vatandas': sadece T.C. uyruklular; 'yabanci': sadece yabancı uyruklular.
  final String? sadece;

  /// Staj (yaz stajı) dersi mi? EHM'de EE300/EE400.
  final bool stajMi;

  bool staj() => stajMi || kod == 'EE300' || kod == 'EE400';
}

/// Bir stajın durumu.
enum StajDurumu { yapilmadi, devamEdiyor, tamamlandi }

extension StajDurumuBilgi on StajDurumu {
  String get ad => switch (this) {
        StajDurumu.yapilmadi => 'Yapılmadı',
        StajDurumu.devamEdiyor => 'Devam ediyor',
        StajDurumu.tamamlandi => 'Tamamlandı',
      };
}

/// Seçmeli ders yuvası türleri (planlarda bu kimliklerle geçer).
const Map<String, String> kSecmeliAdlari = {
  'elektrik': 'Elektrik Mühendisliği seçmeli',
  'matFenMuh': 'Matematik / Fen / Mühendislik seçmeli',
  'teknik': 'Teknik seçmeli',
  'kisitli': 'Kısıtlı seçmeli',
  'teknikOlmayan': 'Teknik olmayan seçmeli',
  'zorunlu': 'Zorunlu seçmeli',
  'serbest': 'Serbest seçmeli',
  'bolum': 'Bölüm seçmeli',
  'diger': 'Seçmeli',
};

String secmeliAdi(String tur) => kSecmeliAdlari[tur] ?? 'Seçmeli';

class EgitimPlani {
  const EgitimPlani({
    required this.id,
    required this.ad,
    required this.zorunlular,
    required this.yuvaAkts,
    this.bolumId = 'ehm',
    this.girisYili = 0,
    this.kaynak = '',
    this.tasma = const {},
    this.secmeliListesi = const {},
  });

  final String id;
  final String ad;
  final List<MufredatDersi> zorunlular;

  /// Planın bölümü (data.dart'taki Bolum.id).
  final String bolumId;

  /// Bu yıl ve sonrasında girenlere uygulanır (0: en eski / tek plan).
  final int girisYili;

  /// Bölüm sitesindeki kaynak sayfa.
  final String kaynak;

  /// Her seçmeli türü için yuvaların AKTS'leri (yuva sayısı = liste uzunluğu, her yuva 3 kredi).
  /// Sıra, mezuniyet sayfasındaki sırayı belirler.
  final Map<String, List<int>> yuvaAkts;

  /// Bir türün fazlası başka türe sayılır (EHM: fazla Elektrik seçmelisi → Mat/Fen/Müh).
  final Map<String, String> tasma;

  /// Türe göre aranabilir seçmeli ders listesi: (kod, ad, kredi, akts).
  final Map<String, List<(String, String, int, int)>> secmeliListesi;

  int yuvaSayisi(String t) => yuvaAkts[t]?.length ?? 0;
  List<String> get secmeliTurleri => yuvaAkts.keys.toList();
}

const _ortak3ve4 = <MufredatDersi>[
  MufredatDersi('EE201', 'Devre Analizi I', 4, 7, 3),
  MufredatDersi('EE203', 'Elektrik Devreleri Laboratuvarı', 2, 4, 3),
  MufredatDersi('EE221', 'Modern Fizik Kavramları', 4, 7, 3),
  MufredatDersi('MATH241', 'Matematik III', 4, 5, 3),
  MufredatDersi('MATH255', 'Diferansiyel Denklemler', 4, 6, 3),
  MufredatDersi('TURK201', 'Türk Dili I', 0, 2, 3, sadece: 'vatandas'),
  MufredatDersi('HIST201', 'Atatürk İlkeleri ve İnkılap Tarihi I', 0, 2, 3, sadece: 'vatandas'),
  MufredatDersi('TURK203', 'Yabancılar için Türkçe I', 0, 2, 3, sadece: 'yabanci'),
  MufredatDersi('HIST203', 'Türk Devrim Tarihi I', 0, 2, 3, sadece: 'yabanci'),
  MufredatDersi('EE202', 'Devre Analizi II', 4, 7, 4),
  MufredatDersi('EE204', 'Elektrik Müh. için Bilimsel Programlama', 3, 5, 4),
  MufredatDersi('EE212', 'Elektronik I', 4, 6, 4),
  MufredatDersi('EE222', 'Elektromanyetik Teori I', 4, 6, 4),
  MufredatDersi('TURK202', 'Türk Dili II', 0, 2, 4, sadece: 'vatandas'),
  MufredatDersi('HIST202', 'Atatürk İlkeleri ve İnkılap Tarihi II', 0, 2, 4, sadece: 'vatandas'),
  MufredatDersi('TURK204', 'Yabancılar için Türkçe II', 0, 2, 4, sadece: 'yabanci'),
  MufredatDersi('HIST204', 'Türk Devrim Tarihi II', 0, 2, 4, sadece: 'yabanci'),
  MufredatDersi('EE313', 'Elektronik II', 4, 6, 5),
  MufredatDersi('EE315', 'Elektronik Laboratuvarı', 2, 3, 5),
  MufredatDersi('EE323', 'Elektromanyetik Teori II', 3, 5, 5),
  MufredatDersi('EE331', 'Sinyaller ve Sistemler', 4, 7, 5),
  MufredatDersi('EE333', 'Olasılık ve Rastgele Süreçlerin Temelleri', 4, 6, 5),
  MufredatDersi('EE300', 'Staj I', 0, 5, 5),
  MufredatDersi('EE316', 'Elektronik Tasarım Projesi', 3, 6, 6),
  MufredatDersi('EE342', 'Sayısal Sistem Tasarımı', 4, 7, 6),
  MufredatDersi('EE352', 'Haberleşme Sistemleri I', 4, 7, 6),
  MufredatDersi('EE362', 'Geri Beslemeli Kontrol Sistemleri', 4, 6, 6),
  MufredatDersi('EE451', 'Haberleşme Sistemleri II', 4, 7, 7),
  MufredatDersi('EE400', 'Staj II', 0, 5, 7),
];

const _yuvalar = <String, List<int>>{
  'elektrik': [6, 6, 6, 6, 6],
  'matFenMuh': [5, 6, 6, 6, 6],
  'teknikOlmayan': [3, 3],
};

const _ehmSecmeliListesi = {'elektrik': kElektrikSecmelileri, 'matFenMuh': kElektrikSecmelileri};
const _ehmKaynak = 'https://eee.iyte.edu.tr/';

const EgitimPlani kPlan2026 = EgitimPlani(
  id: '2026',
  ad: '2026 eğitim planı (148 kredi)',
  girisYili: 2025,
  kaynak: _ehmKaynak,
  tasma: {'elektrik': 'matFenMuh'},
  secmeliListesi: _ehmSecmeliListesi,
  yuvaAkts: _yuvalar,
  zorunlular: [
    MufredatDersi('EE101', 'Elektrik Mühendisliğine Giriş', 2, 2, 1),
    MufredatDersi('EE103', 'Programlamaya Giriş', 4, 6, 1),
    MufredatDersi('PHYS101', 'Genel Fizik I', 4, 5, 1),
    MufredatDersi('PHYS111', 'Genel Fizik Lab. I', 1, 2, 1),
    MufredatDersi('CHEM121', 'Genel Kimya I', 3, 5, 1),
    MufredatDersi('CHEM141', 'Genel Kimya Lab. I', 1, 2, 1),
    MufredatDersi('MATH141', 'Temel Analiz I', 4, 5, 1),
    MufredatDersi('ENG101', 'Okuma ve Yazma Becerileri I', 3, 3, 1),
    MufredatDersi('OHS101', 'İş Sağlığı ve Güvenliği I', 1, 1, 1),
    MufredatDersi('EE142', 'Mantıksal Tasarıma Giriş', 4, 7, 2),
    MufredatDersi('ENG102', 'Okuma ve Yazma Becerileri II', 3, 3, 2),
    MufredatDersi('PHYS102', 'Genel Fizik II', 4, 5, 2),
    MufredatDersi('PHYS112', 'Genel Fizik Lab. II', 1, 2, 2),
    MufredatDersi('MATH142', 'Temel Analiz II', 4, 6, 2),
    MufredatDersi('MATH265', 'Temel Doğrusal Cebir', 3, 4, 2),
    MufredatDersi('GCC101', 'Kariyer Planlama ve Geliştirme', 0, 2, 2),
    MufredatDersi('OHS102', 'İş Sağlığı ve Güvenliği II', 1, 1, 2),
    ..._ortak3ve4,
  ],
);

const EgitimPlani kPlan2023 = EgitimPlani(
  id: '2023',
  ad: '2023 eğitim planı (144 kredi)',
  kaynak: _ehmKaynak,
  tasma: {'elektrik': 'matFenMuh'},
  secmeliListesi: _ehmSecmeliListesi,
  yuvaAkts: _yuvalar,
  zorunlular: [
    MufredatDersi('EE101', 'Elektrik Mühendisliğine Giriş', 2, 2, 1),
    MufredatDersi('EE103', 'Programlamaya Giriş', 4, 6, 1),
    MufredatDersi('PHYS121', 'Genel Fizik I', 4, 7, 1),
    MufredatDersi('CHEM121', 'Genel Kimya I', 3, 5, 1),
    MufredatDersi('CHEM141', 'Genel Kimya Lab. I', 1, 2, 1),
    MufredatDersi('MATH141', 'Temel Analiz I', 4, 5, 1),
    MufredatDersi('ENG101', 'Okuma ve Yazma Becerileri I', 3, 3, 1),
    MufredatDersi('EE142', 'Mantıksal Tasarıma Giriş', 4, 7, 2),
    MufredatDersi('ENG102', 'Okuma ve Yazma Becerileri II', 3, 3, 2),
    MufredatDersi('PHYS122', 'Genel Fizik II', 4, 8, 2),
    MufredatDersi('MATH142', 'Temel Analiz II', 4, 6, 2),
    MufredatDersi('MATH265', 'Temel Doğrusal Cebir', 3, 4, 2),
    MufredatDersi('GCC101', 'Kariyer Planlama ve Geliştirme', 0, 2, 2),
    ..._ortak3ve4,
  ],
);

/// Bütün bölümlerin planları (EHM + mufredatlar.dart).
const List<EgitimPlani> kPlanlar = [kPlan2026, kPlan2023, ...kBolumPlanlari];

/// Bölümün planları, yeniden eskiye. Bölüm seçilmemişse EHM.
List<EgitimPlani> bolumPlanlari(String? bolumId) {
  final id = bolumId ?? 'ehm';
  return kPlanlar.where((p) => p.bolumId == id).toList()
    ..sort((a, b) => b.girisYili.compareTo(a.girisYili));
}

/// Elektrik Mühendisliği seçmeli ders listesi (2026 planı). (kod, ad, kredi, akts)
const List<(String, String, int, int)> kElektrikSecmelileri = [
  ('EE311', 'Sayısal Elektronik', 3, 6),
  ('EE334', 'Elektrik Mühendisleri için Sayısal Hesaplama', 3, 6),
  ('EE401', 'Yapay Sinir Ağları', 3, 6),
  ('EE402', 'Doğal Dil İşlemeye Giriş', 3, 6),
  ('EE411', 'Fotoniğin Temelleri', 3, 6),
  ('EE412', 'Optik Haberleşme', 3, 6),
  ('EE423', 'Antenler', 3, 6),
  ('EE425', 'Mikrodalga Mühendisliği', 3, 6),
  ('EE426', 'Mikrodalga ve Anten Ölçümlerine Giriş', 3, 6),
  ('EE430', 'Sistem Biyolojisine Giriş', 3, 6),
  ('EE431', 'Görüntü ve Video İşlemeye Giriş', 3, 6),
  ('EE432', 'Konuşma İşleme', 3, 6),
  ('EE433', 'Sayısal İşaret İşlemeye Giriş', 3, 6),
  ('EE434', 'Biyomedikal Sinyal İşleme', 3, 6),
  ('EE436', 'Sinyal İşleme ve Kontrolün Matematiksel Temelleri', 3, 6),
  ('EE440', 'Kablosuz Ağ Teknolojileri', 3, 6),
  ('EE442', 'Bilgisayar Ağları', 3, 6),
  ('EE443', 'Gömülü Sistemler', 4, 6),
  ('EE444', 'CMOS Tümleşik Devre Tasarımına Giriş', 3, 6),
  ('EE445', 'Eğitim Planı Destekleyici Alan Dersi', 3, 6),
  ('EE446', 'Gömülü Sistemler II', 4, 6),
  ('EE452', 'Sayısal Dalga Biçimi Kodlaması', 3, 6),
  ('EE453', 'Yazılım Tanımlı İletişim', 3, 6),
  ('MTH454', 'Otomotiv Elektroniği ve Yazılım Geliştirmeye Giriş', 3, 6),
  ('EE455', 'Kablosuz Haberleşmeye Giriş', 3, 6),
  ('EE457', 'Graf Teorisine Giriş ve Mühendislik Uygulamaları', 3, 6),
  ('EE461', 'Doğrusal Olmayan Kontrol Sistemleri', 3, 6),
  ('EE462', 'Optimal Kontrol', 3, 6),
  ('EE463', 'Robotiğe Giriş', 3, 6),
  ('EE464', 'Endüstriyel Otomasyon Sistemleri', 3, 6),
  ('EE465', 'Endüstriyel Güç Elektroniği', 3, 6),
  ('EE466', 'İleri Endüstriyel Güç Elektroniği', 4, 6),
  ('EE467', 'Sayısal Kontrol Sistemlerine Giriş', 3, 6),
  ('EE470', 'Yazılım Mühendisliğine Giriş', 3, 6),
  ('EE471', 'Yazılım Geliştirme Uygulamaları ve Teknolojileri', 3, 6),
  ('EE472', 'Doğrusal Olmayan Zaman Serileri Analizi', 3, 6),
  ('EE473', 'Mühendislik Uygulamaları için Veri Bilimi', 3, 6),
  ('EE474', 'Uydu Haberleşme Sistemlerine Giriş', 3, 6),
  ('EE491', 'Proje', 3, 6),
  ('EE492', 'Proje', 3, 6),
  ('EE499', 'Ortak Eğitim Dersi', 3, 10),
];

/// Kullanıcının verdiği bir seçmeli ders.
class VerilenSecmeli {
  VerilenSecmeli({required this.kod, required this.ad, required this.tur});

  final String kod;
  final String ad;

  /// Seçmeli türü (kSecmeliAdlari anahtarı).
  final String tur;

  Map<String, dynamic> toJson() => {'kod': kod, 'ad': ad, 'tur': tur};

  factory VerilenSecmeli.fromJson(Map<String, dynamic> j) => VerilenSecmeli(
        kod: j['kod'] as String,
        ad: j['ad'] as String,
        tur: (j['tur'] as String?) ?? 'diger',
      );
}

/// Kişisel profil ve verilen dersler. Sadece bu cihazda saklanır.
class Profil extends ChangeNotifier {
  static const _anahtar = 'profil_v1';

  String adSoyad = '';
  String numara = '';
  bool hazirlik = true;
  bool yabanci = false;

  /// Düzenli öğrenci (sınıf tekrarı/uzatma yok): sınıf numaradan otomatik hesaplanır.
  /// Kapalıysa kullanıcının seçtiği [elleSinif] geçerlidir.
  bool duzenli = true;

  /// Düzenli olmayan öğrencinin kendi seçtiği sınıf (0 = hazırlık).
  int? elleSinif;

  /// null: giriş yılına göre otomatik.
  String? planId;
  final Set<String> verilenZorunlular = {};
  final List<VerilenSecmeli> secmeliler = [];

  /// Şu an yapılmakta olan stajlar (tamamlananlar verilenZorunlular'da).
  final Set<String> devamEdenStajlar = {};

  StajDurumu stajDurumu(String kod) => verilenZorunlular.contains(kod)
      ? StajDurumu.tamamlandi
      : devamEdenStajlar.contains(kod)
          ? StajDurumu.devamEdiyor
          : StajDurumu.yapilmadi;

  Future<void> stajDurumuAyarla(String kod, StajDurumu durum) {
    verilenZorunlular.remove(kod);
    devamEdenStajlar.remove(kod);
    if (durum == StajDurumu.tamamlandi) verilenZorunlular.add(kod);
    if (durum == StajDurumu.devamEdiyor) devamEdenStajlar.add(kod);
    return kaydet();
  }

  /// Öğrenci numarasının ilk iki hanesi + 1992 = giriş yılı (ör. 30 → 2022, 28 → 2020).
  int? get girisYili {
    final n = numara.trim();
    if (n.length < 2 || int.tryParse(n.substring(0, 2)) == null) return null;
    final onEk = int.parse(n.substring(0, 2));
    if (onEk < 10 || onEk > 60) return null;
    return 1992 + onEk;
  }

  /// Akademik yıl Eylül'de başlar (Aralık 2026 → 2026, Mart 2027 → 2026).
  static int get _akademikYil {
    final simdi = DateTime.now();
    return simdi.month >= 9 ? simdi.year : simdi.year - 1;
  }

  /// Düzenli: hazırlık okuyan için giriş + 5, okumayan için giriş + 4.
  /// Düzenli değil: seçtiği sınıftan kalan yıllara göre (4. sınıf → bu akademik yılın sonu).
  int? get mezuniyetYili {
    if (!duzenli && elleSinif != null) {
      return _akademikYil + 1 + (4 - elleSinif!.clamp(0, 4)); // hazırlık (0) → 5 yıl sonra
    }
    return girisYili == null ? null : girisYili! + (hazirlik ? 5 : 4);
  }

  /// Numaradan otomatik hesaplanan sınıf (hazırlık yılı sınıf sayılmaz, 0 = hazırlık).
  int? get otomatikSinif {
    final g = girisYili;
    if (g == null) return null;
    final s = _akademikYil - g + 1 - (hazirlik ? 1 : 0);
    return s.clamp(0, 9);
  }

  /// Düzenli öğrencide otomatik, değilse kullanıcının seçtiği sınıf.
  int? get sinif => !duzenli && elleSinif != null ? elleSinif : otomatikSinif;

  /// Seçili bölümün planlarından: elle seçilen, yoksa giriş yılına uyan en yeni plan.
  EgitimPlani get plan {
    final planlar = bolumPlanlari(bolumAyari.secili?.id);
    if (planlar.isEmpty) return kPlan2026;
    for (final p in planlar) {
      if (p.id == planId) return p;
    }
    final g = girisYili;
    if (g == null) return planlar.first;
    for (final p in planlar) {
      if (p.girisYili <= g) return p;
    }
    return planlar.last;
  }

  /// Bu öğrenci için geçerli zorunlu dersler (uyruğa göre Türk dili/tarih).
  List<MufredatDersi> get zorunlular => plan.zorunlular
      .where((d) => d.sadece == null || d.sadece == (yabanci ? 'yabanci' : 'vatandas'))
      .toList();

  Future<void> yukle() async {
    final prefs = await SharedPreferences.getInstance();
    final ham = prefs.getString(_anahtar);
    if (ham == null) return;
    final j = jsonDecode(ham) as Map<String, dynamic>;
    adSoyad = (j['adSoyad'] ?? '') as String;
    numara = (j['numara'] ?? '') as String;
    hazirlik = (j['hazirlik'] ?? true) as bool;
    yabanci = (j['yabanci'] ?? false) as bool;
    duzenli = (j['duzenli'] ?? true) as bool;
    elleSinif = (j['elleSinif'] as num?)?.toInt();
    planId = j['planId'] as String?;
    verilenZorunlular
      ..clear()
      ..addAll(List<String>.from((j['verilenZorunlular'] ?? const []) as List));
    secmeliler
      ..clear()
      ..addAll([
        for (final s in (j['secmeliler'] ?? const []) as List)
          VerilenSecmeli.fromJson(s as Map<String, dynamic>),
      ]);
    devamEdenStajlar
      ..clear()
      ..addAll(List<String>.from((j['devamEdenStajlar'] ?? const []) as List));
    notifyListeners();
  }

  Future<void> kaydet() async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _anahtar,
      jsonEncode({
        'adSoyad': adSoyad,
        'numara': numara,
        'hazirlik': hazirlik,
        'yabanci': yabanci,
        'duzenli': duzenli,
        'elleSinif': elleSinif,
        'planId': planId,
        'verilenZorunlular': verilenZorunlular.toList(),
        'secmeliler': secmeliler.map((s) => s.toJson()).toList(),
        'devamEdenStajlar': devamEdenStajlar.toList(),
      }),
    );
  }

  Future<void> zorunluIsaretle(String kod, bool verildi) {
    verildi ? verilenZorunlular.add(kod) : verilenZorunlular.remove(kod);
    if (verildi) devamEdenStajlar.remove(kod);
    return kaydet();
  }

  Future<void> temizle() async {
    adSoyad = '';
    numara = '';
    hazirlik = true;
    yabanci = false;
    duzenli = true;
    elleSinif = null;
    planId = null;
    verilenZorunlular.clear();
    secmeliler.clear();
    devamEdenStajlar.clear();
    await kaydet();
  }
}

final Profil profil = Profil();

/// Bir ilerleme kalemi: kaç tanesi tamam, kaç tane gerekli.
class Ilerleme {
  const Ilerleme(this.tamam, this.gerekli);
  final int tamam;
  final int gerekli;
  double get oran => gerekli == 0 ? 1 : (tamam / gerekli).clamp(0, 1).toDouble();
}

/// Mezuniyet durumu. Ana yüzde AKTS'ye göre: kredisiz zorunlu dersler de sayılsın diye.
class MezuniyetDurumu {
  MezuniyetDurumu(Profil p) {
    final plan = p.plan;
    final zorunlular = p.zorunlular;
    final dersler = zorunlular.where((d) => !d.staj()).toList();
    final stajlar = zorunlular.where((d) => d.staj()).toList();
    bool verildi(MufredatDersi d) => p.verilenZorunlular.contains(d.kod);

    zorunlu = Ilerleme(dersler.where(verildi).length, dersler.length);
    staj = Ilerleme(stajlar.where(verildi).length, stajlar.length);
    stajDevam = stajlar.where((d) => p.devamEdenStajlar.contains(d.kod)).length;

    var aktsTamam = zorunlular.where(verildi).fold<int>(0, (t, d) => t + d.akts);
    var aktsToplam = zorunlular.fold<int>(0, (t, d) => t + d.akts);
    var krediTamam = zorunlular.where(verildi).fold<int>(0, (t, d) => t + d.kredi);
    var krediToplam = zorunlular.fold<int>(0, (t, d) => t + d.kredi);

    // Seçmeli yuvaları. Bir türün fazlası planın `tasma` kuralına göre başka türe sayılır
    // (EHM: fazla Elektrik seçmelisi Mat/Fen/Müh yuvasına).
    final sayilar = <String, int>{
      for (final t in plan.secmeliTurleri) t: p.secmeliler.where((s) => s.tur == t).length,
    };
    final dolu = <String, int>{};
    for (final t in plan.secmeliTurleri) {
      dolu[t] = sayilar[t]!.clamp(0, plan.yuvaSayisi(t));
    }
    plan.tasma.forEach((kaynak, hedef) {
      if (!dolu.containsKey(kaynak) || !dolu.containsKey(hedef)) return;
      final fazla = sayilar[kaynak]! - dolu[kaynak]!;
      dolu[hedef] = (sayilar[hedef]! + fazla).clamp(0, plan.yuvaSayisi(hedef));
    });
    secmeli = {
      for (final t in plan.secmeliTurleri) t: Ilerleme(dolu[t]!, plan.yuvaSayisi(t)),
    };
    for (final t in plan.secmeliTurleri) {
      final yuvalar = plan.yuvaAkts[t]!;
      aktsToplam += yuvalar.fold<int>(0, (x, a) => x + a);
      aktsTamam += yuvalar.take(dolu[t]!).fold<int>(0, (x, a) => x + a);
      krediToplam += 3 * yuvalar.length;
      krediTamam += 3 * dolu[t]!;
    }
    akts = Ilerleme(aktsTamam, aktsToplam);
    kredi = Ilerleme(krediTamam, krediToplam);
  }

  late final Ilerleme zorunlu;
  late final Ilerleme staj;

  /// Şu an devam eden staj sayısı (henüz tamamlanmış sayılmaz).
  late final int stajDevam;
  /// Seçmeli türüne göre ilerleme (planın sırasıyla).
  late final Map<String, Ilerleme> secmeli;

  Ilerleme get secmeliToplam => Ilerleme(
        secmeli.values.fold(0, (t, i) => t + i.tamam),
        secmeli.values.fold(0, (t, i) => t + i.gerekli),
      );
  late final Ilerleme akts;
  late final Ilerleme kredi;

  double get yuzde => akts.oran * 100;
}
