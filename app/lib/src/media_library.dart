// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart' show M3uDocument;

import 'library_controller.dart';
import 'playback.dart';
import 'server_recorder.dart';
import 'settings.dart';

/// Un film o un episodio guardato (o da guardare: il prossimo di una serie).
/// Non contiene mai l'indirizzo del flusso, che ha dentro la password.
@immutable
class WatchEntry {
  const WatchEntry({
    required this.sourceId,
    required this.kind,
    required this.id,
    required this.title,
    required this.at,
    this.seriesId,
    this.seriesName,
    this.season,
    this.number,
    this.poster,
    this.category = '',
    this.format = '',
    this.position = Duration.zero,
    this.duration,
    this.watched = false,
  });

  final String sourceId;

  /// [MediaKind.series] = un episodio.
  final MediaKind kind;
  final int id;

  /// Titolo del film o dell'episodio.
  final String title;
  final int? seriesId;
  final String? seriesName;
  final int? season;
  final int? number;
  final String? poster;
  final String category;
  final String format;
  final Duration position;
  final Duration? duration;
  final bool watched;

  /// Ultima volta che è cambiato.
  final DateTime at;

  String get key => keyOf(sourceId, kind, id);
  static String keyOf(String source, MediaKind kind, int id) =>
      '${MediaLibrary.keyPrefix}$source/${kind.name}/$id';

  /// `Serie · S1 E3 · Titolo`, o il titolo del film.
  String get label => seriesName == null
      ? title
      : '$seriesName · S${season ?? 1} E${number ?? 1} · $title';

  /// Parte già vista, da 0 a 1.
  double get progress {
    final total = duration?.inMilliseconds ?? 0;
    return watched
        ? 1
        : total <= 0
        ? 0
        : (position.inMilliseconds / total).clamp(0, 1).toDouble();
  }

  /// Il film, o la serie dell'episodio.
  MediaTitle get mediaTitle => MediaTitle(
    sourceId: sourceId,
    kind: kind,
    id: seriesId ?? id,
    name: seriesName ?? title,
    category: category,
    poster: poster,
    format: seriesId == null ? format : '',
  );

  WatchEntry copyWith({
    Duration? position,
    Duration? duration,
    bool? watched,
    DateTime? at,
  }) => WatchEntry(
    sourceId: sourceId,
    kind: kind,
    id: id,
    title: title,
    seriesId: seriesId,
    seriesName: seriesName,
    season: season,
    number: number,
    poster: poster,
    category: category,
    format: format,
    position: position ?? this.position,
    duration: duration ?? this.duration,
    watched: watched ?? this.watched,
    at: at ?? this.at,
  );

  Map<String, Object?> toJson() => {
    'source': sourceId,
    'kind': kind.name,
    'id': id,
    'title': title,
    'seriesId': ?seriesId,
    'seriesName': ?seriesName,
    'season': ?season,
    'number': ?number,
    'poster': ?poster,
    if (category.isNotEmpty) 'category': category,
    if (format.isNotEmpty) 'format': format,
    'position': position.inSeconds,
    'duration': ?duration?.inSeconds,
    if (watched) 'watched': true,
    'at': at.toUtc().toIso8601String(),
  };

  static WatchEntry? fromJson(Object? j) {
    if (j case {
      'source': final String source,
      'kind': final String kind,
      'id': final int id,
      'title': final String title,
      'at': final String at,
    }) {
      final time = DateTime.tryParse(at);
      if (time == null) return null;
      T? opt<T>(String key) => switch (j[key]) {
        final T v => v,
        _ => null,
      };
      return WatchEntry(
        sourceId: source,
        kind: kind == MediaKind.series.name
            ? MediaKind.series
            : MediaKind.movie,
        id: id,
        title: title,
        seriesId: opt<int>('seriesId'),
        seriesName: opt<String>('seriesName'),
        season: opt<int>('season'),
        number: opt<int>('number'),
        poster: opt<String>('poster'),
        category: opt<String>('category') ?? '',
        format: opt<String>('format') ?? '',
        position: Duration(seconds: opt<int>('position') ?? 0),
        duration: switch (opt<int>('duration')) {
          final s? => Duration(seconds: s),
          _ => null,
        },
        watched: j['watched'] == true,
        at: time,
      );
    }
    return null;
  }
}

