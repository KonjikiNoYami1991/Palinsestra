// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'guide_id.dart';
import 'model.dart';
import 'placeholder.dart';

/// Result of an import.
final class EpgImportStats {
  const EpgImportStats({
    required this.channels,
    required this.programmes,
    required this.duplicates,
    required this.inferredStops,
  });

  final int channels;
  final int programmes;

  /// Programmes ignored because already present (same channel and start, or the
  /// same channel repeated with an id in different case).
  final int duplicates;

  /// Programmes without `stop` that were given an end derived from the start of
  /// the next programme.
  final int inferredStops;

  @override
  String toString() =>
      'EpgImportStats(channels: $channels, programmes: $programmes, '
      'duplicates: $duplicates, inferred ends: $inferredStops)';
}

/// The program is closing: see [EpgStore.stopImport].
final class EpgImportStopped implements Exception {
  const EpgImportStopped();
}

/// Type of a configured EPG source.
enum EpgFeedKind { url, file }

/// Configuration of an EPG source to keep up to date (see `EpgScheduler`).
final class EpgFeed {
  const EpgFeed({
    required this.name,
    required this.kind,
    required this.location,
    this.refreshInterval = const Duration(hours: 12),
    this.mirrors = const [],
  });

  /// Name of the source in the database (key).
  final String name;
  final EpgFeedKind kind;

  /// Address or path. For URLs **without** secrets: any credentials go in as
  /// placeholders (`{{password}}`) and are replaced only at download time
  /// (`EpgScheduler.resolveUrl`).
  final String location;

  /// How often to check again (`null`: only by hand or at first start). Local
  /// files are checked at every round (date and size) and this value is
  /// ignored.
  final Duration? refreshInterval;

  /// Other addresses of the same guide, tried in order when [location] does not
  /// answer. Never with credentials.
  final List<String> mirrors;

  @override
  bool operator ==(Object other) =>
      other is EpgFeed &&
      other.name == name &&
      other.kind == kind &&
      other.location == location &&
      other.refreshInterval == refreshInterval &&
      other.mirrors.join('\n') == mirrors.join('\n');

  @override
  int get hashCode =>
      Object.hash(name, kind, location, refreshInterval, mirrors.join('\n'));

  @override
  String toString() => 'EpgFeed($name, ${kind.name})';
}

/// State of an EPG source in the database.
final class EpgSource {
  const EpgSource({
    required this.name,
    required this.priority,
    this.url,
    this.etag,
    this.lastModified,
    this.checkedAt,
    this.importedAt,
    this.feed,
    this.error,
    this.errorAt,
    this.fileSize,
    this.fileModified,
  });

  final String name;

  /// Priority: the **lowest** value wins when the same channel appears in
  /// several sources.
  final int priority;

  /// Address it was last downloaded from (if downloaded).
  final String? url;

  /// HTTP validators of the last imported copy (`ETag`, `Last-Modified`), sent
  /// back to the server with `If-None-Match` / `If-Modified-Since`.
  final String? etag;
  final String? lastModified;

  /// Last successful check (also with a "not modified" answer).
  final DateTime? checkedAt;

  /// Last completed import.
  final DateTime? importedAt;

  /// Configuration saved with [EpgStore.saveFeed], if any.
  final EpgFeed? feed;

  /// Last error (without credentials), cleared by the first successful check.
  final String? error;
  final DateTime? errorAt;

  /// Size and modification date of the imported file (file sources).
  final int? fileSize;
  final DateTime? fileModified;

  @override
  String toString() => 'EpgSource($name, priority $priority)';
}

/// Programme on air and next of a channel.
typedef NowNext = ({EpgProgramme? now, EpgProgramme? next});

/// SQLite database of the guide. Times are saved in Unix UTC seconds.
///
/// Each EPG source has a name ([import] replaces it entirely in a single
/// transaction: if reading fails the previous version stays) and a priority.
/// Queries without `source` **merge** the sources: for each channel the
/// programmes of the source with the best priority win, and those of the others
/// only fill the gaps (time slots without programmes).
final class EpgStore {
  EpgStore._(this._db, [this._path]) {
    _migrate();
  }

  /// Opens (or creates) the database on file.
  ///
  /// The journal (WAL or classic) is chosen according to the filesystem: see
  /// `openDatabase` in `storage_core` (volumes, bind mounts, shares).
  factory EpgStore.open(
    String path, {
    DatabaseOptions options = const DatabaseOptions(),
  }) => EpgStore._(openDatabase(path, options: options), path);

  /// Opens the database in the databases folder of [dir] (`PALINSESTRA_DB_DIR`,
  /// default `<data>/db`), as [fileName].
  factory EpgStore.openIn(DataDir dir, {DatabaseOptions? options}) =>
      EpgStore.open(
        dir.databasePath(fileName),
        options: options ?? DatabaseOptions.fromEnvironment(),
      );

