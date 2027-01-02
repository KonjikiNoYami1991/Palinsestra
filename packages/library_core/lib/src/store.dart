// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'changes.dart';
import 'choices.dart';
import 'derived.dart';
import 'filter.dart';
import 'health.dart';
import 'history.dart';
import 'model.dart';
import 'normalize.dart';
import 'profiles.dart';
import 'rules.dart';
import 'source.dart';
import 'source_rules.dart';
import 'version_diff.dart';

/// A list of favourites.
final class FavoriteList {
  const FavoriteList(this.id, this.name);

  final int id;
  final String name;

  @override
  String toString() => 'FavoriteList($id, $name)';
}

/// SQLite database of the library: sources, user rules, favourites and custom
/// orders. It does not contain the channels: those are rebuilt at every start
/// from the playlists with `LibraryBuilder`.
///
/// Everything is tied to stable keys (`ChannelKey`, `VariantKey`), so
/// favourites and rules survive the updates of the playlists; if a channel
/// disappears its rows stay and apply again when it reappears.
///
/// Credentials do **not** go here (see TODO "Playlist credentials"):
/// `PlaylistSource.location` must be a path or a URL without secrets.
final class LibraryStore {
  LibraryStore._(this._db, [this._path]) {
    _db.execute('PRAGMA foreign_keys = ON');
    _migrate();
    _tracking = true;
  }

  /// Opens (or creates) the database on file.
  ///
  /// The journal (WAL or classic) is chosen according to the filesystem: see
  /// `openDatabase` in `storage_core` (volumes, bind mounts, shares).
  factory LibraryStore.open(
    String path, {
    DatabaseOptions options = const DatabaseOptions(),
  }) => LibraryStore._(openDatabase(path, options: options), path);

  /// Opens the database in the databases folder of [dir] (`PALINSESTRA_DB_DIR`,
  /// default `<data>/db`), as [fileName].
  factory LibraryStore.openIn(DataDir dir, {DatabaseOptions? options}) =>
      LibraryStore.open(
        dir.databasePath(fileName),
        options: options ?? DatabaseOptions.fromEnvironment(),
      );

  /// Name of the database file in the data folder.
  static const fileName = 'library.db';

  /// In-memory database (tests, previews).
  factory LibraryStore.inMemory() => LibraryStore._(sqlite3.openInMemory());

  static const schemaVersion = 12;

  final Database _db;

  /// File of the database (`null` = in memory).
  final String? _path;

  /// Version history of playlists, choices and orders.
  late final history = HistoryStore(_db, _now);

  /// False while the schema is being upgraded.
  bool _tracking = false;

  void _migrate() {
    final version = _db.select('PRAGMA user_version').first.columnAt(0) as int;
    if (version > schemaVersion) {
      throw StateError(
        tr(
          'Library archive from a newer version ($version)',
          'Archivio libreria di una versione più recente ($version)',
        ),
      );
    }
    if (version == schemaVersion) return;
    // A previous version of the program does not open the new archive: whoever
    // goes back to it finds here the archive as it was.
    if (_path case final path? when version > 0) {
      try {
        keepCopy(_db, '$path.v$version', now: true);
      } on Exception {
        // No room for it: the upgrade itself is a single transaction.
      }
    }
    _transaction(() {
      if (version < 1) _createV1();
      if (version < 2) _migrateToV2();
      if (version < 3) _migrateToV3();
      if (version < 4) _migrateToV4();
      if (version < 5) _migrateToV5();
      if (version < 6) _migrateToV6();
      if (version < 7) _migrateToV7();
      if (version < 8) _migrateToV8();
      if (version < 9) _migrateToV9();
      if (version < 10) _migrateToV10();
      if (version < 11) _migrateToV11();
      if (version < 12) _migrateToV12();
      _db.execute('PRAGMA user_version = $schemaVersion');
    });
  }

  void _createV1() {
    _db.execute('''
        CREATE TABLE source(
          id TEXT PRIMARY KEY,
          position INTEGER NOT NULL,
          name TEXT NOT NULL,
          kind TEXT NOT NULL,
          location TEXT NOT NULL,
          enabled INTEGER NOT NULL,
          priority INTEGER NOT NULL,
          refresh_s INTEGER
        );
        CREATE TABLE setting(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE preferred_variant(
          channel_key TEXT PRIMARY KEY,
          source_id TEXT NOT NULL,
          title TEXT NOT NULL,
          ordinal INTEGER NOT NULL
        );
        CREATE TABLE split_variant(
          source_id TEXT NOT NULL, title TEXT NOT NULL, ordinal INTEGER NOT NULL,
          PRIMARY KEY (source_id, title, ordinal)
        );
        CREATE TABLE excluded_variant(
          source_id TEXT NOT NULL, title TEXT NOT NULL, ordinal INTEGER NOT NULL,
          PRIMARY KEY (source_id, title, ordinal)
        );
        -- Ogni variante appartiene al più a un gruppo di "stesso canale".
        CREATE TABLE link_member(
          link_id INTEGER NOT NULL,
          source_id TEXT NOT NULL, title TEXT NOT NULL, ordinal INTEGER NOT NULL,
          PRIMARY KEY (source_id, title, ordinal)
        );
        CREATE INDEX link_member_link ON link_member(link_id);
        CREATE TABLE favorite_list(
          id INTEGER PRIMARY KEY,
          name TEXT NOT NULL,
          position INTEGER NOT NULL
        );
        CREATE TABLE favorite(
          list_id INTEGER NOT NULL REFERENCES favorite_list(id) ON DELETE CASCADE,
          channel_key TEXT NOT NULL,
          position INTEGER NOT NULL,
          PRIMARY KEY (list_id, channel_key)
        );
        CREATE TABLE custom_order(
          group_key TEXT NOT NULL,
          channel_key TEXT NOT NULL,
          position INTEGER NOT NULL,
          PRIMARY KEY (group_key, channel_key)
        );
        ''');
  }

  /// v2: User-Agent per source and state of the last load.
  void _migrateToV2() {
    _db.execute('''
        ALTER TABLE source ADD COLUMN user_agent TEXT;
        CREATE TABLE source_status(
          source_id TEXT PRIMARY KEY,
          fetched_url TEXT,
          etag TEXT,
          last_modified TEXT,
          file_mtime INTEGER,
          file_size INTEGER,
          checked_at INTEGER,
          updated_at INTEGER,
          entries INTEGER,
          error TEXT,
          error_at INTEGER
        );
        ''');
  }

  /// v3: partial import (filters per source) and "kept" duplicates.
  void _migrateToV3() {
    _db.execute('''
        CREATE TABLE source_filter(
          source_id TEXT PRIMARY KEY,
          new_groups TEXT NOT NULL
        );
        CREATE TABLE filter_group(
          source_id TEXT NOT NULL,
          kind INTEGER NOT NULL,
          group_key TEXT NOT NULL,
          PRIMARY KEY (source_id, kind, group_key)
        );
        CREATE TABLE hidden_variant(
          source_id TEXT NOT NULL,
          title TEXT NOT NULL,
          ordinal INTEGER NOT NULL,
          PRIMARY KEY (source_id, title, ordinal)
        );
        CREATE TABLE dismissed_duplicate(id TEXT PRIMARY KEY);
        ''');
  }

  /// v4: union of sources chosen by the user (by default they are separate).
  void _migrateToV4() {
    _db.execute('''
        CREATE TABLE source_merge(
          source_id TEXT PRIMARY KEY,
          merge_id INTEGER NOT NULL
        );
        ''');
  }

  /// v5: automatic rules, history of updates and of choices.
  void _migrateToV5() {
    _db.execute('''
        CREATE TABLE source_rule(
          source_id TEXT PRIMARY KEY,
          json TEXT NOT NULL
        );
        CREATE TABLE source_snapshot(
          source_id TEXT NOT NULL,
          title TEXT NOT NULL,
          ordinal INTEGER NOT NULL,
          url_hash TEXT NOT NULL,
          grp TEXT,
          tvg_id TEXT,
          PRIMARY KEY (source_id, title, ordinal)
        );
        CREATE TABLE source_change(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          source_id TEXT NOT NULL,
          at INTEGER NOT NULL,
          added INTEGER NOT NULL,
          removed INTEGER NOT NULL,
          url_changed INTEGER NOT NULL,
          group_changed INTEGER NOT NULL,
          details TEXT NOT NULL
        );
        CREATE INDEX source_change_by_source ON source_change(source_id, id);
        CREATE TABLE choice_history(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          source_id TEXT NOT NULL,
          at INTEGER NOT NULL,
          label TEXT NOT NULL,
          json TEXT NOT NULL
        );
        CREATE INDEX choice_history_by_source ON choice_history(source_id, id);
        ''');
  }

