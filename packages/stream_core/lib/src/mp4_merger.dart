// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:storage_core/language.dart';

import 'track_merger.dart';

/// Position of an ISO BMFF box: [start] of the header, [body], [end].
typedef _Box = ({String type, int start, int body, int end});

Iterable<_Box> _boxes(Uint8List d, int from, int to) sync* {
  final b = ByteData.sublistView(d);
  var i = from;
  while (i + 8 <= to) {
    var size = b.getUint32(i), head = 8;
    if (size == 1 && i + 16 <= to) {
      size = b.getUint64(i + 8);
      head = 16;
    } else if (size == 0) {
      size = to - i;
    }
    if (size < head || i + size > to) return;
    yield (
      type: latin1.decode(Uint8List.sublistView(d, i + 4, i + 8)),
      start: i,
      body: i + head,
      end: i + size,
    );
    i += size;
  }
}

Uint8List _box(String type, List<List<int>> parts) {
  final size = parts.fold(8, (n, p) => n + p.length);
  final out = Uint8List(size);
  ByteData.sublistView(out).setUint32(0, size);
  out.setRange(4, 8, latin1.encode(type));
  var i = 8;
  for (final p in parts) {
    out.setRange(i, i + p.length, p);
    i += p.length;
  }
  return out;
}

List<int> _u32(int v) => [
  v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255, //
];
List<int> _u64(int v) => [..._u32(v >> 32), ..._u32(v)];

/// [ticks] of [from] per second, counted in units of [to] per second, without
/// overflowing with the times of a live stream (seconds since 1970).
int _scale(int ticks, int from, int to) {
  final rest = ticks % from;
  return (ticks - rest) ~/ from * to + rest * to ~/ from;
}

/// A track described by an initialisation segment.
final class _Trak {
  _Trak(this.id, this.kind, this.scale, this.entry, this.box, this.trex);

  final int id;

  /// `vide`, `soun`…
  final String kind;
  final int scale;

  /// `stsd`, that is codec and parameters.
  final Uint8List entry;
  final Uint8List box;
  final ({int duration, int size, int flags}) trex;

  bool sameAs(_Trak o) =>
      kind == o.kind &&
      scale == o.scale &&
      base64.encode(entry) == base64.encode(o.entry);
}

/// Everything that is needed of an initialisation segment.
List<_Trak> _readInit(Uint8List d) {
  final out = <_Trak>[];
  final b = ByteData.sublistView(d);
  for (final moov in _boxes(d, 0, d.length)) {
    if (moov.type != 'moov') continue;
    final inside = _boxes(d, moov.body, moov.end).toList();
    final extends_ = <int, ({int duration, int size, int flags})>{};
    for (final x in inside.where((x) => x.type == 'mvex')) {
      for (final t in _boxes(d, x.body, x.end)) {
        if (t.type != 'trex') continue;
        extends_[b.getUint32(t.body + 4)] = (
          duration: b.getUint32(t.body + 12),
          size: b.getUint32(t.body + 16),
          flags: b.getUint32(t.body + 20),
        );
      }
    }
    for (final t in inside.where((x) => x.type == 'trak')) {
      int? id, scale;
      String? kind;
      Uint8List? entry;
      void visit(_Box x) {
        switch (x.type) {
          case 'mdia' || 'minf' || 'stbl':
            _boxes(d, x.body, x.end).forEach(visit);
          case 'tkhd':
            id = b.getUint32(x.body + (d[x.body] == 1 ? 20 : 12));
          case 'mdhd':
            scale = b.getUint32(x.body + (d[x.body] == 1 ? 20 : 12));
          case 'hdlr':
            kind = latin1.decode(d.sublist(x.body + 8, x.body + 12));
          case 'stsd':
            entry = d.sublist(x.start, x.end);
        }
      }

      _boxes(d, t.body, t.end).forEach(visit);
      if (id == null || (scale ?? 0) <= 0 || kind == null || entry == null) {
        continue;
      }
      out.add(
        _Trak(
          id!,
          kind!,
          scale!,
          entry!,
          d.sublist(t.start, t.end),
          extends_[id] ?? (duration: 0, size: 0, flags: 0),
        ),
      );
    }
    return out;
  }
  return out;
}

/// True if the initialisation segment [init] declares protected tracks: they
/// are never recorded.
bool isProtectedInit(Uint8List init) => _readInit(init).any((t) {
  return _boxes(
    t.entry,
    16,
    t.entry.length,
  ).any((e) => e.type == 'encv' || e.type == 'enca' || e.type == 'encs');
});

