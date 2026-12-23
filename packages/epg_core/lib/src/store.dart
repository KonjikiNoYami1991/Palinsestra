// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';
import 'package:storage_core/storage_core.dart';

import 'model.dart';

/// Risultato di un'importazione.
final class EpgImportStats {
  const EpgImportStats({
    required this.channels,
    required this.programmes,
    required this.duplicates,
    required this.inferredStops,
  });

  final int channels;
  final int programmes;

  /// Programmi ignorati perché già presenti (stesso canale e inizio).
  final int duplicates;

  /// Programmi senza `stop` a cui è stata assegnata la fine ricavandola
  /// dall'inizio del programma successivo.
  final int inferredStops;

  @override
  String toString() =>
      'EpgImportStats(canali: $channels, programmi: $programmes, '
      'duplicati: $duplicates, fini ricavate: $inferredStops)';
}

/// Tipo di una sorgente EPG configurata.
enum EpgFeedKind { url, file }

/// Configurazione di una sorgente EPG da tenere aggiornata (vedi
/// `EpgScheduler`).
final class EpgFeed {
  const EpgFeed({
    required this.name,
    required this.kind,
    required this.location,
    this.refreshInterval = const Duration(hours: 12),
  });

  /// Nome della sorgente nell'archivio (chiave).
  final String name;
  final EpgFeedKind kind;

  /// Indirizzo o percorso. Per gli URL **senza** segreti: eventuali
  /// credenziali vanno come segnaposto (`{{password}}`) e si sostituiscono
  /// solo al momento del download (`EpgScheduler.resolveUrl`).
  final String location;

  /// Ogni quanto ricontrollare (`null`: solo a mano o al primo avvio). I file
  /// locali si ricontrollano a ogni giro (data e dimensione) e questo valore
  /// si ignora.
  final Duration? refreshInterval;

  @override
  bool operator ==(Object other) =>
      other is EpgFeed &&
      other.name == name &&
      other.kind == kind &&
      other.location == location &&
      other.refreshInterval == refreshInterval;

  @override
  int get hashCode => Object.hash(name, kind, location, refreshInterval);

  @override
  String toString() => 'EpgFeed($name, ${kind.name})';
}

/// Stato di una sorgente EPG nell'archivio.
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

  /// Priorità: il valore più **basso** vince quando lo stesso canale compare
  /// in più sorgenti.
  final int priority;

  /// Indirizzo da cui è stata scaricata l'ultima volta (se scaricata).
  final String? url;

  /// Validatori HTTP dell'ultima copia importata (`ETag`, `Last-Modified`),
  /// rimandati al server con `If-None-Match` / `If-Modified-Since`.
  final String? etag;
  final String? lastModified;

  /// Ultimo controllo riuscito (anche con risposta "non modificato").
  final DateTime? checkedAt;

  /// Ultima importazione completata.
  final DateTime? importedAt;

  /// Configurazione salvata con [EpgStore.saveFeed], se c'è.
  final EpgFeed? feed;

  /// Ultimo errore (senza credenziali), azzerato dal primo controllo riuscito.
  final String? error;
  final DateTime? errorAt;

  /// Dimensione e data di modifica del file importato (sorgenti da file).
  final int? fileSize;
  final DateTime? fileModified;

  @override
  String toString() => 'EpgSource($name, priorità $priority)';
}

/// Programma in onda e successivo di un canale.
typedef NowNext = ({EpgProgramme? now, EpgProgramme? next});

/// Archivio SQLite della guida. Gli orari sono salvati in secondi Unix UTC.
///
/// Ogni sorgente EPG ha un nome ([import] la sostituisce per intero in una
/// sola transazione: se la lettura fallisce resta la versione precedente) e
/// una priorità. Le query senza `source` **fondono** le sorgenti: per ogni
/// canale vincono i programmi della sorgente con priorità migliore, e quelli
/// delle altre riempiono solo i buchi (fasce orarie senza programmi).
final class EpgStore {
  EpgStore._(this._db) {
    _migrate();
  }

  /// Apre (o crea) l'archivio su file.
  ///
  /// Il journal (WAL o classico) si sceglie in base al filesystem: vedi
  /// `openDatabase` di `storage_core` (volumi, bind mount, condivisioni).
  factory EpgStore.open(
    String path, {
    DatabaseOptions options = const DatabaseOptions(),
  }) => EpgStore._(openDatabase(path, options: options));

