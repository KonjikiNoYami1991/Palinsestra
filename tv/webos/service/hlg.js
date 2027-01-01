// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Steady HLG. Some broadcasters (Rai 4K) declare the video as BT.2020 SDR in its description (SPS,
// transfer 14) and say that it is HLG only in a separate message (SEI 147). Their packager leaves
// that message out of the first key frame of every segment: to the decoder the picture becomes SDR
// and then HLG again, and the TV keeps leaving and entering HDR. Here the description itself says
// HLG (transfer 18): same meaning, same length, the picture is not touched.
'use strict';
const { Transform } = require('stream');

const SPS = 33, SEI = 39, HLG = 18;
// Colours present, primaries BT.2020 (9), transfer 14, matrix BT.2020 (9); and with transfer 18.
const SDR2020 = '1' + [9, 14, 9].map(byte).join(''), HLG2020 = '1' + [9, HLG, 9].map(byte).join('');
function byte(n) { return n.toString(2).padStart(8, '0'); }

/** The same SPS that declares HLG; null if it does not declare BT.2020 SDR. */
function declared(sps) {
  const bits = [...sps].map(byte).join(''), i = bits.indexOf(SDR2020);
  // Twice would mean that one is a coincidence: better not to touch it.
  if (i < 0 || bits.indexOf(SDR2020, i + 1) >= 0) return null;
  const now = bits.slice(0, i) + HLG2020 + bits.slice(i + HLG2020.length);
  return Buffer.from(now.match(/.{8}/g).map((b) => parseInt(b, 2)));
}

/** True if this SEI says "the preferred transfer is HLG". */
function saysHlg(sei) {
  for (let i = 2; i + 2 < sei.length;) {
    let type = 0, size = 0;
    while (sei[i] === 255) { type += 255; i++; }
    type += sei[i++];
    while (sei[i] === 255) { size += 255; i++; }
    size += sei[i++];
    if (type === 147) return sei[i] === HLG;
    i += size;
  }
  return false;
}

/**
 * What to replace in a stream, from its MP4 header (`hvcC` box): `[[from, to]]`, or null. `sure`:
 * the playlist already said HLG; otherwise the header must.
 */
function learn(init, sure) {
  const at = init.indexOf('hvcC');
  if (at < 4) return null;
  const box = init.slice(at + 4, at - 4 + init.readUInt32BE(at - 4)), units = [];
  let i = 23;
  for (let arrays = box[22]; arrays > 0 && i + 3 <= box.length; arrays--) {
    let count = box.readUInt16BE(i + 1);
    for (i += 3; count > 0 && i + 2 <= box.length; count--) {
      const size = box.readUInt16BE(i);
      units.push(box.slice(i + 2, i + 2 + size));
      i += 2 + size;
    }
  }
  const type = (u) => (u[0] >> 1) & 63;
  if (!sure && !units.some((u) => type(u) === SEI && saysHlg(u))) return null;
  const pairs = units.filter((u) => type(u) === SPS).map((u) => [Buffer.from(u), declared(u)]).filter((p) => p[1]);
  return pairs.length ? pairs : null;
}

/** Replaces in place: `data` changes, its length does not. */
function replace(data, pairs) {
  for (const [from, to] of pairs) for (let i = data.indexOf(from); i >= 0; i = data.indexOf(from, i + from.length)) to.copy(data, i);
  return data;
}

/** The same on a stream that arrives in pieces, wherever they are split. */
function steady(pairs) {
  const keep = Math.max(...pairs.map((p) => p[0].length)) - 1;
  let tail = Buffer.alloc(0);
  return new Transform({
    transform(chunk, encoding, done) {
      const all = replace(Buffer.concat([tail, chunk]), pairs), cut = Math.max(0, all.length - keep);
      tail = all.slice(cut);
      done(null, all.slice(0, cut));
    },
    flush(done) { done(null, tail); },
  });
}

/** Channels worth reading the playlist of before opening them: the others start without waiting. */
const maybe = (name, url) => /(^|[^a-z0-9])(4k|uhd|hdr|hlg|2160p?)([^a-z0-9]|$)/i.test(name + ' ' + url);

/** True if the HLS playlist says that the video is HLG. */
const inPlaylist = (text) => /^#EXT-X-STREAM-INF:.*VIDEO-RANGE=HLG/m.test(text);

module.exports = { learn, replace, steady, maybe, inPlaylist };
