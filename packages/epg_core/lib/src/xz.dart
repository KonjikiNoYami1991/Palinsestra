// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:storage_core/language.dart';

/// Decompresses an `.xz` file in pieces, as it arrives: in memory there is only
/// its dictionary (8 MB with the usual settings) and the piece being read.
///
/// It reads what `xz` writes for texts: any number of streams and blocks, LZMA2
/// filter, CRC32 and CRC64 verified (SHA-256 is skipped). A dictionary beyond
/// [maxDictionary] is refused: the default is that of `xz -9`.
///
/// Written from the public specifications of the .xz format and of LZMA. The TV
/// app has the same decoder in `tv/webos/service/xz.js`.
Stream<List<int>> unpackXz(
  Stream<List<int>> input, {
  int maxDictionary = 64 << 20,
}) async* {
  final source = _Input(input);
  try {
    var first = true;
    while (first || await source.has(1)) {
      final start = await source.take(first ? 12 : 4);
      if (!first) {
        // Zeros can follow a stream, four at a time; or another stream.
        if (start.every((b) => b == 0)) continue;
        source.back(4);
      }
      final head = first ? start : await source.take(12);
      first = false;
      for (var i = 0; i < 6; i++) {
        if (head[i] != const [0xfd, 0x37, 0x7a, 0x58, 0x5a, 0][i]) _bad();
      }
      if (head[6] != 0 || head[7] > 15) _bad();
      if (_crc32(head, 6, 8) != _le32(head, 8)) _bad();
      final check = head[7];
      for (;;) {
        final size = (await source.take(1))[0];
        if (size == 0) break; // the index: the blocks are over
        final header = Uint8List((size + 1) * 4)..[0] = size;
        header.setAll(1, await source.take(header.length - 1));
        final dictionary = _dictionaryOf(header);
        if (dictionary > maxDictionary) {
          throw FormatException(
            tr(
              'the .xz file needs too much memory',
              'il file .xz richiede troppa memoria',
            ),
          );
        }
        source.count = 0;
        final sum = switch (check) {
          1 => _Crc32(),
          4 => _Crc64(),
          _ => null,
        };
        final lzma = _Lzma2(dictionary);
        for (;;) {
          final control = (await source.take(1))[0];
          if (control == 0) break;
          final List<Uint8List> out;
          if (control < 0x80) {
            if (control > 2) _bad();
            final n = await source.take(2);
            out = lzma.plain(
              control,
              await source.take((n[0] << 8 | n[1]) + 1),
            );
          } else {
            final n = await source.take(4);
            final properties = control >= 0xc0
                ? (await source.take(1))[0]
                : null;
            out = lzma.packed(
              control >> 5 & 3,
              properties,
              await source.take((n[2] << 8 | n[3]) + 1),
              ((control & 31) << 16 | n[0] << 8 | n[1]) + 1,
            );
          }
          for (final piece in out) {
            sum?.add(piece);
            yield piece;
          }
        }
        await source.take(-source.count & 3);
        final expected = await source.take(
          const [
            0,
            4,
            4,
            4,
            8,
            8,
            8,
            16,
            16,
            16,
            32,
            32,
            32,
            64,
            64,
            64,
          ][check],
        );
        if (sum != null && !sum.matches(expected)) _bad();
      }
      // Index and footer: what they say has just been read.
      source.count = 1;
      final records = await source.number();
      for (var i = 0; i < records; i++) {
        await source.number();
        await source.number();
      }
      await source.take((-source.count & 3) + 4);
      final foot = await source.take(12);
      if (foot[10] != 0x59 || foot[11] != 0x5a) _bad();
    }
  } finally {
    await source.close();
  }
}

Never _bad() =>
    throw FormatException(tr('damaged .xz file', 'file .xz danneggiato'));

int _le32(Uint8List b, int at) =>
    b[at] | b[at + 1] << 8 | b[at + 2] << 16 | b[at + 3] << 24;

