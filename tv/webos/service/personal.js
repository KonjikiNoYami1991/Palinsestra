// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// What belongs to the viewer and not to the lists: favourites, reminders, films begun and watched,
// "My list". Same requests as the server's `/sync` and `/viewing` (shared_state.dart, viewing.dart).
// The page on the TV keeps it, as it does the lists: see tv/webos/app/host.js.
'use strict';

const DAY = 86400000, MAX_VIEWED = 500, PARTS = ['entries', 'list'];
const object = (v) => (v && typeof v === 'object' && !Array.isArray(v) ? v : {});
const isText = (v) => typeof v === 'string' && v.length <= 2000, isInt = (v) => Number.isInteger(v) && v >= 0, isNumber = (v) => typeof v === 'number', isBool = (v) => typeof v === 'boolean';
const FIELDS = {
  kind: (v) => v === 'movie' || v === 'series', id: isText, title: isText, seriesId: isText, seriesName: isText, season: isInt, number: isInt, poster: isText, category: isText, format: isText,
  position: isInt, duration: isInt, year: isInt, rating: isNumber, watched: isBool, removed: isBool, at: isText,
};

/** Keeps only what is known of the favourites and reminders. */
function cleanState(raw) {
  const favorites = {}, reminders = {}, from = object(raw);
  for (const name of Object.keys(object(from.favorites))) if (Array.isArray(from.favorites[name])) favorites[name] = [...new Set(from.favorites[name].filter(isText))];
  for (const key of Object.keys(object(from.reminders))) {
    const r = object(from.reminders[key]);
    // Those of yesterday are of no more use.
    if (Date.parse(r.stop || r.start) > Date.now() - DAY) reminders[key] = r;
  }
  return { favorites, reminders, series: {} };
}

class Personal {
  constructor() {
    this.given = false;  // the page has already said what it keeps
    this.rev = 0;
    this.state = cleanState(null);
    this.who = {};       // favourite → [tvg-id and name, plain name], to find it again if the list changes
    this.viewed = { entries: new Map(), list: new Map() };
  }

  /** What the page keeps, at the first request only: afterwards the service knows more. */
  set(raw) {
    if (this.given || !raw || typeof raw !== 'object') return;
    this.given = true;
    const s = object(raw.sync);
    this.rev = isInt(s.rev) ? s.rev : 0;
    this.state = cleanState(s.state);
    for (const id of Object.keys(object(s.who))) if (Array.isArray(s.who[id])) this.who[id] = s.who[id].map(String);
    this.merge(object(raw.viewing));
  }

  /** To be kept: favourites and reminders. */
  sync() { return { rev: this.rev, state: this.state, who: this.who }; }

  viewing() { return { entries: [...this.viewed.entries.values()], list: [...this.viewed.list.values()] }; }

  /** New favourites and reminders; false if `rev` is no longer the latest. `whoIs(id)`: see `who`. */
  save(rev, state, whoIs) {
    if (rev !== this.rev) return false;
    this.state = cleanState(state);
    this.rev++;
    const who = {};
    for (const name of Object.keys(this.state.favorites)) for (const id of this.state.favorites[name]) { const w = whoIs(id) || this.who[id]; if (w) who[id] = w; }
    this.who = who;
    return true;
  }

  isFavorite(id) { return Object.keys(this.state.favorites).some((n) => this.state.favorites[n].includes(id)); }

  /** Each entry has its own time, and the most recent wins; a removed one stays as `removed`. */
  merge(changes) {
    for (const part of PARTS) {
      const all = this.viewed[part];
      for (const raw of Array.isArray(changes[part]) ? changes[part] : []) {
        const v = {};
        for (const k of Object.keys(FIELDS)) if (raw && FIELDS[k](raw[k])) v[k] = raw[k];
        if (!v.kind || !v.id || !(Date.parse(v.at) > 0)) continue;
        // A clock running ahead must not win for ever.
        const at = Math.min(Date.parse(v.at), Date.now() + 1000), key = v.kind + '/' + v.id, old = all.get(key);
        if (old && Date.parse(old.at) >= at) continue;
        v.at = new Date(at).toISOString();
        all.set(key, v);
      }
      if (all.size > MAX_VIEWED) for (const [key] of [...all].sort((a, b) => Date.parse(a[1].at) - Date.parse(b[1].at)).slice(0, all.size - MAX_VIEWED)) all.delete(key);
    }
  }
}

module.exports = { Personal };
