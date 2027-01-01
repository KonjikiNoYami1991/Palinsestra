// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Reads from the stream what a TV's player does not say: codec, profile, HDR, audio channels and
// language, bitrate. It only reads bytes, no network: the caller brings the first piece of a
// segment or the HLS playlist.
'use strict';
const probe = (() => {
  const H264 = { 66: 'Baseline', 77: 'Main', 88: 'Extended', 100: 'High', 110: 'High 10', 122: 'High 4:2:2', 244: 'High 4:4:4' };
  const HEVC = { 1: 'Main', 2: 'Main 10', 3: 'Main Still Picture', 4: 'Range Extensions' };
  const AAC = { 1: 'Main', 2: 'LC', 5: 'HE', 29: 'HE v2', 42: 'xHE' };
  const curve = (n) => (n === 16 ? 'HDR10 (PQ)' : n === 18 ? 'HLG' : n === 1 || n === 6 || n === 13 || n === 14 || n === 15 ? 'no (SDR)' : undefined);

  /// Bit reader; it removes the bytes added so as not to imitate a start code (00 00 03).
  function bits(data, from, to) {
    const b = [];
    for (let i = from; i < to; i++) if (!(data[i] === 3 && i >= from + 2 && !data[i - 1] && !data[i - 2])) b.push(data[i]);
    let at = 0;
    const u = (n) => { let v = 0; for (; n > 0; n--, at++) { if (at >= b.length * 8) throw new Error('fine'); v = v * 2 + ((b[at >> 3] >> (7 - (at & 7))) & 1); } return v; };
    const ue = () => { let z = 0; while (!u(1)) if (++z > 32) throw new Error('ue'); return Math.pow(2, z) - 1 + u(z); };
    const se = () => { const v = ue(); return v % 2 ? (v + 1) / 2 : -v / 2; };
    return { u, ue, se, skip: (n) => { at += n; } };
  }

  /// Part common to the H.264 and HEVC VUIs, up to the colours.
  function colours(r, out) {
    if (r.u(1) && r.u(8) === 255) r.skip(32);  // aspect ratio
    if (r.u(1)) r.skip(1);                     // overscan
    if (r.u(1)) {
      r.skip(4);
      if (r.u(1)) { r.skip(8); out.hdr = curve(r.u(8)); r.skip(8); }
    }
    if (r.u(1)) { r.ue(); r.ue(); }            // colour position
  }

  function h264(data, from, to) {
    const r = bits(data, from + 1, to), out = { video: 'H.264' };
    const profile = r.u(8);
    const narrow = r.u(8) & 0x40;
    out.profile = (profile === 66 && narrow ? 'Constrained ' : '') + (H264[profile] || T('profile ', 'profilo ') + profile) + T(', level ', ', livello ') + (r.u(8) / 10).toFixed(1);
    try {
      r.ue();
      let chroma = 1;
      if ([100, 110, 122, 244, 44, 83, 86, 118, 128].includes(profile)) {
        chroma = r.ue();
        if (chroma === 3) r.skip(1);
        r.ue(); r.ue(); r.skip(1);
        if (r.u(1)) for (let i = 0; i < (chroma === 3 ? 12 : 8); i++) if (r.u(1)) {
          for (let j = 0, last = 8, next = 8; j < (i < 6 ? 16 : 64); j++) { if (next) next = (last + r.se() + 256) % 256; if (next) last = next; }
        }
      }
      r.ue();
      const order = r.ue();
      if (order === 0) r.ue();
      else if (order === 1) { r.skip(1); r.se(); r.se(); for (let n = r.ue(); n > 0; n--) r.se(); }
      r.ue(); r.skip(1);
      const w = (r.ue() + 1) * 16, map = r.ue() + 1, whole = r.u(1);
      if (!whole) r.skip(1);
      r.skip(1);
      let x = 0, y = 0;
      if (r.u(1)) { x = r.ue() + r.ue(); y = r.ue() + r.ue(); }
      out.width = w - x * (chroma === 1 || chroma === 2 ? 2 : 1);
      out.height = map * 16 * (2 - whole) - y * (chroma === 1 ? 2 : 1) * (2 - whole);
      out.interlaced = !whole;
      if (r.u(1)) {
        colours(r, out);
        if (r.u(1)) { const unit = r.u(32), scale = r.u(32); if (unit) out.fps = scale / unit / 2; }
      }
    } catch (e) { /* what has been read stays */ }
    return out;
  }

  function hevc(data, from, to) {
    const r = bits(data, from + 2, to), out = { video: 'HEVC' };
    try {
      r.skip(4);
      const layers = r.u(3);
      r.skip(1);
      r.skip(3);
      const profile = r.u(5);
      r.skip(32 + 48);
      out.profile = (HEVC[profile] || T('profile ', 'profilo ') + profile) + T(', level ', ', livello ') + (r.u(8) / 30).toFixed(1);
      const has = [];
      for (let i = 0; i < layers; i++) has.push([r.u(1), r.u(1)]);
      if (layers) r.skip(2 * (8 - layers));
      for (const [p, l] of has) r.skip((p ? 88 : 0) + (l ? 8 : 0));
      r.ue();
      const chroma = r.ue();
      if (chroma === 3) r.skip(1);
      let w = r.ue(), h = r.ue();
      if (r.u(1)) { const k = chroma === 1 || chroma === 2 ? 2 : 1, v = chroma === 1 ? 2 : 1; w -= k * (r.ue() + r.ue()); h -= v * (r.ue() + r.ue()); }
      out.width = w;
      out.height = h;
      r.ue(); r.ue();
      const poc = r.ue() + 4;
      for (let i = r.u(1) ? 0 : layers; i <= layers; i++) { r.ue(); r.ue(); r.ue(); }
      for (let i = 0; i < 6; i++) r.ue();
      if (r.u(1) && r.u(1)) for (let s = 0; s < 4; s++) for (let m = 0; m < 6; m += s === 3 ? 3 : 1) {
        if (!r.u(1)) { r.ue(); continue; }
        if (s > 1) r.se();
        for (let i = 0; i < Math.min(64, 1 << (4 + (s << 1))); i++) r.se();
      }
      r.skip(2);
      if (r.u(1)) { r.skip(8); r.ue(); r.ue(); r.skip(1); }
      const sets = r.ue(), sizes = [];
      for (let i = 0; i < sets; i++) {
        if (i && r.u(1)) {
          r.skip(1); r.ue();
          let n = 0;
          for (let j = 0; j <= sizes[i - 1]; j++) if (r.u(1) || r.u(1)) n++;
          sizes.push(n);
        } else {
          const n = r.ue() + r.ue();
          if (n > 32) throw new Error('rps');
          for (let j = 0; j < n; j++) { r.ue(); r.skip(1); }
          sizes.push(n);
        }
      }
      if (r.u(1)) for (let n = r.ue(); n > 0; n--) r.skip(poc + 1);
      r.skip(2);
      if (r.u(1)) {
        colours(r, out);
        r.skip(3);
        if (r.u(1)) { r.ue(); r.ue(); r.ue(); r.ue(); }
        if (r.u(1)) { const unit = r.u(32), scale = r.u(32); if (unit) out.fps = scale / unit; }
      }
    } catch (e) { /* what has been read stays */ }
    return out;
  }

  /// Looks for the description of the video (SPS) among the bytes of [d].
  function picture(d, type) {
    for (let i = 0; i + 8 < d.length; i++) {
      if (d[i] || d[i + 1] || d[i + 2] !== 1) continue;
      const n = i + 3;
      if (type === 2) {
        if (d[n] !== 0xb3) continue;
        const rate = [0, 24000 / 1001, 24, 25, 30000 / 1001, 30, 50, 60000 / 1001, 60][d[n + 4] & 15];
        return { video: 'MPEG-2', width: (d[n + 1] << 4) | (d[n + 2] >> 4), height: ((d[n + 2] & 15) << 8) | d[n + 3], fps: rate || undefined, hdr: 'no (SDR)' };
      }
      if (type === 0x1b ? (d[n] & 31) !== 7 : ((d[n] >> 1) & 63) !== 33) continue;
      let end = n + 4;
      while (end + 2 < d.length && !(d[end] === 0 && d[end + 1] === 0 && d[end + 2] <= 1)) end++;
      return type === 0x1b ? h264(d, n, end + 2 < d.length ? end : d.length) : hevc(d, n, end + 2 < d.length ? end : d.length);
    }
    return null;
  }

  function sound(d, type) {
    for (let i = 0; i + 8 < d.length; i++) {
      if (type === 0x0f && d[i] === 0xff && (d[i + 1] & 0xf6) === 0xf0) {
        const n = ((d[i + 2] & 1) << 2) | (d[i + 3] >> 6);
        return { audio: 'AAC ' + (AAC[(d[i + 2] >> 6) + 1] || ''), channels: n === 7 ? 8 : n || undefined };
      }
      if ((type === 3 || type === 4) && d[i] === 0xff && (d[i + 1] & 0xe0) === 0xe0) {
        const layer = 4 - ((d[i + 1] >> 1) & 3);
        return { audio: 'MPEG layer ' + layer, channels: d[i + 3] >> 6 === 3 ? 1 : 2 };
      }
      if ((type === 0x81 || type === 0x87) && d[i] === 0x0b && d[i + 1] === 0x77) {
        const many = [2, 1, 2, 3, 3, 4, 4, 5];
        if (d[i + 5] >> 3 > 10) return { audio: 'Dolby Digital Plus', channels: many[(d[i + 4] >> 1) & 7] + (d[i + 4] & 1) };
        const mode = d[i + 6] >> 5, r = bits(d, i + 6, i + 8);
        r.skip(3);
        if ((mode & 1) && mode !== 1) r.skip(2);
        if (mode & 4) r.skip(2);
        if (mode === 2) r.skip(2);
        return { audio: 'Dolby Digital', channels: many[mode] + r.u(1) };
      }
    }
    return null;
  }

  const SOUNDS = { 3: 'MPEG audio', 4: 'MPEG audio', 0x0f: 'AAC', 0x11: 'AAC', 0x81: 'Dolby Digital', 0x87: 'Dolby Digital Plus' };
  const PICTURES = { 1: 'MPEG-1', 2: 'MPEG-2', 0x1b: 'H.264', 0x24: 'HEVC' };

  function ts(d) {
    let start = 0;
    while (start < 188 * 3 && !(d[start] === 0x47 && d[start + 188] === 0x47 && d[start + 376] === 0x47)) start++;
    if (d[start] !== 0x47 || d[start + 188] !== 0x47) return null;
    let pmt = -1, map = null, first = null, last = null;
    const parts = {}, sizes = {};
    for (let p = start; p + 188 <= d.length; p += 188) {
      if (d[p] !== 0x47) break;
      const pid = ((d[p + 1] & 31) << 8) | d[p + 2], begins = d[p + 1] & 64, extra = (d[p + 3] >> 4) & 3;
      let at = p + 4;
      if (extra & 2) {
        if (d[at] > 6 && d[at + 1] & 16) {
          const clock = (d[at + 2] * 33554432 + (d[at + 3] << 17) + (d[at + 4] << 9) + (d[at + 5] << 1) + (d[at + 6] >> 7)) / 90000;
          if (!first) first = { pid, clock, at: p };
          else if (first.pid === pid && clock > first.clock) last = { clock, at: p };
        }
        at += d[at] + 1;
      }
      if (!(extra & 1) || at >= p + 188) continue;
      if (pid === 0 && pmt < 0 && begins) {
        at += d[at] + 1;
        const end = at + 3 + (((d[at + 1] & 15) << 8) | d[at + 2]) - 4;
        for (let i = at + 8; i + 3 < Math.min(end, p + 188); i += 4) if ((d[i] << 8) | d[i + 1]) { pmt = ((d[i + 2] & 31) << 8) | d[i + 3]; break; }
      } else if (pid === pmt && !map && begins) {
        at += d[at] + 1;
        const end = Math.min(p + 188, at + 3 + (((d[at + 1] & 15) << 8) | d[at + 2]) - 4);
        map = { sounds: [] };
        for (let i = at + 12 + (((d[at + 10] & 15) << 8) | d[at + 11]); i + 4 < end;) {
          let type = d[i], lang;
          const one = ((d[i + 1] & 31) << 8) | d[i + 2], stop = i + 5 + (((d[i + 3] & 15) << 8) | d[i + 4]);
          for (let k = i + 5; k + 1 < stop; k += d[k + 1] + 2) {
            if (d[k] === 0x0a) lang = String.fromCharCode(d[k + 2], d[k + 3], d[k + 4]);
            if (type === 6 && d[k] === 0x6a) type = 0x81;
            if (type === 6 && d[k] === 0x7a) type = 0x87;
          }
          if (PICTURES[type] && !map.video) map.video = { pid: one, type };
          else if (SOUNDS[type]) map.sounds.push({ pid: one, type, lang });
          i = stop;
        }
      } else if (map) {
        const video = map.video && map.video.pid === pid, audio = map.sounds[0] && map.sounds[0].pid === pid;
        if (!video && !audio) continue;
        if (begins) at += 9 + d[at + 8];
        if ((sizes[pid] || 0) < (video ? 300000 : 6000) && (sizes[pid] || begins)) { (parts[pid] = parts[pid] || []).push(d.subarray(at, p + 188)); sizes[pid] = (sizes[pid] || 0) + p + 188 - at; }
      }
    }
    if (!map) return null;
    const joined = (pid) => { const out = new Uint8Array(sizes[pid] || 0); let n = 0; for (const x of parts[pid] || []) { out.set(x, n); n += x.length; } return out; };
    const out = { container: 'MPEG-TS' };
    if (map.video) Object.assign(out, { video: PICTURES[map.video.type] }, picture(joined(map.video.pid), map.video.type));
    if (map.sounds[0]) {
      const s = map.sounds[0];
      Object.assign(out, { audio: SOUNDS[s.type] }, sound(joined(s.pid), s.type));
      out.languages = map.sounds.map((x) => x.lang).filter(Boolean);
    }
    // Bytes gone by between two clocks of the stream: the real bitrate, everything included.
    if (last && last.clock - first.clock > 0.2 && last.clock - first.clock < 60) out.bitrate = (last.at - first.at) * 8 / (last.clock - first.clock);
    return out;
  }

  /// Beginning of an MP4 segment: the codec descriptions are enough.
  function mp4(d) {
    const find = (name, from) => { for (let i = from || 4; i + 4 < d.length; i++) if (d[i] === name.charCodeAt(0) && d[i + 1] === name.charCodeAt(1) && d[i + 2] === name.charCodeAt(2) && d[i + 3] === name.charCodeAt(3)) return i; return -1; };
    if (find('ftyp') !== 4 && find('styp') !== 4 && find('moov') < 0) return null;
    const out = { container: 'MP4' };
    const avc = find('avcC'), hvc = find('hvcC');
    if (avc > 0) { const n = (d[avc + 10] << 8) | d[avc + 11]; Object.assign(out, h264(d, avc + 12, Math.min(d.length, avc + 12 + n))); }
    else if (hvc > 0) {
      let at = hvc + 27;
      for (let sets = d[hvc + 26]; sets > 0 && at + 5 < d.length; sets--) {
        const type = d[at] & 63, n = (d[at + 3] << 8) | d[at + 4];
        if (type === 33) Object.assign(out, hevc(d, at + 5, Math.min(d.length, at + 5 + n)));
        at += 3;
        for (let k = (d[at - 2] << 8) | d[at - 1]; k > 0 && at + 1 < d.length; k--) at += 2 + ((d[at] << 8) | d[at + 1]);
      }
    }
    for (const [box, name] of [['mp4a', 'AAC'], ['ac-3', 'Dolby Digital'], ['ec-3', 'Dolby Digital Plus']]) {
      const i = find(box);
      // For Dolby the number written here is not valid: only the stream says it.
      if (i > 0) { out.audio = name; if (box === 'mp4a') out.channels = (d[i + 20] << 8) | d[i + 21] || undefined; break; }
    }
    return out;
  }

  /// Codecs as playlists write them: `avc1.640028,mp4a.40.2`.
  function named(codecs) {
    const out = {};
    for (const c of codecs.split(',').map((x) => x.trim())) {
      const p = c.split('.');
      if (/^avc[13]$/.test(p[0])) { out.video = 'H.264'; if (/^[0-9a-f]{6}$/i.test(p[1] || '')) out.profile = (H264[parseInt(p[1].slice(0, 2), 16)] || T('other', 'altro')) + T(', level ', ', livello ') + (parseInt(p[1].slice(4), 16) / 10).toFixed(1); }
      else if (/^(hvc1|hev1|dvh1|dvhe)$/.test(p[0])) {
        out.video = 'HEVC';
        if (p[0][0] === 'd') out.hdr = 'Dolby Vision';
        else { const l = p.find((x) => /^[LH]\d+$/.test(x)); if (HEVC[p[1]]) out.profile = HEVC[p[1]] + (l ? T(', level ', ', livello ') + (l.slice(1) / 30).toFixed(1) : ''); }
      } else if (p[0] === 'av01') out.video = 'AV1';
      else if (p[0] === 'mp4a') out.audio = p[1] === '40' && AAC[p[2]] ? 'AAC ' + AAC[p[2]] : 'AAC';
      else if (p[0] === 'ac-3') out.audio = 'Dolby Digital';
      else if (p[0] === 'ec-3') out.audio = 'Dolby Digital Plus';
    }
    return out;
  }

  const attributes = (line) => { const out = {}; for (const m of line.matchAll(/([A-Z0-9-]+)=(?:"([^"]*)"|([^,]*))/g)) out[m[1]] = m[2] === undefined ? m[3] : m[2]; return out; };

  /// An HLS playlist: the qualities (`variants`) or the segments.
  function playlist(text) {
    const variants = [], sounds = [], segments = [], used = new Set();
    let next = null, length = 0, map = null;
    for (const line of text.split(/\r?\n/).map((l) => l.trim())) {
      if (line.startsWith('#EXT-X-STREAM-INF:')) next = attributes(line.slice(18));
      else if (line.startsWith('#EXT-X-MEDIA:')) { const a = attributes(line.slice(13)); if (a.TYPE === 'AUDIO') sounds.push(a); }
      else if (line.startsWith('#EXT-X-MAP:')) map = attributes(line.slice(11)).URI;
      else if (line.startsWith('#EXTINF:')) length = parseFloat(line.slice(8));
      else if (line && line[0] !== '#') {
        if (next) {
          const size = /^(\d+)x(\d+)$/.exec(next.RESOLUTION || ''), group = sounds.filter((s) => s['GROUP-ID'] === next.AUDIO);
          used.add(next.AUDIO);
          const main = group.find((s) => s.DEFAULT === 'YES') || group[0] || {};
          const range = { PQ: 'HDR10 (PQ)', HLG: 'HLG', SDR: 'no (SDR)' }[next['VIDEO-RANGE']];
          variants.push(Object.assign(named(next.CODECS || ''), {
            uri: line, declared: Number(next['AVERAGE-BANDWIDTH'] || next.BANDWIDTH) || undefined, width: size ? Number(size[1]) : undefined, height: size ? Number(size[2]) : undefined,
            fps: parseFloat(next['FRAME-RATE']) || undefined, channels: parseInt(main.CHANNELS, 10) || undefined, languages: main.LANGUAGE ? [main.LANGUAGE] : undefined,
          }, range ? { hdr: range } : {}));
          next = null;
        } else segments.push({ uri: line, length });
      }
    }
    // The audio tracks, if they are the same whatever the quality: otherwise there is no telling which
    // list the player has. The entries may also come after the qualities.
    const lists = [...used].map((id) => sounds.filter((s) => s['GROUP-ID'] === id)), same = (l) => JSON.stringify(l.map((s) => [s.LANGUAGE, s.NAME]));
    return { variants, segments, map, sounds: lists.length && lists.every((l) => same(l) === same(lists[0])) ? lists[0] : [], encrypted: /#EXT-X-KEY:(?!METHOD=NONE)/.test(text) };
  }

  /// Which entry of the playlist each of the player's tracks is, `null` where it is not certain: the
  /// language says so if it is there once on both sides; the position only if the tracks are as many
  /// as the entries, at least one language agrees and none says otherwise.
  function matched(tracks, sounds) {
    const code = (x) => { if (!x || /^(und|mis|mul|zxx)(-|$)/i.test(x)) return ''; try { return Intl.getCanonicalLocales(x)[0].split('-')[0]; } catch (e) { return ''; } };
    const mine = tracks.map((t) => code(t.language)), theirs = sounds.map((s) => code(s.LANGUAGE)), once = (l, c) => l.filter((x) => x === c).length === 1;
    const inOrder = mine.length === theirs.length && mine.some((c, i) => c && c === theirs[i]) && mine.every((c, i) => !c || !theirs[i] || c === theirs[i]);
    return mine.map((c, i) => (inOrder ? sounds[i] : c && once(mine, c) && once(theirs, c) ? sounds[theirs.indexOf(c)] : null));
  }

  return { matched, bytes: (d) => ts(d) || mp4(d), playlist, named };
})();
if (typeof module !== 'undefined') module.exports = probe;
