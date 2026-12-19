// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';
import 'package:storage_core/storage_core.dart';

import 'filter.dart';
import 'model.dart';
import 'normalize.dart';
import 'rules.dart';
import 'source.dart';

/// Una lista di preferiti.
final class FavoriteList {
  const FavoriteList(this.id, this.name);

  final int id;
  final String name;

  @override
  String toString() => 'FavoriteList($id, $name)';
}

/// Archivio SQLite della libreria: sorgenti, regole dell'utente, preferiti
/// e ordini personalizzati. Non contiene i canali: quelli si ricostruiscono
/// a ogni avvio dalle playlist con `LibraryBuilder`.
///
/// Tutto è legato a chiavi stabili (`ChannelKey`, `VariantKey`), quindi
/// preferiti e regole sopravvivono agli aggiornamenti delle playlist; se un
/// canale sparisce le sue righe restano e tornano a valere quando ricompare.
///
/// Le credenziali **non** vanno qui (vedi TODO "Credenziali delle playlist"):
/// `PlaylistSource.location` deve essere un percorso o un URL senza segreti.
final class LibraryStore {
  LibraryStore._(this._db) {
    _db.execute('PRAGMA foreign_keys = ON');
    _migrate();
  }

  /// Apre (o crea) l'archivio su file.
  ///
  /// Il journal (WAL o classico) si sceglie in base al filesystem: vedi
  /// `openDatabase` di `storage_core` (volumi, bind mount, condivisioni).
  factory LibraryStore.open(
    String path, {
    DatabaseOptions options = const DatabaseOptions(),
  }) => LibraryStore._(openDatabase(path, options: options));

  /// Apre l'archivio nella cartella degli archivi di [dir]
  /// (`PALINSESTRA_DB_DIR`, predefinito `<dati>/db`), come [fileName].
  factory LibraryStore.openIn(DataDir dir, {DatabaseOptions? options}) =>
      LibraryStore.open(
        dir.databasePath(fileName),
        options: options ?? DatabaseOptions.fromEnvironment(),
      );

  /// Nome del file dell'archivio nella cartella dei dati.
  static const fileName = 'library.db';

  /// Archivio in memoria (test, anteprime).
  factory LibraryStore.inMemory() => LibraryStore._(sqlite3.openInMemory());

  static const schemaVersion = 4;

  final Database _db;

