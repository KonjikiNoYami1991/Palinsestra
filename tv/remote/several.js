// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Entries of a list to act on together. The same code for the phone page and for the server's pages:
// whoever prepares them puts it in front of the page's own (see tools/embed_tv.dart), which has `T`.
'use strict';

/**
 * Fills `tools` with "Select all" and the buttons of `actions`, each with how many entries it is for:
 * `{ name, on, ask, act }`, where `on(item)` says which entries it applies to, `ask(items)` the question
 * to confirm (optional) and `act(items)` does it and says how it went. `run(button, work)` is how the
 * page carries out a piece of work and shows its outcome.
 *
 * An entry is `{ id, name, all }`; with `all: false` "Select all" leaves it out.
 */
function several(tools, run, actions) {
  const ticked = new Set(), all = Object.assign(document.createElement('input'), { type: 'checkbox' }), label = document.createElement('label');
  let items = [], boxes = new Map();
  const easy = () => items.filter((i) => i.all !== false);
  const chosen = (a) => items.filter((i) => ticked.has(i.id) && (!a.on || a.on(i)));
  const buttons = actions.map((a) => {
    const b = Object.assign(document.createElement('button'), { type: 'button', className: 'plain' });
    b.onclick = () => run(b, async () => {
      const now = chosen(a);
      if (a.ask && !confirm(a.ask(now))) return T('Nothing has changed.', 'Non è cambiato nulla.');
      const said = await a.act(now);
      for (const i of now) ticked.delete(i.id);
      return said;
    }).then(count);
    return b;
  });
  function count() {
    // The page may have redrawn the rows while the action was still at work.
    for (const [id, box] of boxes) box.checked = ticked.has(id);
    const ours = easy(), n = ours.filter((i) => ticked.has(i.id)).length;
    tools.hidden = items.length < 2;
    all.disabled = !ours.length;
    all.checked = n > 0 && n === ours.length;
    all.indeterminate = ticked.size > 0 && !all.checked;
    actions.forEach((a, k) => {
      const now = chosen(a).length;
      buttons[k].disabled = !now;
      buttons[k].hidden = !items.some((i) => !a.on || a.on(i));
      buttons[k].textContent = a.name + (now ? ' (' + now + ')' : '');
    });
  }
  all.onchange = () => {
    if (all.checked) for (const i of easy()) ticked.add(i.id); else ticked.clear();
    count();
  };
  label.append(all, ' ' + T('Select all', 'Seleziona tutto'));
  tools.classList.add('several');
  tools.replaceChildren(label, ...buttons);
  return {
    /** The entries there are now: the ticks of those still there stay. */
    draw(now) {
      items = now;
      boxes = new Map();
      for (const id of [...ticked]) if (!items.some((i) => i.id === id)) ticked.delete(id);
      count();
    },
    /** The checkbox of an entry; null if there is nothing to choose among. */
    tick(item) {
      if (items.length < 2) return null;
      const box = Object.assign(document.createElement('input'), { type: 'checkbox', checked: ticked.has(item.id) });
      box.setAttribute('aria-label', T('Select ', 'Seleziona ') + item.name);
      box.onchange = () => { if (box.checked) ticked.add(item.id); else ticked.delete(item.id); count(); };
      boxes.set(item.id, box);
      return box;
    },
    clear() { ticked.clear(); count(); },
  };
}

/** `act` on every entry, even if one fails; `done(n)` says how many worked. */
async function each(items, act, done) {
  let n = 0, why = '';
  for (const i of items) try { await act(i); n++; } catch (e) { why = why || e.message; }
  if (!n) throw new Error(why);
  return done(n) + (why ? ' ' + T('Not done: ', 'Non riuscite: ') + (items.length - n) + '. ' + why : '');
}

/** "1 guide", "3 guides". */
const howMany = (n, one, many) => n + ' ' + (n === 1 ? one : many);

/** The actions on recordings, the same wherever there are some. `call(method, path)` asks the server. */
const recordingActions = (call, size) => [
  {
    name: T('Delete', 'Elimina'), on: (r) => r.state === 'done' || r.state === 'failed',
    ask: (all) => T('Delete ', 'Eliminare ') + howMany(all.length, T('recording', 'registrazione'), T('recordings', 'registrazioni')) + T('? The files disappear from the server, forever and for everyone. Space freed: ', '? I file spariscono dal server, per sempre e per tutti. Spazio liberato: ') + size(all.reduce((n, r) => n + (r.bytes || 0), 0)) + '.',
    act: (all) => each(all, (r) => call('DELETE', 'recordings/' + r.id), (n) => T('Recordings deleted: ', 'Registrazioni eliminate: ') + n + '.'),
  },
  {
    name: T('Stop', 'Ferma'), on: (r) => r.state === 'recording',
    ask: (all) => T('Stop ', 'Fermare ') + howMany(all.length, T('recording in progress', 'registrazione in corso'), T('recordings in progress', 'registrazioni in corso')) + T('? The recorded part stays.', '? La parte registrata resta.'),
    act: (all) => each(all, (r) => call('POST', 'recordings/' + r.id + '/stop'), (n) => T('Recordings stopped: ', 'Registrazioni fermate: ') + n + '.'),
  },
  {
    name: T('Cancel the scheduled ones', 'Annulla quelle in programma'), on: (r) => r.state === 'scheduled',
    ask: (all) => T('Cancel ', 'Annullare ') + howMany(all.length, T('scheduled recording?', 'registrazione in programma?'), T('scheduled recordings?', 'registrazioni in programma?')),
    act: (all) => each(all, (r) => call('DELETE', 'recordings/' + r.id), (n) => T('Scheduled recordings cancelled: ', 'Registrazioni in programma annullate: ') + n + '.'),
  },
];
/** As `several` wants them: those under way or still to come are not taken by "Select all". */
const recordingItem = (r) => Object.assign({ name: r.title, all: r.state === 'done' || r.state === 'failed' }, r);