/// Visti e "La mia lista" di un utente dell'app.
class _Shelf {
  final entries = <String, WatchEntry>{};
  final list = <String, MediaTitle>{};

  Map<String, Object?> toJson() => {
    'entries': [for (final e in entries.values) e.toJson()],
    'list': [
      for (final t in list.values)
        {
          'source': t.sourceId,
          'kind': t.kind.name,
          'id': t.id,
          'name': t.name,
          'poster': ?t.poster,
          'category': t.category,
          'format': t.format,
          'year': ?t.year,
          'rating': ?t.rating,
        },
    ],
  };

  void read(Object? data) {
    if (data is! Map) return;
    if (data['entries'] case final List<Object?> all) {
      for (final j in all) {
        if (WatchEntry.fromJson(j) case final e?) entries[e.key] = e;
      }
    }
    if (data['list'] case final List<Object?> all) {
      for (final j in all) {
        if (j case {
          'source': final String source,
          'kind': final String kind,
          'id': final int id,
          'name': final String name,
        }) {
          final t = MediaTitle(
            sourceId: source,
            kind: kind == MediaKind.series.name
                ? MediaKind.series
                : MediaKind.movie,
            id: id,
            name: name,
            poster: j['poster'] as String?,
            category: j['category'] as String? ?? '',
            format: j['format'] as String? ?? '',
            year: j['year'] as int?,
            rating: (j['rating'] as num?)?.toDouble(),
          );
          list[MediaLibrary.titleKey(t)] = t;
        }
      }
    }
  }
}

/// Dove si era rimasti nel catalogo: riaprendolo si ritrova uguale.
class MediaBrowse {
  String? sourceId;
  MediaKind kind = MediaKind.movie;
  String? categoryId;
  bool myList = false;
  String query = '';
  MediaSort sort = MediaSort.server;
}

/// Quello che si sta guardando dal catalogo.
class _Playing {
  _Playing(this.entry, this.series, this.queue);

  final WatchEntry entry;

  /// La serie e tutti i suoi episodi in fila (vuoto per un film).
  final MediaTitle? series;
  final List<MediaEpisode> queue;

  int get index => queue.indexWhere((e) => e.id == entry.id);
}

/// Film e serie degli accessi Xtream Codes: catalogo, riproduzione, ripresa
/// dal punto in cui si era arrivati e "La mia lista", per ogni utente.
class MediaLibrary extends ChangeNotifier {
  MediaLibrary({
    required this.library,
    required this.playback,
    required this.settings,
    this.file,
    this.tick = const Duration(seconds: 5),
    this.seekRetry = const Duration(milliseconds: 250),
    this.settle = const Duration(seconds: 3),
    this.shared,
  }) {
    _user = settings.user.id;
    playback.addListener(_onPlayback);
    settings.addListener(_onSettings);
    library.addListener(_onLibrary);
    _onLibrary();
    _ended = playback.engine.ended.listen((_) => unawaited(_onEnded()));
  }

  static Future<MediaLibrary> load(
    File file, {
    required LibraryController library,
    required PlaybackController playback,
    required AppSettings settings,
    bool Function()? shared,
  }) async {
    final m = MediaLibrary(
      library: library,
      playback: playback,
      settings: settings,
      file: file,
      shared: shared,
    );
    try {
      if (await file.exists()) {
        final data = jsonDecode(await file.readAsString());
        if (data case {'users': final Map<String, Object?> users}) {
          for (final MapEntry(:key, :value) in users.entries) {
            m._shelves[key] = _Shelf()..read(value);
          }
        }
      }
    } on Object catch (e) {
      debugPrint('Film già visti non leggibili: $e');
    }
    return m;
  }

  /// Le chiavi dei film e degli episodi cominciano così: non sono canali.
  static const keyPrefix = 'media:';
  static bool isMedia(ChannelNode? c) =>
      c != null && c.key.value.startsWith(keyPrefix);

  static String titleKey(MediaTitle t) =>
      '${t.sourceId}/${t.kind.name}/${t.id}';

  static const _maxEntries = 3000;