final class _Fragment extends MergeUnit {
  _Fragment(
    super.at,
    super.end,
    this.data,
    this.moof,
    this.from,
    this.to,
    this.shift,
  );

  /// Already counted in the times ([MergeTrack.shift]).
  final int shift;

  final Uint8List data;
  final _Box moof;

  /// The media data, from the first `mdat` to the last.
  final int from;
  final int to;

  @override
  int get size => to - moof.start;
}

/// Single fragmented MP4 from HLS renditions in fragmented MP4 (CMAF). The
/// samples are not touched: the headers are rewritten, with the numbers of the
/// tracks and a clock that starts from zero.
final class Mp4Merger extends TrackMerger {
  final _inits = <MergeTrack, List<_Trak>>{};
  final _movies = <MergeTrack, int>{};

  /// Number in the file of each track.
  final _ids = <(MergeTrack, int), int>{};

  /// Tracks of the file that is being continued.
  List<_Trak>? _inFile;
  Uint8List? _header;
  int _end = 0;
  int _sequence = 0;
  bool _open = false;

  /// The source changed format halfway through: what follows may not play.
  bool changed = false;

  @override
  String get extension => 'mp4';

  @override
  int? get period => null;

  /// Initialisation segment of [track], the movie time scale included.
  void setInit(MergeTrack track, Uint8List init) {
    if (isProtectedInit(init)) {
      throw MergeRefused(
        tr(
          'Protected channel (DRM): it can only be watched, not recorded',
          'Canale protetto (DRM): si può solo guardare, non registrare',
        ),
      );
    }
    final traks = _readInit(init)
        .where((t) => t.kind == 'vide' || t.kind == 'soun')
        .toList();
    if (traks.isEmpty) {
      throw MergeRefused(
        tr('Unreadable MP4 stream', 'Flusso MP4 non leggibile'),
      );
    }
    final old = _inits[track];
    _inits[track] = traks;
    _movies[track] = _movieScale(init);
    if (!_open || old == null) return;
    var same = old.length == traks.length;
    for (var i = 0; same && i < old.length; i++) {
      same = old[i].sameAs(traks[i]);
      final id = _ids[(track, old[i].id)];
      if (same && id != null) _ids[(track, traks[i].id)] = id;
    }
    if (!same) {
      changed = true;
      _ids.removeWhere((k, _) => k.$1 == track);
      _header = _write();
    }
  }

  static int _movieScale(Uint8List d) {
    for (final m in _boxes(d, 0, d.length)) {
      if (m.type != 'moov') continue;
      for (final h in _boxes(d, m.body, m.end)) {
        if (h.type == 'mvhd') {
          final at = h.body + (d[h.body] == 1 ? 20 : 12);
          return ByteData.sublistView(d).getUint32(at);
        }
      }
    }
    return 1000;
  }

  @override
  void begin(MergeUnit? video) {
    // The file starts from the first picture: of a piece of sound that begins
    // earlier only the part that is needed is kept.
    if (video != null) video.timeline.offset ??= video.at - _end;
    final header = _write();
    _open = true;
    final now = _readInit(header), before = _inFile;
    if (before != null) {
      var same = now.length == before.length;
      for (var i = 0; same && i < now.length; i++) {
        same = now[i].sameAs(before[i]);
      }
      if (same) return;
      changed = true;
    }
    _header = header;
  }

  /// `ftyp` and `moov` with the tracks known so far.
  Uint8List _write() {
    var next = _ids.values.fold(0, (a, b) => a > b ? a : b) + 1;
    final traks = <Uint8List>[], extends_ = <Uint8List>[];
    for (final t in tracks) {
      for (final k in _inits[t] ?? const <_Trak>[]) {
        final id = _ids[(t, k.id)] ??= next++;
        traks.add(_trak(t, k, id));
        extends_.add(
          _box('trex', [
            _u32(0), _u32(id), _u32(1), _u32(k.trex.duration), //
            _u32(k.trex.size), _u32(k.trex.flags),
          ]),
        );
      }
    }
    final header = _box('mvhd', [
      _u32(0), _u32(0), _u32(0), _u32(1000), _u32(0), //
      _u32(0x10000), [1, 0, 0, 0], _u32(0), _u32(0),
      for (final v in const [0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000])
        _u32(v),
      for (var i = 0; i < 6; i++) _u32(0),
      _u32(next),
    ]);
    return Uint8List.fromList([
      ..._box('ftyp', [
        latin1.encode('isom'), _u32(0x200), latin1.encode('isomiso6mp42'), //
      ]),
      ..._box('moov', [
        header,
        ...traks,
        // The place of the total length, written by [finish].
        _box('mvex', [
          _box('free', [Uint8List(12)]),
          ...extends_,
        ]),
      ]),
    ]);
  }

