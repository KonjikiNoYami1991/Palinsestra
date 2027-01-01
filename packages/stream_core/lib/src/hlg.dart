// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:typed_data';

/// Steady HLG, the same as `tv/webos/service/hlg.js`. Some broadcasters (Rai
/// 4K) declare BT.2020 SDR in the description of the video (SPS, transfer 14)
/// and HLG only in a separate message (SEI 147), which is missing from the
/// first key frame of every segment: the TV keeps leaving and entering HDR.
/// Here the description itself says HLG (transfer 18): same length, and the
/// picture is not touched.
final class SteadyHlg {
  SteadyHlg._(this._pairs);

  /// Descriptions as they arrive, and as they must be.
  final List<(Uint8List, Uint8List)> _pairs;

  static const _sps = 33, _sei = 39;

  /// Larger than this it is not just the header of an MP4.
  static const largestHeader = 200000;

  static final _inPlaylist = RegExp(
    '^#EXT-X-STREAM-INF:.*VIDEO-RANGE=HLG',
    multiLine: true,
  );

  /// True if the HLS playlist [text] says that the video is HLG.
  static bool inPlaylist(String text) => _inPlaylist.hasMatch(text);

  /// What to correct in a stream, from its MP4 header; `null` = nothing.
  /// [sure]: the playlist already said HLG; otherwise the header must.
  static SteadyHlg? learn(Uint8List init, {bool sure = false}) {
    if (init.length > largestHeader || _find(init, _ftyp, 0) != 4) return null;
    final at = _find(init, _hvcC, 0);
    if (at < 4) return null;
    final units = <Uint8List>[];
    try {
      final data = ByteData.sublistView(init);
      var i = at + 4 + 23;
      for (var arrays = init[i - 1]; arrays > 0; arrays--) {
        var count = data.getUint16(i + 1);
        for (i += 3; count > 0; count--) {
          final end = i + 2 + data.getUint16(i);
          units.add(Uint8List.sublistView(init, i + 2, end));
          i = end;
        }
      }
    } on RangeError {
      return null;
    }
    int type(Uint8List u) => u.isEmpty ? -1 : (u[0] >> 1) & 63;
    if (!sure && !units.any((u) => type(u) == _sei && _saysHlg(u))) return null;
    final pairs = [
      for (final u in units)
        if (type(u) == _sps)
          if (_declared(u) case final to?) (Uint8List.fromList(u), to),
    ];
    return pairs.isEmpty ? null : SteadyHlg._(pairs);
  }

  /// Corrects [data] in place.
  void apply(Uint8List data) {
    for (final (from, to) in _pairs) {
      for (var i = _find(data, from, 0); i >= 0;) {
        data.setAll(i, to);
        i = _find(data, from, i + from.length);
      }
    }
  }

  /// The same on a stream that arrives in pieces, wherever they are split.
  Stream<List<int>> through(Stream<List<int>> chunks) async* {
    final keep =
        _pairs.map((p) => p.$1.length).reduce((a, b) => a > b ? a : b) - 1;
    var tail = Uint8List(0);
    await for (final c in chunks) {
      final all =
          (BytesBuilder(copy: false)
                ..add(tail)
                ..add(c))
              .toBytes();
      // With an empty tail it could be the source's own buffer.
      final mine = tail.isEmpty ? Uint8List.fromList(all) : all;
      apply(mine);
      final cut = mine.length > keep ? mine.length - keep : 0;
      tail = Uint8List.sublistView(mine, cut);
      if (cut > 0) yield Uint8List.sublistView(mine, 0, cut);
    }
    if (tail.isNotEmpty) yield tail;
  }

  static final _ftyp = Uint8List.fromList('ftyp'.codeUnits);
  static final _hvcC = Uint8List.fromList('hvcC'.codeUnits);

  static int _find(Uint8List data, Uint8List what, int from) {
    final first = what[0], last = data.length - what.length;
    for (var i = from; i <= last; i++) {
      if (data[i] != first) continue;
      var n = 1;
      while (n < what.length && data[i + n] == what[n]) {
        n++;
      }
      if (n == what.length) return i;
    }
    return -1;
  }

  static String _byte(int n) => n.toRadixString(2).padLeft(8, '0');

  /// Colours present, primaries BT.2020 (9), this transfer, matrix BT.2020 (9).
  static String _colours(int transfer) =>
      '1${_byte(9)}${_byte(transfer)}${_byte(9)}';

  /// The same SPS that declares HLG; `null` if it does not declare BT.2020 SDR.
  static Uint8List? _declared(Uint8List sps) {
    final bits = sps.map(_byte).join(), sdr = _colours(14);
    final i = bits.indexOf(sdr);
    // Twice would mean that one is a coincidence: better not to touch it.
    if (i < 0 || bits.indexOf(sdr, i + 1) >= 0) return null;
    final now = bits.replaceRange(i, i + sdr.length, _colours(18));
    return Uint8List.fromList([
      for (var b = 0; b < now.length; b += 8)
        int.parse(now.substring(b, b + 8), radix: 2),
    ]);
  }

  /// True if this SEI says "the preferred transfer is HLG".
  static bool _saysHlg(Uint8List sei) {
    var i = 2;
    int? number() {
      var n = 0;
      while (i < sei.length && sei[i] == 255) {
        n += 255;
        i++;
      }
      return i < sei.length ? n + sei[i++] : null;
    }

    while (i + 2 < sei.length) {
      final type = number(), size = number();
      if (type == null || size == null) return false;
      if (type == 147) return i < sei.length && sei[i] == 18;
      i += size;
    }
    return false;
  }
}
