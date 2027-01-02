"""Farklı LLM şirketlerine tek bir arayüzle JSON sordurur.

Model adı 'sağlayıcı:model' biçimindedir: 'gemini:gemini-3.6-flash', 'groq:openai/gpt-oss-120b'.
Uygulama Gemini kullanır; diğerleri LLM karşılaştırması (manage.py karsilastir) içindir.
Bütün modellere aynı talimat ve aynı veri gider, böylece karşılaştırma adil olur.
"""

import os
import re
import time
from dataclasses import dataclass

import requests
from google.genai import types

from .cekirdek import DUSUNME, _client_al

# OpenAI ile aynı API biçimini kullanan sağlayıcılar: (adres, .env'deki anahtar adı)
UYUMLU = {
    "groq": ("https://api.groq.com/openai/v1", "GROQ_API_KEY"),
    "openrouter": ("https://openrouter.ai/api/v1", "OPENROUTER_API_KEY"),
}
ZAMAN_ASIMI = 45  # sn, tek istek


class KotaHatasi(Exception):
    """Dakikalık ya da günlük ücretsiz hak doldu. bekle: sunucunun önerdiği süre (sn)."""

    def __init__(self, mesaj: str, bekle: float | None = None):
        super().__init__(mesaj)
        self.bekle = bekle
        self.cok_buyuk = "request too large" in mesaj.lower()  # tek istek sınırdan büyük: beklemek çözmez


@dataclass
class Yanit:
    metin: str
    sure: float
    giris_token: int = 0
    cikis_token: int = 0


def json_sor(model: str, sistem: str, mesajlar: list[dict], dusunme: str = DUSUNME) -> Yanit:
    """mesajlar: [{'rol': 'user'|'model', 'metin': ...}]. Modelin JSON cevabını metin olarak döner."""
    saglayici, _, ad = model.partition(":")
    if saglayici == "gemini":
        return _gemini(ad, sistem, mesajlar, dusunme)
    if saglayici in UYUMLU:
        return _uyumlu(saglayici, ad, sistem, mesajlar, dusunme)
    raise ValueError(f"Bilinmeyen sağlayıcı: {saglayici!r}. 'gemini:' veya {', '.join(UYUMLU)} ile başlamalı.")


def json_ayikla(metin: str) -> str:
    """Bazı modeller JSON'un önüne düşünce ya da ``` koyar; sadece JSON kısmını alır."""
    metin = re.sub(r"<think>.*?</think>", "", metin, flags=re.S)
    bas, son = metin.find("{"), metin.rfind("}")
    return metin[bas:son + 1] if 0 <= bas < son else metin


_dusunmesiz: set[str] = set()  # düşünme ayarını kabul etmeyen modeller


def _gemini(ad: str, sistem: str, mesajlar: list[dict], dusunme: str) -> Yanit:
    icerik = [types.Content(role=m["rol"], parts=[types.Part(text=m["metin"])]) for m in mesajlar]

    def iste():
        ayar = {"system_instruction": sistem, "response_mime_type": "application/json",
                "http_options": types.HttpOptions(timeout=ZAMAN_ASIMI * 1000)}
        if ad not in _dusunmesiz:
            ayar["thinking_config"] = types.ThinkingConfig(thinking_level=dusunme)
        return _client_al().models.generate_content(
            model=ad, contents=icerik, config=types.GenerateContentConfig(**ayar))

    basla = time.time()
    try:
        y = iste()
    except Exception as hata:  # noqa: BLE001
        metin = str(hata)
        if "429" in metin or "RESOURCE_EXHAUSTED" in metin:
            m = re.search(r"retry in ([\d.]+)s", metin) or re.search(r"retryDelay\D+([\d.]+)s", metin)
            raise KotaHatasi(metin[:300], float(m.group(1)) if m else None) from hata
        if "thinking" not in metin.lower() or ad in _dusunmesiz:
            raise
        _dusunmesiz.add(ad)
        basla = time.time()
        y = iste()
    k = y.usage_metadata
    return Yanit(y.text or "", round(time.time() - basla, 2),
                 (k.prompt_token_count or 0) if k else 0,
                 ((k.candidates_token_count or 0) + (k.thoughts_token_count or 0)) if k else 0)


def _uyumlu(saglayici: str, ad: str, sistem: str, mesajlar: list[dict], dusunme: str) -> Yanit:
    adres, anahtar_adi = UYUMLU[saglayici]
    anahtar = os.getenv(anahtar_adi)
    if not anahtar:
        raise RuntimeError(f"{anahtar_adi} bulunamadı (.env dosyasına bak).")
    govde = {
        "model": ad,
        "messages": [{"role": "system", "content": sistem}]
        + [{"role": "assistant" if m["rol"] == "model" else "user", "content": m["metin"]} for m in mesajlar],
        "response_format": {"type": "json_object"},
        "max_completion_tokens": 4096,  # plan yarıda kesilmesin; Groq'un dakikada 8.000 token sınırına da sığar
    }
    if "gpt-oss" in ad:
        govde["reasoning_effort"] = dusunme.lower()  # Gemini'deki düşünme seviyesinin karşılığı
    basla = time.time()
    y = requests.post(f"{adres}/chat/completions", json=govde, timeout=ZAMAN_ASIMI,
                   headers={"Authorization": f"Bearer {anahtar}"})
    if y.status_code in (413, 429):
        try:
            bekle = float(y.headers.get("retry-after", ""))
        except ValueError:
            bekle = None
        raise KotaHatasi(y.text[:300], bekle)
    if y.status_code == 400 and "json_validate_failed" in y.text:
        # Model bozuk JSON yazmış: bu modelin hatasıdır, koç düzeltmesini ister.
        bozuk = (y.json().get("error") or {}).get("failed_generation") or ""
        return Yanit(bozuk, round(time.time() - basla, 2))
    if not y.ok:
        raise RuntimeError(f"{saglayici} {y.status_code}: {y.text[:300]}")
    j = y.json()
    if not j.get("choices"):
        raise RuntimeError(f"{saglayici}: boş cevap {str(j)[:200]}")
    k = j.get("usage") or {}
    return Yanit(j["choices"][0]["message"].get("content") or "", round(time.time() - basla, 2),
                 k.get("prompt_tokens", 0), k.get("completion_tokens", 0))


def modelleri_listele(saglayici: str) -> list[str]:
    if saglayici == "gemini":
        return sorted(m.name.replace("models/", "") for m in _client_al().models.list())
    adres, anahtar_adi = UYUMLU[saglayici]
    y = requests.get(f"{adres}/models", timeout=30,
                  headers={"Authorization": f"Bearer {os.getenv(anahtar_adi, '')}"})
    y.raise_for_status()
    return sorted(m["id"] for m in y.json()["data"])
