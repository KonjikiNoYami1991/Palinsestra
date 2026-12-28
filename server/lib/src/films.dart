// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart' show M3uDocument;
import 'package:stream_core/stream_core.dart';

import 'json_file.dart';
import 'users.dart';

/// Film e serie degli accessi Xtream Codes del server, riuniti in un catalogo
/// solo.
///
/// Verso l'esterno ogni titolo ha un numero unico: quello della sua sorgente
/// per [_slots], più il posto della sorgente. Il posto resta lo stesso tra un
/// riavvio e l'altro, perché chi guarda ricorda i titoli con quel numero.
final class Films {
  Films(this._backend, this._file, this._log);

  final Backend _backend;

  /// Sorgente → posto.
  final File _file;
  final void Function(String message) _log;

  static const _slots = 1000;
  static const _pageSize = 5000;

  /// Chi vuole nascondere una categoria la trova tra i gruppi con questi nomi.
  static const groupOf = {MediaKind.movie: 'Film', MediaKind.series: 'Serie'};

  late final Map<String, int> _slotOf = {
    if (readJsonFile(_file, _log) case final Map<String, Object?> m)
      for (final MapEntry(:key, :value) in m.entries)
        if (value case final int slot when slot >= 0 && slot < _slots)
          key: slot,
  };

  List<PlaylistSource> _sources = const [];
  Timer? _timer;
  bool _closed = false;
  Future<void>? _running;

  bool get any => _sources.isNotEmpty;

  void start() {
    _timer = Timer.periodic(
      const Duration(minutes: 30),
      (_) => unawaited(check()),
    );
  }

  void close() {
    _closed = true;
    _timer?.cancel();
  }

  /// Rilegge le sorgenti e scarica i cataloghi mancanti o vecchi.
  Future<void> check({String? force}) async {
    await _readSources();
    await _running;
    await (_running = _update(force).whenComplete(() => _running = null));
  }

  Future<void> _readSources() async {
    final all = await _backend.run(_enabled);
    final used = {..._slotOf.values};
    var changed = false;
    for (final s in all) {
      if (_slotOf.containsKey(s.id)) continue;
      var slot = 0;
      while (used.contains(slot)) {
        slot++;
      }
      if (slot >= _slots) break;
      used.add(slot);
      _slotOf[s.id] = slot;
      changed = true;
    }
    if (changed) writeJsonFile(_file, _slotOf);
    _sources = [
      for (final s in all)
        if (_slotOf.containsKey(s.id)) s,
    ];
  }

  Future<void> _update(String? force) async {
    for (final s in _sources) {
      if (_closed) return;
      try {
        final at = await _backend.run(_loadedAt(s.id));
        final every = s.refreshInterval ?? const Duration(hours: 12);
        if (s.id != force &&
            at != null &&
            DateTime.now().difference(at) < every) {
          continue;
        }
        await _backend.run(_refresh(s));
        _log('Film e serie aggiornati: ${s.name}');
      } on XtreamException catch (e) {
        _log('Film e serie di ${s.name}: ${e.message}');
      } on Object catch (e) {
        if (!_closed) {
          _log('Film e serie di ${s.name}: errore ${e.runtimeType}');
        }
      }
    }
  }

  // Le funzioni per l'altro isolate non devono portarsi dietro il server.
  static FutureOr<List<PlaylistSource>> _enabled(AppServices s) => [
    for (final p in s.library.sources())
      if (p.enabled &&
          p.kind == SourceKind.url &&
          XtreamLogin.isSource(p.location))
        p,
  ];
  static FutureOr<DateTime?> Function(AppServices) _loadedAt(String id) =>
      (s) => s.media.catalog.loadedAt(id);
  static FutureOr<void> Function(AppServices) _refresh(PlaylistSource p) =>
      (s) => s.media.refresh(p);
  static FutureOr<List<MediaCategory>> Function(AppServices) _categories(
    String id,
    MediaKind kind,
  ) =>
      (s) => s.media.catalog.categories(id, kind);
  static FutureOr<int> Function(AppServices) _count(CatalogQuery q) =>
      (s) => s.media.catalog.count(q);
  static FutureOr<List<MediaTitle>> Function(AppServices) _titles(
    CatalogQuery q,
    int offset,
    int limit,
  ) =>
      (s) => s.media.catalog.titles(q, offset: offset, limit: limit);
  static FutureOr<MediaTitle?> Function(AppServices) _title(
    String id,
    MediaKind kind,
    int title,
  ) =>
      (s) => s.media.catalog.title(id, kind, title);
  static FutureOr<MediaDetails> Function(AppServices) _details(
    PlaylistSource p,
    MediaKind kind,
    int id,
  ) =>
      (s) => s.media.details(p, kind, id);
  static FutureOr<String> Function(AppServices) _url(
    PlaylistSource p,
    MediaKind kind,
    int id,
    String format,
  ) =>
      (s) => s.media.streamUrl(p, kind, id, format);

