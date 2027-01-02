// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Managing the playlists from another device on the home network. The same page is served by the
// webOS app (tv/webos/service/remote.js) and by the Android app (app/lib/src/remote_lists.dart):
// same requests, same responses. Full addresses and passwords never get this far.
//
// Three levels with the same rows (handle, name, switch): playlists, groups, channels. The address
// says where you are, so "back" works:
// #  ·  #list=ID  ·  #list=ID&in=SUBGROUPS_OF  ·  #list=ID&group=KEY  · #new  ·  #edit=ID  ·
// #settings=ID  ·  #import=ID  ·  #vpn  ·  #past[=ID[&of=content]]
// With `back` the choice of what to import returns to the server's administration, which opened it.
'use strict';
// Every text in English and Italian: the page follows the browser's language.
window.T = (en, it) => (/^it\b/i.test(navigator.language || '') ? it : en);
// The fixed texts of the page, which is written in Italian.
if (T(true, false)) {
  const texts = {
    'Playlist di Palinsestra': 'Palinsestra playlists', 'Indietro': 'Back',
    'Scrivi il codice mostrato sullo schermo di Palinsestra. Questo dispositivo resterà collegato.': 'Type the code shown on the Palinsestra screen. This device will stay linked.',
    'Codice di sei cifre': 'Six-digit code', 'Collega': 'Link', 'Modifica': 'Edit', 'Aggiorna adesso': 'Update now',
    'Altre impostazioni': 'Other settings', 'Esporta su file': 'Export to file', 'Togli': 'Remove', 'Cronologia': 'History',
    'Scarica senza accesso': 'Download without login', 'Scarica completo': 'Download complete', 'Annulla': 'Cancel',
    'Ordine e numeri dei canali': 'Order and numbers of the channels', 'Nazionale o regione': 'National or region',
    'Risparmio dati': 'Data saving', 'Spento: la qualità migliore': 'Off: the best quality', 'Fino a 720p': 'Up to 720p', 'Fino a 480p': 'Up to 480p', 'La qualità più leggera': 'The lightest quality',
    'Solo sulle reti a consumo (dati mobili, hotspot)': 'Only on metered networks (mobile data, hotspot)',
    'Per le linee lente o a consumo: i canali con più qualità si fermano a quella che scegli, fra le versioni di un canale si apre la più leggera, liste e guide si aggiornano da sole una volta al giorno al massimo. Un canale con una sola qualità non si può alleggerire. Le registrazioni restano alla qualità migliore.': 'For slow or metered lines: channels with several qualities stop at the one you choose, among the versions of a channel the lighter one opens, playlists and guides update by themselves once a day at most. A channel with only one quality cannot be made lighter. Recordings keep the best quality.',
    'Passa da': 'Goes through', 'Cerca': 'Search', 'Cerca…': 'Search…', 'Mostra tutti': 'Show all', 'Nascondi tutti': 'Hide all',
    'Ordine originale': 'Original order', 'Mostra altri': 'Show more', 'Aggiungi playlist': 'Add playlist',
    'Addon WorldLiveTV': 'WorldLiveTV add-on', 'Aggiorna adesso': 'Update now', 'Torna alla versione precedente': 'Go back to the previous version',
    'È la parte che apre i canali WorldLiveTV, fatta dagli autori di WorldLiveTV. Si aggiorna da solo, all\'avvio e ogni 6 ore.': 'It is the part that opens the WorldLiveTV channels, made by the WorldLiveTV authors. It updates by itself, on start and every 6 hours.',
    'Aggiorna tutte': 'Update all', 'Cronologia dell\'ordine': 'History of the order',
    'Scollega questo dispositivo': 'Unlink this device', 'Tipo di lista': 'Type of list',
    'Link (M3U, JSON o XML)': 'Link (M3U, JSON or XML)',
    'Xtream Codes (server, utente, password)': 'Xtream Codes (server, user, password)',
    'Indirizzi e password salvati non si possono rileggere: lascia vuoto ciò che non cambia.': 'Saved addresses and passwords cannot be read back: leave empty what does not change.',
    'I canali sono del progetto WorldLiveTV, non di Palinsestra. Spunta le liste che vuoi; senza gruppi spuntati vale tutta la lista.': 'The channels are from the WorldLiveTV project, not from Palinsestra. Tick the lists you want; without ticked groups the whole list applies.',
    'Link della playlist, o di un canale YouTube': 'Link of the playlist, or of a YouTube channel', 'tv.esempio.it:8080': 'tv.example.com:8080', 'Utente': 'User', 'Nome': 'Name',
    '(facoltativo)': '(optional)',
    'Link della guida XMLTV (facoltativo: di solito lo dice la lista)': 'Link of the XMLTV guide (optional: usually the list says it)',
    'Salva': 'Save', 'Aggiornamento automatico': 'Automatic update',
    'Adattivo: più spesso se la lista cambia spesso, più di rado se resta uguale': 'Adaptive: more often if the list changes often, less often if it stays the same',
    'Mostra da soli i gruppi che la lista aggiungerà': 'Show by themselves the groups the list will add',
    'User-Agent (solo se il fornitore lo chiede)': 'User-Agent (only if the provider asks for it)',
    'Quello di Palinsestra': 'Palinsestra\'s one', 'Accesso': 'Sign in',
    'Per cambiare utente, password o token senza riscrivere il link. Quelli salvati non si possono rileggere: lascia vuoto ciò che non cambia.': 'To change user, password or token without typing the link again. The saved ones cannot be read back: leave empty what does not change.',
    'Salva l\'accesso': 'Save the login', 'Guide TV': 'TV guides',
    'Aggiungi il link di una guida XMLTV': 'Add the link of an XMLTV guide', 'Aggiungi la guida': 'Add the guide',
    'Scegli più voci': 'Select several',
    'Scegli una guida per Paese': 'Choose a guide by country', 'Paese': 'Country', 'Aggiungi le guide scelte': 'Add the chosen guides',
    'Elenchi di EPGImport, letti adesso da GitHub: le guide le fanno altri, non Palinsestra. Quelle che non rispondono non si possono scegliere.': 'Lists of EPGImport, read now from GitHub: the guides are made by others, not by Palinsestra. Those that do not answer cannot be chosen.',
    'Regole': 'Rules',
    'Si riapplicano da sole a ogni aggiornamento, dalla prima all\'ultima. La lista originale non cambia.': 'They apply again by themselves at every update, from first to last. The original list does not change.',
    'Che cosa fare': 'What to do', 'Se il nome': 'If the name', 'Testo (maiuscole indifferenti)': 'Text (case ignored)',
    'Nome del gruppo (vuoto = nessun gruppo)': 'Name of the group (empty = no group)', 'Aggiungi la regola': 'Add the rule',
    'VPN accese': 'VPNs on',
    'Tutto ciò che non ha una scelta sua passa da': 'Everything that has no choice of its own goes through',
    'Per una sola playlist, gruppo o canale: aprilo dall\'elenco delle playlist, o tocca ⠿ accanto al nome.': 'For a single playlist, group or channel: open it from the list of playlists, or tap ⠿ next to the name.',
    'Se un canale non è disponibile da qui, cerca da sola la VPN giusta': 'If a channel is not available from here, find the right VPN by itself',
    'Usala solo per i canali che hai il diritto di vedere anche da qui, per esempio con il tuo abbonamento mentre sei in viaggio.': 'Use it only for channels you have the right to watch from here too, for example with your subscription while you are travelling.',
    'Controllo parentale': 'Parental control', 'Serve il PIN': 'The PIN is needed', 'Sblocca per': 'Unlock for', '30 minuti': '30 minutes', '1 ora': '1 hour', '2 ore': '2 hours', '4 ore': '4 hours',
    'PIN, da 4 a 8 cifre': 'PIN, 4 to 8 digits', 'Sblocca': 'Unlock', 'Scrivilo di nuovo': 'Type it again', 'Accendi': 'Turn on',
    'Scegli un PIN. I gruppi per adulti si bloccano da soli; poi scegli altri gruppi, canali o playlist intere. Il PIN servirà per guardarli e per cambiare le playlist, da qui e dalla TV.': 'Choose a PIN. The groups for adults are blocked by themselves; then you choose other groups, channels or whole playlists. The PIN will be needed to watch them and to change the playlists, from here and from the TV.',
    'Chi ha in mano la TV può sempre togliere l\'app o aprire la playlist altrove.': 'Whoever owns the TV can always remove the app or open the playlist elsewhere.',
    'Richiudi adesso': 'Lock again now', 'Gruppi da bloccare': 'Groups to block', 'Cerca un gruppo': 'Search a group', 'Ce ne sono altri: cerca per restringere.': 'There are more: search to narrow them down.',
    'Playlist intere': 'Whole playlists', 'Canali singoli': 'Single channels',
    'Nessuno. Per bloccarne uno aprilo dall\'elenco: tocca ⠿ accanto al nome, poi «Blocca con il PIN».': 'None. To block one open its group from the list: tap ⠿ next to the name, then “Block with the PIN”.',
    'Gruppi per adulti': 'Groups for adults', 'Nascondili del tutto finché non c\'è il PIN': 'Hide them completely until the PIN is typed', 'Si riconoscono da queste parole nel nome:': 'They are recognised by these words in the name:',
    'Altre parole, separate da virgole': 'Other words, separated by commas', 'Salva le parole': 'Save the words', 'Cambia il PIN o spegni': 'Change the PIN or turn it off', 'PIN attuale': 'Current PIN', 'PIN nuovo': 'New PIN', 'Cambia il PIN': 'Change the PIN', 'Spegni il controllo parentale': 'Turn parental control off',
    'Scelte fatte': 'Choices made', 'Aggiungi una VPN': 'Add a VPN',
    'Tutti i canali passano da una VPN, che resta collegata qualunque cosa guardi.': 'All channels go through a VPN, which stays connected whatever you watch.',
    'Solo per ciò che scelgo io': 'Only for what I choose',
    'Serve il file .ovpn (OpenVPN) o .conf (WireGuard) che dà il tuo servizio VPN. Vale solo per Palinsestra, non per il resto del dispositivo.': 'You need the .ovpn (OpenVPN) or .conf (WireGuard) file your VPN service gives you. It applies only to Palinsestra, not to the rest of the device.',
    'Oppure incolla il testo': 'Or paste the text', 'Testo del file': 'Text of the file', 'Casa': 'Home',
    'Utente (solo se il servizio lo chiede)': 'User (only if the service asks for it)', 'Aggiungi': 'Add',
    'Impostazioni': 'Settings', 'Canali modificati nell\'editor': 'Channels edited in the editor',
    'Solo quelle con un nome': 'Only those with a name',
    'Scegli che cosa importare': 'Choose what to import',
    'Scegli gruppi e canali prima di importare': 'Choose groups and channels before importing',
    'La lista non si legge, quindi non c\'è ancora niente da scegliere.': 'The list cannot be read, so there is nothing to choose yet.',
    'Riprova': 'Try again', 'Salta i canali già presenti': 'Skip the channels already present',
    'Stesso indirizzo o stesso tvg-id di un canale che hai già': 'Same address or same tvg-id as a channel you already have',
    'Che cosa cercare': 'What to search', 'Gruppi': 'Groups', 'Canali': 'Channels',
    'Cerca… (es. italia sport)': 'Search… (e.g. italy sport)', 'Tutti': 'All', 'Nessuno': 'None', 'Inverti': 'Invert',
    'Importa da soli i gruppi che la lista aggiungerà': 'Import by themselves the groups the list will add',
  };
  const inEnglish = (t) => { const k = t.replace(/\s+/g, ' ').trim(); return texts[k] ? t.replace(/\S[^]*\S|\S/, () => texts[k]) : t; };
  document.documentElement.lang = 'en';
  const walk = (n) => {
    if (n.nodeType === 3) { const t = inEnglish(n.data); if (t !== n.data) n.data = t; return; }
    if (n.nodeName === 'SCRIPT' || n.nodeName === 'STYLE') return;
    if (n.getAttribute) for (const a of ['aria-label', 'placeholder', 'title', 'alt']) if (n.hasAttribute(a)) n.setAttribute(a, inEnglish(n.getAttribute(a)));
    for (const c of [...n.childNodes]) walk(c);
  };
  walk(document.documentElement);
}
const KEY = 'palinsestra-remote';
const $ = (id) => document.getElementById(id);
const store = {
  get() { try { return localStorage.getItem(KEY); } catch (e) { return null; } },
  set(v) { try { if (v) localStorage.setItem(KEY, v); else localStorage.removeItem(KEY); } catch (e) { /* valid as long as the page is open */ } },
};
const thousands = (n) => n.toLocaleString(T('en-GB', 'it-IT'));