/// Dictionary size in a block's header: the only filter allowed is LZMA2.
int _dictionaryOf(Uint8List header) {
  final end = header.length - 4;
  if (_crc32(header, 0, end) != _le32(header, end)) _bad();
  final flags = header[1];
  var at = 2;
  int number() {
    var value = 0;
    for (var shift = 0; shift < 63; shift += 7) {
      if (at >= end) _bad();
      final b = header[at++];
      value |= (b & 0x7f) << shift;
      if (b < 0x80) return value;
    }
    _bad();
  }

  if (flags & 0x3c != 0) _bad();
  if (flags & 0x40 != 0) number();
  if (flags & 0x80 != 0) number();
  if (flags & 3 != 0 || number() != 0x21) {
    throw FormatException(
      tr(
        'this kind of .xz compression is not supported',
        'questo tipo di compressione .xz non è supportato',
      ),
    );
  }
  if (number() != 1 || at >= end || header[at] > 40) _bad();
  final bits = header[at];
  return bits == 40 ? 0xffffffff : (2 | bits & 1) << (bits ~/ 2 + 11);
}

/// Bytes on request from a stream that gives them in pieces of its own size.
final class _Input {
  _Input(Stream<List<int>> input) : _it = StreamIterator(input);

  final StreamIterator<List<int>> _it;
  List<int> _piece = const [];
  int _at = 0;

  /// Bytes taken since it was last set to zero.
  int count = 0;

  Future<bool> has(int n) async {
    while (_piece.length - _at < n) {
      final rest = _piece.sublist(_at);
      if (!await _it.moveNext()) return false;
      _piece = rest.isEmpty
          ? _it.current
          : (BytesBuilder(copy: false)
                  ..add(rest)
                  ..add(_it.current))
                .takeBytes();
      _at = 0;
    }
    return true;
  }

  Future<Uint8List> take(int n) async {
    if (!await has(n)) {
      throw FormatException(tr('truncated .xz file', 'file .xz troncato'));
    }
    final out = Uint8List(n)..setRange(0, n, _piece, _at);
    _at += n;
    count += n;
    return out;
  }

  /// Puts back the last [n] bytes taken.
  void back(int n) => _at -= n;

  Future<int> number() async {
    var value = 0;
    for (var shift = 0; shift < 63; shift += 7) {
      final b = (await take(1))[0];
      value |= (b & 0x7f) << shift;
      if (b < 0x80) return value;
    }
    _bad();
  }

  Future<void> close() => _it.cancel();
}

/// The LZMA2 decoder, one chunk at a time (at most 64 KB that become 2 MB).
final class _Lzma2 {
  _Lzma2(int dictionary)
    : _size = max(dictionary, 4096),
      _window = Uint8List(min(max(dictionary, 4096), 1 << 16));

  /// Dictionary: it grows up to [_size], then it wraps around.
  final int _size;
  Uint8List _window;
  int _pos = 0;

  /// Bytes since the last reset of the dictionary.
  int _total = 0;
  int _sent = 0;
  var _out = <Uint8List>[];

  bool _hasDictionary = false, _hasState = false, _hasProperties = false;
  int _lc = 0, _literalMask = 0, _posMask = 0;
  int _state = 0, _rep0 = 0, _rep1 = 0, _rep2 = 0, _rep3 = 0;

  // The probabilities, all in one list.
  static const _isMatch = 0;
  static const _isRep = 192;
  static const _isRepG0 = 204;
  static const _isRepG1 = 216;
  static const _isRepG2 = 228;
  static const _isRep0Long = 240;
  static const _slot = 432;
  static const _special = 688;
  static const _align = 804;
  static const _length = 820;
  static const _repLength = 1334;
  static const _literal = 1848;
  final _p = Uint16List(_literal + (0x300 << 4));

  // Range decoder.
  Uint8List _in = Uint8List(0);
  int _ip = 0, _range = 0, _code = 0;

