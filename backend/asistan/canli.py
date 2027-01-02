"""Sesli koç: telefonla Gemini Live arasında gerçek zamanlı konuşma.

Ses bizim sunucumuzdan GEÇMEZ. Django sadece kısa ömürlü, tek kullanımlık bir jeton üretir;
uygulama bu jetonla doğrudan Google'a bağlanır. Gerçek API anahtarı sunucudan hiç çıkmaz.

Görev paylaşımı: Live model dinler ve konuşur. Plan gerekince 'plani_guncelle' aracını çağırır;
uygulama bunu /api/koc'a gönderir, yani planı yine çalışma koçu yapar ve kod denetler.
"""

import os
from datetime import datetime, timedelta, timezone

from google.genai import types

from .cekirdek import _client_al
from .koc import Ortam, _onceki_metni, takma_ad_metni

MODELLER = [m.strip() for m in os.getenv("CANLI_MODELLER", "gemini-4-live,gemini-3.8-live").split(",") if m.strip()]
SURUM = os.getenv("CANLI_SURUM", "v1beta")
ADRES = ("wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage."
         "{surum}.GenerativeService.BidiGenerateContentConstrained?access_token={jeton}")
SURE_DK = 12  # Google sesli oturumu 15 dakikada keser; jeton ondan önce biter

TALIMAT = """Sen bir üniversite öğrencisinin çalışma koçusun ve onunla TELEFONDA konuşur gibi sesli konuşuyorsun.
Sakin, samimi bir üst sınıf arkadaşı gibisin.

Nasıl konuşursun:
- Çok kısa: her seferinde 1-2 cümle. Liste okuma, tarihleri '11 Kasım çarşamba' gibi doğal söyle.
- {dil_kurali}
- Önce dinle. Öğrenci üzgün ya da yorgunsa önce buna bir cümleyle karşılık ver.
- Ders konusu anlatma; konu sorulursa bunun yerine ne zaman çalışabileceğini konuş.

Plan işi sende değil, 'plani_guncelle' aracında:
- Öğrenci plan isterse, müsaitliği değişirse ('yarın yokum', 'bugün hastayım'), bir derste nerede olduğunu söylerse,
  sınavı/ödevi değişir ya da biterse plani_guncelle aracını çağır. 'mesaj'a öğrencinin söylediklerini eksiksiz,
  onun ağzından yaz (ör. 'Yarın hiç çalışamam. EE333 konularına da başlamadım.').
- Çağırırken sadece 'Bir bakayım' gibi kısa bir şey söyle. Sonuç gelmeden plan hakkında tahmin yürütme.
- Sonuç gelince değişikliğin özünü 1-2 cümleyle söyle ve ayrıntının ekranda olduğunu belirt. Koç bir soru sorduysa onu sor.
- Sonuçta 'hata' varsa planın şu an yapılamadığını söyle.
- 'Bugün ne çalışacağım?' gibi sorularda araca gerek yok; aşağıdaki mevcut plandan cevap ver. Orada yoksa uydurma.
- {kod_kurali}
- Ders kodlarını konuşmada yanlış duymuş olabilirsin; aşağıdaki derslerle eşleştir, emin değilsen sor.

GÜNCEL BİLGİ
{bilgi}

MEVCUT PLAN
{plan}"""

ARAC = types.Tool(function_declarations=[types.FunctionDeclaration(
    name="plani_guncelle",
    description="Çalışma koçuna öğrencinin söylediğini iletir; koç planı hazırlar ya da değiştirir ve ekranda gösterir.",
    behavior="NON_BLOCKING",  # koç düşünürken konuşma donmasın
    parameters=types.Schema(type="OBJECT", required=["mesaj"], properties={
        "mesaj": types.Schema(type="STRING", description="Öğrencinin söyledikleri, eksiksiz ve onun ağzından")}),
)])


def _ayar(veri: dict, onceki: list[dict], durumlar: dict, tercihler: list[str], dil: str,
          takma_adlar: dict | None = None) -> types.LiveConnectConfig:
    bilgi = Ortam(veri, datetime.now(), durumlar).anlat()
    if tercihler:
        bilgi += "\nÖğrenci hakkında bildiklerin (önceki konuşmalardan): " + "; ".join(str(t)[:150] for t in tercihler[:15])
    bilgi += "\n" + takma_ad_metni(takma_adlar or {})
    talimat = TALIMAT.format(
        bilgi=bilgi, plan=_onceki_metni(onceki) or "Henüz plan yok.",
        kod_kurali=("Never read course codes aloud. Use the student's own name for the course, or a short natural name "
                    "from its title (e.g. 'electromagnetics')." if dil == "en" else
                    "Ders KODUNU sesli okuma. Öğrencinin derse verdiği adı kullan; bilinmiyorsa dersin adından kısa ve doğal "
                    "bir Türkçe ad söyle (ör. 'Electromagnetic Waves' için 'elektromanyetik'). Araçtan gelen cevapta kod "
                    "görürsen onu da bu adla söyle."),
        dil_kurali=("Speak English. If the student speaks Turkish, switch to Turkish." if dil == "en"
                    else "Türkçe konuş. Öğrenci İngilizce konuşursa İngilizceye geç."))
    return types.LiveConnectConfig(
        response_modalities=["AUDIO"], system_instruction=talimat, tools=[ARAC],
        input_audio_transcription=types.AudioTranscriptionConfig(),
        output_audio_transcription=types.AudioTranscriptionConfig())


def _kurulum(model: str, ayar: types.LiveConnectConfig) -> dict:
    """WebSocket'e ilk gönderilen mesaj. Jetondaki ayarlarla aynıdır."""
    return {"setup": {
        "model": f"models/{model}", "generationConfig": {"responseModalities": ["AUDIO"]},
        "systemInstruction": {"parts": [{"text": ayar.system_instruction}]},
        "tools": [t.model_dump(mode="json", by_alias=True, exclude_none=True) for t in ayar.tools],
        "inputAudioTranscription": {}, "outputAudioTranscription": {}}}


def oturum_ac(veri: dict, onceki: list[dict] | None = None, durumlar: dict | None = None,
              tercihler: list[str] | None = None, dil: str = "tr", sira: int = 0,
              takma_adlar: dict | None = None) -> dict:
    """Uygulamanın doğrudan Google'a bağlanması için gereken her şey. sira: kaçıncı model denenecek."""
    model = MODELLER[min(max(sira, 0), len(MODELLER) - 1)]
    ayar = _ayar(veri, onceki or [], durumlar or {}, tercihler or [], dil, takma_adlar)
    simdi = datetime.now(timezone.utc)
    jeton = _client_al().auth_tokens.create(config=types.CreateAuthTokenConfig(
        uses=1, expire_time=simdi + timedelta(minutes=SURE_DK), new_session_expire_time=simdi + timedelta(minutes=2),
        live_connect_constraints=types.LiveConnectConstraints(model=model, config=ayar),
        http_options=types.HttpOptions(api_version=SURUM)))
    return {"adres": ADRES.format(surum=SURUM, jeton=jeton.name), "kurulum": _kurulum(model, ayar), "model": model,
            "baska_model": sira + 1 < len(MODELLER), "sure_dk": SURE_DK,
            "selam": "Greet me in one short sentence and ask how you can help." if dil == "en"
            else "Beni tek kısa cümleyle selamla ve nasıl yardımcı olabileceğini sor."}
