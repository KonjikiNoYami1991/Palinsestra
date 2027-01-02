// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart' show M3uDocument;
import 'package:stream_core/stream_core.dart';
import 'package:storage_core/language.dart';

import 'json_file.dart';
import 'users.dart';

/// Films and series of the server's Xtream Codes logins, gathered in a single
/// catalogue.
///
/// To the outside every title has a unique number: that of its source times
/// [_slots], plus the source's slot. The slot stays the same from one restart
/// to the next, because viewers remember titles by that number.
final class Films {
  Films(this._backend, this._file, this._log);

  final Backend _backend;

  /// Source → slot.
  final File _file;
  final void Function(String message) _log;

  static const _slots = 1000;
  static const _pageSize = 5000;

  /// Whoever wants to hide a category finds it among the groups with these
  /// names. In the server's language, whoever asks.
  static Map<MediaKind, String> get groupOf => withLanguage(
    systemLanguage,
    () => {
      MediaKind.movie: tr('Films', 'Film'),
      MediaKind.series: tr('Series', 'Serie'),
    },
  );

  /// Episode → its series, both as seen from outside. An episode does not say
  /// which series it is from: parental control needs to know.
  late final Map<int, int> _seriesOf = {
    if (readJsonFile(_episodes, _log) case final Map<String, Object?> m)
      for (final MapEntry(:key, :value) in m.entries)
        if ((int.tryParse(key), value) case (final int e, final int s)) e: s,
  };
  File get _episodes => File('${_file.parent.path}/episodes.json');

  void _remember(int series, Iterable<int> episodes) {
    var changed = false;
    for (final e in episodes) {
      if (_seriesOf[e] == series) continue;
      _seriesOf.remove(e);
      _seriesOf[e] = series;
      changed = true;
    }
    if (!changed) return;
    while (_seriesOf.length > 50000) {
      _seriesOf.remove(_seriesOf.keys.first);
    }
    writeJsonFile(_episodes, {
      for (final MapEntry(:key, :value) in _seriesOf.entries) '$key': value,
    });
  }

  static bool _blocks(ParentalRules rules, PlaylistSource s, String category) =>
      rules.sources.contains(s.id) || rules.isAdult(category);

  /// Does parental control block film [id], series [id] or, with [episode],
  /// episode [id]? If it cannot be told, yes.
  Future<bool> locks(
    ParentalRules rules,
    MediaKind kind,
    int id, {
    bool episode = false,
  }) async {
    final at = _inner(id);
    if (at == null) return false;
    final source = at.$1;
    if (rules.sources.contains(source.id)) return true;
    final blocked = [
      for (final c in await _backend.run(_categories(source.id, kind)))
        if (rules.isAdult(c.name)) c,
    ];
    if (blocked.isEmpty) return false;
    final title = episode ? _inner(_seriesOf[id] ?? -1)?.$2 : at.$2;
    final t = title == null
        ? null
        : await _backend.run(_title(source.id, kind, title));
    return t == null || t.category.isEmpty || rules.isAdult(t.category);
  }

  /// Like [locks], for a title known only by its number and category.
  bool locksEntry(ParentalRules rules, int id, String category) =>
      switch (_inner(id)) {
        (final s, _) => _blocks(rules, s, category),
        null => rules.isAdult(category),
      };

  /// Hidden groups stay hidden even if the server changes language.
  static bool _hides(Set<String> hidden, MediaKind kind, [String? name]) =>
      _names[kind]!.any(
        (g) => hidden.contains(ServerUser.groupName([g, ?name])),
      );

  static final Map<MediaKind, List<String>> _names = {
    for (final kind in MediaKind.values)
      kind: [
        for (final language in ['it', 'en'])
          withLanguage(
            language,
            () => kind == MediaKind.movie
                ? tr('Films', 'Film')
                : tr('Series', 'Serie'),
          ),
      ],
  };

  /// Is [name] that of a group of films or series, among those to hide?
  static bool isGroup(String name) => _names.values
      .expand((all) => all)
      .any((g) => name == g || name.startsWith(ServerUser.groupName([g, ''])));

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

