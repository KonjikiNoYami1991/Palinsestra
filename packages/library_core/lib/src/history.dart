// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:storage_core/language.dart';

/// What the history is kept of.
enum HistoryScope {
  /// Content of an editable playlist (the editor).
  editor,

  /// Name, link, chosen groups and channels, rules of a playlist.
  playlist,

  /// Order of playlists, groups and channels, with the numbers: it applies to
  /// the whole channel list.
  order,
}

/// A version of the history, without its content.
final class HistoryVersion {
  const HistoryVersion({
    required this.id,
    required this.at,
    required this.until,
    required this.labels,
    required this.edits,
    this.author,
    this.name,
    this.auto = false,
    this.current = false,
    this.entries,
  });

  final int id;

  /// First and last edit of the group.
  final DateTime at;
  final DateTime until;

  /// What was done, without repetitions (at most [HistoryStore.maxLabels]).
  final List<String> labels;

  /// How many edits it contains.
  final int edits;

  /// Device or user (`null` = unknown).
  final String? author;

  /// Name given by the user: a version with a name is not deleted by itself.
  final String? name;

  /// Made by the program (for example while following the parent playlist).
  final bool auto;

  /// It is how things are now.
  final bool current;

  /// Channels, if counting them makes sense.
  final int? entries;

  String get title => labels.isEmpty ? tr('Edit', 'Modifica') : labels.first;
  int get more => edits > 1 ? edits - 1 : 0;
}

/// Version history, inside the library database.
///
/// Each version is the state **after** a group of closely spaced edits by the
/// same person. The contents are split into compressed chunks, saved only once:
/// changing one channel in a huge list costs a few KB. Everything happens in
/// the edit's transaction: either both are there, or neither.
///
/// The last version can be "open": its content is the one in use, and it is
/// saved only when the next version begins.
final class HistoryStore {
  HistoryStore(this._db, this._now);

  final Database _db;
  final DateTime Function() _now;

  /// Who is making the edits.
  String? author;

  /// Edits closer than this go in the same version…
  static const pause = Duration(minutes: 10);

  /// …as long as the group does not last too long.
  static const longest = Duration(minutes: 30);
  static const maxLabels = 12;

  /// The most recent ones are all kept for [keepAll]; then one a day for a
  /// month, one a week for a year, one a month.
  static const keepAll = Duration(days: 2);
  static const maxRecent = 100;

  /// Maximum space, unless the user says otherwise.
  static const defaultLimitMb = 200;

  static const schema = '''
        CREATE TABLE history_version(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          scope TEXT NOT NULL,
          target TEXT NOT NULL,
          at INTEGER NOT NULL,
          until INTEGER NOT NULL,
          labels TEXT NOT NULL,
          edits INTEGER NOT NULL,
          author TEXT,
          name TEXT,
          auto INTEGER NOT NULL,
          sealed INTEGER NOT NULL,
          entries INTEGER,
          parts BLOB
        );
        CREATE INDEX history_by_target ON history_version(scope, target, id);
        CREATE TABLE history_chunk(
          hash BLOB PRIMARY KEY,
          refs INTEGER NOT NULL,
          data BLOB NOT NULL
        );
        ''';

  // ----------------------------------------------------------------- writing

  /// Records an edit about to happen. [live] gives the content as it is
  /// **before** it: it is read only if a new version begins. With [alone] the
  /// edit has a version all of its own.
  void touch(
    HistoryScope scope,
    String target,
    String label, {
    required List<List<int>>? Function() live,
    int? liveEntries,
    int? entries,
    bool auto = false,
    bool alone = false,
  }) {
    final now = _now();
    final last = _last(scope, target);
    if (last != null && !alone && _goesWith(last, now, auto)) {
      _join(last, label, now, entries: entries);
      return;
    }
    if (last == null) {
      // How it was before the history began.
      if (live() case final parts?) {
        _insert(
          scope,
          target,
          now,
          tr('As it was before', 'Com\'era prima'),
          parts: parts,
          entries: liveEntries,
          sealed: true,
          auto: true,
        );
      }
    } else if (last['parts'] == null) {
      if (live() case final parts?) {
        _db.execute('UPDATE history_version SET parts = ? WHERE id = ?', [
          _store(parts),
          last['id'],
        ]);
      }
    }
    _insert(
      scope,
      target,
      now,
      label,
      entries: entries,
      auto: auto,
      sealed: alone,
    );
    _prune(scope, target, now);
  }