  Uint8List _trak(MergeTrack t, _Trak k, int id) {
    final d = k.box, b = ByteData.sublistView(d);
    final sound = k.kind == 'soun';
    // Of the audio tracks only one plays at a time, the first at the start.
    final main = !sound || t == tracks.first || t == tracks.elementAtOrNull(1);
    Uint8List copy(_Box x) => d.sublist(x.start, x.end);
    List<Uint8List> inside(_Box parent) => [
      for (final x in _boxes(d, parent.body, parent.end))
        switch (x.type) {
          'tkhd' => () {
            final v1 = d[x.body] == 1;
            final c = copy(x), h = ByteData.sublistView(c);
            final at = x.body - x.start;
            h
              ..setUint32(at, d[x.body] << 24 | (main ? 7 : 6))
              ..setUint32(at + (v1 ? 20 : 12), id)
              ..setUint16(at + (v1 ? 46 : 34), sound ? 1 : 0);
            // The length of the original says nothing about this file.
            c.fillRange(at + (v1 ? 28 : 20), at + (v1 ? 36 : 24), 0);
            return c;
          }(),
          'edts' => _edits(d, x, k.scale, _movies[t] ?? 1000),
          'mdia' => _box('mdia', inside(x)),
          'mdhd' => () {
            final c = copy(x);
            final v1 = d[x.body] == 1;
            final at = x.body - x.start + (v1 ? 32 : 20);
            c.fillRange(at - (v1 ? 8 : 4), at, 0);
            final code = t.iso639;
            if (sound && code != null) {
              final v = code.codeUnits.fold(0, (v, u) => v << 5 | u - 0x60);
              ByteData.sublistView(c).setUint16(at, v);
            }
            return c;
          }(),
          'hdlr' when sound && t.name.isNotEmpty => _box('hdlr', [
            d.sublist(x.body, x.body + 20),
            utf8.encode(t.name),
            const [0],
          ]),
          _ => copy(x),
        },
    ];
    final _Box root = (type: 'trak', start: 0, body: 8, end: d.length);
    if (b.getUint32(0) == 1) return d;
    return _box('trak', inside(root));
  }

  /// The edit list, in the time scale of our `moov`. One tied to the original
  /// clock would hide everything: it is left out.
  static Uint8List _edits(Uint8List d, _Box x, int media, int movie) {
    final out = d.sublist(x.start, x.end);
    for (final e in _boxes(out, x.body - x.start, out.length)) {
      if (e.type != 'elst') continue;
      final b = ByteData.sublistView(out);
      final v1 = out[e.body] == 1, n = b.getUint32(e.body + 4);
      for (var i = 0; i < n; i++) {
        final at = e.body + 8 + i * (v1 ? 20 : 12);
        if (at + (v1 ? 20 : 12) > e.end) break;
        final time = v1 ? b.getInt64(at + 8) : b.getInt32(at + 4);
        if (time > media * 10) return Uint8List(0);
        if (v1) {
          b.setUint64(at, _scale(b.getUint64(at), movie, 1000));
        } else {
          b.setUint32(at, _scale(b.getUint32(at), movie, 1000));
        }
      }
    }
    return out;
  }

  @override
  List<MergeUnit> split(MergeTrack track, Uint8List segment) {
    final traks = _inits[track] ?? const <_Trak>[];
    final out = <MergeUnit>[];
    _Box? moof;
    int? from;
    var to = 0;
    void close() {
      final m = moof, f = from;
      moof = from = null;
      if (m == null || f == null) return;
      final t = _times(segment, m, traks);
      if (t == null) return;
      final s = track.shift;
      out.add(_Fragment(t.$1 + s, t.$2 + s, segment, m, f, to, s));
    }

    for (final x in _boxes(segment, 0, segment.length)) {
      if (x.type == 'moof') {
        close();
        moof = x;
      } else if (x.type == 'mdat' && moof != null) {
        from ??= x.start;
        to = x.end;
      }
    }
    close();
    return out;
  }

