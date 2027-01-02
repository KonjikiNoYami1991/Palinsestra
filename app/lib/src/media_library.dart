// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart' show M3uDocument;
import 'package:storage_core/language.dart';
import 'package:storage_core/storage_core.dart';

import 'library_controller.dart';
import 'playback.dart';
import 'server_recorder.dart';
import 'settings.dart';

/// A film or episode that was watched (or is to be watched: the next one of a
/// series). It never contains the stream's address, which has the password
/// inside.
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

  /// [MediaKind.series] = an episode.
  final MediaKind kind;
  final int id;

  /// Title of the film or episode.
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

  /// Last time it changed.
  final DateTime at;

  String get key => keyOf(sourceId, kind, id);
  static String keyOf(String source, MediaKind kind, int id) =>
      '${MediaLibrary.keyPrefix}$source/${kind.name}/$id';

  /// `Series · S1 E3 · Title`, or the film's title.
  String get label => seriesName == null
      ? title
      : '$seriesName · S${season ?? 1} E${number ?? 1} · $title';

  /// Part already watched, from 0 to 1.
  double get progress {
    final total = duration?.inMilliseconds ?? 0;
    return watched
        ? 1
        : total <= 0
        ? 0
        : (position.inMilliseconds / total).clamp(0, 1).toDouble();
  }

  /// The film, or the episode's series.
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

/// What an app user has watched, and "My list".
class _Shelf {
  final entries = <String, WatchEntry>{};
  final list = <String, MediaTitle>{};

  /// Removed here and not yet told to the server: source → part → entry.
  final gone = <String, Map<String, Map<String, Map<String, Object?>>>>{};

