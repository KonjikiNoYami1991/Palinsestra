// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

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

/// Programma in onda e successivo di un canale.
typedef NowNext = ({EpgProgramme? now, EpgProgramme? next});

/// Archivio SQLite della guida. Gli orari sono salvati in secondi Unix UTC.
///
/// Ogni sorgente EPG ha un nome ([import] la sostituisce per intero in una
/// sola transazione: se la lettura fallisce resta la versione precedente).
final class EpgStore {
  EpgStore._(this._db) {
    _migrate();
  }

  /// Apre (o crea) l'archivio su file.
  factory EpgStore.open(String path) {
    final db = sqlite3.open(path);
    db.execute('PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL;');
    return EpgStore._(db);
  }

  /// Archivio in memoria (test, anteprime).
  factory EpgStore.inMemory() => EpgStore._(sqlite3.openInMemory());

  static const schemaVersion = 1;

  /// Durata presunta di un programma senza fine nota (ultimo del canale).
  static const fallbackDuration = Duration(hours: 1);

  final Database _db;

  void _migrate() {
    final version = _db.select('PRAGMA user_version').first.columnAt(0) as int;
    if (version > schemaVersion) {
      throw StateError('Archivio EPG di una versione più recente ($version)');
    }
    if (version == 0) {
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
        PRAGMA user_version = $schemaVersion;
      ''');
    }
  }

  /// Sostituisce i dati della sorgente [source] con quelli di [items].
  Future<EpgImportStats> import(String source, Stream<XmltvItem> items) async {
    var channels = 0, programmes = 0, duplicates = 0;
    _db.execute('BEGIN IMMEDIATE');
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
              item.channelId,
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
    }
  }

  /// Nomi delle sorgenti presenti.
  List<String> sources() => [
    for (final r in _db.select(
      'SELECT DISTINCT source FROM channel UNION '
      'SELECT DISTINCT source FROM programme ORDER BY 1',
    ))
      r.columnAt(0) as String,
  ];

  /// Elimina una sorgente.
  void removeSource(String source) {
    _db.execute('DELETE FROM programme WHERE source = ?', [source]);
    _db.execute('DELETE FROM channel WHERE source = ?', [source]);
  }

  /// Canali, nell'ordine del file di origine.
  List<EpgChannel> channels({String? source}) => [
    for (final r in _db.select(
      'SELECT data FROM channel ${source == null ? '' : 'WHERE source = ?'} '
      'ORDER BY ord',
      [?source],
    ))
      _channelFromJson(r['data'] as String),
  ];

  /// Programmi di [channelId] che si sovrappongono a [[from], [to]).
  ///
  /// [shift] è il `tvg-shift` del canale: gli orari restituiti sono già
  /// spostati, e [from]/[to] vanno espressi nell'orario spostato.
  List<EpgProgramme> programmes(
    String channelId, {
    required DateTime from,
    required DateTime to,
    Duration shift = Duration.zero,
    String? source,
  }) {
    final rows = _db.select(
      'SELECT start, stop, data FROM programme '
      'WHERE channel_id = ? AND start < ? AND IFNULL(stop, start + ?) > ? '
      '${source == null ? '' : 'AND source = ?'} ORDER BY start',
      [
        channelId,
        _secs(to.subtract(shift)),
        fallbackDuration.inSeconds,
        _secs(from.subtract(shift)),
        ?source,
      ],
    );
    return [for (final r in rows) _programmeFromRow(channelId, r, shift)];
  }

  /// Programma in onda all'istante [at] e il successivo.
  NowNext nowNext(
    String channelId,
    DateTime at, {
    Duration shift = Duration.zero,
    String? source,
  }) {
    final t = _secs(at.subtract(shift));
    final bySource = source == null ? '' : 'AND source = ?';
    final now = _db.select(
      'SELECT start, stop, data FROM programme WHERE channel_id = ? '
      'AND start <= ? AND IFNULL(stop, start + ?) > ? $bySource '
      'ORDER BY start DESC LIMIT 1',
      [channelId, t, fallbackDuration.inSeconds, t, ?source],
    );
    final next = _db.select(
      'SELECT start, stop, data FROM programme WHERE channel_id = ? '
      'AND start > ? $bySource ORDER BY start LIMIT 1',
      [channelId, t, ?source],
    );
    return (
      now: now.isEmpty ? null : _programmeFromRow(channelId, now.first, shift),
      next: next.isEmpty
          ? null
          : _programmeFromRow(channelId, next.first, shift),
    );
  }

  /// Elimina i programmi finiti prima di [time] (giorni da conservare).
  /// Restituisce quanti ne ha eliminati.
  int pruneBefore(DateTime time) {
    _db.execute('DELETE FROM programme WHERE IFNULL(stop, start + ?) <= ?', [
      fallbackDuration.inSeconds,
      _secs(time),
    ]);
    return _db.updatedRows;
  }

  void close() => _db.close();

  // --- Serializzazione -----------------------------------------------------

  static int _secs(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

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
