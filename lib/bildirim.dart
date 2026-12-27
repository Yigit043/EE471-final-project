import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzveri;
import 'package:timezone/timezone.dart' as tz;

import 'ceviri.dart';
import 'backend.dart';
import 'data.dart';
import 'onay_sayfasi.dart';

/// Bildirime dokununca sayfa açabilmek için (main.dart'taki MaterialApp'e verilir).
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// Hatırlatma bildirimleri. Kurallar:
/// - Kesinleşmiş kayıtlar + senin girdiğin/onayladığın kayıtlar (başkasının onaysız
///   kaydı sahte olabilir, panik yaratmasın).
/// - Sınav: 1 hafta önce (akşam 19:00) + önceki akşam 19:00.
/// - Ödev: teslimden tam 2 gün (48 saat) önce.
/// - Etkinlik ve kişisel not: önceki akşam 19:00.
///   Aynı akşama düşen sınav/etkinlik/not hatırlatmaları tek bildirimde birleşir.
/// - Lab: her hafta önceki akşam 19:00 + lab başlamadan 3 saat önce
///   (sabah 07:00'den önceye düşerse 07:00'de).
/// - Duyurular için bildirim yok.
/// Bildirimler telefonda zamanlanır, internet gerekmez. Web'de (Chrome) çalışmaz.

enum BildirimTuru { sinav, odev, etkinlik, lab, kisisel, onay }

extension BildirimTuruBilgi on BildirimTuru {
  String get baslik => switch (this) {
        BildirimTuru.sinav => 'Sınavlar',
        BildirimTuru.odev => 'Ödevler',
        BildirimTuru.etkinlik => 'Etkinlikler',
        BildirimTuru.lab => 'Lab saatleri',
        BildirimTuru.kisisel => 'Kişisel notlarım',
        BildirimTuru.onay => 'Onay istekleri',
      };

  String get aciklama => switch (this) {
        BildirimTuru.sinav => '1 hafta önce ve önceki akşam 19:00',
        BildirimTuru.odev => 'Teslimden 2 gün önce',
        BildirimTuru.etkinlik => 'Önceki akşam 19:00',
        BildirimTuru.lab => 'Her hafta önceki akşam 19:00 ve 3 saat önce',
        BildirimTuru.kisisel => 'Önceki akşam 19:00',
        BildirimTuru.onay => 'Derslerine yeni kayıt eklenince "gerçek mi?" sorusu',
      };

  IconData get ikon => switch (this) {
        BildirimTuru.sinav => Icons.quiz_outlined,
        BildirimTuru.odev => Icons.assignment_outlined,
        BildirimTuru.etkinlik => Icons.event_outlined,
        BildirimTuru.lab => Icons.science_outlined,
        BildirimTuru.kisisel => Icons.sticky_note_2_outlined,
        BildirimTuru.onay => Icons.how_to_vote_outlined,
      };
}

class _Plan {
  _Plan(this.zaman, this.baslik, this.govde, {this.haftalik = false});
  final DateTime zaman;
  final String baslik;
  final String govde;
  final bool haftalik;
}

class Bildirimler extends ChangeNotifier {
  static const _ayarAnahtari = 'bildirim_ayarlari_v1';
  static const _izinAnahtari = 'bildirim_izni_soruldu';
  static const _enFazla = 40; // aynı anda bekleyen en fazla bildirim

  final _eklenti = FlutterLocalNotificationsPlugin();
  final Map<BildirimTuru, bool> _acik = {for (final t in BildirimTuru.values) t: true};
  bool _hazir = false;
  Timer? _gecikme;

  /// Bildirimler sadece Android telefonda çalışır (Chrome'da test ederken kapalı).
  bool get destekleniyor => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool acikMi(BildirimTuru t) => _acik[t] ?? true;