  int _outer(String sourceId, int id) => id * _slots + _slotOf[sourceId]!;

  (PlaylistSource, int)? _inner(int id) {
    final slot = id % _slots;
    for (final s in _sources) {
      if (_slotOf[s.id] == slot) return (s, id ~/ _slots);
    }
    return null;
  }

  /// Le categorie hanno quasi sempre un numero: allora resta un numero, che
  /// molti player pretendono.
  String _outerCategory(String sourceId, String id) =>
      switch (int.tryParse(id)) {
        final n? when n >= 0 && '$n' == id => '${_outer(sourceId, n)}',
        _ => '${_slotOf[sourceId]}_$id',
      };

  /// Nascosta con il suo nome tra i film, o perché [user] nasconde un gruppo
  /// di canali che si chiama così.
  static bool _hidden(ServerUser? user, MediaKind kind, String name) {
    final hidden = user?.hiddenGroups ?? const <String>{};
    return hidden.contains(groupOf[kind]) ||
        hidden.contains(name) ||
        hidden.contains(ServerUser.groupName([groupOf[kind]!, name]));
  }

  Future<List<({PlaylistSource source, MediaCategory category})>> _visible(
    ServerUser? user,
    MediaKind kind,
  ) async => [
    if (user?.films ?? true)
      for (final s in _sources)
        for (final c in await _backend.run(_categories(s.id, kind)))
          if (!_hidden(user, kind, c.name)) (source: s, category: c),
  ];

  /// Tutte le categorie, per scegliere quali nascondere.
  Future<List<String>> groups() async => [
    for (final kind in MediaKind.values)
      if (await _visible(null, kind) case final all when all.isNotEmpty) ...{
        groupOf[kind]!,
        for (final c in all)
          ServerUser.groupName([groupOf[kind]!, c.category.name]),
      },
  ];

  Future<List<Map<String, Object?>>> categories(
    ServerUser? user,
    MediaKind kind,
  ) async {
    final all = await _visible(user, kind);
    final several = {for (final c in all) c.source.id}.length > 1;
    return [
      for (final (:source, :category) in all)
        {
          'id': _outerCategory(source.id, category.id),
          'name': several ? '${category.name} (${source.name})' : category.name,
          'count': category.count,
        },
    ];
  }

  /// Un elenco per sorgente, uno dopo l'altro; i titoli senza una categoria
  /// conosciuta li vede solo chi non nasconde nulla.
  Future<List<CatalogQuery>> _queries(
    ServerUser? user,
    MediaKind kind, {
    String? category,
    String text = '',
    MediaSort sort = MediaSort.server,
  }) async {
    if (user != null && !user.films) return const [];
    final out = <CatalogQuery>[];
    final open = await _visible(user, kind);
    for (final s in _sources) {
      final mine = [
        for (final c in open)
          if (c.source.id == s.id) c.category.id,
      ];
      if (category != null) {
        final id = mine
            .where((c) => _outerCategory(s.id, c) == category)
            .firstOrNull;
        if (id != null) {
          out.add(
            CatalogQuery(
              sourceId: s.id,
              kind: kind,
              categoryId: id,
              text: text,
              sort: sort,
            ),
          );
        }
        continue;
      }
      out.add(
        CatalogQuery(
          sourceId: s.id,
          kind: kind,
          text: text,
          sort: sort,
          onlyCategories: user == null || user.hiddenGroups.isEmpty
              ? null
              : mine.toSet(),
        ),
      );
    }
    return out;
  }

