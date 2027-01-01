// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';
import 'dart:typed_data';

import 'package:storage_core/language.dart';

import 'track_merger.dart';

/// Packets of a PES, with where they are in the segment.
final class _TsUnit extends MergeUnit {
  _TsUnit(this.data, this.pid) : super(0, 0);

  final Uint8List data;
  final int pid;
  final packets = <int>[];
  int? time;

  /// A player can start from here.
  bool entry = false;

  @override
  int get size => packets.length * 188;
}

typedef _Stream = ({int type, Uint8List info});

final class _Input {
  int? pmt;
  int? pcr;
  final sections = <int, BytesBuilder>{};
  var streams = <int, _Stream>{};

  /// End of the last audio frame, for segments without their own time.
  int? packedEnd;
}

/// Single MPEG-TS from HLS renditions in MPEG-TS, or in MPEG-TS for the video
/// and bare AAC for the audio. The packets stay as they are: only their PID
/// and counter change, and the tables are rewritten.
final class TsMerger extends TrackMerger {
  static const _pmtPid = 0x1000;

  final _inputs = <MergeTrack, _Input>{};
  final _pids = <(MergeTrack, int), int>{};
  final _counters = <int, int>{};
  Uint8List _pmt = Uint8List(0);
  int _version = -1;
  int _sinceTables = 0;

  @override
  String get extension => 'ts';

  /// The clock of MPEG-TS has 33 bits: it restarts every 26 and a half hours.
  @override
  int get period => 1 << 33;

  @override
  List<MergeUnit> split(MergeTrack track, Uint8List segment) {
    final input = _inputs[track] ??= _Input();
    final data = _bare(segment) ? _wrap(input, segment) : segment;
    final units = <_TsUnit>[];
    final open = <int, _TsUnit>{};
    final orphans = <int>[];
    var i = 0;
    while (i < data.length &&
        (data[i] != 0x47 || (i + 188 < data.length && data[i + 188] != 0x47))) {
      i++;
    }
    for (; i + 188 <= data.length; i += 188) {
      if (data[i] != 0x47) continue;
      final pid = (data[i + 1] & 0x1f) << 8 | data[i + 2];
      final start = data[i + 1] & 0x40 != 0, control = data[i + 3] >> 4 & 3;
      var body = i + 4;
      if (control & 2 != 0) body += 1 + data[body];
      final payload = control & 1 != 0 && body < i + 188;
      if (pid == 0 || pid == input.pmt) {
        if (payload) _table(input, pid, data, body, i + 188, start);
        continue;
      }
      final known = input.streams.containsKey(pid);
      if (!known && !(pid == input.pcr && track == tracks.firstOrNull)) {
        continue;
      }
      if (data[i + 3] & 0xc0 != 0) {
        throw MergeRefused(
          tr(
            'Encrypted stream: it cannot be recorded',
            'Stream cifrato: non si può registrare',
          ),
        );
      }
      if (known && start && payload) {
        final u = open[pid] = _TsUnit(data, pid)
          ..time = _timeOf(data, body, i + 188)
          ..entry = control & 2 != 0 && data[i + 4] > 0 && data[i + 5] & 64 > 0;
        u.packets
          ..addAll(units.isEmpty ? orphans : const [])
          ..add(i);
        units.add(u);
      } else {
        // The tail of a PES, or a clock: it goes with what was there.
        ((open[pid] ?? units.lastOrNull)?.packets ?? orphans).add(i);
      }
    }
    final first = units.map((u) => u.time).nonNulls.firstOrNull;
    if (first == null) return const [];
    // Order of arrival, with times that never go back.
    var at = first;
    for (final u in units) {
      if (u.time case final t?) {
        final d = (t - at) % period;
        if (d < period ~/ 2) at += d;
      }
      u.at = at;
    }
    for (var k = 0; k < units.length; k++) {
      units[k].end = k + 1 < units.length ? units[k + 1].at : units[k].at;
    }
    return units;
  }