  /// Name of the database file in the data folder.
  static const fileName = 'epg.db';

  /// In-memory database (tests, previews).
  factory EpgStore.inMemory() => EpgStore._(sqlite3.openInMemory());

  static const schemaVersion = 8;

  /// Priority of orphan rows (source without a row in `source`).
  static const _lastPriority = 1 << 30;

  /// Presumed duration of a programme without a known end (last of the
  /// channel).
  static const fallbackDuration = Duration(hours: 1);

  final Database _db;

  /// `null` in memory.
  final String? _path;

  /// True if the content of the file is whole (slow on a large guide).
  bool get sound => isSound(_db);

  /// Starts again empty, configuration included: for a damaged file.
  void reset() {
    resetDatabase(_db);
    _forgetIds();
    _migrate();
  }

  /// Clock for `checkedAt`, `importedAt` and errors (replaceable in tests).
  DateTime Function() clock = DateTime.now;

  void _migrate() {
    final version = _db.select('PRAGMA user_version').first.columnAt(0) as int;
    if (version > schemaVersion) {
      throw StateError(
        tr(
          'EPG archive from a newer version ($version)',
          'Archivio EPG di una versione più recente ($version)',
        ),
      );
    }
    if (version == schemaVersion) return;
    _transaction(() {
      if (version < 1) _createV1();
      if (version < 2) _migrateToV2();
      if (version < 3) _migrateToV3();
      if (version < 4) _migrateToV4();
      if (version < 5) _migrateToV5();
      if (version < 6) _migrateToV6();
      if (version < 7) _migrateToV7();
      if (version < 8) _migrateToV8();
      _db.execute('PRAGMA user_version = $schemaVersion');
    });
  }

  void _createV1() {
    _db.execute('''
        CREATE TABLE channel(
          ord INTEGER PRIMARY KEY,
          source TEXT NOT NULL,
          id TEXT NOT NULL,
          data TEXT NOT NULL,
          UNIQUE (source, id)
        );
        CREATE TABLE programme(
          id INTEGER PRIMARY KEY,
          source TEXT NOT NULL,
          channel_id TEXT NOT NULL,
          start INTEGER NOT NULL,
          stop INTEGER,
          title TEXT NOT NULL,
          data TEXT NOT NULL
        );
        -- Serve sia alle query per canale e ora sia a scartare i duplicati.
        CREATE UNIQUE INDEX programme_channel_start
          ON programme(channel_id, start, source);
      ''');
  }

  /// v2: sources table (priority and HTTP validators). Sources already present
  /// get a priority in alphabetical order.
  void _migrateToV2() {
    _db.execute('''
      CREATE TABLE source(
        name TEXT PRIMARY KEY,
        priority INTEGER NOT NULL,
        url TEXT,
        etag TEXT,
        last_modified TEXT,
        checked_at INTEGER,
        imported_at INTEGER
      );
      INSERT INTO source(name, priority)
        SELECT source, ROW_NUMBER() OVER (ORDER BY source) - 1 FROM (
          SELECT source FROM channel UNION SELECT source FROM programme);
    ''');
  }

  /// v3: configuration of the sources (for scheduling) and state of the last
  /// error / of the imported file.
  void _migrateToV3() {
    _db.execute('''
      ALTER TABLE source ADD COLUMN kind TEXT;
      ALTER TABLE source ADD COLUMN location TEXT;
      ALTER TABLE source ADD COLUMN refresh_secs INTEGER;
      ALTER TABLE source ADD COLUMN error TEXT;
      ALTER TABLE source ADD COLUMN error_at INTEGER;
      ALTER TABLE source ADD COLUMN file_size INTEGER;
      ALTER TABLE source ADD COLUMN file_modified INTEGER;
    ''');
  }

  /// v4: programmes looked up by `tvg-id` ignoring case (playlists often write
  /// `rai1.it` where the guide has `Rai1.it`).
  void _migrateToV4() {
    _db.execute('''
      UPDATE OR IGNORE programme SET channel_id = lower(channel_id);
      DELETE FROM programme WHERE channel_id <> lower(channel_id);
    ''');
  }

  /// v5: channels whose ids differ only in case are no longer mixed, and more of
  /// the past is kept: the sources are read again at the next round, even if
  /// they have not changed. Until then the data stays.
  void _migrateToV5() {
    _db.execute(
      'UPDATE source SET etag = NULL, last_modified = NULL, '
      'checked_at = NULL, file_size = NULL, file_modified = NULL',
    );
  }

  /// v6: other addresses of the same guide, one per line.
  void _migrateToV6() {
    _db.execute('ALTER TABLE source ADD COLUMN mirrors TEXT');
  }

  /// v7: the fake programmes («EPG non disponibile») are no longer kept. Those
  /// already here go when the sources are read again, at the next round: looking
  /// for them now would read the whole guide, minutes on a slow disk, while
  /// nobody can use the program yet.
  void _migrateToV7() => _migrateToV5();

