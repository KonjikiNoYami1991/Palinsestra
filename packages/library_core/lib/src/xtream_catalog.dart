// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:sqlite3/sqlite3.dart';
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'normalize.dart';
import 'xtream.dart';

/// Films or series of an Xtream Codes login.
enum MediaKind { movie, series }

/// A category of the catalogue, with how many titles it contains.
typedef MediaCategory = ({String id, String name, int count});

/// A film or a series in the list. It never contains credentials.
final class MediaTitle {
  const MediaTitle({
    required this.sourceId,
    required this.kind,
    required this.id,
    required this.name,
    this.categoryId = '',
    this.category = '',
    this.poster,
    this.rating,
    this.year,
    this.format = '',
    this.added = 0,
  });

  final String sourceId;
  final MediaKind kind;

  /// `stream_id` of a film, `series_id` of a series.
  final int id;
  final String name;
  final String categoryId;
  final String category;
  final String? poster;

  /// Rating from 0 to 10.
  final double? rating;
  final int? year;

  /// Extension of a film's file (`mkv`, `mp4`…).
  final String format;

  /// When it was added (Unix seconds, 0 = not stated).
  final int added;
}

/// The page of a title. Fields the server does not give stay `null`.
final class MediaDetails {
  const MediaDetails({
    this.plot,
    this.genre,
    this.cast,
    this.director,
    this.released,
    this.duration,
    this.poster,
    this.format,
    this.seasons = const [],
  });

  final String? plot;
  final String? genre;
  final String? cast;
  final String? director;
  final String? released;
  final Duration? duration;
  final String? poster;
  final String? format;
  final List<MediaSeason> seasons;
}

final class MediaSeason {
  const MediaSeason(this.number, this.name, this.episodes);

  final int number;
  final String name;
  final List<MediaEpisode> episodes;
}

final class MediaEpisode {
  const MediaEpisode({
    required this.id,
    required this.season,
    required this.number,
    required this.title,
    this.plot,
    this.image,
    this.duration,
    this.format = '',
  });

  final int id;
  final int season;
  final int number;
  final String title;
  final String? plot;
  final String? image;
  final Duration? duration;
  final String format;
}

/// Order of the titles.
enum MediaSort {
  server(('Server order', 'Ordine del server'), 't.pos'),
  added(('Recently added', 'Aggiunti di recente'), 't.added DESC, t.pos'),
  name(('Name', 'Nome'), 't.sort_name, t.pos'),
  rating(('Rating', 'Voto'), 't.rating DESC, t.pos');

  const MediaSort(this._label, this._sql);

  final (String, String) _label;
  String get label => trPair(_label);
  final String _sql;
}

/// What to look for in a source's catalogue.
final class CatalogQuery {
  const CatalogQuery({
    required this.sourceId,
    required this.kind,
    this.categoryId,
    this.text = '',
    this.hiddenCategories = const {},
    this.onlyCategories,
    this.sort = MediaSort.server,
  });

  final String sourceId;
  final MediaKind kind;

  /// `null` = all.
  final String? categoryId;

  /// Words to find in the title, in any order.
  final String text;

  /// Categories not to show (parental control).
  final Set<String> hiddenCategories;

  /// If present, only these: a title without a known category stays out.
  final Set<String>? onlyCategories;
  final MediaSort sort;
}

/// A list read from the server, ready to be saved.
typedef MediaList = ({MediaKind kind, List<int> categories, List<int> titles});