  final LibraryController library;
  final PlaybackController playback;
  final AppSettings settings;
  final File? file;
  final Duration tick;
  final Duration seekRetry;

  /// Attesa prima di mandare al server i film visti.
  final Duration settle;

  /// Il server tiene in comune anche i film visti? (`null` = sì.)
  final bool Function()? shared;
  final browse = MediaBrowse();

  final _shelves = <String, _Shelf>{};
  late String _user;
  _Shelf get _shelf => _shelves.putIfAbsent(_user, _Shelf.new);
  late final StreamSubscription<void> _ended;

  // -------------------------------------------------------------- catalogo

  /// Accessi Xtream Codes accesi, e server Palinsestra che hanno film.
  List<PlaylistSource> get sources => [
    for (final s in library.sources)
      if (s.enabled &&
          s.kind == SourceKind.url &&
          (XtreamLogin.isSource(s.location) || _servers.containsKey(s.id)))
        s,
  ];

  /// Server Palinsestra con dei film: sorgente → indirizzo e token.
  final _servers = <String, ConnectedServer>{};
  String _checked = '';
  Timer? _checking;

  void _onLibrary() {
    notifyListeners();
    if (_disposed) return;
    // Le playlist di un server si aggiornano ogni ora: si guarda anche allora.
    final now = [
      for (final s in library.sources)
        if (s.enabled && XtreamLogin.maybeServer(s.location)) s.id,
      library.library?.allChannels.isNotEmpty ?? false,
    ].join('\n');
    if (now == _checked) return;
    _checked = now;
    unawaited(checkServers());
  }

  /// Quali server hanno film e serie, e i loro cataloghi.
  Future<void> checkServers() async {
    _checking?.cancel();
    if (_disposed) return;
    try {
      final found = await ServerRecorder(library.backend).servers();
      final ids = {for (final s in found) s.target.sourceId};
      _servers.removeWhere((id, _) => !ids.contains(id));
      for (final s in found) {
        final source = library.sources
            .where((x) => x.id == s.target.sourceId)
            .firstOrNull;
        if (source == null || _disposed) continue;
        await update(source);
        // Un server senza film non ha una pagina da mostrare, né errori.
        var titles = 0;
        for (final kind in MediaKind.values) {
          titles += await count(CatalogQuery(sourceId: source.id, kind: kind));
        }
        if (_disposed) return;
        if (titles == 0) {
          _servers.remove(source.id);
          _errors.remove(source.id);
        } else {
          _servers[source.id] = s;
          await syncViewing(source.id);
        }
      }
    } on Object catch (e) {
      if (!_disposed) debugPrint('Film del server: ${e.runtimeType}');
    }
    if (_disposed) return;
    notifyListeners();
    // Film aggiunti al server più tardi.
    if (_checked.contains('\n')) {
      _checking = Timer(const Duration(hours: 1), checkServers);
    }
  }

  PlaylistSource? source(String id) =>
      sources.where((s) => s.id == id).firstOrNull;

  final _loading = <String>{};
  final _errors = <String, String>{};
  bool loading(String sourceId) => _loading.contains(sourceId);
  String? error(String sourceId) => _errors[sourceId];

  // Le funzioni per l'altro isolate si creano qui, così non si portano dietro
  // altro.
  static FutureOr<DateTime?> Function(AppServices) _loadedAt(String id) =>
      (s) => s.media.catalog.loadedAt(id);
  static FutureOr<void> Function(AppServices) _refresh(PlaylistSource src) =>
      (s) => s.media.refresh(src);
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
  static FutureOr<MediaDetails> Function(AppServices) _details(
    PlaylistSource src,
    MediaKind kind,
    int id,
  ) =>
      (s) => s.media.details(src, kind, id);
  static FutureOr<String> Function(AppServices) _url(
    PlaylistSource src,
    MediaKind kind,
    int id,
    String format,
  ) =>
      (s) => s.media.streamUrl(src, kind, id, format);

  Future<List<MediaCategory>> categories(String sourceId, MediaKind kind) =>
      library.backend.run(_categories(sourceId, kind));
  Future<int> count(CatalogQuery q) => library.backend.run(_count(q));
  Future<List<MediaTitle>> titles(
    CatalogQuery q, {
    required int offset,
    required int limit,
  }) => library.backend.run(_titles(q, offset, limit));

