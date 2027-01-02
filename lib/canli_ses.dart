/// Gerçek zamanlı ses (mikrofon + Gemini Live + hoparlör). Şimdilik sadece tarayıcıda çalışır;
/// diğer platformlarda [canliSesVar] false döner.
library;

export 'canli_ses_yok.dart' if (dart.library.js_interop) 'canli_ses_web.dart';
