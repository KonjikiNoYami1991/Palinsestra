// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// What is seen of a list and in what order: hidden groups, order of the groups and channels, LCN
// numbers or
// numbers written by hand. The original list never changes.
//
// An order is the list of only the entries the user brought to the front, up to the last one
// touched: the rest follows the list's order. This way even in a huge list little is saved, and new
// entries end up at the bottom by themselves.
'use strict';
const { isLcn } = require('./lcn');

const strings = (v) => (Array.isArray(v) ? v.filter((x) => typeof x === 'string') : []);

/** Keeps only what is known of a saved view; `null` if it is empty. */
function cleanView(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const out = {};
  if (strings(raw.hidden).length) out.hidden = strings(raw.hidden);
  if (strings(raw.groups).length) out.groups = strings(raw.groups);
  if (isLcn(raw.sort)) out.sort = raw.sort;
  const channels = {};
  if (raw.channels && typeof raw.channels === 'object') for (const g of Object.keys(raw.channels)) if (strings(raw.channels[g]).length) channels['$' + g.replace(/^\$/, '')] = strings(raw.channels[g]);
  if (Object.keys(channels).length) out.channels = channels;
  // Channels hidden one by one.
  if (strings(raw.off).length) out.off = strings(raw.off);
  // Just added: nothing is seen until someone chooses what to import (see imports.js).
  if (raw.pending === true) out.pending = true;
  // Groups that were there when it was chosen not to show new ones automatically.
  if (Array.isArray(raw.known)) out.known = strings(raw.known);
  const numbers = {};
  if (raw.numbers && typeof raw.numbers === 'object') for (const id of Object.keys(raw.numbers)) if (/^[0-9a-f]{16}$/.test(id) && Number.isInteger(raw.numbers[id]) && raw.numbers[id] > 0) numbers[id] = raw.numbers[id];
  if (Object.keys(numbers).length) out.numbers = numbers;
  return Object.keys(out).length ? out : null;
}

/** `keys` with those of `first` that still exist at the front. */
function ordered(keys, first) {
  if (!first || !first.length) return keys;
  const there = new Set(keys), head = first.filter((k) => there.delete(k));
  return head.concat(keys.filter((k) => there.has(k)));
}

/** New beginning of the order with `key` at place `to` (-1 = at the end). */
function placed(keys, first, key, to) {
  const now = ordered(keys, first).slice(), from = now.indexOf(key);
  if (from < 0) return first || [];
  const end = to < 0 ? now.length - 1 : Math.min(to, now.length - 1);
  now.splice(from, 1);
  now.splice(end, 0, key);
  const kept = (first || []).filter((k) => now.includes(k)).length;
  return now.slice(0, Math.max(kept, from, end) + 1);
}

/** Like [placed], but keeps as little as possible: what is left is already in order. */
function shortest(keys, first) {
  let n = first.length;
  const rest = (size) => { const head = new Set(first.slice(0, size)); return keys.filter((k) => !head.has(k)); };
  while (n > 0 && rest(n - 1)[0] === first[n - 1]) n--;
  return first.slice(0, n);
}

/** Groups of a list, in the chosen order: `[{ name, own, entries, shown }]`. */
function groupsOf(entries, view) {
  const v = view || {}, all = new Map(), hidden = new Set(v.hidden), known = v.known && new Set(v.known);
  for (const e of entries) { if (!all.has(e.group)) all.set(e.group, []); all.get(e.group).push(e); }
  // Where the list's groups ended up after the rules. A single renamed one stays as it was, hidden
  // or known; one scattered among several groups does not count.
  const went = new Map();
  for (const e of entries) if (e.own !== undefined) went.set(e.own, went.has(e.own) && went.get(e.own) !== e.group ? null : e.group);
  const before = new Map();
  for (const [own, name] of went) if (name !== null && own !== name) before.set(name, (before.get(name) || []).concat(own));
  return ordered([...all.keys()], v.groups).map((name) => {
    const own = before.get(name) || [], was = own.length && !went.has(name) ? own : [];
    return { name, own, entries: all.get(name), shown: !v.pending && !hidden.has(name) && !(was.length && was.every((n) => hidden.has(n))) && (!known || known.has(name) || own.some((n) => known.has(n))) };
  });
}

/** Channels of a group in the starting order: by LCN, or the list's if `table` is null. */
function baseOrder(entries, table) {
  if (!table) return entries;
  const known = entries.map((e, i) => [table.of(e.name, e.tvgId), i, e]);
  return known.filter((x) => x[0] !== null).sort((a, b) => a[0] - b[0] || a[1] - b[1]).concat(known.filter((x) => x[0] === null)).map((x) => x[2]);
}

/** Channels of a group in the chosen order. */
function channelsOf(group, view, table) {
  const base = baseOrder(group.entries, table), first = view && view.channels && view.channels['$' + group.name];
  if (!first) return base;
  const byId = new Map(base.map((e) => [e.id, e]));
  // One that was ordered before may now be another one's variant.
  const head = new Map();
  for (const e of base) if (e.variants) for (const v of e.variants) head.set(v.id, e.id);
  return ordered(base.map((e) => e.id), [...new Set(first.map((id) => head.get(id) || id))]).map((id) => byId.get(id));
}

/** Identifiers of a channel and of its versions. */
const idsOf = (entry) => (entry.variants || [entry]).map((e) => e.id);

/**
 * Gives the function that numbers the channels of a list. The number written by
 * hand wins, and no other channel can have it; in LCN order a number from the
 * list does not cover an LCN.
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

/** The channel was hidden on its own, not with its group. */
function hides(view) {
  const off = new Set(view && view.off);
  return (entry) => off.size > 0 && idsOf(entry).some((id) => off.has(id));
}

/**
 * A list's "All": every channel only once, by number; whoever has no number
 * stays at the end, in the list's order. `items`: `{ at, key, number }` with the
 * channel's position, who it is (the same one in different groups has the same
 * key) and its number, or `null`. It gives the lists of positions of each
 * channel. Same rules as `allInOrder` in library_core.
 */
function everyChannel(items) {
  const all = new Map();
  for (const x of items) { const same = all.get(x.key); if (same) same.at.push(x.at); else all.set(x.key, { at: [x.at], number: x.number }); }
  const list = [...all.values()];
  return list.filter((x) => x.number !== null).sort((a, b) => a.number - b.number).concat(list.filter((x) => x.number === null)).map((x) => x.at);
}

module.exports = { everyChannel, idsOf, hides, cleanView, placed, shortest, groupsOf, baseOrder, channelsOf, numbering };