  /// Added to [list] and not sent yet: source → entries.
  final added = <String, Set<String>>{};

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
    if (gone.isNotEmpty) 'gone': gone,
    if (added.isNotEmpty)
      'added': {
        for (final MapEntry(:key, :value) in added.entries) key: [...value],
      },
  };

  void read(Object? data) {
    if (data is! Map) return;
    if (data['gone'] case final Map<String, Object?> sources) {
      for (final MapEntry(key: source, value: parts) in sources.entries) {
        if (parts is! Map<String, Object?>) continue;
        for (final MapEntry(key: part, value: items) in parts.entries) {
          if (items is! Map<String, Object?>) continue;
          for (final MapEntry(:key, :value) in items.entries) {
            if (value is! Map<String, Object?>) continue;
            ((gone[source] ??= {})[part] ??= {})[key] = value;
          }
        }
      }
    }
    if (data['added'] case final Map<String, Object?> sources) {
      for (final MapEntry(key: source, value: items) in sources.entries) {
        if (items is! List<Object?>) continue;
        added[source] = {...items.whereType<String>()};
      }
    }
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

/// Where the catalogue was left: it is found the same when reopened.
class MediaBrowse {
  String? sourceId;
  MediaKind kind = MediaKind.movie;
  String? categoryId;
  bool myList = false;
  String query = '';
  MediaSort sort = MediaSort.server;
}

/// What is being watched from the catalogue.
class _Playing {
  _Playing(this.entry, this.series, this.queue);

  final WatchEntry entry;

  /// The series and all its episodes in a row (empty for a film, or until they
  /// arrive).
  final MediaTitle? series;
  List<MediaEpisode> queue;

  int get index => queue.indexWhere((e) => e.id == entry.id);
}

/// Films and series of the Xtream Codes accounts: catalogue, playback, resuming
/// from the point reached and "My list", for each user.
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
    _users.addAll([for (final u in settings.users) u.id]);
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
    void Function(String message)? log,
  }) async {
    final read = await readDataFile(
      file,
      (json) => switch (json) {
        {'users': final Map<String, Object?> users} => {
          for (final MapEntry(:key, :value) in users.entries)
            key: _Shelf()..read(value),
        },
        _ => throw const FormatException(),
      },
      name: tr('My list and films begun', 'La mia lista e i film iniziati'),
      redo: tr(
        'If you have a backup, restore it',
        'Se hai un backup, ripristinalo',
      ),
      log: log ?? debugPrint,
    );
    return MediaLibrary(
      library: library,
      playback: playback,
      settings: settings,
      file: read.file,
      shared: shared,
    ).._shelves.addAll(read.data ?? const {});
  }

  /// Film and episode keys start like this: they are not channels.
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

  /// Wait before sending the watched films to the server.
  final Duration settle;

  /// Does the server also share the watched films? (`null` = yes.)
  final bool Function()? shared;
  final browse = MediaBrowse();

  final _shelves = <String, _Shelf>{};
  late String _user;
  _Shelf get _shelf => _shelves.putIfAbsent(_user, _Shelf.new);
  late final StreamSubscription<void> _ended;

  // ------------------------------------------------------------- catalogue

  /// Xtream Codes accounts that are on, and Palinsestra servers that have
  /// films.
  List<PlaylistSource> get sources => [
    for (final s in library.sources)
      if (s.enabled &&
          s.kind == SourceKind.url &&
          (XtreamLogin.isSource(s.location) || _servers.containsKey(s.id)))
        s,
  ];

  /// Palinsestra servers with films: source → address and token.
  final _servers = <String, ConnectedServer>{};
  String _checked = '';
  Timer? _checking;

  void _onLibrary() {
    notifyListeners();
    if (_disposed) return;
    // A server's playlists update every hour: this is checked then too.
    final now = [
      for (final s in library.sources)
        if (s.enabled && XtreamLogin.maybeServer(s.location)) s.id,
      library.library?.allChannels.isNotEmpty ?? false,
    ].join('\n');
    if (now == _checked) return;
    _checked = now;
    unawaited(checkServers());
  }

  /// Which servers have films and series, and their catalogues.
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
        // A server without films has no page to show, nor errors.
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
      if (!_disposed) {
        debugPrint(
          tr(
            'Films of the server: ${e.runtimeType}',
            'Film del server: ${e.runtimeType}',
          ),
        );
      }
    }
    if (_disposed) return;
    notifyListeners();
    // Films added to the server later.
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

  // The functions for the other isolate are created here, so they carry nothing
  // else along.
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

  /// Throws [XtreamException] if the source is gone or does not answer.
  Future<MediaDetails> details(MediaTitle t) =>
      library.backend.run(_details(_need(t.sourceId), t.kind, t.id));

  PlaylistSource _need(String id) =>
      source(id) ??
      (throw XtreamException(
        tr(
          'This playlist is off or deleted',
          'Questa playlist è spenta o eliminata',
        ),
      ));

  /// Downloads the catalogue of [s] if it is missing or old (or if [force]).
  /// `true` if it has changed.
  Future<bool> update(PlaylistSource s, {bool force = false}) async {
    if (_loading.contains(s.id)) return false;
    if (!force) {
      final at = await library.backend.run(_loadedAt(s.id));
      // A server's playlist is read again every hour, but a catalogue can be
      // much larger.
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
      _errors[s.id] = tr('Catalogue not available', 'Catalogo non disponibile');
    } finally {
      _loading.remove(s.id);
      notifyListeners();
    }
    return false;
  }

  // ----------------------------------------------------- watched and my list

  WatchEntry? entry(String sourceId, MediaKind kind, int id) =>
      _shelf.entries[WatchEntry.keyOf(sourceId, kind, id)];

  /// Last episode touched of a series.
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

  /// Half-watched films and episodes to resume, most recent first; only the
  /// last one touched of each series.
  List<WatchEntry> get continueWatching {
    final open = {for (final s in sources) s.id};
    final all = _shelf.entries.values.toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    final seen = <String>{};
    return [
      for (final e in all)
        if (open.contains(e.sourceId) &&
            (e.seriesId == null || seen.add('${e.sourceId}/${e.seriesId}')) &&
            !e.watched &&
            // An episode not begun is the next one; a film has to be.
            (e.seriesId != null || e.position > Duration.zero))
          e,
    ];
  }

  /// Removes it from "Continue watching" (the whole series, if it is an
  /// episode).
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
      _shelf.gone[t.sourceId]?['list']?.remove('${t.kind.name}/${t.id}');
      if (_canShare) {
        (_shelf.added[t.sourceId] ??= {}).add('${t.kind.name}/${t.id}');
      }
    } else {
      _removed(t.sourceId, 'list', t.kind, t.id, t.name);
    }
    _changed();
  }

  // --------------------------------------------- shared through the server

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
    _shelf.added[sourceId]?.remove('${kind.name}/$id');
    ((_shelf.gone[sourceId] ??= {})[part] ??= {})['${kind.name}/$id'] = {
      'kind': kind.name,
      'id': id,
      'title': title,
      'removed': true,
      'at': DateTime.now().toUtc().toIso8601String(),
    };
  }

  /// What was watched is shared with the other devices only for the app's first
  /// user: the server knows just one per address.
  bool get _canShare =>
      (shared?.call() ?? true) && settings.users.firstOrNull?.id == _user;

  void _sendSoon() {
    if (_receiving || !_canShare) return;
    for (final id in _servers.keys) {
      _sending[id]?.cancel();
      _sending[id] = Timer(settle, () => unawaited(syncViewing(id)));
    }
  }

  /// Sends what changed here and takes what changed elsewhere; the most recent
  /// version of each entry wins.
  Future<void> syncViewing(String sourceId) async {
    final server = _servers[sourceId];
    if (server == null || !_canShare || !_syncing.add(sourceId)) return;
    final user = _user, shelf = _shelf;
    // They stay on the shelf, and in the file, until the server has them.
    final gone = {
      for (final MapEntry(:key, :value)
          in (shelf.gone[sourceId] ?? const {}).entries)
        key: {...value},
    };
    final added = {...?shelf.added[sourceId]};
    try {
      final api = ServerViewing(server.target.base, server.token);
      var now = await api.exchange();
      if (_disposed || user != _user) return;
      String keyOf(Map<String, Object?> j) => '${j['kind']}/${j['id']}';
      DateTime at(Map<String, Object?>? j) =>
          DateTime.tryParse('${j?['at']}') ?? DateTime(0);
      final there = {for (final j in now.entries) keyOf(j): j};
      final listed = {for (final j in now.list) keyOf(j): j};
      // The server's times have milliseconds: below that there is no
      // difference.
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
        // The server accepts at most 4 MB: the rest goes in the next round.
        if (p.length > 2000) p.removeRange(2000, p.length);
      }
      if (entries.isNotEmpty || list.isNotEmpty) {
        now = await api.exchange(entries: entries, list: list);
        for (final MapEntry(key: part, :value) in gone.entries) {
          // What was removed again in the meantime is still to be sent.
          shelf.gone[sourceId]?[part]?.removeWhere(
            (key, v) => identical(v, value[key]),
          );
        }
        shelf.added[sourceId]?.removeAll(added);
        shelf.gone[sourceId]?.removeWhere((_, items) => items.isEmpty);
        shelf.gone.removeWhere((_, parts) => parts.isEmpty);
        shelf.added.removeWhere((_, items) => items.isEmpty);
        if (_disposed) return;
        _saveLater();
        if (user != _user) return;
      }
      _receive(sourceId, now.entries, now.list);
    } on ServerLinkException {
      // Retried at the next change, or at the next start.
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
      final id = '${e.kind.name}/${e.id}';
      if (_shelf.gone[sourceId]?['entries']?.containsKey(id) ?? false) continue;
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
        if (_shelf.added[sourceId]?.contains('$kind/$id') ?? false) continue;
        if (_shelf.gone[sourceId]?['list']?.containsKey('$kind/$id') ?? false) {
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

  // -------------------------------------------------------------- playback

  /// What is behind each entry opened in this session: "last channel" can
  /// reopen an old one.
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

  /// Resumes from "Continue watching".
  Future<void> resume(WatchEntry e) async {
    if (e.seriesId == null) return _play(_Playing(e, null, const []), false);
    final what = _Playing(e, e.mediaTitle, const []);
    unawaited(_fillQueue(what, e.mediaTitle));
    return _play(what, false);
  }

  /// The list of episodes can take minutes to arrive, and is only needed for
  /// "Next episode".
  Future<void> _fillQueue(_Playing what, MediaTitle series) async {
    try {
      final all = await details(series);
      what.queue = [for (final s in all.seasons) ...s.episodes];
      notifyListeners();
    } on Object {
      // Without the list it can be watched anyway.
    }
  }

  /// Throws [XtreamException] if the address cannot be composed.
  Future<void> _play(_Playing what, bool fromStart) async {
    final e = what.entry;
    final src = _need(e.sourceId);
    final url = await library.backend.run(_url(src, e.kind, e.id, e.format));
    final node = _node(src, e, url);
    // Whoever rewatches the same entry reopens it: where it was is saved.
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

  /// The episode before or after the one being watched.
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
      debugPrint(
        tr('Episode cannot be opened: $e', 'Episodio non apribile: $e'),
      );
    }
  }

  // ---------------------------------------------- position, resume, end

  /// Entry to start from the beginning, even if it was halfway.
  ChannelKey? _fromStart;
  ChannelKey? _watching;
  PlaybackState _state = PlaybackState.idle;

  /// Grows at every opening; [_ready] = the position is the real one (resuming
  /// has already happened).
  int _session = 0;
  bool _ready = false;
  Timer? _tick;
  Timeline? _line;

  /// Saved point of this opening, until playback gets there: meanwhile nothing
  /// is written over it, nor does the film count as finished.
  Duration? _wanted;
  bool _sought = false;
  Duration? _waitingAt;

  /// Where it was at the last but one reopening after a drop: without progress
  /// there is no point insisting.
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
    _wanted = null;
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
    _wanted = target > const Duration(seconds: 10) ? target : null;
    _sought = false;
    _waitingAt = null;
    // Right after opening, the file may not know its duration yet.
    for (var i = 0; _wanted != null && i < 40; i++) {
      final line = await playback.engine.timeline();
      if (session != _session) return;
      if (line != null && await _arrived(line)) break;
      await Future<void>.delayed(seekRetry);
      if (session != _session) return;
    }
    if (session != _session || _disposed) return;
    _ready = true;
    _tick = Timer.periodic(tick, (_) => unawaited(_sample()));
  }

  /// Is playback at the saved point? If not it goes there, as soon as that is
  /// possible and only once: later it is up to whoever is watching.
  Future<bool> _arrived(Timeline line) async {
    final wanted = _wanted;
    if (wanted == null) return true;
    if (line.live) return false;
    final at = line.position, before = _waitingAt;
    if (!_sought) {
      if (line.end <= wanted) return false;
      _sought = true;
      await playback.engine.seekTo(wanted - const Duration(seconds: 3));
      return false;
    }
    _waitingAt = at;
    // A jump that is not ours was made by hand.
    if (at < wanted - const Duration(seconds: 10) &&
        (before == null || (at - before).abs() < tick * 3)) {
      return false;
    }
    _wanted = null;
    return true;
  }

  /// A short clip in place of the film ("too many connections") says nothing
  /// about the film.
  static bool _isNotice(Duration total, Duration? known) =>
      known != null && total < const Duration(minutes: 10) && total * 2 < known;

  /// Reads the point reached and remembers it.
  Future<void> _sample() async {
    final p = _playing;
    if (p == null || !_ready) return;
    final session = _session;
    final line = await playback.engine.timeline();
    if (line == null || line.live || session != _session) return;
    final total = line.end, at = line.position;
    final old = _shelf.entries[p.entry.key];
    if (_isNotice(total, old?.duration ?? p.entry.duration)) return;
    // The saved point is past the end: it was another copy of the film.
    if (_wanted case final w? when total <= w) _wanted = null;
    if (!await _arrived(line) || session != _session) return;
    _line = line;
    if (total <= Duration.zero) return;
    if (at.inMilliseconds >= total.inMilliseconds * 0.95) {
      if (old?.watched != true) _finish(p, total);
      return;
    }
    // Whoever rewatches from the start something already seen does not lose the
    // mark right away.
    if (at < Duration(seconds: old?.watched ?? false ? 60 : 10)) return;
    if (old != null && !old.watched && (old.position - at).abs() < tick ~/ 2) {
      return; // paused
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
      // The next one appears in "Continue watching".
      final e = episodeEntry(series, next);
      if (!e.watched) {
        _shelf.entries[e.key] = e.copyWith(
          at: now.add(const Duration(milliseconds: 1)),
        );
      }
    }
    _changed();
  }

  /// End of the file: really at the end, or the connection dropped earlier.
  Future<void> _onEnded() async {
    final p = _playing;
    if (p == null || playback.state != PlaybackState.playing) return;
    final line = _line;
    if (line == null || _wanted != null) {
      // It ended before getting anywhere: that is not the end of the film.
      playback.showInfo();
      return;
    }
    final left = line.end - line.position;
    final short = left > line.end * 0.05 && left > tick * 6;
    if (!short) {
      if (_shelf.entries[p.entry.key]?.watched != true) {
        _finish(p, line.end);
      }
      playback.showInfo();
      return;
    }
    if (_droppedAt case final d? when line.position - d < tick * 6) {
      return playback.dropped();
    }
    _droppedAt = line.position;
    await playback.reopen(); // and it resumes from where it was
  }

  // ------------------------------------------------------------------- saving

  Future<void> _saving = Future.value();
  Timer? _later;

  void _changed() {
    notifyListeners();
    _sendSoon();
    _saveLater();
  }

  void _saveLater() {
    if (file == null || _disposed) return;
    // While watching it changes every few seconds: write less often.
    _later ??= Timer(const Duration(seconds: 15), () {
      _later = null;
      _saving = _saving.then((_) => _save());
    });
  }

  /// Writes right away, with the current position (exit, backup).
  Future<void> flush() async {
    await _sample();
    _later?.cancel();
    _later = null;
    await (_saving = _saving.then((_) => _save()));
  }

  Future<void> _save() async {
    final f = file;
    if (f == null) return;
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
      // Not saved: it holds for this session.
    }
  }

  /// Users seen in this session.
  final _users = <String>{};

  void _onSettings() {
    // What a user had goes away with them. Not that of users never seen: the
    // settings may have been lost, and they with them.
    final users = {for (final u in settings.users) u.id};
    _shelves.removeWhere((id, _) => _users.contains(id) && !users.contains(id));
    _users.addAll(users);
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