  void _migrate() {
    final version = _db.select('PRAGMA user_version').first.columnAt(0) as int;
    if (version > schemaVersion) {
      throw StateError(
        'Archivio libreria di una versione più recente ($version)',
      );
    }
    if (version == schemaVersion) return;
    _transaction(() {
      if (version < 1) _createV1();
      if (version < 2) _migrateToV2();
      if (version < 3) _migrateToV3();
      if (version < 4) _migrateToV4();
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

  /// v2: User-Agent per sorgente e stato dell'ultimo caricamento.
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

  /// v3: importazione parziale (filtri per sorgente) e doppioni "tenuti".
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

  /// v4: unione di sorgenti scelta dall'utente (di default sono separate).
  void _migrateToV4() {
    _db.execute('''
        CREATE TABLE source_merge(
          source_id TEXT PRIMARY KEY,
          merge_id INTEGER NOT NULL
        );
        ''');
  }

  // ---------------------------------------------------------------- sorgenti

  /// Aggiunge o aggiorna una sorgente; una nuova va in fondo all'elenco.
  void saveSource(PlaylistSource s) {
    final exists = _db.select('SELECT 1 FROM source WHERE id = ?', [s.id]);
    if (exists.isEmpty) {
      _db.execute(
        'INSERT INTO source VALUES (?, '
        '(SELECT coalesce(max(position) + 1, 0) FROM source), '
        '?, ?, ?, ?, ?, ?, ?)',
        [
          s.id,
          s.name,
          s.kind.name,
          s.location,
          s.enabled ? 1 : 0,
          s.priority,
          s.refreshInterval?.inSeconds,
          s.userAgent,
        ],
      );
    } else {
      _db.execute(
        'UPDATE source SET name = ?, kind = ?, location = ?, enabled = ?, '
        'priority = ?, refresh_s = ?, user_agent = ? WHERE id = ?',
        [
          s.name,
          s.kind.name,
          s.location,
          s.enabled ? 1 : 0,
          s.priority,
          s.refreshInterval?.inSeconds,
          s.userAgent,
          s.id,
        ],
      );
    }
  }

  /// Sorgenti nell'ordine dell'elenco (che a parità di priorità decide
  /// l'ordine dei canali).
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
      ),
  ];

  /// Stato dell'ultimo caricamento di una sorgente (`null` se mai caricata).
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
    );
  }

  /// Salva lo stato dell'ultimo caricamento (lo sostituisce per intero).
  void saveSourceStatus(String id, SourceStatus st) {
    int? t(DateTime? d) => d?.millisecondsSinceEpoch;
    _db.execute(
      'INSERT OR REPLACE INTO source_status VALUES '
      '(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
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
      ],
    );
  }

  /// Nuovo ordine dell'elenco: gli id non citati restano in fondo.
  void setSourceOrder(List<String> ids) => _transaction(() {
    _setOrder('source', 'id', ids, keyFilter: null);
  });

  /// Elimina una sorgente e le regole legate alle sue varianti. Preferiti e
  /// ordini personalizzati restano: sono per canale, non per sorgente.
  void removeSource(String id) => _transaction(() {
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
      'source_merge',
    ]) {
      _db.execute('DELETE FROM $t WHERE source_id = ?', [id]);
    }
    _dropSingletonLinks();
  });

  // ------------------------------------------------------------------ regole

  /// Ricostruisce le [LibraryRules] salvate.
  LibraryRules loadRules({NameNormalizer normalizer = const NameNormalizer()}) {
    final links = <int, Set<VariantKey>>{};
    for (final r in _db.select('SELECT * FROM link_member ORDER BY link_id')) {
      links.putIfAbsent(r['link_id'] as int, () => {}).add(_vk(r));
    }
    final orders = <String, List<ChannelKey>>{};
    for (final r in _db.select(
      'SELECT * FROM custom_order ORDER BY group_key, position',
    )) {
      orders
          .putIfAbsent(r['group_key'] as String, () => [])
          .add(ChannelKey(r['channel_key'] as String));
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
      customOrders: orders,
      sourceFilters: _loadFilters(),
      mergedSources: mergedSources,
    );
  }

  // ---------------------------------------------------- unione di sorgenti

  /// Insiemi di sorgenti unite dall'utente (solo quelli con almeno due).
  List<Set<String>> get mergedSources {
    final sets = <int, Set<String>>{};
    for (final r in _db.select(
      'SELECT * FROM source_merge ORDER BY merge_id, source_id',
    )) {
      sets
          .putIfAbsent(r['merge_id'] as int, () => {})
          .add(r['source_id'] as String);
    }
    return [
      for (final s in sets.values)
        if (s.length > 1) s,
    ];
  }

  /// Unisce le sorgenti [ids] (e quelle già unite a una di esse).
  void mergeSources(Set<String> ids) {
    if (ids.length < 2) return;
    _transaction(() {
      final existing = <int>{};
      for (final id in ids) {
        final r = _db.select(
          'SELECT merge_id FROM source_merge WHERE source_id = ?',
          [id],
        );
        if (r.isNotEmpty) existing.add(r.first.columnAt(0) as int);
      }
      final target = existing.isEmpty
          ? (_db
                    .select(
                      'SELECT coalesce(max(merge_id) + 1, 0) FROM source_merge',
                    )
                    .first
                    .columnAt(0)
                as int)
          : (existing.toList()..sort()).first;
      for (final m in existing) {
        _db.execute('UPDATE source_merge SET merge_id = ? WHERE merge_id = ?', [
          target,
          m,
        ]);
      }
      for (final id in ids) {
        _db.execute('INSERT OR REPLACE INTO source_merge VALUES (?, ?)', [
          id,
          target,
        ]);
      }
    });
  }

  /// Separa di nuovo una sorgente dalle altre.
  void separateSource(String id) =>
      _db.execute('DELETE FROM source_merge WHERE source_id = ?', [id]);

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

  // ---------------------------------------------- importazione parziale

  /// Filtro d'importazione della sorgente [sourceId] (vuoto se mai scelto).
  SourceFilter sourceFilter(String sourceId) =>
      _loadFilters()[sourceId] ?? SourceFilter.none;

  /// Sostituisce il filtro della sorgente [sourceId] (voci nascoste incluse).
  void setSourceFilter(String sourceId, SourceFilter filter) => _transaction(
    () {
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
    },
  );

  /// Nasconde (o rimostra) singole voci, di qualunque sorgente: è l'azione
  /// "nascondi" della pulizia doppioni. Le voci restano nella playlist.
  void setHidden(Iterable<VariantKey> variants, bool hidden) =>
      _transaction(() {
        for (final v in variants) {
          _db.execute(
            hidden
                ? 'INSERT OR IGNORE INTO hidden_variant VALUES (?, ?, ?)'
                : 'DELETE FROM hidden_variant '
                      'WHERE source_id = ? AND title = ? AND ordinal = ?',
            _vkArgs(v),
          );
        }
      });

  /// Doppioni che l'utente ha deciso di tenere (`DuplicateSet.id`).
  Set<String> get dismissedDuplicates => {
    for (final r in _db.select('SELECT id FROM dismissed_duplicate'))
      r.columnAt(0) as String,
  };

  /// "Tieni separati" (o annulla).
  void setDuplicateDismissed(String id, bool dismissed) => _db.execute(
    dismissed
        ? 'INSERT OR IGNORE INTO dismissed_duplicate VALUES (?)'
        : 'DELETE FROM dismissed_duplicate WHERE id = ?',
    [id],
  );

  /// Separatori dei gruppi gerarchici (predefiniti se mai impostati).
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

  /// Imposta (o toglie, con `null`) la variante preferita di un canale.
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

  /// "Separa" manuale di una variante (o annullamento).
  void setSplit(VariantKey v, bool split) => _flag('split_variant', v, split);

  /// Esclude (o riammette) una variante come destinazione del failover.
  void setExcludedFromFailover(VariantKey v, bool excluded) =>
      _flag('excluded_variant', v, excluded);

  /// Conferma che [variants] sono lo stesso canale. Se qualcuna fa già parte
  /// di una conferma precedente, i gruppi vengono fusi.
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

  /// Toglie una variante dalla sua conferma di "stesso canale".
  void unlinkVariant(VariantKey v) => _transaction(() {
    _db.execute(
      'DELETE FROM link_member '
      'WHERE source_id = ? AND title = ? AND ordinal = ?',
      _vkArgs(v),
    );
    _dropSingletonLinks();
  });

  // --------------------------------------------------------------- preferiti

  /// Crea una lista di preferiti in fondo all'elenco; restituisce l'id.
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

  /// Aggiunge un canale in fondo alla lista (nessun effetto se c'è già).
  void addFavorite(int listId, ChannelKey channel) => _db.execute(
    'INSERT OR IGNORE INTO favorite VALUES (?, ?, '
    '(SELECT coalesce(max(position) + 1, 0) FROM favorite WHERE list_id = ?))',
    [listId, channel.value, listId],
  );

  void removeFavorite(int listId, ChannelKey channel) => _db.execute(
    'DELETE FROM favorite WHERE list_id = ? AND channel_key = ?',
    [listId, channel.value],
  );

  /// Canali di una lista, nel suo ordine.
  List<ChannelKey> favorites(int listId) => [
    for (final r in _db.select(
      'SELECT channel_key FROM favorite WHERE list_id = ? ORDER BY position',
      [listId],
    ))
      ChannelKey(r.columnAt(0) as String),
  ];

  /// Liste che contengono il canale (per l'icona "preferito").
  List<int> listsContaining(ChannelKey channel) => [
    for (final r in _db.select(
      'SELECT f.list_id FROM favorite f JOIN favorite_list l '
      'ON l.id = f.list_id WHERE f.channel_key = ? ORDER BY l.position',
      [channel.value],
    ))
      r.columnAt(0) as int,
  ];

  /// Nuovo ordine della lista: i canali non citati restano in fondo.
  void setFavoriteOrder(int listId, List<ChannelKey> order) => _transaction(() {
    _setOrder(
      'favorite',
      'channel_key',
      [for (final k in order) k.value],
      keyFilter: ('list_id', listId),
    );
  });

  // ------------------------------------------------- ordine personalizzato

  /// Salva l'ordine personalizzato dei canali del gruppo [groupPathKey]
  /// (`GroupNode.pathKey`). Lista vuota = torna all'ordine della playlist.
  void setCustomOrder(String groupPathKey, List<ChannelKey> order) =>
      _transaction(() {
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
      });

  /// Chiude l'archivio.
  /// Backup coerente "a caldo" della libreria in [destination] (un solo
  /// file, senza `-wal`/`-shm`; non deve esistere).
  void backup(String destination) => backupDatabase(_db, destination);

  void close() => _db.close();

  // ------------------------------------------------------------------ interni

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

  /// Una conferma con un solo membro non serve più a nulla.
  void _dropSingletonLinks() => _db.execute(
    'DELETE FROM link_member WHERE link_id IN '
    '(SELECT link_id FROM link_member GROUP BY link_id HAVING count(*) < 2)',
  );

  /// Riscrive `position`: prima [keys] nell'ordine dato, poi gli altri nel
  /// loro ordine attuale.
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

  void _transaction(void Function() body) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      body();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }
}
