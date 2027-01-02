// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';

import 'package:storage_core/language.dart';
import 'package:xml/xml.dart';

import 'dash.dart';
import 'outputs.dart';
import 'recorder.dart';
import 'track_merger.dart';

/// A DASH manifest that cannot be recorded. The message is for the user;
/// [drm]: because it is protected, [finished]: because it is a film.
final class DashRefused implements Exception {
  const DashRefused(this.message, {this.drm = false, this.finished = false});
  final String message;
  final bool drm;
  final bool finished;

  @override
  String toString() => message;
}

/// A track of a DASH channel, the same from one period to the next.
final class DashTrack {
  DashTrack._(this.sound, this.name, this.language, this.described);

  final bool sound;
  final String name;
  final String? language;
  final bool described;

  /// Segments of the last reading: start, on the clock of the presentation,
  /// and number given by us.
  List<({int at, int end, int number})> _known = const [];

  /// Last segment that ends by [instant], so as to go on from the next one.
  int? lastBefore(int instant) {
    if (_known.isEmpty) return null;
    // Rounding must not take the same one again.
    const near = TrackMerger.second ~/ 20;
    final next = _known.where((s) => s.end > instant + near).firstOrNull;
    return next == null ? _known.last.number : next.number - 1;
  }

  /// The segments have no number that holds everywhere: with a timeline only
  /// their time counts. Here they get one, the same at every reading.
  int _number(List<({int at, int end})> now) {
    final first = now.first, length = max(1, first.end - first.at);
    int steps(int ticks) => (ticks / length).round();
    int out() {
      if (_known.isEmpty) return steps(first.at);
      // Both in order: one pass, also with a whole day of segments.
      var j = 0;
      for (final (i, s) in now.indexed) {
        final near = s.end - s.at;
        while (j < _known.length && (s.at - _known[j].at) * 2 >= near) {
          j++;
        }
        if (j == _known.length) break;
        if ((_known[j].at - s.at).abs() * 2 < near) return _known[j].number - i;
      }
      final last = _known.last, old = _known.first;
      return first.at > last.at
          ? last.number + max(1, steps(first.at - last.at))
          : old.number - max(1, steps(old.at - first.at));
    }

    final n = out();
    _known = [
      for (final (i, s) in now.indexed) (at: s.at, end: s.end, number: n + i),
    ];
    return n;
  }
}

/// Reads the manifest of a live DASH channel as if it were a set of HLS
/// playlists, one for each track to record: the best video and every language.
///
/// All the times are brought to the clock of the presentation, a single one for
/// every track and period, as the standard wants (ISO/IEC 23009-1, 5.3.9.6).
final class DashReader {
  late XmlElement _mpd;
  late Uri _base;
  DateTime _readAt = DateTime.now();

  /// The clock of the source, from that of this computer.
  Duration _skew = Duration.zero;

  final _tracks = <DashTrack>[];

  /// The tracks, the video first and the main sound right after.
  List<DashTrack> get tracks => List.unmodifiable(_tracks);

  /// How long ago it was read.
  Duration get age => DateTime.now().difference(_readAt);

  /// A new reading of the manifest, arrived from [base].
  void read(String text, Uri base) {
    final XmlDocument xml;
    try {
      xml = XmlDocument.parse(text.replaceFirst('\ufeff', ''));
    } on XmlException {
      throw DashRefused(_unreadable);
    }
    final mpd = xml.rootElement;
    if (mpd.localName != 'MPD') throw DashRefused(_unreadable);
    if (mpd.descendantElements.any((e) => e.localName == 'ContentProtection')) {
      throw DashRefused(ServedChannel.notRecordedDrm, drm: true);
    }
    _mpd = mpd;
    _base = _baseOf(mpd, base);
    _readAt = DateTime.now();
    final clock = _children(mpd, 'UTCTiming')
        .where((e) => '${e.getAttribute('schemeIdUri')}'.contains(':direct:'))
        .map((e) => DateTime.tryParse(e.getAttribute('value') ?? ''))
        .nonNulls
        .firstOrNull;
    _skew = clock?.difference(_readAt) ?? Duration.zero;
    if (_tracks.isEmpty) {
      if (ended) {
        throw DashRefused('', finished: true);
      }
      _choose();
    }
  }

