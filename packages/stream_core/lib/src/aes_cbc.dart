// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:typed_data';

/// Decrypts AES-128 in CBC mode with PKCS#7 padding, the one of HLS segments
/// (RFC 8216, 5.2). Throws [FormatException] if [data] is not whole or the
/// [key] is not its own.
Uint8List decryptAes128(Uint8List data, Uint8List key, Uint8List iv) {
  if (key.length != 16 || iv.length != 16) {
    throw const FormatException('AES-128: wrong key length');
  }
  if (data.isEmpty || data.length % 16 != 0) {
    throw const FormatException('AES-128: incomplete data');
  }
  final w = _roundKeys(key);
  final from = ByteData.sublistView(data);
  final out = Uint8List(data.length), to = ByteData.sublistView(out);
  final chain = ByteData.sublistView(iv);
  var p0 = chain.getUint32(0), p1 = chain.getUint32(4);
  var p2 = chain.getUint32(8), p3 = chain.getUint32(12);
  final t0 = _t[0], t1 = _t[1], t2 = _t[2], t3 = _t[3], box = _inverse;
  for (var i = 0; i < data.length; i += 16) {
    final c0 = from.getUint32(i), c1 = from.getUint32(i + 4);
    final c2 = from.getUint32(i + 8), c3 = from.getUint32(i + 12);
    var a = c0 ^ w[40], b = c1 ^ w[41], c = c2 ^ w[42], d = c3 ^ w[43];
    for (var k = 36; k > 0; k -= 4) {
      final x =
          t0[a >> 24] ^
          t1[d >> 16 & 255] ^
          t2[c >> 8 & 255] ^ //
          t3[b & 255] ^
          w[k];
      final y =
          t0[b >> 24] ^
          t1[a >> 16 & 255] ^
          t2[d >> 8 & 255] ^ //
          t3[c & 255] ^
          w[k + 1];
      final z =
          t0[c >> 24] ^
          t1[b >> 16 & 255] ^
          t2[a >> 8 & 255] ^ //
          t3[d & 255] ^
          w[k + 2];
      d =
          t0[d >> 24] ^
          t1[c >> 16 & 255] ^
          t2[b >> 8 & 255] ^ //
          t3[a & 255] ^
          w[k + 3];
      a = x;
      b = y;
      c = z;
    }
    int last(int e, int f, int g, int h, int k) =>
        (box[e >> 24] << 24 |
            box[f >> 16 & 255] << 16 |
            box[g >> 8 & 255] << 8 |
            box[h & 255]) ^
        w[k];
    to
      ..setUint32(i, last(a, d, c, b, 0) ^ p0)
      ..setUint32(i + 4, last(b, a, d, c, 1) ^ p1)
      ..setUint32(i + 8, last(c, b, a, d, 2) ^ p2)
      ..setUint32(i + 12, last(d, c, b, a, 3) ^ p3);
    p0 = c0;
    p1 = c1;
    p2 = c2;
    p3 = c3;
  }
  final padding = out.last;
  if (padding < 1 || padding > 16) {
    throw const FormatException('AES-128: wrong key');
  }
  for (var i = out.length - padding; i < out.length; i++) {
    if (out[i] != padding) throw const FormatException('AES-128: wrong key');
  }
  return Uint8List.sublistView(out, 0, out.length - padding);
}

int _double(int x) => (x << 1 ^ (x & 0x80 != 0 ? 0x1b : 0)) & 255;

int _times(int x, int n) {
  var out = 0;
  for (var v = x, k = n; k > 0; k >>= 1, v = _double(v)) {
    if (k & 1 != 0) out ^= v;
  }
  return out;
}

final Uint8List _box = () {
  final s = Uint8List(256);
  var p = 1, q = 1;
  do {
    p ^= _double(p); // times 3
    q ^= q << 1;
    q ^= q << 2;
    q = (q ^ q << 4) & 255;
    if (q & 0x80 != 0) q ^= 0x09; // divided by 3
    int turn(int n) => (q << n | q >> (8 - n)) & 255;
    s[p] = q ^ turn(1) ^ turn(2) ^ turn(3) ^ turn(4) ^ 0x63;
  } while (p != 1);
  s[0] = 0x63;
  return s;
}();

final Uint8List _inverse = () {
  final s = Uint8List(256);
  for (var i = 0; i < 256; i++) {
    s[_box[i]] = i;
  }
  return s;
}();

/// Inverse of the substitution and of the mixing of the columns, together.
final List<Uint32List> _t = () {
  final t = [for (var i = 0; i < 4; i++) Uint32List(256)];
  for (var i = 0; i < 256; i++) {
    final v = _mix(_inverse[i] << 24);
    for (var k = 0; k < 4; k++) {
      t[k][i] = (v >> 8 * k | v << 32 - 8 * k) & 0xffffffff;
    }
  }
  return t;
}();

int _mix(int w) {
  final a = w >> 24, b = w >> 16 & 255, c = w >> 8 & 255, d = w & 255;
  int row(int a, int b, int c, int d) =>
      _times(a, 14) ^ _times(b, 11) ^ _times(c, 13) ^ _times(d, 9);
  return row(a, b, c, d) << 24 |
      row(b, c, d, a) << 16 |
      row(c, d, a, b) << 8 |
      row(d, a, b, c);
}

Uint32List _roundKeys(Uint8List key) {
  final w = Uint32List(44), k = ByteData.sublistView(key);
  var round = 1;
  for (var i = 0; i < 44; i++) {
    if (i < 4) {
      w[i] = k.getUint32(i * 4);
      continue;
    }
    var t = w[i - 1];
    if (i % 4 == 0) {
      t = (t << 8 | t >> 24) & 0xffffffff;
      t =
          _box[t >> 24] << 24 |
          _box[t >> 16 & 255] << 16 |
          _box[t >> 8 & 255] << 8 |
          _box[t & 255];
      t ^= round << 24;
      round = _double(round);
    }
    w[i] = w[i - 4] ^ t;
  }
  for (var i = 4; i < 40; i++) {
    w[i] = _mix(w[i]);
  }
  return w;
}
