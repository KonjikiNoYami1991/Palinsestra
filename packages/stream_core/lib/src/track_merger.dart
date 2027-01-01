// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:collection';
import 'dart:typed_data';

/// The segments cannot be put together in one file. The message is for the
/// user.
final class MergeRefused implements Exception {
  const MergeRefused(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A track (HLS rendition) to put in the file. The first one of a merger is
/// the video.
final class MergeTrack {
  MergeTrack(this.id, {this.name = '', this.language, this.described = false});

  /// What recognises it from one attempt to the next.
  final String id;
  final String name;

  /// BCP 47 tag of the playlist (`it`, `it-IT`, `ita`…).
  final String? language;

  /// Audio description, for the blind.
  final bool described;

  /// ISO 639-2 code, the one the containers want (`null` = unknown).
  String? get iso639 {
    final code = (language ?? '').toLowerCase().split(RegExp('[-_]')).first;
    if (RegExp(r'^[a-z]{3}$').hasMatch(code)) return code;
    return _iso639[code];
  }

  static const _iso639 = {
    'it': 'ita', 'en': 'eng', 'fr': 'fra', 'de': 'deu', 'es': 'spa', //
    'pt': 'por', 'sl': 'slv', 'hr': 'hrv', 'sq': 'sqi', 'ro': 'ron',
    'ru': 'rus', 'uk': 'ukr', 'pl': 'pol', 'nl': 'nld', 'sv': 'swe',
    'da': 'dan', 'no': 'nor', 'nb': 'nob', 'fi': 'fin', 'el': 'ell',
    'tr': 'tur', 'ar': 'ara', 'zh': 'zho', 'ja': 'jpn', 'ko': 'kor',
    'hu': 'hun', 'cs': 'ces', 'sk': 'slk', 'bg': 'bul', 'sr': 'srp',
    'ca': 'cat', 'eu': 'eus', 'gl': 'glg', 'he': 'heb', 'hi': 'hin',
  };

  /// What to add to the times of the next segments, in ticks: with DASH each
  /// track, in each period, can count from a place of its own.
  int shift = 0;

  /// Its segments are being fetched: the others wait for it.
  bool coming = false;

  final _queue = Queue<MergeUnit>();
  SourceClock? _timeline;

  /// End of the last data received, on the clock of [_timeline].
  int _last = 0;

  /// Length of what is waiting, in ticks.
  int _waiting = 0;

  /// Number of the segment of the last piece written, with where that piece
  /// began and ended.
  int? _written;
  int _writtenAt = 0;
  int _writtenEnd = 0;

  /// What begins up to here is already in the file.
  int? _skip;
}

/// A stretch during which the clock of the source is a single one. The tracks
/// of a channel share it: this is what keeps them synchronised.
final class SourceClock {
  SourceClock(this.order, this.last);

  final int order;

  /// Most advanced instant received.
  int last;

  /// What to subtract to go from the clock of the source to that of the file
  /// (`null` = nothing written yet).
  int? offset;
}

/// An indivisible piece of a track. Times in ticks of 1/90000 of a second.
base class MergeUnit {
  MergeUnit(this.at, this.end);

  int at;
  int end;
  int? _segment;
  late final MergeTrack track;
  late final SourceClock timeline;
  int get size => 0;
}

/// Puts the pieces of several HLS renditions in a single file, in order of
/// time and without re-encoding.
///
/// The renditions of a channel use the same clock by specification (RFC 8216,
/// 4.3.4.1 and 6.2.4), so nothing is ever moved with respect to the rest. The
/// file only grows: it can be watched while it is recorded, and an abrupt stop
/// loses at most the last seconds.
abstract base class TrackMerger {
  static const second = 90000;

  /// Beyond this wait a track that does not arrive no longer holds the others.
  static const _maxWait = 30 * second;
  static const _maxBytes = 64 * 1024 * 1024;

  final tracks = <MergeTrack>[];
  final _timelines = <SourceClock>[];
  int _bytes = 0;
  bool _started = false;

  /// Video missing from the source since the last time this was read, in ticks.
  int lost = 0;

  /// How many times the clock of the source changed.
  int get clocks => _timelines.length;

  /// Extension of the file.
  String get extension;

  /// Period after which the clock restarts from zero (`null` = never).
  int? get period;

  /// Splits [segment] into units, in order.
  List<MergeUnit> split(MergeTrack track, Uint8List segment);

  /// Bytes to write for [unit] (empty = nothing).
  Uint8List render(MergeUnit unit);

  /// Called before the first [render]. [video]: the first picture, if the file
  /// begins now.
  void begin(MergeUnit? video) {}

  /// Queues [segment]. [jump]: the playlist announces a change of clock;
  /// [number]: that of the segment, for [position].
  void add(
    MergeTrack track,
    Uint8List segment, {
    bool jump = false,
    int? number,
  }) {
    if (!tracks.contains(track)) tracks.add(track);
    final units = split(track, segment);
    if (units.isEmpty) return;
    final before = track._timeline, last = track._last;
    final shift = _place(track, units.first.at, units.last.end, jump);
    if (shift == null) return;
    final timeline = track._timeline!;
    final gap = units.first.at + shift - last;
    if (track == tracks.first && timeline == before && gap > second ~/ 2) {
      lost += gap;
    }
    for (final u in units) {
      if (track._skip case final skip? when timeline == before) {
        if (u.at + shift <= skip) continue;
      }
      u
        ..at += shift
        ..end += shift
        .._segment = number
        ..track = track
        ..timeline = timeline;
      track._queue.add(u);
      track._waiting += u.end - u.at;
      _bytes += u.size;
      if (u.end > track._last) track._last = u.end;
    }
    if (track._last > timeline.last) timeline.last = track._last;
  }

  /// [at] brought to the turn of the clock nearest to [reference].
  int _near(int at, int reference) {
    final p = period;
    if (p == null) return at;
    return at + ((reference - at) / p).round() * p;
  }

  /// Chooses the timeline of a segment and returns what to add to its times
  /// (`null` = already received, nothing to keep).
  int? _place(MergeTrack track, int first, int end, bool jump) {
    final now = track._timeline;
    if (now != null) {
      final at = _near(first, track._last), step = at - track._last;
      if (jump
          ? step.abs() <= second
          : step >= -60 * second && step <= 6 * 3600 * second) {
        // After switching to another copy of the channel, its first segments
        // may be ones already written.
        if (end + at - first <= track._last) return null;
        return at - first;
      }
    }
    for (final t in _timelines.reversed) {
      if (now != null && t.order <= now.order) break;
      final at = _near(first, t.last);
      if ((at - t.last).abs() > 60 * second) continue;
      track
        .._timeline = t
        .._last = at;
      return at - first;
    }
    final t = SourceClock(_timelines.length, first);
    _timelines.add(t);
    track
      .._timeline = t
      .._last = first;
    return 0;
  }

  /// What can be written, in order. With [all] everything that is waiting,
  /// also if a track is missing.
  Iterable<Uint8List> take({bool all = false}) sync* {
    while (true) {
      MergeTrack? next;
      var complete = true, coming = false, waiting = 0;
      for (final t in tracks) {
        if (t._queue.isEmpty) {
          complete = false;
          if (t.coming) coming = true;
          continue;
        }
        if (t._waiting > waiting) waiting = t._waiting;
        if (next == null || _before(t._queue.first, next._queue.first)) {
          next = t;
        }
      }
      if (next == null) return;
      if (!complete &&
          !all &&
          (coming || waiting < _maxWait) &&
          _bytes < _maxBytes) {
        return;
      }
      if (!_started) {
        _started = true;
        // A file that goes on is already aligned.
        final fresh = tracks.every((t) => t._skip == null);
        if (fresh) _alignStart();
        begin(fresh ? tracks.first._queue.firstOrNull : null);
        continue;
      }
      final unit = _pop(next);
      final out = render(unit);
      if (out.isNotEmpty) yield out;
    }
  }

  /// Where the file has got to, to go on from there after a restart: for each
  /// track number of the segment, start and end of the last piece; for the
  /// whole file the shift of the clock. `null` if the clock has just changed.
  Map<String, Object?>? position(String Function(MergeTrack t) name) {
    final clock = tracks.firstOrNull?._timeline;
    if (clock == null) return null;
    return {
      'offset': clock.offset,
      'tracks': {
        for (final t in tracks)
          if (t._timeline == clock && t._written != null)
            name(t): [t._written, t._writtenAt, t._writtenEnd],
      },
    };
  }

  /// Goes on from a [position]. Returns, for each track, the segment from which
  /// to take the stream again.
  Map<MergeTrack, int> restore(
    Map<String, Object?> position,
    MergeTrack? Function(String name) track,
  ) {
    final out = <MergeTrack, int>{};
    if (position['tracks'] case final Map<String, Object?> saved) {
      final clock = SourceClock(0, 0)..offset = position['offset'] as int?;
      for (final MapEntry(:key, :value) in saved.entries) {
        final t = track(key);
        if (t == null) continue;
        if (value case [final int number, final int at, final int end]) {
          t
            .._timeline = clock
            .._last = end
            .._skip = at;
          if (end > clock.last) clock.last = end;
          out[t] = number;
        }
      }
      if (out.isNotEmpty) _timelines.add(clock);
    }
    return out;
  }

  /// How far [track] has got, if it is on the same clock as the video.
  int? reached(MergeTrack track) {
    final clock = tracks.firstOrNull?._timeline;
    return clock == null || track._timeline != clock ? null : track._last;
  }

  /// True if [track] is so far ahead that it is better to let the others, still
  /// [MergeTrack.coming], catch up.
  bool isAhead(MergeTrack track) =>
      track._waiting >= _maxWait &&
      tracks.any((t) => t._queue.isEmpty && t.coming);

  /// The file ends with the last picture: what is waiting beyond it is thrown
  /// away. It is not counted as written.
  void alignEnd() {
    final video = tracks.firstOrNull;
    if (video?._timeline == null) return;
    for (final t in tracks.skip(1)) {
      while (t._queue.isNotEmpty &&
          t._queue.last.timeline == video!._timeline &&
          t._queue.last.at > video._last + second ~/ 10) {
        final u = t._queue.removeLast();
        t._waiting -= u.end - u.at;
        _bytes -= u.size;
      }
    }
  }

  /// Throws away what has arrived so far.
  void discard() {
    for (final t in tracks) {
      while (t._queue.isNotEmpty) {
        _pop(t);
      }
    }
  }

  static bool _before(MergeUnit a, MergeUnit b) =>
      a.timeline.order != b.timeline.order
      ? a.timeline.order < b.timeline.order
      : a.at < b.at;

  MergeUnit _pop(MergeTrack t) {
    final u = t._queue.removeFirst();
    t._waiting -= u.end - u.at;
    _bytes -= u.size;
    if (u._segment != null) {
      t
        .._written = u._segment
        .._writtenAt = u.at
        .._writtenEnd = u.end;
    }
    return u;
  }

  /// The file begins with the first picture: no seconds of sound alone.
  void _alignStart() {
    final video = tracks.first._queue.firstOrNull;
    if (video == null) return;
    for (final t in tracks.skip(1)) {
      while (t._queue.isNotEmpty &&
          t._queue.first.timeline == video.timeline &&
          t._queue.first.end <= video.at) {
        _pop(t);
      }
    }
  }

  /// What comes next follows what is already written without a gap (after a
  /// pause wanted by the user).
  void rebase() {
    for (final t in _timelines) {
      t.offset = null;
    }
  }
}