  /// Start and end of a fragment, in ticks of the merger.
  static (int, int)? _times(Uint8List d, _Box moof, List<_Trak> traks) {
    for (final f in _trafs(d, moof)) {
      final k = traks.where((t) => t.id == f.id).firstOrNull;
      final time = f.time;
      if (k == null || time == null) continue;
      final end = time + f.length(k.trex.duration);
      return (
        _scale(time, k.scale, TrackMerger.second),
        _scale(end, k.scale, TrackMerger.second),
      );
    }
    return null;
  }

  @override
  Uint8List render(MergeUnit unit) {
    unit as _Fragment;
    final timeline = unit.timeline;
    final offset = timeline.offset ??= unit.at - _end;
    final d = unit.data, moof = unit.moof;
    final traks = _inits[unit.track] ?? const <_Trak>[];
    final all = _trafs(d, moof).toList();
    final kept = <(_Traf, int, int, ({int samples, int bytes})?)>[];
    for (final f in all) {
      final k = traks.where((t) => t.id == f.id).firstOrNull;
      final id = _ids[(unit.track, f.id)], time = f.time;
      if (k == null || id == null || time == null) continue;
      final at =
          time - _scale(offset - unit.shift, TrackMerger.second, k.scale);
      if (at >= 0) {
        kept.add((f, id, at, null));
      } else if (k.kind == 'soun') {
        final cut = f.cut(-at, k.trex.duration, k.trex.size);
        if (cut == null) continue;
        kept.add((
          f,
          id,
          at + cut.ticks,
          (samples: cut.samples, bytes: cut.bytes),
        ));
      }
    }
    if (kept.isEmpty) return Uint8List(0);
    if (unit.end - offset > _end) _end = unit.end - offset;

    Uint8List build(int delta) => _box('moof', [
      _box('mfhd', [_u32(0), _u32(_sequence)]),
      for (final (f, id, at, cut) in kept)
        _box('traf', [
          for (final x in f.boxes)
            // The tables with a row for each sample no longer match.
            if (cut == null || const {'tfhd', 'tfdt', 'trun'}.contains(x.type))
              switch (x.type) {
                'tfhd' => _tfhd(d, x, id, first: f == all.first),
                'tfdt' => _box('tfdt', [_u32(1 << 24), _u64(at)]),
                'trun' => _trun(d, x, f, all.first, delta, cut),
                _ => d.sublist(x.start, x.end),
              },
        ]),
    ]);
    _sequence++;
    final size = build(0).length;
    final header = _header;
    _header = null;
    return (BytesBuilder(copy: false)
          ..add(header ?? const [])
          // The data moves with respect to the header before it.
          ..add(build(size - (unit.from - moof.start)))
          ..add(Uint8List.sublistView(d, unit.from, unit.to)))
        .takeBytes();
  }

  static Uint8List _tfhd(Uint8List d, _Box x, int id, {required bool first}) {
    final flags = ByteData.sublistView(d).getUint32(x.body) & 0xffffff;
    final based = flags & 1 != 0;
    final to = based || first ? flags & ~1 | 0x20000 : flags;
    return _box('tfhd', [
      _u32(to),
      _u32(id),
      d.sublist(x.body + (based ? 16 : 8), x.end),
    ]);
  }

  static Uint8List _trun(
    Uint8List d,
    _Box x,
    _Traf f,
    _Traf first,
    int delta,
    ({int samples, int bytes})? cut,
  ) {
    final out = d.sublist(x.start, x.end);
    final b = ByteData.sublistView(out), at = x.body - x.start;
    // After the first track, without a stated origin, offsets count from the
    // data of the previous one.
    final relative = f != first && f.base == null && f.flags & 0x20000 == 0;
    if (b.getUint32(at) & 1 != 0 && !relative) {
      final moved = f.base == null ? 0 : f.base! - (first.base ?? f.base!);
      b.setInt32(
        at + 8,
        b.getInt32(at + 8) + delta + moved + (cut?.bytes ?? 0),
      );
    }
    if (cut != null) {
      b.setUint32(at + 4, b.getUint32(at + 4) - cut.samples);
      final l = _rows(b.getUint32(at)), rows = at + 8 + l.head;
      return _box('trun', [
        Uint8List.sublistView(out, at, rows),
        Uint8List.sublistView(out, rows + cut.samples * l.row),
      ]);
    }
    return out;
  }

