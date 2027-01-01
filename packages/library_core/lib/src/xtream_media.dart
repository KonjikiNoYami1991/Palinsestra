// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'credentials.dart';
import 'model.dart';
import 'source.dart';
import 'xtream.dart';
import 'xtream_catalog.dart';

/// Films and series of Xtream Codes logins: downloads the catalogue, reads its
/// pages and builds the addresses to watch.
///
/// Every error becomes an [XtreamException] without addresses or credentials.
final class XtreamMedia {
  XtreamMedia(this._vault, {this.path});

  final CredentialVault _vault;

  /// Database of the catalogue (`null` = in memory).
  final String? path;

  /// Opened only if needed: many people have no Xtream Codes login.
  XtreamCatalog get catalog => _catalog ??= switch (path) {
    final p? => openOrRepair<XtreamCatalog>(
      p,
      () => XtreamCatalog.open(p),
      log: stderr.writeln,
    ),
    _ => XtreamCatalog.inMemory(),
  };
  XtreamCatalog? _catalog;

  final _loading = <String, Future<void>>{};
  final _details = <String, MediaDetails>{};

  static const _maxList = 256 * 1024 * 1024;
  static const _maxDetails = 16 * 1024 * 1024;

  void close() {
    _catalog?.close();
    _catalog = null;
  }

  void forget(String sourceId) {
    _details.removeWhere((k, _) => k.startsWith('$sourceId/'));
    // Even without an open catalogue there may be a file to clean up.
    if (_catalog == null && !(path != null && File(path!).existsSync())) {
      return;
    }
    catalog.forget(sourceId);
  }

  /// Downloads the list of films and series. If something goes wrong the
  /// previous catalogue stays.
  Future<void> refresh(PlaylistSource source) => _loading[source.id] ??=
      _guard(source, (login, client) async {
        // One request at a time: many logins allow a single connection.
        Future<TransferableTypedData> get(String action) async =>
            TransferableTypedData.fromList([
              await _get(client, source, login.action(action), _maxList),
            ]);
        final parts = [
          await get('get_vod_categories'),
          await get('get_vod_streams'),
          await get('get_series_categories'),
          await get('get_series'),
        ];
        final now = DateTime.now();
        if (path case final p?) {
          // Tens of MB to read: in a separate isolate, so guide and channels
          // keep responding.
          await _store(p, source.id, parts, now);
        } else {
          catalog.replace(source.id, _lists(parts), now);
        }
        _details.removeWhere((k, _) => k.startsWith('${source.id}/'));
      }).whenComplete(() {
        // With `=>` it would wait for the removed future, that is for itself.
        _loading.remove(source.id);
      });

  static Future<void> _store(
    String path,
    String id,
    List<TransferableTypedData> parts,
    DateTime at,
  ) => Isolate.run(() {
    final catalog = XtreamCatalog.open(path);
    try {
      catalog.replace(id, _lists(parts), at);
    } finally {
      catalog.close();
    }
  });

  static List<MediaList> _lists(List<TransferableTypedData> parts) {
    final [movieGroups, movies, seriesGroups, series] = [
      for (final p in parts) p.materialize().asUint8List(),
    ];
    return [
      (kind: MediaKind.movie, categories: movieGroups, titles: movies),
      (kind: MediaKind.series, categories: seriesGroups, titles: series),
    ];
  }

  /// The page of a film, or of a series with seasons and episodes.
  Future<MediaDetails> details(
    PlaylistSource source,
    MediaKind kind,
    int id,
  ) async {
    final key = '${source.id}/${kind.name}/$id';
    if (_details[key] case final d?) return d;
    final series = kind == MediaKind.series;
    final body = await _guard(
      source,
      (login, client) => _get(
        client,
        source,
        series
            ? Uri.parse('${login.action('get_series_info')}&series_id=$id')
            : Uri.parse('${login.action('get_vod_info')}&vod_id=$id'),
        _maxDetails,
      ),
    );
    final details = parseDetails(body);
    if (_details.length >= 100) _details.remove(_details.keys.first);
    return _details[key] = details;
  }

  /// Address to watch, complete with credentials: never to be shown or saved.
  /// [kind] `series` = an episode.
  Future<String> streamUrl(
    PlaylistSource source,
    MediaKind kind,
    int id,
    String format,
  ) async {
    final login = await _login(source);
    return kind == MediaKind.series
        ? login.episodeUrl(id, format)
        : login.movieUrl(id, format);
  }

  Future<XtreamLogin> _login(PlaylistSource source) async {
    final c = await _vault.read(source.id) ?? const SourceCredentials();
    final link = c.missingFor(source.location).isEmpty
        ? c.expand(source.location)
        : '';
    final login = XtreamLogin.fromLink(link) ?? XtreamLogin.fromServer(link);
    if (login == null) {
      throw XtreamException(
        tr(
          'The login is missing: add it from the playlist manager',
          'Mancano le credenziali: aggiungile dal gestore delle playlist',
        ),
      );
    }
    return login;
  }

  Future<T> _guard<T>(
    PlaylistSource source,
    Future<T> Function(XtreamLogin login, HttpClient client) body,
  ) => NetworkOptions.via([RouteTarget.source(source.id)], () async {
    final login = await _login(source);
    final client = NetworkOptions.client();
    try {
      return await body(login, client);
    } on XtreamException {
      rethrow;
    } on TimeoutException {
      throw XtreamException(
        tr(
          'The server does not answer in time',
          'Il server non risponde in tempo',
        ),
      );
    } on HandshakeException {
      throw XtreamException(
        tr(
          'Invalid HTTPS certificate of the server',
          'Certificato HTTPS del server non valido',
        ),
      );
    } on Object catch (e) {
      if (e is! IOException && e is! OSError) {
        throw XtreamException(
          tr(
            'Invalid answer from the server',
            'Risposta del server non valida',
          ),
        );
      }
      throw XtreamException(
        tr('Server unreachable', 'Server non raggiungibile'),
      );
    } finally {
      client.close(force: true);
    }
  });

