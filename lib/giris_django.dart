import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import 'backend_django.dart';
import 'ceviri.dart';
import 'data.dart';
import 'desen.dart';
import 'dogrulama.dart';
import 'home.dart' show gizlilikGoster, kosullariGoster, TemaAnahtari;

enum _Adim { giris, kayit, kod }

/// Gerçek öğrenci doğrulaması: kayıt / giriş, ardından okul e-postasına gelen 6 haneli kod.
/// Ödev eklerken ya da onaylarken açılır; doğrulama bitince kendini kapatır.
class DjangoGirisEkrani extends StatefulWidget {
  const DjangoGirisEkrani({super.key, required this.backend});

  final DjangoBackend backend;

  @override
  State<DjangoGirisEkrani> createState() => _DjangoGirisEkraniState();
}

class _DjangoGirisEkraniState extends State<DjangoGirisEkrani> {
  final _eposta = TextEditingController();
  final _sifre = TextEditingController();
  final _kod = TextEditingController();
  _Adim _adim = _Adim.giris;
  bool _kosullarKabul = false;
  bool _bekliyor = false;
  String? _hata;
  String? _bilgi;

  // "Kodu tekrar gönder" için bekleme (spam olmasın)
  int _kalanSaniye = 0;
  Timer? _sayac;

  @override
  void dispose() {
    _eposta.dispose();
    _sifre.dispose();
    _kod.dispose();
    _sayac?.cancel();
    super.dispose();
  }

  String get _epostaMetni => _eposta.text.trim().toLowerCase();

