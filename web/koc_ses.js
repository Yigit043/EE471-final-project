// Sesli koçun tarayıcı tarafı: mikrofonu Gemini Live'a gönderir, gelen sesi çalar.
// Flutter'dan window.kocSes ile kullanılır; olaylar olay(tur, json) ile geri bildirilir:
//   durum {d: 'baglaniyor'|'dinliyor'|'konusuyor'}   yazi {kim, metin}   tur {}   sustu {}
//   arac {id, ad, girdi}   seviye {s: 0..1}   bitti {kuruldu, neden}
(() => {
  const GIRIS_HZ = 16000, CIKIS_HZ = 24000;
  const ISLEYICI = `
    class Mikrofon extends AudioWorkletProcessor {
      constructor() { super(); this.t = new Int16Array(1024); this.n = 0; }
      process(girdi) {
        const k = girdi[0][0];
        if (k) for (let i = 0; i < k.length; i++) {
          this.t[this.n++] = Math.max(-1, Math.min(1, k[i])) * 32767;
          if (this.n === this.t.length) { this.port.postMessage(this.t.slice()); this.n = 0; }
        }
        return true;
      }
    }
    registerProcessor('koc-mikrofon', Mikrofon);`;

  let o = null; // açık oturum

  const b64 = (dizi) => {
    const b = new Uint8Array(dizi.buffer);
    let s = '';
    for (let i = 0; i < b.length; i++) s += String.fromCharCode(b[i]);
    return btoa(s);
  };
  const coz = (metin) => {
    const s = atob(metin), b = new Uint8Array(s.length & ~1);
    for (let i = 0; i < b.length; i++) b[i] = s.charCodeAt(i);
    return new Int16Array(b.buffer);
  };
  const seviye = (pcm) => {
    let t = 0;
    for (let i = 0; i < pcm.length; i += 4) t += pcm[i] * pcm[i];
    return Math.min(1, Math.sqrt(t / (pcm.length / 4 || 1)) / 6000);
  };

  function bildir(x, tur, veri) { if (x === o || tur === 'bitti') x.olay(tur, JSON.stringify(veri || {})); }
  function gonder(x, mesaj) { if (x.ws && x.ws.readyState === 1) x.ws.send(JSON.stringify(mesaj)); }

  function cal(x, pcm) {
    const c = x.cikis, tampon = c.createBuffer(1, pcm.length, CIKIS_HZ), k = tampon.getChannelData(0);
    for (let i = 0; i < pcm.length; i++) k[i] = pcm[i] / 32768;
    const kaynak = c.createBufferSource();
    kaynak.buffer = tampon;
    kaynak.connect(c.destination);
    if (x.siradaki < c.currentTime + 0.02) {
      x.siradaki = c.currentTime + 0.06; // ilk parçada küçük pay: ses kesik gelmesin
      bildir(x, 'durum', { d: 'konusuyor' });
    }
    kaynak.start(x.siradaki);
    setTimeout(() => bildir(x, 'seviye', { s: seviye(pcm) }), Math.max(0, (x.siradaki - c.currentTime) * 1000));
    x.siradaki += tampon.duration;
    x.calan.add(kaynak);
    kaynak.onended = () => {
      x.calan.delete(kaynak);
      if (!x.calan.size) { bildir(x, 'seviye', { s: 0 }); bildir(x, 'durum', { d: 'dinliyor' }); }
    };
  }
  function sus(x) {
    for (const k of x.calan) { k.onended = null; try { k.stop(); } catch (_) {} }
    x.calan.clear();
    x.siradaki = 0;
  }

  async function mikrofonuAc(x) {
    x.akis = await navigator.mediaDevices.getUserMedia({
      audio: { channelCount: 1, echoCancellation: true, noiseSuppression: true, autoGainControl: true },
    });
    x.giris = new AudioContext({ sampleRate: GIRIS_HZ });
    const url = URL.createObjectURL(new Blob([ISLEYICI], { type: 'text/javascript' }));
    await x.giris.audioWorklet.addModule(url);
    URL.revokeObjectURL(url);
    const dugum = new AudioWorkletNode(x.giris, 'koc-mikrofon');
    x.giris.createMediaStreamSource(x.akis).connect(dugum);
    dugum.port.onmessage = (e) => {
      if (!x.hazir) return;
      // Sessizdeyken de boş ses gider; Google hareketsiz bağlantıyı 2 dakikada kapatıyor.
      const pcm = x.sessiz ? new Int16Array(e.data.length) : e.data;
      gonder(x, { realtimeInput: { audio: { mimeType: 'audio/pcm;rate=16000', data: b64(pcm) } } });
      if (!x.calan.size) bildir(x, 'seviye', { s: seviye(pcm) });
    };
  }

  function mesajGeldi(x, m) {
    if (m.setupComplete) {
      x.hazir = x.kuruldu = true;
      bildir(x, 'durum', { d: 'dinliyor' });
      if (x.ayar.selam) gonder(x, { realtimeInput: { text: x.ayar.selam } });
      return;
    }
    for (const c of (m.toolCall && m.toolCall.functionCalls) || [])
      bildir(x, 'arac', { id: c.id, ad: c.name, girdi: c.args || {} });
    const s = m.serverContent;
    if (!s) return;
    if (s.interrupted) { sus(x); bildir(x, 'sustu'); bildir(x, 'durum', { d: 'dinliyor' }); }
    if (s.interimInputTranscription && s.interimInputTranscription.text)
      bildir(x, 'yazi', { kim: 'user', metin: s.interimInputTranscription.text, gecici: true });
    if (s.inputTranscription && s.inputTranscription.text)
      bildir(x, 'yazi', { kim: 'user', metin: s.inputTranscription.text });
    if (s.outputTranscription && s.outputTranscription.text)
      bildir(x, 'yazi', { kim: 'model', metin: s.outputTranscription.text });
    for (const p of (s.modelTurn && s.modelTurn.parts) || [])
      if (p.inlineData && p.inlineData.data) cal(x, coz(p.inlineData.data));
    if (s.turnComplete) bildir(x, 'tur');
  }

  function kapat(x, neden) {
    if (x.kapandi) return;
    x.kapandi = true;
    sus(x);
    if (x.akis) x.akis.getTracks().forEach((t) => t.stop());
    if (x.giris) x.giris.close();
    if (x.cikis) x.cikis.close();
    if (x.ws) { x.ws.onclose = null; try { x.ws.close(); } catch (_) {} }
    bildir(x, 'bitti', { kuruldu: !!x.kuruldu, neden: neden || '' });
    if (o === x) o = null;
  }

  window.kocSes = {
    async baslat(ayarJson, olay) {
      if (o) kapat(o, '');
      const x = { ayar: JSON.parse(ayarJson), olay, calan: new Set(), siradaki: 0, sessiz: false };
      o = x;
      bildir(x, 'durum', { d: 'baglaniyor' });
      try {
        x.cikis = new AudioContext({ sampleRate: CIKIS_HZ });
        await x.cikis.resume();
        await mikrofonuAc(x);
      } catch (e) {
        x.kuruldu = true; // başka model denemek mikrofon sorununu çözmez
        return kapat(x, 'mikrofon');
      }
      if (x.kapandi) { x.akis.getTracks().forEach((t) => t.stop()); return; }
      x.ws = new WebSocket(x.ayar.adres);
      x.ws.binaryType = 'arraybuffer';
      x.ws.onopen = () => gonder(x, x.ayar.kurulum);
      x.ws.onmessage = (e) => {
        try {
          mesajGeldi(x, JSON.parse(typeof e.data === 'string' ? e.data : new TextDecoder().decode(e.data)));
        } catch (h) { console.error('kocSes', h); }
      };
      x.ws.onclose = (e) => kapat(x, `${e.code} ${e.reason || ''}`.trim());
      setTimeout(() => { if (!x.kuruldu) kapat(x, 'bağlantı zaman aşımı'); }, 15000);
    },
    aracCevabi(id, ad, cevapJson, sessizce) {
      if (o) gonder(o, { toolResponse: { functionResponses: [
        { id, name: ad, scheduling: sessizce ? 'SILENT' : 'WHEN_IDLE', response: JSON.parse(cevapJson) }] } });
    },
    sessiz(acik) { if (o) o.sessiz = acik; },
    bitir() { if (o) kapat(o, 'kullanici'); },
  };
})();