  /// v8: sources already removed for the user, with programmes still to be
  /// deleted (see [purge]).
  void _migrateToV8() {
    _db.execute('CREATE TABLE removed(name TEXT PRIMARY KEY)');
  }

  static const _notRemoved = 'source NOT IN (SELECT name FROM removed)';

  /// Lookup key of the programmes: channel id in lower case.
  static String _key(String channelId) => channelId.toLowerCase();

  /// Ids with programmes, by source (`null` = to be read again).
  Map<String, GuideIds>? _ids;

  /// Logos of the guides' channels, by source priority (`null` = as above).
  List<({GuideIds ids, Map<String, String> icons})>? _icons;

  void _forgetIds() => _ids = _icons = null;

  Map<String, GuideIds> _guideIds() {
    if (_ids case final ids?) return ids;
    final ids = <String, GuideIds>{};
    // In the order of the file: see [GuideIds.add].
    for (final r in _db.select(
      'SELECT source, channel_id FROM programme WHERE $_notRemoved '
      'GROUP BY source, channel_id ORDER BY MIN(id)',
    )) {
      (ids[r['source'] as String] ??= GuideIds()).add(
        r['channel_id'] as String,
      );
    }
    for (final r in _db.select('SELECT source, data FROM channel')) {
      final of = ids[r['source']];
      final c = _channelFromJson(r['data'] as String);
      if (of == null || !of.contains(c.id)) continue;
      for (final n in c.displayNames) {
        of.addName(c.id, n.value);
      }
    }
    return _ids = ids;
  }

  /// Which channel of each source (source → id) has the programmes of
  /// [channelId], the `tvg-id` of a playlist: see [GuideIds].
  Map<String, String> _idsFor(String channelId, {String? source}) => {
    for (final MapEntry(key: name, value: ids) in _guideIds().entries)
      if (source == null || source == name) name: ?ids.find(channelId),
  };

  /// Logos the guides give for the channels [channelIds] (`tvg-id` as written
  /// in the playlists → address), for the entries without their own.
  Map<String, String> icons(Iterable<String> channelIds) {
    final sources = _icons ??= _readIcons();
    final out = <String, String>{};
    for (final id in channelIds) {
      for (final s in sources) {
        if (s.ids.find(id) case final found?) {
          out[id] = s.icons[found]!;
          break;
        }
      }
    }
    return out;
  }

  List<({GuideIds ids, Map<String, String> icons})> _readIcons() {
    final out = <String, ({GuideIds ids, Map<String, String> icons})>{};
    for (final r in _db.select('''
        SELECT c.source, c.data FROM channel c
        LEFT JOIN source s ON s.name = c.source WHERE c.data LIKE '%"i":[%'
        ORDER BY IFNULL(s.priority, $_lastPriority), c.source, c.ord''')) {
      final c = _channelFromJson(r['data'] as String);
      final icon = c.icons
          .where((i) => i.startsWith(RegExp('https?://', caseSensitive: false)))
          .firstOrNull;
      if (icon == null) continue;
      final s = out[r['source'] as String] ??= (ids: GuideIds(), icons: {});
      s.ids.add(c.id);
      for (final n in c.displayNames) {
        s.ids.addName(c.id, n.value);
      }
      s.icons.putIfAbsent(_key(c.id), () => icon);
    }
    return out.values.toList();
  }