  /// It is no longer live: nothing will be added.
  bool get ended => _mpd.getAttribute('type') != 'dynamic';

  static String get _unreadable =>
      tr('Unreadable DASH manifest', 'Manifest DASH non leggibile');

  static String get _unsupported => tr(
    'This kind of DASH stream cannot be recorded',
    'Questo tipo di flusso DASH non si può registrare',
  );

  // ----------------------------------------------------------- the tracks

  void _choose() {
    final period = _children(_mpd, 'Period').lastOrNull;
    if (period == null) throw DashRefused(_unreadable);
    final found = <DashTrack>[];
    for (final set in _sets(period)) {
      final kind = _kind(set);
      if (kind == null) continue;
      final sound = kind == 'audio';
      if (!sound && found.any((t) => !t.sound)) continue;
      final track = _describe(set, sound: sound);
      // The same language in another codec is not another track.
      if (found.any((t) => _same(t, track))) continue;
      found.add(track);
    }
    final video = found.where((t) => !t.sound).firstOrNull;
    if (video == null) throw DashRefused(_unsupported);
    final sounds = found.where((t) => t.sound).toList();
    final main = sounds.where((t) => !t.described).firstOrNull;
    _tracks
      ..add(video)
      ..addAll([?main, ...sounds.where((t) => t != main)].take(8));
  }

  static bool _same(DashTrack a, DashTrack b) =>
      a.sound == b.sound &&
      (!a.sound ||
          a.language == b.language &&
              a.described == b.described &&
              a.name == b.name);

  static DashTrack _describe(XmlElement set, {required bool sound}) {
    if (!sound) return DashTrack._(false, '', null, false);
    final described = set.childElements.any(
      (e) => switch (e.localName) {
        'Role' => e.getAttribute('value') == 'description',
        'Accessibility' =>
          '${e.getAttribute('schemeIdUri')}'.contains('AudioPurpose') &&
                  e.getAttribute('value') == '1' ||
              e.getAttribute('value') == 'description',
        _ => false,
      },
    );
    final label =
        set.getAttribute('label') ??
        _children(set, 'Label').firstOrNull?.innerText.trim();
    return DashTrack._(
      true,
      label ?? (described ? 'AD' : ''),
      set.getAttribute('lang'),
      described,
    );
  }

  /// The sets that can be recorded, the main ones first.
  static List<XmlElement> _sets(XmlElement period) {
    final all = _children(period, 'AdaptationSet').where((s) {
      // Pictures for the time bar, not for watching.
      return !s.childElements.any(
        (e) => '${e.getAttribute('schemeIdUri')}'.contains('trickmode'),
      );
    }).toList();
    bool main(XmlElement s) =>
        _children(s, 'Role').any((r) => r.getAttribute('value') == 'main');
    // The sound most players can read counts more than the others.
    bool plain(XmlElement s) => [
      s,
      ..._children(s, 'Representation'),
    ].any((e) => '${e.getAttribute('codecs')}'.startsWith('mp4a'));
    int rank(XmlElement s) => _kind(s) != 'audio'
        ? -_best(s).bandwidth
        : (main(s) ? 0 : 2) + (plain(s) ? 0 : 1);
    final order = {for (final (i, s) in all.indexed) s: (rank(s), i)};
    return all..sort((a, b) {
      final (ra, ia) = order[a]!;
      final (rb, ib) = order[b]!;
      return ra != rb ? ra.compareTo(rb) : ia.compareTo(ib);
    });
  }

  /// `video`, `audio`, or `null` if it is something else or not MP4.
  static String? _kind(XmlElement set) {
    final r = _children(set, 'Representation').firstOrNull;
    final type = set.getAttribute('mimeType') ?? r?.getAttribute('mimeType');
    return switch (type) {
      'video/mp4' => 'video',
      'audio/mp4' => 'audio',
      _ => null,
    };
  }