  /// Lancia [XtreamException] se la sorgente non c'è più o non risponde.
  Future<MediaDetails> details(MediaTitle t) =>
      library.backend.run(_details(_need(t.sourceId), t.kind, t.id));

  PlaylistSource _need(String id) =>
      source(id) ??
      (throw const XtreamException('Questa playlist è spenta o eliminata'));

  /// Scarica il catalogo di [s] se manca o è vecchio (o se [force]). `true`
  /// se è cambiato.
  Future<bool> update(PlaylistSource s, {bool force = false}) async {
    if (_loading.contains(s.id)) return false;
    if (!force) {
      final at = await library.backend.run(_loadedAt(s.id));
      // La playlist di un server si rilegge ogni ora, ma un catalogo può essere
      // molto più grande.
      final every = XtreamLogin.isSource(s.location)
          ? s.refreshInterval
          : const Duration(hours: 6);
      if (at != null &&
          (every == null || DateTime.now().difference(at) < every)) {
        return false;
      }
    }
    if (_disposed || !_loading.add(s.id)) return false;
    _errors.remove(s.id);
    notifyListeners();
    try {
      await library.backend.run(_refresh(s));
      return true;
    } on XtreamException catch (e) {
      _errors[s.id] = e.message;
    } on Object {
      _errors[s.id] = 'Catalogo non disponibile';
    } finally {
      _loading.remove(s.id);
      notifyListeners();
    }
    return false;
  }

  // ---------------------------------------------------- visti e la mia lista

  WatchEntry? entry(String sourceId, MediaKind kind, int id) =>
      _shelf.entries[WatchEntry.keyOf(sourceId, kind, id)];

  /// Ultimo episodio toccato di una serie.
  WatchEntry? lastOf(MediaTitle series) {
    WatchEntry? last;
    for (final e in _shelf.entries.values) {
      if (e.sourceId == series.sourceId &&
          e.seriesId == series.id &&
          (last == null || e.at.isAfter(last.at))) {
        last = e;
      }
    }
    return last;
  }

  /// Film a metà ed episodi da riprendere, dal più recente; di ogni serie
  /// solo l'ultimo toccato.
  List<WatchEntry> get continueWatching {
    final open = {for (final s in sources) s.id};
    final all = _shelf.entries.values.toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    final seen = <String>{};
    return [
      for (final e in all)
        if (open.contains(e.sourceId) &&
            (e.seriesId == null || seen.add('${e.sourceId}/${e.seriesId}')) &&
            !e.watched)
          e,
    ];
  }

  /// La toglie da "Continua a guardare" (tutta la serie, se è un episodio).
  void forget(WatchEntry e) {
    _shelf.entries.removeWhere((k, v) {
      final gone =
          k == e.key ||
          (e.seriesId != null &&
              v.sourceId == e.sourceId &&
              v.seriesId == e.seriesId &&
              !v.watched);
      if (gone) _removed(v.sourceId, 'entries', v.kind, v.id, v.title);
      return gone;
    });
    _changed();
  }

  void setWatched(WatchEntry e, bool watched) {
    _shelf.entries[e.key] = e.copyWith(
      watched: watched,
      position: Duration.zero,
      at: DateTime.now(),
    );
    _changed();
  }

  List<MediaTitle> myList(MediaKind kind) => [
    for (final t in _shelf.list.values.toList().reversed)
      if (t.kind == kind && source(t.sourceId) != null) t,
  ];

  bool inMyList(MediaTitle t) => _shelf.list.containsKey(titleKey(t));

  void toggleMyList(MediaTitle t) {
    if (_shelf.list.remove(titleKey(t)) == null) {
      _shelf.list[titleKey(t)] = t;
      _gone[t.sourceId]?['list']?.remove('${t.kind.name}/${t.id}');
      if (_canShare) {
        (_added[t.sourceId] ??= {}).add('${t.kind.name}/${t.id}');
      }
    } else {
      _removed(t.sourceId, 'list', t.kind, t.id, t.name);
    }
    _changed();
  }