let token = store.get(), state = null;
let place = {};          // { list, in, group, form }
let rows = [], total = 0; // rows on screen and how many there are in all
let visit = 0;           // changes at every page: late responses are thrown away
let pending = 0, queue = Promise.resolve(), timer = null, sayTimer = null;

function say(text, bad, ms) {
  clearTimeout(sayTimer);
  $('message').textContent = text || '';
  $('message').className = bad ? 'bad' : '';
  if (text && !bad) sayTimer = setTimeout(() => say(''), ms || 4000);
}

/**
 * A request. Sometimes a TV's network accepts the connection and then goes
 * silent: after a few seconds it retries with a new one. Edits carry an `op`,
 * so whoever receives them twice carries them out only once.
 */
async function ask(path, data, wait) {
  const body = data ? JSON.stringify(Object.assign({ op: Date.now().toString(36) + Math.random().toString(36).slice(2) }, data)) : undefined;
  // A PIN sent twice would count as two attempts.
  const once = path === 'login' || path === 'api/unlock' || (path === 'api/parental' && !!data && ('pin' in data || 'current' in data));
  const tries = once ? 1 : data ? 30 : 3;
  let r, answer;
  for (let i = 1; !answer; i++) {
    const stop = new AbortController(), late = setTimeout(() => stop.abort(), once ? 15000 : wait || 4000);
    try {
      r = await fetch(path, { method: data ? 'POST' : 'GET', headers: token ? { Authorization: 'Bearer ' + token } : {}, body, signal: stop.signal });
      answer = await r.json();
    } catch (e) {
      // Nobody listening: retrying for long is pointless.
      if (i >= tries || (!stop.signal.aborted && i >= 3)) throw new Error(T('Palinsestra does not answer. Is it open and in the foreground?', 'Palinsestra non risponde. È aperta e in primo piano?'));
      if (!stop.signal.aborted) await new Promise((done) => setTimeout(done, 700));
    } finally { clearTimeout(late); }
  }
  if (r.status === 401 && token) { token = null; store.set(null); showLogin(); }
  // Parental control is on, there: the PIN, and then the same request again.
  if (r.status === 423) { await unlock(); return ask(path, data, wait); }
  if (!r.ok) throw new Error(answer.message);
  return answer;
}

/** Asks for the PIN. Together, several requests ask for it only once. */
let unlocking = null;
function unlock() {
  if (!unlocking) {
    unlocking = new Promise((done, failed) => {
      const box = $('pin-box'), input = $('pin-input');
      input.value = $('pin-error').textContent = '';
      let busy = false, open = false;
      $('pin-form').onsubmit = async (e) => {
        e.preventDefault();
        if (busy) return;
        busy = true;
        try { await ask('api/unlock', { pin: input.value.trim(), minutes: Number($('pin-for').value) }); open = true; box.close(); } catch (error) { $('pin-error').textContent = error.message; input.value = ''; input.focus(); }
        busy = false;
      };
      box.onclose = () => { input.value = ''; if (open) { done(); if (state && state.parental) state.parental = Object.assign({}, state.parental, { locked: false }); } else failed(new Error(T('The PIN is needed.', 'Serve il PIN.'))); };
      box.showModal();
    });
    const free = () => { unlocking = null; };
    unlocking.then(free, free);
  }
  return unlocking;
}

/** Sends the edits one at a time, in the order in which they are made. */
function change(path, data, done) {
  pending++;
  const mine = queue.then(async () => {
    try { state = await ask('api/' + path, data); say(done || ''); return true; } catch (e) { say(e.message, true); return false; } finally { pending--; }
  });
  queue = mine;
  return mine;
}

// --------------------------------------------------------------- where you are

const listNow = () => state && state.lists.find((l) => l.id === place.list);
const link = (parts) => '#' + Object.keys(parts).map((k) => k + '=' + encodeURIComponent(parts[k])).join('&');

function showLogin() {
  visit++;
  clearTimeout(timer);
  $('view').hidden = $('edit').hidden = $('settings').hidden = $('vpn').hidden = $('parental').hidden = $('past').hidden = $('import').hidden = $('back').hidden = true;
  document.body.className = '';
  $('login').hidden = false;
  $('title').textContent = 'Palinsestra';
  $('code').focus();
}

async function go() {
  if (!token) { showLogin(); return; }
  const mine = ++visit;
  const p = new URLSearchParams(location.hash.slice(1));
  place = { list: p.get('list') || p.get('edit') || p.get('settings') || p.get('past') || p.get('import'), import: p.has('import'), admin: p.has('back'), settings: p.has('settings'), past: p.has('past'), of: p.get('of'), in: p.get('in'), group: p.get('group'), form: p.has('new') || p.has('edit'), vpn: p.has('vpn'), parental: p.has('parental'), addon: p.has('addon') };
  $('search').value = '';
  $('export-choice').hidden = true;
  try {
    if (!state) state = await ask('api/state');
  } catch (e) {
    if (mine !== visit) return;
    say(e.message, true);
    if (token) setTimeout(() => { if (mine === visit) go(); }, 4000);
    return;
  }
  if (mine !== visit) return;
  if ((place.list && !listNow()) || (place.settings && !state.settings) || (place.vpn && !state.vpn) || (place.parental && !state.parental) || (place.addon && !state.worldlive) || (place.past && !state.history) || (place.import && !state.import)) { location.replace('#'); return; }
  // Nothing of this list has come in yet: first you choose.
  if (place.list && listNow().pending && state.import && !place.form && !place.settings && !place.past && !place.import) { location.replace(link({ import: place.list })); return; }
  $('login').hidden = true;
  $('import').hidden = !place.import;
  document.body.className = place.import ? 'importing' : '';
  $('edit').hidden = !place.form;
  $('settings').hidden = !place.settings;
  $('addon').hidden = !place.addon;
  $('parental').hidden = !place.parental;
  $('view').hidden = place.form || place.vpn || place.parental || place.addon || place.settings || place.past || place.import;
  $('past').hidden = !place.past;
  $('vpn').hidden = !place.vpn;
  $('back').hidden = !(place.form || place.list || place.vpn || place.parental || place.addon || place.past);
  $('back').href = place.import ? importBack() : (place.form || place.settings || place.past) && place.list ? link({ list: place.list }) : place.group !== null || place.in ? link({ list: place.list }) : '#';
  rows = [];
  $('rows').replaceChildren();
  scrollTo(0, 0);
  if (place.import) await openImport(); else if (place.settings) await openSettings(); else if (place.vpn) { $('title').textContent = T('VPNs on ', 'VPN su ') + state.device; $('vpn-add').reset(); drawVpn(); } else if (place.parental) { $('title').textContent = T('Parental control', 'Controllo parentale'); await openParental(); } else if (place.addon) { $('title').textContent = T('WorldLiveTV add-on', 'Addon WorldLiveTV'); addon = null; drawAddon(); await runAddon({}); } else if (place.past) await openPast(); else if (place.form) openForm(); else { frame(); await load(); }
  watch();
}

/** Country without numbering being looked at: only the reason is given. */
let peeked = -1;

/**
 * Possible orders: the list's, or the digital terrestrial numbers. First the
 * country, then "National" or a region; where they are missing it says why.
 */
function orders(now) {
  const select = $('sort'), region = $('sort-region'), option = (value, name) => new Option(name, value);
  const none = state.unnumbered || [], all = JSON.stringify([state.orders, none]);
  if (select.dataset.all !== all) {
    select.dataset.all = all;
    const group = (label, items) => { const g = document.createElement('optgroup'); g.label = label; g.append(...items); return g; };
    select.replaceChildren(option('list', T('As in the list', 'Come nella lista')), group(T('TV numbers (LCN)', 'Numeri della TV (LCN)'), state.orders.map((c, i) => option('c' + i, c.name))),
      ...(none.length ? [group(T('No numbering', 'Senza numerazione'), none.map((c, i) => option('n' + i, c.name)))] : []));
    peeked = -1;
  }
  const at = state.orders.findIndex((c) => c.items.some((o) => o.sort === now)), country = state.orders[at];
  select.value = peeked >= 0 ? 'n' + peeked : country ? 'c' + at : 'list';
  const regions = peeked < 0 && country && country.items.length > 1;
  $('sort-region-label').hidden = region.hidden = !regions;
  if (regions) { region.replaceChildren(...country.items.map((o, i) => option(o.sort, i ? o.name : T('National', 'Nazionale')))); region.value = now; }
  const note = peeked >= 0 ? none[peeked].note : country && !regions ? country.note || '' : '';
  $('sort-note').textContent = note;
  $('sort-note').hidden = !note;
}

/** Everything around the rows. */
function frame() {
  const list = listNow(), inside = !!list && !place.in && place.group === null;
  $('title').textContent = list ? list.name : T('Playlists on ', 'Playlist su ') + state.device;
  document.title = $('title').textContent + ' · Palinsestra';
  $('list-buttons').hidden = !inside;
  $('import-link').hidden = !state.import || !list || !list.enabled;
  if (inside) $('import-link').href = link({ import: list.id });
  $('refresh-one').hidden = $('settings-link').hidden = !state.settings;
  if (inside) { $('settings-link').href = link({ settings: list.id }); $('refresh-one').disabled = state.loading || !list.enabled; }
  $('export').hidden = !inside || !state.export || !list.enabled;
  if (!inside || !list.enabled) $('export-choice').hidden = true;
  $('sort-field').hidden = !inside || !list.enabled;
  if (inside) orders(list.sort);
  $('vpn-link').hidden = !state.vpn;
  $('parental-link').hidden = !state.parental;
  $('addon-link').hidden = !state.worldlive;
  $('order-past').hidden = !state.history || !state.lists.length;
  $('list-past').hidden = !state.history;
  if (inside) $('list-past').href = link({ past: list.id });
  $('route-field').hidden = !inside || !list.enabled || !hasVpn();
  if (inside && hasVpn()) routes($('route'), T('Like everything else (', 'Come tutto il resto (') + vpnName(state.vpn.everything) + ')', list.vpn);
  $('info').textContent = inside ? [list.where, about(list)].filter(Boolean).join(' · ') : '';
  $('home-buttons').hidden = $('leave').hidden = !!list;
  $('saver-field').hidden = !!list || !state.saver;
  if (!list && state.saver && !pending) {
    $('saver').value = state.saver.max === null ? '' : String(state.saver.max);
    $('saver-mobile-row').hidden = state.saver.mobile === undefined || state.saver.max === null;
    $('saver-mobile').checked = !!state.saver.mobile;
  }
  $('refresh').hidden = !state.lists.length;
  $('refresh').disabled = state.loading;
  $('refresh').textContent = state.loading ? T('Updating…', 'Aggiornamento in corso…') : T('Update all', 'Aggiorna tutte');
  $('subtitle').hidden = !list;
  $('subtitle').textContent = place.group !== null ? '' : T('Groups', 'Gruppi');
  $('all').hidden = $('none').hidden = !list || place.group !== null;
}

function about(l) {
  if (!l.enabled) return T('Off', 'Spenta');
  if (l.error) return l.error;
  if (l.pending) return T('Waiting: choose what to import', 'In attesa: scegli che cosa importare');
  if (l.count === null) return state.loading ? T('Loading…', 'Si sta caricando…') : T('Not loaded yet', 'Non ancora caricata');
  return l.count === 1 ? T('1 channel', '1 canale') : thousands(l.count) + T(' channels', ' canali');
}

