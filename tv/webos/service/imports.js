// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Choosing what to import from a list, before or after adding it. Same requests, answers and rules
// as the app and the server (import_drafts.dart, import_choice.dart): that is why the phone's page
// is the same. Here the groups are on one level only, and the choice becomes the list's view.
//
// The choice under way stays here, because a list can have tens of thousands of channels: whoever
// chooses only receives the rows on screen. Nothing changes until `choose`.
'use strict';
const crypto = require('crypto');
const { T } = require('./lang');
const { UserError } = require('./http');
const { clean } = require('./marks');
const { groupsOf, hides, idsOf } = require('./view');

const PAGE = 200, MOST = 5000, KEPT = 3;

const urlKey = (s) => { try { const u = new URL(s); u.hash = ''; return u.href; } catch (e) { return s; } };
const all = (entry) => entry.variants || [entry];

/** What the channels of the other lists look like, to recognise those already present. */
function known(others) {
  const out = { url: new Map(), id: new Map(), name: new Map() };
  const add = (map, key, e) => { if (key && !map.has(key)) map.set(key, e); };
  for (const { entries, view } of others) {
    const hidden = hides(view);
    for (const g of groupsOf(entries, view)) {
      if (!g.shown) continue;
      for (const e of g.entries) {
        if (hidden(e)) continue;
        for (const v of all(e)) { add(out.url, urlKey(v.url), e); add(out.id, (v.tvgId || '').toLowerCase(), e); }
        add(out.name, e.plain, e);
      }
    }
  }
  return out;
}

class Draft {
  constructor(list, entries, others, search) {
    const view = list.view || {}, hidden = hides(view), there = known(others);
    this.list = list.id;
    this.search = search;
    this.groups = groupsOf(entries, view);
    this.items = [];
    this.counts = { fresh: 0, present: 0, similar: 0 };
    this.groups.forEach((g, n) => {
      g.row = 'g' + n;
      g.items = g.entries.map((e) => {
        const item = { entry: e, group: g, row: 'c' + this.items.length, on: view.pending || (g.shown && !hidden(e)) };
        let match = null;
        for (const v of all(e)) match = match || there.url.get(urlKey(v.url)) || (v.tvgId && there.id.get(v.tvgId.toLowerCase())) || null;
        item.status = match ? 'present' : 'fresh';
        if (!match) {
          // Different `tvg-id`s on both sides = different channels.
          match = there.name.get(e.plain);
          if (match && !(e.tvgId && match.tvgId && e.tvgId.toLowerCase() !== match.tvgId.toLowerCase())) { item.status = 'similar'; item.like = match.name; }
        }
        this.counts[item.status]++;
        this.items.push(item);
        return item;
      });
    });
    this.fresh = !view.known;
    this.open = new Set();
    this.q = '';
    this.channels = false;
  }

  /** The rows on screen: groups with the open ones' channels, or what was found. */
  rows() {
    if (this.q) return this.channels ? this.search(this.items, this.q, (i) => i.entry.name) : this.search(this.groups, this.q, (g) => g.name || T('No group', 'Senza gruppo'));
    const out = [];
    for (const g of this.groups) { out.push(g); if (this.open.has(g)) out.push(...g.items); }
    return out;
  }

  static set(rows, on) { for (const r of rows) for (const i of r.items || [r]) i.on = on; }

  /** Carries out `do`, on row `row` or, without it, on everything listed. */
  change(data) {
    const on = data.on === true, wrong = () => new UserError(T('Invalid choice', 'Scelta non valida'));
    const find = (name) => this.groups.concat(this.items).find((r) => r.row === name);
    const row = data.row === undefined ? null : find(data.row), rows = row ? [row] : this.rows();
    if (row === undefined) throw wrong();
    switch (data.do) {
      case undefined: break;
      case 'pick': Draft.set(rows, on); break;
      case 'invert': for (const r of this.q ? rows : this.groups) for (const i of r.items || [r]) i.on = !i.on; break;
      case 'only': Draft.set(this.items, false); Draft.set(rows, true); break;
      case 'range': {
        // From the last ticked row up to this one, as they are listed now.
        const now = this.rows(), a = now.findIndex((r) => r.row === data.from), b = now.indexOf(row);
        if (a < 0 || b < 0) throw new UserError(T('The first of the range is no longer in the list', 'Il primo dell\'intervallo non è più in elenco'));
        Draft.set(now.slice(Math.min(a, b), Math.max(a, b) + 1), on);
        break;
      }
      case 'skip': Draft.set(this.items.filter((i) => i.status === 'present'), !on); break;
      case 'new': this.fresh = on; break;
      case 'open': if (!row || !row.items) throw wrong(); if (on) this.open.add(row); else this.open.delete(row); break;
      default: throw wrong();
    }
  }

