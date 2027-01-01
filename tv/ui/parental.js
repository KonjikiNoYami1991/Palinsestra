// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Parental control: the PIN pad, usable with the digits or with the arrows alone, and what is
// blocked. The server (or the app's internal service) decides what opens: here it is only asked
// for. The PIN is never kept, and a page opened again is locked again.
'use strict';
{
  const NAME = T('Parental control', 'Controllo parentale'), LENGTH = 'palinsestra-tv-unlock';
  const LENGTHS = [[30, T('30 minutes', '30 minuti')], [60, T('1 hour', '1 ora')], [120, T('2 hours', '2 ore')], [240, T('4 hours', '4 ore')], [720, T('12 hours', '12 ore')]];
  let state = null;        // { locked, until, manage }; null = off, or it does not apply to this TV
  let own = null;          // the TV's own token, while a temporary one is in use
  let timer;

  async function send(method, path, body) {
    if (host) return host.ask(method, path, body);
    const control = store.get(CONTROL), ask = (t) => fetch(path, { method, headers: { Authorization: 'Bearer ' + t }, body: body && JSON.stringify(body) });
    let r = await ask(own ? token : control || token);
    if (r.status === 401 && !own && control) r = await ask(token);
    const data = await r.json().catch(() => ({}));
    if (!r.ok) throw Object.assign(new Error(data.message || T('The server answers with an error (', 'Il server risponde con un errore (') + r.status + ').'), { status: r.status, locked: r.status === 423 });
    return data;
  }

  // ---------------------------------------------------------------- PIN pad

  const PAD = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '←', '0', 'OK'], TIME = 12, CLOSE = 13;
  let pad = null;
  const box = element('section', '');
  box.id = 'pin';
  box.hidden = true;
  box.setAttribute('role', 'dialog');
  box.setAttribute('aria-modal', 'true');
  box.setAttribute('aria-labelledby', 'pin-title');
  const title = element('h2', ''), text = element('p', ''), dots = element('p', 'dots'), error = element('p', 'error'), grid = element('div', 'grid'), below = element('div', 'below');
  title.id = 'pin-title';
  error.setAttribute('role', 'alert');
  dots.setAttribute('aria-live', 'polite');
  box.append(title, text, dots, error, grid, below);
  document.body.append(box);
  const buttons = PAD.concat('', '').map((name, i) => {
    const b = element('button', '', name);
    b.type = 'button';
    b.tabIndex = -1;
    b.addEventListener('click', () => { if (pad) { pad.at = i; press(i); } });
    (i < TIME ? grid : below).append(b);
    return b;
  });
  buttons[9].setAttribute('aria-label', T('Delete the last digit', 'Cancella l\'ultima cifra'));

  /// Asks for a PIN. `done(pin, minutes)` may refuse it by throwing; `then` is called once closed.
  function askPin(p) {
    const minutes = Number(store.get(LENGTH)), known = LENGTHS.findIndex(([m]) => m === minutes);
    pad = Object.assign({ digits: '', at: 4, typed: false, length: known < 0 ? 1 : known, error: '' }, p);
    draw();
  }
  function draw() {
    box.hidden = !pad;
    if (!pad) return;
    title.textContent = pad.title || NAME;
    text.textContent = pad.text || '';
    dots.textContent = pad.busy ? T('One moment…', 'Un momento…') : pad.digits ? '•'.repeat(pad.digits.length) : pad.error ? '' : T('4 to 8 digits', 'Da 4 a 8 cifre');
    dots.classList.toggle('empty', !pad.digits || !!pad.busy);
    error.textContent = pad.error;
    write(buttons[TIME], T('Unlock for ', 'Sblocca per ') + LENGTHS[pad.length][1]);
    buttons[TIME].hidden = !pad.timed;
    write(buttons[CLOSE], T('Cancel', 'Annulla'));
    buttons.forEach((b, i) => b.classList.toggle('selected', i === pad.at));
    buttons[pad.at].focus();
  }
  function add(d) { if (!pad.busy && pad.digits.length < 8) pad.digits += d; pad.error = ''; draw(); }
  function press(i) {
    if (!pad || pad.busy) return;
    if (i === 9) { pad.digits = pad.digits.slice(0, -1); draw(); } else if (i === 11) submit();
    else if (i === TIME) { pad.length = (pad.length + 1) % LENGTHS.length; store.set(LENGTH, String(LENGTHS[pad.length][0])); draw(); }
    else if (i === CLOSE) cancel();
    else add(PAD[i]);
  }
  async function submit() {
    const p = pad;
    if (!/^\d{4,8}$/.test(p.digits)) { p.error = T('The PIN has 4 to 8 digits', 'Il PIN ha da 4 a 8 cifre'); draw(); return; }
    p.busy = true;
    draw();
    try { await p.done(p.digits, LENGTHS[p.length][0]); } catch (e) {
      p.busy = false;
      p.digits = '';
      p.error = e instanceof TypeError ? T('The server does not answer.', 'Il server non risponde.') : e.message;
      if (pad === p) draw();
      return;
    }
    if (pad === p) close();
    if (p.then) p.then();
  }
  function cancel() { const p = pad; close(); if (p.cancelled) p.cancelled(); }
  function close() {
    pad = null;
    draw();
    if (view === 'panel') extra.redraw(); else render();
  }
  function key(name, digit) {
    if (digit >= 0) { pad.typed = true; add(String(digit)); return true; }
    const i = pad.at, time = pad.timed;
    if (name === 'ok') { if (pad.typed) submit(); else press(i); return true; }
    if (name === 'back') { if (!pad.busy) cancel(); return true; }
    pad.typed = false;
    if (name === 'left') pad.at = i === CLOSE && time ? TIME : i < TIME && i % 3 ? i - 1 : i;
    else if (name === 'right') pad.at = i === TIME ? CLOSE : i < TIME && i % 3 < 2 ? i + 1 : i;
    else if (name === 'up') pad.at = i >= TIME ? (i === CLOSE ? 11 : 9) : i > 2 ? i - 3 : i;
    else if (name === 'down') pad.at = i >= TIME ? i : i < 9 ? i + 3 : i === 11 || !time ? CLOSE : TIME;
    draw();
    return true;
  }

  // --------------------------------------------------------- lock and unlock

  const locked = () => !!state && state.locked;

  function opened(r) {
    if (!host && r.token) { own = own || { token }; token = r.token; }
    state = Object.assign({ manage: true }, state, { locked: false, until: r.until });
    clearTimeout(timer);
    timer = setTimeout(expired, Math.max(0, Date.parse(r.until) - Date.now()));
  }
  /// Goes back to the TV's own token; `false` if it was already in use.
  function drop() {
    clearTimeout(timer);
    if (state) state = { locked: true, manage: state.manage };
    if (!own) return false;
    token = own.token;
    own = null;
    return true;
  }
  function expired() {
    drop();
    const was = playing && playing.pin !== undefined;
    if (was) { stop(); show('browse'); }
    start().then(() => { if (was) say(T('Locked again: the PIN is needed.', 'Di nuovo bloccato: serve il PIN.')); });
  }
  function lockNow() {
    return attempted(async () => { await send('POST', 'parental/lock', {}); expired(); say(T('Locked.', 'Bloccato.')); });
  }
  function unlock(reason, then, cancelled) {
    askPin({
      cancelled,
      text: reason || T('The PIN is needed.', 'Serve il PIN.'), timed: true, then,
      async done(pin, minutes) { opened(await send('POST', 'parental/unlock', { pin, minutes })); await start(); },
    });
  }

  /// A new PIN, typed twice.
  function newPin(then, current) {
    askPin({
      title: T('Choose a PIN', 'Scegli un PIN'), text: T('4 to 8 digits. It is needed to watch what you block and to change the blocks.', 'Da 4 a 8 cifre. Serve per guardare quello che blocchi e per cambiare i blocchi.'),
      async done() {},
      then() {
        const first = this.digits;
        askPin({
          title: T('Type it again', 'Scrivilo di nuovo'),
          async done(pin) {
            if (pin !== first) throw new Error(T('The two PINs are different. Back to choose again.', 'I due PIN sono diversi. Indietro per scegliere di nuovo.'));
            opened(await send('PATCH', 'v1/parental', { pin, current }));
            await start();
          },
          then,
        });
      },
    });
  }

  // ------------------------------------------------------------ what to block

  /// Calls `work(rules)` with what is blocked, after the PIN if it is needed.
  function withRules(work) {
    const go = () => attempted(async () => work(await send('GET', 'v1/parental')));
    if (!state) newPin(go);
    else if (state.locked) unlock(T('The PIN is needed to change the blocks.', 'Serve il PIN per cambiare i blocchi.'), go);
    else go();
  }
  const change = async (body) => { const r = await send('PATCH', 'v1/parental', body); start(); return r; };

  /// From a channel: itself or its group.
  function menu(c, done) {
    withRules((rules) => {
      const group = rules.groups.find((g) => g.name === c.group.join(' › ')), mine = rules.channels.some((x) => (x.ids || [x.id]).includes(c.id));
      const put = (kind, id, on, said) => () => attempted(async () => { await change({ items: [{ kind, id, on }] }); say(said); }).then(done);
      choose(NAME + ' · ' + c.name, T('What is blocked can only be watched after the PIN.', 'Quello che è bloccato si guarda solo dopo il PIN.') + (group && group.adult ? T('\nIts group is for adults: it is already blocked.', '\nIl suo gruppo è per adulti: è già bloccato.') : ''), [
        mine ? [T('Unblock this channel', 'Sblocca questo canale per sempre'), put('channel', c.id, false, T('No longer blocked.', 'Non è più bloccato.'))] : [T('Block this channel', 'Blocca questo canale'), put('channel', c.id, true, T('Blocked with the PIN.', 'Bloccato con il PIN.'))],
        ...(!group ? [] : [group.locked ? [T('Unblock the group ', 'Sblocca per sempre il gruppo ') + group.name, put('group', group.id, false, T('No longer blocked.', 'Non è più bloccato.'))] : [T('Block the group ', 'Blocca il gruppo ') + group.name, put('group', group.id, true, T('Blocked with the PIN.', 'Bloccato con il PIN.'))]]),
        [T('Lock again now', 'Richiudi adesso con il PIN'), lockNow],
        [T('All the blocks…', 'Tutti i blocchi…'), open],
        [T('Close', 'Chiudi'), done || null],
      ]);
    });
  }

  /// A list of things to block: OK blocks or unblocks.
  function toggles(name, note, kind, all, field, yes) {
    const busy = new Set();
    const p = {
      title: name, note, empty: T('Nothing here.', 'Qui non c\'è niente.'), count: () => all.length,
      row: (i) => ({ key: all[i].id, name: all[i].name, right: busy.has(i) ? '…' : all[i].adult ? T('For adults', 'Per adulti') : all[i][field] ? yes : '' }),
      open(i) {
        const x = all[i];
        if (busy.has(i)) return;
        busy.add(i);
        redraw(p);
        attempted(async () => { await change({ items: [{ kind, id: x.id, on: !x[field] }] }); x[field] = !x[field]; }).then(() => { busy.delete(i); redraw(p); });
      },
      hints: () => T('OK changes · Back when you have finished', 'OK cambia · Indietro quando hai finito'),
    };
    openPanel(p);
  }

  function open() {
    withRules((found) => {
      let rules = found;
      const blocked = '⚿ ' + T('Blocked', 'Bloccato'), count = (all, f) => all.filter((x) => x[f]).length || '';
      const again = (work) => attempted(async () => { rules = await work(); }).then(() => redraw(p));
      const fresh = (work) => () => attempted(async () => { rules = await send('GET', 'v1/parental'); work(); });
      const rows = () => [
        [T('Lock again now', 'Richiudi adesso con il PIN'), state && state.until ? T('Unlocked until ', 'Sbloccato fino alle ') + hour(state.until) : '', '', () => { while (view === 'panel') closePanel(); lockNow(); }],
        [T('Groups', 'Gruppi'), T('The channels inside take the PIN', 'I canali dentro chiedono il PIN'), count(rules.groups, 'locked'), fresh(() => toggles(T('Groups to block', 'Gruppi da bloccare'), '', 'group', rules.groups, 'locked', blocked))],
        [T('Single channels', 'Canali singoli'), T('To block another one: → on the channel, in the list', 'Per bloccarne un altro: → sul canale, nell\'elenco'), rules.channels.length || '', fresh(() => toggles(T('Blocked channels', 'Canali bloccati'), T('OK unblocks', 'OK sblocca'), 'channel', rules.channels.map((c) => Object.assign({ locked: true }, c)), 'locked', blocked))],
        [T('Whole playlists', 'Playlist intere'), '', count(rules.sources, 'locked'), fresh(() => toggles(T('Playlists to block', 'Playlist da bloccare'), '', 'source', rules.sources, 'locked', blocked))],
        [T('Groups for adults', 'Gruppi per adulti'), T('Recognised by words like ', 'Riconosciuti da parole come ') + rules.keywords.concat(rules.extraKeywords).slice(0, 4).join(', ') + '…', rules.hideAdult ? T('Hidden', 'Nascosti') : T('With the PIN', 'Con il PIN'), () => again(() => change({ hideAdult: !rules.hideAdult }))],
        ...(rules.users && rules.users.length ? [[T('Users without blocks', 'Utenti senza blocchi'), T('Parental control does not apply to them', 'Per loro il controllo parentale non vale'), count(rules.users, 'free'), fresh(() => toggles(T('Users without blocks', 'Utenti senza blocchi'), '', 'user', rules.users, 'free', T('No blocks', 'Senza blocchi')))]] : []),
        [T('Change the PIN', 'Cambia il PIN'), '', '', () => askPin({ text: T('Type the current PIN.', 'Scrivi il PIN attuale.'), async done(pin) { await send('POST', 'parental/unlock', { pin, minutes: 15, check: true }); }, then() { newPin(() => say(T('PIN changed.', 'PIN cambiato.')), this.digits); } })],
        [T('Turn parental control off', 'Spegni il controllo parentale'), T('The PIN and all the blocks go', 'Spariscono il PIN e tutti i blocchi'), '', () => askPin({
          title: T('Turn parental control off', 'Spegni il controllo parentale'), text: T('The PIN and all the blocks go. Type the PIN to confirm.', 'Spariscono il PIN e tutti i blocchi. Scrivi il PIN per confermare.'),
          async done(pin) { await send('PATCH', 'v1/parental', { off: true, current: pin }); drop(); state = null; await start(); },
          then() { while (view === 'panel') closePanel(); say(T('Parental control off.', 'Controllo parentale spento.')); },
        })],
      ];
      const p = {
        title: NAME, note: T('Whoever owns the TV can always remove the app or open the playlist elsewhere.', 'Chi ha in mano la TV può sempre togliere l\'app o aprire la playlist altrove.'), count: () => rows().length,
        row: (i) => { const [name, about, right] = rows()[i]; return { key: 'p' + i, name, text: about, right: String(right) }; },
        open: (i) => rows()[i][3](),
        shown: () => again(() => send('GET', 'v1/parental')),
      };
      openPanel(p);
    });
  }

  // ------------------------------------------------------------------ hooks

  parental = {
    /// What the list of channels says: `undefined` = off.
    update(found, can) {
      const was = state;
      state = found || null;
      parental.can = !!(can || (state && state.manage));
      if (was && !was.locked && locked() && own) drop();
    },
    can: false,
    on: () => !!state,
    /// How long the unlock still lasts, in milliseconds.
    left: () => (state && !state.locked && state.until ? Math.max(1, Date.parse(state.until) - Date.now()) : 0),
    /// The temporary token is in use: it also counts for recording.
    opened: () => !!own,
    modal: () => !!pad,
    key,
    drop,
    unlock,
    open,
    menu,
    /// Does it take the PIN? Then it asks for it, and afterwards calls `then`.
    stops(c, then) {
      if (c.pin !== true || !locked()) return false;
      unlock(T('“', '«') + c.name + T('” is blocked. Type the PIN to watch it.', '» è bloccato. Scrivi il PIN per guardarlo.'), () => { if (c.item) c.pin = false; then(); });
      return true;
    },
    /// Entry at the top of the groups, only if the control is on.
    groups: () => (!state ? [] : [{
      name: locked() ? T('⚿ Unlock with the PIN', '⚿ Sblocca con il PIN') : '⚿ ' + NAME, list: [],
      open: locked() ? () => unlock(T('What is blocked can be watched until the time you choose.', 'Quello che è bloccato si può guardare fino all\'ora che scegli.'))
        : () => choose(NAME, T('Unlocked until ', 'Sbloccato fino alle ') + hour(state.until) + '.', [[T('Lock again now', 'Richiudi adesso con il PIN'), lockNow], ...(state.manage ? [[T('What is blocked…', 'Che cosa è bloccato…'), open]] : []), [T('Close', 'Chiudi'), null]]),
    }]),
  };
}