  /// Replaces the data of source [source] with that of [items].
  ///
  /// A new source goes to the end of the priority order. [url], [etag] and
  /// [lastModified] (usually passed by `EpgUpdater`) are saved in the same
  /// transaction as the data; without them, the HTTP validators are cleared.
  Future<EpgImportStats> import(
    String source,
    Stream<XmltvItem> items, {
    String? url,
    String? etag,
    String? lastModified,
    int? fileSize,
    DateTime? fileModified,
  }) async {
    var channels = 0, programmes = 0, duplicates = 0;
    // Some guides repeat a channel with ids that differ only in case, and times
    // that differ by seconds: together they would be two of every programme.
    // The first one with programmes stays.
    final declared = <String>{};
    final chosen = <String, String>{};
    if (_stopImports) throw const EpgImportStopped();
    // See [_settle].
    _db.execute('PRAGMA wal_autocheckpoint = 0');
    _db.execute('BEGIN IMMEDIATE');
    final changes = _duringImport = [];
    final insertChannel = _db.prepare(
      'INSERT OR REPLACE INTO channel(source, id, data) VALUES (?, ?, ?)',
    );
    final insertProgramme = _db.prepare(
      'INSERT OR IGNORE INTO programme(source, channel_id, start, stop, title, '
      'data) VALUES (?, ?, ?, ?, ?, ?)',
    );
    try {
      await _deleteProgrammes(source);
      _db.execute('DELETE FROM channel WHERE source = ?', [source]);
      // The new programmes come after all the others.
      final last =
          _db
                  .select('SELECT IFNULL(MAX(id), 0) FROM programme')
                  .first
                  .columnAt(0)
              as int;
      await for (final item in items) {
        if (_stopImports) throw const EpgImportStopped();
        switch (item) {
          case EpgChannel():
            insertChannel.execute([source, item.id, _channelJson(item)]);
            channels++;
            declared.add(item.id);
          case EpgProgramme():
            if (isPlaceholderTitle(item.title)) continue;
            if (declared.contains(item.channelId) &&
                chosen.putIfAbsent(
                      _key(item.channelId),
                      () => item.channelId,
                    ) !=
                    item.channelId) {
              duplicates++;
              continue;
            }
            insertProgramme.execute([
              source,
              _key(item.channelId),
              _secs(item.start),
              item.stop == null ? null : _secs(item.stop!),
              item.title,
              _programmeJson(item),
            ]);
            if (_db.updatedRows == 0) {
              duplicates++;
            } else {
              programmes++;
            }
        }
      }
      _db.execute(
        '''
        UPDATE programme SET stop = (
          SELECT MIN(p.start) FROM programme p
          WHERE p.channel_id = programme.channel_id
            AND p.source = programme.source AND p.start > programme.start)
        WHERE id > ? AND source = ? AND stop IS NULL''',
        [last, source],
      );
      final inferred = _db.select('SELECT changes() AS n').first['n'] as int;
      _db.execute(
        '''
        INSERT INTO source(name, priority, url, etag, last_modified,
                           checked_at, imported_at, file_size, file_modified)
        VALUES (?1, (SELECT IFNULL(MAX(priority) + 1, 0) FROM source),
                ?2, ?3, ?4, ?5, ?5, ?6, ?7)
        ON CONFLICT(name) DO UPDATE SET url = IFNULL(?2, url), etag = ?3,
          last_modified = ?4, checked_at = ?5, imported_at = ?5,
          file_size = ?6, file_modified = ?7, error = NULL, error_at = NULL''',
        [
          source,
          url,
          etag,
          lastModified,
          _secs(clock()),
          fileSize,
          fileModified?.millisecondsSinceEpoch,
        ],
      );
      _db.execute('COMMIT');
      return EpgImportStats(
        channels: channels,
        programmes: programmes,
        duplicates: duplicates,
        inferredStops: inferred,
      );
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    } finally {
      insertChannel.close();
      insertProgramme.close();
      _duringImport = null;
      _forgetIds();
      for (final change in changes) {
        change();
      }
      await _settle();
    }
  }

  /// Moves a large import from the journal (WAL) to the database file. SQLite would
  /// do it inside the COMMIT: hundreds of MB, many seconds on a slow disk with
  /// every other request waiting. Another connection does it without stopping
  /// this one.
  /// Source: https://www.sqlite.org/wal.html#ckpt
  Future<void> _settle() async {
    try {
      if (_path case final path? when !_stopImports) await _checkpoint(path);
    } on Object {
      // The next writing does it.
    } finally {
      _db.execute('PRAGMA wal_autocheckpoint = 1000');
    }
  }

  /// Outside the object, which cannot go to another isolate.
  static Future<void> _checkpoint(String path) => Isolate.run(() {
    final db = openDatabase(path);
    try {
      db.execute('PRAGMA wal_checkpoint(PASSIVE)');
    } finally {
      db.close();
    }
  });

  /// The programmes of [source], for an import that replaces them.
  Future<void> _deleteProgrammes(String source) async {
    await _deleteRows(_rowsOf(source));
    _db.execute('DELETE FROM removed WHERE name = ?', [source]);
  }

  /// From the index, which also has the source: reading the table instead means
  /// the whole guide, often more than 1 GB.
  List<int> _rowsOf(String source) => [
    for (final r in _db.select(
      'SELECT id FROM programme INDEXED BY programme_channel_start '
      'WHERE source = ?',
      [source],
    ))
      r.columnAt(0) as int,
  ];

  /// A piece at a time: on a slow disk a large guide takes minutes, and meanwhile
  /// the other requests, and the closing, must not wait.
  Future<void> _deleteRows(List<int> ids) async {
    ids.sort();
    for (var at = 0; at < ids.length; at += 1000) {
      if (_stopImports) throw const EpgImportStopped();
      _transaction(() {
        final delete = _db.prepare('DELETE FROM programme WHERE id = ?');
        try {
          for (final id in ids.skip(at).take(1000)) {
            delete.execute([id]);
          }
        } finally {
          delete.close();
        }
      });
      await Future<void>.delayed(Duration.zero);
    }
  }

  bool _stopImports = false;

  /// The program is closing: the import in progress, if any, and the next ones
  /// fail with [EpgImportStopped] and the data of before stays.
  void stopImport() => _stopImports = true;

  /// Names of the sources, in order of priority.
  List<String> sources() => [for (final s in sourceInfos()) s.name];

