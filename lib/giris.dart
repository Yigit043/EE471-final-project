import 'package:flutter/material.dart' hide Text;

import 'ceviri.dart';
import 'backend.dart';
import 'data.dart';
import 'desen.dart';
import 'dogrulama.dart';
import 'home.dart' show gizlilikGoster, kosullariGoster, TemaAnahtari;

/// Demo öğrenci doğrulama (giriş/kayıt) sayfası. Ödev eklerken ya da onaylarken açılır,
/// başarılı olunca kendini kapatır. Görünüşü Firebase sürümündekiyle aynı;
/// farkı, şifrenin kontrol edilmemesi (sadece e-posta biçimine bakılır).
class DemoGirisEkrani extends StatefulWidget {
  const DemoGirisEkrani({super.key, required this.demo});

  final DemoBackend demo;

  @override
  State<DemoGirisEkrani> createState() => _DemoGirisEkraniState();
}

class _DemoGirisEkraniState extends State<DemoGirisEkrani> {
  final _eposta = TextEditingController();
  final _sifre = TextEditingController();
  bool _kayitModu = false;
  bool _kosullarKabul = false;
  String? _hata;

  @override
  void dispose() {
    _eposta.dispose();
    _sifre.dispose();
    super.dispose();
  }

  Future<void> _gonder() async {
    final eposta = _eposta.text.trim().toLowerCase();
    if (!epostaKabulEdilir(eposta)) {
      setState(() => _hata = 'Okul e-posta adresinle giriş yapmalısın (…@iyte.edu.tr).');
      return;
    }
    if (_sifre.text.length < 6) {
      setState(() => _hata = 'Şifre en az 6 karakter olmalı.');
      return;
    }
    if (_kayitModu && !_kosullarKabul) {
      setState(() => _hata = 'Devam etmek için kullanım koşullarını kabul etmelisin.');
      return;
    }
    await widget.demo.girisYap(eposta);
    if (mounted) Navigator.of(context).pop();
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
                children: [
                  Icon(Icons.school_outlined, size: 48, color: tema.colorScheme.primary),
                  const SizedBox(height: 8),
                  Text('Öğrenci doğrulaması',
                      textAlign: TextAlign.center, style: tema.textTheme.headlineSmall),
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
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _sifre,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: cevir('Şifre'),
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _gonder(),
                  ),
                  if (_kayitModu) ...[
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _kosullarKabul,
                      onChanged: (v) => setState(() => _kosullarKabul = v ?? false),
                      title: const Text('Kullanım koşullarını ve gizlilik politikasını okudum; '
                          'verilerimin Google Firebase sunucularında (yurt dışında) '
                          'saklanmasına onay veriyorum.'),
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
                                  style: TextStyle(
                                      color: tema.colorScheme.primary,
                                      decoration: TextDecoration.underline)),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (_hata != null) ...[
                    const SizedBox(height: 8),
                    Text(_hata!, style: TextStyle(color: tema.colorScheme.error)),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _gonder,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(_kayitModu ? 'Kayıt ol' : 'Giriş yap'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => setState(() {
                      _kayitModu = !_kayitModu;
                      _hata = null;
                    }),
                    child: Text(_kayitModu
                        ? 'Zaten hesabın var mı? Giriş yap'
                        : 'Hesabın yok mu? Kayıt ol'),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Demo sürümü: şifre kontrol edilmez, herhangi bir okul e-postasıyla girebilirsin.',
                    textAlign: TextAlign.center,
                    style: tema.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
        ],
      ),
    );
  }
}