  static Future<Uint8List> _get(
    HttpClient client,
    PlaylistSource source,
    Uri uri,
    int max,
  ) async {
    final request = await client.getUrl(uri);
    request.headers.set(
      HttpHeaders.userAgentHeader,
      source.userAgent ?? NetworkOptions.current.userAgent,
    );
    // Preparing a large catalogue can take the server a while.
    final response = await request.close().timeout(const Duration(minutes: 2));
    if (response.statusCode != HttpStatus.ok) {
      throw XtreamException(
        tr(
          'The server answers with an error: HTTP ${response.statusCode}',
          'Il server risponde con un errore: HTTP ${response.statusCode}',
        ),
      );
    }
    final out = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 60))) {
      out.add(chunk);
      if (out.length > max) {
        throw XtreamException(
          tr(
            'The server\'s answer is too large',
            'Risposta del server troppo grande',
          ),
        );
      }
    }
    return out.takeBytes();
  }

  /// Reads the response of `get_vod_info` or `get_series_info`. Whoever has no
  /// information sends an empty list instead of the object.
  static MediaDetails parseDetails(List<int> body) {
    final data = xtreamJson(body);
    if (data is! Map) {
      if (data is List && data.isEmpty) return const MediaDetails();
      throw XtreamException(
        tr(
          'Details not available on this server',
          'Scheda non disponibile su questo server',
        ),
      );
    }
    Map<Object?, Object?> map(Object? v) => v is Map ? v : const {};
    final info = map(data['info']);
    return MediaDetails(
      plot: xtreamText(info['plot']) ?? xtreamText(info['description']),
      genre: xtreamText(info['genre']),
      cast: xtreamText(info['cast']) ?? xtreamText(info['actors']),
      director: xtreamText(info['director']),
      released: _released(info),
      duration: _duration(info),
      poster:
          xtreamImage(info['movie_image']) ??
          xtreamImage(info['cover_big']) ??
          xtreamImage(info['cover']),
      format: xtreamText(map(data['movie_data'])['container_extension']),
      seasons: _seasons(data),
    );
  }

  static String? _released(Map<Object?, Object?> info) =>
      xtreamText(info['releasedate']) ??
      xtreamText(info['releaseDate']) ??
      xtreamText(info['release_date']) ??
      xtreamText(info['air_date']);

  /// `duration_secs`, or `duration` as `01:32:05`.
  static Duration? _duration(Map<Object?, Object?> info) {
    final secs = xtreamInt(info['duration_secs']) ?? 0;
    if (secs > 0) return Duration(seconds: secs);
    final m = RegExp(r'^(\d{1,2}):(\d\d):(\d\d)$')
        .firstMatch('${info['duration']}');
    if (m == null) return null;
    final d = Duration(
      hours: int.parse(m[1]!),
      minutes: int.parse(m[2]!),
      seconds: int.parse(m[3]!),
    );
    return d > Duration.zero ? d : null;
  }

  static List<MediaSeason> _seasons(Map<Object?, Object?> data) {
    final names = <int, String>{
      if (data['seasons'] case final List<Object?> list)
        for (final s in list.whereType<Map<Object?, Object?>>())
          ?xtreamInt(s['season_number']): ?xtreamText(s['name']),
    };
    // Usually an object {"1": […]}; some servers send a list of lists, or all
    // the episodes in a row.
    final raw = data['episodes'];
    final all = <(int?, Map<Object?, Object?>)>[];
    void add(int? season, Object? list) {
      for (final e in list is Map ? list.values : list as Iterable<Object?>) {
        if (e is Map) all.add((season, e));
        if (e is List) add(season, e);
      }
    }

    if (raw is Map) {
      for (final MapEntry(:key, :value) in raw.entries) {
        if (value is Map || value is List) add(xtreamInt(key), value);
      }
    } else if (raw is List) {
      add(null, raw);
    }
    final seasons = <int, List<MediaEpisode>>{};
    for (final (key, e) in all) {
      final id = xtreamInt(e['id']);
      if (id == null) continue;
      final season = key ?? xtreamInt(e['season']) ?? 1;
      final list = seasons.putIfAbsent(season, () => []);
      final info = e['info'] is Map
          ? e['info']! as Map<Object?, Object?>
          : const <Object?, Object?>{};
      final number = xtreamInt(e['episode_num']) ?? list.length + 1;
      list.add(
        MediaEpisode(
          id: id,
          season: season,
          number: number,
          title:
              xtreamText(e['title']) ??
              tr('Episode $number', 'Episodio $number'),
          plot: xtreamText(info['plot']),
          image: xtreamImage(info['movie_image']),
          duration: _duration(info),
          format: xtreamText(e['container_extension']) ?? '',
        ),
      );
    }
    return [
      for (final n in seasons.keys.toList()..sort())
        MediaSeason(
          n,
          names[n] ??
              (n == 0
                  ? tr('Specials', 'Speciali')
                  : tr('Season $n', 'Stagione $n')),
          seasons[n]!..sort((a, b) => a.number.compareTo(b.number)),
        ),
    ];
  }
}