  static int? _timeOf(Uint8List d, int p, int end) {
    if (p + 14 > end || d[p] != 0 || d[p + 1] != 0 || d[p + 2] != 1) {
      return null;
    }
    if (d[p + 6] & 0xc0 != 0x80 || d[p + 7] & 0x80 == 0) return null;
    final at = d[p + 7] & 0x40 != 0 && p + 19 <= end ? p + 14 : p + 9;
    return (d[at] >> 1 & 7) << 30 |
        d[at + 1] << 22 |
        (d[at + 2] >> 1) << 15 |
        d[at + 3] << 7 |
        d[at + 4] >> 1;
  }

  void _table(
    _Input input,
    int pid,
    Uint8List d,
    int from,
    int end,
    bool start,
  ) {
    var at = from;
    if (start) {
      at += 1 + d[from];
      input.sections[pid] = BytesBuilder();
    }
    if (at >= end) return;
    final builder = input.sections[pid];
    if (builder == null) return;
    builder.add(Uint8List.sublistView(d, at, end));
    final s = builder.toBytes();
    if (s.length < 3) return;
    final length = 3 + ((s[1] & 0xf) << 8 | s[2]);
    if (s.length < length || length < 12) return;
    input.sections.remove(pid);
    if (pid == 0 && s[0] == 0) {
      for (var i = 8; i + 4 <= length - 4; i += 4) {
        if (s[i] == 0 && s[i + 1] == 0) continue;
        input.pmt = (s[i + 2] & 0x1f) << 8 | s[i + 3];
        break;
      }
    } else if (pid == input.pmt && s[0] == 2) {
      input.pcr = (s[8] & 0x1f) << 8 | s[9];
      final streams = <int, _Stream>{};
      var i = 12 + ((s[10] & 0xf) << 8 | s[11]);
      while (i + 5 <= length - 4) {
        final n = (s[i + 3] & 0xf) << 8 | s[i + 4];
        if (i + 5 + n > length - 4) break;
        streams[(s[i + 1] & 0x1f) << 8 | s[i + 2]] = (
          type: s[i],
          info: s.sublist(i + 5, i + 5 + n),
        );
        i += 5 + n;
      }
      input.streams = streams;
    }
  }

  int _out(MergeTrack track, int pid) => _pids[(track, pid)] ??= () {
    final used = {_pmtPid, ..._pids.values};
    var out = pid;
    while (used.contains(out)) {
      out = out < 0x1100 ? 0x1100 : out + 1;
    }
    return out;
  }();

  /// The PIDs too: a player that has chosen a language finds it by its PID, and
  /// the one of each track depends on the order of arrival.
  @override
  Map<String, Object?>? position(String Function(MergeTrack t) name) {
    final out = super.position(name);
    if (out == null) return null;
    final pids = <String, Map<String, int>>{};
    for (final MapEntry(key: (track, pid), value: to) in _pids.entries) {
      (pids[name(track)] ??= {})['$pid'] = to;
    }
    return out..['pids'] = pids;
  }

  @override
  Map<MergeTrack, int> restore(
    Map<String, Object?> position,
    MergeTrack? Function(String name) track,
  ) {
    if (position['pids'] case final Map<String, Object?> saved) {
      for (final MapEntry(:key, :value) in saved.entries) {
        final t = track(key);
        if (t == null || value is! Map<String, Object?>) continue;
        for (final MapEntry(key: pid, value: to) in value.entries) {
          if ((int.tryParse(pid), to) case (final int pid, final int to)) {
            _pids[(t, pid)] = to;
          }
        }
      }
    }
    return super.restore(position, track);
  }

