// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// What every key of the remote control does while watching a channel: chosen by the viewer, kept on
// this TV. Lists, guide, films and the bar's buttons keep their own keys. Back and the digits are
// never offered. Of LG's keys only arrows, OK, Back, colours and playback reach the apps
// (webostv.developer.lge.com, "Magic Remote"); another one that arrives anyway can be chosen by
// pressing it.
'use strict';
{
  const KEPT = 'palinsestra-tv-keys', HOLD = 600;
  const SERVER = T('This function needs a Palinsestra server.', 'Questa funzione richiede un server Palinsestra.');
  const withServer = () => !!features, records = () => !!features && !!features.recordings;
  const again = () => { if (view === 'watch') showBar(); };

  /// What a key can do: name, action and, if it is not always there, when it is and why it is not.
  const functions = {
    menu: [T('Menu with functions and keys', 'Menù con funzioni e tasti'), () => menu()],
    bar: [T('Bar with the controls', 'Barra con i comandi'), () => { showBar(); action = 0; showBar(); }],
    list: [T('Groups and channels', 'Gruppi e canali'), () => openList()],
    guide: [T('TV guide', 'Guida TV'), () => guide.open()],
    next: [T('Next channel', 'Canale successivo'), () => zap(1)],
    prev: [T('Previous channel in the list', 'Canale precedente nell\'elenco'), () => zap(-1)],
    last: [T('Last channel watched', 'Ultimo canale visto'), () => { if (!goBack()) say(T('You have not watched another channel yet.', 'Non hai ancora guardato un altro canale.')); }],
    version: [T('Next version of the channel', 'Versione successiva del canale'), () => { if (playing.variants) nextVersion(playing); else say(T('This channel has only one version.', 'Questo canale ha una sola versione.')); }],
    info: [T('Technical info', 'Info tecniche'), () => info.toggle()],
    tracks: [T('Audio and subtitles', 'Audio e sottotitoli'), () => playback.pick()],
    timer: [T('Sleep timer', 'Timer di spegnimento'), () => playback.timer()],
    record: [T('Record or stop', 'Registra o ferma'), () => recordNow(playing, again), records, SERVER],
    favorite: [T('Add to or remove from the favourites', 'Metti o togli dai preferiti'), () => toggleFavorite(playing).then(again), withServer, SERVER],
    programmes: [T('Programmes of this channel', 'Programmi di questo canale'), () => openGuide(playing), withServer, SERVER],
    recordings: [T('Recordings', 'Registrazioni'), () => openRecordings(), records, SERVER],
    search: [T('Search', 'Cerca'), () => openSearch(), withServer, SERVER],
    vpn: [T('VPN of the channel', 'VPN del canale'), () => chooseVpn(playing, again), () => extra.vpnHere(), T('There is no VPN to choose.', 'Non c\'è nessuna VPN da scegliere.')],
    saver: [T('Data saving', 'Risparmio dati'), () => saver.choice(again)],
    link: [T('Show link', 'Mostra link'), () => showLink(playing, again)],
    pause: [T('Pause or resume', 'Pausa o riprendi'), () => togglePause()],
    stop: [T('Close the channel', 'Chiudi il canale'), () => watchKey('stop')],
    manage: [T('Manage', 'Gestisci'), () => palinsestraManage.open(), () => !!window.palinsestraManage, T('Here the playlists are managed from the server\'s page.', 'Qui le playlist si gestiscono dalla pagina del server.')],
    none: [T('Nothing', 'Niente'), () => {}],
  };
  const can = (fn) => !functions[fn][2] || functions[fn][2]();

  const held = '\u00a0' + T('held', 'a lungo');
  const names = {
    ok: 'OK', 'ok-hold': 'OK' + held, left: '←', 'left-hold': '←' + held, right: '→', 'right-hold': '→' + held, up: '↑', down: '↓',
    red: T('Red', 'Rosso'), green: T('Green', 'Verde'), yellow: T('Yellow', 'Giallo'), blue: T('Blue', 'Blu'),
    play: 'Play', pause: T('Pause', 'Pausa'), stop: 'Stop', rewind: T('Rewind', 'Indietro veloce'), forward: T('Fast forward', 'Avanti veloce'),
  };
  // Shown only once chosen: a TV may not have them, or not pass them on.
  const rare = { toggle: 'Play/' + T('Pause', 'Pausa'), info: 'Info', guide: T('Guide key', 'Tasto Guida'), pageUp: 'CH+', pageDown: 'CH−' };
  const nameOf = (slot) => names[slot] || rare[slot] || T('Key ', 'Tasto ') + slot.slice(1);
  const known = (slot) => !!(names[slot] || rare[slot] || /^k\d+$/.test(slot));
  /// The keys every remote control has: one of them must lead to the other functions.
  const BASIC = ['ok', 'left', 'right', 'up', 'down'];

  let chosen = {};
  try {
    const kept = JSON.parse(store.get(KEPT)) || {};
    for (const slot of Object.keys(kept)) if (known(slot) && functions[kept[slot]]) chosen[slot] = kept[slot];
  } catch (e) { /* the starting ones */ }
  if (!reachable()) chosen = {};
  const keep = () => store.set(KEPT, Object.keys(chosen).length ? JSON.stringify(chosen) : null);

  function usual(slot) {
    const all = {
      ok: 'list', 'ok-hold': 'menu', left: 'list', right: 'bar', up: 'next', down: 'prev', pageUp: 'next', pageDown: 'prev',
      green: 'guide', guide: 'guide', info: 'bar', play: 'pause', pause: 'pause', toggle: 'pause', stop: 'stop',
      red: withServer() ? 'record' : 'none', yellow: withServer() ? 'favorite' : extra.vpnHere() ? 'vpn' : 'none', blue: withServer() ? 'search' : 'none',
    };
    return all[slot] || 'none';
  }
  const functionOf = (slot) => chosen[slot] || usual(slot);
  function reachable() { return BASIC.some((slot) => ['bar', 'menu'].includes(chosen[slot] || { right: 'bar' }[slot])); }
  const keysOf = (fn) => [...new Set([...Object.keys(names), ...Object.keys(chosen)])].filter((slot) => functionOf(slot) === fn);

  function run(fn) {
    if (can(fn)) functions[fn][1](); else say(functions[fn][3], true);
  }

  // ------------------------------------------------------------ pressing

  let pending = null;    // OK or ← → down, and it is not yet known whether for long
  let spent = null;      // key that has already done its work: until it is let go it does nothing else
  let waiting = false;   // "press the key to change"

  /// The chosen keys apply to a channel on the screen, with nothing else open over it.
  const applies = () => view === 'watch' && !!playing && !playing.item && !extra.modal() && (action < 0 || $('bar').hidden);
  const canHold = (slot) => slot + '-hold' in names;

  /// Waits to know if [slot] is held down: [short] and [long] are what to do in the two cases.
  function press(code, short, long) {
    drop();
    pending = { code, short, timer: setTimeout(() => { pending = null; spent = code; long(); }, HOLD) };
  }
  function drop() { if (pending) clearTimeout(pending.timer); pending = null; }

  /// A key went down. True if it was for here.
  function down(key, code, repeat) {
    if (repeat && ((pending && pending.code === code) || spent === code)) return true;
    spent = null;
    if (waiting) { catchKey(key, code, repeat); return true; }
    if (!applies() || key === 'back' || (digits && key === 'ok')) return false;
    // OK keeps answering to what is written on the screen.
    if (key === 'ok' && (official || paused || failures > 3)) { spent = code; return false; }
    // In a video file ← and → go back and forth.
    if (playing.kind === 'file' && (key === 'left' || key === 'right')) return false;
    const slot = key || 'k' + code;
    if (canHold(slot)) {
      const long = functionOf(slot + '-hold'), act = () => { if (applies()) run(functionOf(slot)); };
      if (long === 'none') { spent = code; act(); } else press(code, act, () => { if (applies()) run(long); });
      return true;
    }
    // Not touched: it goes on as always.
    if (!chosen[slot]) return false;
    // Only changing channel goes on while the key is held down.
    if (!['next', 'prev'].includes(chosen[slot])) spent = code;
    run(chosen[slot]);
    return true;
  }

  function up(code) {
    if (spent === code) spent = null;
    if (!pending || pending.code !== code) return;
    const { short } = pending;
    drop();
    short();
  }

  // The remote control's pointer: its click is OK.
  let clicked = false;
  $('stage').addEventListener('mousedown', () => {
    clicked = false;
    if (applies() && functionOf('ok-hold') !== 'none') press('click', () => {}, () => { clicked = true; if (applies()) run(functionOf('ok-hold')); });
  });
  document.addEventListener('mouseup', () => { if (pending && pending.code === 'click') drop(); });
  function click() {
    if (clicked) { clicked = false; return; }
    if (applies() && !official && !paused && failures <= 3) run(functionOf('ok')); else watchKey('ok');
  }
  // The key may be let go outside the app.
  const forget = () => { drop(); spent = null; };
  window.addEventListener('blur', forget);
  document.addEventListener('visibilitychange', forget);

  // --------------------------------------------------------------- pages

  /// Over the video: everything that can be done, with the key that does it. It is the reminder too.
  function menu() {
    const all = Object.keys(functions).filter((fn) => fn !== 'menu' && fn !== 'none' && can(fn));
    const open = keysOf('menu').map(nameOf);
    openPanel({
      over: true,
      title: T('Functions and keys', 'Funzioni e tasti'),
      note: playing ? playing.name : '',
      count: () => all.length + 1,
      row: (i) => (i < all.length ? { key: all[i], name: functions[all[i]][0], right: keysOf(all[i]).map(nameOf).join('  ') } : { key: 'tasti', name: T('⌨ Change the keys…', '⌨ Cambia i tasti…') }),
      open(i) {
        if (i === all.length) { page(); return; }
        closePanel();
        run(all[i]);
      },
      hints: () => T('OK does it', 'OK esegue') + (open.length ? T(' · this menu: ', ' · questo menù: ') + open[0] : '') + T(' · Back to the video', ' · Indietro al video'),
    });
  }

  /// The keys one by one.
  function page() {
    let before = null;   // what "Restore" has just thrown away
    const rows = () => [
      { key: 'premi', name: T('Press the key to change…', 'Premi il tasto da cambiare…'), open: pick },
      ...[...Object.keys(names), ...Object.keys(chosen).filter((slot) => !names[slot])].map((slot) => ({
        key: slot, name: nameOf(slot), right: functions[functionOf(slot)][0], text: !can(functionOf(slot)) ? functions[functionOf(slot)][3] : chosen[slot] ? T('Chosen by you', 'Scelto da te') : '', open: () => assign(slot),
      })),
      ...(Object.keys(chosen).length ? [{ key: 'ripristina', name: T('Restore the starting keys', 'Ripristina i tasti di partenza'), open: () => { before = chosen; chosen = {}; keep(); say(T('Starting keys restored.', 'Tasti di partenza ripristinati.')); } }]
        : before ? [{ key: 'ripristina', name: T('Put my keys back', 'Rimetti i miei tasti'), open: () => { chosen = before; before = null; keep(); say(T('Your keys are back.', 'I tuoi tasti sono tornati.')); } }] : []),
    ];
    const p = {
      title: T('Keys of the remote control', 'Tasti del telecomando'),
      note: T('They apply while you watch a channel', 'Valgono mentre guardi un canale'),
      count: () => rows().length,
      row: (i) => rows()[i],
      open(i) { rows()[i].open(); redraw(p); },
      side: (i) => ({
        title: rows()[i].name,
        text: i === 0 ? T('The quickest way: press it on the remote control and choose what it does.', 'Il modo più svelto: lo premi sul telecomando e scegli che cosa fa.')
          : T('Many remote controls do not have the coloured and playback keys: put there only what you can do without.\n\nBack, the digits, Home and volume always stay as they are.', 'Molti telecomandi non hanno i tasti colorati e quelli di riproduzione: metti lì solo ciò di cui puoi fare a meno.\n\nIndietro, numeri, Home e volume restano sempre come sono.'),
      }),
      hints: () => T('OK changes · Back returns', 'OK cambia · Indietro torna'),
    };
    openPanel(p);
  }

  /// What [slot] does.
  function assign(slot) {
    const now = functionOf(slot), all = Object.keys(functions).filter((fn) => can(fn) || fn === now);
    openPanel({
      title: nameOf(slot),
      note: T('What it does while you watch a channel', 'Che cosa fa mentre guardi un canale'),
      selected: all.indexOf(now),
      count: () => all.length,
      row: (i) => ({ key: all[i], name: (all[i] === now ? '✓\u00a0' : '') + functions[all[i]][0], right: all[i] === usual(slot) ? T('starting one', 'di partenza') : '' }),
      open(i) {
        const was = chosen;
        chosen = Object.assign({}, was);
        if (all[i] === usual(slot)) delete chosen[slot]; else chosen[slot] = all[i];
        if (!reachable()) {
          chosen = was;
          say(T('One among OK and the arrows must open the bar or the menu: first give it to another one.', 'Uno tra OK e le frecce deve aprire la barra o il menù: prima assegnalo a un altro.'), true);
          return;
        }
        keep();
        closePanel();
        say(nameOf(slot) + ': ' + functions[all[i]][0] + '.');
      },
      hints: () => T('OK choose · Back returns', 'OK scegli · Indietro torna'),
    });
  }

  function pick() {
    waiting = true;
    choose(T('Press the key to change', 'Premi il tasto da cambiare'), T('OK, ← and → count “held” too: keep them down.\nIf nothing happens, the TV keeps that key for itself.', 'OK, ← e → valgono anche «a lungo»: tienili premuti.\nSe non succede niente, quel tasto la TV lo tiene per sé.'), [[T('Back: cancel', 'Indietro: annulla'), null]], 0, { closed: () => { waiting = false; } });
  }
  function catchKey(key, code, repeat) {
    if (repeat) return;
    const take = (slot) => () => { spent = code; closeChoice(); assign(slot); };
    if (key === 'back') { spent = code; closeChoice(); return; }
    if ((code >= 48 && code <= 57) || (code >= 96 && code <= 105)) { say(T('The digits are for the channel numbers.', 'I numeri servono per i canali.')); return; }
    const slot = key || 'k' + code;
    // Without a code there is nothing to recognise it by.
    if (!key && (!code || code === 229)) return;
    if (canHold(slot)) press(code, take(slot), take(slot + '-hold')); else take(slot)();
  }

  /// The line at the bottom of the bar, with the keys as they are now.
  function hints() {
    const first = (fn) => { const slot = keysOf(fn)[0]; return slot ? nameOf(slot) : ''; }, next = first('next'), prev = first('prev');
    const part = (key, text) => (key ? [key + ' ' + text] : []);
    return [
      ...part(first('bar'), T('controls', 'comandi')), ...part(first('list'), T('list', 'elenco')), ...part(first('menu'), T('menu', 'menù')),
      ...part(next && prev ? next + ' ' + prev : next || prev, T('channel', 'canale')),
    ].join(' · ');
  }

  remote = { down, up, click, menu, page, hints, keyOf: (fn) => { const slot = keysOf(fn)[0]; return slot ? nameOf(slot) : ''; } };
}