  Map<String, Object?> _titleJson(MediaTitle t) => {
    'id': _outer(t.sourceId, t.id),
    'name': t.name,
    'category': t.category,
    'poster': t.poster,
    'rating': t.rating,
    'year': t.year,
    'format': t.format,
  };

  /// Una pagina di titoli, e quanti sono in tutto.
  Future<Map<String, Object?>> page(
    ServerUser? user,
    MediaKind kind, {
    String? category,
    String text = '',
    MediaSort sort = MediaSort.server,
    int offset = 0,
    int limit = 60,
  }) async {
    var total = 0;
    final titles = <Object?>[];
    for (final q in await _queries(
      user,
      kind,
      category: category,
      text: text,
      sort: sort,
    )) {
      final count = await _backend.run(_count(q));
      final from = offset - total;
      total += count;
      final left = limit - titles.length;
      if (left <= 0 || from >= count) continue;
      final found = await _backend.run(_titles(q, from < 0 ? 0 : from, left));
      titles.addAll(found.map(_titleJson));
    }
    return {'total': total, 'titles': titles};
  }

  /// Il titolo [id], se [user] lo può vedere.
  Future<(PlaylistSource, MediaTitle)?> _find(
    ServerUser? user,
    MediaKind kind,
    int id,
  ) async {
    if (user != null && !user.films) return null;
    final at = _inner(id);
    if (at == null) return null;
    final t = await _backend.run(_title(at.$1.id, kind, at.$2));
    if (t == null) return null;
    if (user != null && user.hiddenGroups.isNotEmpty) {
      if (t.category.isEmpty || _hidden(user, kind, t.category)) return null;
    }
    return (at.$1, t);
  }

  /// La scheda di un titolo; `null` se non c'è. Lancia [XtreamException].
  Future<Map<String, Object?>?> details(
    ServerUser? user,
    MediaKind kind,
    int id,
  ) async {
    final found = await _find(user, kind, id);
    if (found == null) return null;
    final (source, title) = found;
    final d = await _backend.run(_details(source, kind, title.id));
    return {
      ..._titleJson(title),
      'poster': title.poster ?? d.poster,
      'plot': d.plot,
      'genre': d.genre,
      'cast': d.cast,
      'director': d.director,
      'released': d.released,
      'duration': d.duration?.inSeconds,
      if (kind == MediaKind.movie)
        'format': title.format.isEmpty ? d.format ?? '' : title.format,
      'seasons': [
        for (final s in d.seasons)
          {
            'number': s.number,
            'name': s.name,
            'episodes': [
              for (final e in s.episodes)
                {
                  'id': _outer(source.id, e.id),
                  'season': e.season,
                  'number': e.number,
                  'title': e.title,
                  'plot': e.plot,
                  'image': e.image,
                  'duration': e.duration?.inSeconds,
                  'format': e.format,
                },
            ],
          },
      ],
    };
  }

  /// Da inoltrare come un canale: il film [id], o l'episodio [id]. Di un
  /// episodio non si sa la serie: chi non vede le serie non lo apre, e il
  /// numero lo dà solo la scheda di una serie visibile.
  Future<ServedChannel?> channel(
    ServerUser? user,
    MediaKind kind,
    int id,
    String format,
  ) async {
    final PlaylistSource source;
    final int inner;
    var name = 'Episodio';
    if (kind == MediaKind.movie) {
      final found = await _find(user, kind, id);
      if (found == null) return null;
      source = found.$1;
      inner = found.$2.id;
      name = found.$2.name;
    } else {
      final at = _inner(id);
      if (at == null || (await _queries(user, kind)).isEmpty) return null;
      if (user?.hiddenGroups.contains(groupOf[kind]) ?? false) return null;
      (source, inner) = at;
    }
    final url = await _backend.run(_url(source, kind, inner, format));
    return fileChannel(
      '${kind.name}-$id',
      name: name,
      url: url,
      source: source,
    );
  }

  // --------------------------------------- lo stesso catalogo, come Xtream