  /// arkaPlanYaniti: bildirimdeki "Evet, gerçek / Böyle bir şey yok" düğmesine uygulama
  /// kapalıyken basılınca çalışan fonksiyon (Firebase sürümü verir, demoda yok).
  Future<void> baslat({DidReceiveBackgroundNotificationResponseCallback? arkaPlanYaniti}) async {
    final prefs = await SharedPreferences.getInstance();
    final kayitli = prefs.getStringList(_ayarAnahtari);
    if (kayitli != null) {
      for (final t in BildirimTuru.values) {
        _acik[t] = !kayitli.contains('-${t.name}');
      }
    }
    if (!destekleniyor) return;
    try {
      tzveri.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Europe/Istanbul'));
      await _eklenti.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
        onDidReceiveNotificationResponse: _yanit,
        onDidReceiveBackgroundNotificationResponse: arkaPlanYaniti,
      );
      _hazir = true;
    } catch (e) {
      debugPrint('Bildirimler başlatılamadı: $e');
    }
  }

  Future<void> ayarla(BildirimTuru t, bool acik) async {
    _acik[t] = acik;
    notifyListeners(); // AnaEkran dinliyor, bildirimleri yeniden kurar
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_ayarAnahtari, [
      for (final e in _acik.entries)
        if (!e.value) '-${e.key.name}',
    ]);
  }

  /// Android 13+ bildirim izni. Uygulama ilk açıldığında bir kez sorulur.
  Future<void> ilkKezIzinIste() async {
    if (!_hazir) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_izinAnahtari) ?? false) return;
    await prefs.setBool(_izinAnahtari, true);
    await izinIste();
  }

  Future<bool> izinIste() async {
    if (!_hazir) return false;
    final android = _eklenti
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  Future<void> testGonder() async {
    if (!_hazir) return;
    await izinIste();
    await _eklenti.show(
      id: 1,
      title: cevir('Ders Asistanı'),
      body: cevir('Bildirimler çalışıyor. Yaklaşan sınav ve ödevlerini böyle hatırlatacağım.'),
      notificationDetails: _detay(cevir('Bildirimler çalışıyor.')),
    );
  }

  // ------------------------------------------------------------ onay istekleri

  static int _onayId(String kayitId) => 500000 + (kayitId.hashCode & 0xFFFFF);

  /// "EE333 dersine bir ödev eklendi. Gerçek mi?" bildirimi. Kimin eklediği yazmaz.
  Future<void> onayIstegiGoster({
    required String kayitId,
    required String dersKodu,
    required String turAdi,
    required String baslik,
    String tarih = '',
  }) async {
    if (!_hazir || !acikMi(BildirimTuru.onay)) return;
    final zaman = DateTime.tryParse(tarih)?.toLocal();
    final govde = [
      if (baslik.isNotEmpty) '"$baslik"',
      if (zaman != null) tarihYaz(zaman),
      cevir('Böyle bir $turAdi gerçekten var mı?'),
    ].join(' · ');
    await _eklenti.show(
      id: _onayId(kayitId),
      title: cevir('$dersKodu dersine bir $turAdi eklendi'),
      body: govde,
      payload: 'onay:$kayitId',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'onay_istekleri',
          cevir('Onay istekleri'),
          channelDescription:
              cevir('Derslerine yeni bir ödev/sınav eklenince gerçek olup olmadığı sorulur'),
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          styleInformation: BigTextStyleInformation(govde),
          actions: [
            AndroidNotificationAction('onayla', cevir('Evet, gerçek'), cancelNotification: true),
            AndroidNotificationAction('itiraz', cevir('Böyle bir şey yok'),
                cancelNotification: true),
          ],
        ),
      ),
    );
  }

  /// Uygulama açıkken bildirime/düğmeye basılınca.
  void _yanit(NotificationResponse r) => _yanitiIsle(r.payload, r.actionId);

  /// Uygulama, bir onay bildirimine dokunularak açıldıysa ilgili sayfayı aç (AnaEkran çağırır).
  Future<void> acilisBildiriminiIsle() async {
    if (!_hazir) return;
    final d = await _eklenti.getNotificationAppLaunchDetails();
    final r = d?.notificationResponse;
    if (d?.didNotificationLaunchApp == true && r != null) _yanitiIsle(r.payload, r.actionId);
  }

  Future<void> _yanitiIsle(String? payload, String? eylem) async {
    if (payload == null || !payload.startsWith('onay:')) return;
    final kayitId = payload.substring(5);
    try {
      if (eylem == 'onayla' && backend.dogrulandi) {
        await backend.onayla(kayitId);
        return;
      }
      if (eylem == 'itiraz' && backend.dogrulandi) {
        await backend.itirazEt(kayitId);
        return;
      }
    } catch (e) {
      debugPrint('Oy verilemedi: $e');
    }
    // Bildirimin kendisine dokunuldu (ya da giriş gerekiyor): onay sayfasını aç.
    navigatorKey.currentState?.push(
      MaterialPageRoute<void>(builder: (_) => KayitOnaySayfasi(kayitId: kayitId)),
    );
  }

  Future<void> hepsiniIptal() async {
    _gecikme?.cancel();
    if (_hazir) await _eklenti.cancelAll();
  }

  /// Veri her değiştiğinde çağrılır; peş peşe gelen değişiklikleri 2 sn bekleyip birleştirir.
  void planla({
    required List<Kayit> kayitlar,
    required DersHavuzu havuz,
    required Secimler secimler,
  }) {
    if (!_hazir) return;
    _gecikme?.cancel();
    _gecikme = Timer(const Duration(seconds: 2), () {
      _kur(kayitlar, havuz, secimler).catchError((Object e) {
        debugPrint('Bildirimler kurulamadı: $e');
      });
    });
  }

  BildirimTuru? _turu(Kayit k) => switch (k.tur) {
        KayitTuru.sinav => BildirimTuru.sinav,
        KayitTuru.odev => BildirimTuru.odev,
        KayitTuru.etkinlik => BildirimTuru.etkinlik,
        KayitTuru.kisisel => BildirimTuru.kisisel,
        KayitTuru.duyuru => null,
      };

  static const _aksamSaati = 19; // önceki akşam hatırlatmalarının saati

  static String _satir(Kayit k) {
    final ders = k.dersKodu.isEmpty ? '' : '${k.dersKodu} ';
    final saat = k.tur == KayitTuru.etkinlik ? '' : ' (${saatMetni(k.tarih)})';
    return '• $ders${k.baslik}$saat';
  }

  static String _dersOnEki(Kayit k) => k.dersKodu.isEmpty ? '' : '${k.dersKodu} · ';

  /// Bir günün bir önceki akşamı, 19:00.
  static DateTime _oncekiAksam(DateTime gun) =>
      gunBasi(gun).subtract(const Duration(days: 1)).add(const Duration(hours: _aksamSaati));

  Future<void> _kur(List<Kayit> kayitlar, DersHavuzu havuz, Secimler secimler) async {
    // Sadece zamanlanmış hatırlatmaları sil; paneldeki onay soruları (500000+) kalsın.
    for (final b in await _eklenti.pendingNotificationRequests()) {
      if (b.id < 500000) await _eklenti.cancel(id: b.id);
    }
    final simdi = DateTime.now();
    // Sınavın 1 hafta önceki hatırlatması için 5 hafta ileriye bakıyoruz;
    // uygulama her açıldığında ve veri değiştiğinde liste yeniden kurulur.
    final ufuk = simdi.add(const Duration(days: 35));
    final planlar = <_Plan>[];

    final ilgili = kayitlar.where((k) {
      final t = _turu(k);
      return t != null &&
          acikMi(t) &&
          // Kesinleşmiş ya da senin girdiğin/onayladığın kayıtlar (senin programındadır).
          (k.durum == KayitDurumu.kesin ||
              (k.durum == KayitDurumu.bekliyor && k.onaylayanlar.contains(backend.uid))) &&
          k.tarih.isAfter(simdi) &&
          k.tarih.isBefore(ufuk);
    }).toList()
      ..sort((a, b) => a.tarih.compareTo(b.tarih));

    // 1) Önceki akşam 19:00: sınav, etkinlik ve kişisel notlar (ödev hariç).
    //    Aynı güne düşenler tek bildirimde.
    final gunler = <DateTime, List<Kayit>>{};
    for (final k in ilgili.where((k) => k.tur != KayitTuru.odev)) {
      gunler.putIfAbsent(gunBasi(k.tarih), () => []).add(k);
    }
    for (final e in gunler.entries) {
      final zaman = _oncekiAksam(e.key);
      if (!zaman.isAfter(simdi)) continue;
      final liste = e.value;
      final sinav = liste.where((k) => k.tur == KayitTuru.sinav).length;
      final etkinlik = liste.where((k) => k.tur == KayitTuru.etkinlik).length;
      final not = liste.length - sinav - etkinlik;
      final parcalar = [
        if (sinav > 0) cevir('$sinav sınav'),
        if (etkinlik > 0) cevir('$etkinlik etkinlik'),
        if (not > 0) cevir('$not not'),
      ];
      planlar.add(_Plan(
        zaman,
        'Yarın: ${parcalar.join(', ')}',
        liste.map(_satir).join('\n'),
      ));
    }

    // 2) Sınav: 1 hafta önce, akşam 19:00.
    for (final k in ilgili.where((k) => k.tur == KayitTuru.sinav)) {
      final zaman = _oncekiAksam(k.tarih).subtract(const Duration(days: 6));
      if (!zaman.isAfter(simdi)) continue;
      planlar.add(_Plan(
        zaman,
        '1 hafta sonra: ${_dersOnEki(k)}${k.baslik}',
        '${tarihYaz(k.tarih)}. Çalışmaya başlamak için iyi bir zaman.',
      ));
    }

    // 3) Ödev: teslimden tam 2 gün önce.
    for (final k in ilgili.where((k) => k.tur == KayitTuru.odev)) {
      final zaman = k.tarih.subtract(const Duration(days: 2));
      if (!zaman.isAfter(simdi)) continue;
      planlar.add(_Plan(
        zaman,
        '2 gün kaldı: ${_dersOnEki(k)}${k.baslik}',
        'Teslim: ${tarihYaz(k.tarih)}',
      ));
    }

    planlar.sort((a, b) => a.zaman.compareTo(b.zaman));
    var id = 1000;
    for (final p in planlar.take(_enFazla)) {
      await _zamanla(id++, p);
    }

    // 4) Lab: her hafta tekrar eder.
    if (acikMi(BildirimTuru.lab)) {
      var labId = 100;
      for (final p in _labPlanlari(havuz, secimler, simdi)) {
        await _zamanla(labId++, p);
      }
    }
  }

  /// Verilen gün (1=Pzt … 7=Paz) ve saatin şu andan sonraki ilk tekrarı.
  static DateTime _sonrakiTekrar(DateTime simdi, int gun, int saat, int dakika) {
    var t = DateTime(simdi.year, simdi.month, simdi.day, saat, dakika);
    t = t.add(Duration(days: (gun - t.weekday + 7) % 7));
    if (!t.isAfter(simdi)) t = t.add(const Duration(days: 7));
    return t;
  }

  List<_Plan> _labPlanlari(DersHavuzu havuz, Secimler secimler, DateTime simdi) {
    final planlar = <_Plan>[];
    for (final kod in secimler.dersKodlari) {
      final ders = havuz.bul(kod);
      if (ders == null || ders.lab.isEmpty) continue;
      final labHucreleri = secimler.saatler(kod).intersection(ders.lab);
      for (final h in labHucreleri) {
        final p = h.split('-');
        final gun = int.parse(p[0]);
        final no = int.parse(p[1]);
        // Sadece lab bloğunun ilk saati için (bir önceki ders saati de lab ise atla).
        if (labHucreleri.contains(hucreAnahtari(gun, no - 1))) continue;
        final basMetni = dilim(no).bas;
        final bas = basMetni.split(':');
        final basDk = int.parse(bas[0]) * 60 + int.parse(bas[1]);

        // a) Önceki akşam 19:00 (Pazartesi lab'ı için Pazar akşamı).
        final oncekiGun = gun == 1 ? 7 : gun - 1;
        planlar.add(_Plan(
          _sonrakiTekrar(simdi, oncekiGun, _aksamSaati, 0),
          'Yarın $kod lab $basMetni\'te',
          '${ders.ad} laboratuvarı yarın. Prelab ya da hazırlık varsa unutma.',
          haftalik: true,
        ));

        // b) 3 saat önce; sabah 07:00'den önceye düşerse 07:00.
        final hatirlatmaDk = (basDk - 180) < 7 * 60 ? 7 * 60 : basDk - 180;
        final kalanDk = basDk - hatirlatmaDk;
        final kalan = kalanDk % 60 == 0
            ? cevir('${kalanDk ~/ 60} saat')
            : cevir('${kalanDk ~/ 60} saat ${kalanDk % 60} dakika');
        planlar.add(_Plan(
          _sonrakiTekrar(simdi, gun, hatirlatmaDk ~/ 60, hatirlatmaDk % 60),
          '$kod lab bugün $basMetni\'te',
          '${ders.ad} laboratuvarına $kalan var.',
          haftalik: true,
        ));
      }
    }
    return planlar;
  }

  NotificationDetails _detay(String govde, {bool lab = false}) => NotificationDetails(
        android: AndroidNotificationDetails(
          lab ? 'lab_hatirlatma' : 'hatirlatma',
          cevir(lab ? 'Lab hatırlatmaları' : 'Sınav ve ödev hatırlatmaları'),
          channelDescription: cevir(lab
              ? 'Haftalık lab hatırlatmaları (önceki akşam ve 3 saat önce)'
              : 'Kesinleşmiş sınav, ödev ve etkinlik hatırlatmaları'),
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          styleInformation: BigTextStyleInformation(govde),
        ),
      );

  Future<void> _zamanla(int id, _Plan p) => _eklenti.zonedSchedule(
        id: id,
        title: cevir(p.baslik),
        body: cevir(p.govde),
        scheduledDate: tz.TZDateTime.from(p.zaman, tz.local),
        notificationDetails: _detay(cevir(p.govde), lab: p.haftalik),
        // Tam saniyesinde olması gerekmiyor; böylece "kesin alarm" izni de istemiyoruz.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: p.haftalik ? DateTimeComponents.dayOfWeekAndTime : null,
      );
}