  /// State of the sources, in order of priority.
  List<EpgSource> sourceInfos() => [
    for (final r in _db.select(
      'SELECT * FROM source ORDER BY priority, name COLLATE NOCASE, name',
    ))
      _sourceFromRow(r),
  ];

  /// State of source [name], or `null` if there is none.
  EpgSource? sourceInfo(String name) {
    final r = _db.select('SELECT * FROM source WHERE name = ?', [name]);
    return r.isEmpty ? null : _sourceFromRow(r.first);
  }

  /// Reorders the priorities: the sources in [order] come first, in that order;
  /// the others follow keeping their current order. Unknown names are ignored.
  void setPriorities(List<String> order) =>
      _change(() => _setPriorities(order));

  void _setPriorities(List<String> order) {
    _forgetIds();
    final current = sources();
    final listed = [
      for (final n in order.toSet())
        if (current.contains(n)) n,
    ];
    final all = [...listed, ...current.where((n) => !listed.contains(n))];
    _transaction(() {
      final stmt = _db.prepare('UPDATE source SET priority = ? WHERE name = ?');
      try {
        for (var i = 0; i < all.length; i++) {
          stmt.execute([i, all[i]]);
        }
      } finally {
        stmt.close();
      }
    });
  }

  /// Records a successful check without new data (HTTP 304). The validators
  /// change only if the server sent new ones.
  void markChecked(String name, {String? etag, String? lastModified}) {
    _db.execute(
      'UPDATE source SET checked_at = ?, etag = IFNULL(?, etag), '
      'last_modified = IFNULL(?, last_modified), error = NULL, '
      'error_at = NULL WHERE name = ?',
      [_secs(clock()), etag, lastModified, name],
    );
  }

  /// Saves the configuration of a source to schedule. A new source goes to the
  /// end of the priority order (the data arrives later).
  void saveFeed(EpgFeed feed) => _change(() => _saveFeed(feed));

  void _saveFeed(EpgFeed feed) {
    _db.execute(
      '''
      INSERT INTO source(name, priority, kind, location, refresh_secs,
        mirrors)
      VALUES (?1, (SELECT IFNULL(MAX(priority) + 1, 0) FROM source), ?2, ?3, ?4,
        ?5)
      ON CONFLICT(name) DO UPDATE SET kind = ?2, location = ?3,
        refresh_secs = ?4, mirrors = ?5''',
      [
        feed.name,
        feed.kind.name,
        feed.location,
        feed.refreshInterval?.inSeconds,
        feed.mirrors.isEmpty ? null : feed.mirrors.join('\n'),
      ],
    );
  }

  /// Configured sources ([saveFeed]), in order of priority.
  List<EpgFeed> feeds() => [for (final s in sourceInfos()) ?s.feed];

  /// Records an update error (the message must not contain credentials). The
  /// data already imported stays.
  void markFailed(String name, String message) {
    _db.execute('UPDATE source SET error = ?, error_at = ? WHERE name = ?', [
      message,
      _secs(clock()),
      name,
    ]);
  }

  /// Deletes a source. It disappears at once; its programmes, which can take long,
  /// are deleted by [purge].
  void removeSource(String source) => _change(() => _removeSource(source));

  void _removeSource(String source) => _transaction(() {
    _forgetIds();
    _db.execute('INSERT OR IGNORE INTO removed(name) VALUES (?)', [source]);
    _db.execute('DELETE FROM channel WHERE source = ?', [source]);
    _db.execute('DELETE FROM source WHERE name = ?', [source]);
  });

  /// Changes that arrived while [import] has an open transaction (`null` = no
  /// import in progress).
  List<void Function()>? _duringImport;

  /// Runs [body] at once; it must be repeatable. During an import it is also
  /// repeated at the end: this way it holds both if the import is rolled back
  /// and if it has meanwhile rewritten the same source.
  void _change(void Function() body) {
    body();
    _duringImport?.add(body);
  }

  void _transaction(void Function() body) {
    final nested = _duringImport != null;
    _db.execute(nested ? 'SAVEPOINT change' : 'BEGIN IMMEDIATE');
    try {
      body();
      _db.execute(nested ? 'RELEASE change' : 'COMMIT');
    } catch (_) {
      _db.execute(nested ? 'ROLLBACK TO change' : 'ROLLBACK');
      if (nested) _db.execute('RELEASE change');
      rethrow;
    }
  }

  /// Channels, in the order of the source file.
  ///
  /// Without [source], a channel present in several sources appears only once
  /// (with the data of the source with the best priority); the order is that of
  /// the sources by priority, then that of the file.
  List<EpgChannel> channels({String? source}) {
    final rows = source != null
        ? _db.select('SELECT data FROM channel WHERE source = ? ORDER BY ord', [
            source,
          ])
        : _db.select('''
            SELECT data FROM (
              SELECT c.data, c.ord, IFNULL(s.priority, $_lastPriority) AS prio,
                ROW_NUMBER() OVER (PARTITION BY c.id
                  ORDER BY IFNULL(s.priority, $_lastPriority), c.source) AS rn
              FROM channel c LEFT JOIN source s ON s.name = c.source)
            WHERE rn = 1 ORDER BY prio, ord''');
    return [for (final r in rows) _channelFromJson(r['data'] as String)];
  }

