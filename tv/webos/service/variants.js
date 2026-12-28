// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Lo stesso canale presente più volte (SD, HD, riserva, liste diverse) si vede
// una volta sola, con le sue varianti. Stesse regole di LibraryBuilder in
// library_core: dentro un gruppo si uniscono le voci con lo stesso `tvg-id` e
// un nome equivalente, o con lo stesso nome se i `tvg-id` non dicono altro.
// Regionali, `+1` e canali numerati restano separati.
'use strict';
const { nameKey, identityKey } = require('./lcn');
const { geoBlocked } = require('./marks');

/** Unisce le voci di ogni gruppo: `[[prima, altra, …], …]`, in ordine. */
function sets(entries) {
  const up = entries.map((e, i) => i), ids = entries.map((e) => (e.tvgId ? e.tvgId.toLowerCase() : ''));
  const find = (i) => { while (up[i] !== i) i = up[i] = up[up[i]]; return i; };
  const unite = (a, b) => {
    const x = find(a), y = find(b), low = Math.min(x, y);
    if (x === y || (ids[x] && ids[y] && ids[x] !== ids[y])) return;
    ids[low] = ids[x] || ids[y];
    up[Math.max(x, y)] = low;
  };
  const first = new Map();
  const meet = (key, i) => { if (first.has(key)) unite(i, first.get(key)); else first.set(key, i); };
  entries.forEach((e, i) => {
    if (ids[i]) meet('i' + e.group + '\n' + e.tvgId.toLowerCase() + '\n' + e.same, i);
    meet('n' + e.group + '\n' + e.plain, i);
  });
  const out = new Map();
  entries.forEach((e, i) => { const r = find(i); if (out.has(r)) out.get(r).push(e); else out.set(r, [e]); });
  return [...out.values()];
}

/** Prima ciò che si vede da ovunque, poi ciò che è bloccato per Paese. */
const freeFirst = (all, nameOf) => all.filter((x) => !geoBlocked(nameOf(x))).concat(all.filter((x) => geoBlocked(nameOf(x))));

/** Voci di una lista senza doppioni: le altre stanno in `variants` della prima. */
function merged(entries) {
  for (const e of entries) { e.plain = nameKey(e.name); e.same = e.tvgId ? identityKey(e.name) : ''; }
  return sets(entries).map((found) => {
    const all = freeFirst(found, (e) => e.name);
    if (all.length > 1) {
      all[0].variants = all;
      const known = !all[0].tvgId && all.find((e) => e.tvgId);
      if (known) { all[0].tvgId = known.tvgId; all[0].same = known.same; }
    }
    return all[0];
  });
}

/** Chi è il canale, con certezza, anche in un altro gruppo; vuoto se non si sa. */
const certain = (e) => (e.tvgId ? e.tvgId.toLowerCase() + '\n' + identityKey(e.name) : '');

module.exports = { sets, freeFirst, merged, certain };