  /// Records an edit already made to a small content: from [before] to [after]
  /// (`null` = it did not exist). If they are equal it does nothing.
  void record(
    HistoryScope scope,
    String target,
    String label, {
    required String? before,
    required String after,
    bool auto = false,
    bool alone = false,
  }) {
    if (before == after) return;
    final now = _now();
    final last = _last(scope, target);
    if (last == null && before != null) {
      _insert(
        scope,
        target,
        now,
        tr('As it was before', 'Com\'era prima'),
        parts: [utf8.encode(before)],
        sealed: true,
        auto: true,
      );
    }
    final parts = [utf8.encode(after)];
    if (last != null && !alone && _goesWith(last, now, auto)) {
      final old = last['parts'] as Uint8List?;
      _db.execute('UPDATE history_version SET parts = ? WHERE id = ?', [
        _store(parts),
        last['id'],
      ]);
      if (old != null) _release(old);
      _join(last, label, now);
      return;
    }
    _insert(scope, target, now, label, parts: parts, auto: auto, sealed: alone);
    _prune(scope, target, now);
  }

  bool _goesWith(Row last, DateTime now, bool auto) {
    if (last['sealed'] == 1 || last['name'] != null) return false;
    final since = now.difference(_time(last['until']));
    if (since.isNegative || since > pause) return false;
    if (now.difference(_time(last['at'])) > longest) return false;
    // A playlist just created fills up by itself: it is the same thing.
    if (auto && last['entries'] == 0) return true;
    return (last['auto'] == 1) == auto && (auto || last['author'] == author);
  }

  void _join(Row last, String label, DateTime now, {int? entries}) {
    final labels = [...(jsonDecode(last['labels'] as String) as List)];
    if (!labels.contains(label) && labels.length < maxLabels) labels.add(label);
    _db.execute(
      'UPDATE history_version SET until = ?, labels = ?, edits = edits + 1, '
      'entries = coalesce(?, entries), sealed = ? WHERE id = ?',
      [
        now.millisecondsSinceEpoch,
        jsonEncode(labels),
        entries,
        // A playlist just filled stays a version of its own: it is the starting
        // point one wants to be able to go back to.
        last['entries'] == 0 ? 1 : 0,
        last['id'],
      ],
    );
  }

  void _insert(
    HistoryScope scope,
    String target,
    DateTime now,
    String label, {
    List<List<int>>? parts,
    int? entries,
    required bool auto,
    required bool sealed,
  }) {
    final at = now.millisecondsSinceEpoch;
    _db.execute(
      'INSERT INTO history_version(scope, target, at, until, labels, edits, '
      'author, auto, sealed, entries, parts) '
      'VALUES (?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?)',
      [
        scope.name,
        target,
        at,
        at,
        jsonEncode([label]),
        auto ? null : author,
        auto ? 1 : 0,
        sealed ? 1 : 0,
        entries,
        parts == null ? null : _store(parts),
      ],
    );
  }

  /// Brings here a version saved by an earlier edition of the program.
  void import(
    HistoryScope scope,
    String target,
    DateTime at,
    String label,
    List<List<int>> parts, {
    int? entries,
  }) => _insert(
    scope,
    target,
    at,
    label,
    parts: parts,
    entries: entries,
    auto: false,
    sealed: true,
  );

  /// Gives version [id] a name, and from then on it stays (`null` removes it).
  void rename(int id, String? name) {
    final text = name?.trim() ?? '';
    _db.execute('UPDATE history_version SET name = ? WHERE id = ?', [
      text.isEmpty
          ? null
          : text.length > 80
          ? text.substring(0, 80)
          : text,
      id,
    ]);
  }