/// Catalogue of films and series on disk. It can contain tens of thousands of
/// titles: the interface reads one page at a time.
///
/// It lives among the re-creatable data: if it is lost it is downloaded again.
final class XtreamCatalog {
  XtreamCatalog._(this._db) {
    final version = _db.select('PRAGMA user_version').first.columnAt(0) as int;
    if (version != _version) {
      // Re-creatable data: no migrations, start again from empty.
      _db.execute('''
        DROP TABLE IF EXISTS title;
        DROP TABLE IF EXISTS category;
        DROP TABLE IF EXISTS loaded;
        CREATE TABLE title(
          source TEXT NOT NULL, kind INTEGER NOT NULL, id INTEGER NOT NULL,
          pos INTEGER NOT NULL, name TEXT NOT NULL, sort_name TEXT NOT NULL,
          category TEXT NOT NULL, poster TEXT, rating REAL, year INTEGER,
          added INTEGER NOT NULL, format TEXT NOT NULL,
          PRIMARY KEY(source, kind, id)
        ) WITHOUT ROWID;
        CREATE INDEX title_pos ON title(source, kind, pos);
        CREATE INDEX title_category ON title(source, kind, category, pos);
        CREATE TABLE category(
          source TEXT NOT NULL, kind INTEGER NOT NULL, id TEXT NOT NULL,
          pos INTEGER NOT NULL, name TEXT NOT NULL,
          PRIMARY KEY(source, kind, id)
        ) WITHOUT ROWID;
        CREATE TABLE loaded(source TEXT PRIMARY KEY, at INTEGER NOT NULL);
        PRAGMA user_version = $_version;
      ''');
    }
  }

  factory XtreamCatalog.open(String path) => XtreamCatalog._(
    openDatabase(
      path.endsWith(fileName)
          ? renamedFile(
              path,
              '${path.substring(0, path.length - fileName.length)}catalogo.db',
            ).path
          : path,
    ),
  );

  /// In memory only (tests).
  factory XtreamCatalog.inMemory() => XtreamCatalog._(sqlite3.openInMemory());

  static const _version = 1;
  static const fileName = 'catalog.db';
  static const _names = NameNormalizer();

  final Database _db;

  void close() => _db.close();

  /// Last successful update (`null` = never).
  DateTime? loadedAt(String sourceId) {
    final r = _db.select('SELECT at FROM loaded WHERE source = ?', [sourceId]);
    return r.isEmpty
        ? null
        : DateTime.fromMillisecondsSinceEpoch(r.first.columnAt(0) as int);
  }

