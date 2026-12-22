// --- Module Summary ---
// What: Run the real phone page with an invented phone and Mac, do what a person does, and print what the screen says.
// Connects to: resources/telefoon/teksten.js and app.js, tests/test_phone_page.py; runs in the jsc tool of macOS.
// Phase: 16 — implementation 2026-12-22.
// Decisions: B31; no browser, network, microphone or real recording. Arguments: page folder, answer of the Mac, scenario.
const [folder, answer, scenario] = arguments;
const wait = ms => new Promise(done => setTimeout(done, ms));

// ---------- The screen ----------
const elements = {};
function element(id) {
  const listeners = {};
  return {id, dataset: {}, style: {}, hidden: false, textContent: '', innerHTML: '', value: 'new-key', classes: new Set(),
          classList: {toggle(name, on) { on ? elements[id].classes.add(name) : elements[id].classes.delete(name); }},
          setAttribute() {}, appendChild() {}, addEventListener(kind, work) { listeners[kind] = work; },
          fire(kind) { return listeners[kind]({target: this, preventDefault() {}}); }};
}
globalThis.document = {documentElement: {}, visibilityState: 'visible', createElement: () => element('bar'), addEventListener() {},
                       querySelectorAll: () => [], getElementById: id => elements[id] ||= element(id)};
document.getElementById('bereik').textContent = 'Connecting…';   // what index.html shows until the first answer
for (const id of ['koppel', 'dot', 'staat', 'koppelstaat']) document.getElementById(id);
elements.koppel.hidden = true;

// ---------- The phone ----------
const stored = new Map(scenario === 'unpaired' ? [] : [['dicteren-sleutel', 'key']]);
globalThis.localStorage = {getItem: name => stored.get(name) ?? null, setItem: (name, value) => stored.set(name, value)};
let worklet = null;
Object.defineProperty(globalThis, 'navigator', {value: {language: 'en-GB', mediaDevices: {
  enumerateDevices: async () => [], getUserMedia: async () => ({getAudioTracks: () => [{label: 'Phone'}], getTracks: () => []})}}});
globalThis.AudioContext = class {
  sampleRate = 48000; destination = {}; audioWorklet = {addModule: async () => {}};
  async resume() {} close() {} createMediaStreamSource() { return {connect() {}}; }
};
globalThis.AudioWorkletNode = class { port = {}; constructor() { worklet = this; } connect() {} };
globalThis.crypto = {getRandomValues: bytes => bytes.fill(7)};
globalThis.setInterval = () => 0;

// ---------- Storage on the phone: just enough of IndexedDB for app.js ----------
const tables = {opnames: new Map(), delen: new Map()};
const request = result => { const r = {result}; setTimeout(() => r.onsuccess?.(), 0); return r; };
globalThis.IDBKeyRange = {bound: from => from[0]};
const store = name => ({
  put: row => { tables[name].set(name === 'delen' ? row.id + '/' + row.index : row.id, row); },
  getAll: id => request([...tables[name].values()].filter(row => id === undefined || row.id === id)),
  delete: id => { for (const [key, row] of tables[name]) if (row.id === id) tables[name].delete(key); }});
globalThis.indexedDB = {open: () => request({transaction: () => {
  const t = {objectStore: store};
  setTimeout(() => t.oncomplete?.(), 10);
  return t;
}})};
if (scenario === 'waiting') {   // a recording that could not be sent the last time
  tables.opnames.set('abcdefabcdef', {id: 'abcdefabcdef', delen: 1, gemaakt: 1});
  tables.delen.set('abcdefabcdef/0', {id: 'abcdefabcdef', index: 0, pcm: new ArrayBuffer(32000)});
}

// ---------- The Mac ----------
const received = [];
globalThis.fetch = async (path, options) => {
  if (answer === 'offline') throw new Error('offline');
  if (answer === 'start-page') return {status: 200, json: async () => { throw new Error('not JSON'); }};
  received.push(path.replace(/[a-f0-9]{12,}/, 'ID'));
  const status = Number(answer);
  return {status, json: async () => status !== 200 ? {fout: 'no'} : path.endsWith('/klaar') ? {ok: true, opgeslagen: true, seconden: 2} : {ok: true}};
};

(async () => {
  load(folder + '/teksten.js');
  load(folder + '/app.js');
  await wait(120);
  if (scenario === 'record') {
    await elements.knop.fire('click');
    for (let i = 0; i < 750; i++) worklet.port.onmessage({data: new Float32Array(128).fill(0.2)});   // two seconds at 48 kHz
    await elements.knop.fire('click');
    await wait(60);
  }
  if (scenario === 'unpaired' || scenario === 'pair-again') { await elements.koppel.fire('submit'); await wait(60); }
  print(JSON.stringify({reach: elements.bereik.textContent, dot: elements.dot.classes.has('ja'), state: elements.staat.textContent,
                        asksKey: !elements.koppel.hidden, keyText: elements.koppelstaat.textContent, left: tables.opnames.size, received}));
  quit();
})().catch(error => { print('FAILED: ' + error + '\n' + error.stack); quit(1); });