/** Reads the rows of the current place; `more` adds the next ones. */
async function load(more) {
  const mine = visit, list = listNow(), q = $('search').value.trim();
  let shown = null;
  if (!list) {
    rows = state.lists.map((l) => ({ key: l.id, name: l.name, note: about(l), vpn: l.vpn, bad: l.enabled && !!l.error, shown: l.enabled, href: link({ list: l.id }) }));
    total = rows.length;
  } else if (!list.enabled) {
    rows = [];
    total = 0;
  } else {
    if (!rows.length) $('hint').textContent = T('One moment…', 'Un attimo…');
    // After an edit what was on screen is read again, not only the first part.
    // To choose several all of them are needed: “Select all” must not stop at the first part.
    const want = picking === visit ? Infinity : more ? rows.length + 1 : Math.max(1, rows.length);
    let next = more ? rows.slice() : [], answer;
    do {
      const data = { id: list.id, q, from: next.length };
      if (place.in) data.in = place.in;
      if (place.group !== null) data.group = place.group;
      try { answer = await ask('api/' + (place.group !== null ? 'channels' : 'groups'), data); } catch (e) { if (mine === visit) { $('hint').textContent = ''; say(e.message, true); } return; }
      if (mine !== visit || q !== $('search').value.trim()) return;
      next = next.concat(answer.items.map((i) => (place.group !== null
        ? { key: i.key, name: i.name, number: i.number, variants: i.variants, geo: i.geo, drm: i.drm, nolcn: i.nolcn, vpn: i.vpn, shown: i.shown }
        : { key: i.key, name: i.name, note: i.count === 1 ? T('1 channel', '1 canale') : thousands(i.count) + T(' channels', ' canali'), vpn: i.vpn, shown: i.shown, href: i.shown ? link(i.sub ? { list: list.id, in: i.key } : { list: list.id, group: i.key }) : null })));
    } while (answer.items.length && next.length < want && next.length < answer.total);
    rows = next;
    total = answer.total;
    shown = answer;
    if (answer.name) $('title').textContent = answer.name;
  }
  $('search-field').hidden = !list || !list.enabled || (!q && (!shown || shown.of < 12));
  $('bulk').hidden = !shown || (!q && shown.of < 2);
  $('reset').hidden = !!q;
  $('all').textContent = q ? T('Show the found ones', 'Mostra i trovati') : T('Show all', 'Mostra tutti');
  $('none').textContent = q ? T('Hide the found ones', 'Nascondi i trovati') : T('Hide all', 'Nascondi tutti');
  $('hint').textContent = !list
    ? (rows.length ? '' : T('No playlists. Palinsestra contains no channels: add a legal list of yours.', 'Nessuna playlist. Palinsestra non contiene canali: aggiungi una tua lista legale.'))
    : !list.enabled ? T('Turn the playlist on from the list to choose groups and channels.', 'Accendi la playlist dall\'elenco per scegliere gruppi e canali.')
      : !total ? (q ? T('No results.', 'Nessun risultato.') : T('There is nothing here.', 'Qui non c\'è niente.'))
        : q ? thousands(total) + (total === 1 ? T(' found.', ' trovato.') : T(' found.', ' trovati.'))
          : place.group !== null ? T('Drag ⠿ to change the order, or tap it for other choices.', 'Trascina ⠿ per cambiare l\'ordine, o toccalo per altre scelte.')
            : thousands(shown.shown) + T(' visible of ', ' visibili su ') + thousands(shown.of) + T('. Drag ⠿ to change the order, or tap it for other choices. Tap a group for its channels.', '. Trascina ⠿ per cambiare l\'ordine, o toccalo per altre scelte. Tocca un gruppo per i suoi canali.');
  $('more').hidden = rows.length >= total;
  draw();
}

// --------------------------------------------------- the WorldLiveTV add-on

// Same texts as app/lib/src/ui/addon_section.dart.
let addon = null, addonBusy = false;

function drawAddon() {
  const a = addon || {};
  $('addon-version').textContent = !addon ? T('One moment…', 'Un attimo…') : a.installed ? T('Installed version: ', 'Versione installata: ') + a.installed : T('Not downloaded yet', 'Non ancora scaricato');
  $('addon-checked').textContent = !addon ? '' : !a.checked ? T('Not checked yet', 'Non ho ancora controllato')
    : T('Last check: ', 'Ultimo controllo: ') + when(a.checked) + (a.error ? T(', failed (', ', non riuscito (') + a.error + T('). It tries again by itself.', '). Riprova da solo.') : T(', succeeded', ', riuscito'));
  $('addon-skipped').hidden = !a.skipped;
  $('addon-skipped').textContent = a.skipped ? T('You set aside version ', 'Hai messo da parte la versione ') + a.skipped + T(': the automatic check skips it until a newer one comes out. “Update now” installs it again.', ': il controllo automatico la salta finché non ne esce una più nuova. «Aggiorna adesso» la rimette.') : '';
  $('addon-rollback').hidden = !a.previous;
  $('addon-rollback').textContent = T('Go back to the previous version', 'Torna alla versione precedente') + (a.previous ? ' (' + a.previous + ')' : '');
  $('addon-update').disabled = $('addon-rollback').disabled = addonBusy;
}

async function runAddon(data, done) {
  const mine = visit;
  addonBusy = true;
  drawAddon();
  if (data.do) say(T('One moment…', 'Un attimo…'));
  let said = '', bad = false;
  try { addon = await ask('api/addon', data, 200000); if (done) said = done(); } catch (e) {
    said = e.message;
    bad = true;
    // The failed check is written down: version and time are still shown.
    if (data.do && token) try { addon = await ask('api/addon', {}, 60000); } catch (x) { /* the reason is said below */ }
  }
  addonBusy = false;
  if (mine !== visit) return;
  if (said || data.do) say(said, bad);
  drawAddon();
  if (!bad && addon.updating) setTimeout(() => { if (mine === visit && !addonBusy) runAddon({}); }, 2000);
}

$('addon-update').onclick = () => {
  const before = addon && addon.installed;
  runAddon({ do: 'update' }, () => (addon.installed === before ? T('✓ You already have the latest version.', '✓ Hai già l\'ultima versione.') : T('✓ Updated: ', '✓ Aggiornato: ') + addon.installed + '.'));
};
$('addon-rollback').onclick = () => {
  if (!confirm(T('Go back to ', 'Tornare alla versione ') + addon.previous + '?\n\n' + T('Version ', 'La versione ') + addon.installed + T(' is set aside: the automatic check does not install it again until a newer one comes out. To have it back press “Update now”.', ' viene messa da parte: il controllo automatico non la rimette finché non ne esce una più nuova. Per riaverla premi «Aggiorna adesso».'))) return;
  runAddon({ do: 'rollback', from: addon.installed }, () => T('✓ You are now using version ', '✓ Adesso usi la versione ') + addon.installed + '.');
};

// ------------------------------------------------------------------------ rows

let drawn = '';
function draw() {
  pickRows();
  const now = JSON.stringify([rows, visit, picking, $('search').value, state.vpn && state.vpn.profiles.map((p) => p.name)]);
  if (now === drawn && $('rows').children.length === rows.length) return;
  drawn = now;
  const active = document.activeElement, at = active && active.closest && active.closest('li');
  const focus = at ? [at.dataset.key, active.className] : null;
  $('rows').replaceChildren(...rows.map(row));
  if (focus) {
    const same = [...$('rows').children].find((li) => li.dataset.key === focus[0]);
    const target = same && [...same.querySelectorAll('button, a, input')].find((x) => x.className === focus[1]);
    if (target) target.focus();
  }
}

function element(tag, className, text) {
  const e = document.createElement(tag);
  if (className) e.className = className;
  if (text !== undefined) e.textContent = text;
  return e;
}

function row(r) {
  const li = element('li', r.shown === false ? 'off' : '');
  li.dataset.key = r.key;
  const handle = element('button', 'handle', '⠿');
  handle.setAttribute('aria-label', T('Move ', 'Sposta ') + r.name);
  drag(li, handle, r);
  const name = element(r.href ? 'a' : 'div', 'name', r.name);
  if (r.href) name.href = r.href;
  if (r.note) name.append(element('small', r.bad ? 'bad' : '', r.note));
  const tick = ticker();
  li.append(tick ? tick.tick({ id: r.key, name: r.name }) : handle);
  if (r.number !== undefined && r.number !== null) li.append(element('span', 'number', String(r.number)));
  if (r.favorite) name.append(element('small', '', T('★ Favourite', '★ Preferito')));
  if (r.geo) name.append(element('small', '', T('Blocked by country', 'Bloccato per Paese')));
  if (r.drm) name.append(element('small', '', r.drm === 'yes' ? T('DRM: protected, not recorded', 'DRM: protetto, non si registra') : T('DRM? Perhaps protected', 'DRM? Forse protetto')));
  if (r.variants > 1) name.append(element('small', '', r.variants + T(' versions', ' versioni')));
  if (r.nolcn) name.append(element('small', '', T('Without an LCN number', 'Senza numero LCN')));
  if (r.vpn !== undefined && hasVpn()) name.append(element('small', '', '⇄ ' + (r.vpn ? 'VPN ' : '') + vpnName(r.vpn)));
  li.append(name);
  if (r.shown !== undefined) {
    const box = element('input', 'switch');
    box.type = 'checkbox';
    box.setAttribute('role', 'switch');
    box.checked = r.shown;
    box.setAttribute('aria-label', (place.list ? T('Show ', 'Mostra ') : T('Playlist on: ', 'Playlist accesa: ')) + r.name);
    box.onchange = async () => {
      r.shown = box.checked;
      await (place.list ? change('show', where({ key: r.key, shown: box.checked })) : change('edit', { id: r.key, enabled: box.checked }));
      settle();
    };
    li.append(box);
  }
  return li;
}

const where = (data) => Object.assign({ id: place.list }, place.in ? { in: place.in } : {}, place.group !== null ? { group: place.group } : {}, data);

/** Reads again when there are no other edits in the queue. */
function settle() {
  if (!pending) { frame(); load(); }
}

async function moveTo(r, to) {
  // On screen right away, then the confirmation.
  const from = rows.indexOf(r);
  if (from < 0) return;
  if (!$('search').value.trim() && to >= 0) { rows.splice(from, 1); rows.splice(to, 0, r); draw(); }
  const send = (n) => (place.list ? ['place', where({ key: r.key, to: n })] : ['move', { id: r.key, to: n }]);
  // The previous place can only be known by looking at the whole list.
  const back = $('search').value.trim() ? null : send(from);
  if (await change(...send(to)) && back) offerUndo(T('Moved “', 'Spostato «') + r.name + T('”.', '».'), back);
  settle();
}

/** Offers for a few seconds to undo what has just been done. */
function offerUndo(text, back) {
  say(text + ' ', false, 8000);
  const button = element('button', 'undo', T('Undo', 'Annulla'));
  $('message').append(button);
  button.onclick = async () => { say(''); await change(...back); settle(); };
}