  // ------------------------------------------- in comune tramite il server

  /// Tolti qui e non ancora detti al server: sorgente → parte → voce.
  final _gone = <String, Map<String, Map<String, Map<String, Object?>>>>{};

  /// Aggiunti a "La mia lista" e non ancora mandati.
  final _added = <String, Set<String>>{};
  final _sending = <String, Timer>{};
  final _syncing = <String>{};
  bool _receiving = false;

  void _removed(
    String sourceId,
    String part,
    MediaKind kind,
    int id,
    String title,
  ) {
    if (!_servers.containsKey(sourceId) || !_canShare) return;
    _added[sourceId]?.remove('${kind.name}/$id');
    ((_gone[sourceId] ??= {})[part] ??= {})['${kind.name}/$id'] = {
      'kind': kind.name,
      'id': id,
      'title': title,
      'removed': true,
      'at': DateTime.now().toUtc().toIso8601String(),
    };
  }

  /// I visti stanno insieme a quelli degli altri dispositivi solo per il
  /// primo utente dell'app: il server ne conosce uno solo per indirizzo.
  bool get _canShare =>
      (shared?.call() ?? true) && settings.users.firstOrNull?.id == _user;

  void _sendSoon() {
    if (_receiving || !_canShare) return;
    for (final id in _servers.keys) {
      _sending[id]?.cancel();
      _sending[id] = Timer(settle, () => unawaited(syncViewing(id)));
    }
  }

  /// Manda i visti cambiati qui e prende quelli cambiati altrove; di ogni voce
  /// vale la più recente.
  Future<void> syncViewing(String sourceId) async {
    final server = _servers[sourceId];
    if (server == null || !_canShare || !_syncing.add(sourceId)) return;
    final user = _user;
    final gone = _gone.remove(sourceId) ?? {};
    final added = _added.remove(sourceId) ?? {};
    try {
      final api = ServerViewing(server.target.base, server.token);
      var now = await api.exchange();
      if (_disposed || user != _user) return;
      String keyOf(Map<String, Object?> j) => '${j['kind']}/${j['id']}';
      DateTime at(Map<String, Object?>? j) =>
          DateTime.tryParse('${j?['at']}') ?? DateTime(0);
      final there = {for (final j in now.entries) keyOf(j): j};
      final listed = {for (final j in now.list) keyOf(j): j};
      // Le ore del server hanno i millesimi: sotto non c'è differenza.
      const same = Duration(milliseconds: 1);
      final entries = [
        ...?gone['entries']?.values,
        for (final e in _shelf.entries.values)
          if (e.sourceId == sourceId &&
              e.at.difference(at(there['${e.kind.name}/${e.id}'])) > same)
            e.toJson()..remove('source'),
      ];
      final list = [
        ...?gone['list']?.values,
        for (final t in _shelf.list.values)
          if (t.sourceId == sourceId &&
              (!listed.containsKey('${t.kind.name}/${t.id}') ||
                  added.contains('${t.kind.name}/${t.id}')))
            {
              'kind': t.kind.name,
              'id': t.id,
              'title': t.name,
              'poster': ?t.poster,
              'category': t.category,
              'format': t.format,
              'year': ?t.year,
              'rating': ?t.rating,
              'at': DateTime.now().toUtc().toIso8601String(),
            },
      ];
      for (final p in [entries, list]) {
        // Il server accetta al massimo 4 MB: il resto al giro dopo.
        if (p.length > 2000) p.removeRange(2000, p.length);
      }
      if (entries.isNotEmpty || list.isNotEmpty) {
        now = await api.exchange(entries: entries, list: list);
        if (_disposed || user != _user) return;
      }
      _receive(sourceId, now.entries, now.list);
    } on ServerLinkException {
      // Si riprova alla prossima modifica: ciò che si è tolto non si perde.
      for (final MapEntry(key: part, :value) in gone.entries) {
        final mine = (_gone[sourceId] ??= {})[part] ??= {};
        for (final e in value.entries) {
          mine.putIfAbsent(e.key, () => e.value);
        }
      }
      (_added[sourceId] ??= {}).addAll(added);
    } finally {
      _syncing.remove(sourceId);
    }
  }

