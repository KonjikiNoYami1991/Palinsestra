// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Administration: clean-up of duplicates and derived playlists. It uses the tools of admin.js.
// Nothing here runs until its section is open: looking for duplicates reads the whole library.
'use strict';
{
  const PAGE = 50;
  const el = (tag, props, ...inside) => { const e = Object.assign(document.createElement(tag), props); e.append(...inside.filter((x) => x !== null)); return e; };
  const channelsOf = (n) => n + (n === 1 ? T(' channel', ' canale') : T(' channels', ' canali'));
  const act = (name, label, work, style) => {
    const b = plainButton(name, name + ' ' + label, null);
    b.onclick = () => run(b, work);
    if (style) b.className = style;
    return b;
  };
  const open = (id) => !$(id).hidden && !$('panel').hidden;

  // -------------------------------------------------------------- duplicates

  const REASONS = {
    sameUrl: T('Same address', 'Stesso indirizzo'), sameTvgId: T('Same channel in several groups', 'Stesso canale in più gruppi'),
    similarName: T('Similar name: to be checked', 'Nome simile: da verificare'),
  };
  let sets = [], hidden = [], shownSets = PAGE, shownHidden = PAGE, undo = null;
  const change = (body) => api('POST', 'duplicates', body);

  async function hide(body) {
    const done = (await change(body)).hidden;
    undo = { text: T('Undo: show them again', 'Annulla: rimostrali') + ' (' + done.length + ')', body: { show: done } };
    return T('Hidden: ', 'Nascosti: ') + channelsOf(done.length) + T('. The playlists have not been changed.', '. Le playlist non sono state modificate.');
  }

  function drawDuplicates() {
    const certain = sets.filter((d) => d.certain), entries = certain.reduce((n, d) => n + d.members.filter((m) => m.extra).length, 0);
    $('dup-count').textContent = !sets.length ? T('No duplicates found.', 'Nessun doppione trovato.')
      : sets.length + (sets.length === 1 ? T(' group of duplicates, ', ' gruppo di doppioni, ') : T(' groups of duplicates, ', ' gruppi di doppioni, ')) + (certain.length === 1 ? T('1 certain.', '1 certo.') : certain.length + T(' certain.', ' certi.'));
    $('dup-all').hidden = !entries;
    $('dup-all').textContent = T('Hide all the certain ones', 'Nascondi tutti i certi') + ' (' + entries + ')';
    $('dup-undo').hidden = !undo;
    if (undo) $('dup-undo').textContent = undo.text;
    $('dups').replaceChildren(...sets.slice(0, shownSets).map((d) => {
      const first = d.members[0].title, extras = d.members.filter((m) => m.extra).length;
      return el('li', { className: 'set' },
        el('div', {}, el('strong', { textContent: d.reason === 'sameUrl' && !d.certain ? T('Same address, different names: to be checked', 'Stesso indirizzo, nomi diversi: da verificare') : REASONS[d.reason] }),
          ...d.members.map((m) => el('small', { className: m.extra ? '' : 'stays' }, (m.extra ? T('Duplicate: ', 'Doppione: ') : T('Stays: ', 'Resta: ')) + [m.title, m.group, m.source, m.url].filter(Boolean).join(' · ')))),
        ...(extras ? [act(d.certain ? T('Hide duplicates', 'Nascondi doppioni') : T('They are the same: hide', 'Sono lo stesso: nascondi'), first, () => hide({ hide: [d.id] }))] : []),
        act(T('Keep separate', 'Tieni separati'), first, async () => {
          await change({ separate: d.id });
          undo = { text: T('Undo: suggest again ', 'Annulla: riproponi ') + first, body: { together: d.id } };
          return T('Kept separate: they will not be suggested again.', 'Tenuti separati: non verranno più proposti.');
        }));
    }));
    $('dup-more').hidden = sets.length <= shownSets;
    const words = $('dup-find').value.trim().toLowerCase(), found = hidden.filter((h) => !words || (h.title + ' ' + h.from).toLowerCase().includes(words));
    $('dup-hidden-box').hidden = !hidden.length;
    $('dup-hidden-title').textContent = T('Hidden entries', 'Voci nascoste') + ' (' + hidden.length + ')';
    $('dup-hidden').replaceChildren(...found.slice(0, shownHidden).map((h) => el('li', {}, el('div', {}, h.title, el('small', { textContent: h.from })),
      act(T('Show again', 'Rimostra'), h.title, async () => { await change({ show: [h] }); return T('It is back in the list.', 'È di nuovo in elenco.'); }))));
    $('dup-hidden-more').hidden = found.length <= shownHidden;
  }
  async function loadDuplicates() {
    ({ sets, hidden } = await api('GET', 'duplicates'));
    drawDuplicates();
  }
  $('dup-all').onclick = () => run($('dup-all'), () => hide({ certain: true }));
  $('dup-undo').onclick = () => run($('dup-undo'), async () => { const { body } = undo; undo = null; await change(body); return T('Undone.', 'Annullato.'); });
  $('dup-more').onclick = () => { shownSets += PAGE; drawDuplicates(); };
  $('dup-hidden-more').onclick = () => { shownHidden += PAGE; drawDuplicates(); };
  $('dup-find').oninput = () => { shownHidden = PAGE; drawDuplicates(); };

  // ------------------------------------------------------- derived playlists

  const NEW = { include: T('Include them', 'Includili'), ignore: T('Ignore them', 'Ignorali'), review: T('You choose (to be approved)', 'Scegli tu (da approvare)') };
  let sources = [], family = {}, mothers = new Map(), typed = false;
  const nameOf = (id) => (sources.find((s) => s.id === id) || { name: id }).name;
  const path = (id, more) => 'derived/' + encodeURIComponent(id) + (more || '');
  const policy = (value, label, change) => {
    const s = el('select', { onchange: () => change(s.value, s) }, ...Object.entries(NEW).map(([k, v]) => new Option(v, k, false, k === value)));
    s.setAttribute('aria-label', label);
    return s;
  };

  function suggestName() {
    if (typed) return;
    const names = [...mothers.keys()].map(nameOf);
    $('child-name').value = (!names.length ? '' : names.length === 1 ? T('Copy of ', 'Copia di ') + names[0] : 'Mix: ' + names.join(' + ')).slice(0, 200);
  }
  function drawMothers() {
    for (const id of [...mothers.keys()]) if (!sources.some((s) => s.id === id)) mothers.delete(id);
    $('child-mothers').replaceChildren(el('legend', { textContent: T('Parents', 'Madri') }), ...sources.flatMap((s) => {
      const box = el('input', { type: 'checkbox', checked: mothers.has(s.id) });
      box.onchange = () => { if (box.checked) mothers.set(s.id, 'include'); else mothers.delete(s.id); suggestName(); drawMothers(); };
      const row = [el('label', { className: 'check' }, box, ' ' + s.name + (family[s.id] ? T(' (derived)', ' (derivata)') : ''))];
      if (mothers.has(s.id)) row.push(el('div', { className: 'policy' }, el('span', { textContent: T('New channels: ', 'Canali nuovi: ') }), policy(mothers.get(s.id), T('New channels of ', 'Canali nuovi di ') + s.name, (v) => mothers.set(s.id, v))));
      return row;
    }));
  }

  /// A part of a child that asks for a decision, closed if it is long.
  const shownParts = new Map();
  const part = (key, title, help, rows, buttons) => {
    const many = shownParts.get(key) || { open: rows.length <= 10, n: PAGE }, box = el('details', { className: 'more', open: many.open });
    shownParts.set(key, many);
    box.ontoggle = () => { many.open = box.open; };
    const ul = el('ul', {}, ...rows.slice(0, many.n).map((r) => r()));
    box.append(el('summary', { textContent: title + ' (' + rows.length + ')' }), el('p', { textContent: help }), ...(buttons || []), ul);
    if (rows.length > many.n) { const more = el('button', { type: 'button', className: 'plain', textContent: T('Show more', 'Mostra altri') }); more.onclick = () => { many.n += PAGE; drawFamily(); }; box.append(more); }
    return box;
  };

  function child(id, d) {
    const name = nameOf(id), me = sources.find((s) => s.id === id) || {};
    const save = (body, said) => () => api('PATCH', path(id), body).then(() => said);
    const links = d.parents.map((p) => ({ id: p.id, newChannels: p.newChannels }));
    const pending = (entries, approve) => () => api('POST', path(id, '/pending'), { approve, entries: entries.map(({ index, title }) => ({ index, title })) }).then(() => (approve ? T('Approved: ', 'Approvati: ') : T('Ignored: ', 'Ignorati: ')) + channelsOf(entries.length) + '.');
    const box = el('li', { className: 'child' }, el('h3', { textContent: name }),
      el('small', { textContent: (me.enabled === false ? T('Off · ', 'Spenta · ') : '') + channelsOf(d.entries) + (d.independent ? ' · ' + d.independent + T(' independent', ' autonomi') : '') }));
    box.append(el('ul', {}, ...(d.parents.length ? d.parents.map((p) => {
      const parent = sources.find((s) => s.id === p.id), twice = parent && parent.enabled && me.enabled && p.entries > 0;
      const pick = policy(p.newChannels, T('New channels of ', 'Canali nuovi di ') + nameOf(p.id), (v, s) => run(s, save({ parents: links.map((x) => (x.id === p.id ? { ...x, newChannels: v } : x)) }, T('Saved.', 'Salvato.'))));
      return el('li', {}, el('div', {}, T('From “', 'Da «') + nameOf(p.id) + T('”', '»'), el('small', { textContent: channelsOf(p.entries) }),
        ...(twice ? [el('small', { className: 'bad', textContent: T('Parent and child are both on: the channels appear twice.', 'Madre e figlia sono accese insieme: i canali si vedono due volte.') })] : [])),
      el('div', { className: 'policy' }, el('span', { textContent: T('New channels: ', 'Canali nuovi: ') }), pick),
      ...(twice ? [act(T('Turn off the parent', 'Spegni la madre'), nameOf(p.id), () => api('PATCH', 'sources/' + encodeURIComponent(p.id), { enabled: false }).then(() => T('Done: the child keeps updating.', 'Fatto: la figlia continua ad aggiornarsi.')))] : []),
      act(T('Detach', 'Stacca'), nameOf(p.id) + ' · ' + name, () => (confirm(T('Detach “', 'Staccare «') + nameOf(p.id) + T('”? Its channels stay here, but no longer update.', '»? I suoi canali restano qui, ma non si aggiornano più.')) ? save({ parents: links.filter((x) => x.id !== p.id) }, T('Detached.', 'Staccata.'))() : T('Nothing has changed.', 'Non è cambiato nulla.'))));
    }) : [el('li', { textContent: T('No parents: all the channels are independent copies.', 'Nessuna madre: tutti i canali sono copie autonome.') })])));
    const follow = el('input', { type: 'checkbox', checked: d.follow });
    follow.onchange = () => run(follow, save({ follow: follow.checked }, T('Saved.', 'Salvato.')));
    box.append(el('label', { className: 'check' }, follow, ' ' + T('Follow the parents', 'Segue le madri')));
    const others = sources.filter((s) => s.id !== id && !links.some((x) => x.id === s.id)), line = el('p', { className: 'row' });
    line.append(act(T('Update from the parents now', 'Aggiorna dalle madri ora'), name, () => api('POST', 'refresh?source=' + encodeURIComponent(id)).then(() => T('Updated.', 'Aggiornata.')), 'plain'));
    if (others.length) {
      const add = el('select', {}, new Option(T('Add a parent…', 'Aggiungi una madre…'), ''), ...others.map((s) => new Option(s.name, s.id)));
      add.setAttribute('aria-label', T('Add a parent to ', 'Aggiungi una madre a ') + name);
      add.onchange = () => { if (add.value) run(add, save({ parents: [...links, { id: add.value, newChannels: 'include' }] }, T('Parent added.', 'Madre aggiunta.'))); };
      line.append(add);
    }
    box.append(line);
    if (d.pending.length) {
      const groups = new Map();
      for (const p of d.pending) { const g = p.group || T('No group', 'Senza gruppo'); groups.set(g, (groups.get(g) || []).concat(p)); }
      const rows = [...groups].flatMap(([g, all]) => [
        () => el('li', {}, el('div', {}, el('strong', { textContent: g + ' (' + all.length + ')' })), act(T('Approve the group', 'Approva il gruppo'), g, pending(all, true)), act(T('Ignore the group', 'Ignora il gruppo'), g, pending(all, false))),
        ...all.map((p) => () => el('li', {}, el('div', {}, p.title, el('small', { textContent: T('from ', 'da ') + nameOf(p.parent) })), act(T('Approve', 'Approva'), p.title, pending([p], true)), act(T('Ignore', 'Ignora'), p.title, pending([p], false)))),
      ]);
      const all = part(id + 'p', T('To be approved', 'Da approvare'), T('You choose which channels get in: one by one or by group.', 'Scegli tu quali canali entrano: uno per uno o a gruppi.'), rows, [
        act(T('Approve all', 'Approva tutti'), name, pending(d.pending, true), 'plain'), ' ', act(T('Ignore all', 'Ignora tutti'), name, pending(d.pending, false), 'plain')]);
      all.querySelector('summary').textContent = T('To be approved', 'Da approvare') + ' (' + d.pending.length + ')';
      box.append(all);
    }
    if (d.conflicts.length) {
      box.append(part(id + 'c', T('Changed by you and by the parent', 'Modificati da te e dalla madre'), T('For now your change applies; you can take the parent\'s one.', 'Per ora vale la tua modifica; puoi prendere quella della madre.'),
        d.conflicts.map((c) => () => el('li', {}, el('div', {}, c.title, el('small', { textContent: c.fields.join(', ') })), act(T('Use the parent', 'Usa la madre'), c.title, () => api('POST', path(id, '/conflict'), { index: c.index, title: c.title }).then(() => T('Done.', 'Fatto.')))))));
    }
    if (d.missing.length) box.append(part(id + 'm', T('Gone from the parents', 'Spariti dalle madri'), T('They stay here until you remove them, with the editor of the app.', 'Restano qui finché non li togli tu, con l\'editor dell\'app.'), d.missing.map((t) => () => el('li', { textContent: t }))));
    return box;
  }
  function drawFamily() {
    const ids = sources.filter((s) => family[s.id]).map((s) => s.id);
    $('children').replaceChildren(...(ids.length ? ids.map((id) => child(id, family[id])) : [el('li', { textContent: T('No derived playlists yet.', 'Ancora nessuna playlist derivata.') })]));
    $('add-child').parentElement.hidden = !sources.length;
    drawMothers();
  }
  async function loadFamily() {
    [sources, family] = await Promise.all([api('GET', 'sources'), api('GET', 'derived')]);
    drawFamily();
  }
  $('child-name').oninput = () => { typed = !!$('child-name').value.trim(); };
  $('add-child').onsubmit = (e) => {
    e.preventDefault();
    run(e.submitter, async () => {
      const made = await api('POST', 'derived', {
        name: $('child-name').value, parents: [...mothers].map(([id, newChannels]) => ({ id, newChannels })), follow: $('child-follow').checked, parentsOff: $('child-off').checked,
      });
      mothers = new Map();
      typed = false;
      $('child-name').value = '';
      $('add-child').parentElement.open = false;
      return T('Created: “', 'Creata: «') + made.name + T('”, with ', '», con ') + channelsOf(made.entries || 0) + '.';
    });
  };

  const look = () => {
    const work = open('doppioni') ? loadDuplicates : open('derivate') ? loadFamily : null;
    if (work) work().catch((e) => say(e.message, true));
  };
  addEventListener('hashchange', look);
  addEventListener('palinsestra-loaded', look);
}