  /// Apre l'archivio nella cartella degli archivi di [dir]
  /// (`PALINSESTRA_DB_DIR`, predefinito `<dati>/db`), come [fileName].
  factory EpgStore.openIn(DataDir dir, {DatabaseOptions? options}) =>
      EpgStore.open(
        dir.databasePath(fileName),
        options: options ?? DatabaseOptions.fromEnvironment(),
      );

  /// Nome del file dell'archivio nella cartella dei dati.
  static const fileName = 'epg.db';

  /// Archivio in memoria (test, anteprime).
  factory EpgStore.inMemory() => EpgStore._(sqlite3.openInMemory());

  static const schemaVersion = 4;

  /// Priorità delle righe orfane (sorgente senza riga in `source`).
  static const _lastPriority = 1 << 30;

  /// Durata presunta di un programma senza fine nota (ultimo del canale).
  static const fallbackDuration = Duration(hours: 1);

  final Database _db;

  /// Orologio per `checkedAt`, `importedAt` ed errori (sostituibile nei test).
  DateTime Function() clock = DateTime.now;

  void _migrate() {
    final version = _db.select('PRAGMA user_version').first.columnAt(0) as int;
    if (version > schemaVersion) {
      throw StateError('Archivio EPG di una versione più recente ($version)');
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

  /// v2: tabella delle sorgenti (priorità e validatori HTTP). Le sorgenti già
  /// presenti ricevono una priorità in ordine alfabetico.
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

  /// v3: configurazione delle sorgenti (per la pianificazione) e stato
  /// dell'ultimo errore / del file importato.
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

  /// v4: programmi cercati per `tvg-id` senza badare alle maiuscole (le
  /// playlist scrivono spesso `rai1.it` dove la guida ha `Rai1.it`).
  void _migrateToV4() {
    _db.execute('''
      UPDATE OR IGNORE programme SET channel_id = lower(channel_id);
      DELETE FROM programme WHERE channel_id <> lower(channel_id);
    ''');
  }

  /// Chiave di ricerca dei programmi: id del canale in minuscolo.
  static String _key(String channelId) => channelId.toLowerCase();

  /// Sostituisce i dati della sorgente [source] con quelli di [items].
  ///
  /// Una sorgente nuova va in fondo all'ordine di priorità. [url], [etag] e
  /// [lastModified] (di solito passati da `EpgUpdater`) vengono salvati nella
  /// stessa transazione dei dati; senza, i validatori HTTP si azzerano.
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
      _db.execute('DELETE FROM programme WHERE source = ?', [source]);
      _db.execute('DELETE FROM channel WHERE source = ?', [source]);
      await for (final item in items) {
        switch (item) {
          case EpgChannel():
            insertChannel.execute([source, item.id, _channelJson(item)]);
            channels++;
          case EpgProgramme():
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
        WHERE source = ? AND stop IS NULL''',
        [source],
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
      for (final change in changes) {
        change();
      }
    }
  }

  /// Nomi delle sorgenti, in ordine di priorità.
  List<String> sources() => [for (final s in sourceInfos()) s.name];

  /// Stato delle sorgenti, in ordine di priorità.
  List<EpgSource> sourceInfos() => [
    for (final r in _db.select(
      'SELECT * FROM source ORDER BY priority, name COLLATE NOCASE, name',
    ))
      _sourceFromRow(r),
  ];

  /// Stato della sorgente [name], o `null` se non c'è.
  EpgSource? sourceInfo(String name) {
    final r = _db.select('SELECT * FROM source WHERE name = ?', [name]);
    return r.isEmpty ? null : _sourceFromRow(r.first);
  }

  /// Riordina le priorità: le sorgenti di [order] vengono per prime, in
  /// quell'ordine; le altre le seguono mantenendo l'ordine attuale. I nomi
  /// sconosciuti si ignorano.
  void setPriorities(List<String> order) =>
      _change(() => _setPriorities(order));

  void _setPriorities(List<String> order) {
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

  /// Registra un controllo riuscito senza dati nuovi (HTTP 304). I validatori
  /// cambiano solo se il server ne ha mandati di nuovi.
  void markChecked(String name, {String? etag, String? lastModified}) {
    _db.execute(
      'UPDATE source SET checked_at = ?, etag = IFNULL(?, etag), '
      'last_modified = IFNULL(?, last_modified), error = NULL, '
      'error_at = NULL WHERE name = ?',
      [_secs(clock()), etag, lastModified, name],
    );
  }

  /// Salva la configurazione di una sorgente da pianificare. Una sorgente
  /// nuova va in fondo all'ordine di priorità (i dati arrivano dopo).
  void saveFeed(EpgFeed feed) => _change(() => _saveFeed(feed));

  void _saveFeed(EpgFeed feed) {
    _db.execute(
      '''
      INSERT INTO source(name, priority, kind, location, refresh_secs)
      VALUES (?1, (SELECT IFNULL(MAX(priority) + 1, 0) FROM source), ?2, ?3, ?4)
      ON CONFLICT(name) DO UPDATE SET kind = ?2, location = ?3,
        refresh_secs = ?4''',
      [
        feed.name,
        feed.kind.name,
        feed.location,
        feed.refreshInterval?.inSeconds,
      ],
    );
  }

  /// Sorgenti configurate ([saveFeed]), in ordine di priorità.
  List<EpgFeed> feeds() => [
    for (final s in sourceInfos())
      if (s.feed case final f?) f,
  ];

  /// Registra un errore di aggiornamento (il messaggio non deve contenere
  /// credenziali). I dati già importati restano.
  void markFailed(String name, String message) {
    _db.execute('UPDATE source SET error = ?, error_at = ? WHERE name = ?', [
      message,
      _secs(clock()),
      name,
    ]);
  }

  /// Elimina una sorgente.
  void removeSource(String source) => _change(() => _removeSource(source));

  void _removeSource(String source) => _transaction(() {
    _db.execute('DELETE FROM programme WHERE source = ?', [source]);
    _db.execute('DELETE FROM channel WHERE source = ?', [source]);
    _db.execute('DELETE FROM source WHERE name = ?', [source]);
  });

  /// Modifiche arrivate mentre [import] ha una transazione aperta (`null` =
  /// nessuna importazione in corso).
  List<void Function()>? _duringImport;

  /// Esegue subito [body], che dev'essere ripetibile. Durante un'importazione
  /// si ripete anche alla fine: così vale sia se l'importazione si annulla,
  /// sia se nel frattempo ha riscritto la stessa sorgente.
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

  /// Canali, nell'ordine del file di origine.
  ///
  /// Senza [source], un canale presente in più sorgenti compare una volta sola
  /// (con i dati della sorgente con priorità migliore); l'ordine è quello
  /// delle sorgenti per priorità, poi quello del file.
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

  /// Programmi di [channelId] che si sovrappongono a [[from], [to]).
  ///
  /// [shift] è il `tvg-shift` del canale: gli orari restituiti sono già
  /// spostati, e [from]/[to] vanno espressi nell'orario spostato.
  /// Senza [source] le sorgenti vengono fuse per priorità (vedi [EpgStore]).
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

  /// Programmi con [text] nel titolo (o, con [everywhere], anche in
  /// sottotitolo e trama) che si sovrappongono a [[from], [to]), dal più
  /// vicino.
  ///
  /// SQLite confronta senza maiuscole solo le lettere ASCII: qui si cercano i
  /// candidati ignorando le lettere che possono avere accenti, poi [test]
  /// decide davvero. Vale la solita fusione tra le sorgenti: un programma
  /// coperto da una guida migliore non si trova.
  List<EpgProgramme> search(
    String text, {
    required DateTime from,
    required DateTime to,
    required bool Function(EpgProgramme p) test,
    bool everywhere = false,
    int limit = 500,
  }) {
    final loose = text.trim().toLowerCase().replaceAll(
      RegExp('[^bdfghjklmpqrtvwxz0-9]+'),
      '%',
    );
    final channels = _db.select(
      'SELECT DISTINCT channel_id FROM programme '
      'WHERE start < ? AND IFNULL(stop, start + ?) > ? '
      "AND ${everywhere ? 'data' : 'title'} LIKE ?",
      [_secs(to), fallbackDuration.inSeconds, _secs(from), '%$loose%'],
    );
    final found = [
      for (final c in channels)
        for (final p in programmes(
          c['channel_id'] as String,
          from: from,
          to: to,
        ))
          if (test(p)) p,
    ]..sort((a, b) => a.start.compareTo(b.start));
    return found.length > limit ? found.sublist(0, limit) : found;
  }

  /// Programmi che si sovrappongono a [[lo], [hi]) (secondi), ordinati per
  /// priorità della sorgente e poi per inizio.
  List<Row> _rows(String channelId, int lo, int hi, {String? source}) =>
      _db.select(
        'SELECT p.source, p.start, p.stop, p.data, '
        'IFNULL(s.priority, $_lastPriority) AS prio '
        'FROM programme p LEFT JOIN source s ON s.name = p.source '
        'WHERE p.channel_id = ? AND p.start < ? '
        'AND IFNULL(p.stop, p.start + ?) > ? '
        '${source == null ? '' : 'AND p.source = ?'} '
        'ORDER BY prio, p.source, p.start',
        [_key(channelId), hi, fallbackDuration.inSeconds, lo, ?source],
      );

  static int _stopOf(Row r) =>
      (r['stop'] as int?) ?? (r['start'] as int) + fallbackDuration.inSeconds;

  /// Fusione per priorità: ogni sorgente aggiunge solo i programmi che non si
  /// sovrappongono a quelli già accettati dalle sorgenti migliori. Il
  /// risultato è ordinato per inizio.
  List<Row> _merged(String channelId, int lo, int hi) {
    var rows = _rows(channelId, lo, hi);
    if (rows.isEmpty) return const [];
    // Un programma a cavallo dei bordi può sovrapporsi a programmi migliori
    // fuori dall'intervallo (anche di una sorgente che nella finestra non
    // compare): si allarga la ricerca a tutti i candidati, così il risultato
    // non dipende dalla finestra richiesta.
    var wideLo = lo, wideHi = hi;
    for (final r in rows) {
      wideLo = min(wideLo, r['start'] as int);
      wideHi = max(wideHi, _stopOf(r));
    }
    if (wideLo < lo || wideHi > hi) rows = _rows(channelId, wideLo, wideHi);
    if (rows.every((r) => r['source'] == rows.first['source'])) {
      return [
        for (final r in rows) // una sola sorgente: già per inizio
          if ((r['start'] as int) < hi && _stopOf(r) > lo) r,
      ];
    }
    final accepted = <Row>[];
    var better = const <Row>[]; // accettati dalle sorgenti già esaminate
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

  /// Programma in onda all'istante [at] e il successivo.
  NowNext nowNext(
    String channelId,
    DateTime at, {
    Duration shift = Duration.zero,
    String? source,
  }) {
    final t = _secs(at.subtract(shift));
    if (source == null) return _mergedNowNext(channelId, t, shift);
    final now = _db.select(
      'SELECT start, stop, data FROM programme WHERE channel_id = ? '
      'AND start <= ? AND IFNULL(stop, start + ?) > ? AND source = ? '
      'ORDER BY start DESC LIMIT 1',
      [_key(channelId), t, fallbackDuration.inSeconds, t, source],
    );
    final next = _db.select(
      'SELECT start, stop, data FROM programme WHERE channel_id = ? '
      'AND start > ? AND source = ? ORDER BY start LIMIT 1',
      [_key(channelId), t, source],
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
    // Il "dopo" fuso inizia al più tardi quando inizia il "dopo" della
    // sorgente migliore: basta fondere fino al più lontano tra quelli di
    // tutte le sorgenti.
    final last =
        _db
                .select(
                  'SELECT MAX(s) FROM (SELECT MIN(start) AS s FROM programme '
                  'WHERE channel_id = ? AND start > ? GROUP BY source)',
                  [_key(channelId), t],
                )
                .first
                .columnAt(0)
            as int?;
    Row? now, next;
    for (final r in _merged(channelId, t, (last ?? t) + 1)) {
      final start = r['start'] as int;
      if (start <= t) {
        now = r; // ordinati per inizio: vince quello iniziato più tardi
      } else {
        next ??= r;
      }
    }
    return (
      now: now == null ? null : _programmeFromRow(channelId, now, shift),
      next: next == null ? null : _programmeFromRow(channelId, next, shift),
    );
  }

  /// Fin dove arriva la guida per ogni canale: id in minuscolo → fine
  /// dell'ultimo programma (tutte le sorgenti). Serve alla copertura EPG.
  Map<String, DateTime> guideEnds() => {
    for (final r in _db.select(
      'SELECT channel_id, MAX(IFNULL(stop, start + ?)) AS e '
      'FROM programme GROUP BY channel_id',
      [fallbackDuration.inSeconds],
    ))
      r['channel_id'] as String: DateTime.fromMillisecondsSinceEpoch(
        (r['e'] as int) * 1000,
        isUtc: true,
      ),
  };

  /// Elimina i programmi finiti prima di [time] (giorni da conservare).
  /// Restituisce quanti ne ha eliminati.
  int pruneBefore(DateTime time) {
    _db.execute('DELETE FROM programme WHERE IFNULL(stop, start + ?) <= ?', [
      fallbackDuration.inSeconds,
      _secs(time),
    ]);
    return _db.updatedRows;
  }

  /// Backup coerente "a caldo" della guida in [destination] (un solo
  /// file, senza `-wal`/`-shm`; non deve esistere).
  void backup(String destination) => backupDatabase(_db, destination);

  void close() => _db.close();

  // --- Serializzazione -----------------------------------------------------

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