  /// Replaces a source's catalogue. Throws [XtreamException], without touching
  /// the previous one, if a response is not a list.
  void replace(String sourceId, List<MediaList> lists, DateTime at) {
    final parsed = [
      for (final l in lists)
        (l.kind, xtreamList(l.categories), xtreamList(l.titles)),
    ];
    _db.execute('BEGIN IMMEDIATE');
    try {
      _delete(sourceId);
      final category = _db.prepare(
        'INSERT OR IGNORE INTO category VALUES (?, ?, ?, ?, ?)',
      );
      final title = _db.prepare(
        'INSERT OR IGNORE INTO title VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      );
      for (final (kind, categories, titles) in parsed) {
        var pos = 0;
        for (final c in categories) {
          category.execute([
            sourceId,
            kind.index,
            '${c['category_id']}',
            pos++,
            xtreamText(c['category_name']) ?? tr('No name', 'Senza nome'),
          ]);
        }
        pos = 0;
        final series = kind == MediaKind.series;
        for (final t in titles) {
          final id = xtreamInt(t[series ? 'series_id' : 'stream_id']);
          if (id == null) continue;
          final name = xtreamText(t['name']) ?? tr('Title $id', 'Titolo $id');
          title.execute([
            sourceId,
            kind.index,
            id,
            pos++,
            name,
            _names.fold(name),
            '${t['category_id'] ?? ''}',
            xtreamImage(t[series ? 'cover' : 'stream_icon']),
            xtreamRating(t['rating']),
            _year(t, name),
            xtreamInt(t[series ? 'last_modified' : 'added']) ?? 0,
            xtreamText(t['container_extension']) ?? '',
          ]);
        }
      }
      category.close();
      title.close();
      _db
        ..execute('INSERT OR REPLACE INTO loaded VALUES (?, ?)', [
          sourceId,
          at.millisecondsSinceEpoch,
        ])
        ..execute('COMMIT');
    } on Object {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  static final _yearInName = RegExp(r'[(\[ ]((?:19|20)\d\d)[)\]]?\s*$');

  static int? _year(Map<Object?, Object?> t, String name) {
    final text = '${t['year'] ?? t['releaseDate'] ?? t['release_date'] ?? ''}';
    final year = RegExp(r'^(?:19|20)\d\d').stringMatch(text);
    return int.tryParse(year ?? _yearInName.firstMatch(name)?[1] ?? '');
  }

  void _delete(String sourceId) {
    for (final table in ['title', 'category', 'loaded']) {
      _db.execute('DELETE FROM $table WHERE source = ?', [sourceId]);
    }
  }

  /// Removes the catalogue of a deleted source.
  void forget(String sourceId) => _delete(sourceId);

  /// Categories in the server's order, without the empty ones.
  List<MediaCategory> categories(String sourceId, MediaKind kind) => [
    for (final r in _db.select(
      '''SELECT c.id, c.name, n.count FROM category c
         JOIN (SELECT category, COUNT(*) AS count FROM title
               WHERE source = ?1 AND kind = ?2 GROUP BY category) n
           ON n.category = c.id
         WHERE c.source = ?1 AND c.kind = ?2 ORDER BY c.pos''',
      [sourceId, kind.index],
    ))
      (
        id: r.columnAt(0) as String,
        name: r.columnAt(1) as String,
        count: r.columnAt(2) as int,
      ),
  ];

  (String, List<Object?>) _where(CatalogQuery q) {
    final sql = StringBuffer('t.source = ? AND t.kind = ?');
    final args = <Object?>[q.sourceId, q.kind.index];
    if (q.categoryId case final c?) {
      sql.write(' AND t.category = ?');
      args.add(c);
    }
    if (q.hiddenCategories.isNotEmpty) {
      final marks = List.filled(q.hiddenCategories.length, '?').join(', ');
      sql.write(' AND t.category NOT IN ($marks)');
      args.addAll(q.hiddenCategories);
    }
    if (q.onlyCategories case final only?) {
      final marks = List.filled(only.length, '?').join(', ');
      sql.write(' AND t.category IN ($marks)');
      args.addAll(only);
    }
    for (final word in _names.fold(q.text).split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      // `instr` and not LIKE: `%` and `_` typed by the user are letters.
      sql.write(' AND instr(t.sort_name, ?) > 0');
      args.add(word);
    }
    return ('$sql', args);
  }

  int count(CatalogQuery q) {
    final (where, args) = _where(q);
    return _db
            .select('SELECT COUNT(*) FROM title t WHERE $where', args)
            .first
            .columnAt(0)
        as int;
  }

  List<MediaTitle> titles(CatalogQuery q, {int offset = 0, int limit = 60}) {
    final (where, args) = _where(q);
    return _read(q.sourceId, q.kind, where, args, q.sort, offset, limit);
  }

  /// A single title (`null` if it no longer exists).
  MediaTitle? title(String sourceId, MediaKind kind, int id) => _read(
    sourceId,
    kind,
    't.source = ? AND t.kind = ? AND t.id = ?',
    [sourceId, kind.index, id],
    MediaSort.server,
    0,
    1,
  ).firstOrNull;

  List<MediaTitle> _read(
    String sourceId,
    MediaKind kind,
    String where,
    List<Object?> args,
    MediaSort sort,
    int offset,
    int limit,
  ) {
    return [
      for (final r in _db.select(
        '''SELECT t.id, t.name, t.category, c.name AS category_name, t.poster,
                  t.rating, t.year, t.format, t.added
           FROM title t LEFT JOIN category c
             ON c.source = t.source AND c.kind = t.kind AND c.id = t.category
           WHERE $where ORDER BY ${sort._sql}
           LIMIT ? OFFSET ?''',
        [...args, limit, offset],
      ))
        MediaTitle(
          sourceId: sourceId,
          kind: kind,
          id: r['id'] as int,
          name: r['name'] as String,
          categoryId: r['category'] as String,
          category: r['category_name'] as String? ?? '',
          poster: r['poster'] as String?,
          rating: r['rating'] as double?,
          year: r['year'] as int?,
          format: r['format'] as String,
          added: r['added'] as int,
        ),
    ];
  }
}