  /// v6: matches made by hand between entries and EPG guide channels.
  void _migrateToV6() {
    _db.execute('''
        CREATE TABLE epg_link(
          source_id TEXT NOT NULL,
          title TEXT NOT NULL,
          ordinal INTEGER NOT NULL,
          epg_id TEXT NOT NULL,
          PRIMARY KEY (source_id, title, ordinal)
        );
        ''');
  }

  /// v7: last health check of each entry (no URLs saved).
  void _migrateToV7() {
    _db.execute('''
        CREATE TABLE stream_health(
          source_id TEXT NOT NULL,
          title TEXT NOT NULL,
          ordinal INTEGER NOT NULL,
          status TEXT NOT NULL,
          latency_ms INTEGER,
          http_code INTEGER,
          checked_at INTEGER NOT NULL,
          fails INTEGER NOT NULL,
          PRIMARY KEY (source_id, title, ordinal)
        );
        ''');
  }

  /// v8: adaptive update (choice per source and learned interval).
  void _migrateToV8() {
    _db.execute('''
        ALTER TABLE source ADD COLUMN adaptive INTEGER NOT NULL DEFAULT 1;
        ALTER TABLE source_status ADD COLUMN next_s INTEGER;
        ALTER TABLE source_status ADD COLUMN unchanged INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE source_status ADD COLUMN fresh_s INTEGER;
        ''');
  }

  /// v9: profiles of sources.
  void _migrateToV9() {
    _db.execute('''
        CREATE TABLE source_profile(
          id INTEGER PRIMARY KEY,
          name TEXT NOT NULL,
          position INTEGER NOT NULL
        );
        CREATE TABLE profile_source(
          profile_id INTEGER NOT NULL
            REFERENCES source_profile(id) ON DELETE CASCADE,
          source_id TEXT NOT NULL,
          PRIMARY KEY (profile_id, source_id)
        );
        ''');
  }

  /// v11: saved versions of the children (deleted with the child).
  void _migrateToV11() {
    _db.execute('''
        CREATE TABLE derived_version(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          source_id TEXT NOT NULL REFERENCES source(id) ON DELETE CASCADE,
          at INTEGER NOT NULL,
          label TEXT NOT NULL,
          entries INTEGER NOT NULL,
          doc BLOB NOT NULL,
          meta TEXT NOT NULL
        );
        CREATE INDEX derived_version_source ON derived_version(source_id, id);
        ''');
  }

  /// v12: a single history for everything; the versions already saved go into
  /// it.
  void _migrateToV12() {
    _db.execute(HistoryStore.schema);
    DateTime time(Row r) => DateTime.fromMillisecondsSinceEpoch(r['at'] as int);
    for (final r in _db.select('SELECT * FROM derived_version ORDER BY id')) {
      history.import(
        HistoryScope.editor,
        r['source_id'] as String,
        time(r),
        r['label'] as String,
        [r['doc'] as List<int>, utf8.encode(r['meta'] as String)],
        entries: r['entries'] as int,
      );
    }
    for (final r in _db.select('SELECT * FROM choice_history ORDER BY id')) {
      history.import(
        HistoryScope.playlist,
        r['source_id'] as String,
        time(r),
        tr('Before: ${r['label']}', 'Prima di: ${r['label']}'),
        [utf8.encode('{"choices":${r['json']}}')],
      );
    }
    _db.execute('DROP TABLE derived_version; DROP TABLE choice_history;');
  }

  /// v10: derived playlists. The old unions ("Merge with…", table
  /// `source_merge`, later dropped) become children that follow their sources;
  /// the merged sources are switched off
  /// (they stay loaded for the child) so the channel list does not change.
  void _migrateToV10() {
    _db.execute('''
        CREATE TABLE derived(
          source_id TEXT PRIMARY KEY REFERENCES source(id) ON DELETE CASCADE,
          follow INTEGER NOT NULL,
          doc BLOB NOT NULL,
          meta TEXT NOT NULL,
          version INTEGER NOT NULL
        );
        CREATE TABLE derived_parent(
          child_id TEXT NOT NULL REFERENCES source(id) ON DELETE CASCADE,
          parent_id TEXT NOT NULL,
          new_channels TEXT NOT NULL,
          position INTEGER NOT NULL,
          PRIMARY KEY (child_id, parent_id)
        );
        ''');
    final names = {
      for (final r in _db.select('SELECT id, name FROM source'))
        r['id'] as String: r['name'] as String,
    };
    final order = [
      for (final r in _db.select('SELECT id FROM source ORDER BY position'))
        r['id'] as String,
    ];
    final sets = <int, List<String>>{};
    for (final r in _db.select('SELECT * FROM source_merge')) {
      final id = r['source_id'] as String;
      if (names.containsKey(id)) {
        sets.putIfAbsent(r['merge_id'] as int, () => []).add(id);
      }
    }
    for (final MapEntry(key: mergeId, value: members) in sets.entries) {
      if (members.length < 2) continue;
      members.sort((a, b) => order.indexOf(a).compareTo(order.indexOf(b)));
      var id = 'merge$mergeId';
      while (names.containsKey(id)) {
        id = '${id}_';
      }
      names[id] = '';
      saveSource(
        PlaylistSource(
          id: id,
          name: tr(
            'Merge: ${members.map((m) => names[m]).join(' + ')}',
            'Unione: ${members.map((m) => names[m]).join(' + ')}',
          ),
          kind: SourceKind.derived,
          location: '',
        ),
      );
      _writeDerived(
        DerivedState.empty(id, [for (final m in members) ParentLink(m)]),
        label: tr('Created', 'Creata'),
      );
      for (final m in members) {
        _db.execute('UPDATE source SET enabled = 0 WHERE id = ?', [m]);
      }
    }
    _db.execute('DROP TABLE source_merge');
  }

  // ----------------------------------------------------------------- sources

  /// Adds or updates a source; a new one goes at the end of the list.
  void saveSource(PlaylistSource s, {String? label}) => _transaction(() {
    final old = _tracking ? _source(s.id) : null;
    _tracked(
      s.id,
      label ?? _describe(old, s),
      () => _writeSource(s),
      isNew: old == null,
      // The starting point one wants to be able to go back to.
      alone: old == null,
    );
  });

  PlaylistSource? _source(String id) =>
      sources().where((s) => s.id == id).firstOrNull;

  static String _describe(PlaylistSource? old, PlaylistSource s) {
    if (old == null) return tr('Added', 'Aggiunta');
    if (old.location != s.location) {
      return tr('Link changed', 'Cambiato il link');
    }
    if (old.name != s.name) {
      return tr(
        'Name changed to “${s.name}”',
        'Cambiato il nome in «${s.name}»',
      );
    }
    if (old.enabled != s.enabled) {
      return s.enabled ? tr('On', 'Accesa') : tr('Off', 'Spenta');
    }
    return tr('Playlist settings', 'Impostazioni della playlist');
  }

  void _writeSource(PlaylistSource s) {
    final exists = _db.select('SELECT 1 FROM source WHERE id = ?', [s.id]);
    if (exists.isEmpty) {
      _db.execute(
        'INSERT INTO source VALUES (?, '
        '(SELECT coalesce(max(position) + 1, 0) FROM source), '
        '?, ?, ?, ?, ?, ?, ?, ?)',
        [
          s.id,
          s.name,
          s.kind.name,
          s.location,
          s.enabled ? 1 : 0,
          s.priority,
          s.refreshInterval?.inSeconds,
          s.userAgent,
          s.adaptive ? 1 : 0,
        ],
      );
    } else {
      _db.execute(
        'UPDATE source SET name = ?, kind = ?, location = ?, enabled = ?, '
        'priority = ?, refresh_s = ?, user_agent = ?, adaptive = ? '
        'WHERE id = ?',
        [
          s.name,
          s.kind.name,
          s.location,
          s.enabled ? 1 : 0,
          s.priority,
          s.refreshInterval?.inSeconds,
          s.userAgent,
          s.adaptive ? 1 : 0,
          s.id,
        ],
      );
    }
  }

  /// Sources in list order (which, for equal priority, decides the order of the
  /// channels).
  List<PlaylistSource> sources() => [
    for (final r in _db.select('SELECT * FROM source ORDER BY position'))
      PlaylistSource(
        id: r['id'] as String,
        name: r['name'] as String,
        kind: SourceKind.values.byName(r['kind'] as String),
        location: r['location'] as String,
        enabled: r['enabled'] == 1,
        priority: r['priority'] as int,
        refreshInterval: r['refresh_s'] == null
            ? null
            : Duration(seconds: r['refresh_s'] as int),
        userAgent: r['user_agent'] as String?,
        adaptive: r['adaptive'] != 0,
      ),
  ];

