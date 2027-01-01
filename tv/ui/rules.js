// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The options of an automatic recording rule: names, choices, how they are written and read. The same
// for the TV and for the server's page for watching, which puts it in front of library.js (see
// tools/embed_tv.dart). Needs `T`.
'use strict';
const ruleForm = (() => {
  const two = (n) => String(n).padStart(2, '0');
  const days = [T('Monday', 'Lunedì'), T('Tuesday', 'Martedì'), T('Wednesday', 'Mercoledì'), T('Thursday', 'Giovedì'), T('Friday', 'Venerdì'), T('Saturday', 'Sabato'), T('Sunday', 'Domenica')];
  const places = { title: T('title', 'titolo'), subtitle: T('subtitle', 'sottotitolo'), description: T('plot', 'trama') };
  // Both languages are read, whatever the page's.
  const placeOf = { titolo: 'title', title: 'title', sottotitolo: 'subtitle', subtitle: 'subtitle', trama: 'description', plot: 'description' };

  /// Ways of writing a value: `write` gives the text to edit, `read` the value (or throws).
  const kinds = {
    text: { write: (v) => v || '', read: (t) => t.trim() },
    number: {
      write: (v) => (v === undefined || v === null ? '' : String(v)),
      read(t, f) {
        if (!t.trim()) return f.empty;
        const n = Number(t);
        if (!Number.isInteger(n) || n < 0 || n > f.max) throw new Error(T('Type a number from 0 to ', 'Scrivi un numero da 0 a ') + f.max + '.');
        return n;
      },
    },
    time: {
      write: (v) => (v === undefined || v === null ? '' : two(Math.floor(v / 60)) + ':' + two(v % 60)),
      read(t) {
        if (!t.trim()) return null;
        const m = /^(\d{1,2})(?:\s*[:.]?\s*(\d{2}))?$/.exec(t.trim());
        if (!m || m[1] > 23 || (m[2] || 0) > 59) throw new Error(T('Type the time like this: 20:30.', 'Scrivi l\'ora così: 20:30.'));
        return Number(m[1]) * 60 + Number(m[2] || 0);
      },
    },
    date: {
      write: (v) => (v ? v.split('-').reverse().join('/') : ''),
      read(t) {
        if (!t.trim()) return null;
        // From the browser's own box it comes the other way round.
        const own = /^(\d{4})-(\d{2})-(\d{2})$/.exec(t.trim()), m = own ? [0, own[3], own[2], own[1]] : /^(\d{1,2})[/. -](\d{1,2})[/. -](\d{4})$/.exec(t.trim());
        const text = m && m[3] + '-' + two(Number(m[2])) + '-' + two(Number(m[1])), d = m && new Date(text + 'T00:00:00Z');
        if (!m || isNaN(d) || d.toISOString().slice(0, 10) !== text) throw new Error(T('Type the date like this: 31/01/2027.', 'Scrivi la data così: 31/01/2027.'));
        return text;
      },
    },
    filters: {
      write: (v, line) => (v || []).map((f) => (places[f.where] ? places[f.where] + ': ' : '') + f.text).join(line ? '; ' : '\n'),
      read: (t) => t.split(/[\n;]/).map((l) => l.trim()).filter(Boolean).map((l) => {
        const m = /^(titolo|sottotitolo|trama|title|subtitle|plot)\s*:\s*(.+)$/i.exec(l);
        return m ? { where: placeOf[m[1].toLowerCase()], text: m[2] } : { where: 'any', text: l };
      }),
    },
  };

  const asSettings = T('as in the settings', 'come nelle impostazioni');
  /// `none` is what is shown when there is no value; `more`: among the advanced ones.
  const fields = [
    { key: 'text', kind: 'text', length: 200, name: T('Title to look for', 'Titolo da cercare'), none: T('to be written', 'da scrivere') },
    { key: 'match', kind: 'choice', name: T('The title', 'Il titolo'), first: 'contains', options: [['exact', T('is exactly this', 'è proprio questo')], ['startsWith', T('starts like this', 'comincia così')], ['contains', T('contains these words', 'contiene queste parole')], ['regex', T('matches a regular expression', 'corrisponde a un\'espressione regolare')]] },
    { key: 'everywhere', kind: 'flag', name: T('Search subtitle and plot too', 'Cerca anche in sottotitolo e trama') },
    { key: 'where', kind: 'places', name: T('Channels and groups', 'Canali e gruppi'), none: T('all channels', 'tutti i canali') },
    { key: 'days', kind: 'days', name: T('Days', 'Giorni'), none: T('every day', 'tutti i giorni') },
    { key: 'fromMinute', kind: 'time', name: T('It starts from', 'Comincia dalle'), none: T('any time', 'qualsiasi ora'), hint: T('For example 20:30. Empty: any time.', 'Per esempio 20:30. Vuoto: qualsiasi ora.') },
    { key: 'toMinute', kind: 'time', name: T('It starts by', 'Comincia entro le'), none: T('any time', 'qualsiasi ora'), hint: T('For example 23:00. Empty: any time.', 'Per esempio 23:00. Vuoto: qualsiasi ora.') },
    { key: 'keep', kind: 'choice', number: true, name: T('To keep', 'Da conservare'), first: 0, options: [[0, T('all', 'tutte')], [1, T('only the last one (deletes the others)', 'solo l\'ultima (elimina le altre)')], ...[3, 5, 10, 20, 50].map((n) => [n, T('the last ', 'le ultime ') + n + T(' (deletes the others)', ' (elimina le altre)')])] },
    { key: 'label', kind: 'text', more: true, length: 100, name: T('Name of the rule', 'Nome della regola'), none: T('the title searched', 'il titolo cercato') },
    { key: 'caseSensitive', kind: 'flag', more: true, name: T('Match case', 'Distingui maiuscole e minuscole') },
    { key: 'include', kind: 'filters', more: true, name: T('Must contain one of these', 'Deve contenere una di queste'), none: T('nothing in particular', 'niente di particolare'), hint: T('For example: first showing; title: special', 'Per esempio: prima visione; titolo: speciale') },
    { key: 'exclude', kind: 'filters', more: true, name: T('Must not contain', 'Non deve contenere'), none: T('nothing to leave out', 'niente da escludere'), hint: T('For example: repeat; plot: summary', 'Per esempio: replica; trama: riassunto') },
    { key: 'repeats', kind: 'choice', more: true, name: T('If an episode is shown again', 'Se una puntata torna in onda'), first: 'skip', options: [['skip', T('record it only once', 'registrala una volta sola')], ['perChannel', T('once for each channel', 'una volta per ogni canale')], ['all', T('record every showing', 'registra ogni messa in onda')]] },
    { key: 'fromDate', kind: 'date', more: true, name: T('It applies from', 'Vale dal'), none: T('always', 'sempre'), hint: T('For example 31/01/2027. Empty: always.', 'Per esempio 31/01/2027. Vuoto: sempre.') },
    { key: 'toDate', kind: 'date', more: true, name: T('It applies until', 'Vale fino al'), none: T('always', 'sempre'), hint: T('For example 31/01/2027. Empty: always.', 'Per esempio 31/01/2027. Vuoto: sempre.') },
    { key: 'minMinutes', kind: 'number', more: true, max: 1440, empty: 0, name: T('Minimum length', 'Durata minima'), none: T('any', 'qualsiasi'), unit: 'min' },
    { key: 'maxMinutes', kind: 'number', more: true, max: 1440, empty: 0, name: T('Maximum length', 'Durata massima'), none: T('any', 'qualsiasi'), unit: 'min' },
    { key: 'before', kind: 'number', more: true, max: 120, empty: null, name: T('Extra minutes before', 'Minuti in più prima'), none: asSettings, unit: 'min' },
    { key: 'after', kind: 'number', more: true, max: 240, empty: null, name: T('Extra minutes after', 'Minuti in più dopo'), none: asSettings, unit: 'min' },
    { key: 'folder', kind: 'text', more: true, length: 200, name: T('Subfolder', 'Sottocartella'), none: T('none', 'nessuna'), hint: T('For example: Series/Montalbano', 'Per esempio: Serie/Montalbano') },
    { key: 'fileName', kind: 'text', more: true, length: 120, name: T('File name', 'Nome dei file'), none: T('date-time-channel-programme', 'data-ora-canale-trasmissione'), hint: T('You can use {title}, {channel}, {date} and {time}.', 'Puoi usare {title}, {channel}, {date} e {time}.') },
    { key: 'limit', kind: 'number', more: true, max: 10000, empty: 0, name: T('Stop after', 'Fermati dopo'), none: T('never', 'mai'), unit: T('recordings', 'registrazioni') },
    { key: 'priority', kind: 'choice', number: true, more: true, name: T('If the provider has no free connections', 'Se il fornitore non ha collegamenti liberi'), first: 1, options: [[2, T('this rule goes first', 'questa regola passa davanti')], [1, T('first come, first served', 'vale chi è arrivato prima')], [0, T('this rule gives way', 'questa regola lascia il posto')]] },
  ];

  const groupName = (g) => T('Group: ', 'Gruppo: ') + g.join(' › ');
  const chosen = (r) => [
    ...(r.groups || []).map((group) => ({ key: 'g ' + group.join('\n'), name: groupName(group), group })),
    ...(r.channelIds || []).map((id, i) => ({ key: id, name: (r.channelNames || [])[i] || id, id })),
  ];
  /// The value of a field, to show.
  function shown(f, r) {
    const v = r[f.key];
    if (f.kind === 'flag') return v ? T('yes', 'sì') : 'no';
    if (f.kind === 'days') return (v || []).length ? v.map((d) => days[d - 1]).join(', ') : f.none;
    if (f.kind === 'places') return chosen(r).map((p) => p.name).join(', ') || f.none;
    if (f.kind === 'choice') {
      const now = v === undefined || v === null ? f.first : v, o = f.options.find((x) => x[0] === now);
      return o ? o[1] : String(now);
    }
    const text = kinds[f.kind].write(v, true);
    return !text || (f.kind === 'number' && v === f.empty) ? f.none : text + (f.unit ? ' ' + f.unit : '');
  }

  return {
    days, fields, shown, chosen,
    fresh: () => ({ text: '', match: 'contains', days: [], channelIds: [], channelNames: [], groups: [], keep: 0, enabled: true }),
    /// The text of a value to edit; [line]: on a single line.
    write: (f, r, line) => (f.kind === 'number' && r[f.key] === f.empty ? '' : kinds[f.kind].write(r[f.key], line)),
    read: (f, text) => kinds[f.kind].read(text, f),
    /// Everything that can be chosen: the groups with their subgroups, then the channels.
    places(channels) {
      const groups = new Map();
      for (const c of channels) for (let i = 1; i <= (c.group || []).length; i++) { const group = c.group.slice(0, i), key = 'g ' + group.join('\n'); if (!groups.has(key)) groups.set(key, { key, name: groupName(group), group }); }
      return [...groups.values(), ...channels.filter((c) => !c.again).map((c) => ({ key: c.id, name: c.name, text: (c.group || []).join(' › '), id: c.id }))];
    },
    choose(r, list) {
      r.groups = list.filter((p) => p.group).map((p) => p.group);
      const own = list.filter((p) => p.id);
      r.channelIds = own.map((p) => p.id);
      r.channelNames = own.map((p) => p.name);
      // What an older client reads in their place.
      delete r.channelId;
      delete r.channel;
    },
  };
})();