  @override
  Uint8List render(MergeUnit unit) {
    unit as _TsUnit;
    final out = BytesBuilder(copy: false);
    final table = _program();
    final fresh = !_same(table, _pmt);
    if (fresh) {
      _pmt = table;
      _version = (_version + 1) % 32;
    }
    if (fresh ||
        unit.entry && unit.track == tracks.first ||
        ++_sinceTables > 100) {
      _sinceTables = 0;
      out
        ..add(
          _section(0, [
            0x00, 0x01, 0xc1, 0, 0, 0, 1, //
            0xe0 | _pmtPid >> 8, _pmtPid & 0xff,
          ]),
        )
        ..add(
          _section(_pmtPid, [
            0x00, 0x01, 0xc1 | _version << 1, 0, 0, ..._pmt, //
          ]),
        );
    }
    final data = Uint8List(unit.packets.length * 188);
    for (var k = 0; k < unit.packets.length; k++) {
      final from = unit.packets[k], to = k * 188;
      data.setRange(to, to + 188, unit.data, from);
      final pid = _out(unit.track, (data[to + 1] & 0x1f) << 8 | data[to + 2]);
      data[to + 1] = data[to + 1] & 0xe0 | pid >> 8;
      data[to + 2] = pid & 0xff;
      data[to + 3] =
          data[to + 3] & 0xf0 | _count(pid, data[to + 3] & 0x10 != 0);
    }
    out.add(data);
    return out.takeBytes();
  }

  int _count(int pid, bool payload) {
    final n = ((_counters[pid] ?? 15) + (payload ? 1 : 0)) % 16;
    return _counters[pid] = n;
  }

  /// Body of the PMT: the streams of all the tracks.
  Uint8List _program() {
    final out = BytesBuilder();
    final video = tracks.first;
    final pcr = _inputs[video]?.pcr;
    final clock = pcr == null ? 0x1fff : _out(video, pcr);
    out.add([0xe0 | clock >> 8, clock & 0xff, 0xf0, 0]);
    for (final t in tracks) {
      for (final MapEntry(key: pid, value: s)
          in (_inputs[t]?.streams ?? const {}).entries) {
        final to = _out(t, pid), language = t.iso639;
        var info = s.info;
        if (t != video && language != null && !_hasLanguage(info)) {
          info = Uint8List.fromList([
            ...info, 0x0a, 4, ...language.codeUnits, t.described ? 3 : 0, //
          ]);
        }
        out.add([
          s.type, 0xe0 | to >> 8, to & 0xff, //
          0xf0 | info.length >> 8, info.length & 0xff, ...info,
        ]);
      }
    }
    return out.takeBytes();
  }