function drag(li, handle, r) {
  let start = null, moved = false, scroll = 0;
  const step = () => { if (start === null) return; if (scroll) scrollBy(0, scroll); requestAnimationFrame(step); };
  handle.onpointerdown = (e) => {
    if (e.button || $('search').value.trim()) return;
    start = e.clientY;
    moved = false;
    handle.setPointerCapture(e.pointerId);
    requestAnimationFrame(step);
  };
  handle.onpointermove = (e) => {
    if (start === null || (!moved && Math.abs(e.clientY - start) < 6)) return;
    moved = true;
    li.classList.add('moving');
    scroll = e.clientY < 90 ? -9 : e.clientY > innerHeight - 90 ? 9 : 0;
    const over = [...$('rows').children].find((x) => { const b = x.getBoundingClientRect(); return x !== li && e.clientY > b.top && e.clientY < b.bottom; });
    if (!over) return;
    const b = over.getBoundingClientRect(), after = e.clientY > b.top + b.height / 2;
    $('rows').insertBefore(li, after ? over.nextSibling : over);
    // Moving the row in the document may lose the pointer.
    if (!handle.hasPointerCapture(e.pointerId)) try { handle.setPointerCapture(e.pointerId); } catch (error) { /* already lifted */ }
  };
  const end = () => {
    if (start === null) return;
    start = null;
    scroll = 0;
    li.classList.remove('moving');
    const to = [...$('rows').children].indexOf(li);
    if (moved && to !== rows.indexOf(r)) moveTo(r, to);
  };
  handle.onpointerup = end;
  handle.onpointercancel = end;
  handle.onclick = () => {
    if (moved) { moved = false; return; }
    const open = li.querySelector('.moves');
    for (const m of document.querySelectorAll('.moves')) m.remove();
    if (open) return;
    const i = rows.indexOf(r), bar = element('div', 'moves');
    const choice = (text, to) => { const b = element('button', '', text); b.onclick = () => moveTo(r, to); bar.append(b); };
    choice(T('To the top', 'In cima'), 0);
    if (!$('search').value.trim()) {
      if (i > 0) choice(T('Up', 'Su'), i - 1);
      if (i < rows.length - 1) choice(T('Down', 'Giù'), i + 1);
    }
    choice(T('To the bottom', 'In fondo'), -1);
    if (place.group !== null && state.favorites && r.shown !== false) {
      const star = element('button', '', r.favorite ? T('★ Remove from the favourites', '★ Togli dai preferiti') : T('☆ Add to the favourites', '☆ Aggiungi ai preferiti'));
      star.onclick = async () => { await change('favorite', where({ key: r.key, on: !r.favorite }), T('Saved.', 'Salvato.')); settle(); };
      bar.append(star);
    }
    if (place.group !== null && state.settings && r.shown !== false) {
      const label = element('label', '', T('Number (empty = the list\'s one)', 'Numero (vuoto = quello della lista)')), input = element('input');
      input.inputMode = 'numeric';
      input.maxLength = 5;
      input.className = 'number-input';
      input.value = r.number === undefined || r.number === null ? '' : String(r.number);
      input.onchange = async () => { const text = input.value.trim(); input.blur(); await change('number', where({ key: r.key, number: text ? Number(text) : null }), T('Saved.', 'Salvato.')); bar.remove(); settle(); };
      label.append(input);
      bar.append(label);
    }
    if (hasVpn()) {
      const label = element('label', '', T('Goes through', 'Passa da')), select = document.createElement('select');
      select.className = 'route';
      routes(select, place.group !== null ? T('Like the group', 'Come il gruppo') : place.list ? T('Like the playlist', 'Come la playlist') : T('Like everything else (', 'Come tutto il resto (') + vpnName(state.vpn.everything) + ')', r.vpn);
      select.onchange = async () => { await setRoute(r, select.value); settle(); };
      label.append(select);
      bar.append(label);
    }
    // Only where there is parental control, in the app's service for LG TVs.
    if (state.parental) {
      const b = element('button', '', T('⚿ Block with the PIN', '⚿ Blocca con il PIN'));
      b.onclick = async () => {
        if (state.parental.off) { location.hash = '#parental'; return; }
        if (await block({ kind: place.group !== null ? 'channel' : place.list ? 'group' : 'source', id: r.key, on: true })) { bar.remove(); say(T('“', '«') + r.name + T('” now takes the PIN. All the blocks: Parental control.', '» adesso chiede il PIN. Tutti i blocchi: Controllo parentale.')); }
      };
      bar.append(b);
    }
    li.append(bar);
  };
}

// ---------------------------------------------------------- parental control

let locks = null;
/** Sends a change of the blocks; the answer is how they are now. */
async function saveLocks(data, done) {
  try { locks = await ask('api/parental', data); say(done || T('Saved.', 'Salvato.')); state.parental = locks.enabled ? { locked: false, until: state.parental.until } : { off: true }; return true; } catch (e) { say(e.message, true); return false; } finally { if (place.parental && locks) drawParental(); }
}
const block = (item) => saveLocks({ items: [item] });

async function openParental() {
  const mine = visit;
  locks = null;
  $('locks').hidden = true;
  for (const f of ['pin-new', 'pin-change', 'locks-words']) $(f).reset();
  $('locks-find').value = '';
  try { const found = await ask('api/parental', {}); if (mine !== visit) return; locks = found; } catch (e) { if (mine === visit) say(e.message, true); return; }
  drawParental();
}

function drawParental() {
  const on = locks.enabled, words = $('locks-find').value.trim().toLowerCase();
  $('pin-new').hidden = on;
  $('locks').hidden = !on;
  if (!on) return;
  const line = (kind, x, is, note) => {
    const li = element('li'), name = element('label', 'name', x.name), box = element('input', 'switch');
    box.type = 'checkbox';
    box.setAttribute('role', 'switch');
    box.checked = is;
    box.id = name.htmlFor = 'lock-' + kind + '-' + x.id;
    box.onchange = () => block({ kind, id: x.id, on: box.checked });
    if (note) name.append(element('small', '', note));
    li.append(name, box);
    return li;
  };
  const focused = document.activeElement && document.activeElement.id, groups = locks.groups.filter((g) => !words || g.name.toLowerCase().includes(words));
  $('locks-groups').replaceChildren(...groups.slice(0, 300).map((g) => line('group', g, g.locked, g.adult ? T('For adults: already blocked', 'Per adulti: già bloccato') : '')));
  $('locks-more').hidden = groups.length <= 300;
  $('locks-lists').replaceChildren(...locks.sources.map((x) => line('source', x, x.locked)));
  $('locks-channels').replaceChildren(...locks.channels.map((x) => line('channel', x, true)));
  $('locks-none').hidden = locks.channels.length > 0;
  $('locks-hide').checked = locks.hideAdult;
  $('locks-keywords').textContent = locks.keywords.join(', ');
  if (document.activeElement !== $('locks-extra')) $('locks-extra').value = locks.extraKeywords.join(', ');
  const same = focused && $(focused);
  if (same) same.focus();
}
$('locks-find').oninput = drawParental;
$('locks-hide').onchange = () => saveLocks({ hideAdult: $('locks-hide').checked });
$('locks-words').onsubmit = (e) => { e.preventDefault(); saveLocks({ extraKeywords: $('locks-extra').value.split(',') }); };
$('locks-close').onclick = async () => { try { await ask('api/lock', {}); state = null; location.hash = '#'; say(T('Locked again.', 'Di nuovo bloccato.')); } catch (e) { say(e.message, true); } };
const samePin = (one, two) => { const a = $(one).value.trim(); if (!/^\d{4,8}$/.test(a)) say(T('The PIN has 4 to 8 digits', 'Il PIN ha da 4 a 8 cifre') + '.', true); else if (a !== $(two).value.trim()) say(T('The two PINs are different.', 'I due PIN sono diversi.'), true); else return a; return null; };
$('pin-new').onsubmit = async (e) => { e.preventDefault(); const pin = samePin('pin-one', 'pin-two'); if (pin && await saveLocks({ pin }, T('Parental control on.', 'Controllo parentale acceso.'))) $('pin-new').reset(); };
$('pin-change').onsubmit = async (e) => { e.preventDefault(); const pin = samePin('pin-next', 'pin-next-two'); if (pin && await saveLocks({ pin, current: $('pin-now').value.trim() }, T('PIN changed.', 'PIN cambiato.'))) $('pin-change').reset(); };
$('pin-off').onclick = async () => {
  if (!$('pin-now').value.trim()) { say(T('Type the current PIN first.', 'Prima scrivi il PIN attuale.'), true); $('pin-now').focus(); return; }
  if (confirm(T('Turn parental control off? The PIN and all the blocks go.', 'Spegnere il controllo parentale? Spariscono il PIN e tutti i blocchi.')) && await saveLocks({ off: true, current: $('pin-now').value.trim() }, T('Parental control off.', 'Controllo parentale spento.'))) $('pin-change').reset();
};
$('pin-cancel').onclick = () => $('pin-box').close();

// ------------------------------------------------------------------------- VPN

const hasVpn = () => !!state.vpn && state.vpn.profiles.length > 0;
const vpnName = (id) => { const p = id && state.vpn.profiles.find((x) => x.id === id); return p ? p.name : T('normal network', 'rete normale'); };

/** Fills a "Goes through" choice; `inherit` is the entry of whoever has not chosen. */
function routes(select, inherit, now) {
  select.replaceChildren(...(inherit ? [new Option(inherit, '-')] : []), new Option(T('Normal network', 'Rete normale'), ''), ...state.vpn.profiles.map((p) => new Option('VPN ' + p.name, p.id)));
  select.value = now === undefined ? '-' : now || '';
}

function setRoute(r, value) {
  const of = place.group !== null ? 'channel' : place.list ? 'group' : 'playlist';
  const data = Object.assign(of === 'playlist' ? { id: r.key } : where({ key: r.key }), { do: 'rule', of }, value === '-' ? { inherit: true } : { vpn: value || null });
  return change('vpn', data, T('Done. “', 'Fatto. «') + r.name + T('”: ', '»: ') + (value === '-' ? T('no choice of its own.', 'nessuna scelta sua.') : vpnName(value) + '.'));
}

const vpnState = (p) => ({ off: state.vpn.on ? T('Nothing goes through it yet', 'Non ci passa ancora nulla') : T('Off', 'Spenta'), idle: T('Disconnected: it connects by itself when needed', 'Scollegata: si collega da sola quando serve'), connecting: T('Connecting…', 'Si collega…'), up: T('Connected', 'Collegata') })[p.state] || p.problem || T('No answer', 'Non risponde');

function drawVpn() {
  const v = state.vpn;
  $('vpn-general').hidden = !v.profiles.length;
  $('vpn-on').checked = v.on;
  $('vpn-auto').checked = v.auto;
  routes($('vpn-everything'), null, v.everything);
  $('vpn-all').hidden = !v.everything;
  // Whoever is typing or choosing must not be interrupted.
  if ($('vpn-list').contains(document.activeElement) && document.activeElement.tagName !== 'BUTTON') return;
  const focus = document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.is : null;
  $('vpn-list').replaceChildren(...v.profiles.map(vpnRow));
  $('vpn-chosen').hidden = !v.rules.length;
  $('vpn-rules').replaceChildren(...v.rules.map((r) => {
    const li = element('li', 'vpn'), text = element('div', '', r.label), row = element('div', 'row');
    text.append(element('small', '', (r.vpn ? 'VPN ' : '') + vpnName(r.vpn) + (r.auto ? T(', found by itself', ', trovata da sola') : '')));
    row.append(button(T('Remove the choice', 'Togli la scelta'), 'drop ' + r.target, () => { vpnChange({ do: 'drop', target: r.target }, T('Choice removed.', 'Scelta tolta.')); }));
    li.append(text, row);
    return li;
  }));
  if (focus) { const same = [...$('vpn').querySelectorAll('button')].find((b) => b.dataset.is === focus); if (same) same.focus(); }
}

function button(text, is, act) {
  const b = element('button', '', text);
  b.type = 'button';
  b.dataset.is = is;
  b.onclick = () => act(b);
  return b;
}

const vpnChange = async (data, done) => { const ok = await change('vpn', data, done); if (place.vpn && !pending) drawVpn(); return ok; };