  /// State of a source's last load (`null` if never loaded).
  SourceStatus? sourceStatus(String id) {
    final r = _db.select('SELECT * FROM source_status WHERE source_id = ?', [
      id,
    ]);
    if (r.isEmpty) return null;
    final row = r.first;
    DateTime? t(String c) => row[c] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row[c] as int, isUtc: true);
    return SourceStatus(
      fetchedUrl: row['fetched_url'] as String?,
      etag: row['etag'] as String?,
      lastModified: row['last_modified'] as String?,
      fileModified: t('file_mtime'),
      fileSize: row['file_size'] as int?,
      checkedAt: t('checked_at'),
      updatedAt: t('updated_at'),
      entries: row['entries'] as int?,
      error: row['error'] as String?,
      errorAt: t('error_at'),
      nextInterval: row['next_s'] == null
          ? null
          : Duration(seconds: row['next_s'] as int),
      unchanged: row['unchanged'] as int,
      serverFresh: row['fresh_s'] == null
          ? null
          : Duration(seconds: row['fresh_s'] as int),
    );
  }

  /// Saves the state of the last load (replaces it entirely).
  void saveSourceStatus(String id, SourceStatus st) {
    int? t(DateTime? d) => d?.millisecondsSinceEpoch;
    _db.execute(
      'INSERT OR REPLACE INTO source_status VALUES '
      '(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        id,
        st.fetchedUrl,
        st.etag,
        st.lastModified,
        t(st.fileModified),
        st.fileSize,
        t(st.checkedAt),
        t(st.updatedAt),
        st.entries,
        st.error,
        t(st.errorAt),
        st.nextInterval?.inSeconds,
        st.unchanged,
        st.serverFresh?.inSeconds,
      ],
    );
  }

  /// New order of the list: ids not mentioned stay at the end.
  void setSourceOrder(List<String> ids) => _transaction(() {
    _setOrder('source', 'id', ids, keyFilter: null);
  });

  /// Deletes a source and the rules tied to its variants. Favourites and custom
  /// orders stay: they are per channel, not per source.
  ///
  /// If the source is a parent of derived playlists, the entries given in
  /// [removeFromChildren] (child → indexes of the entries) leave each child;
  /// the others that came from it stay as independent copies.
  void removeSource(
    String id, {
    Map<String, Set<int>> removeFromChildren = const {},
  }) => _transaction(() {
    for (final child in childrenOf(id)) {
      final st = derivedState(child);
      if (st == null) continue;
      st.detachParent(id, remove: removeFromChildren[child] ?? const {});
      _writeDerived(
        st,
        label: tr(
          'A parent playlist removed',
          'Tolta una playlist di partenza',
        ),
      );
    }
    _db.execute('DELETE FROM derived_parent WHERE parent_id = ?', [id]);
    _db.execute('DELETE FROM derived_parent WHERE child_id = ?', [id]);
    _db.execute('DELETE FROM derived WHERE source_id = ?', [id]);
    _db.execute('DELETE FROM source WHERE id = ?', [id]);
    _db.execute('DELETE FROM source_status WHERE source_id = ?', [id]);
    for (final t in [
      'preferred_variant',
      'split_variant',
      'excluded_variant',
      'link_member',
      'source_filter',
      'filter_group',
      'hidden_variant',
      'source_rule',
      'source_snapshot',
      'source_change',
      'epg_link',
      'stream_health',
      'profile_source',
    ]) {
      _db.execute('DELETE FROM $t WHERE source_id = ?', [id]);
    }
    _dropSingletonLinks();
    history
      ..forget(HistoryScope.editor, id)
      ..forget(HistoryScope.playlist, id);
  });

  // ------------------------------------------------------ derived playlists

  /// Creates a derived playlist (empty: the first synchronisation with the
  /// parents fills it).
  void createDerived({
    required String id,
    required String name,
    required List<ParentLink> parents,
    bool follow = true,
  }) {
    if (parents.isEmpty) {
      throw ArgumentError(
        tr('At least one parent is needed', 'Serve almeno una madre'),
      );
    }
    _transaction(() {
      final known = {for (final s in sources()) s.id};
      if (known.contains(id)) {
        throw ArgumentError(tr('Id already used: $id', 'Id già usato: $id'));
      }
      for (final p in parents) {
        if (!known.contains(p.parentId)) {
          throw ArgumentError(
            tr(
              'Unknown parent: ${p.parentId}',
              'Madre sconosciuta: ${p.parentId}',
            ),
          );
        }
      }
      final last = _db
          .select('SELECT coalesce(max(priority) + 1, 0) FROM source')
          .first
          .columnAt(0);
      saveSource(
        PlaylistSource(
          id: id,
          name: name,
          kind: SourceKind.derived,
          location: '',
          priority: last as int,
        ),
      );
      _writeDerived(
        DerivedState.empty(id, parents, follow: follow),
        label: tr('Created', 'Creata'),
      );
    });
  }

  /// Parents of each derived playlist (child → parents).
  Map<String, Set<String>> derivedParents() {
    final out = <String, Set<String>>{
      for (final r in _db.select('SELECT source_id FROM derived'))
        r['source_id'] as String: <String>{},
    };
    for (final r in _db.select('SELECT * FROM derived_parent')) {
      out[r['child_id'] as String]?.add(r['parent_id'] as String);
    }
    return out;
  }

  /// Direct children of [id], in list order.
  List<String> childrenOf(String id) => [
    for (final r in _db.select(
      'SELECT child_id FROM derived_parent JOIN source ON source.id = child_id '
      'WHERE parent_id = ? ORDER BY source.position',
      [id],
    ))
      r['child_id'] as String,
  ];

  List<ParentLink> _parentLinks(String childId) => [
    for (final r in _db.select(
      'SELECT * FROM derived_parent WHERE child_id = ? ORDER BY position',
      [childId],
    ))
      ParentLink(
        r['parent_id'] as String,
        newChannels: NewChannels.values.byName(r['new_channels'] as String),
      ),
  ];

  /// State of a derived playlist (`null` if [id] is not one).
  DerivedState? derivedState(String id) {
    final r = _db.select('SELECT * FROM derived WHERE source_id = ?', [id]);
    if (r.isEmpty) return null;
    final row = r.first;
    return DerivedState.decode(
      sourceId: id,
      follow: row['follow'] == 1,
      parents: _parentLinks(id),
      bytes: row['doc'] as List<int>,
      meta: row['meta'] as String,
      version: row['version'] as int,
    );
  }

  /// The version of the state of [id], without reading it all (`null` if [id] is
  /// not a derived playlist).
  int? derivedVersion(String id) =>
      _db.select('SELECT version FROM derived WHERE source_id = ?', [
            id,
          ]).firstOrNull?['version']
          as int?;

  /// Saves the state (parents and the "follow/frozen" choice too); the version
  /// grows.
  ///
  /// The edit goes in the history as [label]; [auto] if the user did not ask
  /// for it, [alone] if it deserves a version all of its own.
  void saveDerivedState(
    DerivedState st, {
    String? label,
    bool auto = false,
    bool alone = false,
  }) {
    final parents = derivedParents()..remove(st.sourceId);
    for (final p in st.parents) {
      if (wouldCycle(st.sourceId, p.parentId, {
        ...parents,
        st.sourceId: st.parentIds,
      })) {
        throw ArgumentError(
          tr(
            'Circular link: ${p.parentId}',
            'Collegamento circolare: ${p.parentId}',
          ),
        );
      }
    }
    _transaction(
      () => _writeDerived(
        st,
        label: label ?? tr('Edit', 'Modifica'),
        auto: auto,
        alone: alone,
      ),
    );
  }

  void _writeDerived(
    DerivedState st, {
    required String label,
    bool auto = false,
    bool alone = false,
  }) {
    if (_tracking) {
      history.touch(
        HistoryScope.editor,
        st.sourceId,
        label,
        live: () => _derivedParts(st.sourceId),
        entries: st.origins.length,
        auto: auto,
        alone: alone,
      );
    }
    st.version++;
    _db.execute('INSERT OR REPLACE INTO derived VALUES (?, ?, ?, ?, ?)', [
      st.sourceId,
      st.follow ? 1 : 0,
      st.document.toBytes(),
      st.encodeMeta(),
      st.version,
    ]);
    _db.execute('DELETE FROM derived_parent WHERE child_id = ?', [st.sourceId]);
    for (final (i, p) in st.parents.indexed) {
      _db.execute('INSERT INTO derived_parent VALUES (?, ?, ?, ?)', [
        st.sourceId,
        p.parentId,
        p.newChannels.name,
        i,
      ]);
    }
  }

  List<List<int>>? _derivedParts(String id) {
    final r = _db.select('SELECT doc, meta FROM derived WHERE source_id = ?', [
      id,
    ]);
    return r.isEmpty
        ? null
        : [r.first['doc'] as List<int>, utf8.encode(r.first['meta'] as String)];
  }

  /// Summaries of all the derived playlists.
  Map<String, DerivedSummary> derivedSummaries() => {
    for (final id in derivedParents().keys)
      if (derivedState(id) case final st?) id: st.summary(),
  };

  /// Entries of each child that came from [parentId] (child → index and title),
  /// to ask what to remove when the parent is deleted.
  Map<String, List<({int index, String title})>> entriesFromParent(
    String parentId,
  ) => {
    for (final child in childrenOf(parentId))
      if (derivedState(child) case final st?)
        child: [
          for (final i in st.entriesFrom(parentId))
            (index: i, title: st.document.entries[i].title),
        ],
  };

  /// Parents that can be added to [childId] without creating cycles.
  bool canAddParent(String childId, String parentId) =>
      !wouldCycle(childId, parentId, derivedParents());

  // ---------------------------------------------------------------- profiles

  /// Profiles of sources, in the order in which they were created.
  List<SourceProfile> profiles() {
    final members = <int, Set<String>>{};
    for (final r in _db.select('SELECT * FROM profile_source')) {
      members
          .putIfAbsent(r['profile_id'] as int, () => {})
          .add(r['source_id'] as String);
    }
    return [
      for (final r in _db.select(
        'SELECT id, name FROM source_profile ORDER BY position',
      ))
        SourceProfile(
          r['id'] as int,
          r['name'] as String,
          members[r['id'] as int] ?? const {},
        ),
    ];
  }

  /// Creates a profile (without [id]) or changes its name and playlists;
  /// returns the id. A profile without playlists makes no sense: error.
  int saveProfile(String name, Set<String> sources, {int? id}) {
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError.value(name, 'name', 'vuoto');
    if (sources.isEmpty) {
      throw ArgumentError.value(
        sources,
        'sources',
        tr('no playlists', 'nessuna playlist'),
      );
    }
    return _transaction(() {
      final int pid;
      if (id == null) {
        _db.execute(
          'INSERT INTO source_profile(name, position) VALUES '
          '(?, (SELECT coalesce(max(position) + 1, 0) FROM source_profile))',
          [n],
        );
        pid = _db.lastInsertRowId;
      } else {
        _db.execute('UPDATE source_profile SET name = ? WHERE id = ?', [n, id]);
        _db.execute('DELETE FROM profile_source WHERE profile_id = ?', [id]);
        pid = id;
      }
      for (final s in sources) {
        _db.execute('INSERT INTO profile_source VALUES (?, ?)', [pid, s]);
      }
      return pid;
    });
  }

  void removeProfile(int id) => _transaction(() {
    _db.execute('DELETE FROM profile_source WHERE profile_id = ?', [id]);
    _db.execute('DELETE FROM source_profile WHERE id = ?', [id]);
  });

  /// Switches on exactly the playlists [ids] and switches off the others;
  /// returns those that were on before (to undo).
  Set<String> setEnabledSources(Set<String> ids) => _transaction(() {
    final before = {
      for (final s in sources())
        if (s.enabled) s.id,
    };
    for (final s in sources()) {
      _db.execute('UPDATE source SET enabled = ? WHERE id = ?', [
        ids.contains(s.id) ? 1 : 0,
        s.id,
      ]);
    }
    return before;
  });

  /// Applies profile [id] (see [setEnabledSources]); `null` if it does not
  /// exist or if none of its playlists exists any more (everything is not
  /// switched off).
  Set<String>? applyProfile(int id) {
    final p = profiles().where((p) => p.id == id).firstOrNull;
    if (p == null) return null;
    final existing = {for (final s in sources()) s.id};
    if (p.sources.intersection(existing).isEmpty) return null;
    return setEnabledSources(p.sources);
  }

  // ------------------------------------------------------------------- rules

  /// Rebuilds the saved [LibraryRules].
  LibraryRules loadRules({NameNormalizer normalizer = const NameNormalizer()}) {
    final links = <int, Set<VariantKey>>{};
    for (final r in _db.select('SELECT * FROM link_member ORDER BY link_id')) {
      links.putIfAbsent(r['link_id'] as int, () => {}).add(_vk(r));
    }
    return LibraryRules(
      groupSeparators: groupSeparators,
      normalizer: normalizer,
      confirmedLinks: links.values.toList(),
      splitVariants: _variantSet('split_variant'),
      excludedFromFailover: _variantSet('excluded_variant'),
      preferredVariants: {
        for (final r in _db.select('SELECT * FROM preferred_variant'))
          ChannelKey(r['channel_key'] as String): _vk(r),
      },
      customOrders: _customOrders(),
      sourceFilters: _loadFilters(),
      sourceRules: _loadSourceRules(),
      epgLinks: epgLinks(),
    );
  }

  Map<String, List<ChannelKey>> _customOrders() {
    final orders = <String, List<ChannelKey>>{};
    for (final r in _db.select(
      'SELECT * FROM custom_order ORDER BY group_key, position',
    )) {
      orders
          .putIfAbsent(r['group_key'] as String, () => [])
          .add(ChannelKey(r['channel_key'] as String));
    }
    return orders;
  }

  Map<String, SourceFilter> _loadFilters() {
    final policy = {
      for (final r in _db.select('SELECT * FROM source_filter'))
        r['source_id'] as String: NewGroupPolicy.values.byName(
          r['new_groups'] as String,
        ),
    };
    final excluded = <String, Set<String>>{};
    final known = <String, Set<String>>{};
    for (final r in _db.select('SELECT * FROM filter_group')) {
      (r['kind'] == _excludedGroup ? excluded : known)
          .putIfAbsent(r['source_id'] as String, () => {})
          .add(r['group_key'] as String);
    }
    final hidden = <String, Set<VariantKey>>{};
    for (final r in _db.select('SELECT * FROM hidden_variant')) {
      hidden.putIfAbsent(r['source_id'] as String, () => {}).add(_vk(r));
    }
    return {
      for (final id in {
        ...policy.keys,
        ...excluded.keys,
        ...known.keys,
        ...hidden.keys,
      })
        id: SourceFilter(
          excludedGroups: excluded[id] ?? const {},
          excludedVariants: hidden[id] ?? const {},
          knownGroups: known[id] ?? const {},
          newGroups: policy[id] ?? NewGroupPolicy.include,
        ),
    };
  }

  static const _excludedGroup = 0, _knownGroup = 1;

  // ----------------------------------------------------- partial import

  /// Import filter of source [sourceId] (empty if never chosen).
  SourceFilter sourceFilter(String sourceId) =>
      _loadFilters()[sourceId] ?? SourceFilter.none;

  /// The sources whose groups the user has not chosen yet.
  Set<String> pendingSources() => {
    for (final r in _db.select(
      'SELECT source_id FROM filter_group WHERE kind = ? AND group_key = ?',
      [_knownGroup, SourceFilter.pendingMarker],
    ))
      r['source_id'] as String,
  };

  /// Replaces the filter of source [sourceId] (hidden entries included). The
  /// previous state goes in the history of choices with [label].
  void setSourceFilter(String sourceId, SourceFilter filter, {String? label}) =>
      _transaction(
        () => _tracked(
          sourceId,
          label ??
              tr('Choice of groups and channels', 'Scelta di gruppi e canali'),
          () => _writeFilter(sourceId, filter),
        ),
      );

  void _writeFilter(String sourceId, SourceFilter filter) {
    for (final t in ['source_filter', 'filter_group', 'hidden_variant']) {
      _db.execute('DELETE FROM $t WHERE source_id = ?', [sourceId]);
    }
    _db.execute('INSERT INTO source_filter VALUES (?, ?)', [
      sourceId,
      filter.newGroups.name,
    ]);
    for (final (kind, keys) in [
      (_excludedGroup, filter.excludedGroups),
      (_knownGroup, filter.knownGroups),
    ]) {
      for (final k in keys) {
        _db.execute('INSERT INTO filter_group VALUES (?, ?, ?)', [
          sourceId,
          kind,
          k,
        ]);
      }
    }
    for (final v in filter.excludedVariants) {
      if (v.sourceId != sourceId) continue;
      _db.execute('INSERT INTO hidden_variant VALUES (?, ?, ?)', _vkArgs(v));
    }
  }

  /// Hides (or shows again) single entries, of any source: it is the "hide"
  /// action of the duplicate cleanup. The entries stay in the playlist.
  void setHidden(Iterable<VariantKey> variants, bool hidden) =>
      _transaction(() {
        for (final id in {for (final v in variants) v.sourceId}) {
          _tracked(
            id,
            hidden
                ? tr('Hidden entries', 'Voci nascoste')
                : tr('Entries shown again', 'Voci rimostrate'),
            () {
              for (final v in variants.where((v) => v.sourceId == id)) {
                _db.execute(
                  hidden
                      ? 'INSERT OR IGNORE INTO hidden_variant VALUES (?, ?, ?)'
                      : 'DELETE FROM hidden_variant '
                            'WHERE source_id = ? AND title = ? AND ordinal = ?',
                  _vkArgs(v),
                );
              }
            },
          );
        }
      });

  /// Duplicates the user has decided to keep (`DuplicateSet.id`).
  Set<String> get dismissedDuplicates => {
    for (final r in _db.select('SELECT id FROM dismissed_duplicate'))
      r.columnAt(0) as String,
  };

  /// "Keep separate" (or undo).
  void setDuplicateDismissed(String id, bool dismissed) => _db.execute(
    dismissed
        ? 'INSERT OR IGNORE INTO dismissed_duplicate VALUES (?)'
        : 'DELETE FROM dismissed_duplicate WHERE id = ?',
    [id],
  );

  // ---------------------------------------------------- automatic rules

  Map<String, List<SourceRule>> _loadSourceRules() => {
    for (final r in _db.select('SELECT * FROM source_rule'))
      r['source_id'] as String: _decodeRules(r['json'] as String),
  };

  static List<SourceRule> _decodeRules(String json) => [
    for (final j in jsonDecode(json) as List) ?SourceRule.fromJson(j),
  ];

  /// Automatic rules of source [sourceId], in order.
  List<SourceRule> sourceRules(String sourceId) {
    final r = _db.select('SELECT json FROM source_rule WHERE source_id = ?', [
      sourceId,
    ]);
    return r.isEmpty ? const [] : _decodeRules(r.first.columnAt(0) as String);
  }

  /// Replaces the automatic rules (the previous state goes in the history).
  void setSourceRules(
    String sourceId,
    List<SourceRule> rules, {
    String? label,
  }) => _transaction(
    () => _tracked(
      sourceId,
      label ?? tr('Automatic rules', 'Regole automatiche'),
      () => _writeRules(sourceId, rules),
    ),
  );

  void _writeRules(String sourceId, List<SourceRule> rules) {
    _db.execute('DELETE FROM source_rule WHERE source_id = ?', [sourceId]);
    if (rules.isEmpty) return;
    _db.execute('INSERT INTO source_rule VALUES (?, ?)', [
      sourceId,
      jsonEncode([for (final r in rules) r.toJson()]),
    ]);
  }

  // ---------------------------------------------------------- guide matches

  /// Manual matches entry → guide channel (of a single source with [sourceId]).
  Map<VariantKey, String> epgLinks({String? sourceId}) => {
    for (final r in _db.select(
      sourceId == null
          ? 'SELECT * FROM epg_link'
          : 'SELECT * FROM epg_link WHERE source_id = ?',
      [?sourceId],
    ))
      _vk(r): r['epg_id'] as String,
  };

  /// Matches (id) or unmatches (`null`) entries to the guide; the previous
  /// state of each source touched goes in the history of choices.
  void setEpgLinks(Map<VariantKey, String?> links, {String? label}) =>
      _transaction(() {
        for (final id in {for (final k in links.keys) k.sourceId}) {
          _tracked(
            id,
            label ?? tr('Matches to the guide', 'Abbinamenti alla guida'),
            () => _writeEpgLinks({
              for (final MapEntry(:key, :value) in links.entries)
                if (key.sourceId == id) key: value,
            }),
          );
        }
      });

  void _writeEpgLinks(Map<VariantKey, String?> links) {
    for (final MapEntry(key: k, value: id) in links.entries) {
      if (id == null || id.trim().isEmpty) {
        _db.execute(
          'DELETE FROM epg_link WHERE source_id = ? AND title = ? '
          'AND ordinal = ?',
          _vkArgs(k),
        );
      } else {
        _db.execute('INSERT OR REPLACE INTO epg_link VALUES (?, ?, ?, ?)', [
          ..._vkArgs(k),
          id.trim(),
        ]);
      }
    }
  }

  // ------------------------------------------------------------ stream health

  /// Saves the check results; [HealthRecord.fails] counts consecutive problems
  /// (it is reset when the stream answers).
  void saveHealth(
    Map<VariantKey, ProbeResult> results, {
    DateTime? at,
  }) => _transaction(() {
    final when = (at ?? _now()).millisecondsSinceEpoch;
    for (final MapEntry(key: k, value: r) in results.entries) {
      final prev = _db.select(
        'SELECT fails FROM stream_health '
        'WHERE source_id = ? AND title = ? AND ordinal = ?',
        _vkArgs(k),
      );
      final before = prev.isEmpty ? 0 : prev.first.columnAt(0) as int;
      final fails = r.status.isProblem
          ? before + 1
          : r.status.isAlive
          ? 0
          : before;
      _db.execute(
        'INSERT OR REPLACE INTO stream_health VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          ..._vkArgs(k),
          r.status.name,
          r.latency?.inMilliseconds,
          r.httpCode,
          when,
          fails,
        ],
      );
    }
  });

  /// Last check results of source [sourceId].
  Map<VariantKey, HealthRecord> health(String sourceId) => {
    for (final r in _db.select(
      'SELECT * FROM stream_health WHERE source_id = ?',
      [sourceId],
    ))
      if (HealthStatus.values.asNameMap()[r['status']] case final status?)
        _vk(r): HealthRecord(
          ProbeResult(
            status,
            latency: switch (r['latency_ms']) {
              final int ms => Duration(milliseconds: ms),
              _ => null,
            },
            httpCode: r['http_code'] as int?,
          ),
          DateTime.fromMillisecondsSinceEpoch(r['checked_at'] as int),
          r['fails'] as int,
        ),
  };

  // ----------------------------------------------------- history of choices

  /// Current choices of source [sourceId] (filter and rules).
  SourceChoices choices(String sourceId) => SourceChoices(
    filter: sourceFilter(sourceId),
    rules: sourceRules(sourceId),
    epgLinks: epgLinks(sourceId: sourceId),
  );

  /// Replaces all the choices (restore or import); the previous state stays in
  /// the history, so this can be undone too.
  void setChoices(String sourceId, SourceChoices choices, {String? label}) =>
      _transaction(
        () => _tracked(
          sourceId,
          label ?? tr('Restore', 'Ripristino'),
          alone: true,
          () {
            _writeFilter(sourceId, choices.filter);
            _writeRules(sourceId, choices.rules);
            _db.execute('DELETE FROM epg_link WHERE source_id = ?', [sourceId]);
            _writeEpgLinks({
              for (final MapEntry(:key, :value) in choices.epgLinks.entries)
                if (key.sourceId == sourceId) key: value,
            });
          },
        ),
      );

  /// Puts back the settings and choices of version [versionId]; `false` if it
  /// no longer exists.
  bool restorePlaylist(String id, int versionId) => _transaction(() {
    final old = playlistVersion(id, versionId);
    if (old == null) return false;
    _tracked(id, restoreLabel(versionId), alone: true, () {
      _writeSource(old.source);
      final c = old.choices;
      _writeFilter(id, c.filter);
      _writeRules(id, c.rules);
      _db.execute('DELETE FROM epg_link WHERE source_id = ?', [id]);
      _writeEpgLinks(c.epgLinks);
    });
    return true;
  });

  // ----------------------------------------------------------- version history

  /// Runs [change] on playlist [id] and, if something changed, records it in
  /// the history as [label].
  void _tracked(
    String id,
    String label,
    void Function() change, {
    bool isNew = false,
    bool alone = false,
  }) {
    if (!_tracking) return change();
    final before = isNew ? null : _look(id);
    change();
    history.record(
      HistoryScope.playlist,
      id,
      label,
      before: before,
      after: _look(id),
      alone: alone,
    );
  }

  /// Settings and choices of a playlist, as the history keeps them. The link
  /// has the placeholders, never the credentials.
  String _look(String id) {
    final s = _source(id);
    return jsonEncode({
      if (s != null)
        'settings': {
          'name': s.name,
          'kind': s.kind.name,
          'location': s.location,
          'enabled': s.enabled,
          'refresh': s.refreshInterval?.inSeconds,
          'userAgent': s.userAgent,
          'adaptive': s.adaptive,
        },
      'choices': choices(id).toJson(),
    });
  }

  /// Order of playlists and channels, with [view]: what whoever shows the
  /// channels keeps on its own (order of the groups, numbers).
  String _order(Map<String, Object?> view) => jsonEncode({
    'sources': [for (final s in sources()) s.id],
    'channels': {
      for (final MapEntry(:key, :value) in _customOrders().entries)
        key: [for (final k in value) k.value],
    },
    ...view,
  });

  /// Records the order as it is now, if it changed since last time. [user]
  /// because each user can have their own.
  void recordOrder(
    String user,
    Map<String, Object?> view, {
    String? label,
    bool alone = false,
  }) => _transaction(() {
    const scope = HistoryScope.order;
    final last = history.versions(scope, user).firstOrNull;
    final before = last == null
        ? null
        : utf8.decode(history.content(scope, user, last.id)!.first);
    final after = _order(view);
    // A playlist added or removed is not a new order.
    if (label == null && before != null && _moved(before, after).isEmpty) {
      return;
    }
    history.record(
      scope,
      user,
      label ??
          (before == null
              ? tr('As it was before', 'Com\'era prima')
              : _whatMoved(before, after)),
      before: before,
      after: after,
      auto: before == null,
      alone: alone || before == null,
    );
  });

  static Map<String, String> get _orderParts => {
    'sources': tr('Order of the playlists', 'Ordine delle playlist'),
    'groups': tr('Order of the groups', 'Ordine dei gruppi'),
    'channels': tr('Channel order', 'Ordine dei canali'),
    'numbers': tr('Channel numbers', 'Numeri dei canali'),
    'sorts': tr('LCN order', 'Ordine LCN'),
  };

  static List<String> _moved(String before, String after) {
    final a = jsonDecode(before) as Map, b = jsonDecode(after) as Map;
    return [
      for (final MapEntry(:key, :value) in _orderParts.entries)
        if (key == 'sources'
            ? _reordered(a[key], b[key])
            : jsonEncode(a[key]) != jsonEncode(b[key]))
          value,
    ];
  }

  static String _whatMoved(String before, String after) {
    final parts = _moved(before, after);
    return parts.isEmpty ? tr('Order', 'Ordine') : parts.join(', ');
  }

  /// Whether the entries in common between [before] and [after] are in a
  /// different order.
  static bool _reordered(Object? before, Object? after) {
    final a = before as List? ?? const [], b = after as List? ?? const [];
    return a.where(b.contains).join('\n') != b.where(a.contains).join('\n');
  }

  /// Puts back the order of version [id] of [user] (playlists and channels) and
  /// returns the part kept by whoever shows the channels; `null` if it no
  /// longer exists. After putting that back in place, [recordOrder] must be
  /// called.
  Map<String, Object?>? restoreOrder(String user, int id) => _transaction(() {
    final parts = history.content(HistoryScope.order, user, id);
    if (parts == null) return null;
    final old = jsonDecode(utf8.decode(parts.first)) as Map<String, Object?>;
    final ids = {for (final s in sources()) s.id};
    final order = [
      for (final s in (old['sources'] as List).cast<String>())
        if (ids.remove(s)) s,
      ...ids,
    ];
    setSourceOrder(order);
    for (final (i, s) in order.indexed) {
      _db.execute('UPDATE source SET priority = ? WHERE id = ?', [i, s]);
    }
    _db.execute('DELETE FROM custom_order');
    setCustomOrders({
      for (final MapEntry(:key, :value)
          in (old['channels'] as Map<String, Object?>).entries)
        key: [for (final k in value as List) ChannelKey(k as String)],
    });
    return {
      for (final MapEntry(:key, :value) in old.entries)
        if (key != 'sources' && key != 'channels') key: value,
    };
  });

  static String _restored(DateTime? t) {
    if (t == null) return tr('A version restored', 'Ripristinata una versione');
    String two(int n) => '$n'.padLeft(2, '0');
    return tr(
      'Restored the version of ${t.day}/${t.month}/${t.year} ${two(t.hour)}:${two(t.minute)}',
      'Ripristinata la versione del ${t.day}/${t.month}/${t.year} '
          '${two(t.hour)}:${two(t.minute)}',
    );
  }

  /// What the restore of version [id] is called in the history.
  String restoreLabel(int id) => _restored(history.timeOf(id));

  /// Editable playlist as it was in version [versionId] (with the parents and
  /// the "follow/frozen" choice of now), or `null` if it no longer exists.
  DerivedState? editorVersion(String id, int versionId) {
    final parts = history.content(HistoryScope.editor, id, versionId);
    final now = derivedState(id);
    if (parts == null || now == null) return null;
    if (parts.isEmpty) return now;
    return DerivedState.decode(
      sourceId: id,
      follow: now.follow,
      parents: now.parents,
      bytes: parts[0],
      meta: utf8.decode(parts[1]),
      version: now.version,
    );
  }

  /// Settings and choices of playlist [id] in version [versionId], or `null` if
  /// it no longer exists. Choices saved by earlier editions have no settings.
  ({PlaylistSource source, SourceChoices choices, bool keptLink})?
  playlistVersion(String id, int versionId) {
    final parts = history.content(HistoryScope.playlist, id, versionId);
    final now = _source(id);
    if (parts == null || parts.isEmpty || now == null) return null;
    final old = jsonDecode(utf8.decode(parts.first)) as Map<String, Object?>;
    final choices = SourceChoices.fromJson(id, old['choices']);
    final s = old['settings'];
    if (s is! Map) return (source: now, choices: choices, keptLink: false);
    var location = s['location'] as String;
    // Today's credentials must not reach a different server.
    final other =
        location != now.location &&
        now.kind == SourceKind.url &&
        Uri.tryParse(location)?.place != Uri.tryParse(now.location)?.place;
    if (other || s['kind'] != now.kind.name) location = now.location;
    return (
      source: PlaylistSource(
        id: id,
        name: s['name'] as String,
        kind: now.kind,
        location: location,
        enabled: s['enabled'] as bool,
        priority: now.priority,
        refreshInterval: switch (s['refresh']) {
          final int n => Duration(seconds: n),
          _ => null,
        },
        userAgent: s['userAgent'] as String?,
        adaptive: s['adaptive'] as bool,
      ),
      choices: choices,
      keptLink: other,
    );
  }

  /// Differences from version [from] to version [to] (`null` = as it is now) of
  /// [target].
  VersionDiff? compareVersions(
    HistoryScope scope,
    String target,
    int from, [
    int? to,
  ]) {
    to ??= history.versions(scope, target).firstOrNull?.id;
    if (to == null) return null;
    if (scope == HistoryScope.editor) {
      final a = editorVersion(target, from), b = editorVersion(target, to);
      return a == null || b == null
          ? null
          : VersionDiff.documents(a.document, b.document);
    }
    final a = history.content(scope, target, from);
    final b = history.content(scope, target, to);
    if (a == null || a.isEmpty || b == null || b.isEmpty) return null;
    return VersionDiff.of(
      (scope == HistoryScope.playlist ? _lookChanges : _orderChanges)(
        jsonDecode(utf8.decode(a.first)) as Map<String, Object?>,
        jsonDecode(utf8.decode(b.first)) as Map<String, Object?>,
      ),
    );
  }

  static Iterable<VersionChange> _lookChanges(
    Map<String, Object?> before,
    Map<String, Object?> after,
  ) sync* {
    const changed = VersionChangeKind.changed;
    if ((before['settings'], after['settings']) case (
      final Map<String, Object?> a,
      final Map<String, Object?> b,
    )) {
      String every(Object? s) => s is int
          ? tr('every ${s ~/ 60} minutes', 'ogni ${s ~/ 60} minuti')
          : tr('never', 'mai');
      if (a['name'] != b['name']) {
        yield VersionChange(
          changed,
          tr('Name', 'Nome'),
          '«${a['name']}» → «${b['name']}»',
        );
      }
      if (a['location'] != b['location']) {
        yield const VersionChange(changed, 'Link');
      }
      if (a['enabled'] != b['enabled']) {
        yield VersionChange(
          changed,
          b['enabled'] == true ? tr('On', 'Accesa') : tr('Off', 'Spenta'),
        );
      }
      if (a['refresh'] != b['refresh']) {
        yield VersionChange(
          changed,
          tr('Update', 'Aggiornamento'),
          '${every(a['refresh'])} → ${every(b['refresh'])}',
        );
      }
      if (a['adaptive'] != b['adaptive']) {
        yield VersionChange(
          changed,
          tr('Adaptive update', 'Aggiornamento adattivo'),
        );
      }
      if (a['userAgent'] != b['userAgent']) {
        yield const VersionChange(changed, 'User-Agent');
      }
    }
    final a = SourceChoices.fromJson('', before['choices']);
    final b = SourceChoices.fromJson('', after['choices']);
    String group(String key) => key.isEmpty
        ? tr('No group', 'Senza gruppo')
        : key.replaceAll('\u001f', ' › ');
    yield* VersionDiff.sets(
      a.filter.excludedGroups.map(group),
      b.filter.excludedGroups.map(group),
      tr('group hidden', 'gruppo nascosto'),
    );
    yield* VersionDiff.sets(
      a.filter.excludedVariants.map((v) => v.title),
      b.filter.excludedVariants.map((v) => v.title),
      tr('channel hidden', 'canale nascosto'),
    );
    if (a.filter.newGroups != b.filter.newGroups) {
      yield VersionChange(changed, tr('New groups', 'Gruppi nuovi'));
    }
    yield* VersionDiff.sets(
      a.rules.map((r) => r.pattern),
      b.rules.map((r) => r.pattern),
      tr('automatic rule', 'regola automatica'),
    );
    if (a.rules.length == b.rules.length && a.rules.isNotEmpty) {
      if (jsonEncode([for (final r in a.rules) r.toJson()]) !=
          jsonEncode([for (final r in b.rules) r.toJson()])) {
        yield VersionChange(
          changed,
          tr('Automatic rules', 'Regole automatiche'),
        );
      }
    }
    yield* VersionDiff.sets(
      a.epgLinks.entries.map((e) => '${e.key.title} → ${e.value}'),
      b.epgLinks.entries.map((e) => '${e.key.title} → ${e.value}'),
      tr('match to the guide', 'abbinamento alla guida'),
    );
  }

  static Iterable<VersionChange> _orderChanges(
    Map<String, Object?> before,
    Map<String, Object?> after,
  ) sync* {
    if (_reordered(before['sources'], after['sources'])) {
      yield VersionChange(
        VersionChangeKind.changed,
        tr('Order of the playlists', 'Ordine delle playlist'),
      );
    }
    for (final part in ['groups', 'channels', 'numbers', 'sorts']) {
      final a = before[part] as Map? ?? const {};
      final b = after[part] as Map? ?? const {};
      for (final k in {...a.keys, ...b.keys}) {
        if (jsonEncode(a[k]) == jsonEncode(b[k])) continue;
        final where = '$k'.isEmpty
            ? tr('Top level', 'Primo livello')
            : '$k'.replaceAll('\u001f', ' › ');
        yield part == 'numbers'
            ? VersionChange(
                VersionChangeKind.changed,
                _channelName(where),
                tr(
                  'number ${a[k] ?? "from the playlist"} → ${b[k] ?? "from the playlist"}',
                  'numero ${a[k] ?? 'della playlist'} → '
                      '${b[k] ?? 'della playlist'}',
                ),
              )
            : VersionChange(
                VersionChangeKind.changed,
                part == 'sorts'
                    ? tr(
                        'LCN order of a playlist',
                        'Ordine LCN di una playlist',
                      )
                    : where,
                part == 'sorts' ? null : _orderParts[part]!.toLowerCase(),
              );
      }
    }
  }

  /// From a key such as `name:rai 1@s1` to `rai 1`.
  static String _channelName(String key) => key
      .replaceFirst(RegExp(r'^\w+:'), '')
      .replaceFirst(RegExp(r'@[^@]*$'), '');

  void _trim(String table, String sourceId, int keep) => _db.execute(
    'DELETE FROM $table WHERE source_id = ? AND id NOT IN '
    '(SELECT id FROM $table WHERE source_id = ? ORDER BY id DESC LIMIT ?)',
    [sourceId, sourceId, keep],
  );

  // ------------------------------------------------------- history of updates

  /// Updates kept per source in the history.
  static const changeHistoryLimit = 50;

  /// Compares [entries] with the summary of the previous update, records the
  /// differences and saves the new summary. Returns `null` at the first import
  /// (nothing to compare with) or if nothing changes.
  PlaylistChanges? recordUpdate(
    String sourceId,
    List<EntrySummary> entries, {
    DateTime? at,
  }) {
    PlaylistChanges? result;
    _transaction(() {
      final before = [
        for (final r in _db.select(
          'SELECT * FROM source_snapshot WHERE source_id = ?',
          [sourceId],
        ))
          EntrySummary(
            title: r['title'] as String,
            ordinal: r['ordinal'] as int,
            urlHash: r['url_hash'] as String,
            group: r['grp'] as String?,
            tvgId: r['tvg_id'] as String?,
          ),
      ];
      final changes = PlaylistChanges.between(before, entries);
      if (before.isNotEmpty && changes.isEmpty) return;
      _db.execute('DELETE FROM source_snapshot WHERE source_id = ?', [
        sourceId,
      ]);
      final insert = _db.prepare(
        'INSERT OR REPLACE INTO source_snapshot VALUES (?, ?, ?, ?, ?, ?)',
      );
      try {
        for (final e in entries) {
          insert.execute([
            sourceId,
            e.title,
            e.ordinal,
            e.urlHash,
            e.group,
            e.tvgId,
          ]);
        }
      } finally {
        insert.close();
      }
      if (before.isEmpty) return;
      _db.execute(
        'INSERT INTO source_change VALUES (NULL, ?, ?, ?, ?, ?, ?, ?)',
        [
          sourceId,
          (at ?? _now()).millisecondsSinceEpoch,
          changes.added,
          changes.removed,
          changes.urlChanged,
          changes.groupChanged,
          jsonEncode([for (final c in changes.details) c.toJson()]),
        ],
      );
      _trim('source_change', sourceId, changeHistoryLimit);
      result = changes;
    });
    return result;
  }

  /// Updates with changes, most recent first.
  List<ChangeRecord> changeHistory(String sourceId, {int limit = 20}) => [
    for (final r in _db.select(
      'SELECT * FROM source_change WHERE source_id = ? '
      'ORDER BY id DESC LIMIT ?',
      [sourceId, limit],
    ))
      ChangeRecord(
        r['id'] as int,
        sourceId,
        DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
        PlaylistChanges(
          added: r['added'] as int,
          removed: r['removed'] as int,
          urlChanged: r['url_changed'] as int,
          groupChanged: r['group_changed'] as int,
          details: [
            for (final j in jsonDecode(r['details'] as String) as List)
              ?ChannelChange.fromJson(j),
          ],
        ),
      ),
  ];

  /// Clock (replaceable in tests).
  DateTime Function() clock = DateTime.now;
  DateTime _now() => clock();

  /// Separators of hierarchical groups (the defaults if never set).
  List<String> get groupSeparators {
    final r = _db.select(
      "SELECT value FROM setting WHERE key = 'group_separators'",
    );
    if (r.isEmpty) return const LibraryRules().groupSeparators;
    return (jsonDecode(r.first.columnAt(0) as String) as List<Object?>)
        .cast<String>();
  }

  set groupSeparators(List<String> value) => _db.execute(
    "INSERT OR REPLACE INTO setting VALUES ('group_separators', ?)",
    [jsonEncode(value)],
  );

  /// EPG guides chosen by the user, as JSON. They live in the guide's database,
  /// which is in no backup because it is downloaded again: this is the copy to
  /// start from (`null` = never written).
  String? get guides {
    final r = _db.select("SELECT value FROM setting WHERE key = 'guides'");
    return r.isEmpty ? null : r.first.columnAt(0) as String;
  }

  set guides(String? value) => _db.execute(
    "INSERT OR REPLACE INTO setting VALUES ('guides', ?)",
    [value ?? '[]'],
  );

  /// Copy to go back to if the file gets damaged, at most one a day.
  void keepSafeCopy(String path) => keepCopy(_db, path);

  /// Sets (or removes, with `null`) a channel's preferred variant.
  void setPreferredVariant(ChannelKey channel, VariantKey? variant) {
    if (variant == null) {
      _db.execute('DELETE FROM preferred_variant WHERE channel_key = ?', [
        channel.value,
      ]);
    } else {
      _db.execute(
        'INSERT OR REPLACE INTO preferred_variant VALUES (?, ?, ?, ?)',
        [channel.value, ..._vkArgs(variant)],
      );
    }
  }

  /// Manual "Separate" of a variant (or its undo).
  void setSplit(VariantKey v, bool split) => _flag('split_variant', v, split);

  /// Excludes (or readmits) a variant as a failover destination.
  void setExcludedFromFailover(VariantKey v, bool excluded) =>
      _flag('excluded_variant', v, excluded);

  /// Confirms that [variants] are the same channel. If any is already part of
  /// an earlier confirmation, the groups are merged.
  void confirmSameChannel(Set<VariantKey> variants) {
    if (variants.length < 2) return;
    _transaction(() {
      final ids = <int>{};
      for (final v in variants) {
        final r = _db.select(
          'SELECT link_id FROM link_member '
          'WHERE source_id = ? AND title = ? AND ordinal = ?',
          _vkArgs(v),
        );
        if (r.isNotEmpty) ids.add(r.first.columnAt(0) as int);
      }
      final target = ids.isEmpty
          ? (_db
                    .select(
                      'SELECT coalesce(max(link_id) + 1, 0) FROM link_member',
                    )
                    .first
                    .columnAt(0)
                as int)
          : (ids.toList()..sort()).first;
      for (final id in ids) {
        _db.execute('UPDATE link_member SET link_id = ? WHERE link_id = ?', [
          target,
          id,
        ]);
      }
      for (final v in variants) {
        _db.execute('INSERT OR REPLACE INTO link_member VALUES (?, ?, ?, ?)', [
          target,
          ..._vkArgs(v),
        ]);
      }
    });
  }

  /// Removes a variant from its "same channel" confirmation.
  void unlinkVariant(VariantKey v) => _transaction(() {
    _db.execute(
      'DELETE FROM link_member '
      'WHERE source_id = ? AND title = ? AND ordinal = ?',
      _vkArgs(v),
    );
    _dropSingletonLinks();
  });

  // -------------------------------------------------------------- favourites

  /// Creates a list of favourites at the end; returns the id.
  int createFavoriteList(String name) {
    _db.execute(
      'INSERT INTO favorite_list(name, position) '
      'VALUES (?, (SELECT coalesce(max(position) + 1, 0) FROM favorite_list))',
      [name],
    );
    return _db.lastInsertRowId;
  }

  void renameFavoriteList(int id, String name) =>
      _db.execute('UPDATE favorite_list SET name = ? WHERE id = ?', [name, id]);

  void deleteFavoriteList(int id) =>
      _db.execute('DELETE FROM favorite_list WHERE id = ?', [id]);

  List<FavoriteList> favoriteLists() => [
    for (final r in _db.select(
      'SELECT id, name FROM favorite_list ORDER BY position',
    ))
      FavoriteList(r['id'] as int, r['name'] as String),
  ];

  void setFavoriteListOrder(List<int> ids) => _transaction(() {
    _setOrder('favorite_list', 'id', ids, keyFilter: null);
  });

  /// Adds a channel at the end of the list (no effect if it is already there).
  void addFavorite(int listId, ChannelKey channel) => _db.execute(
    'INSERT OR IGNORE INTO favorite VALUES (?, ?, '
    '(SELECT coalesce(max(position) + 1, 0) FROM favorite WHERE list_id = ?))',
    [listId, channel.value, listId],
  );

  void removeFavorite(int listId, ChannelKey channel) => _db.execute(
    'DELETE FROM favorite WHERE list_id = ? AND channel_key = ?',
    [listId, channel.value],
  );

  /// Channels of a list, in its order.
  List<ChannelKey> favorites(int listId) => [
    for (final r in _db.select(
      'SELECT channel_key FROM favorite WHERE list_id = ? ORDER BY position',
      [listId],
    ))
      ChannelKey(r.columnAt(0) as String),
  ];

  /// Lists that contain the channel (for the "favourite" icon).
  List<int> listsContaining(ChannelKey channel) => [
    for (final r in _db.select(
      'SELECT f.list_id FROM favorite f JOIN favorite_list l '
      'ON l.id = f.list_id WHERE f.channel_key = ? ORDER BY l.position',
      [channel.value],
    ))
      r.columnAt(0) as int,
  ];

  /// New order of the list: channels not mentioned stay at the end.
  void setFavoriteOrder(int listId, List<ChannelKey> order) => _transaction(() {
    _setOrder(
      'favorite',
      'channel_key',
      [for (final k in order) k.value],
      keyFilter: ('list_id', listId),
    );
  });

  /// The list becomes exactly [channels], in this order.
  void setFavorites(int listId, List<ChannelKey> channels) => _transaction(() {
    _db.execute('DELETE FROM favorite WHERE list_id = ?', [listId]);
    for (final k in channels) {
      addFavorite(listId, k);
    }
  });

  // ---------------------------------------------------------- custom order

  /// Saves the custom order of the channels of group [groupPathKey]
  /// (`GroupNode.pathKey`). Empty list = back to the playlist order.
  void setCustomOrder(String groupPathKey, List<ChannelKey> order) =>
      setCustomOrders({groupPathKey: order});

  /// Like [setCustomOrder], for several groups together.
  void setCustomOrders(Map<String, List<ChannelKey>> orders) => _transaction(
    () {
      _settleOrders();
      for (final MapEntry(key: groupPathKey, value: order) in orders.entries) {
        _db.execute('DELETE FROM custom_order WHERE group_key = ?', [
          groupPathKey,
        ]);
        final seen = <ChannelKey>{};
        var pos = 0;
        for (final k in order) {
          if (!seen.add(k)) continue;
          _db.execute('INSERT INTO custom_order VALUES (?, ?, ?)', [
            groupPathKey,
            k.value,
            pos++,
          ]);
        }
      }
    },
  );

  /// The orders saved when the playlists were one and now are several, or the
  /// other way round, go under the key in use now: [LibraryBuilder] finds them
  /// under the old one too, so putting back the playlist's order would do
  /// nothing.
  void _settleOrders() {
    final all = sources();
    final on = [
      for (final s in all)
        if (s.enabled) s.id,
    ];
    final keys = {
      for (final r in _db.select('SELECT DISTINCT group_key FROM custom_order'))
        r['group_key'] as String,
    };
    void move(String from, Iterable<String> to) {
      for (final key in to) {
        if (keys.contains(key)) continue;
        _db.execute(
          'INSERT INTO custom_order SELECT ?, channel_key, position '
          'FROM custom_order WHERE group_key = ?',
          [key, from],
        );
      }
      _db.execute('DELETE FROM custom_order WHERE group_key = ?', [from]);
    }

    for (final key in keys) {
      final inUnit = key.startsWith(GroupNode.unitKeyPrefix);
      if (on.length > 1 && !inUnit) {
        move(key, [for (final s in all) GroupNode.inUnit(s.id, key)]);
      } else if (on.length == 1 && inUnit) {
        final own = GroupNode.ownPath(key);
        if (key == GroupNode.inUnit(on.single, own)) move(key, [own]);
      }
    }
  }

  /// Closes the database.
  /// Consistent "hot" backup of the library in [destination] (a single file,
  /// without `-wal`/`-shm`; it must not exist).
  void backup(String destination) => backupDatabase(_db, destination);

  void close() => _db.close();

  // ---------------------------------------------------------------- internals

  static VariantKey _vk(Row r) => VariantKey(
    r['source_id'] as String,
    r['title'] as String,
    r['ordinal'] as int,
  );

  static List<Object> _vkArgs(VariantKey v) => [v.sourceId, v.title, v.ordinal];

  Set<VariantKey> _variantSet(String table) => {
    for (final r in _db.select('SELECT * FROM $table')) _vk(r),
  };

  void _flag(String table, VariantKey v, bool on) => _db.execute(
    on
        ? 'INSERT OR IGNORE INTO $table VALUES (?, ?, ?)'
        : 'DELETE FROM $table '
              'WHERE source_id = ? AND title = ? AND ordinal = ?',
    _vkArgs(v),
  );

  /// A confirmation with a single member is of no use any more.
  void _dropSingletonLinks() => _db.execute(
    'DELETE FROM link_member WHERE link_id IN '
    '(SELECT link_id FROM link_member GROUP BY link_id HAVING count(*) < 2)',
  );

  /// Rewrites `position`: first [keys] in the given order, then the others in
  /// their current order.
  void _setOrder(
    String table,
    String keyColumn,
    List<Object> keys, {
    required (String, Object)? keyFilter,
  }) {
    final where = keyFilter == null ? '' : 'WHERE ${keyFilter.$1} = ?';
    final args = keyFilter == null ? <Object>[] : [keyFilter.$2];
    final current = [
      for (final r in _db.select(
        'SELECT $keyColumn FROM $table $where ORDER BY position',
        args,
      ))
        r.columnAt(0) as Object,
    ];
    final wanted = <Object>{
      for (final k in keys)
        if (current.contains(k)) k,
    };
    final order = [...wanted, ...current.where((k) => !wanted.contains(k))];
    final and = keyFilter == null ? '' : 'AND ${keyFilter.$1} = ?';
    for (var i = 0; i < order.length; i++) {
      _db.execute('UPDATE $table SET position = ? WHERE $keyColumn = ? $and', [
        i,
        order[i],
        ...args,
      ]);
    }
  }

  T _transaction<T>(T Function() body) {
    // Already inside a transaction: this becomes part of it.
    if (!_db.autocommit) return body();
    _db.execute('BEGIN IMMEDIATE');
    try {
      final out = body();
      _db.execute('COMMIT');
      return out;
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }
}

extension on Uri {
  /// Scheme, host and port, for strange addresses too.
  String get place => '$scheme://$host:$port';
}