  void _receive(
    String sourceId,
    List<Map<String, Object?>> entries,
    List<Map<String, Object?>> list,
  ) {
    var changed = false;
    for (final j in entries) {
      final e = WatchEntry.fromJson({...j, 'source': sourceId});
      if (e == null) continue;
      final old = _shelf.entries[e.key];
      if (old != null && !e.at.isAfter(old.at)) continue;
      if (j['removed'] == true) {
        changed = _shelf.entries.remove(e.key) != null || changed;
      } else {
        _shelf.entries[e.key] = e;
        changed = true;
      }
    }
    for (final j in list) {
      if (j case {
        'kind': final String kind,
        'id': final int id,
        'title': final String name,
      }) {
        final key = '$sourceId/$kind/$id';
        if (_added[sourceId]?.contains('$kind/$id') ?? false) continue;
        if (_gone[sourceId]?['list']?.containsKey('$kind/$id') ?? false) {
          continue;
        }
        if (j['removed'] == true) {
          changed = _shelf.list.remove(key) != null || changed;
        } else if (!_shelf.list.containsKey(key)) {
          _shelf.list[key] = MediaTitle(
            sourceId: sourceId,
            kind: kind == MediaKind.series.name
                ? MediaKind.series
                : MediaKind.movie,
            id: id,
            name: name,
            poster: j['poster'] as String?,
            category: j['category'] as String? ?? '',
            format: j['format'] as String? ?? '',
            year: j['year'] as int?,
            rating: (j['rating'] as num?)?.toDouble(),
          );
          changed = true;
        }
      }
    }
    if (!changed) return;
    _receiving = true;
    _changed();
    _receiving = false;
  }

  // ---------------------------------------------------------- riproduzione

  /// Che cosa c'è dietro ogni voce aperta in questa sessione: "ultimo canale"
  /// può riaprirne una vecchia.
  final _known = <ChannelKey, _Playing>{};
  _Playing? get _playing => _known[playback.channel?.key];

  WatchEntry movieEntry(MediaTitle t, [MediaDetails? d]) =>
      entry(t.sourceId, t.kind, t.id) ??
      WatchEntry(
        sourceId: t.sourceId,
        kind: MediaKind.movie,
        id: t.id,
        title: t.name,
        poster: t.poster ?? d?.poster,
        category: t.category,
        format: t.format.isEmpty ? d?.format ?? '' : t.format,
        duration: d?.duration,
        at: DateTime.now(),
      );

  WatchEntry episodeEntry(MediaTitle series, MediaEpisode e) =>
      entry(series.sourceId, MediaKind.series, e.id) ??
      WatchEntry(
        sourceId: series.sourceId,
        kind: MediaKind.series,
        id: e.id,
        title: e.title,
        seriesId: series.id,
        seriesName: series.name,
        season: e.season,
        number: e.number,
        poster: series.poster,
        category: series.category,
        format: e.format,
        duration: e.duration,
        at: DateTime.now(),
      );

  Future<void> playMovie(
    MediaTitle t, {
    MediaDetails? details,
    bool fromStart = false,
  }) => _play(_Playing(movieEntry(t, details), null, const []), fromStart);

  Future<void> playEpisode(
    MediaTitle series,
    MediaDetails details,
    MediaEpisode episode, {
    bool fromStart = false,
  }) => _play(
    _Playing(episodeEntry(series, episode), series, [
      for (final s in details.seasons) ...s.episodes,
    ]),
    fromStart,
  );

  /// Riprende da "Continua a guardare".
  Future<void> resume(WatchEntry e) async {
    if (e.seriesId == null) return _play(_Playing(e, null, const []), false);
    final series = e.mediaTitle;
    var queue = const <MediaEpisode>[];
    try {
      queue = [for (final s in (await details(series)).seasons) ...s.episodes];
    } on Object {
      // Senza elenco si guarda lo stesso; manca solo "Prossimo episodio".
    }
    return _play(_Playing(e, series, queue), false);
  }

