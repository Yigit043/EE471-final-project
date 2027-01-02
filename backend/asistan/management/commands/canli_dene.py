"""Sesli koçun bağlantısını mikrofonsuz dener: yazıyla sorar, sesli cevabın yazısını gösterir.

  python manage.py canli_dene
"""

import asyncio
import json

import websockets
from django.core.management.base import BaseCommand

from asistan import canli
from asistan.senaryolar import SENARYOLAR, veri

SORU = "Yarın bütün gün yokum, hiç çalışamam. Planımı ona göre değiştirir misin?"


class Command(BaseCommand):
    help = "Gemini Live bağlantısını dener."

    def handle(self, *a, **o):
        for sira, model in enumerate(canli.MODELLER):
            self.stdout.write(f"\n=== {model} ===")
            try:
                oturum = canli.oturum_ac(veri(SENARYOLAR[0]), sira=sira)
                self.stdout.write("   ✓ jeton alındı")
                asyncio.run(asyncio.wait_for(self._konus(oturum), 60))
                self.stdout.write("   ✓ ÇALIŞIYOR")
            except Exception as hata:  # noqa: BLE001
                self.stdout.write(f"   ✗ olmadı: {type(hata).__name__} {str(hata)[:400]}")

    async def _konus(self, oturum: dict):
        async with websockets.connect(oturum["adres"], max_size=None) as ws:
            await ws.send(json.dumps(oturum["kurulum"]))
            soruldu = arac = False
            yazi, ses = "", 0
            async for ham in ws:
                m = json.loads(ham)
                if "setupComplete" in m:
                    self.stdout.write("   ✓ bağlandı")
                    await ws.send(json.dumps({"realtimeInput": {"text": SORU}}))
                    soruldu = True
                for c in (m.get("toolCall") or {}).get("functionCalls", []):
                    arac = True
                    self.stdout.write(f"   ✓ aracı çağırdı: {c['name']} {c.get('args')}")
                    await ws.send(json.dumps({"toolResponse": {"functionResponses": [{
                        "id": c["id"], "name": c["name"], "scheduling": "WHEN_IDLE",
                        "response": {"cevap": "Yarını boş bıraktım, EE451 ödevini çarşambaya aldım."}}]}}))
                sc = m.get("serverContent") or {}
                for p in (sc.get("modelTurn") or {}).get("parts", []):
                    ses += len((p.get("inlineData") or {}).get("data", "")) * 3 // 4
                yazi += (sc.get("outputTranscription") or {}).get("text", "")
                if sc.get("turnComplete") and soruldu and arac and "arşamba" in yazi:
                    break
            self.stdout.write(f"   ✓ ses geldi: {ses / 48000:.1f} sn\n   Koç dedi ki: {yazi.strip()}")