  /// Removes the whole history of [target].
  void forget(HistoryScope scope, String target) {
    for (final r in _db.select(
      'SELECT id, parts FROM history_version WHERE scope = ? AND target = ?',
      [scope.name, target],
    )) {
      _delete(r);
    }
  }

  // ----------------------------------------------------------------- reading

  /// Versions of [target], most recent first.
  List<HistoryVersion> versions(HistoryScope scope, String target) => [
    for (final (i, r) in _db.select(
      'SELECT id, at, until, labels, edits, author, name, auto, entries '
      'FROM history_version WHERE scope = ? AND target = ? ORDER BY id DESC',
      [scope.name, target],
    ).indexed)
      HistoryVersion(
        id: r['id'] as int,
        at: _time(r['at']),
        until: _time(r['until']),
        labels: (jsonDecode(r['labels'] as String) as List).cast<String>(),
        edits: r['edits'] as int,
        author: r['author'] as String?,
        name: r['name'] as String?,
        auto: r['auto'] == 1,
        current: i == 0,
        entries: r['entries'] as int?,
      ),
  ];

  /// Content of version [id] of [target]. `null` if it no longer exists; an
  /// empty list if it is the one in use, which must be read from where it
  /// lives.
  List<Uint8List>? content(HistoryScope scope, String target, int id) {
    final r = _db.select(
      'SELECT parts FROM history_version '
      'WHERE id = ? AND scope = ? AND target = ?',
      [id, scope.name, target],
    );
    if (r.isEmpty) return null;
    final parts = r.first['parts'] as Uint8List?;
    return parts == null ? const [] : _load(parts);
  }

  /// Label and date of a version, to say what was restored.
  DateTime? timeOf(int id) {
    final r = _db.select('SELECT until FROM history_version WHERE id = ?', [
      id,
    ]);
    return r.isEmpty ? null : _time(r.first['until']);
  }

  Row? _last(HistoryScope scope, String target) => _db.select(
    'SELECT * FROM history_version WHERE scope = ? AND target = ? '
    'ORDER BY id DESC LIMIT 1',
    [scope.name, target],
  ).firstOrNull;

  static DateTime _time(Object? v) =>
      DateTime.fromMillisecondsSinceEpoch(v! as int);

  // ------------------------------------------------------------------- space

  /// Space taken, in bytes.
  int get size =>
      _db
              .select(
                'SELECT coalesce(sum(length(data)), 0) FROM history_chunk',
              )
              .first
              .columnAt(0)
          as int;

  static const _limitKey = 'historyLimitMb';

  /// Maximum space in MB.
  int get limitMb {
    final r = _db.select('SELECT value FROM setting WHERE key = ?', [
      _limitKey,
    ]);
    return r.isEmpty
        ? defaultLimitMb
        : int.tryParse(r.first.columnAt(0) as String) ?? defaultLimitMb;
  }

  set limitMb(int mb) {
    _db.execute('INSERT OR REPLACE INTO setting VALUES (?, ?)', [
      _limitKey,
      '${max(1, mb)}',
    ]);
    _fit();
  }

  /// Thins out the old versions of [target], then respects the space limit.
  void _prune(HistoryScope scope, String target, DateTime now) {
    final rows = _db.select(
      'SELECT id, until, name, parts FROM history_version '
      'WHERE scope = ? AND target = ? ORDER BY id DESC',
      [scope.name, target],
    );
    final seen = <String>{};
    for (final (i, r) in rows.indexed) {
      // The first is the one in use; those with a name always stay.
      if (i == 0 || r['name'] != null) continue;
      final t = _time(r['until']);
      final age = now.difference(t);
      if (age <= keepAll) {
        if (i >= maxRecent) _delete(r);
        continue;
      }
      final day = DateTime.utc(t.year, t.month, t.day);
      final slot = age <= const Duration(days: 30)
          ? 'g${day.millisecondsSinceEpoch}'
          : age <= const Duration(days: 365)
          ? 's${day.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay ~/ 7}'
          : 'm${t.year}-${t.month}';
      if (!seen.add(slot)) _delete(r);
    }
    _fit();
  }