final Bildirimler bildirimler = Bildirimler();

// ------------------------------------------------------------- ayarlar sayfası

class BildirimAyarlariSayfasi extends StatelessWidget {
  const BildirimAyarlariSayfasi({super.key});

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Bildirimler')),
      body: ListenableBuilder(
        listenable: bildirimler,
        builder: (context, _) => ListView(
          children: [
            if (!bildirimler.destekleniyor)
              Card(
                margin: const EdgeInsets.all(12),
                color: tema.colorScheme.secondaryContainer,
                child: const ListTile(
                  leading: Icon(Icons.phone_android),
                  title: Text('Bildirimler sadece telefonda çalışır'),
                  subtitle: Text('Ayarların kaydedilir; uygulamayı telefona kurduğunda geçerli olur.'),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                'Hatırlatmalar kesinleşmiş kayıtlar ve senin girdiğin ya da onayladığın kayıtlar için '
                'gelir. Başkalarının girdiği onaysız kayıtlar sahte olabileceği için hatırlatılmaz.',
                style: tema.textTheme.bodySmall,
              ),
            ),
            for (final t in BildirimTuru.values)
              SwitchListTile(
                secondary: Icon(t.ikon),
                title: Text(t.baslik),
                subtitle: Text(t.aciklama),
                value: bildirimler.acikMi(t),
                onChanged: (v) => bildirimler.ayarla(t, v),
              ),
            const Divider(),
            ListTile(
              enabled: bildirimler.destekleniyor,
              leading: const Icon(Icons.notifications_active_outlined),
              title: const Text('Deneme bildirimi gönder'),
              subtitle: const Text('Bildirimlerin telefonda göründüğünü kontrol et'),
              onTap: bildirimler.testGonder,
            ),
          ],
        ),
      ),
    );
  }
}