function vpnRow(p) {
  const li = element('li', 'vpn'), text = element('div', '', p.name), row = element('div', 'row');
  const bad = p.state === 'down' || p.state === 'failed';
  text.append(element('small', bad ? 'bad' : '', p.kind + ' · ' + vpnState(p)));
  const block = element('label', 'check'), box = element('input', 'switch');
  box.type = 'checkbox';
  box.setAttribute('role', 'switch');
  box.checked = p.block;
  box.onchange = () => { box.blur(); vpnChange({ do: 'set', vpn: p.id, block: box.checked }); };
  block.append(box, T('If it drops, stop the channels instead of using the normal network', 'Se cade, ferma i canali invece di usare la rete normale'));
  const label = element('label', '', T('Country (code, for example CH)', 'Paese (sigla, per esempio CH)')), country = element('input');
  country.value = p.country.toUpperCase();
  country.maxLength = 2;
  country.onchange = () => { const value = country.value; country.blur(); vpnChange({ do: 'set', vpn: p.id, country: value }, T('Saved.', 'Salvato.')); };
  label.append(country);
  if (p.state === 'up' || p.state === 'connecting') row.append(button(T('Disconnect now', 'Scollega subito'), 'off ' + p.id, () => { vpnChange({ do: 'disconnect', vpn: p.id }, T('Disconnected. If a channel that goes through it is open, it connects again.', 'Scollegata. Se è aperto un canale che ci passa, si ricollega.')); }));
  row.append(button(T('Test', 'Prova'), 'test ' + p.id, async (b) => {
    b.disabled = true;
    say(T('Connecting to “', 'Mi collego a «') + p.name + T('”…', '»…'));
    clearTimeout(sayTimer);
    await vpnChange({ do: 'test', vpn: p.id }, T('The VPN “', 'La VPN «') + p.name + T('” works.', '» funziona.'));
    b.disabled = false;
  }));
  if (p.login) row.append(button('Password', 'login ' + p.id, () => {
    const form = element('form'), user = element('input'), password = element('input');
    const field = (name, input) => { const l = element('label', '', name); l.append(input); return l; };
    password.type = 'password';
    password.autocomplete = 'new-password';
    user.autocapitalize = 'none';
    form.append(field(T('User', 'Utente'), user), field('Password', password), element('button', 'main', T('Save', 'Salva')));
    form.onsubmit = async (e) => { e.preventDefault(); const data = { do: 'login', vpn: p.id, username: user.value, password: password.value }; form.remove(); vpnChange(data, T('Saved.', 'Salvato.')); };
    row.after(form);
    user.focus();
  }));
  row.append(button(T('Remove', 'Togli'), 'remove ' + p.id, (b) => {
    if (!b.dataset.sure) { b.dataset.sure = '1'; b.textContent = T('Tap again to remove', 'Tocca ancora per togliere'); return; }
    vpnChange({ do: 'remove', vpn: p.id }, T('VPN removed.', 'VPN tolta.'));
  }));
  li.append(text, block, label, row);
  return li;
}

$('route').onchange = async () => { const list = listNow(), value = $('route').value; await change('vpn', Object.assign({ do: 'rule', of: 'playlist', id: list.id }, value === '-' ? { inherit: true } : { vpn: value || null }), T('Done.', 'Fatto.')); settle(); };
$('vpn-on').onchange = () => vpnChange({ do: 'general', on: $('vpn-on').checked });
$('vpn-auto').onchange = () => vpnChange({ do: 'general', auto: $('vpn-auto').checked });
$('vpn-all').querySelector('button').onclick = () => vpnChange({ do: 'general', everything: null }, T('Done: only what you chose goes through a VPN.', 'Fatto: passa da una VPN solo ciò che hai scelto.'));
$('vpn-everything').onchange = () => {
  const value = $('vpn-everything').value;
  if (value && !confirm(T('All channels will go through ', 'Tutti i canali passeranno da ') + vpnName(value) + T(', also those that do not need it. Go on?', ', anche quelli che non ne hanno bisogno. Vado avanti?'))) { drawVpn(); return; }
  vpnChange({ do: 'general', everything: value || null }, T('Done.', 'Fatto.'));
};
$('vpn-file').onchange = () => { const f = $('vpn-file').files[0]; if (f && !$('vpn-name').value) $('vpn-name').value = f.name.replace(/\.(ovpn|conf)$/i, '').slice(0, 60); };
$('vpn-add').onsubmit = async (e) => {
  e.preventDefault();
  const file = $('vpn-file').files[0];
  if (file && file.size > 100000) { say(T('This is not a VPN configuration file.', 'Non è un file di configurazione VPN.'), true); return; }
  const read = (f) => new Promise((done, failed) => { const r = new FileReader(); r.onload = () => done(r.result); r.onerror = failed; r.readAsText(f); });
  const config = file ? await read(file).catch(() => '') : $('vpn-text').value;
  if (!config.trim()) { say(T('Choose the VPN file, or paste its text.', 'Scegli il file della VPN, o incolla il suo testo.'), true); return; }
  $('vpn-save').disabled = true;
  say(T('Checking the configuration…', 'Controllo la configurazione…'));
  clearTimeout(sayTimer);
  const ok = await vpnChange({ do: 'add', name: $('vpn-name').value.trim(), config, username: $('vpn-user').value.trim(), password: $('vpn-password').value }, T('VPN added: now choose what goes through it.', 'VPN aggiunta: adesso scegli che cosa ci passa.'));
  $('vpn-save').disabled = false;
  if (ok) { $('vpn-add').reset(); scrollTo(0, 0); }
};

// --------------------------------------------------------------------- history

const pastOf = (data) => Object.assign(place.list ? { id: place.list } : {}, place.of ? { of: place.of } : {}, data);
let versions = [];

function when(at) {
  const d = new Date(at), today = new Date(), time = d.toLocaleTimeString(T('en-GB', 'it-IT'), { hour: '2-digit', minute: '2-digit' });
  const days = Math.round((new Date(today).setHours(0, 0, 0, 0) - new Date(d).setHours(0, 0, 0, 0)) / 86400000);
  if (days === 0) return T('Today, ', 'Oggi, ') + time;
  if (days === 1) return T('Yesterday, ', 'Ieri, ') + time;
  return d.toLocaleDateString(T('en-GB', 'it-IT'), { day: 'numeric', month: 'long', year: d.getFullYear() === today.getFullYear() ? undefined : 'numeric' }) + ', ' + time;
}

/** The versions of a playlist, of the channels changed in the editor (`of=content`) or of the order of
everything. */
async function openPast() {
  const mine = visit, list = listNow();
  $('title').textContent = list ? T('History of “', 'Cronologia di «') + list.name + T('”', '»') : T('History of the order', 'Cronologia dell\'ordine');
  $('versions').replaceChildren();
  $('past-only').checked = false;
  $('past-of').hidden = $('past-named').hidden = true;
  $('past-info').textContent = T('One moment…', 'Un attimo…');
  let answer;
  try { answer = await ask('api/history', pastOf()); } catch (e) { if (mine === visit) { $('past-info').textContent = ''; say(e.message, true); } return; }
  if (mine !== visit) return;
  versions = answer.items;
  $('past-of').hidden = !answer.content;
  if (list) for (const [id, of] of [['past-settings', null], ['past-content', 'content']]) {
    $(id).href = link(of ? { past: list.id, of } : { past: list.id });
    if (place.of === of) $(id).setAttribute('aria-current', 'page'); else $(id).removeAttribute('aria-current');
  }
  $('past-info').textContent = !versions.length ? T('No changes yet: from now on every version is kept.', 'Ancora nessuna modifica: da qui in poi si tiene ogni versione.')
    : T('Restoring deletes nothing: it adds a version, and you can always go back.', 'Ripristinare non cancella niente: aggiunge una versione, e si può sempre tornare indietro.')
      + (list && !answer.order && !place.of ? T(' The order of groups and channels has its own history, in the page with all the playlists.', ' L\'ordine di gruppi e canali ha la sua cronologia, nella pagina con tutte le playlist.') : '');
  drawPast();
}

function drawPast() {
  $('past-named').hidden = !versions.some((v) => v.name) && !$('past-only').checked;
  $('versions').replaceChildren(...versions.filter((v) => v.name || !$('past-only').checked).map(versionRow));
}
$('past-only').onchange = drawPast;

const KINDS = { added: '＋', removed: '－', changed: '✎', moved: '⇅' }, KIND_NAMES = { added: T('Added', 'Aggiunto'), removed: T('Removed', 'Tolto'), changed: T('Changed', 'Cambiato'), moved: T('Moved', 'Spostato') };

function versionRow(v) {
  const li = element('li'), name = element('div', 'name', v.name || v.title), buttons = element('div', 'row');
  li.dataset.key = v.id;
  if (v.current) name.append(element('small', '', T('Current version', 'Versione attuale')));
  name.append(element('small', '', [when(v.at), v.author || (v.auto ? T('automatic', 'automatica') : '')].filter(Boolean).join(' · ')));
  const what = (v.name ? [v.title] : []).concat(v.labels.slice(1));
  if (what.length) name.append(element('small', '', what.join(' · ') + (v.edits > v.labels.length ? ' · ' + v.edits + T(' changes', ' modifiche') : '')));
  if (!v.current) buttons.append(button(T('What changed', 'Che cosa è cambiato'), 'diff', async (b) => {
    const open = li.querySelector('.changes');
    if (open) { open.remove(); b.setAttribute('aria-expanded', 'false'); return; }
    b.disabled = true;
    try {
      const { total, items } = await ask('api/compare', pastOf({ version: v.id })), ul = element('ul', 'changes');
      if (!total) ul.append(element('li', '', T('It is the same as the current one.', 'È uguale a quella di adesso.')));
      else ul.append(element('li', 'info', T('From this version to the current one:', 'Da questa versione a quella di adesso:')));
      for (const c of items) {
        const row = element('li'), sign = element('span', '', KINDS[c.kind] + ' ');
        sign.setAttribute('aria-hidden', 'true');
        row.append(sign, element('span', 'hidden', KIND_NAMES[c.kind] + ': '), c.title);
        if (c.detail) row.append(element('small', '', ' · ' + c.detail));
        ul.append(row);
      }
      if (total > items.length) ul.append(element('li', 'info', T('and more: ', 'e altre ') + thousands(total - items.length)));
      li.append(ul);
      b.setAttribute('aria-expanded', 'true');
    } catch (e) { say(e.message, true); }
    b.disabled = false;
  }));
  buttons.append(button(v.name ? T('Change name', 'Cambia nome') : T('Give a name', 'Dai un nome'), 'name', () => {
    if (li.querySelector('form')) return;
    const form = element('form'), field = element('input'), label = element('label', '', T('Name (a version with a name is never deleted by itself)', 'Nome (una versione con un nome non si cancella mai da sola)'));
    field.value = v.name || '';
    field.maxLength = 60;
    field.autocomplete = 'off';
    label.append(field);
    form.append(label, element('button', 'main', T('Save', 'Salva')));
    form.onsubmit = async (e) => {
      e.preventDefault();
      if (await change('keep', pastOf({ version: v.id, name: field.value.trim() }), T('Saved.', 'Salvato.'))) { v.name = field.value.trim() || null; drawPast(); }
    };
    buttons.after(form);
    field.focus();
  }));
  if (!v.current) buttons.append(button(T('Restore', 'Ripristina'), 'restore', async (b) => {
    if (!b.dataset.sure) { b.dataset.sure = '1'; b.textContent = T('Tap again to restore', 'Tocca ancora per ripristinare'); b.onblur = () => { delete b.dataset.sure; b.textContent = T('Restore', 'Ripristina'); }; return; }
    b.disabled = true;
    if (await change('restore', pastOf({ version: v.id }), T('Restored the version of ', 'Ripristinata la versione di ') + when(v.at).toLowerCase() + '.') || place.past) await openPast();
  }));
  li.append(name, buttons);
  return li;
}

// -------------------------------------------------------------------- controls

