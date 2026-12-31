// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Everything a Palinsestra server can do besides giving the channels:
// favourites, a channel's guide, catch-up, recordings and rules, films and series, search,
// reminders. It hooks into tv.js with `extra`; in the standalone app (`host`) there is no server,
// and these entries do not appear.
'use strict';
const CONTROL = 'palinsestra-tv-control';
const ME = 'Questa TV non può registrare. Chi amministra il server deve collegarla di nuovo, con il codice, da «Collega una TV».';

/// What the server allows (`null` = version that does not say).
let features = null;

/// Request to the server. With [control] the recording permission applies.
async function ask(method, path, body, control) {
  if (host) return { status: 200, data: await host.ask(method, path, body) };
  const r = await fetch(path, {
    method,
    headers: { Authorization: 'Bearer ' + (control ? store.get(CONTROL) : token) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const data = await r.json().catch(() => null);
  if (r.ok || (r.status === 409 && data && data.state)) return { status: r.status, data };
  if (control && r.status === 401) { store.set(CONTROL, null); throw new Error(ME); }
  throw new Error((data && data.message) || 'Il server risponde con un errore (' + r.status + ').');
}
const read = async (path, control) => (await ask('GET', path, undefined, control)).data;

/// Does [action] and, if it fails, says why.
async function attempted(action) {
  try { return await action(); } catch (e) { say(e instanceof TypeError ? 'Il server non risponde.' : e.message, true); return undefined; }
}

const day = (t) => new Date(t).toLocaleDateString('it-IT', { weekday: 'short', day: 'numeric', month: 'short' });
const moment = (t) => (new Date(t).toDateString() === new Date().toDateString() ? 'oggi' : day(t)) + ' ' + hour(t);
const clock = (s) => {
  s = Math.max(0, Math.floor(s));
  const two = (n) => String(n).padStart(2, '0'), h = Math.floor(s / 3600);
  return (h ? h + ':' + two(Math.floor(s / 60) % 60) : Math.floor(s / 60)) + ':' + two(s % 60);
};
const gb = (n) => (n >= 1e9 ? (n / 1e9).toFixed(1).replace('.', ',') + ' GB' : Math.round(n / 1e6) + ' MB');

// ----------------------------------------------------------------- windows

// A question with a few answers, on top of everything (the video too).
let choice = null;
/// [link]: the text is an address, written in full; [code]: to be shown as a QR code too; [closed]:
/// it was closed, with or without an answer.
function choose(title, text, options, selected, { link = false, code = '', closed } = {}) {
  choice = { options, selected: selected || 0, closed };
  $('ask-title').textContent = title;
  $('ask-text').textContent = text || '';
  $('ask-text').hidden = !text;
  $('ask').classList.toggle('link', link);
  $('ask-code').hidden = !code || !qr.draw($('ask-code'), code);
  $('ask').hidden = false;
  drawChoice();
}
function drawChoice() {
  $('ask-list').replaceChildren(...choice.options.map(([label], i) => {
    const e = element('div', 'row' + (i === choice.selected ? ' selected' : ''), label);
    e.setAttribute('role', 'option');
    e.setAttribute('aria-selected', i === choice.selected);
    e.id = 'ask-' + i;
    e.dataset.index = i;
    return e;
  }));
  $('ask-list').setAttribute('aria-activedescendant', 'ask-' + choice.selected);
  $('ask-list').focus();
}
function closeChoice() {
  const { closed } = choice;
  choice = null;
  $('ask').hidden = true;
  if (closed) closed();
  if (view === 'panel') drawPanel(); else render();
}
function choiceKey(key) {
  const last = choice.options.length - 1;
  if (key === 'up') choice.selected = Math.max(0, choice.selected - 1);
  else if (key === 'down') choice.selected = Math.min(last, choice.selected + 1);
  else if (key === 'back') { closeChoice(); return true; }
  else if (key === 'ok') { const act = choice.options[choice.selected][1]; closeChoice(); if (act) act(); return true; }
  else return true;
  drawChoice();
  return true;
}

// Pages with a list, one on top of another: Back returns to the previous one. A page has: title,
// note, count(), row(i) (null = on its way), side(i), open(i), selected and, for the search,
// find(text). Optional: placeholder, filter (the search narrows the list, even with one letter or
// none), key(key) for keys of its own, hints(), shown() when you come back to it, closed(). A row
// can be off or moving.
const panels = [];
let panelFrom = 'browse';
const panel = () => panels[panels.length - 1];

function openPanel(p) {
  if (view !== 'panel') { panelFrom = view; panels.length = 0; }
  p.selected = p.selected || 0;
  panels.push(p);
  showPanel();
}
function showPanel() {
  const p = panel();
  $('panel-list').replaceChildren();
  $('panel-find').hidden = !p.find;
  $('panel-input').value = p.text || '';
  $('panel-input').placeholder = p.placeholder || 'Canali, programmi, film e serie';
  show('panel');
  drawPanel();
  if (p.find && !p.filter && !p.count()) $('panel-input').focus();
}
function closePanel() {
  const { closed } = panels.pop();
  if (closed) closed();
  if (panels.length) { showPanel(); if (panel().shown) panel().shown(); } else show(panelFrom === 'guide' || (panelFrom === 'watch' && playing) ? panelFrom : 'browse');
}

function drawPanel() {
  const p = panel();
  if (view !== 'panel' || !p) return;
  const typing = document.activeElement === $('panel-input');
  const count = p.count();
  p.selected = Math.max(0, Math.min(count - 1, p.selected));
  write($('panel-title'), p.title);
  write($('panel-note'), p.note || '');
  $('panel-list').setAttribute('aria-label', p.title);
  $('panel-list').classList.toggle('active', !typing);
  drawList($('panel-list'), count, p.selected, (i, old) => {
    const r = p.row(i) || { key: 'attesa-' + i, name: '…' };
    const key = r.key + '|' + (r.image || '');
    let e = old.get(key);
    if (!e) {
      e = element('div', 'row');
      e.dataset.key = key;
      if (r.image) {
        const image = element('img', 'logo');
        image.alt = '';
        image.onerror = () => { image.style.visibility = 'hidden'; };
        image.src = r.image;
        e.append(image);
      }
      const text = element('div', 'text');
      text.append(element('div', 'name'), element('div', 'now'));
      const progress = element('div', 'progress');
      progress.append(element('span'));
      e.append(text, progress, element('span', 'count'));
    }
    e.classList.toggle('off', !!r.off);
    e.classList.toggle('moving', !!r.moving);
    write(e.querySelector('.name'), r.name);
    write(e.querySelector('.now'), r.text || '');
    e.querySelector('.now').hidden = !r.text;
    write(e.querySelector('.count'), r.right || '');
    e.querySelector('.progress').hidden = !r.progress;
    e.querySelector('.progress span').style.width = Math.min(100, (r.progress || 0) * 100) + '%';
    return e;
  });
  if (!count) $('panel-list').append(element('p', 'empty', p.empty || 'Un momento…'));
  const s = (p.side && count && p.side(p.selected)) || null;
  $('panel').classList.toggle('wide', !p.side);
  $('panel-side').hidden = !p.side;
  if (s && $('panel-image').dataset.src !== (s.image || '')) {
    $('panel-image').dataset.src = s.image || '';
    $('panel-image').hidden = !s.image;
    if (s.image) $('panel-image').src = s.image; else $('panel-image').removeAttribute('src');
  }
  $('panel-about').textContent = (s && s.title) || '';
  write($('panel-facts'), (s && s.facts) || '');
  $('panel-text').textContent = (s && s.text) || '';
  write($('panel-hints'), typing ? 'Scrivi e premi OK · ↓ risultati · Indietro torna' : p.hints ? p.hints() : 'OK apre · CH+ CH− pagina' + (p.find ? ' · ↑ in cima per scrivere' : '') + ' · Indietro torna');
  if (!typing) $('panel-list').focus();
}
$('panel-image').onerror = () => { $('panel-image').hidden = true; };

function panelKey(key, event) {
  const p = panel();
  if (document.activeElement === $('panel-input')) {
    // Deleting a letter is not "Back"; the keyboard uses the rest.
    if (key === 'back' && event.keyCode !== 8) { closePanel(); return true; }
    if (key === 'ok') { find(); return true; }
    if (key === 'down' && p.count()) { $('panel-list').focus(); drawPanel(); return true; }
    return false;
  }
  if (p.key && p.key(key)) { redraw(p); return true; }
  switch (key) {
    case 'up':
      if (p.find && p.selected === 0) { $('panel-input').focus(); drawPanel(); return true; }
      p.selected--; break;
    case 'down': p.selected++; break;
    case 'pageUp': p.selected -= 8; break;
    case 'pageDown': p.selected += 8; break;
    case 'ok': case 'right': if (p.count() && p.row(p.selected)) p.open(p.selected); return true;
    case 'back': case 'left': closePanel(); return true;
    default: return !!key;
  }
  drawPanel();
  return true;
}
function find() {
  const p = panel(), text = $('panel-input').value.trim();
  if (text.length < 2 && !p.filter) { say('Scrivi almeno due lettere.'); return; }
  p.text = text;
  $('panel-list').focus();
  attempted(() => p.find(text));
}
/// Redraws only if [p] is still the open page.
const redraw = (p) => { if (panel() === p) drawPanel(); };

// ------------------------------------------------ favourites and reminders

// The same as the app's, kept in common by the server (`/sync`).
let shared = { rev: 0, state: { favorites: {}, reminders: {}, series: {} } };

async function loadShared() {
  const before = JSON.stringify(shared.state.favorites);
  shared = await read('sync');
  if (JSON.stringify(shared.state.favorites) !== before && channels.length) setChannels(channels);
}

/// Changes the shared state; if another device has changed it in the meantime it starts again from
/// what is there now.
async function changeShared(change) {
  let now = await read('sync');
  for (let i = 0; i < 5; i++) {
    change(now.state);
    const r = await ask('PUT', 'sync', now);
    now = r.data;
    if (r.status !== 409) { shared = now; if (channels.length) setChannels(channels); return; }
  }
  throw new Error('Il server è occupato: riprova.');
}

const isFavorite = (c) => Object.values(shared.state.favorites).some((l) => l.includes(c.id));

function toggleFavorite(c) {
  const on = !isFavorite(c);
  return attempted(async () => {
    await changeShared((s) => {
      if (on) {
        const name = Object.keys(s.favorites)[0] || 'Preferiti';
        s.favorites[name] = (s.favorites[name] || []).filter((x) => x !== c.id).concat(c.id);
      } else for (const name of Object.keys(s.favorites)) s.favorites[name] = s.favorites[name].filter((x) => x !== c.id);
    });
    say(on ? '«' + c.name + '» è tra i preferiti.' : '«' + c.name + '» non è più tra i preferiti.');
  });
}

const reminderKey = (c, p) => c.id + '@' + new Date(p.start).toISOString();
function toggleReminder(c, p) {
  const key = reminderKey(c, p), on = !shared.state.reminders[key];
  return attempted(async () => {
    await changeShared((s) => {
      if (on) s.reminders[key] = { channel: c.id, channelName: c.name, title: p.title, start: new Date(p.start).toISOString(), stop: new Date(p.stop).toISOString() };
      else delete s.reminders[key];
    });
    say(on ? 'Te lo ricordo due minuti prima, se la TV è su Palinsestra.' : 'Promemoria tolto.');
  });
}

const reminded = new Set();
function checkReminders() {
  if (choice || document.hidden) return;
  for (const [key, r] of Object.entries(shared.state.reminders)) {
    const start = Date.parse(r.start), now = Date.now();
    if (reminded.has(key) || now < start - 120000 || now > start + 600000) continue;
    reminded.add(key);
    const c = channels.find((x) => x.id === r.channel);
    if (!c || (playing && playing.id === c.id)) continue;
    choose(r.title, (now < start ? 'Comincia alle ' : 'È cominciato alle ') + hour(r.start) + ' su ' + c.name + '.', [['Guarda', () => play(c)], ['Ignora', null]], 1);
    return;
  }
}

// --------------------------------------------------------------------- VPN

const VPN_LEVELS = { channel: 'Solo questo canale', group: 'Tutto il gruppo', playlist: 'Tutta la playlist' };

/// Which way a channel, its group or its playlist goes ([of]).
function chooseVpn(c, done, of) {
  of = of || 'channel';
  const path = 'tv/vpn?channel=' + encodeURIComponent(c.id) + '&of=' + of;
  attempted(async () => {
    const v = await read(path), names = new Map(v.profiles.map((p) => [p.id, p.name]));
    if (!v.profiles.length) { say('Nessuna VPN. Si aggiunge ' + (host ? 'da «Gestisci», alla voce VPN.' : 'dalla pagina del server.'), true); return; }
    if (!v.editable) { say('La VPN la sceglie chi amministra il server.', true); return; }
    const nameOf = (id) => names.get(id) || 'rete normale';
    const pick = (body) => () => attempted(async () => {
      await ask('PUT', path, body);
      if (done) done();
      // Whoever is watching restarts from the new route.
      if (!host && playing && !playing.item) { failures = 0; open(playing); }
    });
    const options = [[(of === 'playlist' ? 'Come tutto il resto' : 'Come ' + (of === 'group' ? 'la playlist' : 'il gruppo')) + ' (' + nameOf(v.inherited) + ')', pick({ inherit: true })], ['Rete normale', pick({ vpn: null })]]
      .concat(v.profiles.map((p) => ['VPN ' + p.name, pick({ vpn: p.id })]));
    const now = !v.own ? 0 : v.vpn === null ? 1 : 2 + v.profiles.findIndex((p) => p.id === v.vpn);
    for (const level of v.levels) if (level !== of) options.push([VPN_LEVELS[level] + '…', () => chooseVpn(c, done, level)]);
    choose('Passa da…', (v.label || c.name) + ' · ' + VPN_LEVELS[of].toLowerCase() + (v.enabled ? '' : '\nLe VPN adesso sono spente: la scelta vale quando si riaccendono.'), options, now);
  });
}

/// A channel's link, even without starting it: it begins from the version being watched. Password
/// and token stay covered until asked for; the QR code contains the full link, so it only appears
/// then.
function showLink(c, done) {
  attempted(async () => {
    const { versions, provider } = await read('tv/link?channel=' + encodeURIComponent(c.id));
    if (!versions.length) { say('Il server non può inoltrare questo canale: il link lo vede solo chi ha il permesso.', true); return; }
    let i = Math.max(0, versions.findIndex((v) => c.variants && v.id === c.variants[versionOf(c)].id)), all = false;
    const draw = (selected) => {
      const v = versions[i], secret = [[v.url, v.hidden], [v.final, v.finalHidden]].some(([a, b]) => a && b && a !== b), open = all || !secret;
      const text = (versions.length > 1 ? 'Versione ' + (i + 1) + ' di ' + versions.length + ': ' + v.name + '\n\n' : '')
        + (open ? v.url : v.hidden)
        + (v.final ? '\n\nPorta a:\n' + (open ? v.final : v.finalHidden || v.final) : v.followed ? '\n\nNon rimanda ad altri indirizzi.' : '')
        + (provider ? '' : '\n\nÈ il link del server: quello del fornitore lo vede chi lo amministra.')
        + (open ? secret ? '\n\nContiene la password o il token: non mostrarlo a chi non conosci.' : '' : '\n\nI dati d\'accesso riconosciuti sono coperti.');
      const options = [];
      if (secret) options.push([all ? 'Copri di nuovo' : 'Mostra tutto, con il codice QR', () => { all = !all; draw(); }]);
      if (versions.length > 1) options.push(['Versione dopo', () => { i = (i + 1) % versions.length; draw(secret ? 1 : 0); }]);
      if (v.followed === false) options.push(['Dove porta?', () => attempted(async () => {
        Object.assign(v, (await read('tv/link?channel=' + encodeURIComponent(c.id) + '&follow=' + encodeURIComponent(v.id))).versions[i]);
        draw();
      })]);
      // On the TV there is nowhere to paste.
      if (!host && navigator.clipboard) options.push(['Copia il link intero', () => attempted(async () => { await navigator.clipboard.writeText(v.url); say('Link copiato.', true); })]);
      options.push(['Chiudi', done]);
      choose('Link di ' + c.name, text, options, Math.min(selected || 0, options.length - 1), { link: true, code: open ? v.url : '' });
    };
    draw();
  });
}

/// What can be done with a channel of the list when there is no server.
function channelMenu(c) {
  choose(c.name, c.groupName, [
    ['▦ Guida TV', () => guide.open()],
    ...(extra.vpn ? [['⇄ Passa da…', () => chooseVpn(c)]] : []),
    ['∞ Mostra link', () => showLink(c)],
  ]);
}

// ---------------------------------------------- a channel's guide, catch-up

const canReplay = (c, p) => c.replayDays && Date.parse(p.start) < Date.now() && Date.parse(p.start) > Date.now() - c.replayDays * 86400000;
const isLive = (p) => Date.parse(p.start) <= Date.now() && Date.parse(p.stop) > Date.now();

let recordings = [];
async function loadRecordings() { recordings = await read('tv/recordings', !!store.get(CONTROL)); }
/// The recording, scheduled or under way, of that programme.
const recordingOf = (c, p) => recordings.find((r) => r.channelId === c.id && (r.state === 'scheduled' || r.state === 'recording')
  && Math.abs(Date.parse(r.stop) - Date.parse(p.stop)) < 60000 && Date.parse(r.start) >= Date.parse(p.start) - 60000 && Date.parse(r.start) < Date.parse(p.stop));

function openGuide(c) {
  let list = [];
  const top = features.vpn ? 4 : 3;
  const p = {
    title: c.name,
    note: c.groupName,
    empty: '',
    count: () => top + list.length,
    row(i) {
      if (i === 0) return { key: 'preferito', name: isFavorite(c) ? '★ Togli dai preferiti' : '☆ Aggiungi ai preferiti' };
      if (i === 1) return { key: 'registra', name: '● Registra adesso…' };
      if (i === 2) return { key: 'link', name: '∞ Mostra link' };
      if (i < top) return { key: 'vpn', name: '⇄ Passa da…', right: 'VPN' };
      const x = list[i - top];
      const right = recordingOf(c, x) ? '● Si registra' : shared.state.reminders[reminderKey(c, x)] ? 'Promemoria' : isLive(x) ? 'In onda' : canReplay(c, x) ? 'Da rivedere' : '';
      return { key: x.start, name: x.title || '(senza titolo)', text: moment(x.start) + '–' + hour(x.stop), right, progress: isLive(x) ? parseFloat(percent(x)) / 100 : 0 };
    },
    side(i) {
      const x = list[i - top];
      return x ? { title: x.title, facts: moment(x.start) + '–' + hour(x.stop), text: x.description } : { image: pictureOf(c), title: c.name, text: list.length ? '' : p.about };
    },
    open(i) {
      if (i === 0) toggleFavorite(c).then(() => redraw(p));
      else if (i === 1) recordNow(c, () => redraw(p));
      else if (i === 2) showLink(c);
      else if (i < top) chooseVpn(c, () => redraw(p));
      else openProgramme(c, list[i - top], () => redraw(p));
    },
    about: 'Carico la guida…',
  };
  openPanel(p);
  attempted(async () => {
    const from = new Date(Date.now() - (c.replayDays || 0) * 86400000 - 3600000), to = new Date(Date.now() + 3 * 86400000);
    const [found] = await Promise.all([read('v1/channels/' + c.id + '/guide?from=' + from.toISOString() + '&to=' + to.toISOString()), loadRecordings().catch(() => {})]);
    list = found.filter((x) => x.stop && (Date.parse(x.stop) > Date.now() || canReplay(c, x)));
    p.about = list.length ? '' : 'Nessuna guida per questo canale.';
    const now = list.findIndex((x) => Date.parse(x.stop) > Date.now());
    if (p.selected === 0 && list.length) p.selected = top + Math.max(0, now);
    redraw(p);
  }).then(() => { if (p.about === 'Carico la guida…') { p.about = ''; redraw(p); } });
}

/// Page of a programme: everything that can be done. [done] redraws whoever opened it.
function openProgramme(c, p, done) {
  const after = (work) => () => Promise.resolve(work()).then(() => { if (done) done(); });
  const live = isLive(p), over = Date.parse(p.stop) <= Date.now(), r = recordingOf(c, p), options = [];
  if (live) options.push(['Guarda', () => play(c)]);
  if (canReplay(c, p)) options.push([live ? 'Guarda dall\'inizio' : 'Rivedi', () => playReplay(c, p)]);
  if (!over) {
    if (r) options.push([r.state === 'recording' ? 'Ferma la registrazione' : 'Annulla la registrazione', after(() => endRecording(r))]);
    else options.push(['Registra', after(() => record({ channel: c.id, title: p.title, start: live ? undefined : p.start, stop: p.stop }))]);
    options.push(['Registra tutte le puntate', after(() => recordAlways(c, p.title))]);
  }
  if (!over && !live) options.push([shared.state.reminders[reminderKey(c, p)] ? 'Togli il promemoria' : 'Ricordamelo', after(() => toggleReminder(c, p))]);
  options.push(['Chiudi', null]);
  const about = p.description || '';
  choose(p.title || '(senza titolo)', c.name + ' · ' + moment(p.start) + '–' + hour(p.stop) + (about ? '\n' + (about.length > 400 ? about.slice(0, 400) + '…' : about) : ''), options);
}

function playReplay(c, p) {
  const start = Math.floor(Date.parse(p.start) / 1000), end = Math.floor(Date.parse(p.stop) / 1000);
  playItem({
    id: 'replay-' + c.id + '-' + start, name: p.title || c.name, about: 'Replay · ' + c.name + ' · ' + moment(p.start), total: end - start,
    // Not all archives allow seeking: then it is reopened further on.
    where: (skip) => ({ url: 'replay/' + c.id + '?token=' + encodeURIComponent(token) + '&start=' + (start + skip) + '&end=' + end, skip }),
  });
}

// ------------------------------------------------- films, catch-up, archive

/// Watch something that has an end. [item] has name, about, where(seconds already watched), and
/// optionally kind, total, at (where to resume from), entry.
function playItem(item) {
  item.item = true;
  item.at = item.at || 0;
  item.groupName = item.about;
  item.back = view === 'panel' || view === 'guide' ? view : 'browse';
  play(item);
}

const position = (item, video) => (item.skip || 0) + (video.currentTime || 0);
const lengthOf = (item, video) => (isFinite(video.duration) && video.duration > 0 ? (item.skip || 0) + video.duration : item.total || 0);

function seekItem(item, video, step) {
  const to = Math.max(0, position(item, video) + step), total = lengthOf(item, video);
  if (total && to >= total - 5) return;
  const inside = to - (item.skip || 0);
  if (isFinite(video.duration) && video.seekable.length && inside >= 0) video.currentTime = inside;
  else if (item.where.length) { item.at = to; open(item); item.at = to; }
}

let savedAt = 0;
/// Remembers where you got to, also to reopen after a drop.
function progress(item, video, now) {
  if (!video.currentTime) return;
  item.at = position(item, video);
  const total = lengthOf(item, video);
  if (!item.entry || !total || item.at < 10 || (!now && Date.now() - savedAt < 15000)) return;
  savedAt = Date.now();
  if (item.at < total * 0.95) { item.entry.watched = false; remember([{ ...item.entry, position: Math.floor(item.at), duration: Math.floor(total) }]); } else if (!item.entry.watched) finished(item, total);
}
function finished(item, total) {
  item.entry.watched = true;
  const changes = [{ ...item.entry, position: 0, watched: true, ...(total ? { duration: Math.floor(total) } : {}) }];
  // The next episode appears in "Continue watching".
  const next = item.next && !(seen.entries.get(keyOf(item.next)) || {}).watched && item.next;
  if (next) changes.push({ ...next, position: 0, later: 1 });
  remember(changes);
}

// Films begun, watched and "My list": shared among the devices.
const seen = { entries: new Map(), list: new Map() };
const keyOf = (x) => x.kind + '/' + x.id;
function takeSeen(data) { for (const part of ['entries', 'list']) seen[part] = new Map(data[part].filter((x) => !x.removed).map((x) => [keyOf(x), x])); }
const loadSeen = async () => takeSeen(await read('viewing'));
function remember(items, part) {
  const body = {};
  body[part || 'entries'] = items.map(({ later, ...x }) => ({ ...x, at: new Date(Date.now() + (later || 0)).toISOString() }));
  for (const x of body[part || 'entries']) if (x.removed) seen[part || 'entries'].delete(keyOf(x)); else seen[part || 'entries'].set(keyOf(x), x);
  return ask('POST', 'viewing', body).then((r) => takeSeen(r.data)).catch(() => {});
}

const kinds = { movie: { name: 'Film', one: 'film' }, series: { name: 'Serie TV', one: 'serie' } };

function openCatalogue(kind) {
  let categories = null;
  const started = () => {
    const once = new Set();
    return [...seen.entries.values()].filter((x) => x.kind === kind && !x.watched).sort((a, b) => (a.at < b.at ? 1 : -1))
      .filter((x) => kind === 'movie' || (!once.has(x.seriesId) && once.add(x.seriesId)));
  };
  const saved = () => [...seen.list.values()].filter((x) => x.kind === kind).sort((a, b) => (a.at < b.at ? 1 : -1));
  const rows = () => [
    ...(started().length ? [['Continua a guardare', started().length, () => openTitles(kind, 'Continua a guardare', {}, started().map(titleOfEntry))]] : []),
    ...(saved().length ? [['La mia lista', saved().length, () => openTitles(kind, 'La mia lista', {}, saved().map((x) => ({ ...x, name: x.title })))]] : []),
    ['Cerca…', '', openSearch],
    ['Aggiunti di recente', '', () => openTitles(kind, 'Aggiunti di recente', { sort: 'added' })],
    ['Tutti', '', () => openTitles(kind, 'Tutti', {})],
    ...(categories || []).map((c) => [c.name, c.count, () => openTitles(kind, c.name, { category: c.id })]),
  ];
  const p = {
    title: kinds[kind].name, count: () => rows().length,
    row(i) { const [name, right] = rows()[i]; return { key: name + i, name, right: String(right) }; },
    open(i) { rows()[i][2](); },
  };
  openPanel(p);
  attempted(async () => { [categories] = await Promise.all([read('tv/films/' + kind + '/categories'), loadSeen()]); redraw(p); });
}

/// The film of an entry already watched, or the series of its episode.
const titleOfEntry = (x) => (x.seriesId === undefined ? { ...x, name: x.title } : { kind: 'series', id: x.seriesId, name: x.seriesName, poster: x.poster, category: x.category, note: 'S' + x.season + ' E' + x.number + ' · ' + x.title });

const PAGE = 60;
function openTitles(kind, title, query, ready) {
  const pages = new Map();
  let total = ready ? ready.length : null;
  const at = (i) => (ready ? ready[i] : (pages.get(Math.floor(i / PAGE)) || [])[i % PAGE]);
  function load(n) {
    if (ready || pages.has(n)) return;
    pages.set(n, []);
    const q = new URLSearchParams({ ...query, offset: n * PAGE, limit: PAGE });
    attempted(async () => {
      const d = await read('tv/films/' + kind + '?' + q);
      total = d.total;
      pages.set(n, d.titles);
      p.note = total === 1 ? '1 titolo' : total.toLocaleString('it-IT') + ' titoli';
      p.empty = 'Nessun titolo.';
      redraw(p);
    }).then(() => { if (!pages.get(n).length) pages.delete(n); });
  }
  const p = {
    title: kinds[kind].name + ' · ' + title, count: () => total || 0,
    row(i) {
      const t = at(i);
      if (!t) { load(Math.floor(i / PAGE)); return null; }
      const s = seen.entries.get('movie/' + t.id);
      return { key: t.id, name: t.name, text: t.note || t.category, right: (kind === 'movie' && s && s.watched ? '✓ ' : '') + (t.year || ''), progress: kind === 'movie' && s && !s.watched && s.duration ? s.position / s.duration : 0 };
    },
    side(i) { const t = at(i); return t && { image: t.poster, title: t.name, facts: factsOf(t) }; },
    open(i) { openTitle(kind, at(i)); },
  };
  openPanel(p);
  load(0);
}
const factsOf = (t) => [t.year, t.genre || t.category, t.duration ? Math.round(t.duration / 60) + ' min' : '', t.rating ? 'voto ' + String(t.rating).replace('.', ',') : ''].filter(Boolean).join(' · ');

function openTitle(kind, t) {
  let d = null;
  const poster = () => (d && d.poster) || t.poster || undefined;
  const base = () => ({ poster: poster(), category: t.category || undefined });
  const episodes = () => (d ? d.seasons.reduce((all, s) => all.concat(s.episodes), []) : []);
  const entryOf = (e) => (e
    ? { kind: 'series', id: e.id, title: e.title, seriesId: t.id, seriesName: t.name, season: e.season, number: e.number, format: e.format, ...base() }
    : { kind: 'movie', id: t.id, title: t.name, format: d.format, ...base() });
  function start(e, over) {
    const entry = entryOf(e), old = seen.entries.get(keyOf(entry)), format = (e ? e.format : d.format) || 'mp4', all = episodes(), next = e && all[all.indexOf(e) + 1];
    playItem({
      id: keyOf(entry), entry, next: next && entryOf(next), name: e ? t.name + ' · S' + e.season + ' E' + e.number : t.name, about: e ? e.title : factsOf(d),
      kind: format === 'm3u8' ? 'hls' : format === 'ts' ? 'ts' : 'file', total: (e ? e.duration : d.duration) || 0, at: !over && old && !old.watched ? old.position || 0 : 0,
      where: () => ({ url: entry.kind + '/tv/' + encodeURIComponent(token) + '/' + entry.id + '.' + format }),
    });
  }
  function last() {
    const mine = [...seen.entries.values()].filter((x) => x.seriesId === t.id && x.kind === 'series').sort((a, b) => (a.at < b.at ? 1 : -1))[0];
    return (mine && !mine.watched && episodes().find((e) => e.id === mine.id)) || episodes().find((e) => !(seen.entries.get('series/' + e.id) || {}).watched) || episodes()[0];
  }
  function rows() {
    if (!d) return [];
    const inList = seen.list.has(kind + '/' + t.id);
    const list = { name: inList ? '★ Togli dalla mia lista' : '☆ Aggiungi alla mia lista', act: () => { remember([{ kind, id: t.id, title: t.name, format: d.format, year: d.year || undefined, rating: d.rating || undefined, removed: inList, ...base() }], 'list'); redraw(p); } };
    const old = seen.entries.get('movie/' + t.id);
    const resume = (s) => (s && !s.watched && s.position > 10 ? '▶ Riprendi da ' + clock(s.position) : '▶ Guarda');
    if (kind === 'movie') {
      return [
        { name: resume(old), act: () => start(null) },
        ...(old && !old.watched && old.position > 10 ? [{ name: 'Dall\'inizio', act: () => start(null, true) }] : []),
        { name: old && old.watched ? '✓ Segna da vedere' : 'Segna come visto', act: () => { remember([{ ...entryOf(null), position: 0, watched: !(old && old.watched) }]); redraw(p); } },
        list,
      ];
    }
    const e = last();
    return [
      ...(e ? [{ name: resume(seen.entries.get('series/' + e.id)), text: 'S' + e.season + ' E' + e.number + ' · ' + e.title, act: () => start(e) }] : []),
      list,
      ...episodes().map((x) => {
        const s = seen.entries.get('series/' + x.id);
        return { name: 'S' + x.season + ' E' + x.number + ' · ' + x.title, right: s && s.watched ? '✓' : x.duration ? Math.round(x.duration / 60) + ' min' : '', progress: s && !s.watched && s.duration ? s.position / s.duration : 0, episode: x, act: () => start(x) };
      }),
    ];
  }
  const p = {
    title: t.name, count: () => rows().length,
    row(i) { return { key: i + '', ...rows()[i] }; },
    side(i) { const e = rows()[i].episode; return { image: poster(), title: e ? e.title : t.name, facts: e ? '' : factsOf(d), text: (e && e.plot) || d.plot }; },
    open(i) { rows()[i].act(); },
  };
  openPanel(p);
  attempted(async () => { [d] = await Promise.all([read('tv/films/' + kind + '/' + t.id), loadSeen()]); redraw(p); }).then(() => { if (!d) { p.empty = 'Scheda non disponibile.'; redraw(p); } });
}

// -------------------------------------------------------------- recordings

/// Recording is only allowed for TVs linked by the administrator.
async function recorder(method, path, body) {
  if (!store.get(CONTROL)) throw new Error(ME);
  return (await ask(method, 'v1/' + path, body, true)).data;
}
const record = (body) => attempted(async () => { recordings = await recorder('POST', 'recordings', body); say('Il server registra «' + (body.title || 'il canale') + '».'); });
const recordAlways = (c, title) => attempted(async () => {
  await recorder('POST', 'rules', { text: title, match: 'exact', channelId: c.id });
  await loadRecordings();
  say('Il server registrerà ogni nuova puntata di «' + title + '» su ' + c.name + '.');
});
const endRecording = (r) => attempted(async () => {
  recordings = r.state === 'recording' ? await recorder('POST', 'recordings/' + r.id + '/stop') : await recorder('DELETE', 'recordings/' + r.id);
  say(r.state === 'recording' ? 'Fermata: la parte registrata resta.' : 'Registrazione annullata.');
});

function recordNow(c, done) {
  const now = (programmes.get(c.id) || {}).now, minutes = (n) => new Date(Date.now() + n * 60000).toISOString();
  const go = (stop, title) => () => record({ channel: c.id, title, stop }).then(() => { if (done) done(); });
  const mine = recordings.find((r) => r.channelId === c.id && r.state === 'recording');
  choose('Registra ' + c.name, c.drm === 'yes' ? 'È protetto da DRM: non si può registrare.' : c.drm ? 'Potrebbe essere protetto da DRM: in quel caso non si registra.' : '', [
    ...(mine ? [['Ferma «' + mine.title + '»', () => endRecording(mine).then(() => { if (done) done(); })]] : []),
    ...(now && Date.parse(now.stop) > Date.now() ? [['Fino alla fine di «' + now.title + '» (' + hour(now.stop) + ')', go(now.stop, now.title)]] : []),
    ['30 minuti', go(minutes(30))], ['Un\'ora', go(minutes(60))], ['2 ore', go(minutes(120))], ['3 ore', go(minutes(180))], ['Annulla', null],
  ]);
}

function openRecordings() {
  let rules = [];
  const states = { recording: '● In corso', scheduled: 'In programma', done: '', failed: 'Non riuscita' };
  const order = ['recording', 'scheduled', 'done', 'failed'];
  const sorted = () => [...recordings].sort((a, b) => order.indexOf(a.state) - order.indexOf(b.state) || (a.state === 'scheduled' ? 1 : -1) * (Date.parse(a.start) - Date.parse(b.start)));
  const p = {
    title: 'Registrazioni', empty: 'Un momento…', count: () => recordings.length + rules.length,
    row(i) {
      const r = sorted()[i];
      if (r) return { key: r.id, name: r.title, text: r.channel + ' · ' + moment(r.start) + '–' + hour(r.stop) + (r.bytes ? ' · ' + gb(r.bytes) : '') + (r.error ? ' · ' + r.error : ''), right: r.paused ? 'In pausa' : states[r.state] };
      const x = rules[i - recordings.length];
      return { key: x.id, name: 'Sempre: ' + (x.label || x.text), text: (x.channel || 'Tutti i canali') + ' · in programma ' + x.planned, right: x.enabled ? 'Regola' : 'Regola spenta' };
    },
    open(i) {
      const r = sorted()[i], again = (work) => () => attempted(work).then(() => { redraw(p); });
      if (!r) {
        const x = rules[i - recordings.length];
        choose('Regola «' + x.text + '»', 'Registra ogni nuova puntata su ' + (x.channel || 'tutti i canali') + '.', [
          [x.enabled ? 'Spegni' : 'Accendi', again(async () => { rules = await recorder('PUT', 'rules/' + x.id, { ...x, enabled: !x.enabled }); await loadRecordings(); })],
          ['Elimina la regola', again(async () => { rules = await recorder('DELETE', 'rules/' + x.id); await loadRecordings(); })], ['Chiudi', null]]);
        return;
      }
      const remove = () => choose('Eliminare «' + r.title + '»?', 'Si elimina anche il file, per sempre.', [['Annulla', null], ['Elimina', again(async () => { recordings = await recorder('DELETE', 'recordings/' + r.id); say('Eliminata.'); })]]);
      choose(r.title, r.channel + ' · ' + moment(r.start) + (r.error ? '\n' + r.error : ''), [
        ...(r.state === 'done' ? [['Guarda', () => playItem({ id: 'rec-' + r.id, name: r.title, about: 'Registrata · ' + r.channel + ' · ' + moment(r.start), kind: /\.mp4$/.test(r.file || '') ? 'file' : 'ts', total: Math.round((Date.parse(r.stop) - Date.parse(r.start)) / 1000), where: () => ({ url: 'recordings/' + r.id + '?token=' + encodeURIComponent(token) }) })]] : []),
        ...(r.state === 'recording' ? [[r.paused ? 'Riprendi' : 'Pausa (questo tratto non resta)', again(async () => { recordings = await recorder('POST', 'recordings/' + r.id + (r.paused ? '/resume' : '/pause')); })]] : []),
        r.state === 'done' || r.state === 'failed' ? ['Elimina', remove] : [r.state === 'recording' ? 'Ferma' : 'Annulla la registrazione', () => endRecording(r).then(() => redraw(p))],
        ['Chiudi', null]]);
    },
  };
  openPanel(p);
  attempted(async () => {
    await loadRecordings();
    if (store.get(CONTROL)) rules = await recorder('GET', 'rules');
  }).then(() => { p.empty = 'Ancora niente. Si registra dalla guida di un canale: freccia destra sul canale.'; redraw(p); });
}

// ------------------------------------------------------------------ search

function openSearch() {
  let rows = [];
  const p = {
    title: 'Cerca', empty: '', count: () => rows.length,
    row: (i) => rows[i], open: (i) => rows[i].act(),
    async find(text) {
      rows = [];
      p.empty = 'Cerco…';
      drawPanel();
      const words = text.toLowerCase().split(/\s+/), q = encodeURIComponent(text), films = features && features.films;
      const none = () => ({ titles: [] });
      const [shows, movies, series] = await Promise.all([
        read('v1/search?q=' + q),
        films ? read('tv/films/movie?limit=30&q=' + q).catch(none) : none(),
        films ? read('tv/films/series?limit=30&q=' + q).catch(none) : none(),
        loadRecordings().catch(() => {}),
      ]);
      const title = (kind) => (t) => ({ key: kind + t.id, name: t.name, text: t.category, right: kind === 'movie' ? 'Film' : 'Serie', act: () => openTitle(kind, t) });
      rows = [
        ...channels.filter((c) => words.every((w) => c.name.toLowerCase().includes(w))).slice(0, 20).map((c) => ({ key: c.id, name: c.name, text: c.groupName, right: 'Canale', act: () => play(c) })),
        ...movies.titles.map(title('movie')), ...series.titles.map(title('series')),
        ...shows.map((x) => ({ key: x.channelId + x.start, name: x.title, text: x.channel + ' · ' + moment(x.start) + '–' + hour(x.stop), right: 'In TV', act: () => { const c = channels.find((y) => y.id === x.channelId); if (c) openProgramme(c, x, () => redraw(p)); } })),
      ];
      p.empty = 'Nessun risultato per «' + text + '».';
      p.selected = 0;
      redraw(p);
    },
  };
  openPanel(p);
}

// ------------------------------------------------------------------ hooks

const link = (c) => ['∞ Link', () => showLink(c, showBar)];

extra = {
  /// Entries at the top of the groups.
  groups(all) {
    if (!features) return [];
    const byId = new Map(all.map((c) => [c.id, c]));
    const lists = Object.entries(shared.state.favorites).map(([name, ids]) => ({ name: '★ ' + name, list: ids.map((id) => byId.get(id)).filter(Boolean) })).filter((g) => g.list.length);
    const page = (name, open) => ({ name, list: [], open });
    return [
      page('Cerca…', openSearch),
      ...(features.films ? [page('► Film', () => openCatalogue('movie')), page('► Serie TV', () => openCatalogue('series'))] : []),
      ...(features.recordings ? [page('● Registrazioni', openRecordings)] : []),
      ...lists,
    ];
  },
  /// Channels arrived: [found] are the possibilities declared by the server.
  ready(found) { features = found || null; if (features) loadShared().catch(() => {}); },
  paired(control) { store.set(CONTROL, control || null); },
  active: () => !!features,
  /// In the standalone app, of all this there is only the choice of the VPN.
  vpn: false,
  channel: (c) => (features ? openGuide(c) : channelMenu(c)),
  key(name) {
    const c = view === 'watch' ? playing : view === 'browse' ? shown[selected] : view === 'guide' ? guide.channel() : null;
    if (!features) {
      if (name !== 'yellow' || !extra.vpn || !c) return false;
      chooseVpn(c);
      return true;
    }
    if (name === 'blue') { openSearch(); return true; }
    if (!c || c.item) return false;
    if (name === 'red') recordNow(c); else if (name === 'yellow') toggleFavorite(c).then(render); else return false;
    return true;
  },
  /// Buttons and labels for the bar over the video.
  actions: (c) => (!features ? extra.vpn ? [['⇄ VPN', () => chooseVpn(c, showBar)], link(c)] : [link(c)] : [
    ...(features.recordings ? [['● Registra', () => recordNow(c)]] : []),
    [isFavorite(c) ? '★ Preferito' : '☆ Preferito', () => toggleFavorite(c).then(showBar)],
    ['Programmi', () => openGuide(c)],
    ...(features.vpn ? [['⇄ VPN', () => chooseVpn(c, showBar)]] : []),
    link(c),
  ]),
  tags: (c) => [
    ...(recordings.some((r) => r.channelId === c.id && r.state === 'recording') ? [['● REC', 'live']] : []),
    ...(isFavorite(c) ? [['★', '']] : []),
    ...(c.replayDays ? [['Replay', '']] : []),
  ],
  modal: () => !!choice,
  choiceKey,
  panelKey,
  redraw: drawPanel,
  /// End of a film or a catch-up: back to where you started from.
  closed(item) { if (item.back === 'panel' && panels.length) showPanel(); else show(item.back === 'guide' ? 'guide' : 'browse'); },
  progress,
  finished(item) { if (item.entry && !item.entry.watched) finished(item, 0); },
  seek: seekItem,
  position,
  length: lengthOf,
  clock,
};

$('panel-find').addEventListener('submit', (e) => { e.preventDefault(); find(); });
$('panel-input').addEventListener('focus', drawPanel);
$('panel-list').addEventListener('click', (e) => {
  const row = e.target.closest('.row'), p = panel();
  if (!row || !p) return;
  p.selected = Number(row.dataset.index);
  $('panel-list').focus();
  drawPanel();
  panelKey('ok', e);
});
$('panel-list').addEventListener('wheel', (e) => { const p = panel(); if (p) { p.selected += e.deltaY > 0 ? 3 : -3; drawPanel(); } }, { passive: true });
$('ask-list').addEventListener('click', (e) => { const row = e.target.closest('.row'); if (row && choice) { choice.selected = Number(row.dataset.index); choiceKey('ok'); } });
setInterval(checkReminders, 15000);
setInterval(() => { if (features && token && !document.hidden) loadShared().catch(() => {}); }, 300000);