  List<Uint8List> plain(int control, Uint8List data) {
    if (control == 1) _resetDictionary();
    if (!_hasDictionary) _bad();
    data.forEach(_put);
    return _take();
  }

  List<Uint8List> packed(int reset, int? properties, Uint8List data, int size) {
    if (reset == 3) _resetDictionary();
    if (!_hasDictionary) _bad();
    if (properties != null) {
      if (properties >= 225) _bad();
      final lc = properties % 9, lp = properties ~/ 9 % 5;
      if (lc + lp > 4) _bad();
      _lc = lc;
      _literalMask = (1 << lp) - 1;
      _posMask = (1 << properties ~/ 45) - 1;
      _hasProperties = true;
    }
    if (!_hasProperties) _bad();
    if (reset > 0) {
      _p.fillRange(0, _p.length, 1024);
      _state = _rep0 = _rep1 = _rep2 = _rep3 = 0;
      _hasState = true;
    }
    if (!_hasState || data.length < 5 || data[0] != 0) _bad();
    _in = data;
    _range = 0xffffffff;
    _code = data[1] << 24 | data[2] << 16 | data[3] << 8 | data[4];
    _ip = 5;
    try {
      _decode(size);
    } on RangeError {
      _bad(); // the compressed data ended first
    }
    if (_ip != data.length || _code != 0) _bad();
    return _take();
  }

  void _resetDictionary() {
    _total = 0;
    _hasDictionary = true;
  }

  void _put(int byte) {
    if (_pos == _window.length) {
      if (_pos < _size) {
        _window = Uint8List(min(_size, _pos * 2))..setAll(0, _window);
      } else {
        _flush();
        _pos = _sent = 0;
      }
    }
    _window[_pos++] = byte;
    _total++;
  }

  void _flush() {
    if (_pos > _sent) _out.add(_window.sublist(_sent, _pos));
    _sent = _pos;
  }

  List<Uint8List> _take() {
    _flush();
    final out = _out;
    _out = [];
    return out;
  }

  int _back(int distance) {
    final at = _pos - distance - 1;
    return _window[at < 0 ? at + _window.length : at];
  }

  int _bit(int i) {
    final p = _p[i];
    final bound = (_range >> 11) * p;
    final int bit;
    if (_code < bound) {
      _range = bound;
      _p[i] = p + (2048 - p >> 5);
      bit = 0;
    } else {
      _range -= bound;
      _code -= bound;
      _p[i] = p - (p >> 5);
      bit = 1;
    }
    if (_range < 1 << 24) {
      _range <<= 8;
      _code = _code << 8 | _in[_ip++];
    }
    return bit;
  }

  int _tree(int base, int bits) {
    var m = 1;
    for (var i = 0; i < bits; i++) {
      m = m << 1 | _bit(base + m);
    }
    return m - (1 << bits);
  }

  int _reverseTree(int base, int bits) {
    var m = 1, value = 0;
    for (var i = 0; i < bits; i++) {
      final b = _bit(base + m);
      m = m << 1 | b;
      value |= b << i;
    }
    return value;
  }

  int _direct(int bits) {
    var value = 0;
    for (var i = 0; i < bits; i++) {
      _range >>= 1;
      final b = _code >= _range ? 1 : 0;
      if (b == 1) _code -= _range;
      value = value << 1 | b;
      if (_range < 1 << 24) {
        _range <<= 8;
        _code = _code << 8 | _in[_ip++];
      }
    }
    return value;
  }

  int _lengthAt(int base, int posState) {
    if (_bit(base) == 0) return _tree(base + 2 + (posState << 3), 3);
    if (_bit(base + 1) == 0) return 8 + _tree(base + 130 + (posState << 3), 3);
    return 16 + _tree(base + 258, 8);
  }

