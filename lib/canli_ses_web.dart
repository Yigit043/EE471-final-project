import 'dart:js_interop';

// Karşılığı web/koc_ses.js içinde.
@JS('kocSes')
external _KocSes? get _kocSes;

extension type _KocSes(JSObject _) implements JSObject {
  external void baslat(String ayarJson, JSFunction olay);
  external void aracCevabi(String id, String ad, String cevapJson, bool sessizce);
  external void sessiz(bool acik);
  external void bitir();
}

bool get canliSesVar => _kocSes != null;

void canliSesBaslat(String ayarJson, void Function(String tur, String json) olay) =>
    _kocSes?.baslat(ayarJson, ((String tur, String json) => olay(tur, json)).toJS);

void canliSesAracCevabi(String id, String ad, String cevapJson, {bool sessizce = false}) =>
    _kocSes?.aracCevabi(id, ad, cevapJson, sessizce);

void canliSesSessiz(bool acik) => _kocSes?.sessiz(acik);

void canliSesBitir() => _kocSes?.bitir();