  static bool _hasLanguage(Uint8List info) {
    for (var i = 0; i + 2 <= info.length; i += 2 + info[i + 1]) {
      if (info[i] == 0x0a) return true;
    }
    return false;
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Packets with a table. [body] starts after the length.
  Uint8List _section(int pid, List<int> body) {
    final length = body.length + 4;
    final s = [pid == 0 ? 0 : 2, 0xb0 | length >> 8, length & 0xff, ...body];
    var crc = 0xffffffff;
    for (final b in s) {
      crc ^= b << 24;
      for (var i = 0; i < 8; i++) {
        crc =
            (crc << 1 ^ (crc & 0x80000000 != 0 ? 0x04c11db7 : 0)) & //
            0xffffffff;
      }
    }
    final all = [
      0, ...s, crc >> 24, crc >> 16 & 255, crc >> 8 & 255, crc & 255, //
    ];
    final out = BytesBuilder();
    for (var i = 0; i < all.length; i += 184) {
      final part = all.sublist(i, min(i + 184, all.length));
      out.add([
        0x47, (i == 0 ? 0x40 : 0) | pid >> 8, pid & 0xff, //
        0x10 | _count(pid, true), ...part,
        for (var k = part.length; k < 184; k++) 0xff,
      ]);
    }
    return out.takeBytes();
  }

  // --------------------------------------------------------------- bare AAC

  static bool _bare(Uint8List d) =>
      d.length > 4 &&
      (_isId3(d, 0) || d[0] == 0xff && d[1] & 0xf6 == 0xf0 || d[0] == 0x0b);

  static bool _isId3(Uint8List d, int i) =>
      i + 10 <= d.length &&
      d[i] == 0x49 &&
      d[i + 1] == 0x44 &&
      d[i + 2] == 0x33;

  static const _rates = [
    96000, 88200, 64000, 48000, 44100, 32000, 24000, //
    22050, 16000, 12000, 11025, 8000, 7350,
  ];
  static const _barePid = 0x101;

  /// Bare AAC (ADTS) put in MPEG-TS packets. The time is in an ID3 tag at the
  /// beginning (RFC 8216, 3.4).
  Uint8List _wrap(_Input input, Uint8List d) {
    input.streams = {_barePid: (type: 0x0f, info: Uint8List(0))};
    final out = BytesBuilder();
    var at = input.packedEnd;
    var i = 0, from = 0, frames = 0;
    double ticks = 0;
    void flush() {
      if (frames == 0) return;
      _packets(out, (at! + ticks.round()) % (1 << 33), d, from, i);
    }

    var step = 0.0;
    while (i + 7 <= d.length) {
      if (_isId3(d, i)) {
        flush();
        ticks += frames * step;
        frames = 0;
        final size = d[i + 6] << 21 | d[i + 7] << 14 | d[i + 8] << 7 | d[i + 9];
        final end = min(d.length, i + 10 + size);
        if (_stamp(d, i + 10, end) case final t?) {
          at = t;
          ticks = 0;
        }
        i = from = end;
        continue;
      }
      if (d[i] != 0xff || d[i + 1] & 0xf6 != 0xf0) {
        throw MergeRefused(
          tr(
            'Audio in a format that cannot be recorded together with the video',
            'Audio in un formato che non si può registrare insieme al video',
          ),
        );
      }
      if (at == null) {
        throw MergeRefused(
          tr(
            'The separate audio does not say how to line up with the video',
            'L\'audio separato non dice come allinearsi al video',
          ),
        );
      }
      final length = (d[i + 3] & 3) << 11 | d[i + 4] << 3 | d[i + 5] >> 5;
      final rate = d[i + 2] >> 2 & 15;
      if (length < 7 || i + length > d.length || rate >= _rates.length) break;
      step = 1024 * 90000 / _rates[rate];
      i += length;
      if (++frames == 8 || i - from > 50000) {
        flush();
        ticks += frames * step;
        frames = 0;
        from = i;
      }
    }
    flush();
    input.packedEnd = at == null
        ? null
        : (at + (ticks + frames * step).round()) % (1 << 33);
    return out.takeBytes();
  }

  static int? _stamp(Uint8List d, int from, int end) {
    const owner = 'com.apple.streaming.transportStreamTimestamp';
    var i = from;
    while (i + 10 <= end) {
      final size = d[i + 4] << 24 | d[i + 5] << 16 | d[i + 6] << 8 | d[i + 7];
      final body = i + 10;
      if (size <= 0 || body + size > end) return null;
      if (String.fromCharCodes(d, i, i + 4) == 'PRIV' &&
          size >= owner.length + 9 &&
          String.fromCharCodes(d, body, body + owner.length) == owner) {
        var t = 0;
        for (var k = 0; k < 8; k++) {
          t = t << 8 | d[body + owner.length + 1 + k];
        }
        return t & 0x1ffffffff;
      }
      i = body + size;
    }
    return null;
  }

  static void _packets(
    BytesBuilder out,
    int time,
    Uint8List d,
    int from,
    int end,
  ) {
    final length = end - from + 8;
    final pes = BytesBuilder()
      ..add([
        0, 0, 1, 0xc0, length >> 8, length & 0xff, 0x80, 0x80, 5, //
        0x21 | (time >> 30 & 7) << 1, time >> 22 & 255,
        1 | (time >> 15 & 127) << 1, time >> 7 & 255, 1 | (time & 127) << 1,
      ])
      ..add(Uint8List.sublistView(d, from, end));
    final all = pes.takeBytes();
    for (var i = 0; i < all.length;) {
      final n = min(184, all.length - i), stuffing = 184 - n;
      out
        ..add([
          0x47, (i == 0 ? 0x40 : 0) | _barePid >> 8, _barePid & 0xff, //
          stuffing == 0 ? 0x10 : 0x30,
          if (stuffing > 0) stuffing - 1,
          if (stuffing > 1) 0,
          for (var k = 2; k < stuffing; k++) 0xff,
        ])
        ..add(Uint8List.sublistView(all, i, i + n));
      i += n;
    }
  }
}