  /// Programmes of [channelId] that overlap [[from], [to]).
  ///
  /// [shift] is the channel's `tvg-shift`: the times returned are already
  /// shifted, and [from]/[to] must be expressed in shifted time. Without
  /// [source] the sources are merged by priority (see [EpgStore]).
  List<EpgProgramme> programmes(
    String channelId, {
    required DateTime from,
    required DateTime to,
    Duration shift = Duration.zero,
    String? source,
  }) {
    final lo = _secs(from.subtract(shift)), hi = _secs(to.subtract(shift));
    final rows = source == null
        ? _merged(channelId, lo, hi)
        : _rows(channelId, lo, hi, source: source);
    return [for (final r in rows) _programmeFromRow(channelId, r, shift)];
  }

  /// Programmes with [text] in the title (or, with [everywhere], in subtitle
  /// and plot too) that overlap [[from], [to]), nearest first.
  ///
  /// SQLite compares case-insensitively only ASCII letters: here candidates are
  /// searched ignoring the letters that can carry accents, then [test] really
  /// decides. The usual merge of the sources applies: a programme covered by a
  /// better guide is not found. With [channels] (the playlists' `tvg-id`s) only
  /// those are searched, and the programmes carry the ids given.
  List<EpgProgramme> search(
    String text, {
    required DateTime from,
    required DateTime to,
    required bool Function(EpgProgramme p) test,
    bool everywhere = false,
    int limit = 500,
    Set<String>? channels,
  }) {
    final loose = text.trim().toLowerCase().replaceAll(
      RegExp('[^bdfghjklmpqrtvwxz0-9]+'),
      '%',
    );
    final rows = _db.select(
      'SELECT DISTINCT channel_id FROM programme '
      'WHERE start < ? AND IFNULL(stop, start + ?) > ? '
      "AND ${everywhere ? 'data' : 'title'} LIKE ?",
      [_secs(to), fallbackDuration.inSeconds, _secs(from), '%$loose%'],
    );
    final hits = {for (final r in rows) r['channel_id'] as String};
    final found = [
      for (final c in channels ?? hits)
        if (channels == null || _idsFor(c).values.any(hits.contains))
          for (final p in programmes(c, from: from, to: to))
            if (test(p)) p,
    ]..sort((a, b) => a.start.compareTo(b.start));
    return found.length > limit ? found.sublist(0, limit) : found;
  }

  /// Programmes that overlap [[lo], [hi]) (seconds), sorted by source priority
  /// and then by start.
  List<Row> _rows(String channelId, int lo, int hi, {String? source}) {
    final ids = _idsFor(channelId, source: source);
    if (ids.isEmpty) return const [];
    final some = ids.values.toSet();
    return [
      for (final r in _db.select(
        'SELECT p.source, p.channel_id, p.start, p.stop, p.data, '
        'IFNULL(s.priority, $_lastPriority) AS prio '
        'FROM programme p LEFT JOIN source s ON s.name = p.source '
        'WHERE p.channel_id IN (${_marks(some)}) AND p.start < ? '
        'AND IFNULL(p.stop, p.start + ?) > ? '
        'ORDER BY prio, p.source, p.start',
        [...some, hi, fallbackDuration.inSeconds, lo],
      ))
        if (ids[r['source']] == r['channel_id']) r,
    ];
  }

  static String _marks(Iterable<Object?> values) =>
      values.map((_) => '?').join(', ');

  static int _stopOf(Row r) =>
      (r['stop'] as int?) ?? (r['start'] as int) + fallbackDuration.inSeconds;

  /// Merge by priority: each source only adds the programmes that do not
  /// overlap those already accepted from better sources. The result is sorted
  /// by start.
  List<Row> _merged(String channelId, int lo, int hi) {
    var rows = _rows(channelId, lo, hi);
    if (rows.isEmpty) return const [];
    // A programme across the edges may overlap better programmes outside the
    // range (even from a source that does not appear in the window): the search
    // widens to all candidates, so the result does not depend on the window
    // requested.
    var wideLo = lo, wideHi = hi;
    for (final r in rows) {
      wideLo = min(wideLo, r['start'] as int);
      wideHi = max(wideHi, _stopOf(r));
    }
    if (wideLo < lo || wideHi > hi) rows = _rows(channelId, wideLo, wideHi);
    if (rows.every((r) => r['source'] == rows.first['source'])) {
      return [
        for (final r in rows) // a single source: already by start
          if ((r['start'] as int) < hi && _stopOf(r) > lo) r,
      ];
    }
    final accepted = <Row>[];
    var better = const <Row>[]; // accepted from the sources already examined
    Object? current;
    for (final r in rows) {
      if (r['source'] != current) {
        current = r['source'];
        better = List.of(accepted);
      }
      final start = r['start'] as int, stop = _stopOf(r);
      if (!better.any(
        (b) => (b['start'] as int) < stop && start < _stopOf(b),
      )) {
        accepted.add(r);
      }
    }
    accepted.sort(_byStart);
    return [
      for (final r in accepted)
        if ((r['start'] as int) < hi && _stopOf(r) > lo) r,
    ];
  }

