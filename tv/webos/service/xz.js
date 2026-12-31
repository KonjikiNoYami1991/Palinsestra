// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
'use strict';
// .xz files in pieces, as they arrive: Node cannot read them. Same decoder as `unpackXz` in
// packages/epg_core/lib/src/xz.dart (the CRC64 of the texts, slow here, is not verified).
const { T } = require('./lang');

/// A TV's memory is small: 8 MB is what `xz` uses without options.
const MAX_DICTIONARY = 16 * 1024 * 1024;
const MAGIC = Buffer.from([0xfd, 0x37, 0x7a, 0x58, 0x5a, 0]);
const CHECKS = [0, 4, 4, 4, 8, 8, 8, 16, 16, 16, 32, 32, 32, 64, 64, 64];

class XzError extends Error {}
const bad = () => { throw new XzError(T('Damaged .xz file', 'File .xz danneggiato')); };

const CRC = new Uint32Array(256);
for (let i = 0; i < 256; i++) { let v = i; for (let k = 0; k < 8; k++) v = v & 1 ? (v >>> 1) ^ 0xedb88320 : v >>> 1; CRC[i] = v; }
const crc32 = (data, before) => { let v = ~(before || 0); for (let i = 0; i < data.length; i++) v = CRC[(v ^ data[i]) & 255] ^ (v >>> 8); return ~v >>> 0; };

// Where each group of probabilities starts, all in one list.
const IS_MATCH = 0, IS_REP = 192, IS_REP_G0 = 204, IS_REP_G1 = 216, IS_REP_G2 = 228, IS_REP0_LONG = 240, SLOT = 432, SPECIAL = 688, ALIGN = 804, LENGTH = 820, REP_LENGTH = 1334, LITERAL = 1848;

/** The LZMA2 decoder, one chunk at a time (at most 64 KB that become 2 MB). */
class Lzma2 {
  constructor(dictionary, each) {
    this.size = Math.max(dictionary, 4096);
    this.window = Buffer.allocUnsafe(Math.min(this.size, 65536));
    this.each = each;
    this.pos = 0;
    this.total = 0;
    this.sent = 0;
    this.p = new Uint16Array(LITERAL + (0x300 << 4));
    this.state = this.rep0 = this.rep1 = this.rep2 = this.rep3 = 0;
    this.lc = this.literalMask = this.posMask = 0;
    this.ready = { dictionary: false, properties: false, state: false };
  }

  plain(control, data) {
    if (control === 1) this.resetDictionary();
    if (!this.ready.dictionary) bad();
    for (let i = 0; i < data.length; i++) this.put(data[i]);
    this.flush();
  }

  packed(reset, properties, data, size) {
    if (reset === 3) this.resetDictionary();
    if (!this.ready.dictionary) bad();
    if (properties !== null) {
      const lc = properties % 9, lp = Math.floor(properties / 9) % 5;
      if (properties >= 225 || lc + lp > 4) bad();
      this.lc = lc;
      this.literalMask = (1 << lp) - 1;
      this.posMask = (1 << Math.floor(properties / 45)) - 1;
      this.ready.properties = true;
    }
    if (!this.ready.properties) bad();
    if (reset > 0) {
      this.p.fill(1024);
      this.state = this.rep0 = this.rep1 = this.rep2 = this.rep3 = 0;
      this.ready.state = true;
    }
    if (!this.ready.state || data.length < 5 || data[0] !== 0) bad();
    this.data = data;
    this.range = 0xffffffff;
    this.code = data.readUInt32BE(1);
    this.at = 5;
    this.decode(size);
    if (this.at !== data.length || this.code !== 0) bad();
    this.flush();
  }

  resetDictionary() { this.total = 0; this.ready.dictionary = true; }

  put(byte) {
    if (this.pos === this.window.length) {
      if (this.pos < this.size) {
        const larger = Buffer.allocUnsafe(Math.min(this.size, this.pos * 2));
        this.window.copy(larger);
        this.window = larger;
      } else {
        this.flush();
        this.pos = this.sent = 0;
      }
    }
    this.window[this.pos++] = byte;
    this.total++;
  }

  /** A copy, because the window is written over. */
  flush() {
    if (this.pos > this.sent) this.each(Buffer.from(this.window.slice(this.sent, this.pos)));
    this.sent = this.pos;
  }

  back(distance) {
    const at = this.pos - distance - 1;
    return this.window[at < 0 ? at + this.window.length : at];
  }

