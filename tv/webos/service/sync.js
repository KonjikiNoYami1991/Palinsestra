// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Le liste come le raccontano i dispositivi che si tengono uguali: vedi
// packages/library_core/lib/src/list_sync.dart. I canali non si indicano col
// loro identificativo, diverso su ogni dispositivo, ma con nome e numero di
// copia (`nome\nN`), dentro il loro gruppo.
'use strict';
const crypto = require('crypto');

const channelId = (list, group, name, n) => crypto.createHash('sha1').update(list + '\n' + group + '\n' + name + '\n' + n).digest('hex').slice(0, 16);

/** `entriesOf(id)`: i canali già letti di una lista, se ci sono. */
function records(lists, entriesOf) {
  return lists.map((l) => {
    const v = l.view || {}, entries = entriesOf(l.id);
    const out = {
      id: l.id, name: l.name, enabled: !l.off, guide: l.guide || '', sort: v.sort || 'list', hidden: (v.hidden || []).slice().sort(), groups: v.groups || [],
      link: l.type === 'xtream' ? { type: 'xtream', server: l.server, username: l.username, password: l.password } : { type: 'm3u', url: l.url },
    };
    if (!v.channels) out.channels = {};
    else if (entries && entries.length) {
      const names = new Map();
      for (const e of entries) for (const x of e.variants || [e]) names.set(x.id, x.name + '\n' + (x.copy || 0));
      out.channels = {};
      for (const slot of Object.keys(v.channels)) {
        const known = v.channels[slot].filter((id) => names.has(id)).map((id) => names.get(id));
        if (known.length) out.channels[slot.slice(1)] = known;
      }
    } // altrimenti non si sa ancora, e si tace
    return out;
  });
}

/** La lista `old` (assente: una nuova) con i campi di `r`, ancora da controllare. */
function patched(old, r) {
  const out = Object.assign({ id: r.id }, old), view = Object.assign({}, out.view);
  if (r.link) {
    for (const k of ['url', 'server', 'username', 'password']) delete out[k];
    for (const k of ['type', 'url', 'server', 'username', 'password']) if (r.link[k] !== undefined) out[k] = r.link[k];
  }
  for (const k of ['name', 'guide']) if (typeof r[k] === 'string') out[k] = r[k];
  if (typeof r.enabled === 'boolean') out.off = !r.enabled;
  for (const k of ['sort', 'hidden', 'groups']) if (r[k] !== undefined && r[k] !== null) view[k] = r[k];
  if (r.channels && typeof r.channels === 'object') {
    view.channels = {};
    for (const group of Object.keys(r.channels)) {
      view.channels['$' + group] = (Array.isArray(r.channels[group]) ? r.channels[group] : []).map((c) => { const at = String(c).lastIndexOf('\n'); return channelId(out.id, group, String(c).slice(0, at), Number(String(c).slice(at + 1)) || 0); });
    }
  }
  return Object.assign(out, { view });
}

module.exports = { channelId, records, patched };
