// --- Module Summary ---
// What: Record with the phone microphone, keep every 4 s part in IndexedDB and send parts to the Mac during speech.
// Connects to: index.html, teksten.js (text), opname.js (AudioWorklet), sw.js and the server (/api/...): the app or telefoon_ontvanger.py.
// Phase: 16 — status text repaired 2026-12-22 (phase 10 base 2026-12-16).
// Decisions: B23, B24, B26; a local copy is deleted only after the Mac confirms the WAV; the screen stays awake while recording.
'use strict';
{
const RATE = 16000, FIRST_SAMPLES = RATE, PART_SAMPLES = RATE * 4, KEY_NAME = 'dicteren-sleutel';
const MIC = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5 11a7 7 0 0 0 14 0M12 18v3"/></svg>';
const STOP = '<svg viewBox="0 0 24 24"><rect x="6" y="6" width="12" height="12" rx="2.5" fill="currentColor"/></svg>';
const CHECK = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>';
const $ = id => document.getElementById(id);
const bars = Array.from({length: 22}, () => document.createElement('i'));
const levels = bars.map(() => 0);
bars.forEach(bar => $('golf').appendChild(bar));

// ---------- IndexedDB: recordings {id, delen|null, gemaakt} and parts {id, index, pcm} ----------
const dbReady = new Promise((resolve, reject) => {
  const request = indexedDB.open('dicteren', 1);
  request.onupgradeneeded = () => {
    request.result.createObjectStore('opnames', {keyPath: 'id'});
    request.result.createObjectStore('delen', {keyPath: ['id', 'index']});
  };
  request.onsuccess = () => resolve(request.result);
  request.onerror = () => reject(request.error);
});
async function tx(stores, mode, work) {
  const db = await dbReady;
  return new Promise((resolve, reject) => {
    const t = db.transaction(stores, mode);
    let result;
    Promise.resolve(work(t)).then(value => { result = value; });
    t.oncomplete = () => resolve(result);
    t.onerror = t.onabort = () => reject(t.error || new Error('opslag mislukt'));
  });
}
const ask = request => new Promise((resolve, reject) => { request.onsuccess = () => resolve(request.result); request.onerror = () => reject(request.error); });
const saveRecording = r => tx(['opnames'], 'readwrite', t => { t.objectStore('opnames').put(r); });
const savePart = (id, index, pcm) => tx(['delen'], 'readwrite', t => { t.objectStore('delen').put({id, index, pcm}); });
const allRecordings = () => tx(['opnames'], 'readonly', t => ask(t.objectStore('opnames').getAll()));
const partsOf = id => tx(['delen'], 'readonly', t => ask(t.objectStore('delen').getAll(IDBKeyRange.bound([id, 0], [id, Infinity]))));
const forget = id => tx(['opnames', 'delen'], 'readwrite', t => {
  t.objectStore('opnames').delete(id);
  t.objectStore('delen').delete(IDBKeyRange.bound([id, 0], [id, Infinity]));
});

// ---------- Talking to the Mac ----------
const key = () => { try { return localStorage.getItem(KEY_NAME) || ''; } catch { return ''; } };
async function api(path, body) {
  const response = await fetch(path, {method: body === undefined ? 'GET' : 'POST', body, cache: 'no-store',
                                      headers: {'X-Sleutel': key()}});
  let payload = {};
  try { payload = await response.json(); } catch { /* gateway pages are not JSON */ }
  return {status: response.status, payload};
}
const sent = new Map();   // id -> Set of part indexes the Mac acknowledged this session
async function sendPart(id, index, pcm) {
  const done = sent.get(id) || new Set();
  if (done.has(index)) return true;
  const {status, payload} = await api(`/api/opname/${id}/deel/${index}`, pcm);
  if (status === 401) needKey(text('wrongKey'));
  if (status !== 200 || payload.ok !== true) return false;   // a gateway's own page is 200 but not our answer
  done.add(index); sent.set(id, done);
  return true;
}
async function deliver(recording) {
  for (let attempt = 0; attempt < 2; attempt++) {
    for (const part of await partsOf(recording.id)) {
      if (!await sendPart(recording.id, part.index, part.pcm)) throw new Error('deel');
    }
    const {status, payload} = await api(`/api/opname/${recording.id}/klaar`, JSON.stringify({delen: recording.delen}));
    if (status === 200 && payload.opgeslagen) { await forget(recording.id); sent.delete(recording.id); return payload.seconden; }
    if (status !== 409 || !payload.ontbrekend) throw new Error('klaar');
    (payload.ontbrekend || []).forEach(index => sent.get(recording.id)?.delete(index));
  }
  throw new Error('onvolledig');
}

// ---------- Screen states ----------
function show(stand, staat, sub = '', options = {}) {
  const knop = $('knop');
  knop.dataset.stand = stand;
  knop.innerHTML = stand === 'opnemen' ? STOP : stand === 'opgeslagen' ? CHECK : MIC;
  knop.disabled = stand === 'bezig';
  knop.setAttribute('aria-label', text(stand === 'opnemen' ? 'stopAndSend' : 'record'));
  $('staat').textContent = staat;
  $('staat').classList.toggle('fout', stand === 'fout');
  $('sub').textContent = sub;
  $('tijd').hidden = $('golf').hidden = $('annuleer').hidden = stand !== 'opnemen';
  $('opnieuw').hidden = $('weggooien').hidden = !options.waiting;
}
function needKey(message) {
  $('koppel').hidden = false;
  $('koppelstaat').textContent = message || text('enterKey');
  for (const id of ['knop', 'staat', 'sub']) $(id).hidden = true;
}
const clock = seconds => Math.floor(seconds / 60) + ':' + String(Math.floor(seconds % 60)).padStart(2, '0');
function confirmTwice(button, label, action) {
  if (button.dataset.zeker) { delete button.dataset.zeker; button.textContent = label; action(); return; }
  button.dataset.zeker = '1'; button.textContent = text('sure');
  setTimeout(() => { delete button.dataset.zeker; button.textContent = label; }, 3000);
}

// ---------- Microphone ----------
// Opening a Bluetooth headset microphone, or asking for call processing, switches the headset to call
// mode: its music stops and may not come back. Dictation therefore uses the phone's own microphone, unprocessed.
const PLAIN = {channelCount: 1, echoCancellation: false, noiseSuppression: false, autoGainControl: false};
const BLUETOOTH = /bluetooth|headset|hands-?free|headphone|earbud|buds|airpods|\bbt\b/i;
async function phoneMicrophone() {
  const inputs = (await navigator.mediaDevices.enumerateDevices()).filter(d => d.kind === 'audioinput' && d.label);
  const own = inputs.find(d => !BLUETOOTH.test(d.label) && !['default', 'communications'].includes(d.deviceId));
  return own ? {...PLAIN, deviceId: {exact: own.deviceId}} : PLAIN;
}
async function openMicrophone() {
  try { return await navigator.mediaDevices.getUserMedia({audio: await phoneMicrophone()}); }
  catch { return navigator.mediaDevices.getUserMedia({audio: PLAIN}); }
}

// ---------- Recording ----------
let rec = null;   // {id, context, stream, node, buffer, filled, index, samples, wake, uploads, unsent, ...}
async function start() {
  const id = Array.from(crypto.getRandomValues(new Uint8Array(10)), b => b.toString(16).padStart(2, '0')).join('');
  let stream;
  try { stream = await openMicrophone(); }
  catch { show('fout', text('noMicrophone'), text('allowMicrophone')); return; }
  const context = new AudioContext();
  await context.resume();
  await context.audioWorklet.addModule('/opname.js');
  const node = new AudioWorkletNode(context, 'opname');
  context.createMediaStreamSource(stream).connect(node);
  node.connect(context.destination);   // keeps the worklet pulled; it outputs silence
  rec = {id, context, stream, node, buffer: new Int16Array(PART_SAMPLES), filled: 0, index: 0, samples: 0,
         wake: null, uploads: Promise.resolve(), unsent: [], step: context.sampleRate / RATE, edge: context.sampleRate / RATE, sum: 0, count: 0};
  await saveRecording({id, delen: null, gemaakt: Date.now()});
  node.port.onmessage = event => take(event.data);
  await keepAwake();
  const label = stream.getAudioTracks()[0]?.label;
  show('opnemen', text('tapToStop'), label ? text('microphone', label) : '');
}
function take(frame) {
  // Box-filter downsampling to 16 kHz: average every input sample that falls inside one output period.
  let energy = 0;
  for (let i = 0; i < frame.length; i++) {
    const value = frame[i];
    energy += value * value;
    rec.sum += value; rec.count++;
    if (rec.count >= rec.edge) {
      const sample = Math.max(-1, Math.min(1, rec.sum / rec.count));
      rec.buffer[rec.filled++] = sample < 0 ? sample * 0x8000 : sample * 0x7fff;
      rec.samples++;
      rec.edge += rec.step - rec.count; rec.sum = 0; rec.count = 0;
      // The short first part tells the Mac early on to load the model.
      if (rec.filled === (rec.index ? PART_SAMPLES : FIRST_SAMPLES)) closePart();
    }
  }
  const level = Math.min(1, Math.sqrt(energy / frame.length) * 6);
  levels.push(level); levels.shift();
  bars.forEach((bar, i) => { bar.style.height = (8 + levels[i] * 92) + '%'; });
  $('tijd').textContent = clock(rec.samples / RATE);
}
function closePart() {
  if (!rec.filled) return;
  const {id, index, unsent} = rec, pcm = rec.buffer.slice(0, rec.filled).buffer;
  rec.index++; rec.filled = 0;
  const stored = savePart(id, index, pcm);
  unsent.push({index, pcm});
  rec.uploads = rec.uploads.then(() => stored).then(async () => {   // in order, including parts that failed before
    while (unsent.length && await sendPart(id, unsent[0].index, unsent[0].pcm)) unsent.shift();
  }).catch(() => {});
  return stored;
}
async function keepAwake() {
  try { if (rec && 'wakeLock' in navigator) rec.wake = await navigator.wakeLock.request('screen'); } catch { /* best effort */ }
}
function release() {
  rec.node.port.onmessage = null;
  rec.stream.getTracks().forEach(track => track.stop());
  rec.context.close();
  rec.wake?.release().catch(() => {});
}
async function stop() {
  if (!rec) return;
  show('bezig', text('finishing'));
  const current = rec;
  await closePart();
  release(); rec = null;
  if (!current.index) { await forget(current.id); show('klaar', text('ready'), text('nothing')); return; }
  const recording = {id: current.id, delen: current.index, gemaakt: Date.now()};
  await saveRecording(recording);
  await current.uploads;
  await sendAll();
}
async function cancel() {
  const current = rec;
  release(); rec = null;
  await discard(current.id, current.uploads);
  show('klaar', text('ready'), text('discarded'));
}
/** Forgets a recording on this phone and, when reachable, the parts that the Mac already has. */
async function discard(id, uploads = Promise.resolve()) {
  await forget(id);
  uploads.then(() => api(`/api/opname/${id}/weg`, '')).catch(() => {});
}

// ---------- Sending everything that is waiting ----------
async function waiting() {
  const list = await allRecordings();
  for (const r of list.filter(r => r.delen === null && (!rec || r.id !== rec.id))) {
    r.delen = (await partsOf(r.id)).length;   // the page closed mid-recording: keep what was stored
    if (r.delen) await saveRecording(r); else await forget(r.id);
  }
  return (await allRecordings()).filter(r => r.delen).sort((a, b) => a.gemaakt - b.gemaakt);
}
async function sendAll() {
  const list = await waiting();
  if (!list.length) return;
  show('bezig', text('sending'), list.length > 1 ? text('recordings', list.length) : '');
  let seconds = 0;
  try { for (const r of list) seconds = await deliver(r); }
  catch {
    const left = (await waiting()).length;
    show('fout', text('notSent'), left === 1 ? text('oneLeft') : text('manyLeft', left), {waiting: true});
    return;
  }
  show('opgeslagen', text('saved'), text('savedNote', clock(seconds)));
  setTimeout(() => { if (!rec && $('knop').dataset.stand === 'opgeslagen') show('klaar', text('ready')); }, 3000);
}
async function discardOldest() {
  const list = await waiting();
  if (list.length) await discard(list[0].id);
  if ((await waiting()).length) sendAll(); else show('klaar', text('ready'), text('discarded'));
}

// ---------- Reachability ----------
async function ping() {
  let message = text('unreachable'), ok = false;
  try {
    const {status, payload} = await api('/api/status');
    if (status === 200 && payload.ok === true) { message = text('reachable'); ok = true; }
    else if (status === 200) message = text('starting');
    else if (status === 401) needKey(text('wrongKey'));
    else if (status === 503) message = text('notPaired');
  } catch { /* offline: keep the default text */ }
  $('bereik').textContent = message;
  $('dot').classList.toggle('ja', ok);
  return ok;
}

// ---------- Events ----------
$('knop').addEventListener('click', async () => {
  const stand = $('knop').dataset.stand;
  if (stand === 'opnemen') return stop();
  if (rec || stand === 'bezig') return;
  try { await start(); } catch { if (rec) release(); rec = null; show('fout', text('recordFailed'), text('tryAgain')); }
});
$('annuleer').addEventListener('click', event => confirmTwice(event.target, text('cancel'), cancel));
$('opnieuw').addEventListener('click', () => sendAll());
$('weggooien').addEventListener('click', event => confirmTwice(event.target, text('discard'), discardOldest));
$('koppel').addEventListener('submit', async event => {
  event.preventDefault();
  try { localStorage.setItem(KEY_NAME, $('sleutel').value.trim()); } catch { /* private mode */ }
  $('koppel').hidden = true;
  for (const id of ['knop', 'staat', 'sub']) $(id).hidden = false;
  if (await ping()) sendAll();
});
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible' && rec) keepAwake(); });
if ('serviceWorker' in navigator) navigator.serviceWorker.register('/sw.js').catch(() => {});
show('klaar', text('ready'));
if (!key()) needKey();
else ping().then(ok => ok && sendAll());
setInterval(() => { if (!rec && key()) ping(); }, 15000);
}