  /// Lancia [XtreamException] se non si può comporre l'indirizzo.
  Future<void> _play(_Playing what, bool fromStart) async {
    final e = what.entry;
    final src = _need(e.sourceId);
    final url = await library.backend.run(_url(src, e.kind, e.id, e.format));
    final node = _node(src, e, url);
    // Chi riguarda la stessa voce la riapre: si salva dov'era.
    await _sample();
    _known[node.key] = what;
    _fromStart = fromStart ? node.key : null;
    await playback.play(node);
  }

  static ChannelNode _node(PlaylistSource source, WatchEntry e, String url) {
    String clean(String s) =>
        s.replaceAll(RegExp(r'[\x00-\x1f]+'), ' ').replaceAll('"', "'");
    final secs = e.duration?.inSeconds ?? 0;
    final entry = M3uDocument.parseString(
      '#EXTM3U\n'
      '#EXTINF:${secs > 0 ? secs : 1} tvg-logo="${clean(e.poster ?? '')}" '
      'group-title="${clean(e.category)}",${clean(e.label)}\n$url\n',
    ).entries.first;
    return ChannelNode(ChannelKey(e.key), [
      ChannelVariant(
        source: source,
        entry: entry,
        key: VariantKey(source.id, e.key),
        order: 0,
        nameKey: '',
        excludedFromFailover: true,
      ),
    ]);
  }

  /// L'episodio prima o dopo quello che si sta guardando.
  MediaEpisode? neighbour(int delta) {
    final p = _playing;
    if (p == null || p.index < 0) return null;
    final i = p.index + delta;
    return i < 0 ? null : p.queue.elementAtOrNull(i);
  }

  Future<void> playNeighbour(int delta) async {
    final p = _playing, e = neighbour(delta);
    final series = p?.series;
    if (p == null || e == null || series == null) return;
    try {
      await _play(_Playing(episodeEntry(series, e), series, p.queue), false);
    } on XtreamException catch (e) {
      debugPrint('Episodio non apribile: $e');
    }
  }

  // ------------------------------------------- posizione, ripresa, fine

  /// Voce da cominciare da capo, anche se era a metà.
  ChannelKey? _fromStart;
  ChannelKey? _watching;
  PlaybackState _state = PlaybackState.idle;

  /// Cresce a ogni apertura; [_ready] = la posizione è quella vera (la
  /// ripresa è già avvenuta).
  int _session = 0;
  bool _ready = false;
  Timer? _tick;
  Timeline? _line;

  /// Dove si era alla penultima riapertura per una caduta: se non si va
  /// avanti non si insiste.
  Duration? _droppedAt;

  void _onPlayback() {
    final channel = playback.channel;
    final state = playback.state;
    if (!isMedia(channel)) {
      if (_watching != null) _leave();
      return;
    }
    final changed = channel!.key != _watching;
    if (changed) {
      _leave();
      _watching = channel.key;
      _droppedAt = null;
    }
    if (state == _state && !changed) return;
    _state = state;
    _tick?.cancel();
    _ready = false;
    _session++;
    if (state == PlaybackState.playing) unawaited(_restore(_session));
    if (changed) notifyListeners();
  }

  void _leave() {
    _tick?.cancel();
    _tick = null;
    _line = null;
    _ready = false;
    _session++;
    _watching = null;
    _state = PlaybackState.idle;
    _changed();
  }

  Future<void> _restore(int session) async {
    final p = _playing;
    if (p == null) return;
    final saved = _shelf.entries[p.entry.key];
    final again = _fromStart == playback.channel?.key;
    _fromStart = null;
    final target = again || saved == null || saved.watched
        ? Duration.zero
        : saved.position;
    if (target > const Duration(seconds: 10)) {
      // Appena aperto il file può non sapere ancora quanto dura.
      for (var i = 0; i < 40; i++) {
        final line = await playback.engine.timeline();
        if (session != _session) return;
        if (line != null && !line.live && line.end > target) {
          await playback.engine.seekTo(target - const Duration(seconds: 3));
          break;
        }
        await Future<void>.delayed(seekRetry);
        if (session != _session) return;
      }
    }
    if (session != _session || _disposed) return;
    _ready = true;
    _tick = Timer.periodic(tick, (_) => unawaited(_sample()));
  }

