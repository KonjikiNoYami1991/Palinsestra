// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The same channel present several times (SD, HD, backup, different lists) is seen only once, with
// its variants. Same rules as LibraryBuilder in library_core: within a group, entries are joined if
// they have the same `tvg-id` and an equivalent name, or the same name if the `tvg-id`s do not say
// otherwise. Regional ones, `+1` and numbered channels stay separate.
'use strict';
const { nameKey, identityKey } = require('./lcn');
const { geoBlocked } = require('./marks');

/** Joins the entries of each group: `[[first, other, …], …]`, in order. */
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

/** First what can be seen from anywhere, then what is blocked by country. */
const freeFirst = (all, nameOf) => all.filter((x) => !geoBlocked(nameOf(x))).concat(all.filter((x) => geoBlocked(nameOf(x))));

/** Entries of a list without duplicates: the others are in the first one's `variants`. */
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

/** Who the channel is, with certainty, in another group too; empty if unknown. */
const certain = (e) => (e.tvgId ? e.tvgId.toLowerCase() + '\n' + identityKey(e.name) : '');

module.exports = { sets, freeFirst, merged, certain };
