// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';

/// Stretch missing in a recording.
typedef RecordingHole = ({DateTime at, Duration length});

enum RecordingQuality { good, fair, poor }

/// How a recording came out (or is coming out): bytes, speed, stretches lost
/// and errors in the stream.
final class RecordingHealth {
  RecordingHealth();

  factory RecordingHealth.fromJson(Object? data) {
    final h = RecordingHealth();
    if (data is! Map<String, Object?>) return h;
    int number(String key) => switch (data[key]) {
      final int v when v >= 0 => v,
      _ => 0,
    };
    h
      ..bytes = number('bytes')
      ..recorded = Duration(milliseconds: number('recordedMs'))
      ..errors = number('errors')
      .._lostMore = Duration(seconds: number('lostMore'))
      .._more = number('more')
      .._reached = DateTime.tryParse('${data['last']}');
    if (data['holes'] case final List<Object?> holes) {
      for (final x in holes) {
        if (x case {'at': final String at, 'seconds': final int seconds}) {
          final t = DateTime.tryParse(at);
          if (t != null) {
            h.holes.add((at: t, length: Duration(seconds: seconds)));
          }
        }
      }
    }
    return h;
  }

  /// Below this wait it is not a gap: streams arrive in waves.
  static const minHole = Duration(seconds: 3);
  static const _maxHoles = 200;
  static const _window = Duration(seconds: 15);

  int bytes = 0;

  /// Time actually recorded, for the average speed.
  Duration recorded = Duration.zero;

  /// Continuity errors of the stream (packets lost along the way).
  int errors = 0;
  final holes = <RecordingHole>[];

  /// Beyond a certain number gaps are only counted.
  int _more = 0;
  Duration _lostMore = Duration.zero;

  DateTime? _last;

  /// When the last data arrived (`null` = not since the start).
  DateTime? get last => _last;

  /// The same, also from before a restart (`null` = unknown, or paused).
  DateTime? get reached => _last ?? _reached;
  DateTime? _reached;

  final _recent = <({DateTime at, int bytes})>[];

  int get holeCount => holes.length + _more;
  Duration get lost => holes.fold(_lostMore, (sum, h) => sum + h.length);

  /// [count] bytes arrived at instant [now]. [broken]: after an interruption.
  /// [steady]: a continuous stream, where a long silence also means the source
  /// had dropped.
  void received(
    int count,
    DateTime now, {
    bool broken = false,
    bool steady = false,
  }) {
    final last = _last;
    if (last != null) {
      final pause = now.difference(last);
      if (broken && pause >= minHole || steady && pause >= minHole * 2) {
        hole(last, pause);
      } else if (!pause.isNegative) {
        recorded += pause;
      }
    }
    _last = now;
    bytes += count;
    _recent
      ..add((at: now, bytes: count))
      ..removeWhere((x) => now.difference(x.at) > _window);
  }

  /// A stretch [length] long is missing from [at].
  void hole(DateTime at, Duration length) {
    if (holes.length < _maxHoles) {
      holes.add((at: at, length: length));
    } else {
      _more++;
      _lostMore += length;
    }
  }

  /// The file goes on after a restart: the last data arrived at [last].
  void resume(DateTime last) => _last = last;

  /// The pause wanted by the user is not a gap.
  void pause() {
    _last = _reached = null;
    _recent.clear();
  }

  /// Bits per second of the last instants (`null` = not known yet).
  int? rate(DateTime now) {
    final recent = _recent.where((x) => now.difference(x.at) <= _window);
    if (recent.length < 2) return null;
    final span = now.difference(recent.first.at).inMilliseconds;
    if (span < 2000) return null;
    return recent.skip(1).fold(0, (s, x) => s + x.bytes) * 8000 ~/ span;
  }

  /// Average bits per second.
  int? get averageRate =>
      recorded.inSeconds < 5 ? null : bytes * 8000 ~/ recorded.inMilliseconds;

  /// What part of the recording is missing, from 0 to 1.
  double get missing {
    final total = recorded + lost;
    return total == Duration.zero
        ? 0.0
        : lost.inMilliseconds / max(1, total.inMilliseconds);
  }

  RecordingQuality get quality {
    final share = missing;
    // A few packets lost per hour are not noticeable.
    final perMinute = errors / max(1, recorded.inSeconds / 60);
    if (share > 0.02 || perMinute > 20) return RecordingQuality.poor;
    if (holeCount > 0 || perMinute > 1) return RecordingQuality.fair;
    return RecordingQuality.good;
  }

  Map<String, Object?> toJson() => {
    'bytes': bytes,
    'recordedMs': recorded.inMilliseconds,
    'errors': errors,
    'last': ?reached?.toUtc().toIso8601String(),
    'holes': [
      for (final h in holes)
        {'at': h.at.toUtc().toIso8601String(), 'seconds': h.length.inSeconds},
    ],
    if (_more > 0) ...{'more': _more, 'lostMore': _lostMore.inSeconds},
  };
}

/// Counts the jumps in the numbering of the MPEG-TS packets, without ever
/// touching the data.
final class TsContinuity {
  static const _packet = 188;
  final _counters = <int, int>{};
  final _carry = <int>[];

  /// Jumps found in [chunk].
  int scan(List<int> chunk) {
    final data = _carry.isEmpty ? chunk : [..._carry, ...chunk];
    _carry.clear();
    var jumps = 0, i = 0;
    while (true) {
      // Realignment: the sync byte every 188.
      while (i < data.length &&
          (data[i] != 0x47 ||
              (i + _packet < data.length && data[i + _packet] != 0x47))) {
        i++;
      }
      if (i + _packet > data.length) break;
      final pid = (data[i + 1] & 0x1f) << 8 | data[i + 2];
      final control = data[i + 3] >> 4 & 3, counter = data[i + 3] & 0xf;
      final announced =
          control & 2 != 0 && data[i + 4] > 0 && data[i + 5] & 0x80 != 0;
      if (pid != 0x1fff && control & 1 != 0) {
        final before = _counters[pid];
        // The same number twice is an allowed duplicate.
        if (before != null &&
            !announced &&
            counter != before &&
            counter != (before + 1) % 16) {
          jumps++;
        }
        _counters[pid] = counter;
      }
      i += _packet;
    }
    if (i < data.length) _carry.addAll(data.skip(i));
    return jumps;
  }

  /// The stream has restarted: the numbering may begin from scratch.
  void reset() {
    _counters.clear();
    _carry.clear();
  }
}