let searching = null;
$('search').oninput = () => { clearTimeout(searching); searching = setTimeout(() => { rows = []; load(); }, 250); };
$('pick').onclick = () => { picking = picking === visit ? -1 : visit; if (picking === visit && rows.length < total) load(); else draw(); };
$('more').onclick = () => load(true);
const showAll = async (shown) => { const q = $('search').value.trim(); await change('show', where({ q, shown })); settle(); };
$('all').onclick = () => showAll(true);
$('none').onclick = () => showAll(false);
$('reset').onclick = async () => { await change('place', where({ reset: true }), T('Original order.', 'Ordine originale.')); settle(); };
const sortBy = async (sort) => { await change('sort', { id: place.list, sort }, T('Order changed.', 'Ordine cambiato.')); settle(); };
$('sort').onchange = () => {
  const v = $('sort').value, list = listNow();
  peeked = v[0] === 'n' ? Number(v.slice(1)) : -1;
  // A country without numbering changes nothing: you only read why.
  if (peeked >= 0) { if (list) orders(list.sort); return; }
  sortBy(v === 'list' ? v : state.orders[Number(v.slice(1))].items[0].sort);
};
$('sort-region').onchange = () => sortBy($('sort-region').value);
$('saver').onchange = $('saver-mobile').onchange = async () => {
  const value = $('saver').value, data = { max: value === '' ? null : Number(value) };
  if (state.saver.mobile !== undefined) data.mobile = $('saver-mobile').checked;
  await change('saver', data, T('Saved.', 'Salvato.'));
  settle();
};
$('refresh').onclick = async () => { await change('refresh', {}); settle(); watch(); };
$('change').onclick = () => { location.hash = link({ edit: place.list }); };
$('remove').onclick = async () => {
  const b = $('remove');
  // Two presses: an accidental tap must not delete a list.
  if (!b.dataset.sure) { b.dataset.sure = '1'; b.textContent = T('Tap again to remove', 'Tocca ancora per togliere'); return; }
  b.onblur();
  if (await change('remove', { id: place.list }, T('Playlist removed.', 'Playlist tolta.'))) location.replace('#');
};
$('remove').onblur = () => { delete $('remove').dataset.sure; $('remove').textContent = T('Remove', 'Togli'); };
$('leave').onclick = async () => {
  // No longer with a token: the TV has already unlinked it, the response had been lost.
  try { await ask('api/leave', {}); } catch (e) { if (token) { say(e.message, true); return; } }
  token = state = null;
  store.set(null);
  showLogin();
  say(T('Device unlinked.', 'Dispositivo scollegato.'));
};

// --------------------------------------------------------------- what to import

// The list stays with whoever answers, which also knows what has been ticked: here there are only
// the rows on screen, because there can be a hundred thousand channels. Nothing changes until "Import".
let imp = null, impLast = null, impFind = null, impShift = false, impQueue = Promise.resolve();
const importBack = () => (place.admin ? '../admin#playlist' : listNow().pending ? '#' : link({ list: place.list }));

/** Asks for the rows, first making the choice `data` if there is one. */
function importStep(data) {
  const mine = visit;
  impQueue = impQueue.then(async () => {
    if (mine !== visit) return;
    const q = $('imp-find').value.trim(), channels = $('imp-in').value === '1';
    // A new search starts again from the first rows.
    const same = imp && imp.q === q && imp.channels === channels;
    const more = data && data.more, body = Object.assign({ id: place.list, q, channels, count: same ? Math.max(200, imp.items.length + (more ? 200 : 0)) : 200 }, imp ? { draft: imp.draft } : {}, data);
    delete body.more;
    try {
      const answer = await ask('api/import', body, 60000);
      if (mine !== visit) return;
      imp = Object.assign(answer, { q, channels });
      if ($('message').className === 'bad') say('');
    } catch (e) {
      if (mine !== visit) return;
      say(e.message, true);
      if (!imp) { $('imp-failed').hidden = false; $('imp-hint').textContent = ''; }
    }
    drawImport();
  });
  return impQueue;
}

async function openImport() {
  const list = listNow();
  imp = impLast = null;
  $('imp-find').value = $('imp-in').value = '';
  $('title').textContent = (list.pending ? T('What to import from “', 'Cosa importare da «') : T('Groups and channels of “', 'Gruppi e canali di «')) + list.name + T('”', '»');
  document.title = $('title').textContent + ' · Palinsestra';
  $('imp-cancel').textContent = list.pending ? T('Do not import', 'Non importare') : T('Cancel', 'Annulla');
  $('imp-edit').href = link({ edit: list.id });
  $('imp-edit').hidden = list.type === 'other';
  $('imp-failed').hidden = true;
  $('imp-choice').hidden = $('imp-save').hidden = true;
  $('imp-rows').replaceChildren();
  say(T('Reading the list…', 'Leggo la lista…'), false, 60000);
  await importStep();
  if (imp) say('');
}

function drawImport() {
  $('imp-choice').hidden = $('imp-save').hidden = !imp;
  if (!imp) return;
  $('imp-failed').hidden = true;
  const n = thousands(imp.total), searching = !!imp.q;
  $('imp-info').textContent = thousands(imp.fresh) + T(' new · ', ' nuovi · ') + thousands(imp.present) + T(' already present · ', ' già presenti · ') + thousands(imp.similar) + T(' similar (same name, to be checked)', ' simili (stesso nome, da verificare)');
  $('imp-skip-row').hidden = !imp.present;
  $('imp-skip').checked = imp.skip;
  $('imp-new').checked = imp.new;
  $('imp-only').hidden = !searching;
  $('imp-only').textContent = T('Only these ', 'Solo questi ') + n;
  $('imp-all').textContent = searching ? T('Add these', 'Aggiungi questi') : T('All', 'Tutti');
  $('imp-none').textContent = searching ? T('Remove these', 'Togli questi') : T('None', 'Nessuno');
  for (const id of ['imp-only', 'imp-all', 'imp-none', 'imp-invert']) $(id).disabled = !imp.total;
  $('imp-hint').textContent = !imp.total ? T('Nothing with these words.', 'Niente con queste parole.')
    : T('For a range: tick the first, then Shift+click on the last, or ⋯ next to its name.', 'Per un intervallo: spunta il primo, poi Maiusc+clic sull\'ultimo, oppure ⋯ accanto al nome.');
  $('imp-more').hidden = imp.items.length >= imp.total;
  $('imp-save').textContent = T('Import ', 'Importa ') + thousands(imp.selected) + T(' of ', ' su ') + thousands(imp.all);
  const active = document.activeElement, at = active && active.closest && active.closest('#imp-rows li');
  const focus = at ? [at.dataset.key, active.className] : null;
  $('imp-rows').replaceChildren(...imp.items.map(importRow));
  if (focus) {
    const li = [...$('imp-rows').children].find((x) => x.dataset.key === focus[0]);
    const target = li && ([...li.querySelectorAll('button, input')].find((x) => x.className === focus[1]) || li.querySelector('input'));
    if (target) target.focus();
  }
}

function importRow(r) {
  const li = element('li', r.on === false ? 'off' : ''), group = r.count !== undefined;
  li.dataset.key = r.row;
  li.style.marginLeft = Math.min(r.depth, 6) * 1.5 + 'rem';
  if (group && !imp.q) {
    const open = element('button', 'open', r.open ? '▾' : '▸');
    open.setAttribute('aria-expanded', r.open);
    open.setAttribute('aria-label', (r.open ? T('Close ', 'Chiudi ') : T('Open ', 'Apri ')) + r.name);
    open.onclick = () => importStep({ do: 'open', row: r.row, on: !r.open });
    li.append(open);
  }
  const label = element('label'), tick = element('input', 'tick'), text = element('span', '', r.name);
  tick.type = 'checkbox';
  tick.checked = r.on !== false;
  tick.indeterminate = r.on === null;
  if (r.note) text.append(element('small', '', r.note));
  // A click on the name does not say whether Shift was held, the press does.
  label.onpointerdown = (e) => { impShift = e.shiftKey; };
  label.onmousedown = (e) => { if (e.shiftKey) e.preventDefault(); };
  tick.onclick = (e) => {
    const on = r.on !== true, range = (e.shiftKey || impShift) && impLast;
    impShift = false;
    // Until the answer comes the box says what was asked for.
    tick.indeterminate = false;
    setTimeout(() => { tick.checked = range ? impLast.on : on; });
    if (range) { importRange(r); return; }
    impLast = { row: r.row, on };
    importStep({ do: 'pick', row: r.row, on });
  };
  label.append(tick, text);
  li.append(label);
  if (group) li.append(element('span', 'many', r.picked === r.count || !r.picked ? thousands(r.count) : thousands(r.picked) + T(' of ', ' su ') + thousands(r.count)));
  const menu = element('button', 'handle', '⋯');
  menu.setAttribute('aria-label', T('Quick choices for ', 'Scelte rapide per ') + r.name);
  menu.onclick = () => {
    const open = li.querySelector('.moves');
    for (const m of document.querySelectorAll('.moves')) m.remove();
    if (open) return;
    const bar = element('div', 'moves');
    const choice = (name, act) => { const b = element('button', '', name); b.onclick = act; bar.append(b); };
    choice(group ? T('Only this group', 'Solo questo gruppo') : T('Only this channel', 'Solo questo canale'), () => importStep({ do: 'only', row: r.row }));
    if (impLast && impLast.row !== r.row) choice(impLast.on ? T('Add from the last ticked up to here', 'Aggiungi dall\'ultimo spuntato fino a qui') : T('Remove from the last removed up to here', 'Togli dall\'ultimo tolto fino a qui'), () => importRange(r));
    if (r.branch) choice(T('Open the whole branch', 'Apri tutto il ramo'), () => { $('imp-find').value = ''; importStep({ do: 'branch', row: r.row }); });
    li.append(bar);
  };
  li.append(menu);
  return li;
}

const importRange = (r) => importStep({ do: 'range', from: impLast.row, row: r.row, on: impLast.on });
$('imp-find').oninput = () => { clearTimeout(impFind); impFind = setTimeout(importStep, 250); };
$('imp-in').onchange = () => importStep();
$('imp-more').onclick = () => importStep({ more: true });
$('imp-only').onclick = () => importStep({ do: 'only' });
$('imp-all').onclick = () => importStep({ do: 'pick', on: true });
$('imp-none').onclick = () => importStep({ do: 'pick', on: false });
$('imp-invert').onclick = () => importStep({ do: 'invert' });
$('imp-skip').onchange = () => importStep({ do: 'skip', on: $('imp-skip').checked });
$('imp-new').onchange = () => importStep({ do: 'new', on: $('imp-new').checked });
$('imp-again').onclick = async () => { await change('refresh', { id: place.list }); await openImport(); };
/** Off this page, without "back" returning to a choice already made. */
const leaveImport = (to) => location.replace(place.admin ? '../admin#playlist' : to);
$('imp-save').onclick = async () => {
  $('imp-save').disabled = true;
  await impQueue;
  const id = place.list, ok = imp && await change('choose', { id, draft: imp.draft }, T('Done: channels imported: ', 'Fatto, canali importati: ') + thousands(imp.selected) + '.');
  $('imp-save').disabled = false;
  if (ok) leaveImport(link({ list: id }));
};
$('imp-cancel').onclick = async () => {
  const list = listNow();
  if (!list.pending) { leaveImport(link({ list: list.id })); return; }
  if (await change('remove', { id: list.id }, T('Not imported: the playlist has been removed.', 'Non importata: la playlist è stata tolta.'))) leaveImport('#');
};

// ------------------------------------------------------------- export to a file

