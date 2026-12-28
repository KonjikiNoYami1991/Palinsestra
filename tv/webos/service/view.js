// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Che cosa si vede di una lista e in che ordine: gruppi nascosti, ordine dei
// gruppi e dei canali, numeri LCN. La lista originale non cambia mai.
//
// Un ordine è l'elenco delle sole voci che l'utente ha portato in testa, fino
// all'ultima che ha toccato: il resto segue l'ordine della lista. Così anche in
// una lista enorme si salva poco, e le voci nuove finiscono in fondo da sole.
'use strict';
const { isLcn } = require('./lcn');

const strings = (v) => (Array.isArray(v) ? v.filter((x) => typeof x === 'string') : []);

/** Tiene solo ciò che si conosce di una vista salvata; `null` se è vuota. */
function cleanView(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const out = {};
  if (strings(raw.hidden).length) out.hidden = strings(raw.hidden);
  if (strings(raw.groups).length) out.groups = strings(raw.groups);
  if (isLcn(raw.sort)) out.sort = raw.sort;
  const channels = {};
  if (raw.channels && typeof raw.channels === 'object') for (const g of Object.keys(raw.channels)) if (strings(raw.channels[g]).length) channels['$' + g.replace(/^\$/, '')] = strings(raw.channels[g]);
  if (Object.keys(channels).length) out.channels = channels;
  return Object.keys(out).length ? out : null;
}

/** `keys` con in testa quelle di `first` che esistono ancora. */
function ordered(keys, first) {
  if (!first || !first.length) return keys;
  const there = new Set(keys), head = first.filter((k) => there.delete(k));
  return head.concat(keys.filter((k) => there.has(k)));
}

/** Nuovo inizio dell'ordine con `key` al posto `to` (-1 = in fondo). */
function placed(keys, first, key, to) {
  const now = ordered(keys, first).slice(), from = now.indexOf(key);
  if (from < 0) return first || [];
  const end = to < 0 ? now.length - 1 : Math.min(to, now.length - 1);
  now.splice(from, 1);
  now.splice(end, 0, key);
  const kept = (first || []).filter((k) => now.includes(k)).length;
  return now.slice(0, Math.max(kept, from, end) + 1);
}

/** Come [placed], ma tiene il meno possibile: ciò che resta è già in ordine. */
function shortest(keys, first) {
  let n = first.length;
  const rest = (size) => { const head = new Set(first.slice(0, size)); return keys.filter((k) => !head.has(k)); };
  while (n > 0 && rest(n - 1)[0] === first[n - 1]) n--;
  return first.slice(0, n);
}

/** Gruppi di una lista, nell'ordine scelto: `[{ name, entries, shown }]`. */
function groupsOf(entries, view) {
  const v = view || {}, all = new Map(), hidden = new Set(v.hidden);
  for (const e of entries) { if (!all.has(e.group)) all.set(e.group, []); all.get(e.group).push(e); }
  return ordered([...all.keys()], v.groups).map((name) => ({ name, entries: all.get(name), shown: !hidden.has(name) }));
}

/** Canali di un gruppo nell'ordine di partenza: per LCN, o della lista se `table` è nullo. */
function baseOrder(entries, table) {
  if (!table) return entries;
  const known = entries.map((e, i) => [table.of(e.name, e.tvgId), i, e]);
  return known.filter((x) => x[0] !== null).sort((a, b) => a[0] - b[0] || a[1] - b[1]).concat(known.filter((x) => x[0] === null)).map((x) => x[2]);
}

/** Canali di un gruppo nell'ordine scelto. */
function channelsOf(group, view, table) {
  const base = baseOrder(group.entries, table), first = view && view.channels && view.channels['$' + group.name];
  if (!first) return base;
  const byId = new Map(base.map((e) => [e.id, e]));
  // Chi era stato ordinato prima può essere ora la variante di un altro.
  const head = new Map();
  for (const e of base) if (e.variants) for (const v of e.variants) head.set(v.id, e.id);
  return ordered(base.map((e) => e.id), [...new Set(first.map((id) => head.get(id) || id))]).map((id) => byId.get(id));
}

/** Numero di un canale. In ordine LCN un numero della lista non copre un LCN. */
function numberOf(entry, table) {
  if (!table) return { number: entry.number, lcn: false };
  const n = table.of(entry.name, entry.tvgId);
  if (n !== null) return { number: n, lcn: true };
  return { number: table.numbers.has(entry.number) ? null : entry.number, lcn: false };
}

module.exports = { cleanView, placed, shortest, groupsOf, baseOrder, channelsOf, numberOf };