  // ------------------------------------------------------------ on the file

  /// Takes up [file] again after a restart: new data follows what is there.
  /// A piece cut short by an abrupt stop is removed.
  void resume(File file) => _take(_reopen(file));

  /// [resume] in another isolate: a recording of hours is thousands of jumps
  /// through the file, and meanwhile the channels must go on.
  Future<void> resumeAside(File file) async =>
      _take(await _reopenAside(file.path));

  static Future<_Found> _reopenAside(String path) =>
      Isolate.run(() => _reopen(File(path)));

  static _Found _reopen(File file) {
    final found = _scan(file);
    if (found.end < file.lengthSync()) {
      file.openSync(mode: FileMode.append)
        ..truncateSync(found.end)
        ..closeSync();
    }
    return found;
  }

  void _take(_Found found) {
    if (found.traks.isEmpty) return;
    _inFile = found.traks;
    _end = found.length;
    _sequence = found.fragments.length;
  }

  /// Completes a finished file with its length and an index, so players can
  /// seek in it straight away. Without this it plays just the same.
  static void finish(File file) {
    final found = _scan(file);
    final at = found.place;
    if (at == null || found.fragments.isEmpty || found.indexed) return;
    final f = file.openSync(mode: FileMode.append);
    try {
      f
        ..truncateSync(found.end)
        ..setPositionSync(at)
        ..writeFromSync(
          _box('mehd', [
            _u32(1 << 24),
            _u64(_scale(found.length, TrackMerger.second, 1000)),
          ]),
        );
      final first = found.traks.first;
      final entries = [
        for (final x in found.fragments)
          if (x.id == first.id && x.entry) ...[
            ..._u64(x.time), ..._u64(x.at), 1, 1, 1, //
          ],
      ];
      final tfra = _box('tfra', [
        _u32(1 << 24), _u32(first.id), _u32(0), _u32(entries.length ~/ 19), //
        entries,
      ]);
      f
        ..setPositionSync(found.end)
        ..writeFromSync(
          _box('mfra', [
            tfra,
            _box('mfro', [_u32(0), _u32(tfra.length + 24)]),
          ]),
        );
    } finally {
      f.closeSync();
    }
  }

  /// [finish] in another isolate, like [resumeAside].
  static Future<void> finishAside(String path) =>
      Isolate.run(() => finish(File(path)));

  static _Found _scan(File file) {
    final f = file.openSync();
    var traks = <_Trak>[];
    final fragments = <({int id, int time, int at, bool entry})>[];
    var length = 0, end = 0, indexed = false;
    int? place;
    try {
      final size = f.lengthSync();
      var at = 0;
      while (at + 16 <= size) {
        f.setPositionSync(at);
        final h = f.readSync(16), b = ByteData.sublistView(h);
        final type = latin1.decode(h.sublist(4, 8));
        var n = b.getUint32(0);
        if (n == 1) n = b.getUint64(8);
        if (n < 8 || at + n > size) break;
        if ((type == 'moov' || type == 'moof') && n < 1 << 24) {
          f.setPositionSync(at);
          final d = f.readSync(n);
          if (type == 'moov' && traks.isEmpty) {
            traks = _readInit(d);
            for (final x in _boxes(d, 8, n).where((x) => x.type == 'mvex')) {
              for (final y in _boxes(d, x.body, x.end)) {
                if (y.type == 'free' && y.end - y.start == 20) {
                  place = at + y.start;
                }
              }
            }
          } else if (type == 'moof') {
            for (final x in _trafs(d, _boxes(d, 0, n).first)) {
              final k = traks.where((t) => t.id == x.id).firstOrNull;
              final time = x.time;
              if (k == null || time == null) continue;
              fragments.add((
                id: x.id,
                time: time,
                at: at,
                entry: x.startsWithKey(k.trex.flags),
              ));
              final e = _scale(
                time + x.length(k.trex.duration),
                k.scale,
                TrackMerger.second,
              );
              if (e > length) length = e;
            }
          }
        }
        if (type == 'mfra') {
          indexed = true;
          break;
        }
        at += n;
        // A header without its data is an unfinished piece.
        if (type != 'moof') end = at;
      }
    } finally {
      f.closeSync();
    }
    return (
      traks: traks,
      fragments: [
        for (final x in fragments)
          if (x.at < end) x,
      ],
      length: length,
      end: end,
      place: place,
      indexed: indexed,
    );
  }
}