/** Name valid on Windows too, whatever this device is: like `safeFileName` in storage_core. */
function fileName(name) {
  const s = name.replace(/[\x00-\x1f\x7f]/g, '').replace(/[<>:"/\\|?*]/g, '-').replace(/^[ .]+|[ .]+$/g, '').slice(0, 60).replace(/[ .]+$/, '');
  return (/^(con|prn|aux|nul|com\d|lpt\d)(\.|$)/i.test(s) ? '_' : '') + (s || 'playlist') + '.m3u';
}

function download(list) {
  const url = URL.createObjectURL(new Blob([list.text], { type: 'audio/x-mpegurl' })), a = element('a');
  a.href = url;
  a.download = fileName(list.name);
  document.body.append(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 60000);
  say(list.count === 1 ? T('File ready: 1 entry.', 'File pronto: 1 voce.') : T('File ready: ', 'File pronto: ') + thousands(list.count) + T(' entries.', ' voci.'));
}

let ready = null; // the list without its login, while choosing
const exported = (credentials) => ask('api/export', { id: place.list, credentials }, 60000);
$('export').onclick = async () => {
  const mine = visit;
  $('export').disabled = true;
  say(T('Preparing the file…', 'Preparo il file…'));
  clearTimeout(sayTimer);
  try {
    const list = await exported(false);
    if (mine !== visit) return;
    // Without the login those channels do not open: first it says so, then you choose.
    if (!list.secrets) { download(list); return; }
    ready = list;
    $('export-note').textContent = (list.secrets === 1 ? T('In one address', 'In un indirizzo') : T('In ', 'In ') + thousands(list.secrets) + T(' addresses', ' indirizzi')) + T(' there seems to be a login (user, password or token). Without it, “xxx” takes its place: the file can be given to others, but those channels do not open until it is put back.', ' sembra esserci un accesso (utente, password o token). Senza, al suo posto c\'è «xxx»: il file si può dare ad altri, ma quei canali non si aprono finché non lo si rimette.')
      + (list.full ? T(' The complete one works right away, but whoever receives it can use your subscription.', ' Completo funziona subito, ma chi lo riceve può usare il tuo abbonamento.') : T(' The complete file does not go through this page, which is not encrypted: export it from a linked Palinsestra app.', ' Il file completo non passa da questa pagina, che non è cifrata: esportalo da un\'app Palinsestra collegata.'));
    $('export-full').hidden = !list.full;
    $('export-choice').hidden = false;
    say('');
    $('export-clean').focus();
  } catch (e) { if (mine === visit) say(e.message, true); } finally { $('export').disabled = false; }
};
$('export-cancel').onclick = () => { ready = null; $('export-choice').hidden = true; $('export').focus(); };
$('export-clean').onclick = () => { if (ready) download(ready); $('export-cancel').onclick(); };
$('export-full').onclick = async () => {
  $('export-cancel').onclick();
  try { download(await exported(true)); } catch (e) { say(e.message, true); }
};

// ------------------------------------------------------ other settings of a list

const EVERY = [[0, T('Only by hand', 'Solo a mano')], [60, T('Every hour', 'Ogni ora')], [360, T('Every 6 hours', 'Ogni 6 ore')], [720, T('Every 12 hours', 'Ogni 12 ore')], [1440, T('Every day', 'Ogni giorno')], [10080, T('Every week', 'Ogni settimana')]];
const ACTIONS = { hideGroup: T('Hide groups', 'Nascondi gruppi'), hideChannel: T('Hide channels', 'Nascondi canali'), renameGroup: T('Rename groups', 'Rinomina gruppi'), moveChannel: T('Move channels to a group', 'Sposta canali in un gruppo') };
const MODES = { contains: T('contains', 'contiene'), equals: T('is', 'è'), regex: T('matches the regular expression', 'corrisponde all\'espressione regolare') };
const everyText = (m) => (EVERY.find((x) => x[0] === m) || [0, T('Every ', 'Ogni ') + (m % 60 ? m + T(' minutes', ' minuti') : m / 60 + T(' hours', ' ore'))])[1];
const onGroup = (action) => action === 'hideGroup' || action === 'renameGroup';
const ruleText = (r) => ACTIONS[r.action] + T(': if the ', ': se il ') + (onGroup(r.action) ? T('group', 'gruppo') : T('name', 'nome')) + ' ' + MODES[r.mode] + T(' “', ' «') + r.pattern + T('”', '»') + (onGroup(r.action) && r.action !== 'renameGroup' || r.action === 'hideChannel' ? '' : ' → ' + (r.target || T('no group', 'nessun gruppo')));
// Lists with checkboxes: see several.js.
const work = async (b, act) => { b.disabled = true; try { const said = await act(); if (said) say(said); } catch (e) { say(e.message, true); } finally { b.disabled = false; } };
/** An edit that says why it does not work, for `several`. */
const must = async (action, data) => { if (!await change(action, data)) throw new Error($('message').textContent); };
const tickGuides = several($('guides-tools'), work, [{
  name: T('Remove', 'Togli'),
  ask: (all) => T('Remove ', 'Togliere ') + howMany(all.length, T('guide and its programmes?', 'guida con i suoi programmi?'), T('guides and their programmes?', 'guide con i loro programmi?')),
  act: async (all) => { await must('guides', { id: place.list, remove: all.map((g) => g.name) }); await readSettings(); return T('Guides removed: ', 'Guide tolte: ') + all.length + '.'; },
}]);
const turnLists = (on) => async (all) => { const said = await each(all, (l) => must('edit', { id: l.id, enabled: on }), (n) => (on ? T('Playlists on: ', 'Playlist accese: ') : T('Playlists off: ', 'Playlist spente: ')) + n + '.'); settle(); return said; };
const tickLists = several($('lists-tools'), work, [
  { name: T('Turn on', 'Accendi'), on: (l) => !l.shown, act: turnLists(true) },
  { name: T('Turn off', 'Spegni'), on: (l) => l.shown, act: turnLists(false) },
  {
    name: T('Remove', 'Togli'),
    ask: (all) => T('Remove ', 'Togliere ') + howMany(all.length, 'playlist', T('playlists', 'playlist')) + T(' from ', ' da ') + state.device + T('? The choices made on groups and channels and the history go with them: they cannot be recovered.', '? Spariscono anche le scelte su gruppi e canali e la cronologia: non si recuperano.') + '\n\n' + all.map((l) => l.name).slice(0, 12).join(', ') + (all.length > 12 ? '…' : ''),
    act: async (all) => { const said = await each(all, (l) => must('remove', { id: l.id }), (n) => T('Playlists removed: ', 'Playlist tolte: ') + n + '.'); settle(); return said; },
  },
]);
const showGroups = (shown) => async (all) => { await must('show', where({ keys: all.map((g) => g.id), shown })); settle(); return (shown ? T('Groups visible: ', 'Gruppi mostrati: ') : T('Groups hidden: ', 'Gruppi nascosti: ')) + all.length + '.'; };
const tickGroups = several($('groups-tools'), work, [
  { name: T('Show', 'Mostra'), on: (g) => !g.shown, act: showGroups(true) },
  { name: T('Hide', 'Nascondi'), on: (g) => g.shown, act: showGroups(false) },
]);
/** The visit in which entries are being chosen together, or -1. */
let picking = -1;
const ticker = () => (picking !== visit ? null : place.list ? tickGroups : tickLists);
function pickRows() {
  if (picking !== visit) for (const t of [tickLists, tickGroups]) t.clear();
  $('pick').hidden = place.group !== null || rows.length < 2 || !state.several;
  $('pick').textContent = picking === visit ? T('Done', 'Fine') : T('Select several', 'Scegli più voci');
  const now = ticker();
  for (const [t, id] of [[tickLists, 'lists-tools'], [tickGroups, 'groups-tools']]) if (t === now) t.draw(rows.map((r) => ({ id: r.key, name: r.name, shown: r.shown }))); else $(id).hidden = true;
}
let settings = null, editing = -1; // rule being edited

async function openSettings() {
  $('title').textContent = T('Settings of “', 'Impostazioni di «') + listNow().name + T('”', '»');
  settings = null;
  tickGuides.clear();
  for (const f of ['set-agent-form', 'set-login', 'set-guide']) $(f).reset();
  $('guide-choices').hidden = true;
  editRule(-1);
  await readSettings();
}

async function readSettings() {
  const mine = visit;
  try { settings = await ask('api/settings', { id: place.list }); } catch (e) { if (mine === visit) say(e.message, true); return; }
  if (mine === visit) drawSettings();
}

function drawSettings() {
  const s = settings, date = (ms) => new Date(ms).toLocaleString(T('en-GB', 'it-IT'), { dateStyle: 'medium', timeStyle: 'short' });
  $('set-when').textContent = [s.updated && T('Changed on ', 'Cambiata il ') + date(s.updated), s.checked && T('checked on ', 'controllata il ') + date(s.checked)].filter(Boolean).join(', ') || T('Not read yet.', 'Non ancora letta.');
  const choices = EVERY.some((x) => x[0] === s.every) ? EVERY : EVERY.concat([[s.every, everyText(s.every)]]);
  $('set-every').replaceChildren(...choices.map(([m, name]) => new Option(name, m)));
  $('set-every').value = s.every;
  $('set-adaptive-row').hidden = s.adaptive === undefined || !s.every;
  $('set-adaptive').checked = !!s.adaptive;
  $('set-fresh').checked = s.fresh;
  $('set-agent-form').hidden = s.agent === undefined;
  if (document.activeElement !== $('set-agent')) $('set-agent').value = s.agent || '';
  $('set-login').hidden = !s.login;
  const guideItem = (g) => ({ id: g.name, name: g.name });
  tickGuides.draw(s.guides.filter((g) => g.mine).map(guideItem));
  $('set-guides').replaceChildren(...s.guides.map((g) => {
    const box = g.mine && tickGuides.tick(guideItem(g)), li = element('li', 'vpn'), text = element(box ? 'label' : 'div', box ? 'check' : '');
    if (box) text.append(box);
    text.append(element('span', '', g.name));
    if (g.error || g.updated) text.append(element('small', g.error ? 'bad' : '', g.error || T('Updated on ', 'Aggiornata il ') + date(g.updated)));
    li.append(text);
    if (g.mine) { const row = element('div', 'row'); row.append(button(T('Remove', 'Togli'), 'guide ' + g.name, () => setting('guides', { remove: g.name }, T('Guide removed.', 'Guida tolta.')))); li.append(row); }
    return li;
  }));
  $('guide-choice').hidden = !s.guideSources;
  $('set-rules').replaceChildren(...s.rules.map((r, i) => {
    const li = element('li', 'vpn' + (r.enabled === false ? ' off' : '')), row = element('div', 'row');
    const save = (change, done) => { const all = s.rules.slice(); change(all); setting('rules', { rules: all }, done); };
    row.append(button(T('Edit', 'Modifica'), 'edit ' + i, () => editRule(i)), button(r.enabled === false ? T('Turn on', 'Accendi') : T('Turn off', 'Spegni'), 'turn ' + i, () => save((all) => { all[i] = Object.assign({}, r, { enabled: r.enabled === false }); }, T('Done.', 'Fatto.'))));
    if (i) row.append(button(T('Up', 'Su'), 'up ' + i, () => save((all) => { all.splice(i, 1); all.splice(i - 1, 0, r); }, T('Done.', 'Fatto.'))));
    row.append(button(T('Remove', 'Togli'), 'remove ' + i, () => save((all) => { all.splice(i, 1); }, T('Rule removed.', 'Regola tolta.'))));
    li.append(element('div', '', ruleText(r) + (r.enabled === false ? T(' (off)', ' (spenta)') : '')), row);
    return li;
  }));
}

/** An edit, and then it is read again as it is. */
async function setting(action, data, done) {
  const ok = await change(action, Object.assign({ id: place.list }, data), done || T('Saved.', 'Salvato.'));
  if (place.settings && !pending) await readSettings();
  return ok;
}

function editRule(i) {
  editing = i;
  const r = i < 0 ? { action: 'hideGroup', mode: 'contains', pattern: '' } : settings.rules[i];
  for (const [id, names] of [['rule-action', ACTIONS], ['rule-mode', MODES]]) if (!$(id).options.length) $(id).replaceChildren(...Object.keys(names).map((k) => new Option(names[k], k)));
  $('rule-action').value = r.action;
  $('rule-mode').value = r.mode;
  $('rule-pattern').value = r.pattern;
  $('rule-target').value = r.target || '';
  $('rule-save').textContent = i < 0 ? T('Add the rule', 'Aggiungi la regola') : T('Save the rule', 'Salva la regola');
  $('rule-cancel').hidden = i < 0;
  $('rule-action').onchange();
  if (i >= 0) $('rule-pattern').focus();
}
$('rule-action').onchange = () => {
  const action = $('rule-action').value;
  $('rule-mode-label').textContent = onGroup(action) ? T('If the group name', 'Se il nome del gruppo') : T('If the channel name', 'Se il nome del canale');
  $('rule-target-field').hidden = action === 'hideGroup' || action === 'hideChannel';
};
$('rule-cancel').onclick = () => editRule(-1);
$('set-rule').onsubmit = async (e) => {
  e.preventDefault();
  if (!settings) return;
  const all = settings.rules.slice(), rule = { action: $('rule-action').value, mode: $('rule-mode').value, pattern: $('rule-pattern').value };
  if (!$('rule-target-field').hidden) rule.target = $('rule-target').value.trim();
  if (editing < 0) all.push(rule); else { if (all[editing].enabled === false) rule.enabled = false; all[editing] = rule; }
  if (await setting('rules', { rules: all })) editRule(-1);
};
$('set-every').onchange = () => setting('edit', { every: Number($('set-every').value) });
$('set-adaptive').onchange = () => setting('edit', { adaptive: $('set-adaptive').checked });
$('set-fresh').onchange = () => setting('edit', { fresh: $('set-fresh').checked });
$('set-agent-form').onsubmit = (e) => { e.preventDefault(); $('set-agent').blur(); say(T('Checking the list…', 'Controllo la lista…')); setting('edit', { agent: $('set-agent').value.trim() }); };
$('set-login').onsubmit = async (e) => {
  e.preventDefault();
  const data = {};
  for (const [id, key] of [['set-user', 'username'], ['set-password', 'password'], ['set-token', 'token']]) if ($(id).value.trim()) data[key] = $(id).value.trim();
  if (!Object.keys(data).length) return;
  say(T('Checking the list…', 'Controllo la lista…'));
  if (await setting('edit', data)) $('set-login').reset();
};
$('set-guide').onsubmit = async (e) => {
  e.preventDefault();
  let url = $('set-guide-url').value.trim();
  if (!/^[a-z]+:\/\//i.test(url)) url = 'http://' + url;
  if (await setting('guides', { url }, T('Guide added.', 'Guida aggiunta.'))) $('set-guide').reset();
};
// Guides by country: the server reads the lists, here you only tick.
let guideCountries = [], guideStates = {}, guidePicks = new Set();
$('guide-open').onclick = async (e) => {
  e.target.disabled = true;
  say(T('Reading the lists of guides…', 'Leggo gli elenchi delle guide…'));
  try {
    guideCountries = (await ask('api/guideSources', { id: place.list }, 60000)).countries;
    guideStates = {};
    guidePicks = new Set();
    $('guide-country').replaceChildren(new Option(T('Choose…', 'Scegli…'), '-'), ...guideCountries.map((c) => new Option(c.name + ' (' + c.choices.length + ')', c.code)));
    $('guide-choices').hidden = false;
    drawGuides();
    say('');
  } catch (err) { say(err.message, true); } finally { e.target.disabled = false; }
};
function drawGuides() {
  const country = guideCountries.find((c) => c.code === $('guide-country').value);
  $('guide-list').replaceChildren(...(country ? country.choices : []).map((g) => {
    const li = element('li', 'vpn'), label = element('label', 'check'), box = element('input'), now = guideStates[g.id];
    box.type = 'checkbox';
    box.checked = g.added || guidePicks.has(g.id);
    box.disabled = g.added || !now || !now.ok;
    box.onchange = () => { if (box.checked) guidePicks.add(g.id); else guidePicks.delete(g.id); };
    label.append(box, ' ' + g.name);
    li.append(label, element('small', now && !now.ok && !g.added ? 'bad' : '', g.added ? T('Already added', 'Già aggiunta') : !now ? T('Checking whether it answers…', 'Controllo se risponde…') : now.ok ? now.host + (now.bytes ? ' · ' + (now.bytes / 1e6).toLocaleString(T('en-GB', 'it-IT'), { maximumFractionDigits: 1 }) + ' MB' : '') : T('Not usable now: ', 'Ora non si può usare: ') + now.why));
    return li;
  }));
  return country;
}
$('guide-country').onchange = async () => {
  const country = drawGuides(), ids = country ? country.choices.map((g) => g.id).filter((x) => !(guideStates[x] || {}).ok) : [];
  if (!ids.length) return;
  try { Object.assign(guideStates, (await ask('api/guideCheck', { id: place.list, ids }, 120000)).states); } catch (e) { say(e.message, true); }
  drawGuides();
};
$('guide-choice').onsubmit = async (e) => {
  e.preventDefault();
  if (!guidePicks.size) { say(T('Tick at least one guide.', 'Spunta almeno una guida.'), true); return; }
  if (await setting('guides', { pick: [...guidePicks] }, T('Guides added: they download in the background.', 'Guide aggiunte: si scaricano in sottofondo.'))) $('guide-choices').hidden = true;
};
$('refresh-one').onclick = async () => { await change('refresh', { id: place.list }); settle(); watch(); };

const typeNow = () => (place.list ? (state.worldlive && listNow().worldlive ? 'worldlive' : listNow().type) : $('type').value);
// WorldLiveTV: the device asks its component for the lists, here they are only ticked.
let worldPicks = {}, worldLists = null;
function drawWorld() {
  const row = (name, on, flip, inside) => {
    const li = element('li', 'vpn'), label = element('label', 'check'), box = element('input');
    box.type = 'checkbox';
    box.checked = on;
    box.onchange = () => { flip(box.checked); drawWorld(); };
    label.append(box, ' ' + name);
    if (inside) li.className += ' inside';
    li.append(label);
    return li;
  };
  const all = [];
  for (const l of worldLists || []) {
    const picked = worldPicks[l.id];
    all.push(row(l.name, !!picked, (on) => { if (on) worldPicks[l.id] = []; else delete worldPicks[l.id]; }));
    if (picked && l.groups.length > 1) for (const g of l.groups) all.push(row(g.name, picked.includes(g.id), (on) => { worldPicks[l.id] = picked.filter((x) => x !== g.id).concat(on ? g.id : []); }, true));
  }
  $('world-lists').replaceChildren(...all);
}
async function loadWorld() {
  const mine = visit;
  if (!worldLists) {
    say(T('Asking WorldLiveTV for its lists: the first time it takes up to a minute…', 'Chiedo le liste a WorldLiveTV: la prima volta ci vuole fino a un minuto…'));
    clearTimeout(sayTimer);
    try { worldLists = (await ask('api/worldlive', {}, 100000)).lists; } catch (e) { if (mine === visit) say(e.message, true); return; }
    if (mine !== visit) return;
    say(worldLists.length ? '' : T('WorldLiveTV offers no lists right now.', 'WorldLiveTV non offre liste in questo momento.'));
  }
  drawWorld();
}
function fields() {
  const type = typeNow();
  $('type-field').hidden = !!place.list;
  $('keep').hidden = !place.list || type === 'other' || type === 'worldlive';
  $('world').hidden = type !== 'worldlive';
  if (type === 'worldlive') loadWorld();
  $('name-note').hidden = !!place.list;
  $('choose-field').hidden = !!place.list || !state.import;
  $('m3u').hidden = type !== 'm3u';
  $('xtream').hidden = type !== 'xtream';
  // Where there is the settings page, after the guides it sits there.
  $('guide-field').hidden = !state.guide || type === 'other' || (!!place.list && state.settings);
}
function openForm() {
  $('edit').reset();
  // Only devices that have the component offer it.
  const offered = $('type').querySelector('[value=worldlive]');
  if (state.worldlive && !offered) { const o = element('option', '', 'WorldLiveTV'); o.value = 'worldlive'; $('type').append(o); } else if (!state.worldlive && offered) offered.remove();
  worldPicks = JSON.parse(JSON.stringify((place.list && listNow().worldlive) || {}));
  $('title').textContent = place.list ? T('Edit “', 'Modifica «') + listNow().name + T('”', '»') : T('Add a playlist', 'Aggiungi una playlist');
  if (place.list) $('name').value = listNow().name;
  fields();
  say('');
}
$('type').onchange = fields;
/** A `get.php` link is an Xtream Codes: this way guide, films and series come along. */
$('url').oninput = () => {
  if (place.list) return;
  let link;
  try { link = new URL($('url').value.trim()); } catch (e) { return; }
  const user = link.searchParams.get('username'), pass = link.searchParams.get('password');
  if (!/\/(get|player_api)\.php$/.test(link.pathname) || !user || !pass) return;
  $('server').value = link.origin;
  $('username').value = user;
  $('password').value = pass;
  $('url').value = '';
  $('type').value = 'xtream';
  fields();
  say(T('It is an Xtream Codes link: the fields have been filled in for you.', 'È un link Xtream Codes: ho riempito io i campi.'));
};
$('edit').onsubmit = async (e) => {
  e.preventDefault();
  const type = typeNow(), data = place.list ? { id: place.list } : { type };
  const names = ['name'].concat(type === 'm3u' ? ['url'] : type === 'xtream' ? ['server', 'username', 'password'] : [], state.guide && type !== 'other' ? ['guide'] : []);
  if (type === 'worldlive') {
    if (!Object.keys(worldPicks).length) { say(T('Tick at least one list.', 'Spunta almeno una lista.'), true); return; }
    data.picks = worldPicks;
  }
  for (const f of names) if ($(f).value.trim()) data[f] = $(f).value.trim();
  if (data.url && !/^[a-z]+:\/\//i.test(data.url)) data.url = 'http://' + data.url;
  if (!place.list && state.import && $('choose').checked) data.choose = true;
  const known = state.lists.map((l) => l.id);
  $('save').disabled = true;
  say(T('Checking the list…', 'Controllo la lista…'));
  clearTimeout(sayTimer);
  const ok = await change(type === 'worldlive' ? 'worldliveSet' : place.list ? 'edit' : 'add', data, place.list ? T('Saved.', 'Salvato.') : '');
  $('save').disabled = false;
  if (!ok) return;
  $('edit').reset();
  // As soon as it is added you go to its groups: it is usually the next thing to do.
  const added = state.lists.find((l) => !known.includes(l.id)), fresh = place.list || (added || {}).id;
  if (data.choose && added) { say(''); location.replace(link({ import: fresh })); return; }
  if (added) say(T('Added: ', 'Aggiunta: ') + about(added) + T('. Below choose the groups to see.', '. Qui sotto scegli i gruppi da vedere.'));
  location.replace(fresh ? link({ list: fresh }) : '#');
};

$('login').onsubmit = async (e) => {
  e.preventDefault();
  try {
    const answer = await ask('login', { code: $('code').value.replace(/\D/g, '') });
    token = answer.token;
    state = null;
    store.set(token);
    $('code').value = '';
    say('');
    go();
  } catch (error) { say(error.message, true); }
};

/** Follows what changes elsewhere (TV, other phones, updates). */
function watch() {
  clearTimeout(timer);
  timer = setTimeout(async () => {
    const mine = visit;
    if (token && !document.hidden && !pending && !place.form && !place.past && !place.import && !document.querySelector('.moving, .moves')) {
      try {
        const fresh = await ask('api/state');
        if (mine === visit && !pending) {
          const changed = JSON.stringify(fresh) !== JSON.stringify(state);
          state = fresh;
          if ($('message').className === 'bad' && $('message').textContent.startsWith(T('Palinsestra does not answer', 'Palinsestra non risponde'))) say('');
          if (place.list && !listNow()) { location.replace('#'); return; }
          if (changed && place.vpn) { if (state.vpn) drawVpn(); else location.replace('#'); } else if (changed && !place.settings && !place.parental) { frame(); await load(); }
        }
      } catch (e) { if (mine === visit) say(e.message, true); }
    }
    if (token && mine === visit) watch();
  }, state && (state.loading || place.vpn) ? 1500 : 5000);
}

window.addEventListener('hashchange', go);
document.addEventListener('visibilitychange', () => { if (!document.hidden && token && state) watch(); });
go();