  show(count) {
    const rows = this.rows(), picked = (g) => g.items.filter((i) => i.on).length;
    return Object.assign({
      selected: this.items.filter((i) => i.on).length, all: this.items.length, skip: this.counts.present > 0 && !this.items.some((i) => i.on && i.status === 'present'), new: this.fresh, total: rows.length,
      items: rows.slice(0, count).map((r) => {
        if (!r.items) return { row: r.row, name: clean(r.entry.name), depth: this.q ? 0 : 1, on: r.on, note: r.status === 'present' ? T('already present', 'già presente') : r.status === 'similar' ? T('similar to ', 'simile a ') + clean(r.like) : this.q ? r.group.name : '' };
        const n = picked(r);
        return { row: r.row, name: r.name || T('No group', 'Senza gruppo'), depth: 0, on: n === r.items.length ? true : n ? null : false, picked: n, count: r.items.length, open: this.open.has(r) };
      }),
    }, this.counts);
  }

  /** What changes in the list's `view` (`undefined` = no longer there). */
  view(view) {
    const hidden = new Set(view.hidden), groups = this.groups, here = new Set(), off = [];
    for (const i of this.items) for (const id of idsOf(i.entry)) here.add(id);
    for (const g of groups) {
      const some = g.items.some((i) => i.on);
      for (const name of [g.name, ...g.own]) if (some) hidden.delete(name); else hidden.add(name);
      if (some) for (const i of g.items) if (!i.on) off.push(...idsOf(i.entry));
    }
    return {
      hidden: [...hidden], off: (view.off || []).filter((id) => !here.has(id)).concat(off), pending: undefined,
      known: this.fresh ? undefined : [...new Set((view.known || []).concat(...groups.map((g) => [g.name, ...g.own])))],
    };
  }
}

class Imports {
  /** `search(rows, q, nameOf)`: the same search as the other lists. */
  constructor(search) { this.search = search; this.drafts = new Map(); }

  /** One request: without `draft` it starts from the saved choice, otherwise it goes on from there. */
  step(data, list, entries, others) {
    let id = data.draft, draft = id ? this.find(data) : null;
    if (!draft) {
      if (!entries.length) throw new UserError(T('This playlist cannot be read: update it or check the link', 'Questa playlist non si legge: aggiornala o controlla il link'));
      draft = new Draft(list, entries, others(), this.search);
      id = crypto.randomBytes(6).toString('hex');
    }
    this.drafts.delete(id);
    this.drafts.set(id, draft);
    if (this.drafts.size > KEPT) this.drafts.delete(this.drafts.keys().next().value);
    draft.q = typeof data.q === 'string' ? data.q.trim().slice(0, 200) : '';
    draft.channels = data.channels === true;
    // If the network hiccups the page sends the same request again.
    if (!data.op || data.op !== draft.last) draft.change(data);
    draft.last = data.op;
    return Object.assign({ draft: id }, draft.show(Math.max(PAGE, Math.min(MOST, Number(data.count) || 0))));
  }

  find(data) {
    const draft = this.drafts.get(String(data.draft));
    if (!draft || draft.list !== data.id) throw new UserError(T('This choice was left open for too long: open it again', 'Questa scelta è rimasta aperta troppo a lungo: riaprila'));
    return draft;
  }

  done(data) { this.drafts.delete(String(data.draft)); }
}

module.exports = { Imports };