  static ({XmlElement? element, int bandwidth}) _best(XmlElement set) {
    XmlElement? best;
    var bandwidth = -1;
    for (final r in _children(set, 'Representation')) {
      final b = int.tryParse(r.getAttribute('bandwidth') ?? '') ?? 0;
      if (b > bandwidth) {
        best = r;
        bandwidth = b;
      }
    }
    return (element: best, bandwidth: bandwidth);
  }

  // --------------------------------------------------------- the segments

  /// The segments of [track] that the source has now.
  MediaPlaylist playlist(DashTrack track) {
    final all = <({int at, int end, HlsSegment segment})>[];
    final periods = _children(_mpd, 'Period').toList();
    var next = Duration.zero;
    for (final (i, period) in periods.indexed) {
      final start = _duration(period.getAttribute('start')) ?? next;
      final length = _duration(period.getAttribute('duration'));
      next = start + (length ?? Duration.zero);
      final after = i + 1 < periods.length
          ? _duration(periods[i + 1].getAttribute('start'))
          : null;
      final end = after ?? (length == null ? null : next);
      final set = _sets(period)
          .where(
            (s) =>
                _kind(s) == (track.sound ? 'audio' : 'video') &&
                _same(_describe(s, sound: track.sound), track),
          )
          .firstOrNull;
      final r = set == null ? null : _best(set).element;
      if (r == null) continue;
      final found = _segments(period, set!, r, start, end);
      for (final (n, s) in found.indexed) {
        all.add((
          at: s.at,
          end: s.end,
          segment: (
            uri: s.uri,
            map: s.map,
            jump: n == 0 && all.isNotEmpty,
            key: null,
            mapKey: null,
            seconds: (s.end - s.at) / TrackMerger.second,
            shift: s.shift,
          ),
        ));
      }
    }
    final target = all.fold<int>(
      1,
      (n, s) => max(n, ((s.end - s.at) / TrackMerger.second).ceil()),
    );
    final first = all.isEmpty
        ? 0
        : track._number([for (final s in all) (at: s.at, end: s.end)]);
    return MediaPlaylist(first, target, [
      for (final s in all) s.segment,
    ], ended: ended);
  }