/// What a file already holds.
typedef _Found = ({
  List<_Trak> traks,
  List<({int id, int time, int at, bool entry})> fragments,
  int length,
  int end,
  int? place,
  bool indexed,
});

/// Layout of a `trun`: optional bytes after the count, and bytes per sample.
({int head, int row}) _rows(int flags) => (
  head: (flags & 1 != 0 ? 4 : 0) + (flags & 4 != 0 ? 4 : 0),
  row: 4 * [0x100, 0x200, 0x400, 0x800].where((v) => flags & v != 0).length,
);

Iterable<_Traf> _trafs(Uint8List d, _Box moof) => [
  for (final x in _boxes(d, moof.body, moof.end))
    if (x.type == 'traf') ?_Traf.read(d, x),
];

/// A track inside a `moof`.
final class _Traf {
  _Traf._(this.data, this.boxes);

  static _Traf? read(Uint8List d, _Box traf) {
    final f = _Traf._(d, _boxes(d, traf.body, traf.end).toList());
    final b = ByteData.sublistView(d);
    for (final x in f.boxes) {
      if (x.type == 'tfhd') {
        f
          ..flags = b.getUint32(x.body) & 0xffffff
          ..id = b.getUint32(x.body + 4);
        var at = x.body + 8;
        int? field(int flag, [int size = 4]) {
          if (f.flags & flag == 0) return null;
          final v = size == 8 ? b.getUint64(at) : b.getUint32(at);
          at += size;
          return v;
        }

        f.base = field(1, 8);
        field(2);
        f._duration = field(8);
        f._size = field(16);
        f._sampleFlags = field(32);
      } else if (x.type == 'tfdt') {
        f.time = d[x.body] == 1
            ? b.getUint64(x.body + 4)
            : b.getUint32(x.body + 4);
      }
    }
    return f.id == 0 ? null : f;
  }

  final Uint8List data;
  final List<_Box> boxes;
  int id = 0;
  int flags = 0;
  int? base;
  int? time;
  int? _duration;
  int? _size;
  int? _sampleFlags;

  /// Duration, in ticks of the track.
  int length(int usual) {
    final b = ByteData.sublistView(data);
    var sum = 0;
    for (final x in boxes.where((x) => x.type == 'trun')) {
      final f = b.getUint32(x.body), n = b.getUint32(x.body + 4);
      if (f & 0x100 == 0) {
        sum += n * (_duration ?? usual);
        continue;
      }
      final l = _rows(f);
      var at = x.body + 8 + l.head;
      for (var i = 0; i < n && at + 4 <= x.end; i++, at += l.row) {
        sum += b.getUint32(at);
      }
    }
    return sum;
  }

  /// How much to leave out from the start to skip at least [ticks] (`null` = it
  /// cannot be done, or nothing would be left).
  ({int samples, int bytes, int ticks})? cut(int ticks, int usual, int size) {
    final runs = boxes.where((x) => x.type == 'trun').toList();
    if (runs.length != 1) return null;
    final b = ByteData.sublistView(data), x = runs.single;
    final f = b.getUint32(x.body), n = b.getUint32(x.body + 4), l = _rows(f);
    var samples = 0, bytes = 0, gone = 0, at = x.body + 8 + l.head;
    while (gone < ticks) {
      if (samples >= n - 1 || at + l.row > x.end) return null;
      gone += f & 0x100 != 0 ? b.getUint32(at) : _duration ?? usual;
      bytes += f & 0x200 != 0
          ? b.getUint32(at + (f & 0x100 != 0 ? 4 : 0))
          : _size ?? size;
      samples++;
      at += l.row;
    }
    return (samples: samples, bytes: bytes, ticks: gone);
  }

  /// A player can start from this piece.
  bool startsWithKey(int usual) {
    final b = ByteData.sublistView(data);
    final x = boxes.where((x) => x.type == 'trun').firstOrNull;
    if (x == null) return false;
    final f = b.getUint32(x.body);
    final at = x.body + 8 + (f & 1 != 0 ? 4 : 0);
    var v = _sampleFlags ?? usual;
    if (f & 4 != 0) {
      v = b.getUint32(at);
    } else if (f & 0x400 != 0) {
      v = b.getUint32(at + (f & 0x100 != 0 ? 4 : 0) + (f & 0x200 != 0 ? 4 : 0));
    }
    return v & 0x10000 == 0;
  }
}