  void _sayaciBaslat() {
    _sayac?.cancel();
    setState(() => _kalanSaniye = 60);
    _sayac = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _kalanSaniye--);
      if (_kalanSaniye <= 0) t.cancel();
    });
  }

  Future<void> _calistir(Future<void> Function() is_) async {
    setState(() {
      _bekliyor = true;
      _hata = null;
    });
    try {
      await is_();
    } on SunucuHatasi catch (e) {
      if (e.dogrulamaGerekli && _adim == _Adim.giris) {
        // Şifre doğru ama hesap doğrulanmamış: sunucu yeni kod gönderdi.
        setState(() {
          _adim = _Adim.kod;
          _bilgi = e.mesaj;
        });
        _sayaciBaslat();
      } else {
        setState(() => _hata = e.mesaj);
      }
    } catch (e) {
      setState(() => _hata = '$e');
    } finally {
      if (mounted) setState(() => _bekliyor = false);
    }
  }

  Future<void> _gonder() async {
    if (_adim == _Adim.kod) {
      final kod = _kod.text.trim();
      if (kod.length != 6) {
        setState(() => _hata = 'Kod 6 haneli olmalı.');
        return;
      }
      await _calistir(() async {
        await widget.backend.dogrula(_epostaMetni, kod);
        if (mounted) Navigator.of(context).pop();
      });
      return;
    }
    if (!epostaKabulEdilir(_epostaMetni)) {
      setState(() => _hata = 'Okul e-posta adresinle giriş yapmalısın (…@iyte.edu.tr).');
      return;
    }
    if (_sifre.text.length < 6) {
      setState(() => _hata = 'Şifre en az 6 karakter olmalı.');
      return;
    }
    if (_adim == _Adim.kayit) {
      if (!_kosullarKabul) {
        setState(() => _hata = 'Devam etmek için kullanım koşullarını kabul etmelisin.');
        return;
      }
      await _calistir(() async {
        await widget.backend.kayitOl(_epostaMetni, _sifre.text);
        setState(() {
          _adim = _Adim.kod;
          _bilgi = null;
        });
        _sayaciBaslat();
      });
    } else {
      await _calistir(() async {
        await widget.backend.girisYap(_epostaMetni, _sifre.text);
        if (mounted) Navigator.of(context).pop();
      });
    }
  }

  Future<void> _koduTekrarGonder() async {
    await _calistir(() async {
      await widget.backend.koduTekrarGonder(_epostaMetni);
      setState(() => _bilgi = 'Yeni kod gönderildi.');
      _sayaciBaslat();
    });
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        actions: const [TemaAnahtari(), SizedBox(width: 8)],
      ),
      body: Stack(
        children: [
          const Positioned.fill(child: BolumArkaPlani()),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _adim == _Adim.kod ? _kodAdimi(tema) : _girisAdimi(tema),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hataVeBilgi(ThemeData tema) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_bilgi != null) ...[
            const SizedBox(height: 8),
            m.Text(cevir(_bilgi!), style: TextStyle(color: tema.colorScheme.primary)),
          ],
          if (_hata != null) ...[
            const SizedBox(height: 8),
            m.Text(cevir(_hata!), style: TextStyle(color: tema.colorScheme.error)),
          ],
        ],
      );

  Widget _anaDugme(String etiket) => FilledButton(
        onPressed: _bekliyor ? null : _gonder,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: _bekliyor
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(etiket),
        ),
      );

  List<Widget> _girisAdimi(ThemeData tema) => [
        Icon(Icons.school_outlined, size: 48, color: tema.colorScheme.primary),
        const SizedBox(height: 8),
        Text('Öğrenci doğrulaması', textAlign: TextAlign.center, style: tema.textTheme.headlineSmall),
        const SizedBox(height: 16),
        const DogrulamaAciklamasi(),
        const SizedBox(height: 24),
        TextField(
          controller: _eposta,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: cevir('Okul e-postası'),
            hintText: 'ad.soyad@std.iyte.edu.tr',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _sifre,
          obscureText: true,
          decoration: InputDecoration(labelText: cevir('Şifre'), border: const OutlineInputBorder()),
          onSubmitted: (_) => _gonder(),
        ),
        if (_adim == _Adim.kayit) ...[
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _kosullarKabul,
            onChanged: (v) => setState(() => _kosullarKabul = v ?? false),
            title: const Text('Kullanım koşullarını ve gizlilik politikasını okudum, kabul ediyorum.'),
            subtitle: Wrap(
              spacing: 16,
              children: [
                for (final (yazi, ac) in [
                  ('Koşulları oku', kosullariGoster),
                  ('Gizlilik politikası', gizlilikGoster),
                ])
                  GestureDetector(
                    onTap: () => ac(context),
                    child: Text(yazi,
                        style: TextStyle(color: tema.colorScheme.primary, decoration: TextDecoration.underline)),
                  ),
              ],
            ),
          ),
        ],
        _hataVeBilgi(tema),
        const SizedBox(height: 16),
        _anaDugme(_adim == _Adim.kayit ? 'Kayıt ol' : 'Giriş yap'),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _bekliyor
              ? null
              : () => setState(() {
                    _adim = _adim == _Adim.kayit ? _Adim.giris : _Adim.kayit;
                    _hata = null;
                    _bilgi = null;
                  }),
          child: Text(_adim == _Adim.kayit ? 'Zaten hesabın var mı? Giriş yap' : 'Hesabın yok mu? Kayıt ol'),
        ),
      ];

  List<Widget> _kodAdimi(ThemeData tema) => [
        Icon(Icons.mark_email_read_outlined, size: 48, color: tema.colorScheme.primary),
        const SizedBox(height: 8),
        Text('E-postanı kontrol et', textAlign: TextAlign.center, style: tema.textTheme.headlineSmall),
        const SizedBox(height: 12),
        m.Text(
          '${_epostaMetni} ${cevir('adresine 6 haneli bir kod gönderdik. Kod 15 dakika geçerli.')}',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          'Kod birkaç dakika içinde gelmezse Gereksiz/Spam klasörüne bak.',
          textAlign: TextAlign.center,
          style: tema.textTheme.bodySmall,
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _kod,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          textAlign: TextAlign.center,
          style: tema.textTheme.headlineMedium?.copyWith(letterSpacing: 12),
          decoration: const InputDecoration(counterText: '', border: OutlineInputBorder(), hintText: '000000'),
          onSubmitted: (_) => _gonder(),
        ),
        _hataVeBilgi(tema),
        const SizedBox(height: 16),
        _anaDugme('Doğrula'),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _bekliyor || _kalanSaniye > 0 ? null : _koduTekrarGonder,
          child: m.Text(_kalanSaniye > 0
              ? '${cevir('Kodu tekrar gönder')} ($_kalanSaniye)'
              : cevir('Kodu tekrar gönder')),
        ),
        TextButton(
          onPressed: _bekliyor
              ? null
              : () => setState(() {
                    _adim = _Adim.giris;
                    _hata = null;
                    _bilgi = null;
                    _kod.clear();
                  }),
          child: const Text('Geri dön'),
        ),
      ];
}