  /// Rereads the sources and downloads missing or old catalogues.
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
        _log(
          tr(
            'Films and series updated: ${s.name}',
            'Film e serie aggiornati: ${s.name}',
          ),
        );
      } on XtreamException catch (e) {
        _log(
          tr(
            'Films and series of ${s.name}: ${e.message}',
            'Film e serie di ${s.name}: ${e.message}',
          ),
        );
      } on Object catch (e) {
        if (!_closed) {
          _log(
            tr(
              'Films and series of ${s.name}: error ${e.runtimeType}',
              'Film e serie di ${s.name}: errore ${e.runtimeType}',
            ),
          );
        }
      }
    }
  }

  // The functions for the other isolate must not carry the server along.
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

  /// Categories almost always have a number: then it stays a number, which many
  /// players insist on.
  String _outerCategory(String sourceId, String id) =>
      switch (int.tryParse(id)) {
        final n? when n >= 0 && '$n' == id => '${_outer(sourceId, n)}',
        _ => '${_slotOf[sourceId]}_$id',
      };

  /// Hidden by its own name among the films, or because [user] hides a channel
  /// group with that name.
  static bool _hidden(ServerUser? user, MediaKind kind, String name) {
    final hidden = user?.hiddenGroups ?? const <String>{};
    return _hides(hidden, kind) ||
        hidden.contains(name) ||
        _hides(hidden, kind, name);
  }

  Future<List<({PlaylistSource source, MediaCategory category})>> _visible(
    ServerUser? user,
    MediaKind kind, [
    ParentalRules? lock,
  ]) async => [
    if (user?.films ?? true)
      for (final s in _sources)
        for (final c in await _backend.run(_categories(s.id, kind)))
          if (!_hidden(user, kind, c.name) &&
              (lock == null || !_blocks(lock, s, c.name)))
            (source: s, category: c),
  ];

  /// All the categories, to choose which ones to hide.
  Future<List<String>> groups() async => [
    for (final kind in MediaKind.values)
      if (await _visible(null, kind) case final all when all.isNotEmpty) ...{
        groupOf[kind]!,
        for (final c in all)
          ServerUser.groupName([groupOf[kind]!, c.category.name]),
      },
  ];

  /// Here and in the lists, what parental control blocks ([lock]) does not
  /// appear until it is unlocked.
  Future<List<Map<String, Object?>>> categories(
    ServerUser? user,
    MediaKind kind, {
    ParentalRules? lock,
  }) async {
    final all = await _visible(user, kind, lock);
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

  /// One list per source, one after another; titles without a known category
  /// are only seen by those who hide nothing.
  Future<List<CatalogQuery>> _queries(
    ServerUser? user,
    MediaKind kind, {
    String? category,
    String text = '',
    MediaSort sort = MediaSort.server,
    ParentalRules? lock,
  }) async {
    if (user != null && !user.films) return const [];
    final out = <CatalogQuery>[];
    final open = await _visible(user, kind, lock);
    for (final s in _sources) {
      if (lock != null && lock.sources.contains(s.id)) continue;
      // Without blocked categories, titles without one stay in the list.
      final whole =
          lock == null ||
          !(await _backend.run(_categories(s.id, kind)))
              .any((c) => lock.isAdult(c.name));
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
          onlyCategories: whole && (user == null || user.hiddenGroups.isEmpty)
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

  /// A page of titles, and how many there are in all.
  Future<Map<String, Object?>> page(
    ServerUser? user,
    MediaKind kind, {
    String? category,
    String text = '',
    MediaSort sort = MediaSort.server,
    int offset = 0,
    int limit = 60,
    ParentalRules? lock,
  }) async {
    var total = 0;
    final titles = <Object?>[];
    for (final q in await _queries(
      user,
      kind,
      category: category,
      text: text,
      sort: sort,
      lock: lock,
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

  /// Title [id], if [user] can see it.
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

  /// The page of a title; `null` if there is none. Throws [XtreamException].
  Future<Map<String, Object?>?> details(
    ServerUser? user,
    MediaKind kind,
    int id,
  ) async {
    final found = await _find(user, kind, id);
    if (found == null) return null;
    final (source, title) = found;
    final d = await _backend.run(_details(source, kind, title.id));
    if (kind == MediaKind.series) {
      _remember(id, [
        for (final s in d.seasons)
          for (final e in s.episodes) _outer(source.id, e.id),
      ]);
    }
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

  /// To be relayed like a channel: film [id], or episode [id]. The series of an
  /// episode is not known: whoever cannot see series does not open it, and only
  /// the page of a visible series gives the number.
  Future<ServedChannel?> channel(
    ServerUser? user,
    MediaKind kind,
    int id,
    String format,
  ) async {
    final PlaylistSource source;
    final int inner;
    var name = tr('Episode', 'Episodio');
    if (kind == MediaKind.movie) {
      final found = await _find(user, kind, id);
      if (found == null) return null;
      source = found.$1;
      inner = found.$2.id;
      name = found.$2.name;
    } else {
      final at = _inner(id);
      if (at == null || (await _queries(user, kind)).isEmpty) return null;
      if (user != null && _hides(user.hiddenGroups, kind)) return null;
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

  // ----------------------------------------- the same catalogue, as Xtream

  /// Response of `player_api.php` for [action]: this way films and series also
  /// reach the app and every player that knows Xtream Codes. In pieces, because
  /// a catalogue can have a hundred thousand titles.
  Stream<Object?> xtreamList(
    ServerUser? user,
    String action, {
    ParentalRules? lock,
  }) async* {
    final series = action.contains('series');
    final kind = series ? MediaKind.series : MediaKind.movie;
    if (action.endsWith('_categories')) {
      for (final c in await categories(user, kind, lock: lock)) {
        yield {
          'category_id': c['id'],
          'category_name': c['name'],
          'parent_id': 0,
        };
      }
      return;
    }
    var num = 0;
    for (final q in await _queries(user, kind, lock: lock)) {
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

/// Something that has an end (film, episode, catch-up) in the form of a
/// channel, for [StreamHub]: it is relayed to whoever asked for it, without
/// sharing it. [headers] are those of the channel it comes from, if any.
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
  // Same VPN as the channel (or the playlist).
  if (from != null) {
    variant
      ..routeChannel = from.routeChannel
      ..routeGroups = from.routeGroups;
  }
  return ServedChannel(id, ChannelNode(ChannelKey(id), [variant]), const []);
}