  /// Programme on air at instant [at] and the next one.
  NowNext nowNext(
    String channelId,
    DateTime at, {
    Duration shift = Duration.zero,
    String? source,
  }) {
    final t = _secs(at.subtract(shift));
    if (source == null) return _mergedNowNext(channelId, t, shift);
    final id = _idsFor(channelId, source: source)[source];
    if (id == null) return (now: null, next: null);
    final now = _db.select(
      'SELECT start, stop, data FROM programme WHERE channel_id = ? '
      'AND start <= ? AND IFNULL(stop, start + ?) > ? AND source = ? '
      'ORDER BY start DESC LIMIT 1',
      [id, t, fallbackDuration.inSeconds, t, source],
    );
    final next = _db.select(
      'SELECT start, stop, data FROM programme WHERE channel_id = ? '
      'AND start > ? AND source = ? ORDER BY start LIMIT 1',
      [id, t, source],
    );
    return (
      now: now.isEmpty ? null : _programmeFromRow(channelId, now.first, shift),
      next: next.isEmpty
          ? null
          : _programmeFromRow(channelId, next.first, shift),
    );
  }

  static int _byStart(Row a, Row b) =>
      (a['start'] as int).compareTo(b['start'] as int);

  NowNext _mergedNowNext(String channelId, int t, Duration shift) {
    // The merged "next" starts at the latest when the best source's "next"
    // starts: it is enough to merge up to the farthest among those of all
    // sources.
    final ids = _idsFor(channelId).values.toSet();
    if (ids.isEmpty) return (now: null, next: null);
    final last =
        _db
                .select(
                  'SELECT MAX(s) FROM (SELECT MIN(start) AS s FROM programme '
                  'WHERE channel_id IN (${_marks(ids)}) AND start > ? '
                  'GROUP BY source, channel_id)',
                  [...ids, t],
                )
                .first
                .columnAt(0)
            as int?;
    Row? now, next;
    for (final r in _merged(channelId, t, (last ?? t) + 1)) {
      final start = r['start'] as int;
      if (start <= t) {
        now = r; // sorted by start: the one that started later wins
      } else {
        next ??= r;
      }
    }
    return (
      now: now == null ? null : _programmeFromRow(channelId, now, shift),
      next: next == null ? null : _programmeFromRow(channelId, next, shift),
    );
  }

  /// How far the guide reaches for each channel: lower-case id → end of the
  /// last programme (all sources). Used for EPG coverage. The ids in [wanted]
  /// (playlists' `tvg-id`s) are there too, however the guide spells them.
  Map<String, DateTime> guideEnds({Iterable<String> wanted = const []}) {
    final ends = _guideEnds();
    final out = {...ends};
    for (final id in wanted) {
      for (final found in _idsFor(id).values) {
        final end = ends[found]!, best = out[_key(id)];
        if (best == null || end.isAfter(best)) out[_key(id)] = end;
      }
    }
    return out;
  }

  /// The last programme of each channel is found in the index: reading the end of
  /// them all means reading the whole guide.
  Map<String, DateTime> _guideEnds() => {
    for (final r in _db.select(
      '''
      SELECT p.channel_id, MAX(IFNULL(p.stop, p.start + ?)) AS e FROM (
        SELECT channel_id, source, MAX(start) AS start
        FROM programme INDEXED BY programme_channel_start
        WHERE $_notRemoved GROUP BY channel_id, source) last
      CROSS JOIN programme p ON p.channel_id = last.channel_id
        AND p.start = last.start AND p.source = last.source
      GROUP BY p.channel_id''',
      [fallbackDuration.inSeconds],
    ))
      r['channel_id'] as String: DateTime.fromMillisecondsSinceEpoch(
        (r['e'] as int) * 1000,
        isUtc: true,
      ),
  };

  /// Deletes the programmes that ended before [time] (days to keep). Returns
  /// how many it deleted.
  ///
  /// Not to be called during an [import].
  Future<int> pruneBefore(DateTime time) async {
    final ids = [
      for (final r in _db.select(
        'SELECT id FROM programme INDEXED BY programme_channel_start '
        // Who ended also began: only those are read from the table.
        'WHERE start <= ?2 AND IFNULL(stop, start + ?1) <= ?2',
        [fallbackDuration.inSeconds, _secs(time)],
      ))
        r.columnAt(0) as int,
    ];
    try {
      await _deleteRows(ids);
    } on EpgImportStopped {
      return 0;
    } finally {
      if (ids.isNotEmpty) _forgetIds();
    }
    return ids.length;
  }