  /// Risposta di `player_api.php` per [action]: così film e serie arrivano
  /// anche all'app e a ogni player che conosce Xtream Codes. A pezzi, perché
  /// un catalogo può avere centomila titoli.
  Stream<Object?> xtreamList(ServerUser? user, String action) async* {
    final series = action.contains('series');
    final kind = series ? MediaKind.series : MediaKind.movie;
    if (action.endsWith('_categories')) {
      for (final c in await categories(user, kind)) {
        yield {
          'category_id': c['id'],
          'category_name': c['name'],
          'parent_id': 0,
        };
      }
      return;
    }
    var num = 0;
    for (final q in await _queries(user, kind)) {
      for (var offset = 0; ; offset += _pageSize) {
        final part = await _backend.run(_titles(q, offset, _pageSize));
        for (final t in part) {
          final id = _outer(t.sourceId, t.id);
          yield {
            'num': ++num,
            'name': t.name,
            series ? 'series_id' : 'stream_id': id,
            series ? 'cover' : 'stream_icon': t.poster ?? '',
            'stream_type': series ? 'series' : 'movie',
            'category_id': t.categoryId.isEmpty
                ? ''
                : _outerCategory(t.sourceId, t.categoryId),
            'rating': '${t.rating ?? ''}',
            'year': '${t.year ?? ''}',
            series ? 'last_modified' : 'added': '${t.added}',
            if (!series) 'container_extension': t.format,
          };
        }
        if (part.length < _pageSize) break;
      }
    }
  }

  Future<Map<String, Object?>?> xtreamDetails(
    ServerUser? user,
    MediaKind kind,
    int id,
  ) async {
    final d = await details(user, kind, id);
    if (d == null) return null;
    final info = {
      'name': d['name'],
      'plot': d['plot'],
      'genre': d['genre'],
      'cast': d['cast'],
      'director': d['director'],
      'releasedate': d['released'],
      'duration_secs': d['duration'],
      kind == MediaKind.series ? 'cover' : 'movie_image': d['poster'],
    };
    if (kind == MediaKind.movie) {
      return {
        'info': info,
        'movie_data': {
          'stream_id': id,
          'name': d['name'],
          'container_extension': d['format'],
        },
      };
    }
    final seasons = (d['seasons']! as List).cast<Map<String, Object?>>();
    return {
      'info': info,
      'seasons': [
        for (final s in seasons)
          {'season_number': s['number'], 'name': s['name']},
      ],
      'episodes': {
        for (final s in seasons)
          '${s['number']}': [
            for (final e
                in (s['episodes']! as List).cast<Map<String, Object?>>())
              {
                'id': '${e['id']}',
                'episode_num': e['number'],
                'season': e['season'],
                'title': e['title'],
                'container_extension': e['format'],
                'info': {
                  'plot': e['plot'],
                  'movie_image': e['image'],
                  'duration_secs': e['duration'],
                },
              },
          ],
      },
    };
  }
}

/// Una cosa che ha una fine (film, episodio, replay) in forma di canale, per
/// [StreamHub]: si inoltra a chi l'ha chiesta, senza condividerla.
/// [headers] sono quelle del canale da cui viene, se c'è.
ServedChannel fileChannel(
  String id, {
  required String name,
  required String url,
  required PlaylistSource source,
  int seconds = 1,
  Map<String, String> headers = const {},
  ChannelVariant? from,
}) {
  String clean(String s) => s.replaceAll(RegExp(r'[\x00-\x1f]+'), ' ');
  final options = [
    for (final MapEntry(:key, :value) in headers.entries)
      '$key=${Uri.encodeComponent(value)}',
  ].join('&');
  final entry = M3uDocument.parseString(
    '#EXTM3U\n#EXTINF:$seconds,${clean(name)}\n'
    '${clean(url)}${options.isEmpty ? '' : '|$options'}\n',
  ).entries.first;
  final variant = ChannelVariant(
    source: source,
    entry: entry,
    key: VariantKey(source.id, id),
    order: 0,
    nameKey: '',
    excludedFromFailover: true,
  );
  // Stessa VPN del canale (o della playlist).
  if (from != null) {
    variant
      ..routeChannel = from.routeChannel
      ..routeGroups = from.routeGroups;
  }
  return ServedChannel(id, ChannelNode(ChannelKey(id), [variant]), const []);
}
