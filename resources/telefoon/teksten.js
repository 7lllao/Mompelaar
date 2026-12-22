// --- Module Summary ---
// What: Every text of the phone page in English and Dutch; the language of the phone decides.
// Connects to: index.html (data-t), app.js (text) and tests/test_phone_page.py.
// Phase: 15 — implementation 2026-12-22.
// Decisions: B31; English for every language that has no column here.
'use strict';
const LANGUAGE = (navigator.language || 'en').toLowerCase().startsWith('nl') ? 'nl' : 'en';
const TEXTS = {
  title: ['Mompelaar', 'Mompelaar'],
  connecting: ['Connecting…', 'Verbinden…'],
  enterKey: ['Enter the key', 'Sleutel invoeren'],
  keyLabel: ['Key', 'Sleutel'],
  whereKey: ['On your Mac: menu bar → Settings → Phone.', 'Op de Mac: menubalk → Instellingen → Telefoon.'],
  save: ['Save', 'Opslaan'],
  wrongKey: ['That key is not right. Enter it again.', 'Sleutel klopt niet. Voer hem opnieuw in.'],
  ready: ['Tap to record', 'Tik om op te nemen'],
  record: ['Record', 'Opnemen'],
  stopAndSend: ['Stop and send', 'Stoppen en versturen'],
  tapToStop: ['Tap to stop and send', 'Tik om te stoppen en te versturen'],
  microphone: ['Microphone: %s', 'Microfoon: %s'],
  noMicrophone: ['No microphone', 'Geen microfoon'],
  allowMicrophone: ['Allow the microphone for this page and try again.', 'Sta de microfoon toe voor deze pagina en probeer opnieuw.'],
  recordFailed: ['Recording failed', 'Opnemen lukt niet'],
  tryAgain: ['Try again.', 'Probeer opnieuw.'],
  finishing: ['Finishing…', 'Afronden…'],
  nothing: ['Nothing was recorded.', 'Niets opgenomen.'],
  sending: ['Sending…', 'Versturen…'],
  recordings: ['%s recordings', '%s opnames'],
  notSent: ['Not sent', 'Niet verstuurd'],
  oneLeft: ['1 recording is still on this phone. Is Tailscale on?', '1 opname staat nog op deze telefoon. Staat Tailscale aan?'],
  manyLeft: ['%s recordings are still on this phone. Is Tailscale on?', '%s opnames staan nog op deze telefoon. Staat Tailscale aan?'],
  saved: ['Saved on your Mac', 'Opgeslagen op de Mac'],
  savedNote: ['%s recorded. The text appears there as soon as Whisper is done.', '%s opname. De tekst verschijnt daar zodra Whisper klaar is.'],
  sendAgain: ['Send again', 'Opnieuw versturen'],
  discard: ['Discard recording', 'Opname weggooien'],
  discarded: ['Recording discarded.', 'Opname weggegooid.'],
  cancel: ['Cancel', 'Annuleren'],
  sure: ['Sure? Tap again', 'Zeker? Tik nog eens'],
  unreachable: ['Mac not reachable', 'Mac niet bereikbaar'],
  reachable: ['Mac reachable', 'Mac bereikbaar'],
  starting: ['Mac is starting…', 'Mac wordt gestart…'],
  notPaired: ['Mac not paired yet', 'Mac nog niet gekoppeld'],
};
const text = (name, value = '') => TEXTS[name][LANGUAGE === 'nl' ? 1 : 0].replace('%s', () => value);
document.documentElement.lang = LANGUAGE;
document.title = text('title');
document.querySelectorAll('[data-t]').forEach(element => { element.textContent = text(element.dataset.t); });
document.querySelectorAll('[data-t-label]').forEach(element => { element.setAttribute('aria-label', text(element.dataset.tLabel)); });
