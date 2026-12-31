// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Fa sulla TV la piccola parte del server Palinsestra che serve a guardare:
// carica liste e guide e risponde alle stesse richieste di tv/ui/tv.js.
'use strict';
const crypto = require('crypto');
const http = require('http');
const { open, read, readAll, has, UserError } = require('./http');
const { ListReader } = require('./foreign');
const xtream = require('./xtream');
const { GuideReader, between, nowNext } = require('./guide');
const { Logos } = require('./logos');
const { Lcn, isLcn, nameKey } = require('./lcn');
const { geoBlocked, clean } = require('./marks');
const { sets, freeFirst, merged, certain } = require('./variants');
const { records, patched, channelId } = require('./sync');
const { cleanView, placed, shortest, groupsOf, baseOrder, channelsOf, numbering, hides, idsOf, everyChannel } = require('./view');
const { cleanRules, applyRules } = require('./rules');
const { History, ORDER, look } = require('./history');
const { Vpn, cleanVpn } = require('./vpn');
const { code, countriesOf, countryName } = require('./country');
const { coverLink, stripCredentials } = require('./links');
const { Remote, LOOKS, CHANGES, cleanDevices, reply, body, sameText } = require('./remote');

// Ogni quanti minuti si rilegge una lista, se non si è scelto.
const EVERY = 720, RETRY = 60000, CHECK = 600000;
const SAVE_TIMEOUT = 8000, POLL = 25000, PAGE = 200;
// Dopo quanto si riprova a cercare una VPN per lo stesso canale, e quante.
const AGAIN = 600000, MOST = 3;

async function loadLink(url, way) {
  const reader = new ListReader(url);
  await read(url, way, (c) => reader.write(c));
  const list = reader.end();
  if (!list.valid) throw new UserError('Questo link non è una lista di canali');
  return list;
}

/** Canali di una lista: `{ type: 'm3u', url }` o `{ type: 'xtream', server, username, password }`. */
async function loadList(list, via) {
  const way = { via, headers: list.agent ? { 'User-Agent': list.agent } : {} };
  if (list.type === 'xtream') {
    const l = xtream.login(list.server, list.username, list.password);
    if (!l) throw new UserError('Indirizzo del server non valido');
    if (!l.username || !l.password) throw new UserError('Servono utente e password');
    return xtream.load(l, way);
  }
  const l = xtream.fromLink(list.url || '');
  if (l) {
    // Alcuni fornitori hanno solo il link: se l'API non va, si usa quello.
    try { return await xtream.load(l, way); } catch (e) { return loadLink(list.url, way); }
  }
  return loadLink((list.url || '').trim(), way);
}

