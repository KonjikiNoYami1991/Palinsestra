// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Catch-up (replay): same rules as packages/library_core/lib/src/catchup.dart, with which it shares
// the examples (test/catchup.json): the two must be changed together.
'use strict';

const DEFAULT_DAYS = 7;
const MODES = { default: 'standard', append: 'append', shift: 'shift', timeshift: 'shift', flussonic: 'flussonic', 'flussonic-hls': 'flussonic', 'flussonic-ts': 'flussonicTs', fs: 'flussonicTs', xc: 'xtream', vod: 'vod' };

/** What the attributes of an entry (`own`) and of the header say, or `null`. */
function catchupOf(own, header) {
  const read = (k) => ((own[k] || '').trim() || ((header || {})[k] || '').trim() || null);
  const source = read('catchup-source'), raw = read('catchup'), known = raw && raw.toLowerCase();
  // Only the template, without a mode: it counts as "default".
  const mode = known ? (Object.prototype.hasOwnProperty.call(MODES, known) ? MODES[known] : null) : source ? 'standard' : null;
  if (!mode || (!source && (mode === 'standard' || mode === 'append' || mode === 'vod'))) return null;
  const days = /^\d+$/.test(read('catchup-days') || read('timeshift') || read('tvg-rec') || '') ? Number(read('catchup-days') || read('timeshift') || read('tvg-rec')) : 0;
  const out = { mode, days: days > 0 ? days : DEFAULT_DAYS }, hours = Number(read('catchup-correction'));
  if (source) out.source = source;
  if (hours) out.correction = Math.round(hours * 3600);
  return out;
}

/** It has already begun and is no older than the archive. Times in milliseconds. */
const canReplay = (info, start, now) => start < now && start > now - info.days * 86400000;

const FLUSSONIC = /^(https?:\/\/[^/?#]+)\/(.+)\/([^/?#]*?)(mpegts|\.m3u8)(\?.*)?$/i;
const XTREAM = /^(https?:\/\/[^/?#]+)\/(?:live\/)?([^/?#]+)\/([^/?#]+)\/(\d+)(\.[a-z0-9]+)?$/i;

function template(live, info) {
  switch (info.mode) {
    case 'append': return live + info.source;
    case 'shift': return live + (live.includes('?') ? '&' : '?') + 'utc={utc}&lutc={lutc}';
    case 'flussonic': case 'flussonicTs': {
      const m = FLUSSONIC.exec(live);
      if (!m) return null;
      const base = m[1] + '/' + m[2], query = m[5] || '';
      return info.mode === 'flussonicTs' || m[4].toLowerCase() === 'mpegts' ? base + '/timeshift_abs-{utc}.ts' + query : base + '/' + (m[3] || 'index') + '-{utc}-{duration}.m3u8' + query;
    }
    case 'xtream': {
      const m = XTREAM.exec(live);
      return m && m[1] + '/timeshift/' + m[2] + '/' + m[3] + '/{duration:60}/{Y}-{m}-{d}:{H}-{M}/' + m[4] + (m[5] || '.ts');
    }
    default: return info.source;
  }
}

const two = (n) => String(n).padStart(2, '0');
const PARTS = { Y: (t) => String(t.getUTCFullYear()).padStart(4, '0'), m: (t) => two(t.getUTCMonth() + 1), d: (t) => two(t.getUTCDate()), H: (t) => two(t.getUTCHours()), M: (t) => two(t.getUTCMinutes()), S: (t) => two(t.getUTCSeconds()) };

/** Replaces the placeholders; the unknown ones stay as they are. Times in seconds. */
function fill(text, start, end, now) {
  const divided = (seconds, by) => String(Math.trunc(seconds / (Number(by) > 0 ? Math.trunc(Number(by)) || 1 : 1)));
  return text.replace(/\$?\{([a-z-]+)(?::([^}]*))?\}/gi, (all, name, arg) => {
    const time = { utc: start, start, utcend: end, end, lutc: now, now, timestamp: now };
    if (Object.prototype.hasOwnProperty.call(time, name)) return arg ? arg.replace(/[YmdHMS]/g, (x) => PARTS[x](new Date(time[name] * 1000))) : String(time[name]);
    if (name === 'duration') return divided(end - start, arg);
    if (name === 'offset') return divided(now - start, arg);
    return PARTS[name] && arg === undefined ? PARTS[name](new Date(start * 1000)) : all;
  });
}

/** Address of the programme from `start` to `end` (Unix seconds), or `null` if it cannot be built. */
function catchupUrl(live, info, start, end, now) {
  const text = template(live, info), move = info.correction || 0;
  return text && fill(text, start + move, end + move, now);
}

module.exports = { catchupOf, canReplay, catchupUrl, DEFAULT_DAYS };
