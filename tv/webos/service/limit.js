// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Data saving: leaves in a main HLS playlist only the qualities within a limit, for the TV's player,
// which has no way to be told. Same rules as `limitHls` in packages/stream_core/lib/src/hls.dart:
// every new case goes into packages/stream_core/test/hls_limits.json.
'use strict';

const attributes = (line) => {
  const out = {}, slot = /([A-Z0-9-]+)=("[^"]*"|[^,]*)/g;
  for (let m; (m = slot.exec(line.slice(line.indexOf(':') + 1)));) out[m[1]] = m[2].replace(/"/g, '').trim();
  return out;
};

/** Height the quality is worth: a film in 1280×536 is a 720. Without it, a guess from the bandwidth. */
function level(a, bandwidth) {
  const size = /^(\d+)x(\d+)$/i.exec(a.RESOLUTION || '');
  if (size) return Math.max(Number(size[2]), Math.floor(Number(size[1]) * 9 / 16));
  return bandwidth <= 1200000 ? 360 : bandwidth <= 2200000 ? 480 : bandwidth <= 4500000 ? 720 : 1080;
}

const SOUND = /^(mp4a|ac-3|ec-3|ac-4|opus|flac|mp3)/i;
const onlySound = (a) => !a.RESOLUTION && !!a.CODECS && a.CODECS.split(',').every((c) => SOUND.test(c.trim()));

/**
 * `{ text, choices }`: the playlist with the qualities up to `max` (0 = only the lightest; if none
 * is within it, the lightest), and how many there were. Without a choice to make the text is as it was.
 */
function limited(text, max) {
  const lines = text.split('\n'), found = [];
  for (let i = 0; i < lines.length; i++) {
    if (!lines[i].startsWith('#EXT-X-STREAM-INF:')) continue;
    let at = i + 1;
    while (at < lines.length && (!lines[at].trim() || lines[at].startsWith('#'))) at++;
    if (at >= lines.length) break;
    const a = attributes(lines[i]), bandwidth = Number(a.BANDWIDTH) || 0;
    found.push({ from: i, to: at, bandwidth, level: level(a, bandwidth), sound: onlySound(a) });
  }
  const video = found.filter((v) => !v.sound);
  if (video.length < 2) return { text, choices: video.length };
  const within = max ? video.filter((v) => v.level <= max) : [];
  const light = video.reduce((a, b) => (b.level < a.level || (b.level === a.level && b.bandwidth < a.bandwidth) ? b : a));
  const keep = new Set(within.length ? within : [light]), gone = new Set();
  for (const v of found) if (!keep.has(v)) { gone.add(v.from); gone.add(v.to); }
  return { text: lines.filter((l, i) => !gone.has(i)).join('\n'), choices: video.length };
}

/** From the page or from outside: a height, 0 for the lightest, `null` = off. */
const cleanMax = (raw) => (raw === 0 || raw === 480 || raw === 720 ? raw : null);

module.exports = { limited, cleanMax };
