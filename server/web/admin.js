// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Administration page, without dependencies or requests to the outside. The data come from the API
// and are always written as text, never as HTML.
'use strict';
const $ = (id) => document.getElementById(id);
const KEY = 'palinsestra-token';
// Until the browser is closed, or for ever if the administrator asks for it.
const memory = (kind) => { try { return window[kind].getItem(KEY); } catch { return null; } };
let admin = memory('sessionStorage') || memory('localStorage') || '';
function keep(token, always) {
  admin = token;
  try {
    for (const s of [sessionStorage, localStorage]) s.removeItem(KEY);
    if (token) (always ? localStorage : sessionStorage).setItem(KEY, token);
  } catch { /* without storage you log in again every time */ }
}
let timer = null;

function say(text, bad) {
  $('message').textContent = text;
  $('message').className = bad ? 'bad' : '';
}

async function api(method, path, body) {
  const res = await fetch('v1/' + path, {
    method,
    headers: { Authorization: 'Bearer ' + admin },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (res.status === 401) logout();
  if (!res.ok) throw new Error(data.message || 'Errore ' + res.status);
  return data;
}

const when = (t) => t ? new Date(t).toLocaleString('it-IT', { dateStyle: 'short', timeStyle: 'short' }) : 'mai';
const size = (n) => n > 1e9 ? (n / 1e9).toFixed(1) + ' GB' : (n / 1e6).toFixed(1) + ' MB';

function list(id, items, empty) {
  const ul = $(id);
  // The focus stays on the button just used even if the list is redrawn.
  const focused = ul.contains(document.activeElement) ? document.activeElement.getAttribute('aria-label') : null;
  ul.replaceChildren(...(items.length ? items : [{ title: empty }]).map((item) => {
    const li = document.createElement('li');
    const box = document.createElement('div');
    box.append(item.title);
    for (const [text, bad] of item.lines || []) {
      const s = document.createElement('small');
      s.textContent = text;
      if (bad) s.className = 'bad';
      box.append(s);
    }
    li.append(box);
    for (const [label, action] of item.actions || []) {
      const b = document.createElement('button');
      b.type = 'button';
      b.textContent = label;
      b.setAttribute('aria-label', label + ' ' + item.title);
      b.onclick = () => run(b, action);
      li.append(b);
    }
    return li;
  }));
  if (focused) for (const b of ul.querySelectorAll('button')) if (b.getAttribute('aria-label') === focused) b.focus();
}

async function run(button, action) {
  button.disabled = true;
  say('Un momento…');
  try { say(await action() || 'Fatto.'); await load(); }
  catch (e) { say(e.message, true); }
  finally { button.disabled = false; }
}

// Estimate at 8 Mbit/s, typical of an HD channel.
function showSpace(s) {
  const spare = s.free - s.minFree;
  const hours = Math.floor(spare / 3.6e9);
  $('space').className = s.free === null || spare < 0 ? 'bad' : '';
  $('space').textContent = s.free === null ? 'Non riesco a leggere lo spazio libero: le registrazioni sono sospese.'
    : 'Spazio libero: ' + size(s.free) + '. ' + (spare < 0
      ? 'Troppo poco: le registrazioni sono sospese finché non superi ' + size(s.minFree) + '.'
      : 'Bastano per ' + (hours < 1 ? 'meno di un\'ora' : 'circa ' + hours + (hours === 1 ? ' ora' : ' ore')) + ' in HD, lasciando liberi ' + size(s.minFree) + '.');
}

function facts(all) {
  $('overview').replaceChildren(...Object.entries(all).map(([name, value]) => {
    const box = document.createElement('div'), dt = document.createElement('dt'), dd = document.createElement('dd');
    dt.textContent = name;
    dd.textContent = value;
    box.append(dt, dd);
    return box;
  }));
}

/// What calls for attention, at the top of the overview.
const alerts = { server: [], sources: [], guides: [] };
function showAlerts() {
  const all = [...alerts.server, ...alerts.sources, ...alerts.guides];
  $('alerts').hidden = !all.length;
  list('alerts', all.map(([title, text, to]) => ({ title, lines: [[text]], actions: to === 'panoramica' ? [] : [['Apri', async () => { location.hash = to; return 'Ecco.'; }]] })), '');
}

function showStatus(s) {
  showSpace(s.recordingSpace);
  $('playlist-url').value = s.playlistUrl;
  $('guide-url').value = s.guideUrl;
  const viewers = s.streams.reduce((n, x) => n + x.clients, 0);
  facts({
    Canali: s.ready ? s.channels.toLocaleString('it-IT') : 'li sto caricando…',
    'Stanno guardando': viewers === 0 ? 'nessuno' : viewers === 1 ? '1 dispositivo' : viewers + ' dispositivi',
    'Spazio libero': s.recordingSpace.free === null ? 'non si legge' : size(s.recordingSpace.free),
    'Conversioni per i browser': !s.conversion.available ? 'manca ffmpeg' : s.conversion.active ? s.conversion.active + ' in corso' + (s.conversion.video ? ', ' + s.conversion.video + ' con il video' : ', solo audio o contenitore') : 'nessuna in corso',
    'Acceso dalle': when(s.startedAt),
    Versione: s.update.known ? 'del ' + when(s.update.date) : 'non si sa',
  });
  showUpdate(s.update);
  alerts.server = [
    ...(s.update.stage === 'available' ? [['C\'è una versione nuova del server', modifications(s.update.changes.length) + (s.update.canRun ? ': si installa con un clic.' : ': ti dico come installarla.'), 'aggiornamenti']] : []),
    ...(s.conversion.available ? [] : [['Manca ffmpeg: nel browser alcuni canali non si vedranno', 'Rilancia lo script d\'installazione del server, che lo aggiunge.', 'panoramica']]),
    ...(s.recordingSpace.free !== null && s.recordingSpace.free < s.recordingSpace.minFree ? [['Spazio quasi finito: le registrazioni sono sospese', 'Libera spazio, o cambia cartella nelle impostazioni.', 'impostazioni']] : []),
    ...(s.ready && !s.channels ? [['Ancora nessun canale', 'Comincia aggiungendo una playlist.', 'playlist']] : []),
  ];
  showAlerts();
  list('streams', s.streams.map((x) => ({
    title: x.name,
    lines: [[x.source + ' · ' + (x.clients === 1 ? '1 dispositivo' : x.clients + ' dispositivi') + ' · ' + size(x.bytes) + ' · dalle ' + when(x.since)]],
  })), 'Nessuno sta guardando.');
}

// ------------------------------------------------------------------ updates

const modifications = (n) => n === 1 ? 'Una modifica' : n + ' modifiche';
// The script's steps, in the order in which it reports them.
const updateSteps = { asked: [0, 'Avvio l\'aggiornamento…'], download: [1, 'scarico le novità'], packages: [2, 'preparo il sistema'], tools: [3, 'preparo gli strumenti'], build: [4, 'compilo il server: è la parte più lunga'], install: [5, 'installo e riavvio: la pagina torna da sola tra poco'] };
let updating = false;

function showUpdate(u) {
  const job = u.job || {}, step = updateSteps[job.step];
  $('update-version').textContent = u.known
    ? 'Versione installata: del ' + when(u.date) + ' (' + u.commit + ')'
    : 'Questo server non sa che versione è: è stato installato a mano, oppure prima che gli script lo scrivessero. Aggiornalo una volta come spiegato qui sotto: da lì in poi lo trovi scritto qui.';
  // Just finished: the page itself may have changed.
  if (updating && job.step === 'done') { location.reload(); return; }
  updating = !!step;
  const done = job.step === 'done' ? ' L\'ultimo aggiornamento fatto da qui è riuscito, ' + when(job.at) + '.' : '';
  let text, bad = false;
  if (step) text = step[0] ? 'Passo ' + step[0] + ' di 5: ' + step[1] + '. Ci vogliono alcuni minuti; intanto il server funziona.' : step[1];
  else if (job.step === 'failed') { bad = true; text = 'L\'aggiornamento non è riuscito' + (job.error ? ': ' + job.error : '.') + ' Puoi riprovare, da qui o a mano.'; }
  else if (job.step === 'ignored') { bad = true; text = 'Il server non è riuscito ad avviare l\'aggiornamento da solo: fallo a mano una volta, poi il pulsante funzionerà.'; }
  else if (!u.known) text = '';
  else if (u.stage === 'checking') text = 'Controllo se c\'è una versione nuova…';
  else if (u.stage === 'current') text = '✓ Hai già l\'ultima versione. Ultimo controllo: ' + when(u.checkedAt) + '.' + done;
  else if (u.stage === 'available') text = 'C\'è una versione nuova' + (u.latest ? ', del ' + when(u.latest) : '') + ', con ' + modifications(u.changes.length).toLowerCase() + ':';
  else if (u.stage === 'failed') { bad = true; text = u.problem; }
  else text = done ? '✓' + done + ' Tra poco controllo se c\'è altro.' : 'Non ho ancora controllato.';
  $('update-state').textContent = text;
  $('update-state').className = bad ? 'bad' : '';
  $('update-progress').hidden = !step;
  const changes = !step && u.stage === 'available' ? u.changes : [];
  $('update-changes').hidden = !changes.length;
  $('update-changes').replaceChildren(...changes.slice(0, 8).concat(changes.length > 8 ? ['… e altre ' + (changes.length - 8)] : []).map((c) => {
    const li = document.createElement('li');
    li.textContent = '• ' + c;
    return li;
  }));
  $('update-run').hidden = !u.canRun || !!step || u.stage !== 'available';
  $('update-check').hidden = !u.known || !!step;
  // By hand: where the button is not there, or when it did not make it.
  const manual = !step && (!u.canRun || job.step === 'failed' || job.step === 'ignored');
  $('update-manual').hidden = !manual;
  $('update-how').textContent = u.kind === 'docker'
    ? 'Con Docker il server non può aggiornarsi da solo: un container non può ricostruire se stesso. Sul computer che lo ospita apri il terminale e lancia questo comando. Playlist, impostazioni e registrazioni restano.'
    : u.command ? 'Sul computer del server apri il terminale e lancia questo comando. Playlist, impostazioni e registrazioni restano.'
    : 'Rilancia il comando con cui hai installato il server: è lo stesso che lo aggiorna. Lo trovi nella guida «Installare il server», al capitolo «Aggiornare». Playlist, impostazioni e registrazioni restano.';
  $('update-command-row').hidden = !u.command;
  $('update-command').value = u.command || '';
  const link = $('menu').querySelector('a[href="#aggiornamenti"]');
  if (link) link.textContent = 'Aggiornamenti' + (u.stage === 'available' && !step ? ' ●' : '');
}
$('update-check').onclick = (e) => run(e.target, async () => {
  const u = await api('POST', 'update/check');
  return u.stage === 'available' ? 'C\'è una versione nuova.' : u.stage === 'current' ? 'Hai già l\'ultima versione.' : 'Controllo non riuscito.';
});
$('update-run').onclick = (e) => run(e.target, async () => {
  if (!confirm('Aggiornare il server adesso?\n\nCi vogliono alcuni minuti. Alla fine il server si riavvia: chi sta guardando vede una pausa di qualche secondo. Playlist, impostazioni e registrazioni restano.')) return 'Non è cambiato nulla.';
  await api('POST', 'update/run');
  return 'Aggiornamento avviato: puoi lasciare aperta questa pagina.';
});

const states = { scheduled: 'In programma', recording: 'In registrazione', done: 'Finita', failed: 'Non riuscita' };
let channels = [];

function margins(before, after) {
  const parts = [...(before > 0 ? [before + ' min prima'] : []), ...(after > 0 ? [after + ' min dopo'] : [])];
  return parts.length ? 'più ' + parts.join(' e ') : '';
}

const qualities = { good: 'Flusso buono', fair: 'Flusso con qualche problema', poor: 'Flusso con molti problemi' };
const mbit = (n) => (n / 1e6).toFixed(1).replace('.', ',') + ' Mbit/s';

function health(r) {
  if (!r.quality) return [];
  return [[[
    r.paused ? 'In pausa' : qualities[r.quality],
    ...(r.state === 'recording' && r.rate ? ['adesso ' + mbit(r.rate)] : []),
    ...(r.averageRate ? ['media ' + mbit(r.averageRate)] : []),
    ...(r.holeCount ? [r.holeCount + (r.holeCount === 1 ? ' interruzione' : ' interruzioni') + ', ' + r.lostSeconds + ' s persi'] : []),
    ...(r.streamErrors ? [r.streamErrors + ' errori nel flusso'] : []),
  ].join(' · ')]];
}

function showRecordings(all) {
  list('recordings', all.map((r) => ({
    title: r.title,
    lines: [
      [states[r.state] + ' · ' + r.channel + ' · ' + when(r.start) + ' – ' + when(r.stop) + ' · ' + size(r.bytes)],
      ...(margins(Math.round(r.before / 60), Math.round(r.after / 60)) ? [[margins(Math.round(r.before / 60), Math.round(r.after / 60))]] : []),
      ...health(r),
      ...(r.error ? [[r.error, true]] : []),
    ],
    actions: [
      ...(r.url ? [['Scarica', async () => { location.href = r.url; return 'Scaricamento avviato.'; }]] : []),
      ...(r.state === 'recording' ? [[r.paused ? 'Riprendi' : 'Pausa', () => api('POST', 'recordings/' + r.id + (r.paused ? '/resume' : '/pause')).then(() => r.paused ? 'Registrazione ripresa.' : 'Registrazione in pausa: questo tratto non resta nel file.')]] : []),
      ...(r.state === 'recording' ? [['Ferma', () => api('POST', 'recordings/' + r.id + '/stop').then(() => 'Registrazione fermata.')]] : []),
      ['Elimina', () => remove('«' + r.title + '», file compreso', 'recordings/' + r.id)],
    ],
  })), 'Nessuna registrazione.');
}

// Equal names told apart by the group.
async function loadChannels() {
  channels = (await api('GET', 'channels')).map((c) => ({ id: c.id, name: c.name, path: c.group, group: c.group.join(' › '), variants: c.variants, drm: c.drm, label: c.name + ' — ' + c.group.join(' › ') }));
  $('rec-channels').replaceChildren(...channels.map((c) => { const o = document.createElement('option'); o.value = c.label; return o; }));
  // Per le regole: anche i gruppi, con i loro sottogruppi.
  groupPlaces = new Map();
  for (const c of channels) for (let i = 1; i <= c.path.length; i++) groupPlaces.set('Gruppo: ' + c.path.slice(0, i).join(' › '), c.path.slice(0, i));
  $('rule-places').replaceChildren(...[...groupPlaces.keys(), ...channels.map((c) => c.label)].map((v) => { const o = document.createElement('option'); o.value = v; return o; }));
}

// At most 50 rows at a time: a playlist can have tens of thousands of channels.
let shownChannels = 0;
function showChannels(more) {
  const words = $('channel-text').value.toLowerCase().split(/\s+/).filter(Boolean);
  const found = channels.filter((c) => words.every((w) => c.label.toLowerCase().includes(w)));
  if (!more) { shownChannels = 0; $('channels').replaceChildren(); }
  const rows = found.slice(shownChannels, shownChannels + 50).map(channelRow);
  $('channels').append(...rows);
  shownChannels += rows.length;
  $('channel-count').textContent = found.length ? shownChannels + ' di ' + found.length + (found.length === 1 ? ' canale' : ' canali') : 'Nessun canale trovato.';
  $('channel-more').hidden = shownChannels >= found.length;
  if (more && rows.length) rows[0].querySelector('button').focus();
}

function plainButton(text, label, action) {
  const b = document.createElement('button');
  b.type = 'button';
  b.textContent = text;
  b.setAttribute('aria-label', label);
  b.onclick = action;
  return b;
}

function channelRow(c) {
  const li = document.createElement('li'), box = document.createElement('div'), group = document.createElement('small');
  group.textContent = c.group + (c.variants > 1 ? ' · ' + c.variants + ' versioni' : '') + (c.drm === 'yes' ? ' · DRM: protetto, il server non lo passa né lo registra' : c.drm ? ' · DRM? Forse protetto: si scopre aprendolo' : '');
  box.append(c.name, group);
  const links = document.createElement('div');
  links.className = 'links';
  links.hidden = true;
  const b = plainButton('Link', 'Link di ' + c.name, async () => {
    if (links.hidden) {
      b.disabled = true;
      // Outside v1: the same address used by TVs and apps.
      try { drawLinks(links, c, (await api('GET', '../tv/link?channel=' + encodeURIComponent(c.id))).versions, false); }
      catch (e) { say(e.message, true); return; }
      finally { b.disabled = false; }
    }
    links.hidden = !links.hidden;
    b.setAttribute('aria-expanded', String(!links.hidden));
    if (!links.hidden) b.focus();
  });
  b.setAttribute('aria-expanded', 'false');
  li.append(box, b, links);
  return li;
}

function drawLinks(box, c, versions, open) {
  const parts = [];
  for (const v of versions) {
    const of = versions.length > 1 ? ' · ' + v.name + ' (' + v.source + ')' : '';
    for (const [what, full, hidden] of [['Link del server', v.server, v.serverHidden], ['Link originale', v.url, v.hidden]]) {
      const p = document.createElement('p');
      p.textContent = what + of;
      parts.push(p);
      if (!full) { p.textContent += ': non c\'è, il server non può inoltrare questo canale.'; continue; }
      const code = document.createElement('code');
      code.textContent = open ? full : hidden;
      parts.push(code, plainButton('Copia', 'Copia ' + what.toLowerCase() + ' di ' + c.name + of, () => copyText(full, full === hidden ? 'Copiato.' : 'Copiato per intero: contiene credenziali, dallo solo a chi ti fidi.')));
    }
  }
  if (versions.some((v) => v.url !== v.hidden || v.server !== v.serverHidden)) {
    const b = plainButton(open ? 'Copri' : 'Mostra tutto', (open ? 'Copri le credenziali di ' : 'Mostra tutto il link di ') + c.name, () => {
      drawLinks(box, c, versions, !open);
      box.lastElementChild.focus();
    });
    parts.push(b);
  }
  box.replaceChildren(...parts);
}

async function copyText(text, done) {
  try { await navigator.clipboard.writeText(text); return say(done); } catch { /* Over http the modern clipboard is not available. */ }
  const back = document.activeElement, field = document.createElement('textarea');
  field.value = text;
  document.body.append(field);
  field.select();
  const ok = document.execCommand('copy');
  field.remove();
  back.focus();
  say(ok ? done : 'Copia non riuscita: seleziona il link e premi Ctrl+C.', !ok);
}

$('find-channel').onsubmit = async (e) => {
  e.preventDefault();
  const b = e.submitter;
  if (b) b.disabled = true;
  try { await loadChannels(); showChannels(false); say(''); }
  catch (x) { say(x.message, true); }
  finally { if (b) b.disabled = false; }
};
$('channel-more').onclick = () => showChannels(true);

const dayNames = ['lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato', 'domenica'];
$('rule-days').replaceChildren(...dayNames.map((d, i) => {
  const label = document.createElement('label');
  const box = document.createElement('input');
  label.className = 'check';
  box.type = 'checkbox';
  box.value = i + 1;
  label.append(box, d);
  return label;
}));
const hm = (m) => String(Math.floor(m / 60)).padStart(2, '0') + ':' + String(m % 60).padStart(2, '0');

let groupPlaces = new Map();
// Canali e gruppi scelti per la regola nel modulo: { label, id } o { label, group }.
let ruleWhere = [];
let ruleId = null;
let ruleEnabled = true;
const matchNames = { contains: 'nel titolo', startsWith: 'a inizio titolo', exact: 'titolo esatto', regex: 'espressione regolare' };
const filterWords = { title: 'titolo', subtitle: 'sottotitolo', description: 'trama' };

function showRules(all) {
  list('rules', all.map((r) => ({
    title: r.label || r.text,
    lines: [
      [[
        ...(r.label ? ['cerca «' + r.text + '»'] : []),
        matchNames[r.match] + (r.everywhere ? ' o nella trama' : ''),
        r.channel || 'tutti i canali',
        r.days.length ? r.days.map((d) => dayNames[d - 1]).join(', ') : 'tutti i giorni',
        ...(r.fromMinute !== undefined || r.toMinute !== undefined ? ['dalle ' + hm(r.fromMinute ?? 0) + ' alle ' + hm(r.toMinute ?? 1439)] : []),
        ...(r.keep ? ['tiene le ultime ' + r.keep] : []),
        ...(r.folder ? ['cartella ' + r.folder] : []),
        ...(r.limit ? ['fatte ' + r.made + ' di ' + r.limit] : []),
      ].join(' · ')],
      [r.enabled ? 'In programma: ' + r.planned : 'Spenta'],
      ...(r.blocked || []).map((b) => ['Non registra su ' + b.channel + ': ' + b.reason + '.', true]),
      ...(r.skipped ? [[(r.skipped === 1 ? 'Una trasmissione saltata' : r.skipped + ' trasmissioni saltate') + ': il fornitore non ha collegamenti liberi a quell\'ora. Si aspetta la replica.', true]] : []),
    ],
    actions: [
      ['Modifica', async () => { await editRule(r); return 'Cambia ciò che vuoi e salva.'; }],
      [r.enabled ? 'Spegni' : 'Accendi', () => api('PUT', 'rules/' + r.id, { ...r, enabled: !r.enabled }).then(() => 'Fatto.')],
      ['Elimina', () => remove('la regola «' + (r.label || r.text) + '»? Le registrazioni già fatte restano', 'rules/' + r.id)],
    ],
  })), 'Nessuna regola.');
}

function findChannel(text) {
  text = text.trim().toLowerCase();
  const c = channels.find((c) => c.label.toLowerCase() === text) || channels.find((c) => c.label.toLowerCase().startsWith(text));
  if (!c) throw new Error('Canale non trovato: sceglilo dall\'elenco.');
  return c;
}

function showRuleWhere() {
  $('rule-where').replaceChildren(...ruleWhere.map((w) => {
    const li = document.createElement('li');
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'plain';
    b.textContent = 'Togli';
    b.setAttribute('aria-label', 'Togli ' + w.label);
    b.onclick = () => { ruleWhere = ruleWhere.filter((x) => x !== w); showRuleWhere(); $('rule-channel').focus(); };
    li.append(w.label, ' ', b);
    return li;
  }));
}

// Aggiunge ciò che è scritto nella casella: un gruppo o un canale dell'elenco.
function addRulePlace() {
  const text = $('rule-channel').value.trim();
  if (!text) return;
  const group = groupPlaces.get(text);
  const place = group ? { label: text, group } : (() => { const c = findChannel(text); return { label: c.label, id: c.id }; })();
  if (!ruleWhere.some((w) => w.label === place.label)) ruleWhere.push(place);
  $('rule-channel').value = '';
  showRuleWhere();
}

const filterLines = (id) => $(id).value.split('\n').map((l) => l.trim()).filter(Boolean).map((l) => {
  const m = /^(titolo|sottotitolo|trama)\s*:\s*(.+)$/i.exec(l);
  return m ? { where: Object.keys(filterWords).find((k) => filterWords[k] === m[1].toLowerCase()), text: m[2] } : { where: 'any', text: l };
});
const filterText = (all) => (all || []).map((f) => (filterWords[f.where] ? filterWords[f.where] + ': ' : '') + f.text).join('\n');

function readRule() {
  const minutes = (id) => { const v = $(id).value; return v ? Number(v.slice(0, 2)) * 60 + Number(v.slice(3, 5)) : null; };
  const number = (id) => ($(id).value === '' ? null : Number($(id).value));
  // Scritto ma non ancora aggiunto: vale lo stesso.
  addRulePlace();
  return {
    text: $('rule-text').value,
    label: $('rule-label').value,
    match: $('rule-match').value,
    caseSensitive: $('rule-case').checked,
    everywhere: $('rule-everywhere').checked,
    channelIds: ruleWhere.filter((w) => w.id).map((w) => w.id),
    groups: ruleWhere.filter((w) => w.group).map((w) => w.group),
    days: [...$('rule-days').querySelectorAll('input:checked')].map((b) => Number(b.value)),
    fromMinute: minutes('rule-from'),
    toMinute: minutes('rule-to'),
    fromDate: $('rule-date-from').value || null,
    toDate: $('rule-date-to').value || null,
    minMinutes: number('rule-min') ?? 0,
    maxMinutes: number('rule-max') ?? 0,
    include: filterLines('rule-include'),
    exclude: filterLines('rule-exclude'),
    repeats: $('rule-repeats').value,
    before: number('rule-before'),
    after: number('rule-after'),
    folder: $('rule-folder').value,
    fileName: $('rule-file').value,
    keep: Number($('rule-keep').value),
    limit: number('rule-limit') ?? 0,
    priority: Number($('rule-priority').value),
    enabled: ruleEnabled,
  };
}

// Riempie il modulo con una regola (null = modulo vuoto per una nuova).
function fillRule(r) {
  ruleId = r ? r.id : null;
  ruleEnabled = r ? r.enabled : true;
  $('add-rule').reset();
  r = r || { match: 'contains', days: [], keep: 0 };
  const time = (m) => (m === undefined || m === null ? '' : hm(m));
  $('rule-text').value = r.text || '';
  $('rule-label').value = r.label || '';
  $('rule-match').value = r.match;
  $('rule-case').checked = !!r.caseSensitive;
  $('rule-everywhere').checked = !!r.everywhere;
  ruleWhere = [
    ...(r.channelIds || []).map((id, i) => ({ id, label: (channels.find((c) => c.id === id) || {}).label || (r.channelNames || [])[i] || id })),
    ...(r.groups || []).map((group) => ({ group, label: 'Gruppo: ' + group.join(' › ') })),
  ];
  showRuleWhere();
  for (const b of $('rule-days').querySelectorAll('input')) b.checked = r.days.includes(Number(b.value));
  $('rule-from').value = time(r.fromMinute);
  $('rule-to').value = time(r.toMinute);
  $('rule-date-from').value = r.fromDate || '';
  $('rule-date-to').value = r.toDate || '';
  $('rule-min').value = r.minMinutes || 0;
  $('rule-max').value = r.maxMinutes || 0;
  $('rule-include').value = filterText(r.include);
  $('rule-exclude').value = filterText(r.exclude);
  $('rule-repeats').value = r.repeats || 'skip';
  $('rule-before').value = r.before ?? '';
  $('rule-after').value = r.after ?? '';
  $('rule-folder').value = r.folder || '';
  $('rule-file').value = r.fileName || '';
  $('rule-keep').value = r.keep;
  $('rule-limit').value = r.limit || 0;
  $('rule-priority').value = r.priority ?? 1;
  // Le opzioni avanzate si aprono da sole solo se la regola ne usa.
  $('rule-more').open = !!(r.label || r.caseSensitive || r.fromDate || r.toDate || r.minMinutes || r.maxMinutes || (r.include || []).length || (r.exclude || []).length || (r.repeats && r.repeats !== 'skip') || r.before != null || r.after != null || r.folder || r.fileName || r.limit || (r.priority ?? 1) !== 1);
  $('rule-heading').textContent = ruleId ? 'Modifica la regola «' + (r.label || r.text) + '»' : 'Nuova regola';
  $('rule-cancel').hidden = !ruleId;
  $('rule-found').hidden = true;
  $('rule-regex-help').hidden = r.match !== 'regex';
}

async function editRule(r) {
  if (!channels.length) await loadChannels();
  fillRule(r);
  $('rule-box').open = true;
  $('rule-text').focus();
}

let editing = null;

function showUsers(all) {
  const chosen = $('tv-user').value;
  $('tv-user').replaceChildren(new Option('Tutti (vede ogni canale)', ''), ...all.map((u) => new Option(u.name, u.id)));
  if (all.some((u) => u.id === chosen)) $('tv-user').value = chosen;
  $('tv-url').textContent = new URL('tv', location.href).href;
  $('web-url').textContent = new URL('./', location.href).href;
  list('users', all.map((u) => ({
    title: u.name,
    lines: [[(u.hiddenGroups.length ? (u.hiddenGroups.length === 1 ? '1 gruppo nascosto' : u.hiddenGroups.length + ' gruppi nascosti') : 'Vede tutti i canali') + (u.recordings ? '' : ' · senza registrazioni') + (u.films ? '' : ' · senza film e serie') + (u.record ? '' : ' · non può registrare') + (u.providerLinks ? ' · vede i link originali' : '')]],
    actions: [
      ['Indirizzi e preferenze', () => editUser(u)],
      ['Elimina', async () => {
        const done = await remove('l\'utente «' + u.name + '»? I suoi indirizzi smetteranno di funzionare', 'users/' + u.id);
        if (editing === u.id && done === 'Eliminata.') closeUser();
        return done;
      }],
    ],
  })), 'Nessun utente.');
}

async function editUser(u) {
  const groups = await api('GET', 'groups');
  editing = u.id;
  $('h-edit-user').textContent = 'Preferenze di ' + u.name;
  showUserLinks(u);
  $('user-rename').value = u.name;
  for (const k of ['recordings', 'films', 'record', 'providerLinks']) $('user-' + k).checked = u[k];
  // The hidden groups that do not exist now too: they are not lost when saving.
  $('user-groups').replaceChildren(...[...new Set([...groups, ...u.hiddenGroups])].map((g) => {
    const label = document.createElement('label');
    const box = document.createElement('input');
    label.className = 'check';
    box.type = 'checkbox';
    box.value = g;
    box.checked = u.hiddenGroups.includes(g);
    label.append(box, g);
    return label;
  }));
  $('edit-user').hidden = false;
  $('h-edit-user').focus();
  return 'Ecco le preferenze di ' + u.name + '.';
}

function showUserLinks(u) {
  $('user-playlist').value = u.playlistUrl;
  $('user-guide').value = u.guideUrl;
  $('user-web').value = u.webUrl;
}

function closeUser() {
  editing = null;
  $('edit-user').hidden = true;
}

const settingKeys = ['recordingsDir', 'minFreeGb', 'marginBefore', 'marginAfter', 'maxConversions', 'updateHours', 'backupHours', 'backupKeep'];

function showSettings(s) {
  const m = margins(s.marginBefore, s.marginAfter);
  $('rec-margins').textContent = m ? 'All\'orario che scegli si aggiungono i margini: ' + m + '. Si cambiano in Impostazioni generali.' : '';
  for (const k of settingKeys) {
    // Never on top of what is being typed.
    if (!$('settings').contains(document.activeElement)) $('set-' + k).value = s[k];
    $('set-' + k).placeholder = s.defaults[k];
  }
}

const vpnStates = { off: 'Non ci passa ancora nulla', idle: 'Pronta: si collega quando serve', up: 'Collegata', connecting: 'Si collega…', down: 'Il server non risponde', failed: 'Non funziona' };
let vpnTargets = [];

function showVpn(v) {
  const names = Object.fromEntries(v.profiles.map((p) => [p.id, p.name]));
  $('vpn-problem').hidden = v.available && !v.problem;
  $('vpn-problem').textContent = v.available ? v.problem || '' : 'Manca il componente della VPN: rilancia lo script d\'installazione del server.';
  list('vpns', v.profiles.map((p) => ({
    title: p.name,
    lines: [
      [p.kindName + ' · ' + p.endpoint + (p.country ? ' · Paese: ' + p.country.toUpperCase() : ' · Paese non noto')],
      [(p.problem || (v.enabled ? vpnStates[p.state] : 'Spenta')) + (p.block ? ' · se cade, blocca' : ' · se cade, usa la rete normale'), v.enabled && (p.state === 'down' || p.state === 'failed')],
    ],
    actions: [
      ['Prova', () => api('POST', 'vpn/' + p.id + '/test').then((r) => { if (r.problem) throw new Error(p.name + ': ' + r.problem); return p.name + ' funziona.'; })],
      [p.block ? 'Non bloccare' : 'Se cade, blocca', () => api('PATCH', 'vpn/' + p.id, { block: !p.block }).then(() => 'Fatto.')],
      ['Paese', async () => { const c = prompt('Da che Paese esce ' + p.name + '? Due lettere, come it o ch', p.country); if (c === null) return 'Non è cambiato nulla.'; await api('PATCH', 'vpn/' + p.id, { country: c }); return 'Paese salvato.'; }],
      ['Elimina', () => remove('la VPN «' + p.name + '»? Ciò che ci passa torna alla rete normale', 'vpn/' + p.id)],
    ],
  })), 'Nessuna VPN: aggiungi la prima qui sotto.');
  list('vpn-rules', v.rules.map((r) => ({
    title: r.label,
    lines: [[(r.vpn ? 'Passa da ' + names[r.vpn] : 'Sempre dalla rete normale') + (r.auto ? ' · trovata da sola' : '')]],
    actions: [['Togli', () => api('DELETE', 'vpn/rules?target=' + encodeURIComponent(r.target)).then(() => 'Scelta tolta.')]],
  })), 'Nessuna scelta.');
  for (const [id, first, value] of [['vpn-everything', 'Rete normale', v.everything], ['vpn-via', 'Sempre dalla rete normale', $('vpn-via').value]]) {
    if (document.activeElement === $(id)) continue;
    $(id).replaceChildren(new Option(first, ''), ...v.profiles.map((p) => new Option(p.name, p.id)));
    $(id).value = value && names[value] ? value : '';
  }
  $('vpn-enabled').checked = v.enabled;
  $('vpn-auto').checked = v.auto;
}

let deviceTimer = null;

function deviceState(d) {
  if (!d.sync) return ['Collegato, ma ognuno ha le sue playlist'];
  if (d.busy) return ['Confronto le playlist…'];
  if (d.away) return ['Spento, o con Palinsestra chiusa: le modifiche gli arriveranno quando torna' + (d.last ? '. Uguali l\'ultima volta: ' + when(d.last) : '')];
  if (d.error) return [d.error, true];
  return [(d.last ? 'Uguali: ' + when(d.last) : 'In attesa') + (d.listsOnly ? ' · gruppi e ordine li decide lui' : '')];
}

function showDevices(s) {
  clearTimeout(deviceTimer);
  const patch = (d, body) => api('PATCH', 'devices/' + d.id, body).then(() => 'Fatto.');
  const answer = (d, m, choice) => api('POST', 'devices/' + d.id + '/missing', { list: m.list, choice }).then(() => 'Fatto.');
  list('devices', s.devices.flatMap((d) => [{
    title: d.name,
    lines: [[d.address], deviceState(d)],
    actions: [
      [d.sync ? 'Non tenere uguali' : 'Tieni uguali', () => d.sync || confirm('Le playlist del server e di «' + d.name + '» si uniranno, e gli arriveranno anche indirizzi e password. Continuo?') ? patch(d, { sync: !d.sync }) : 'Non è cambiato nulla.'],
      ...(d.sync ? [[d.listsOnly ? 'Uguali anche gruppi e ordine' : 'Gruppi e ordine li decide lui', () => patch(d, { listsOnly: !d.listsOnly })]] : []),
      ['Rinomina', async () => { const name = prompt('Nome del dispositivo', d.name); return name && name.trim() ? patch(d, { name }) : 'Non è cambiato nulla.'; }],
      ['Scollega', async () => { if (!confirm('Scollegare «' + d.name + '»? Le sue playlist restano come sono.')) return 'Non è cambiato nulla.'; await api('DELETE', 'devices/' + d.id); return 'Scollegato.'; }],
    ],
  }, ...d.missing.map((m) => ({
    title: m.goneHere ? '«' + m.name + '» non è più sul server. Che faccio con ' + d.name + '?' : '«' + m.name + '» non è più su ' + d.name + '. Che faccio sul server?',
    actions: [
      [m.goneHere ? 'Togli anche lì' : 'Togli anche dal server', () => answer(d, m, 'removeToo')],
      ['Rimettila', () => answer(d, m, 'restore')],
      ['Lascia così', () => answer(d, m, 'leave')],
    ],
  }))]), 'Nessun dispositivo associato.');
  $('device-sync').hidden = !s.devices.some((d) => d.sync);
  $('device-search').disabled = s.searching;
  $('device-search').textContent = s.searching ? 'Cerco in rete…' : 'Cerca in rete';
  $('found').hidden = !s.found.length;
  list('found', s.found.map((f) => ({
    title: f.name,
    lines: [[new URL(f.address).host + (f.pairing ? ' · sta mostrando un codice' : ' · fatti mostrare il codice')]],
    actions: [['Scegli', () => { $('device-address').value = new URL(f.address).host; setTimeout(() => $('device-code').focus(), 100); return 'Scrivi il codice che vedi su ' + f.name + '.'; }]],
  })), '');
  if (s.searching || s.devices.some((d) => d.busy)) deviceTimer = setTimeout(loadDevices, 2000);
  return s;
}

const installSteps = {
  androidTv: ['Impostazioni › Sistema › Informazioni: premi OK sette volte su «Build sistema operativo».', 'Torna indietro, entra in «Opzioni sviluppatore» e accendi «Debug wireless» (se non c\'è, «Debug USB» o «Debug di rete»).', 'Con «Debug wireless» entraci, scegli «Associa dispositivo con codice di accoppiamento» e lascia il codice sullo schermo.'],
  fireTv: ['Impostazioni › La mia Fire TV › Informazioni: premi OK sette volte sulla prima voce.', 'Torna indietro, entra in «Opzioni sviluppatore» e accendi «Debug ADB». Se non c\'è, è una Fire TV nuova con Vega OS: lì le app Android non vanno.'],
  lg: ['Crea un account gratuito su webostv.developer.lge.com.', 'Dal negozio della TV installa «Developer Mode», entra con l\'account e accendi «Dev Mode Status»: la TV si riavvia.', 'Riapri «Developer Mode», accendi «Key Server» e lascia l\'app aperta: il codice è la «Passphrase».'],
};
const installStages = {
  pairing: 'Abbino la TV…', connect: 'Mi collego alla TV…', authorize: 'Guarda la TV: chiede se consentire il debug. Scegli «Consenti» (o «OK»).',
  install: 'La TV la sta installando: può volerci qualche minuto…', off: 'Spengo il debug…',
};
let installer = null, installTimer = null;
const installKind = () => $('install-kind').value === 'lg' ? 'lg' : 'android';
const installTarget = () => installer && installer.targets.find((t) => t.kind === installKind() && t.address === $('install-address').value.trim());

function installFields() {
  const lg = installKind() === 'lg', t = installTarget();
  $('install-steps').replaceChildren(...installSteps[$('install-kind').value].map((s) => { const li = document.createElement('li'); li.textContent = s; return li; }));
  $('install-code-field').hidden = !lg && (!t || !t.wireless || t.paired);
  $('install-code-label').textContent = lg ? '«Passphrase» sulla TV (maiuscole comprese)' : 'Codice di sei cifre sulla TV';
  $('install-port-field').hidden = lg || !t || !t.wireless || t.paired || !!t.pair;
  $('install-off-field').hidden = lg;
}

function installDone(r) {
  const start = (r.updated ? 'Aggiornata' : 'Installata') + (r.name ? ' su ' + r.name : '') + ': versione ' + r.version + (r.opened ? ', già aperta. ' : '. ');
  if (r.kind === 'lg') return start + 'Adesso spegni «Key Server», ma lascia acceso «Dev Mode Status». Prima che passino 1000 ore premi «EXTEND» in «Developer Mode»: se scade, la TV toglie l\'app.';
  return start + (r.off ? 'Il debug sulla TV è spento.' : 'Il debug è ancora acceso: spegnilo sulla TV, in «Opzioni sviluppatore».');
}

function showInstaller(s) {
  clearTimeout(installTimer);
  installer = s;
  $('install-missing').hidden = s.available;
  $('install-url').textContent = new URL('installa/', location.href).href;
  list('install-files', s.packages.map((p) => ({ title: p.label, lines: [[p.name + ' · versione ' + p.version]] })), 'Ancora nessun file.');
  const found = s.targets.filter((t) => t.kind === installKind());
  $('install-targets').hidden = !found.length;
  list('install-targets', found.map((t) => ({
    title: t.name || 'TV trovata', lines: [[t.address + (t.kind === 'lg' && !t.keys ? ' · «Key Server» è spento' : '')]],
    actions: [['Scegli', () => { $('install-address').value = t.address; installFields(); return 'TV scelta.'; }]],
  })), '');
  $('install-search').disabled = s.searching || s.busy;
  $('install-search').textContent = s.searching ? 'Cerco…' : 'Cerca le TV pronte';
  $('install-go').disabled = s.busy || !s.available;
  $('install-state').className = s.stage === 'failed' ? 'bad' : '';
  $('install-state').textContent = s.stage === 'failed' ? s.problem : s.stage === 'done' ? installDone(s.result) : s.stage === 'send' ? 'Copio Palinsestra sulla TV: ' + s.percent + '%' : installStages[s.stage] || '';
  installFields();
  if (s.busy || s.searching) installTimer = setTimeout(loadInstaller, 1000);
  return s;
}

const loadInstaller = () => api('GET', 'installer').then(showInstaller).catch(() => {});
const installIdle = async () => {
  let s = await api('GET', 'installer');
  while (s.busy || s.searching) {
    showInstaller(s);
    await new Promise((done) => setTimeout(done, 1000));
    s = await api('GET', 'installer');
  }
  return showInstaller(s);
};

const loadDevices = () => api('GET', 'devices').then(showDevices).catch(() => {});

async function loadVpnTargets() {
  if (!channels.length) await loadChannels();
  vpnTargets = [...(await api('GET', 'vpn/targets')).map((t) => ({ label: t.label, body: { target: t.target } })), ...channels.map((c) => ({ label: c.label, body: { channel: c.id } }))];
  $('vpn-targets').replaceChildren(...vpnTargets.map((t) => { const o = document.createElement('option'); o.value = t.label; return o; }));
}

function showSources(sources) {
  alerts.sources = sources.filter((s) => s.enabled && s.error).map((s) => ['La playlist «' + s.name + '» non si aggiorna', s.error, 'playlist']);
  if (!sources.length) $('add-source').parentElement.open = true;
  showAlerts();
  list('sources', sources.map((s) => ({
    title: s.name,
    lines: [
      [s.location],
      [(s.enabled ? '' : 'Spenta · ') + (s.entries ?? 0) + ' voci · controllata: ' + when(s.checkedAt)],
      ...(s.error ? [['Errore: ' + s.error, true]] : []),
    ],
    actions: [
      ['Aggiorna', () => api('POST', 'refresh?source=' + encodeURIComponent(s.id)).then(() => 'Playlist aggiornata.')],
      [s.enabled ? 'Spegni' : 'Accendi', () => api('PATCH', 'sources/' + encodeURIComponent(s.id), { enabled: !s.enabled }).then(() => 'Fatto.')],
      ['Elimina', () => remove('la playlist «' + s.name + '»', 'sources/' + encodeURIComponent(s.id))],
    ],
  })), 'Nessuna playlist: aggiungi la prima qui sotto.');
}

async function load() {
  const [status, sources, guides, backups, recordings, users, settings, rules, vpn, devices, installing] = await Promise.all(['status', 'sources', 'guides', 'backups', 'recordings', 'users', 'settings', 'rules', 'vpn', 'devices', 'installer'].map((p) => api('GET', p)));
  showStatus(status);
  showRecordings(recordings);
  showUsers(users);
  showRules(rules);
  showVpn(vpn);
  showDevices(devices);
  showInstaller(installing);
  showSettings(settings);
  showSources(sources);
  alerts.guides = guides.filter((g) => g.error).map((g) => ['Una guida non si aggiorna' + (g.fromPlaylist ? '' : ': ' + g.name), g.error, 'guide']);
  showAlerts();
  list('guides', guides.map((g) => ({
    title: g.fromPlaylist ? 'Dichiarata da una playlist' : g.name,
    lines: [[g.location], ['Importata: ' + when(g.importedAt)], ...(g.error ? [['Errore: ' + g.error, true]] : [])],
    actions: g.fromPlaylist ? [] : [['Elimina', () => remove('la guida «' + g.name + '»', 'guides/' + encodeURIComponent(g.name))]],
  })), 'Nessuna guida.');
  list('backups', backups.map((b) => ({ title: when(b.at), lines: [[b.name + ' · ' + size(b.bytes)]] })), 'Ancora nessun backup.');
}

async function remove(what, path) {
  if (!confirm('Eliminare ' + what + (what.includes('?') ? '.' : '?'))) return 'Non è cambiato nulla.';
  await api('DELETE', path);
  return 'Eliminata.';
}

async function enter() {
  try {
    await load();
    $('login').hidden = true;
    $('panel').hidden = $('logout').hidden = false;
    say('');
    clearInterval(timer);
    timer = setInterval(() => { if (!document.hidden) { api('GET', 'status').then(showStatus).catch(() => {}); api('GET', 'recordings').then(showRecordings).catch(() => {}); api('GET', 'sources').then(showSources).catch(() => {}); loadDevices(); api('GET', 'vpn').then(showVpn).catch(() => {}); } }, 5000);
    loadChannels().catch(() => {});
  } catch (e) { say(e.message, true); }
}

function logout() {
  closeUser();
  keep('');
  clearInterval(timer);
  $('login').hidden = false;
  $('panel').hidden = $('logout').hidden = true;
}

$('login').onsubmit = (e) => {
  e.preventDefault();
  keep($('token').value.trim(), $('remember').checked);
  $('token').value = '';
  enter();
};
$('logout').onclick = () => { logout(); say('Accesso chiuso.'); $('token').focus(); };
$('rec-channel').onfocus = () => { if (!channels.length) loadChannels().catch(() => {}); };
$('add-recording').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const c = findChannel($('rec-channel').value);
    const start = $('rec-start').value ? new Date($('rec-start').value) : new Date();
    const stop = new Date(start.getTime() + $('rec-minutes').value * 60000);
    await api('POST', 'recordings', { channel: c.id, title: $('rec-title').value, start: start.toISOString(), stop: stop.toISOString() });
    e.target.reset();
    return 'Registrazione programmata.';
  });
};
$('rule-channel').onfocus = $('rec-channel').onfocus;
$('rule-place-add').onclick = () => { try { addRulePlace(); say(''); } catch (x) { say(x.message, true); } };
$('rule-channel').onkeydown = (e) => { if (e.key === 'Enter') { e.preventDefault(); $('rule-place-add').click(); } };
$('rule-match').onchange = () => { $('rule-regex-help').hidden = $('rule-match').value !== 'regex'; };
$('rule-cancel').onclick = () => { fillRule(null); say('Non è cambiato nulla.'); };
$('rules-export').onclick = (e) => run(e.target, async () => {
  const data = await api('GET', 'rules/export');
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' }));
  a.download = 'palinsestra-rules.json';
  a.click();
  URL.revokeObjectURL(a.href);
  return data.rules.length === 1 ? 'Una regola salvata nel file.' : data.rules.length + ' regole salvate nel file.';
});
$('rules-import').onclick = () => $('rules-file').click();
$('rules-file').onchange = () => run($('rules-import'), async () => {
  const file = $('rules-file').files[0];
  $('rules-file').value = '';
  if (!file) return 'Non è cambiato nulla.';
  let data;
  try { data = JSON.parse(await file.text()); } catch (x) { throw new Error('Non è un file di regole di Palinsestra.'); }
  const done = await api('POST', 'rules/import', Array.isArray(data) ? { rules: data } : data);
  return done.imported === 1 ? 'Una regola importata.' : done.imported + ' regole importate.';
});
$('rule-preview').onclick = (e) => {
  if (!$('add-rule').reportValidity()) return;
  run(e.target, async () => {
    const all = await api('POST', 'rules/preview', readRule());
    // Le prime bastano per capire se la regola è giusta.
    list('rule-found', [...all.slice(0, 8).map((f) => ({ title: f.title, lines: [[f.channel + ' · ' + when(f.start) + ' – ' + when(f.stop)]] })), ...(all.length > 8 ? [{ title: '… e altre ' + (all.length - 8) }] : [])], 'Niente nei prossimi 7 giorni.');
    $('rule-found').hidden = false;
    if (!all.length && ruleWhere.length) return 'Niente da registrare. Se i canali scelti sono protetti (DRM) o su YouTube, non si possono registrare.';
    return all.length === 1 ? 'Una trasmissione trovata.' : all.length + ' trasmissioni trovate.';
  });
};
$('add-rule').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const rule = readRule();
    await (ruleId ? api('PUT', 'rules/' + ruleId, rule) : api('POST', 'rules', rule));
    fillRule(null);
    return 'Regola salvata.';
  });
};
$('pair-tv').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    await api('POST', 'tv', { code: $('tv-code').value, user: $('tv-user').value || null });
    $('tv-code').value = '';
    return 'Collegato: tra pochi secondi mostra i canali.';
  });
};
$('device-search').onclick = async () => {
  try {
    let s = showDevices(await api('POST', 'devices/search'));
    while (s && s.searching) {
      await new Promise((done) => setTimeout(done, 1500));
      s = await loadDevices();
    }
    say($('found').hidden ? 'Nessun dispositivo nuovo. Palinsestra dev\'essere aperta lì, col codice sullo schermo: se non si trova, scrivi il suo indirizzo.' : 'Scegli il dispositivo.');
  } catch (e) { say(e.message, true); }
};
$('install-kind').onchange = () => { if (installer) showInstaller(installer); };
$('install-address').oninput = installFields;
$('install-file').onchange = async (e) => {
  const file = e.target.files[0];
  if (!file) return;
  e.target.disabled = true;
  say('Carico ' + file.name + '…');
  try {
    const res = await fetch('v1/installer/files', { method: 'POST', headers: { Authorization: 'Bearer ' + admin }, body: file });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.message || 'Errore ' + res.status);
    showInstaller(data);
    say('File pronto.');
  } catch (err) { say(err.message, true); }
  e.target.disabled = false;
  e.target.value = '';
};
$('install-search').onclick = async () => {
  try {
    await api('POST', 'installer/search', {});
    await installIdle();
    const found = installer.targets.filter((t) => t.kind === installKind());
    if (found.length === 1) { $('install-address').value = found[0].address; installFields(); }
    say(found.length ? 'Trovata.' : 'Nessuna TV pronta: controlla i passi qui sopra, o scrivi il suo indirizzo.');
  } catch (e) { say(e.message, true); }
};
$('install-form').onsubmit = async (e) => {
  e.preventDefault();
  $('install-go').disabled = true;
  const body = { kind: installKind(), address: $('install-address').value.trim(), code: $('install-code').value.trim() || null, off: $('install-off').checked };
  try {
    let t = installTarget();
    if (body.kind === 'android' && (!t || !t.port || (t.wireless && !t.paired && !t.pair && !$('install-port').value))) {
      await api('POST', 'installer/search', { address: body.address });
      await installIdle();
      t = installTarget();
    }
    if (t && t.wireless && !t.paired) {
      if (!body.code) throw new Error('Scrivi il codice di sei cifre che vedi sulla TV.');
      const port = Number($('install-port').value) || t.pair;
      if (!port) throw new Error('Scrivi anche la porta: sulla TV sono le cifre dopo i due punti, accanto al codice.');
      await api('POST', 'installer/pair', { ...body, off: undefined, port });
      if ((await installIdle()).stage === 'failed') return;
    }
    await api('POST', 'installer/install', body);
    const s = await installIdle();
    if (s.stage === 'done') $('install-code').value = '';
  } catch (err) { say(err.message, true); }
  finally { if (installer) $('install-go').disabled = installer.busy; }
};
$('device-sync').onclick = (e) => run(e.target, () => api('POST', 'devices/sync').then(() => 'Confronto avviato.'));
$('device-keep').onchange = (e) => { $('device-own').disabled = !e.target.checked; };
$('add-device').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const keep = $('device-keep').checked;
    await api('POST', 'devices', { address: $('device-address').value, code: $('device-code').value, sync: keep, listsOnly: keep && $('device-own').checked });
    e.target.reset();
    return keep ? 'Dispositivo associato: ora unisco le playlist.' : 'Dispositivo associato.';
  });
};
$('open-lists').onclick = (e) => run(e.target, async () => {
  // The page has its own permission: the administration token stays here.
  localStorage.setItem('palinsestra-remote', (await api('POST', 'lists')).token);
  location.href = 'lists/';
  return 'Apro…';
});
$('add-user').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const all = await api('POST', 'users', { name: $('user-name').value });
    e.target.reset();
    return editUser(all[all.length - 1]);
  });
};
$('edit-user').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    await api('PATCH', 'users/' + editing, {
      name: $('user-rename').value,
      recordings: $('user-recordings').checked,
      films: $('user-films').checked,
      record: $('user-record').checked,
      providerLinks: $('user-providerLinks').checked,
      hiddenGroups: [...$('user-groups').querySelectorAll('input:checked')].map((b) => b.value),
    });
    closeUser();
    return 'Preferenze salvate. I player le vedono al prossimo aggiornamento della playlist.';
  });
};
$('user-token').onclick = (e) => run(e.target, async () => {
  if (!confirm('Cambiare gli indirizzi? Quelli di adesso smetteranno di funzionare.')) return 'Non è cambiato nulla.';
  showUserLinks((await api('POST', 'users/' + editing + '/token')).find((u) => u.id === editing));
  return 'Indirizzi cambiati: dai i nuovi a chi li usa.';
});
$('user-close').onclick = () => { closeUser(); scrollTo(0, 0); };
$('settings').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const body = {};
    for (const k of settingKeys) {
      const v = $('set-' + k).value.trim();
      body[k] = v === '' ? null : k === 'recordingsDir' ? v : Number(v);
    }
    showSettings(await api('PATCH', 'settings', body));
    return 'Impostazioni salvate.';
  });
};
$('vpn-target').onfocus = () => loadVpnTargets().catch(() => {});
for (const [id, key] of [['vpn-enabled', 'enabled'], ['vpn-auto', 'auto']]) $(id).onchange = (e) => run(e.target, () => api('PATCH', 'vpn', { [key]: e.target.checked }).then(() => 'Fatto.'));
$('vpn-everything').onchange = (e) => { e.target.blur(); run(e.target, () => api('PATCH', 'vpn', { everything: e.target.value || null }).then(() => 'Fatto.')); };
$('add-vpn-rule').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const text = $('vpn-target').value.trim().toLowerCase();
    if (!vpnTargets.length) await loadVpnTargets();
    const t = vpnTargets.find((t) => t.label.toLowerCase() === text);
    if (!t) throw new Error('Non trovato: sceglilo dall\'elenco.');
    await api('PUT', 'vpn/rules', { ...t.body, vpn: $('vpn-via').value || null });
    $('vpn-target').value = '';
    return 'Scelta salvata: vale da subito.';
  });
};
$('add-vpn').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const file = $('vpn-file').files[0];
    if (file.size > 256 * 1024) throw new Error('Non è un file di configurazione VPN.');
    await api('POST', 'vpn', { name: $('vpn-name').value || file.name.replace(/\.(conf|ovpn)$/i, ''), config: await file.text(), username: $('vpn-user').value, password: $('vpn-password').value });
    e.target.reset();
    return 'VPN aggiunta: scegli che cosa ci passa.';
  });
};
$('refresh').onclick = (e) => run(e.target, () => api('POST', 'refresh').then(() => 'Playlist aggiornate.'));
$('backup').onclick = (e) => run(e.target, () => api('POST', 'backups').then(() => 'Backup fatto.'));
for (const [form, path, label] of [['source', 'sources', 'Playlist aggiunta.'], ['guide', 'guides', 'Guida aggiunta: si scarica in sottofondo.']]) {
  $('add-' + form).onsubmit = (e) => {
    e.preventDefault();
    run(e.submitter, async () => {
      const r = await api('POST', path, { name: $(form + '-name').value, location: $(form + '-location').value });
      e.target.reset();
      return r.error ? 'Aggiunta, ma non si carica: ' + r.error : label;
    });
  };
}
// WorldLiveTV: its component gives the list and the address, here you only tick.
$('wl-open').onclick = async (e) => {
  e.target.disabled = true;
  say('Chiedo l\'elenco a WorldLiveTV…');
  try {
    const { lists, chosen } = await api('GET', 'worldlive');
    // A WorldLiveTV playlist is already there: its choices are reopened and saved on it.
    const [editing, had] = Object.entries(chosen)[0] || [null, {}];
    $('wl-form').dataset.id = editing || '';
    $('wl-form').querySelector('button').textContent = editing ? 'Salva le scelte' : 'Aggiungi le liste scelte';
    const box = $('wl-lists');
    box.textContent = '';
    for (const l of lists) {
      const set = document.createElement('fieldset');
      const all = document.createElement('label');
      const main = Object.assign(document.createElement('input'), { type: 'checkbox' });
      main.dataset.list = l.id;
      main.checked = l.id in had;
      all.append(main, ' ' + l.name);
      set.append(all);
      for (const g of l.groups.length > 1 ? l.groups : []) {
        const row = document.createElement('label');
        const one = Object.assign(document.createElement('input'), { type: 'checkbox' });
        one.dataset.group = g.id;
        one.dataset.of = l.id;
        one.checked = (had[l.id] || []).includes(g.id);
        one.onchange = () => { if (one.checked) main.checked = true; };
        row.style.marginLeft = '1.5em';
        row.append(one, ' ' + g.name);
        set.append(document.createElement('br'), row);
      }
      box.append(set);
    }
    $('wl-form').hidden = false;
    say(lists.length ? 'Spunta le liste; senza gruppi spuntati vale tutta la lista.' : 'WorldLiveTV non offre liste in questo momento.');
  } catch (err) { say(err.message, true); }
  finally { e.target.disabled = false; }
};
$('wl-form').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const picks = {};
    for (const main of $('wl-lists').querySelectorAll('[data-list]')) {
      if (!main.checked) continue;
      picks[main.dataset.list] = [...$('wl-lists').querySelectorAll('[data-group]')]
        .filter((g) => g.dataset.of === main.dataset.list && g.checked).map((g) => g.dataset.group);
    }
    if (!Object.keys(picks).length) throw new Error('Spunta almeno una lista.');
    const id = $('wl-form').dataset.id;
    const r = await api('POST', 'worldlive', id ? { picks, id } : { picks });
    $('wl-form').hidden = true;
    return r.error ? 'Salvata, ma non si carica: ' + r.error : id ? 'Scelte di WorldLiveTV salvate.' : 'Liste di WorldLiveTV aggiunte.';
  });
};
for (const b of document.querySelectorAll('[data-copy]')) b.onclick = async () => {
  const field = $(b.dataset.copy);
  field.select();
  try { await navigator.clipboard.writeText(field.value); say('Copiato.'); }
  catch { say(document.execCommand('copy') ? 'Copiato.' : 'Premi Ctrl+C per copiare.'); }
};