  /// Legge dove si è arrivati e lo ricorda.
  Future<void> _sample() async {
    final p = _playing;
    if (p == null || !_ready) return;
    final session = _session;
    final line = await playback.engine.timeline();
    if (line == null || line.live || session != _session) return;
    _line = line;
    final total = line.end, at = line.position;
    if (total <= Duration.zero) return;
    final old = _shelf.entries[p.entry.key];
    if (at.inMilliseconds >= total.inMilliseconds * 0.95) {
      if (old?.watched != true) _finish(p, total);
      return;
    }
    // Chi riguarda dall'inizio una cosa già vista non perde subito il segno.
    if (at < Duration(seconds: old?.watched ?? false ? 60 : 10)) return;
    if (old != null && !old.watched && (old.position - at).abs() < tick ~/ 2) {
      return; // in pausa
    }
    _shelf.entries[p.entry.key] = p.entry.copyWith(
      position: at,
      duration: total,
      watched: false,
      at: DateTime.now(),
    );
    _changed();
  }

  void _finish(_Playing p, Duration? total) {
    final now = DateTime.now();
    _shelf.entries[p.entry.key] = p.entry.copyWith(
      position: Duration.zero,
      duration: total,
      watched: true,
      at: now,
    );
    final series = p.series;
    final next = p.index < 0 ? null : p.queue.elementAtOrNull(p.index + 1);
    if (series != null && next != null) {
      // Il prossimo compare in "Continua a guardare".
      final e = episodeEntry(series, next);
      if (!e.watched) {
        _shelf.entries[e.key] = e.copyWith(
          at: now.add(const Duration(milliseconds: 1)),
        );
      }
    }
    _changed();
  }

  /// Fine del file: davvero in fondo, o la connessione è caduta prima.
  Future<void> _onEnded() async {
    final p = _playing;
    if (p == null || playback.state != PlaybackState.playing) return;
    final line = _line;
    final left = line == null ? Duration.zero : line.end - line.position;
    final short = line != null && left > line.end * 0.05 && left > tick * 6;
    if (!short) {
      if (_shelf.entries[p.entry.key]?.watched != true) {
        _finish(p, line?.end);
      }
      playback.showInfo();
      return;
    }
    if (_droppedAt case final d? when line.position - d < tick * 6) return;
    _droppedAt = line.position;
    await playback.reopen(); // e si riprende da dov'era
  }

  // --------------------------------------------------------------- salvataggi

  Future<void> _saving = Future.value();
  Timer? _later;

  void _changed() {
    notifyListeners();
    _sendSoon();
    if (file == null || _disposed) return;
    // Mentre si guarda cambia ogni pochi secondi: si scrive meno spesso.
    _later ??= Timer(const Duration(seconds: 15), () {
      _later = null;
      _saving = _saving.then((_) => _save());
    });
  }

  /// Scrive subito, con la posizione attuale (uscita, backup).
  Future<void> flush() async {
    await _sample();
    _later?.cancel();
    _later = null;
    await (_saving = _saving.then((_) => _save()));
  }

  Future<void> _save() async {
    final f = file;
    if (f == null) return;
    final users = {for (final u in settings.users) u.id};
    _shelves.removeWhere((id, _) => !users.contains(id));
    for (final shelf in _shelves.values) {
      if (shelf.entries.length <= _maxEntries) continue;
      final old = shelf.entries.values.toList()
        ..sort((a, b) => a.at.compareTo(b.at));
      for (final e in old.take(old.length - _maxEntries)) {
        shelf.entries.remove(e.key);
      }
    }
    try {
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'users': {
            for (final MapEntry(:key, :value) in _shelves.entries)
              key: value.toJson(),
          },
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } on FileSystemException {
      // Non salvato: vale per questa sessione.
    }
  }

  void _onSettings() {
    if (settings.user.id == _user) return;
    _user = settings.user.id;
    notifyListeners();
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _tick?.cancel();
    _later?.cancel();
    _checking?.cancel();
    for (final t in _sending.values) {
      t.cancel();
    }
    _session++;
    unawaited(_ended.cancel());
    playback.removeListener(_onPlayback);
    settings.removeListener(_onSettings);
    library.removeListener(_onLibrary);
    super.dispose();
  }
}