  void _decode(int size) {
    var left = size;
    while (left > 0) {
      final posState = _total & _posMask;
      if (_bit(_isMatch + (_state << 4) + posState) == 0) {
        final before = _total == 0 ? 0 : _back(0);
        final base =
            _literal +
            0x300 * (((_total & _literalMask) << _lc) + (before >> 8 - _lc));
        var symbol = 1;
        if (_state >= 7) {
          if (_rep0 >= _total) _bad();
          var match = _back(_rep0);
          do {
            final wanted = match >> 7 & 1;
            match <<= 1;
            final b = _bit(base + (1 + wanted << 8) + symbol);
            symbol = symbol << 1 | b;
            if (b != wanted) break;
          } while (symbol < 0x100);
        }
        while (symbol < 0x100) {
          symbol = symbol << 1 | _bit(base + symbol);
        }
        _put(symbol & 0xff);
        left--;
        _state = _state < 4
            ? 0
            : _state < 10
            ? _state - 3
            : _state - 6;
        continue;
      }
      int length;
      if (_bit(_isRep + _state) == 0) {
        _rep3 = _rep2;
        _rep2 = _rep1;
        _rep1 = _rep0;
        length = _lengthAt(_length, posState);
        _state = _state < 7 ? 7 : 10;
        final slot = _tree(_slot + (min(length, 3) << 6), 6);
        if (slot < 4) {
          _rep0 = slot;
        } else {
          final bits = (slot >> 1) - 1;
          final base = (2 | slot & 1) << bits;
          _rep0 = slot < 14
              ? base + _reverseTree(_special + base - slot, bits)
              : base + (_direct(bits - 4) << 4) + _reverseTree(_align, 4);
        }
      } else {
        if (_bit(_isRepG0 + _state) == 0) {
          if (_bit(_isRep0Long + (_state << 4) + posState) == 0) {
            _state = _state < 7 ? 9 : 11;
            _copy(1);
            left--;
            continue;
          }
        } else {
          final int distance;
          if (_bit(_isRepG1 + _state) == 0) {
            distance = _rep1;
          } else {
            if (_bit(_isRepG2 + _state) == 0) {
              distance = _rep2;
            } else {
              distance = _rep3;
              _rep3 = _rep2;
            }
            _rep2 = _rep1;
          }
          _rep1 = _rep0;
          _rep0 = distance;
        }
        length = _lengthAt(_repLength, posState);
        _state = _state < 7 ? 8 : 11;
      }
      length += 2;
      if (length > left) _bad();
      _copy(length);
      left -= length;
    }
  }

  void _copy(int length) {
    if (_rep0 >= _total || _rep0 >= _size) _bad();
    for (var i = 0; i < length; i++) {
      _put(_back(_rep0));
    }
  }
}

abstract interface class _Sum {
  void add(Uint8List data);
  bool matches(Uint8List expected);
}

final class _Crc32 implements _Sum {
  static final table = _table(0xedb88320);
  int _value = 0xffffffff;

  @override
  void add(Uint8List data) {
    var v = _value;
    for (final b in data) {
      v = table[(v ^ b) & 0xff] ^ v >> 8;
    }
    _value = v;
  }

  int get value => _value ^ 0xffffffff;

  @override
  bool matches(Uint8List expected) => value == _le32(expected, 0);
}

final class _Crc64 implements _Sum {
  static final _t = _table(0xc96c5795 << 32 | 0xd7870f42);
  int _value = -1;

  @override
  void add(Uint8List data) {
    var v = _value;
    for (final b in data) {
      v = _t[(v ^ b) & 0xff] ^ v >>> 8;
    }
    _value = v;
  }

  @override
  bool matches(Uint8List expected) =>
      ~_value == (_le32(expected, 0) | _le32(expected, 4) << 32);
}

List<int> _table(int polynomial) => [
  for (var i = 0; i < 256; i++)
    Iterable<int>.generate(8)
        .fold(i, (v, _) => v & 1 == 1 ? v >>> 1 ^ polynomial : v >>> 1),
];

int _crc32(Uint8List data, int from, int to) =>
    (_Crc32()..add(Uint8List.sublistView(data, from, to))).value;