  next() {
    if (this.at >= this.data.length) bad();
    this.range = (this.range << 8) >>> 0;
    this.code = ((this.code << 8) | this.data[this.at++]) >>> 0;
  }

  bit(i) {
    const p = this.p[i], bound = (this.range >>> 11) * p;
    let bit = 0;
    if (this.code < bound) {
      this.range = bound;
      this.p[i] = p + ((2048 - p) >> 5);
    } else {
      this.range -= bound;
      this.code -= bound;
      this.p[i] = p - (p >> 5);
      bit = 1;
    }
    if (this.range < 0x1000000) this.next();
    return bit;
  }

  tree(base, bits) {
    let m = 1;
    for (let i = 0; i < bits; i++) m = (m << 1) | this.bit(base + m);
    return m - (1 << bits);
  }

  reverseTree(base, bits) {
    let m = 1, value = 0;
    for (let i = 0; i < bits; i++) { const b = this.bit(base + m); m = (m << 1) | b; value |= b << i; }
    return value;
  }

  direct(bits) {
    let value = 0;
    for (let i = 0; i < bits; i++) {
      this.range >>>= 1;
      const b = this.code >= this.range ? 1 : 0;
      if (b) this.code -= this.range;
      value = value * 2 + b;
      if (this.range < 0x1000000) this.next();
    }
    return value;
  }

  lengthAt(base, posState) {
    if (!this.bit(base)) return this.tree(base + 2 + (posState << 3), 3);
    if (!this.bit(base + 1)) return 8 + this.tree(base + 130 + (posState << 3), 3);
    return 16 + this.tree(base + 258, 8);
  }

  decode(size) {
    let left = size;
    while (left > 0) {
      const posState = this.total & this.posMask, state = this.state;
      if (!this.bit(IS_MATCH + (state << 4) + posState)) {
        const before = this.total ? this.back(0) : 0;
        const base = LITERAL + 0x300 * (((this.total & this.literalMask) << this.lc) + (before >> (8 - this.lc)));
        let symbol = 1;
        if (state >= 7) {
          if (this.rep0 >= this.total) bad();
          let match = this.back(this.rep0);
          do {
            const wanted = (match >> 7) & 1;
            match <<= 1;
            const b = this.bit(base + ((1 + wanted) << 8) + symbol);
            symbol = (symbol << 1) | b;
            if (b !== wanted) break;
          } while (symbol < 0x100);
        }
        while (symbol < 0x100) symbol = (symbol << 1) | this.bit(base + symbol);
        this.put(symbol & 255);
        left--;
        this.state = state < 4 ? 0 : state < 10 ? state - 3 : state - 6;
        continue;
      }
      let length;
      if (!this.bit(IS_REP + state)) {
        this.rep3 = this.rep2;
        this.rep2 = this.rep1;
        this.rep1 = this.rep0;
        length = this.lengthAt(LENGTH, posState);
        this.state = state < 7 ? 7 : 10;
        const slot = this.tree(SLOT + (Math.min(length, 3) << 6), 6);
        if (slot < 4) this.rep0 = slot;
        else {
          const bits = (slot >> 1) - 1, base = (2 | (slot & 1)) * Math.pow(2, bits);
          this.rep0 = slot < 14 ? base + this.reverseTree(SPECIAL + base - slot, bits) : base + this.direct(bits - 4) * 16 + this.reverseTree(ALIGN, 4);
        }
      } else {
        if (!this.bit(IS_REP_G0 + state)) {
          if (!this.bit(IS_REP0_LONG + (state << 4) + posState)) {
            this.state = state < 7 ? 9 : 11;
            this.copy(1);
            left--;
            continue;
          }
        } else {
          let distance;
          if (!this.bit(IS_REP_G1 + state)) distance = this.rep1;
          else {
            if (!this.bit(IS_REP_G2 + state)) distance = this.rep2;
            else { distance = this.rep3; this.rep3 = this.rep2; }
            this.rep2 = this.rep1;
          }
          this.rep1 = this.rep0;
          this.rep0 = distance;
        }
        length = this.lengthAt(REP_LENGTH, posState);
        this.state = state < 7 ? 8 : 11;
      }
      length += 2;
      if (length > left) bad();
      this.copy(length);
      left -= length;
    }
  }

  copy(length) {
    if (this.rep0 >= this.total || this.rep0 >= this.size) bad();
    for (let i = 0; i < length; i++) this.put(this.back(this.rep0));
  }
}

