// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// QR code made here, without asking anyone for anything: ISO/IEC 18004, bytes only and correction L
// (the screen is clean, and the links are long).
'use strict';
const qr = (() => {
  // By version (1-40): correction bytes per block and number of blocks.
  const CHECK = [7, 10, 15, 20, 26, 18, 20, 24, 30, 18, 20, 24, 26, 30, 22, 24, 28, 30, 28, 28, 28, 28, 30, 30, 26, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30];
  const BLOCKS = [1, 1, 1, 1, 1, 2, 2, 2, 2, 4, 4, 4, 4, 4, 6, 6, 6, 6, 7, 8, 8, 9, 9, 10, 12, 12, 12, 13, 14, 15, 16, 17, 18, 19, 19, 20, 21, 22, 24, 25];

  function times(a, b) { let z = 0; for (let i = 7; i >= 0; i--) { z = (z << 1) ^ ((z >> 7) * 0x11d); z ^= ((b >> i) & 1) * a; } return z; }

  function corners(version) {
    if (version === 1) return [];
    const n = Math.floor(version / 7) + 2, size = version * 4 + 17, step = version === 32 ? 26 : Math.ceil((size - 13) / (n * 2 - 2)) * 2, out = [6];
    for (let p = size - 7; out.length < n; p -= step) out.splice(1, 0, p);
    return out;
  }

  /// Bytes in all, correction included.
  function room(v) {
    let bits = (16 * v + 128) * v + 64;
    if (v >= 2) { const n = Math.floor(v / 7) + 2; bits -= (25 * n - 10) * n - 55; if (v >= 7) bits -= 36; }
    return bits >> 3;
  }

  function codewords(data, version) {
    const blocks = BLOCKS[version - 1], check = CHECK[version - 1], total = room(version), full = total - blocks * check;
    const bits = [], push = (v, n) => { for (let i = n - 1; i >= 0; i--) bits.push((v >> i) & 1); };
    push(4, 4);
    push(data.length, version < 10 ? 8 : 16);
    for (const b of data) push(b, 8);
    push(0, Math.min(4, full * 8 - bits.length));
    push(0, (8 - bits.length % 8) % 8);
    for (let pad = 0xec; bits.length < full * 8; pad ^= 0xec ^ 0x11) push(pad, 8);
    const bytes = [];
    for (let i = 0; i < bits.length; i += 8) bytes.push(parseInt(bits.slice(i, i + 8).join(''), 2));
    let divisor = new Array(check).fill(0), root = 1;
    divisor[check - 1] = 1;
    for (let i = 0; i < check; i++) { divisor = divisor.map((d, j) => times(d, root) ^ (divisor[j + 1] || 0)); root = times(root, 2); }
    const small = blocks - total % blocks, length = Math.floor(total / blocks) - check, parts = [];
    for (let i = 0, k = 0; i < blocks; i++) {
      const part = bytes.slice(k, k + length + (i < small ? 0 : 1));
      k += part.length;
      let rest = new Array(check).fill(0);
      for (const b of part) { const f = b ^ rest[0]; rest = rest.slice(1).concat(0).map((r, j) => r ^ times(divisor[j], f)); }
      parts.push([part, rest]);
    }
    const out = [];
    for (let i = 0; i <= length; i++) for (const [part] of parts) if (i < part.length) out.push(part[i]);
    for (let i = 0; i < check; i++) for (const [, rest] of parts) out.push(rest[i]);
    return out;
  }

  const MASKS = [(x, y) => (x + y) % 2, (x, y) => y % 2, (x) => x % 3, (x, y) => (x + y) % 3, (x, y) => (Math.floor(x / 3) + Math.floor(y / 2)) % 2, (x, y) => (x * y) % 2 + (x * y) % 3, (x, y) => ((x * y) % 2 + (x * y) % 3) % 2, (x, y) => ((x + y) % 2 + (x * y) % 3) % 2];

  function penalty(m) {
    const n = m.length;
    let out = 0, dark = 0;
    for (const at of [(i, j) => m[i][j], (i, j) => m[j][i]]) for (let i = 0; i < n; i++) {
      let line = '';
      for (let j = 0; j < n; j++) line += at(i, j) ? '1' : '0';
      for (const run of line.match(/0{5,}|1{5,}/g) || []) out += run.length - 2;
      for (let j = 0; j + 11 <= n; j++) { const s = line.substr(j, 11); if (s === '10111010000' || s === '00001011101') out += 40; }
    }
    for (let i = 0; i < n; i++) for (let j = 0; j < n; j++) {
      if (m[i][j]) dark++;
      if (i && j && m[i][j] === m[i - 1][j] && m[i][j] === m[i][j - 1] && m[i][j] === m[i - 1][j - 1]) out += 3;
    }
    return out + Math.floor(Math.abs(dark * 20 - n * n * 10) / (n * n)) * 10;
  }

  /// Black squares (`true`) row by row, or `null` if [text] does not fit.
  function make(text) {
    const data = new TextEncoder().encode(text);
    let version = 1;
    while (version <= 40 && (room(version) - BLOCKS[version - 1] * CHECK[version - 1]) * 8 < 4 + (version < 10 ? 8 : 16) + data.length * 8) version++;
    if (version > 40) return null;
    const n = version * 4 + 17, m = [], fixed = [];
    for (let i = 0; i < n; i++) { m.push(new Array(n).fill(false)); fixed.push(new Array(n).fill(false)); }
    const set = (x, y, on) => { if (x >= 0 && y >= 0 && x < n && y < n) { m[y][x] = !!on; fixed[y][x] = true; } };
    for (let i = 0; i < n; i++) { set(6, i, i % 2 === 0); set(i, 6, i % 2 === 0); }
    for (const [cx, cy] of [[3, 3], [n - 4, 3], [3, n - 4]]) for (let y = -4; y <= 4; y++) for (let x = -4; x <= 4; x++) { const d = Math.max(Math.abs(x), Math.abs(y)); set(cx + x, cy + y, d !== 2 && d !== 4); }
    const c = corners(version), last = c.length - 1;
    c.forEach((x, i) => c.forEach((y, j) => {
      if ((i === 0 && j === 0) || (i === 0 && j === last) || (i === last && j === 0)) return;
      for (let b = -2; b <= 2; b++) for (let a = -2; a <= 2; a++) set(x + a, y + b, Math.max(Math.abs(a), Math.abs(b)) !== 1);
    }));
    const format = (mask) => {
      const value = 8 | mask;   // 01 = correction L
      let rest = value;
      for (let i = 0; i < 10; i++) rest = (rest << 1) ^ ((rest >> 9) * 0x537);
      const bits = ((value << 10) | rest) ^ 0x5412, bit = (i) => (bits >> i) & 1;
      for (let i = 0; i <= 5; i++) set(8, i, bit(i));
      set(8, 7, bit(6)); set(8, 8, bit(7)); set(7, 8, bit(8));
      for (let i = 9; i < 15; i++) set(14 - i, 8, bit(i));
      for (let i = 0; i < 8; i++) set(n - 1 - i, 8, bit(i));
      for (let i = 8; i < 15; i++) set(8, n - 15 + i, bit(i));
      set(8, n - 8, true);
    };
    format(0);
    if (version >= 7) {
      let rest = version;
      for (let i = 0; i < 12; i++) rest = (rest << 1) ^ ((rest >> 11) * 0x1f25);
      const bits = (version << 12) | rest;
      for (let i = 0; i < 18; i++) { const a = n - 11 + i % 3, b = Math.floor(i / 3); set(a, b, (bits >> i) & 1); set(b, a, (bits >> i) & 1); }
    }
    const words = codewords(data, version);
    let k = 0;
    for (let right = n - 1; right >= 1; right -= 2) {
      if (right === 6) right = 5;
      for (let v = 0; v < n; v++) for (let j = 0; j < 2; j++) {
        const x = right - j, y = (right + 1) & 2 ? v : n - 1 - v, up = !((right + 1) & 2);
        const row = up ? n - 1 - v : y;
        if (!fixed[row][x] && k < words.length * 8) { m[row][x] = !!((words[k >> 3] >> (7 - (k & 7))) & 1); k++; }
      }
    }
    const flip = (mask) => { for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (!fixed[y][x] && MASKS[mask](x, y) === 0) m[y][x] = !m[y][x]; };
    let best = 0, least = Infinity;
    for (let i = 0; i < 8; i++) { flip(i); format(i); const p = penalty(m); if (p < least) { least = p; best = i; } flip(i); }
    flip(best);
    format(best);
    return m;
  }

  /// Draws [text] in [canvas]; false if it does not fit.
  function draw(canvas, text) {
    const m = make(text);
    if (!m) return false;
    const n = m.length + 8, scale = Math.max(2, Math.floor(480 / n)), g = canvas.getContext('2d');
    canvas.width = canvas.height = n * scale;
    g.fillStyle = '#fff';
    g.fillRect(0, 0, canvas.width, canvas.height);
    g.fillStyle = '#000';
    m.forEach((row, y) => row.forEach((on, x) => { if (on) g.fillRect((x + 4) * scale, (y + 4) * scale, scale, scale); }));
    return true;
  }

  return { make, draw };
})();
if (typeof module !== 'undefined') module.exports = qr;