  /// Beyond the limit the oldest versions without a name go, never those in
  /// use.
  void _fit() {
    final limit = limitMb * 1024 * 1024;
    var used = size;
    if (used <= limit) return;
    final old = _db.select(
      'SELECT id, parts FROM history_version AS v WHERE name IS NULL AND '
      'parts IS NOT NULL AND id < (SELECT max(id) FROM history_version '
      'WHERE scope = v.scope AND target = v.target) ORDER BY until, id',
    );
    for (final r in old) {
      _delete(r);
      if ((used = size) <= limit) return;
    }
  }

  void _delete(Row r) {
    _db.execute('DELETE FROM history_version WHERE id = ?', [r['id']]);
    if (r['parts'] case final Uint8List parts) _release(parts);
  }

  // ------------------------------------------------------------------ chunks

  // A version is: number of parts, and for each one the number of chunks and
  // their hashes.
  static const _hash = 16;

  Uint8List _store(List<List<int>> parts) {
    final out = BytesBuilder();
    final find = _db.prepare(
      'UPDATE history_chunk SET refs = refs + 1 WHERE hash = ?',
    );
    final add = _db.prepare('INSERT INTO history_chunk VALUES (?, 1, ?)');
    try {
      out.add(_int(parts.length));
      for (final part in parts) {
        final bytes = part is Uint8List ? part : Uint8List.fromList(part);
        final chunks = splitContent(bytes);
        out.add(_int(chunks.length));
        for (final c in chunks) {
          final hash = Uint8List.fromList(
            sha256.convert(c).bytes.sublist(0, _hash),
          );
          out.add(hash);
          find.execute([hash]);
          if (_db.updatedRows == 0) add.execute([hash, gzip.encode(c)]);
        }
      }
    } finally {
      find.close();
      add.close();
    }
    return out.takeBytes();
  }

  static List<int> _int(int n) =>
      Uint8List(4)..buffer.asByteData().setUint32(0, n);

  static List<List<Uint8List>> _hashes(Uint8List parts) {
    final data = ByteData.sublistView(parts);
    var at = 4;
    return [
      for (var p = data.getUint32(0); p > 0; p--)
        () {
          final n = data.getUint32(at);
          at += 4;
          return [
            for (var i = 0; i < n; i++, at += _hash)
              Uint8List.sublistView(parts, at, at + _hash),
          ];
        }(),
    ];
  }

  List<Uint8List> _load(Uint8List parts) {
    final get = _db.prepare('SELECT data FROM history_chunk WHERE hash = ?');
    try {
      return [
        for (final part in _hashes(parts))
          () {
            final out = BytesBuilder(copy: false);
            for (final h in part) {
              out.add(
                gzip.decode(get.select([h]).first.columnAt(0)! as List<int>),
              );
            }
            return out.takeBytes();
          }(),
      ];
    } finally {
      get.close();
    }
  }

  void _release(Uint8List parts) {
    final drop = _db.prepare(
      'UPDATE history_chunk SET refs = refs - 1 WHERE hash = ?',
    );
    try {
      for (final h in _hashes(parts).expand((p) => p)) {
        drop.execute([h]);
      }
    } finally {
      drop.close();
    }
    _db.execute('DELETE FROM history_chunk WHERE refs <= 0');
  }

  static final _gear = () {
    // Fixed values: with others, the chunks already saved would not be found.
    final r = Random(20261228);
    return Uint32List.fromList([
      for (var i = 0; i < 256; i++) r.nextInt(1 << 32),
    ]);
  }();

  /// Splits [bytes] where the content says so and not the position: this way a
  /// line added at the top changes a single chunk, not all of them.
  static List<Uint8List> splitContent(Uint8List bytes) {
    const least = 4 << 10, most = 64 << 10, mask = 0x3fff;
    final out = <Uint8List>[];
    var start = 0;
    while (start < bytes.length) {
      final end = min(start + most, bytes.length);
      var i = min(start + least, end), hash = 0;
      while (i < end) {
        hash = ((hash << 1) + _gear[bytes[i++]]) & 0xffffffff;
        if (hash & mask == 0) break;
      }
      out.add(Uint8List.sublistView(bytes, start, i));
      start = i;
    }
    return out;
  }
}