/** Dictionary size in a block's header: the only filter allowed is LZMA2. */
function dictionaryOf(header) {
  const end = header.length - 4;
  if (crc32(header.slice(0, end)) !== header.readUInt32LE(end)) bad();
  let at = 2;
  const number = () => { for (let value = 0, k = 1; ; k *= 128) { if (at >= end || k > 1e15) bad(); const b = header[at++]; value += (b & 127) * k; if (b < 128) return value; } };
  const flags = header[1];
  if (flags & 0x3c) bad();
  if (flags & 0x40) number();
  if (flags & 0x80) number();
  if (flags & 3 || number() !== 0x21) throw new XzError(T('This kind of .xz compression is not supported', 'Questo tipo di compressione .xz non è supportato'));
  if (number() !== 1 || at >= end || header[at] > 40) bad();
  return header[at] === 40 ? 0xffffffff : (2 | (header[at] & 1)) * Math.pow(2, (header[at] >> 1) + 11);
}

/** The whole format: each `yield n` waits for the next n bytes; the answer is null if the file ends right there. */
function* unpack(each) {
  let head = yield 12;
  if (!head) bad();
  for (;;) {
    if (!head.slice(0, 6).equals(MAGIC) || head[6] || head[7] > 15 || crc32(head.slice(6, 8)) !== head.readUInt32LE(8)) bad();
    const check = head[7];
    for (;;) {
      const size = (yield 1)[0];
      if (!size) break; // the index: the blocks are over
      const header = Buffer.concat([Buffer.from([size]), yield (size + 1) * 4 - 1]), dictionary = dictionaryOf(header);
      if (dictionary > MAX_DICTIONARY) throw new XzError(T('The .xz file needs too much memory for the TV', 'Il file .xz richiede troppa memoria per la TV'));
      let count = 0, sum = 0;
      const lzma = new Lzma2(dictionary, (out) => { if (check === 1) sum = crc32(out, sum); each(out); });
      for (;;) {
        const control = (yield 1)[0];
        count++;
        if (!control) break;
        if (control < 0x80) {
          if (control > 2) bad();
          const n = (yield 2).readUInt16BE(0) + 1;
          count += 2 + n;
          lzma.plain(control, yield n);
        } else {
          const n = yield 4, properties = control >= 0xc0 ? (yield 1)[0] : null, packed = n.readUInt16BE(2) + 1;
          count += 4 + (properties === null ? 0 : 1) + packed;
          lzma.packed((control >> 5) & 3, properties, yield packed, (((control & 31) << 16) | n.readUInt16BE(0)) + 1);
        }
      }
      if (-count & 3) yield -count & 3;
      const expected = CHECKS[check] ? yield CHECKS[check] : null;
      if (check === 1 && expected.readUInt32LE(0) !== sum) bad();
    }
    let count = 1;
    const number = function* () { for (let value = 0, k = 1; ; k *= 128) { if (k > 1e15) bad(); const b = (yield 1)[0]; count++; value += (b & 127) * k; if (b < 128) return value; } };
    for (let left = yield* number(); left > 0; left--) { yield* number(); yield* number(); }
    yield (-count & 3) + 4;
    const foot = yield 12;
    if (foot[10] !== 0x59 || foot[11] !== 0x5a) bad();
    // Zeros can follow, four at a time; or another stream.
    let more;
    do { more = yield 4; if (!more) return; } while (!more.readUInt32LE(0));
    head = Buffer.concat([more, yield 8]);
  }
}

/** Decompresses what `write` receives, giving the pieces to `each`; `end` complains if the file is cut short. */
class XzReader {
  constructor(each) {
    this.parts = [];
    this.length = 0;
    this.work = unpack(each);
    this.step = this.work.next();
  }

  write(chunk) {
    this.parts.push(chunk);
    this.length += chunk.length;
    if (this.step.done || this.length < this.step.value) return;
    const all = this.parts.length > 1 ? Buffer.concat(this.parts) : chunk;
    let at = 0;
    while (!this.step.done && all.length - at >= this.step.value) {
      const n = this.step.value;
      at += n;
      this.step = this.work.next(all.slice(at - n, at));
    }
    this.parts = [all.slice(at)];
    this.length = all.length - at;
  }

  end() {
    // It may only end where another stream could start.
    let whole = this.step.done;
    if (!whole && !this.length && this.step.value === 4) try { whole = this.work.next(null).done; } catch (e) { /* in the middle */ }
    if (!whole) throw new XzError(T('Truncated .xz file', 'File .xz troncato'));
  }
}

module.exports = { MAGIC, XzError, XzReader };