// ----------------------------------------------------------------- sections

// One section at a time, chosen from the menu; the name is in the address, so "back" and bookmarks
// work.
const pages = [...document.querySelectorAll('#sections > section')];
const titleOf = (s) => s.querySelector('h2').textContent;
function showSection() {
  const now = pages.find((s) => '#' + s.id === location.hash) || pages[0];
  for (const s of pages) s.hidden = s !== now;
  for (const a of $('menu').querySelectorAll('a')) if (a.hash === '#' + now.id) a.setAttribute('aria-current', 'page'); else a.removeAttribute('aria-current');
  scrollTo(0, 0);
}
$('menu').replaceChildren(...pages.flatMap((s) => {
  const a = document.createElement('a');
  a.href = '#' + s.id;
  a.textContent = titleOf(s);
  a.onclick = () => say('');
  if (!s.dataset.group) return [a];
  const g = document.createElement('h3');
  g.textContent = s.dataset.group;
  return [g, a];
}));
addEventListener('hashchange', showSection);
showSection();

// The search looks at titles, fields and buttons of all the sections.
const flat = (t) => t.toLowerCase().normalize('NFD').replace(/\p{M}/gu, '');
const entries = pages.flatMap((s) => [...s.querySelectorAll('h2, h3, label, summary, legend, button[id], form > button, p')].map((e) => ({ s, e, text: e.textContent.trim() }))).filter((x) => x.text);
$('find').oninput = () => {
  const words = flat($('find').value).split(/\s+/).filter(Boolean), used = new Set();
  const found = !words.length ? [] : entries.filter((x) => words.every((w) => flat(titleOf(x.s) + ' ' + x.text).includes(w)))
    .sort((a, b) => (a.e.tagName === 'P') - (b.e.tagName === 'P')).filter((x) => (x.e.tagName !== 'P' || !used.has(x.s)) && used.add(x.s)).slice(0, 12);
  $('menu').hidden = !!words.length;
  $('matches').hidden = !words.length;
  $('matches').replaceChildren(...(found.length ? found : [null]).map((x) => {
    const li = document.createElement('li');
    if (!x) { li.textContent = 'Niente con queste parole.'; return li; }
    const b = document.createElement('button'), small = document.createElement('small');
    b.type = 'button';
    b.textContent = x.e.tagName === 'H2' || x.e.tagName === 'P' ? titleOf(x.s) : x.text;
    small.textContent = x.e.tagName === 'P' ? x.text.slice(0, 90) + '…' : x.e.tagName === 'H2' ? '' : titleOf(x.s);
    b.append(small);
    b.onclick = () => {
      $('find').value = '';
      $('find').oninput();
      location.hash = x.s.id;
      showSection();
      for (let up = x.e.parentElement; up && up !== x.s; up = up.parentElement) if (up.tagName === 'DETAILS') up.open = true;
      x.e.scrollIntoView({ block: 'center' });
      const field = x.e.control || (x.e.tagName === 'BUTTON' || x.e.tagName === 'SUMMARY' ? x.e : null);
      if (field) field.focus();
    };
    li.append(b);
    return li;
  }));
};

if (admin) enter();