  List<({int at, int end, int shift, String uri, String map})> _segments(
    XmlElement period,
    XmlElement set,
    XmlElement r,
    Duration start,
    Duration? end,
  ) {
    final levels = [
      for (final e in [r, set, period])
        ?_children(e, 'SegmentTemplate').firstOrNull,
    ];
    String? value(String name) =>
        levels.map((e) => e.getAttribute(name)).nonNulls.firstOrNull;
    int number(String name, int usual) =>
        int.tryParse(value(name) ?? '') ?? usual;
    final media = value('media'), init = value('initialization');
    // Lists of files and single files are for films.
    if (media == null || init == null) throw DashRefused(_unsupported);
    final base = _baseOf(r, _baseOf(set, _baseOf(period, _base)));
    DashTemplate? template(String text) => DashTemplate.parse(
      text,
      base,
      id: r.getAttribute('id') ?? '',
      bandwidth: r.getAttribute('bandwidth') ?? '0',
    );
    final file = template(media), map = template(init)?.fill(const {});
    if (file == null || map == null) throw DashRefused(_unreadable);

    final scale = max(1, number('timescale', 1));
    final origin = number('presentationTimeOffset', 0);
    final startNumber = number('startNumber', 1);
    int ticks(int v) {
      final rest = v % scale;
      return (v - rest) ~/ scale * TrackMerger.second +
          rest * TrackMerger.second ~/ scale;
    }

    final opening =
        start.inMicroseconds *
        TrackMerger.second ~/
        Duration.microsecondsPerSecond;
    // From the clock of the track to that of the presentation.
    final shift = opening - ticks(origin);
    final out = <({int at, int end, int shift, String uri, String map})>[];
    void add(int number, int time, int duration) {
      final uri = file.fill({'n': '$number', 't': '$time', 's': '1'});
      if (uri == null) return;
      out.add((
        at: ticks(time) + shift,
        end: ticks(time + duration) + shift,
        shift: shift,
        uri: '$uri',
        map: '$map',
      ));
    }

    // Where the source has got to, on the clock of the track.
    final live = _elapsed(start);
    final edge = [
      if (end != null) end - start,
      ?live,
    ].fold<Duration?>(null, (a, b) => a == null || b < a ? b : a);
    final limit = edge == null
        ? null
        : origin +
              edge.inMicroseconds * scale ~/ Duration.microsecondsPerSecond;

    final timeline = levels
        .map((e) => _children(e, 'SegmentTimeline').firstOrNull)
        .nonNulls
        .firstOrNull;
    if (timeline != null) {
      var number = startNumber, time = 0;
      final rows = _children(timeline, 'S').toList();
      for (final (i, s) in rows.indexed) {
        int? field(String name) => int.tryParse(s.getAttribute(name) ?? '');
        time = field('t') ?? time;
        final d = field('d') ?? 0;
        if (d <= 0) throw DashRefused(_unreadable);
        var times = (field('r') ?? 0) + 1;
        if (times <= 0) {
          // Repeated up to the next row, or as far as the source has got.
          final to = i + 1 < rows.length
              ? int.tryParse(rows[i + 1].getAttribute('t') ?? '')
              : limit;
          times = to == null ? 1 : (to - time) ~/ d;
        }
        // A day of very short segments: beyond, the manifest is wrong.
        if (times > 200000) throw DashRefused(_unreadable);
        for (var n = 0; n < times; n++) {
          add(number++, time, d);
          time += d;
        }
      }
      return out;
    }
    final d = number('duration', 0);
    if (d <= 0 || limit == null) throw DashRefused(_unsupported);
    final count = (limit - origin) ~/ d;
    final depth =
        _duration(_mpd.getAttribute('timeShiftBufferDepth')) ??
        const Duration(minutes: 1);
    final window =
        depth.inMicroseconds * scale ~/ Duration.microsecondsPerSecond ~/ d;
    // The period may have ended before the window of what is still there.
    final now = live == null
        ? count
        : live.inMicroseconds * scale ~/ Duration.microsecondsPerSecond ~/ d;
    for (int n = max(0, now - min(window, 5000)); n < count; n++) {
      add(startNumber + n, origin + n * d, d);
    }
    return out;
  }

  /// Time gone by since a period began at [start] (`null` = not known).
  Duration? _elapsed(Duration start) {
    final since = DateTime.tryParse(
      _mpd.getAttribute('availabilityStartTime') ?? '',
    );
    if (since == null) return null;
    final gone = DateTime.now().add(_skew).difference(since) - start;
    return gone.isNegative ? Duration.zero : gone;
  }

  static final _iso = RegExp(
    r'^P(?:([\d.]+)D)?(?:T(?:([\d.]+)H)?(?:([\d.]+)M)?(?:([\d.]+)S)?)?$',
  );

  static Duration? _duration(String? text) {
    final m = _iso.firstMatch(text?.trim() ?? '');
    if (m == null) return null;
    double n(int i) => double.tryParse(m[i] ?? '') ?? 0;
    return Duration(
      microseconds:
          ((n(1) * 86400 + n(2) * 3600 + n(3) * 60 + n(4)) *
                  Duration.microsecondsPerSecond)
              .round(),
    );
  }

  static Iterable<XmlElement> _children(XmlElement e, String name) =>
      e.childElements.where((c) => c.localName == name);

  static Uri _baseOf(XmlElement e, Uri from) {
    final text = _children(e, 'BaseURL').firstOrNull?.innerText.trim();
    if (text == null) return from;
    try {
      return from.resolve(text);
    } on FormatException {
      return from;
    }
  }
}