/** Tiene solo i campi noti, così da fuori non entra altro. */
function cleanList(raw) {
  const s = (k, max) => (typeof (raw || {})[k] === 'string' ? raw[k].trim().slice(0, max || 2000) : '');
  const type = s('type') === 'xtream' ? 'xtream' : 'm3u';
  const id = /^[0-9a-f]{16}$/.test(s('id')) ? s('id') : crypto.randomBytes(8).toString('hex');
  const out = { id, type, name: s('name', 60) || (type === 'xtream' ? 'Xtream Codes' : 'Playlist') };
  if (type === 'xtream') Object.assign(out, { server: s('server'), username: s('username', 200), password: s('password', 200) });
  else {
    out.url = s('url');
    if (!/^https?:\/\//i.test(out.url)) throw new UserError('Il link deve cominciare con http:// o https://');
  }
  if (s('guide')) {
    out.guide = s('guide');
    if (!/^https?:\/\//i.test(out.guide)) throw new UserError('Il link della guida deve cominciare con http:// o https://');
  }
  if (raw && raw.off) out.off = true;
  // Minuti tra un aggiornamento e l'altro (0 = solo a mano).
  if (raw && Number.isInteger(raw.every) && raw.every >= 0 && raw.every <= 129600 && raw.every !== EVERY) out.every = raw.every;
  if (s('agent', 300)) out.agent = s('agent', 300).replace(/[^\x20-\x7e]+/g, ' ');
  const rules = cleanRules(raw && raw.rules);
  if (rules.length) out.rules = rules;
  // Ultima modifica: servirà a confrontare la lista con quella di un'altra app.
  if (raw && Number.isSafeInteger(raw.changed) && raw.changed > 0) out.changed = raw.changed;
  const view = cleanView(raw && raw.view);
  if (view) out.view = view;
  return out;
}

/** I canali di una lista dopo le regole, con i doppioni riuniti. */
function ruled(raw, rules) {
  for (const e of raw) delete e.variants;
  return merged(applyRules(raw, rules));
}

const NO_GROUP = 'Senza gruppo';

const MAX_GUIDES = 6;

/**
 * Certe liste indicano una guida per ogni paese del mondo: scaricarle tutte
 * bloccherebbe la TV. Si tengono quelle dei paesi con più canali visibili,
 * riconosciuti dalla fine dei `tvg-id` (`Rai1.it`) e dal nome del file.
 */
function bestGuides(urls, groups) {
  if (urls.length <= MAX_GUIDES) return urls;
  const seen = new Map();
  for (const entries of groups) for (const e of entries) {
    const end = /\.([a-z]{2})(@.*)?$/i.exec(e.tvgId || '');
    if (end) seen.set(end[1].toLowerCase(), (seen.get(end[1].toLowerCase()) || 0) + 1);
  }
  const score = (url) => Math.max(0, ...url.toLowerCase().split('/').slice(3).join('/').split(/[^a-z]+/).map((word) => seen.get(word) || 0));
  return urls.map((u, i) => [score(u), i, u]).sort((a, b) => b[0] - a[0] || a[1] - b[1]).slice(0, MAX_GUIDES).map((x) => x[2]);
}

/** Ciò da cui dipendono i canali di una lista. */
const linkOf = (l) => JSON.stringify([l.type, l.url, l.server, l.username, l.password].concat(l.agent || []));

/**
 * Lo stesso link con utente, password o token nuovi, scritti dov'erano: nei
 * parametri, o davanti al nome del sito.
 */
function withLogin(link, given) {
  const u = new URL(link), names = { username: /^(username|user|usr|login)$/i, password: /^(password|pass|pwd)$/i, token: /^(token|auth|key|apikey|api_key|access_token)$/i };
  for (const k of Object.keys(names)) {
    if (!given[k]) continue;
    const param = [...u.searchParams.keys()].find((x) => names[k].test(x));
    if (param) u.searchParams.set(param, given[k]);
    else if (k === 'token') throw new UserError('In questo link non c\'è un token: scrivi il link nuovo per intero');
    else u[k] = encodeURIComponent(given[k]);
  }
  if (u.password && !u.username) throw new UserError('Scrivi anche il nome utente');
  return u.href;
}


/** Voci il cui nome contiene ogni parola di `q`. */
function matching(all, q, nameOf) {
  const words = nameKey(q || '').split(' ').filter(Boolean);
  if (!words.length) return all;
  return all.filter((x) => { const name = nameKey(nameOf(x)); return words.every((w) => name.includes(w)); });
}

const slice = (all, from) => { const i = Math.max(0, Number(from) || 0); return all.slice(i, i + PAGE); };

/** Dove sta una lista, senza percorso né parametri: possono essere segreti. */
function hostOf(list) {
  const text = list.type === 'xtream' ? list.server : list.url;
  try { return new URL(text.includes('://') ? text : 'http://' + text).host; } catch (e) { return ''; }
}

/** Ordine di partenza di una lista. */
const sortOf = (list) => (list.view && list.view.sort) || 'list';

class LocalServer {
  constructor() {
    this.token = crypto.randomBytes(24).toString('hex');
    this.lists = [];         // liste attuali, le stesse salvate dalla pagina della TV
    this.data = new Map();   // id della lista → { key, at, entries, guides, skipped, error }
    this.wanted = null;      // liste del caricamento in corso
    this.shown = null;       // ciò di cui `answer` è l'elenco
    this.guidesRead = null;      // guide già lette, e per quali canali
    this.guideSources = 0;   // guide indicate dalle liste
    this.lcn = new Lcn();
    // Cresce a ogni modifica fatta da fuori: la pagina della TV, che ha la
    // memoria, la segue con `GET /remote` e così conferma di aver salvato.
    this.rev = 0;
    this.savedRev = 0;
    this.waiting = new Set();
    this.remote = new Remote(this, () => this.changed());
    this.byId = new Map();
    this.heads = new Map();  // id di una versione → canale sotto cui sta
    this.vpn = new Vpn();
    this.past = new History();
    this.author = 'TV LG';   // chi sta facendo la modifica
    this.logos = new Logos();
    this.sought = new Map(); // canale → ultima ricerca di una VPN
    this.answer = null;
    this.programmes = new Map();
    this.loading = null;
    this.generation = 0;
    this.starting = null;
  }

  /** Solo da questa TV; ogni avvio ha un token nuovo. */
  listen() {
    if (!this.starting) {
      this.starting = new Promise((done, failed) => {
        this.http = http.createServer((req, res) => this.handle(req, res));
        this.http.on('error', failed);
        // I loghi hanno una porta loro: un browser apre al massimo sei
        // collegamenti per porta, e quelli lenti fermerebbero i canali.
        this.logoHttp = http.createServer((req, res) => this.logo(req, res));
        this.logoHttp.on('error', failed);
        // Le liste si rileggono anche se nessuno tocca niente per giorni.
        this.clock = setInterval(() => { if (this.lists.some((l) => !l.off && this.isOld(l))) this.refresh(); }, CHECK);
        this.clock.unref();
        this.logoHttp.listen(0, '127.0.0.1', () => this.http.listen(0, '127.0.0.1', () => done({ port: this.http.address().port, logos: this.logoHttp.address().port, token: this.token })));
      });
    }
    return this.starting;
  }

  close() {
    this.generation++;
    clearInterval(this.clock);
    this.remote.close();
    this.vpn.close();
    if (this.http) this.http.close();
    if (this.logoHttp) this.logoHttp.close();
    this.wake();
  }

  // ---------------------------------------------------------------- liste

  isOld(l) {
    const d = this.data.get(l.id), every = l.every === undefined ? EVERY : l.every;
    return !d || d.key !== linkOf(l) || (d.error ? Date.now() - d.at >= RETRY : every > 0 && Date.now() - d.at >= every * 60000);
  }

  /** Carica le liste nuove, cambiate o vecchie (con `data` tutte, o la sola `data.id`); delle altre rifà l'elenco. */
  async refresh(data) {
    const active = this.lists.filter((l) => !l.off);
    const old = (l) => (data && (!data.id || data.id === l.id)) || this.isOld(l);
    const wanted = JSON.stringify(active.map((l) => [l.id, linkOf(l), l.guide]));
    if (this.loading && this.wanted === wanted) { this.compose(); return; }
    const missing = active.filter(old);
    // Con una lista mai vista la TV aspetta; chi guarda intanto continua.
    if (missing.some((l) => !this.data.has(l.id) || this.data.get(l.id).key !== linkOf(l))) this.answer = null;
    this.wanted = wanted;
    const mine = ++this.generation;
    if (!missing.length) this.compose();
    this.loading = this.load(missing, mine).catch(() => {}).then(() => { if (mine === this.generation) this.loading = null; });
  }

  async load(lists, mine) {
    if (this.lists.some((l) => !l.off && sortOf(l) !== 'list')) await this.lcn.update();
    // Una alla volta: due listoni insieme sono troppi per la memoria di una TV.
    for (const list of lists) {
      if (mine !== this.generation) return;
      const key = linkOf(list), before = this.data.get(list.id);
      try { this.keep(list, await loadList(list, await this.vpn.via(['s:' + list.id]))); } catch (e) {
        // Se un aggiornamento fallisce, meglio i canali di prima.
        const last = before && before.key === key ? before : { key, entries: [], guides: [], skipped: 0 };
        this.data.set(list.id, Object.assign({}, last, { at: Date.now(), error: e instanceof UserError ? e.message : 'Lista non leggibile' }));
      }
    }
    if (mine !== this.generation) return;
    this.compose();
    await this.loadGuides(mine);
  }

  /** Tiene i canali appena letti di una lista. */
  keep(list, data) {
    const seen = new Map();
    for (const e of data.entries) {
      const key = list.id + '\n' + e.group + '\n' + e.name, n = seen.get(key) || 0;
      seen.set(key, n + 1);
      // Stabile tra un aggiornamento e l'altro: ci si basano l'ordine scelto
      // e il ricordo dell'ultimo canale.
      e.list = list.id;
      e.id = channelId(list.id, e.group, e.name, n);
      if (n) e.copy = n;
      e.own = e.group;
      // Chi vuole un nome suo per la lista lo vuole anche per i canali.
      if (list.agent && !has(e.headers || {}, 'user-agent')) e.headers = Object.assign({ 'User-Agent': list.agent }, e.headers);
    }
    this.data.set(list.id, { key: linkOf(list), at: Date.now(), raw: data.entries, entries: ruled(data.entries, list.rules), rules: JSON.stringify(list.rules), guides: data.guides, skipped: data.skipped, error: null });
  }

  /** Rifà l'elenco dei canali da ciò che è già in memoria. */
  compose() {
    const active = this.lists.filter((l) => !l.off);
    for (const id of [...this.data.keys()]) if (!active.some((l) => l.id === id)) this.data.delete(id);
    if (active.some((l) => { const d = this.data.get(l.id); return !d || d.key !== linkOf(l); })) return;
    for (const l of active) {
      const d = this.data.get(l.id), rules = JSON.stringify(l.rules);
      if (d.raw && d.rules !== rules) { d.entries = ruled(d.raw, l.rules); d.rules = rules; }
    }
    const shown = JSON.stringify([active, active.map((l) => this.data.get(l.id).at), this.lcn.version, this.vpn.data.profiles.length]);
    if (this.answer && shown === this.shown) return;
    const byId = new Map(), heads = new Map(), errors = [];
    let found = [];
    let skipped = 0;
    for (const list of active) {
      const data = this.data.get(list.id);
      if (data.error) errors.push('«' + list.name + '»: ' + data.error + '.');
      skipped += data.skipped;
      const table = this.lcn.table(sortOf(list)), number = numbering(list.view, table), hidden = hides(list.view);
      for (const g of groupsOf(data.entries, list.view)) {
        if (!g.shown) continue;
        for (const e of channelsOf(g, list.view, table)) {
          if (!hidden(e)) found.push({ group: e.group, tvgId: e.tvgId, plain: e.plain, same: e.same, entry: e, number: number(e), list: list.id });
        }
      }
    }
    // Più liste: lo stesso canale nei gruppi con lo stesso nome è uno solo.
    found = active.length > 1 ? sets(found) : found.map((f) => [f]);
    const known = new Set();
    const channels = found.map((all) => {
      const versions = freeFirst([].concat(...all.map((f) => f.entry.variants || [f.entry])), (v) => v.name), e = versions[0], who = certain(e);
      byId.set(e.id, e);
      const c = Object.assign({ id: e.id, name: clean(e.name), group: e.group ? [e.group] : [], logo: e.logo ? 'logo?id=' + e.id : null, kind: e.kind, official: e.official, geo: geoBlocked(e.name) || undefined }, (all.find((f) => f.number.lcn) || all[0]).number);
      if (versions.length > 1) {
        // Se una cade si passa da soli a un'altra solo se è di certo lo stesso
        // canale; le altre si scelgono.
        c.variants = versions.map((v) => { byId.set(v.id, v); heads.set(v.id, e.id); return { id: v.id, name: clean(v.name), kind: v.kind, official: v.official, geo: geoBlocked(v.name) || undefined, safe: v === e || (!!who && certain(v) === who) }; });
      }
      // Già visto in un altro gruppo: in «Tutti i canali» non si ripete.
      if (who) { if (known.has(who)) c.again = true; else known.add(who); }
      return c;
    });
    const playlists = active.map((list) => this.everything(list, channels, found));
    this.byId = byId;
    this.heads = heads;
    this.shown = shown;
    this.answer = JSON.stringify({ channels, playlists, numbered: channels.some((c) => c.number !== null), skipped, errors, vpn: this.vpn.data.profiles.length > 0 });
  }

  /**
   * «Tutti» di una lista: posizioni in `channels`, già in ordine. Chi sta in
   * più gruppi ha anche `variants`, quelle di tutti i gruppi insieme.
   */
  everything(list, channels, found) {
    const lcn = this.lcn.table(sortOf(list)) !== null, items = [];
    found.forEach((all, at) => {
      if (!all.some((f) => f.list === list.id)) return;
      const c = channels[at], e = all[0].entry;
      items.push({ at, key: certain(e) || 'n' + e.plain, number: lcn && !c.lcn ? null : c.number });
    });
    const order = everyChannel(items);
    return {
      id: list.id, name: list.name,
      order: lcn ? 'lcn' : items.some((x) => x.number !== null) ? 'number' : 'list',
      channels: order.map((all) => {
        if (all.length === 1) return all[0];
        // Senza lo stesso `tvg-id` il nome uguale non basta per passare da soli
        // all'altra versione: si può solo scegliere.
        const sure = !!certain(found[all[0]][0].entry);
        const versions = [].concat(...all.map((at, i) => {
          const c = channels[at], own = c.variants || [{ id: c.id, name: c.name, kind: c.kind, official: c.official, geo: c.geo, safe: true }];
          return i && !sure ? own.map((v) => Object.assign({}, v, { safe: false })) : own;
        }));
        return { at: all[0], variants: versions.filter((v) => !v.geo).concat(versions.filter((v) => v.geo)) };
      }),
    };
  }

  async loadGuides(mine) {
    const lists = new Map(), urls = [], wanted = new Set(), from = [];
    for (const list of this.lists) {
      const data = !list.off && this.data.get(list.id);
      if (!data) continue;
      from.push([list.id, data.at]);
      const named = list.guide ? [list.guide] : bestGuides(data.guides, groupsOf(data.entries, list.view).filter((g) => g.shown).map((g) => g.entries));
      for (const g of named) if (!urls.includes(g)) { urls.push(g); lists.set(g, list.id); }
      // Anche dei gruppi nascosti: mostrarli non deve far riscaricare tutto.
      for (const e of data.entries) if (e.tvgId) wanted.add(e.tvgId.toLowerCase());
    }
    this.guideSources = urls.length;
    const guides = JSON.stringify([urls, from]);
    if (!wanted.size || guides === this.guidesRead) return;
    const all = new Map();
    for (const url of urls) {
      const reader = new GuideReader(wanted, Date.now());
      try { await read(url, { via: await this.vpn.via(['s:' + lists.get(url)]) }, (c) => { if (mine !== this.generation) throw new Error('superata'); reader.write(c); }); } catch (e) { /* tiene ciò che ha letto */ }
      if (mine !== this.generation) return;
      // La prima guida che ha un canale vince, come nell'app.
      for (const [id, list] of reader.end()) if (!all.has(id)) all.set(id, list);
      this.programmes = new Map(all);
    }
    this.guidesRead = guides;
  }

  // ---------------------------------------------------- modifiche da fuori

  /** Ciò che vede il telefono: mai indirizzi completi, utenti o password. */
  state() {
    return {
      device: 'TV LG',
      guide: true,
      settings: true,
      history: true,
      export: true,
      loading: !!this.loading,
      orders: this.lcn.options(),
      unnumbered: this.lcn.none(),
      vpn: this.vpn.available ? this.vpn.about() : null,
      lists: this.lists.map((l) => {
        const d = this.data.get(l.id);
        return {
          id: l.id, name: l.name, type: l.type, where: hostOf(l), enabled: !l.off,
          count: d && (d.entries.length || !d.error) ? d.entries.length : null, error: d ? d.error : null, sort: sortOf(l), ...this.ruleOf('s:' + l.id),
        };
      }),
    };
  }

  find(data) {
    const i = this.lists.findIndex((l) => l.id === data.id);
    if (i < 0) throw new UserError('Questa lista non c\'è più');
    return i;
  }

  async add(data) {
    const list = cleanList(Object.assign({}, data, { id: null, view: null, changed: Date.now() }));
    const read = await this.check(list);
    this.keep(list, read);
    await this.save(this.lists.concat(list));
  }

  async edit(data) {
    const old = this.lists[this.find(data)];
    const given = (k) => typeof data[k] === 'string' && data[k].trim() !== '';
    // Un server nuovo non deve ricevere la password di quello vecchio.
    if (old.type === 'xtream' && given('server') && !(given('username') && given('password'))) throw new UserError('Se cambi il server scrivi anche utente e password');
    const next = Object.assign({}, old);
    for (const k of ['name', 'guide'].concat(old.type === 'xtream' ? ['server', 'username', 'password'] : ['url'])) if (given(k)) next[k] = data[k];
    if (typeof data.enabled === 'boolean') next.off = !data.enabled;
    const login = {};
    for (const k of ['username', 'password', 'token']) if (old.type !== 'xtream' && given(k)) login[k] = data[k].trim();
    if (Object.keys(login).length) next.url = withLogin(next.url, login);
    if (Number.isInteger(data.every)) next.every = data.every;
    if (typeof data.agent === 'string') next.agent = data.agent;
    if (typeof data.fresh === 'boolean') {
      next.view = Object.assign({}, old.view);
      if (data.fresh) {
        // Quelli arrivati nel frattempo restano com'erano: nascosti.
        const read = next.view.known && this.data.get(old.id);
        if (read) next.view.hidden = groupsOf(read.entries, old.view).filter((g) => !g.shown).map((g) => g.name);
        delete next.view.known;
      } else if (!next.view.known) next.view.known = groupsOf((await this.read(data)).entries, null).map((g) => g.name);
    }
    const list = cleanList(next), read = linkOf(list) !== linkOf(old) ? await this.check(list) : null;
    // Durante il controllo l'elenco può essere cambiato sulla TV.
    this.find(data);
    if (read) this.keep(list, read);
    await this.replace(data, list);
  }

  // ------------------------------------------- sincronia con un'altra app

  /** Le liste complete, password comprese: solo per le app collegate. */
  async pull(data) {
    const lists = records(this.lists, (id) => { const d = this.data.get(id); return d && d.entries; });
    const stamp = crypto.createHash('sha1').update(JSON.stringify(lists)).digest('hex');
    return data.known === stamp ? { same: true } : { stamp, lists };
  }

  /** Crea la lista `data.list`, o ne cambia i campi indicati. */
  async put(data) {
    const given = data.list || {}, i = this.lists.findIndex((l) => l.id === given.id), all = this.lists.slice();
    const list = Object.assign(cleanList(patched(all[i], given)), { changed: Date.now() });
    if (i < 0) all.push(list); else all[i] = list;
    await this.save(all);
    this.refresh();
  }

  async order(data) {
    const ids = Array.isArray(data.ids) ? data.ids : [], at = (l) => { const i = ids.indexOf(l.id); return i < 0 ? ids.length : i; };
    await this.save(this.lists.slice().sort((a, b) => at(a) - at(b)));
  }

  /** Mette `list` al posto di quella con lo stesso identificativo. */
  async replace(data, list) {
    const i = this.find(data), all = this.lists.slice();
    all[i] = Object.assign({}, list, { changed: Date.now() });
    await this.save(all);
  }

  async move(data) {
    const ids = this.lists.map((l) => l.id), i = this.find(data);
    ids.splice(i, 1);
    ids.splice(data.to < 0 ? ids.length : Number(data.to) || 0, 0, data.id);
    await this.save(ids.map((id) => this.lists.find((l) => l.id === id)));
  }

  async remove(data) {
    const i = this.find(data);
    await this.save(this.lists.filter((l, n) => n !== i));
  }

  async check(list) {
    const data = await loadList(list, await this.vpn.via(['s:' + list.id]));
    if (!data.entries.length) throw new UserError('Nella lista non c\'è nessun canale che la TV possa aprire');
    return data;
  }

  // Gruppi e canali. Le chiavi sono i nomi dei gruppi, com'è nella lista, e
  // gli identificativi dei canali.

  /** La lista di `data` e i suoi canali già letti. */
  async read(data) {
    const list = this.lists[this.find(data)];
    if (list.off) throw new UserError('Accendi la playlist per vederne i gruppi');
    if (!this.data.has(list.id)) this.refresh();
    for (let i = 0; i < 300 && !this.data.has(list.id) && this.loading; i++) await new Promise((done) => setTimeout(done, 100));
    const read = this.data.get(list.id);
    if (!read) throw new UserError('La lista si sta ancora caricando: riprova tra poco');
    return { list, entries: read.entries, view: list.view || {} };
  }

  async groups(data) {
    const { entries, view } = await this.read(data);
    const all = groupsOf(entries, view);
    const found = matching(all, data.q, (g) => g.name || NO_GROUP);
    return { total: found.length, of: all.length, shown: all.filter((g) => g.shown).length, items: slice(found, data.from).map((g) => ({ key: g.name, name: g.name || NO_GROUP, count: g.entries.length, shown: g.shown, ...this.ruleOf('g:' + data.id + '/' + g.name) })) };
  }

  async channels(data) {
    const { entries, view } = await this.read(data);
    const group = this.group(entries, view, data);
    const table = this.lcn.table(view.sort), number = numbering(view, table), hidden = hides(view), all = channelsOf(group, view, table);
    const found = matching(all, data.q, (e) => e.name);
    return { name: group.name || NO_GROUP, total: found.length, of: all.length, items: slice(found, data.from).map((e) => ({ key: e.id, name: clean(e.name), geo: geoBlocked(e.name) || undefined, shown: !hidden(e), number: number(e).number, nolcn: (table && !number(e).lcn) || undefined, variants: e.variants ? e.variants.length : undefined, ...this.ruleOf('c:' + e.id) })) };
  }

  /**
   * La lista come si vede qui, per farne un file: solo ciò che è visibile, nell'ordine
   * scelto. Senza `credentials` gli indirizzi perdono utenti e password, e `secrets`
   * dice quanti canali ne avevano. Come `_export` di list_manager.dart, ma i canali che
   * la TV non sa aprire e gli attributi che non conosce non ci sono: non li ha tenuti.
   */
  async export(data) {
    const { list, entries, view } = await this.read(data), table = this.lcn.table(view.sort), number = numbering(view, table), hidden = hides(view);
    const line = (v) => String(v).replace(/[\r\n]+/g, ' ').trim(), out = [];
    let count = 0, secrets = 0;
    for (const g of groupsOf(entries, view)) {
      if (!g.shown) continue;
      for (const c of channelsOf(g, view, table)) {
        if (hidden(c)) continue;
        for (const e of c.variants || [c]) {
          const headers = e.headers || {}, extra = Object.keys(headers).filter((k) => !/^(user-agent|referer)$/i.test(k));
          const all = { 'tvg-id': e.tvgId, 'tvg-logo': e.logo && stripCredentials(e.logo, false), 'tvg-chno': number(c).number, 'tvg-shift': e.shift, 'tvg-country': e.country, 'group-title': g.name };
          const url = e.url + (extra.length ? '|' + extra.map((k) => encodeURIComponent(k) + '=' + encodeURIComponent(headers[k])).join('&') : ''), clean = stripCredentials(url);
          count++;
          if (clean !== url || (e.logo && all['tvg-logo'] !== e.logo)) secrets++;
          if (data.credentials) all['tvg-logo'] = e.logo;
          out.push('#EXTINF:-1' + Object.keys(all).filter((k) => all[k]).map((k) => ' ' + k + '="' + line(all[k]).replace(/"/g, '\'') + '"').join('') + ',' + line(e.name));
          for (const k of Object.keys(headers)) if (!extra.includes(k)) out.push('#EXTVLCOPT:http-' + (/^referer$/i.test(k) ? 'referrer' : 'user-agent') + '=' + line(headers[k]));
          out.push(data.credentials ? url : clean);
        }
      }
    }
    if (!count) throw new UserError('Non c\'è nessun canale visibile da esportare');
    const guides = (this.data.get(list.id) || {}).guides || [], open = guides.map((g) => stripCredentials(g));
    if (!secrets && open.some((g, i) => g !== guides[i])) secrets = 1;
    const tvg = (data.credentials ? guides : open).join(',');
    return { name: list.name, count, secrets, full: data.full !== false, text: '#EXTM3U' + (tvg ? ' url-tvg="' + tvg + '"' : '') + '\n' + out.join('\n') + '\n' };
  }

  group(entries, view, data) {
    const group = groupsOf(entries, view).find((g) => g.name === data.group);
    if (!group) throw new UserError('Questo gruppo non c\'è più');
    return group;
  }

  /** Mostra o nasconde il gruppo `key`, tutti quelli trovati con `q`, o un canale di `group`. */
  async show(data) {
    const { entries, view } = await this.read(data);
    if (typeof data.group === 'string') {
      const ids = idsOf(this.channel(entries, view, data)), off = (view.off || []).filter((id) => !ids.includes(id));
      await this.look(data, { off: data.shown ? off : off.concat(ids) });
      return;
    }
    const known = view.known && new Set(view.known);
    const all = groupsOf(entries, view), hidden = new Set(view.hidden);
    for (const g of typeof data.key === 'string' ? all.filter((x) => x.name === data.key) : matching(all, data.q, (x) => x.name || NO_GROUP)) {
      for (const name of [g.name, ...g.own]) {
        if (known) known.add(name);
        if (data.shown) hidden.delete(name); else hidden.add(name);
      }
    }
    await this.look(data, Object.assign({ hidden: [...hidden] }, known ? { known: [...known] } : {}));
  }

  channel(entries, view, data) {
    const e = this.group(entries, view, data).entries.find((x) => x.id === data.key);
    if (!e) throw new UserError('Questo canale non c\'è più');
    return e;
  }

  /** Dà un numero a un canale, o (`number: null`) gli rende quello della lista. */
  async number(data) {
    const { entries, view } = await this.read(data), ids = idsOf(this.channel(entries, view, data)), n = data.number, numbers = {};
    if (n !== null && !(Number.isInteger(n) && n > 0 && n < 100000)) throw new UserError('Il numero va da 1 a 99999');
    for (const id of Object.keys(view.numbers || {})) if (!ids.includes(id) && view.numbers[id] !== n) numbers[id] = view.numbers[id];
    if (n) numbers[ids[0]] = n;
    await this.look(data, { numbers });
  }

  /** Le altre impostazioni di una lista: mai indirizzi completi o password. */
  settings(data) {
    const l = this.lists[this.find(data)], d = this.data.get(l.id), at = d && !d.error ? d.at : null;
    const host = (url) => { try { return new URL(url).host; } catch (e) { return url; } };
    return Promise.resolve({
      every: l.every === undefined ? EVERY : l.every, agent: l.agent || '', login: l.type !== 'xtream', updated: at, checked: at, fresh: !(l.view && l.view.known), rules: l.rules || [],
      guides: l.guide ? [{ name: host(l.guide), mine: true }] : !d || !d.guides.length ? [] : [{ name: d.guides.length === 1 ? 'Dalla lista: ' + host(d.guides[0]) : 'La lista ne indica ' + d.guides.length + (d.guides.length > MAX_GUIDES ? ': uso le ' + MAX_GUIDES + ' dei Paesi che si vedono di più' : ''), mine: false }],
    });
  }

  /** Le regole della lista, tutte insieme. */
  async rules(data) {
    const list = this.lists[this.find(data)];
    await this.replace(data, cleanList(Object.assign({}, list, { rules: cleanRules(data.rules, true) })));
  }

  /** La guida scelta al posto di quelle indicate dalla lista, o di nuovo quelle. */
  async guides(data) {
    const list = Object.assign({}, this.lists[this.find(data)]);
    if (data.remove) delete list.guide; else list.guide = String(data.url || '').trim() || '-';
    await this.replace(data, cleanList(list));
  }

  /** Porta un gruppo, o un canale di `group`, al posto `to` (-1 = in fondo). */
  async place(data) {
    const { entries, view } = await this.read(data);
    const to = Number.isInteger(data.to) ? data.to : 0;
    if (typeof data.group !== 'string') {
      const keys = groupsOf(entries, null).map((g) => g.name);
      await this.look(data, { groups: data.reset ? [] : shortest(keys, placed(keys, view.groups, data.key, to)) });
      return;
    }
    const slot = '$' + data.group, channels = Object.assign({}, view.channels);
    const keys = baseOrder(this.group(entries, view, data).entries, this.lcn.table(view.sort)).map((e) => e.id);
    channels[slot] = data.reset ? [] : shortest(keys, placed(keys, channels[slot], data.key, to));
    await this.look(data, { channels });
  }

  /** Ordine di partenza dei canali: `list` o un LCN, come `lcn:it/lazio`. Toglie quello a mano. */
  async sort(data) {
    if (isLcn(data.sort)) await this.lcn.update();
    await this.look(data, { sort: data.sort, channels: {} });
  }

  async look(data, change) {
    const list = this.lists[this.find(data)];
    await this.replace(data, cleanList(Object.assign({}, list, { view: Object.assign({}, list.view, change) })));
  }

  /** `label`: come si chiama in cronologia, se non basta che cosa cambia. */
  async save(lists, label) {
    const before = this.lists, past = this.past.items;
    this.lists = lists;
    // Un guasto della cronologia non deve impedire la modifica.
    try { this.past.saved(before, lists, this.author, label); } catch (e) { this.past.items = past; }
    try { await this.changed(); } catch (e) {
      // Nessuno l'ha salvata: si torna a prima, così TV e telefono concordano.
      if (this.lists === lists) { this.lists = before; this.past.items = past; this.rev++; this.wake(); }
      throw e;
    }
    this.refresh();
  }

  // ----------------------------------------------- cronologia (history.js)

  /** Di che cosa si chiede: una lista o, senza `id`, l'ordine di tutte. */
  pastOf(data) { return typeof data.id === 'string' ? this.lists[this.find(data)].id : ORDER; }

  async history(data) { return this.past.list(this.pastOf(data)); }

  async compare(data) {
    const of = this.pastOf(data);
    return this.past.compare(of, data.version, of === ORDER ? this.lists.map((l) => [l.id, l.name]) : look(this.lists[this.find(data)]));
  }

  /** Rimette una versione, come una modifica qualunque: anche questa si annulla e si sincronizza. */
  async restore(data) {
    const of = this.pastOf(data), then = this.past.content(of, data.version);
    if (of === ORDER) {
      const ids = then.data.map((x) => x[0]), at = (l) => { const i = ids.indexOf(l.id); return i < 0 ? ids.length : i; };
      await this.save(this.lists.map((l, i) => [at(l), i, l]).sort((a, b) => a[0] - b[0] || a[1] - b[1]).map((x) => x[2]), then.label);
      return;
    }
    const all = this.lists.slice();
    all[this.find(data)] = Object.assign(cleanList(Object.assign({}, then.data, { id: of })), { changed: Date.now() });
    await this.save(all, then.label);
  }

  /** Dà un nome a una versione, che così resta; vuoto lo toglie. */
  async keepVersion(data) {
    const past = this.past.items;
    this.past.name(this.pastOf(data), data.version, data.name);
    try { await this.changed(); } catch (e) { this.past.items = past; throw e; }
  }

  // ------------------------------------------------------------------ VPN

  /** Scelta fatta per un bersaglio (`{}` = segue ciò che lo contiene). */
  ruleOf(target) {
    const r = this.vpn.rule(target);
    return r ? { vpn: r.vpn } : {};
  }

  /** Bersagli di un canale: la versione, il canale, il gruppo, la lista. */
  wayOf(e) {
    const head = this.byId.get(this.heads.get(e.id)) || e;
    return ['c:' + head.id].concat(e === head ? [] : 'c:' + e.id, 'g:' + e.list + '/' + e.group, 's:' + e.list);
  }

  async saveVpn(data) {
    const before = this.vpn.data;
    this.vpn.set(data);
    try { await this.changed(); } catch (e) {
      if (this.vpn.data === data) { this.vpn.set(before); this.rev++; this.wake(); }
      throw e;
    }
    this.compose();
  }

  /** Modifiche da fuori: `do` dice quale. */
  async changeVpn(data) {
    const v = this.vpn, id = data.vpn, words = (k) => (typeof data[k] === 'string' ? data[k].slice(0, 200) : '');
    switch (data.do) {
      case 'add': await this.saveVpn(await v.added(data)); return;
      case 'remove': await this.saveVpn(v.removed(id)); return;
      case 'login': await this.saveVpn(v.edited(id, { username: words('username').trim(), password: words('password') })); return;
      case 'set': {
        const change = {};
        if (typeof data.block === 'boolean') change.block = data.block;
        if (typeof data.country === 'string') change.country = code(data.country);
        await this.saveVpn(v.edited(id, change));
        return;
      }
      case 'general': {
        const next = {};
        for (const k of ['on', 'auto']) if (typeof data[k] === 'boolean') next[k] = data[k];
        if ('everything' in data) next.everything = data.everything;
        await this.saveVpn(cleanVpn(Object.assign({}, v.data, next)));
        return;
      }
      case 'test': await v.through(id, () => {}); return;
      case 'drop': await this.saveVpn(v.ruled(String(data.target), '', undefined)); return;
      case 'rule': {
        const list = this.lists[this.find(data)];
        let target = 's:' + list.id, label = list.name;
        if (data.of === 'group') { target = 'g:' + list.id + '/' + data.key; label = data.key || NO_GROUP; } else if (data.of === 'channel') {
          const { entries, view } = await this.read(data), e = this.group(entries, view, data).entries.find((x) => x.id === data.key);
          if (!e) throw new UserError('Questo canale non c\'è più');
          target = 'c:' + e.id;
          label = clean(e.name);
        }
        await this.saveVpn(v.ruled(target, label, data.inherit ? undefined : data.vpn || null));
        return;
      }
      default: throw new UserError('Dati non validi');
    }
  }

  /** Come `/tv/vpn` del server: la scelta per un canale, dal telecomando. */
  async channelVpn(e, of, change) {
    const route = this.wayOf(e), list = this.lists.find((l) => l.id === e.list);
    const levels = { channel: [0, clean(e.name)], group: [route.length - 2, e.group || NO_GROUP], playlist: [route.length - 1, list ? list.name : ''] };
    if (!Object.prototype.hasOwnProperty.call(levels, of)) throw new UserError('Dati non validi');
    const [at, label] = levels[of], v = this.vpn, target = route[at];
    if (change) await this.saveVpn(v.ruled(target, label, change.inherit ? undefined : change.vpn || null));
    const idOf = (r) => { const p = v.chosen(r); return p ? p.id : null; };
    return {
      enabled: v.data.on, editable: true, levels: Object.keys(levels), label, own: !!v.rule(target), vpn: idOf(route.slice(at)), inherited: idOf(route.slice(at + 1)),
      profiles: v.data.profiles.map((p) => ({ id: p.id, name: p.name, state: v.stateOf(p.id).state })),
    };
  }

  /**
   * Un canale non parte: se sembra bloccato per Paese prova le VPN di quel
   * Paese, e ricorda quella che va. Stesse regole di CountryRescue in
   * backend_core. Dà che cosa dire a chi guarda, o `null`.
   */
  async rescue(e) {
    const v = this.vpn, route = this.wayOf(e);
    if (!v.data.on || !v.data.auto || !v.data.profiles.length || v.decided(route)) return null;
    const vpns = v.data.profiles.map((p) => p.id + p.country).join(), before = this.sought.get(route[0]);
    if (before && before.vpns === vpns && Date.now() - before.at < AGAIN) return before.text;
    const kept = { vpns, at: Date.now(), text: null };
    this.sought.set(route[0], kept);
    kept.text = await this.seek(e, route).catch(() => null);
    return kept.text;
  }

  async seek(e, route) {
    const v = this.vpn, look = async (via) => probe(e, via);
    let status = 0;
    try { await look(null); return null; } catch (error) { status = error.status || 0; }
    // Chi è già segnato così nella lista può anche tacere, invece di rifiutare.
    const marked = geoBlocked(e.name);
    if (status !== 451 && status !== 403 && !marked) return null;
    const what = marked ? 'La lista lo segna come bloccato per Paese' : status === 451 ? 'La sorgente dice che da questo Paese non si vede' : 'La sorgente rifiuta il collegamento: può essere un blocco per Paese o un link scaduto';
    const countries = countriesOf(e), right = v.data.profiles.filter((p) => countries.includes(p.country)).slice(0, MOST);
    if (!countries.length) return what + '.';
    if (!right.length) return what + '. Il canale sembra di: ' + countries.map(countryName).join(', ') + '. Non hai una VPN di lì.';
    let trouble = null;
    for (const p of right) {
      try {
        const works = await v.through(p.id, (via) => look(via).then(() => true, () => false));
        if (!works || v.decided(route)) continue;
        await this.saveVpn(v.ruled(route[0], clean((this.byId.get(route[0].slice(2)) || e).name), p.id, route));
        return 'Era bloccato per Paese: adesso passa dalla VPN «' + p.name + '», e me lo ricordo.';
      } catch (error) { trouble = error.message; }
    }
    return what + (trouble ? '. La VPN non si è collegata: ' + trouble : '. Non va nemmeno dalla VPN del Paese del canale.');
  }

  wake() {
    for (const w of [...this.waiting]) w();
  }

  /** Aspetta `ready`, controllato a ogni novità; falso se scade il tempo. */
  until(ready, ms) {
    return new Promise((done) => {
      if (ready()) { done(true); return; }
      const end = (ok) => { clearTimeout(timer); this.waiting.delete(look); done(ok); };
      const look = () => { if (ready()) end(true); else if (!this.http || !this.http.listening) end(false); };
      const timer = setTimeout(() => end(false), ms);
      this.waiting.add(look);
    });
  }

  /** Avvisa la pagina della TV e aspetta che abbia salvato. */
  async changed() {
    const mine = ++this.rev;
    this.wake();
    if (!await this.until(() => this.savedRev >= mine, SAVE_TIMEOUT)) throw new UserError('La TV non ha salvato la modifica: porta Palinsestra in primo piano e riprova');
  }

  remoteState() {
    return { rev: this.rev, lists: this.lists, history: this.past.items, devices: this.remote.devices, vpn: this.vpn.data, urls: this.remote.urls(), code: this.remote.code };
  }

  // ------------------------------------------------------------- richieste

  async handle(req, res) {
    // La pagina dell'app è un file sulla TV: per lei questo è un altro sito.
    // Ciò che protegge è il token, non l'origine.
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Headers', 'authorization, content-type, range');
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE');
    if (req.method === 'OPTIONS') { res.statusCode = 204; res.end(); return; }
    try {
      const u = new URL(req.url, 'http://tv');
      const given = (req.headers.authorization || '').replace(/^bearer /i, '') || u.searchParams.get('token') || '';
      if (!sameText(given, this.token)) { reply(res, 401, { message: 'Token non valido' }); return; }
      await this.route(req, res, u);
    } catch (e) {
      if (res.headersSent) res.destroy();
      else reply(res, e instanceof UserError ? 502 : 500, { message: e instanceof UserError ? e.message : 'Errore interno' });
    }
  }

  async route(req, res, u) {
    const id = u.searchParams.get('id');
    const entry = () => { const e = this.byId.get(id); if (!e) throw new UserError('Canale non trovato'); return e; };
    if (u.pathname.startsWith('/manage/')) { await this.manage(req, res, u.pathname.slice(8)); return; }
    switch (req.method + ' ' + u.pathname) {
      case 'POST /lists': {
        // Una pagina rimasta indietro non cancella ciò che è arrivato da
        // fuori: lo riceverà da `GET /remote`.
        const data = await body(req, 8000000);
        if (data.rev === this.rev) {
          this.lists = data.lists.map(cleanList);
          this.remote.devices = cleanDevices(data.devices);
          this.vpn.set(cleanVpn(data.vpn));
          this.past.set(data.history);
          this.remote.update().catch(() => {});
        }
        if (data.load) this.refresh();
        reply(res, 200, {});
        return;
      }
      case 'POST /check': {
        const list = cleanList(await body(req));
        reply(res, 200, { count: (await this.check(list)).entries.length, list });
        return;
      }
      case 'POST /pair': await this.remote.startPairing(); reply(res, 200, this.remoteState()); return;
      case 'DELETE /pair': this.remote.stopPairing(); reply(res, 200, {}); return;
      case 'GET /remote': {
        await this.remote.update().catch(() => {});
        const seen = Number(u.searchParams.get('rev'));
        if (seen === this.rev) { this.savedRev = seen; this.wake(); }
        let gone = false;
        res.on('close', () => { gone = true; this.wake(); });
        await this.until(() => gone || this.rev !== seen, POLL);
        if (!gone) reply(res, 200, this.remoteState());
        return;
      }
      case 'GET /tv/channels':
        if (!this.answer) { reply(res, 503, { message: 'Le liste si stanno caricando' }); return; }
        res.setHeader('Content-Type', 'application/json');
        res.end(this.answer);
        return;
      case 'GET /tv/now': {
        const out = {}, now = Date.now();
        for (const one of (u.searchParams.get('ids') || '').split(',').slice(0, 50)) {
          const e = this.byId.get(one);
          if (e) out[one] = nowNext(this.programmes.get(e.tvgId.toLowerCase()), e.shift, now);
        }
        reply(res, 200, out);
        return;
      }
      case 'GET /tv/guide-state':
        reply(res, 200, { sources: this.guideSources, loading: !!this.loading });
        return;
      case 'GET /tv/guide': {
        const out = {}, from = Date.parse(u.searchParams.get('from')), to = Date.parse(u.searchParams.get('to'));
        for (const one of (u.searchParams.get('ids') || '').split(',').slice(0, 50)) {
          const e = this.byId.get(one);
          if (e) out[one] = between(this.programmes.get(e.tvgId.toLowerCase()), e.shift, from, to);
        }
        reply(res, 200, out);
        return;
      }
      case 'GET /tv/source': {
        // Appena riavviato, le liste arrivano tra poco.
        for (let i = 0; i < 150 && !this.answer && this.loading; i++) await new Promise((done) => setTimeout(done, 100));
        const e = entry();
        if (e.official) { reply(res, 200, { official: e.official }); return; }
        // La pagina dice quante volte non è partito: può essere bloccato qui.
        let note = u.searchParams.get('failed') ? await this.rescue(e) : null;
        if (!e.kind) {
          const look = async () => { e.kind = await probe(e, await this.vpn.via(this.wayOf(e))); };
          try { await look(); } catch (error) {
            const before = this.vpn.data;
            note = note || await this.rescue(e);
            if (this.vpn.data === before) throw note ? new UserError(note) : error;
            await look();
          }
        }
        const via = await this.vpn.via(this.wayOf(e));
        const relay = 'relay?id=' + id + '&token=' + this.token;
        // Il lettore della TV non sa mandare intestazioni proprie: allora passa da qui.
        reply(res, 200, { note, vpn: via ? via.id : null, kind: e.kind, url: e.headers || (this.vpn.data.on && this.vpn.chosen(this.wayOf(e))) ? 'http://127.0.0.1:' + this.http.address().port + '/' + relay : e.url, relay });
        return;
      }
      case 'GET /tv/link': {
        // Le liste sono di chi usa la TV: si vedono i link del fornitore.
        // `final` è l'indirizzo dopo i rinvii: noto se il canale è passato da
        // qui, o chiedendolo con `follow` (apre il collegamento e lo chiude).
        const head = u.searchParams.get('channel'), one = this.byId.get(head);
        if (!one) throw new UserError('Canale non trovato');
        const asked = this.byId.get(u.searchParams.get('follow'));
        if (asked) {
          const up = await open(asked.url, { headers: asked.headers || {}, via: await this.vpn.via(this.wayOf(asked)) });
          asked.finalUrl = up.finalUrl;
          up.destroy();
        }
        const all = [...this.heads].filter(([, of]) => of === head).map(([v]) => this.byId.get(v)).filter(Boolean);
        reply(res, 200, {
          provider: true,
          versions: (all.length ? all : [one]).map((e) => {
            const final = e.finalUrl && e.finalUrl !== new URL(e.url).href ? e.finalUrl : undefined;
            return { id: e.id, name: clean(e.name), followed: !!e.finalUrl, url: e.url, hidden: coverLink(e.url), final, finalHidden: final && coverLink(final) };
          }),
        });
        return;
      }
      case 'GET /tv/vpn': reply(res, 200, await this.channelVpn(this.byId.get(u.searchParams.get('channel')) || entry(), u.searchParams.get('of') || 'channel')); return;
      case 'PUT /tv/vpn': reply(res, 200, await this.channelVpn(this.byId.get(u.searchParams.get('channel')) || entry(), u.searchParams.get('of') || 'channel', await body(req))); return;
      case 'GET /relay': await this.relay(req, res, entry(), id, u.searchParams.get('u')); return;
      default: reply(res, 404, { message: 'Non trovato' });
    }
  }

  /**
   * «Gestisci» sulla TV: le stesse operazioni della pagina per il telefono, più
   * ciò che si fa solo da qui (dispositivi, VPN da un indirizzo).
   */
  async manage(req, res, action) {
    if (req.method === 'POST' && LOOKS.includes(action)) { reply(res, 200, await this[action](await body(req))); return; }
    if (req.method === 'POST') {
      const data = await body(req);
      if (action === 'unpair') await this.remote.setDevices(this.remote.devices.filter((d) => data.id && !d.hash.startsWith(data.id)));
      else if (CHANGES.includes(action)) {
        if (action === 'vpn' && data.do === 'add' && data.url) data.config = await this.vpnFile(String(data.url));
        await this.remote.run(action, data);
      } else { reply(res, 404, { message: 'Non trovato' }); return; }
    } else if (action !== 'state') { reply(res, 404, { message: 'Non trovato' }); return; }
    reply(res, 200, Object.assign(this.state(), { devices: this.remote.devices.map((d) => ({ id: d.hash.slice(0, 16), name: d.name, app: !!d.app })) }));
  }

  /** Il file di una VPN da un indirizzo web: le app della TV non leggono le chiavette USB. */
  async vpnFile(url) {
    const text = (await readAll(url, { via: await this.vpn.via([]), max: 200000 })).toString('utf8');
    if (/^\s*</.test(text)) throw new UserError('A questo indirizzo c\'è una pagina, non il file della VPN');
    return text;
  }

  /** `GET /logo?id=…`: solo i loghi dei canali in elenco. */
  async logo(req, res) {
    const u = new URL(req.url, 'http://tv');
    let gone = false;
    res.on('close', () => { gone = true; });
    try {
      if (!sameText(u.searchParams.get('token') || '', this.token)) { reply(res, 401, { message: 'Token non valido' }); return; }
      const e = u.pathname === '/logo' && this.byId.get(u.searchParams.get('id'));
      if (!e || !e.logo) { reply(res, 404, { message: 'Non trovato' }); return; }
      const { type, bytes } = await this.logos.get(e.logo, () => this.vpn.via(this.wayOf(e)), () => !gone);
      res.setHeader('Content-Type', type);
      // La pagina ne misura i colori (vedi isDark in tv/ui/tv.js).
      res.setHeader('Access-Control-Allow-Origin', '*');
      res.setHeader('Cache-Control', 'private, max-age=86400');
      // Un SVG può contenere script: aperto da solo non deve poterli eseguire.
      res.setHeader('Content-Security-Policy', 'default-src \'none\'; style-src \'unsafe-inline\'; sandbox');
      res.setHeader('X-Content-Type-Options', 'nosniff');
      res.end(bytes);
    } catch (e) { if (!gone) reply(res, 502, { message: 'Logo non disponibile' }); }
  }

  /** Inoltra un flusso con le sue intestazioni; le playlist HLS si riscrivono. */
  async relay(req, res, entry, id, part) {
    const headers = Object.assign({}, entry.headers);
    if (req.headers.range && (part || entry.kind === 'file')) headers.Range = req.headers.range;
    const up = await open(part || entry.url, { headers, via: await this.vpn.via(this.wayOf(entry)) });
    if (!part) entry.finalUrl = up.finalUrl;
    res.on('close', () => up.destroy());
    const type = up.headers['content-type'] || (entry.kind === 'ts' ? 'video/mp2t' : 'application/octet-stream');
    const first = await firstChunk(up);
    if (/mpegurl/i.test(type) || first.toString('latin1', 0, 12).replace(/^\xef\xbb\xbf/, '').startsWith('#EXTM3U')) {
      const parts = [];
      let size = 0;
      await new Promise((done, failed) => {
        up.on('data', (c) => { size += c.length; if (size > 8 * 1024 * 1024) { up.destroy(); failed(new UserError('Playlist troppo grande')); } else parts.push(c); });
        up.on('end', done);
        up.on('error', failed);
        up.on('aborted', () => failed(new UserError('Flusso interrotto')));
        up.resume();
      });
      const link = (uri) => {
        let full;
        try { full = new URL(uri, up.finalUrl); } catch (e) { return uri; }
        return /^https?:$/.test(full.protocol) ? 'relay?id=' + id + '&token=' + this.token + '&u=' + encodeURIComponent(full.href) : uri;
      };
      const text = Buffer.concat(parts).toString('utf8').split(/\r?\n/).map((l) => {
        const t = l.trim();
        if (!t) return l;
        return t[0] === '#' ? l.replace(/URI="([^"]+)"/g, (all, uri) => 'URI="' + link(uri) + '"') : link(t);
      }).join('\n');
      res.setHeader('Content-Type', 'application/vnd.apple.mpegurl');
      res.setHeader('Cache-Control', 'no-store');
      res.end(text);
      return;
    }
    res.statusCode = up.statusCode;
    res.setHeader('Content-Type', type);
    for (const h of ['content-length', 'content-range', 'accept-ranges']) if (up.headers[h]) res.setHeader(h, up.headers[h]);
    up.on('error', () => res.destroy());
    up.on('aborted', () => res.destroy());
    up.pipe(res);
  }
}

/** Primo pezzo di una risposta, rimesso al suo posto: chi legge dopo lo ritrova. */
function firstChunk(up) {
  return new Promise((done, failed) => {
    const stop = (text) => { clearTimeout(timer); up.destroy(); failed(new UserError(text)); };
    const timer = setTimeout(() => stop('Il canale non manda niente'), 15000);
    const look = () => {
      const c = up.read();
      if (!c) return;
      clearTimeout(timer);
      up.removeListener('readable', look);
      up.removeListener('end', end);
      up.unshift(c);
      done(c);
    };
    const end = () => stop('Il canale non manda niente');
    up.on('readable', look);
    up.once('end', end);
    up.once('error', () => stop('Canale non raggiungibile'));
  });
}

/** Formato di un canale che l'indirizzo non dice: si guarda come comincia. */
async function probe(entry, via) {
  const up = await open(entry.url, { headers: entry.headers || {}, via });
  entry.finalUrl = up.finalUrl;
  const type = (up.headers['content-type'] || '').toLowerCase();
  const first = await firstChunk(up);
  up.destroy();
  if (type.includes('mpegurl') || first.toString('latin1', 0, 12).includes('#EXTM3U')) return 'hls';
  if (type.includes('html') || type.includes('dash+xml')) throw new UserError('Il sito non manda un canale che la TV possa aprire');
  if (up.headers['content-length']) return 'file';
  return first[0] === 0x47 || type.includes('mp2t') ? 'ts' : 'other';
}

module.exports = { LocalServer, bestGuides, loadList, cleanList };
