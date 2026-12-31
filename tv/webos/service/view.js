// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Che cosa si vede di una lista e in che ordine: gruppi nascosti, ordine dei
// gruppi e dei canali, numeri LCN o
// scritti a mano. La lista originale non cambia mai.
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
  // Canali nascosti uno per uno.
  if (strings(raw.off).length) out.off = strings(raw.off);
  // Gruppi che c'erano quando si è scelto di non mostrare da soli quelli nuovi.
  if (Array.isArray(raw.known)) out.known = strings(raw.known);
  const numbers = {};
  if (raw.numbers && typeof raw.numbers === 'object') for (const id of Object.keys(raw.numbers)) if (/^[0-9a-f]{16}$/.test(id) && Number.isInteger(raw.numbers[id]) && raw.numbers[id] > 0) numbers[id] = raw.numbers[id];
  if (Object.keys(numbers).length) out.numbers = numbers;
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

/** Gruppi di una lista, nell'ordine scelto: `[{ name, own, entries, shown }]`. */
function groupsOf(entries, view) {
  const v = view || {}, all = new Map(), hidden = new Set(v.hidden), known = v.known && new Set(v.known);
  for (const e of entries) { if (!all.has(e.group)) all.set(e.group, []); all.get(e.group).push(e); }
  // Dove sono finiti i gruppi della lista dopo le regole. Uno solo rinominato
  // resta com'era, nascosto o conosciuto; uno sparso tra più gruppi non conta.
  const went = new Map();
  for (const e of entries) if (e.own !== undefined) went.set(e.own, went.has(e.own) && went.get(e.own) !== e.group ? null : e.group);
  const before = new Map();
  for (const [own, name] of went) if (name !== null && own !== name) before.set(name, (before.get(name) || []).concat(own));
  return ordered([...all.keys()], v.groups).map((name) => {
    const own = before.get(name) || [], was = own.length && !went.has(name) ? own : [];
    return { name, own, entries: all.get(name), shown: !hidden.has(name) && !(was.length && was.every((n) => hidden.has(n))) && (!known || known.has(name) || own.some((n) => known.has(n))) };
  });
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

/** Identificativi di un canale e delle sue versioni. */
const idsOf = (entry) => (entry.variants || [entry]).map((e) => e.id);

/**
 * Dà la funzione che numera i canali di una lista. Vince il numero scritto a
 * mano, che un altro canale non può avere; in ordine LCN un numero della lista
 * non copre un LCN.
 */
function numbering(view, table) {
  const own = (view && view.numbers) || {}, taken = new Set(Object.keys(own).map((id) => own[id]));
  return (entry) => {
    const id = idsOf(entry).find((x) => own[x]);
    if (id) return { number: own[id], lcn: true };
    const n = table ? table.of(entry.name, entry.tvgId) : null;
    if (n !== null) return { number: taken.has(n) ? null : n, lcn: true };
    return { number: taken.has(entry.number) || (table && table.numbers.has(entry.number)) ? null : entry.number, lcn: false };
  };
}

/** Il canale è stato nascosto da solo, non col suo gruppo. */
function hides(view) {
  const off = new Set(view && view.off);
  return (entry) => off.size > 0 && idsOf(entry).some((id) => off.has(id));
}

/**
 * «Tutti» di una lista: ogni canale una volta sola, per numero; chi non ha un
 * numero resta in fondo, nell'ordine della lista. `items`: `{ at, key, number }`
 * con la posizione del canale, chi è (lo stesso in gruppi diversi ha la stessa
 * chiave) e il suo numero, o `null`. Dà gli elenchi delle posizioni di ogni
 * canale. Stesse regole di `allInOrder` in library_core.
 */
function everyChannel(items) {
  const all = new Map();
  for (const x of items) { const same = all.get(x.key); if (same) same.at.push(x.at); else all.set(x.key, { at: [x.at], number: x.number }); }
  const list = [...all.values()];
  return list.filter((x) => x.number !== null).sort((a, b) => a.number - b.number).concat(list.filter((x) => x.number === null)).map((x) => x.at);
}

module.exports = { everyChannel, idsOf, hides, cleanView, placed, shortest, groupsOf, baseOrder, channelsOf, numbering };