  /// Deletes the programmes of the sources already removed ([removeSource]). If
  /// the program closes meanwhile, it goes on the next time.
  ///
  /// Not to be called during an [import].
  Future<void> purge() async {
    try {
      while (true) {
        final next = _db.select('SELECT name FROM removed LIMIT 1').firstOrNull;
        if (next == null) return;
        await _deleteProgrammes(next['name'] as String);
      }
    } on EpgImportStopped {
      // Next time.
    }
  }

  /// Consistent "hot" backup of the guide to [destination] (a single file,
  /// without `-wal`/`-shm`; it must not exist).
  void backup(String destination) => backupDatabase(_db, destination);

  void close() => _db.close();

  // --- Serialisation -----------------------------------------------------

  static int _secs(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  static DateTime? _timeOrNull(Object? secs) =>
      secs == null ? null : _time(secs as int);

  static EpgSource _sourceFromRow(Row r) => EpgSource(
    name: r['name'] as String,
    priority: r['priority'] as int,
    url: r['url'] as String?,
    etag: r['etag'] as String?,
    lastModified: r['last_modified'] as String?,
    checkedAt: _timeOrNull(r['checked_at']),
    importedAt: _timeOrNull(r['imported_at']),
    feed: r['location'] == null
        ? null
        : EpgFeed(
            name: r['name'] as String,
            kind: EpgFeedKind.values.byName(r['kind'] as String),
            location: r['location'] as String,
            refreshInterval: switch (r['refresh_secs']) {
              final int s => Duration(seconds: s),
              _ => null,
            },
            mirrors: switch (r['mirrors']) {
              final String s => s.split('\n'),
              _ => const [],
            },
          ),
    error: r['error'] as String?,
    errorAt: _timeOrNull(r['error_at']),
    fileSize: r['file_size'] as int?,
    fileModified: switch (r['file_modified']) {
      final int ms => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
      _ => null,
    },
  );

  static DateTime _time(int secs) =>
      DateTime.fromMillisecondsSinceEpoch(secs * 1000, isUtc: true);

  static List<Map<String, Object?>> _texts(List<EpgText> t) => [
    for (final x in t) x.toJson(),
  ];

  static List<EpgText> _fromTexts(Object? json) => [
    for (final x in (json as List<Object?>? ?? const []))
      EpgText.fromJson((x as Map).cast<String, Object?>()),
  ];

  static List<String> _strings(Object? json) =>
      (json as List<Object?>? ?? const []).cast<String>();

  static String _channelJson(EpgChannel c) => jsonEncode({
    'id': c.id,
    if (c.displayNames.isNotEmpty) 'n': _texts(c.displayNames),
    if (c.icons.isNotEmpty) 'i': c.icons,
    if (c.urls.isNotEmpty) 'u': c.urls,
    if (c.extra.isNotEmpty) 'x': c.extra,
  });

  static EpgChannel _channelFromJson(String data) {
    final j = (jsonDecode(data) as Map).cast<String, Object?>();
    return EpgChannel(
      id: j['id'] as String,
      displayNames: _fromTexts(j['n']),
      icons: _strings(j['i']),
      urls: _strings(j['u']),
      extra: _strings(j['x']),
    );
  }

  static String _programmeJson(EpgProgramme p) => jsonEncode({
    if (p.titles.isNotEmpty) 't': _texts(p.titles),
    if (p.subTitles.isNotEmpty) 's': _texts(p.subTitles),
    if (p.descriptions.isNotEmpty) 'd': _texts(p.descriptions),
    if (p.categories.isNotEmpty) 'c': _texts(p.categories),
    if (p.episodeNums.isNotEmpty) 'e': _texts(p.episodeNums),
    if (p.icons.isNotEmpty) 'i': p.icons,
    if (p.ratings.isNotEmpty) 'r': _texts(p.ratings),
    if (p.extra.isNotEmpty) 'x': p.extra,
  });

  static EpgProgramme _programmeFromRow(
    String channelId,
    Row r,
    Duration shift,
  ) {
    final j = (jsonDecode(r['data'] as String) as Map).cast<String, Object?>();
    final stop = r['stop'] as int?;
    return EpgProgramme(
      channelId: channelId,
      start: _time(r['start'] as int).add(shift),
      stop: stop == null ? null : _time(stop).add(shift),
      titles: _fromTexts(j['t']),
      subTitles: _fromTexts(j['s']),
      descriptions: _fromTexts(j['d']),
      categories: _fromTexts(j['c']),
      episodeNums: _fromTexts(j['e']),
      icons: _strings(j['i']),
      ratings: _fromTexts(j['r']),
      extra: _strings(j['x']),
    );
  }
}
