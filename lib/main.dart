import 'package:flutter/material.dart' hide Text;
import 'package:flutter_localizations/flutter_localizations.dart';

import 'ceviri.dart';
import 'backend.dart';
import 'backend_django.dart';
import 'bildirim.dart';
import 'bolum.dart';
import 'data.dart';
import 'havuz_deposu.dart';
import 'yedek.dart';
import 'hazirlik.dart';
import 'dogrulama.dart';
import 'giris.dart';
import 'giris_django.dart';
import 'home.dart';
import 'mufredat.dart';
import 'syllabus.dart';

/// DEMO sürümü: internet ve Firebase gerekmez.
/// Firebase'li sürüme geçmek için README'deki "Firebase sürümüne geçiş" bölümüne bak.
const String kVeriKatmani = String.fromEnvironment('BACKEND', defaultValue: 'demo');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Veri katmanı: --dart-define=BACKEND=django ile Django sunucusu, verilmezse demo (cihaz belleği).
  if (kVeriKatmani == 'django') {
    final django = DjangoBackend();
    await django.baslat();
    backend = django;
    girisSayfasiOlustur = () => DjangoGirisEkrani(backend: django);
  } else {
    final demo = DemoBackend();
    await demo.baslat();
    backend = demo;
    girisSayfasiOlustur = () => DemoGirisEkrani(demo: demo);
  }
  await havuzDeposu.baslat();
  final secimler = Secimler();
  await temaAyari.yukle();
  await dilAyari.yukle();
  await bolumAyari.yukle();
  // Her bölümün (ve hazırlığın) programı ayrı; hazırlıkta saat düzeni de farklı.
  await programAlaniniGuncelle(secimler);
  bolumAyari.addListener(() => programAlaniniGuncelle(secimler));
  await notDefteri.yukle();
  await syllabusDeposu.yukle();
  await profil.yukle();
  await kisiselNotlar.yukle();
  await engelListesi.yukle();
  await bildirimler.baslat();
  // Giriş sadece ortak kayıtlara katkı yaparken istenir.
  runApp(DersAsistani(secimler: secimler));
  // Okul e-postasıyla giriş yapmışsa veriler hesaba yedeklenir (yedek.dart).
  WidgetsBinding.instance.addPostFrameCallback((_) => yedeklemeyiBaslat(secimler));
  havuzDeposu.uzaktanGuncelle(); // arka planda; yeni havuz gelirse ekran kendini yeniler
}

class DersAsistani extends StatelessWidget {
  const DersAsistani({
    super.key,
    required this.secimler,
  });

  final Secimler secimler;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([temaAyari, bolumAyari, dilAyari]),
      builder: (context, _) => _uygulama(),
    );
  }

  Widget _uygulama() {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: backend.demoModu ? 'Ders Asistanı (demo)' : 'Ders Asistanı',
      debugShowCheckedModeBanner: false,
      // Her bölümün kendi rengi var (Bolum.renk).
      theme: ThemeData(
        colorSchemeSeed: bolumAyari.secili?.renk ?? Colors.indigo,
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: bolumAyari.secili?.renk ?? Colors.indigo,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      themeMode: temaAyari.mod,
      locale: dilAyari.locale,
      supportedLocales: const [Locale('tr'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => backend.demoModu
          ? Banner(message: 'DEMO', location: BannerLocation.topEnd, child: child!)
          : child!,
      // Giriş ekranı yok: bölüm seçilmemişse bölüm seçme, aksi halde ana ekran.
      home: ListenableBuilder(
        listenable: Listenable.merge([bolumAyari, havuzDeposu]),
        builder: (context, _) => anaSayfaSec(
          havuzlar: havuzDeposu.havuzlar,
          bolumHavuzu: havuzDeposu.havuz,
          bolumSec: (h) => BolumSecEkrani(havuzlar: h),
          anaEkran: (key, havuz) => AnaEkran(key: key, havuz: havuz, secimler: secimler),
        ),
      ),
    );
  }
}
