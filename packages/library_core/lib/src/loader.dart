// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'adaptive.dart';
import 'credentials.dart';
import 'foreign_list.dart';
import 'model.dart';
import 'redact.dart';
import 'source.dart';
import 'store.dart';
import 'xtream.dart';
import 'youtube_feed.dart';

/// Where the playlist returned by [PlaylistLoader.load] comes from.
enum LoadOrigin {
  /// Downloaded now (new content or first download).
  downloaded,

  /// The server answered `304`: cached copy, still valid.
  notModified,

  /// Read from the local file.
  file,

  /// Source unreachable or not valid: the **last valid copy** in the cache is
  /// used. The error is in [SourceLoad.error].
  cache,
}

/// Result of loading a source.
final class SourceLoad {
  const SourceLoad(this.playlist, this.origin, {this.error});

  final LoadedPlaylist playlist;
  final LoadOrigin origin;

  /// Error that made it fall back on the cache (only with [LoadOrigin.cache]).
  final Object? error;

  PlaylistSource get source => playlist.source;
  bool get isFallback => origin == LoadOrigin.cache;
}

/// Source impossible to load and without a valid copy in the cache.
final class SourceLoadException implements Exception {
  const SourceLoadException(this.sourceId, this.cause);

  final String sourceId;
  final Object cause;

  @override
  String toString() => 'SourceLoadException($sourceId): $cause';
}

/// HTTP response other than 200/304. The URL already has its credentials
/// removed.
final class PlaylistHttpException implements IOException {
  const PlaylistHttpException(this.statusCode, this.safeUrl);

  final int statusCode;
  final String safeUrl;

  /// `401`/`403`: wrong or expired credentials (the interface asks for them
  /// again).
  bool get isAuthError =>
      statusCode == HttpStatus.unauthorized ||
      statusCode == HttpStatus.forbidden;

  @override
  String toString() => 'HTTP $statusCode for $safeUrl';
}

/// The address uses placeholders (`{{password}}`…) the keychain does not have.
final class MissingCredentialsException implements Exception {
  const MissingCredentialsException(this.names);

  final Set<String> names;

  @override
  String toString() => tr(
    'Missing credentials: ${names.join(', ')}',
    'Credenziali mancanti: ${names.join(', ')}',
  );
}

/// Content received that is not a usable playlist (HTML error page, empty
/// response, expired subscription…). It does not replace the good copy.
final class InvalidPlaylistException implements Exception {
  const InvalidPlaylistException(this.message);

  final String message;

  @override
  String toString() =>
      tr('Invalid playlist: $message', 'Playlist non valida: $message');
}

/// Adds headers to a request (credentials from the keychain, custom headers).
/// Called before sending.
typedef RequestDecorator = FutureOr<void> Function(
  PlaylistSource source,
  HttpClientRequest request,
);

/// What is needed from a response, http or ftp.
typedef _Response = ({
  int status,
  String? etag,
  String? lastModified,
  Duration? fresh,
  Stream<List<int>> body,
});

/// Reads the library's sources, local files or remote links.
///
/// - **URL:** conditional download (`ETag` / `Last-Modified`): with `304`
///   nothing is downloaded. The new content is first written to a temporary
///   file, checked to be a real playlist, and only then replaces the cached
///   copy (atomic rename).
/// - **File:** read from disk; [hasChanged] compares modification date and size
///   with the last read (it also works on NAS and bind mounts, where filesystem
///   notifications often do not arrive).
/// - **Last valid copy:** if the source does not answer, answers badly or sends
///   something that is not a playlist, the cached copy is used and the error
///   ends up in the source's state (without credentials).
///
/// The cache is in [cacheDir] (usually `DataDir.cache/playlists`).
final class PlaylistLoader {
  PlaylistLoader({
    required this.store,
    required this.cacheDir,
    HttpClient? client,
    this.idleTimeout = const Duration(seconds: 60),
    this.maxTime = const Duration(minutes: 10),
    this.maxBytes = 256 * 1024 * 1024,
    this.userAgent,
    this.decorate,
    this.credentials,
    this.adaptive = const AdaptiveRefresh(),
    DateTime Function()? clock,
  }) : _client = client ?? NetworkOptions.client(),
       _ownsClient = client == null,
       _now = clock ?? (() => DateTime.now().toUtc());

  final LibraryStore store;
  final String cacheDir;

  /// Maximum time without receiving bytes before giving up the download.
  final Duration idleTimeout;

  /// Maximum time for a whole download.
  final Duration maxTime;

  /// Maximum size accepted for a playlist.
  final int maxBytes;

  /// Default User-Agent (the source can have its own); `null` = that of the
  /// network preferences.
  final String? userAgent;
  final RequestDecorator? decorate;

  /// Keychain the credentials of URL sources are read from. In the saved
  /// `location` secrets are `{{name}}` placeholders (see [extractCredentials]);
  /// they are replaced here only for the request.
  final CredentialVault? credentials;

  /// Rules of the adaptive update.
  final AdaptiveRefresh adaptive;

  final HttpClient _client;
  final bool _ownsClient;
  final DateTime Function() _now;

  /// Loads the source. With [force] the download is not conditional. Throws
  /// [SourceLoadException] only if there is not even a cached copy.
  Future<SourceLoad> load(PlaylistSource source, {bool force = false}) =>
      NetworkOptions.via([
        RouteTarget.source(source.id),
      ], () => _load(source, force));

  Future<SourceLoad> _load(PlaylistSource source, bool force) async {
    if (source.kind == SourceKind.derived) {
      throw ArgumentError('Derived playlists are built from their parents');
    }
    SourceCredentials? creds;
    try {
      if (source.kind == SourceKind.url) {
        creds = await credentials?.read(source.id);
      }
      return switch (source.kind) {
        SourceKind.url => await _loadUrl(source, force, creds),
        SourceKind.file => await _loadFile(source),
        SourceKind.derived => throw StateError('derivata'),
      };
    } catch (e) {
      if (_aborted) throw SourceLoadException(source.id, '$e');
      return _fallback(source, e, creds);
    }
  }

  /// The last copy kept on disk, without touching network, keychain or the
  /// source's state (`null`: there is none, or it belongs to another address).
  LoadedPlaylist? cached(PlaylistSource source) {
    if (source.kind == SourceKind.url &&
        store.sourceStatus(source.id)?.fetchedUrl != source.location) {
      return null;
    }
    try {
      final cache = _cacheFile(source.id);
      if (!cache.existsSync()) return null;
      return LoadedPlaylist(source, M3uDocument.parse(cache.readAsBytesSync()));
    } on FileSystemException {
      return null; // Unreadable: the normal round will say so.
    }
  }

  /// Loads all enabled sources in parallel, in the given order. One source's
  /// errors do not stop the others.
  Future<List<({PlaylistSource source, SourceLoad? load, Object? error})>>
  loadAll(Iterable<PlaylistSource> sources, {bool force = false}) =>
      Future.wait([
        for (final s in sources.where(
          (s) => s.enabled && s.kind != SourceKind.derived,
        ))
          load(s, force: force).then(
            (l) => (source: s, load: l, error: null),
            onError: (Object e) => (source: s, load: null, error: e),
          ),
      ]);

  /// True if the source should be reloaded:
  /// - file: modification date or size different from the last read;
  /// - URL: never checked, or the update interval has passed (without an
  ///   interval: only on request).
  Future<bool> hasChanged(PlaylistSource source) async {
    if (source.kind != SourceKind.file) return mayHaveChanged(source);
    // Without blocking: a folder on a NAS that is off can take minutes.
    final stat = await File(source.location).stat().timeout(idleTimeout);
    final st = store.sourceStatus(source.id);
    if (stat.type == FileSystemEntityType.notFound) return st?.fileSize != null;
    return st == null ||
        st.fileSize != stat.size ||
        st.fileModified?.millisecondsSinceEpoch !=
            stat.modified.toUtc().millisecondsSinceEpoch;
  }

  /// [hasChanged] without touching the disk: of a file it is always `true`.
  bool mayHaveChanged(PlaylistSource source) {
    switch (source.kind) {
      case SourceKind.file:
        return true;
      case SourceKind.url:
        final st = store.sourceStatus(source.id);
        final checked = st?.checkedAt;
        if (checked == null || st?.fetchedUrl != source.location) return true;
        final every = currentInterval(source);
        return every != null && !_now().isBefore(checked.add(every));
      case SourceKind.derived:
        return false;
    }
  }

  /// Interval that applies now to a link source: the learned one if the update
  /// is adaptive, otherwise the chosen one. `null` = manual.
  Duration? currentInterval(PlaylistSource source) {
    final every = source.refreshInterval;
    if (every == null || source.kind != SourceKind.url) return every;
    return NetworkOptions.interval(
      source.location,
      source.adaptive
          ? adaptive.effective(
              every,
              store.sourceStatus(source.id)?.nextInterval,
            )
          : every,
    );
  }

  /// When the next automatic check is expected (`null` if manual or a local
  /// file, which is checked continuously).
  DateTime? nextCheckAt(PlaylistSource source) {
    final every = currentInterval(source);
    if (every == null || source.kind != SourceKind.url) return null;
    final checked = store.sourceStatus(source.id)?.checkedAt;
    return checked?.add(every);
  }

  Duration? _learn(
    PlaylistSource source,
    SourceStatus? prev, {
    required bool changed,
    required Duration? fresh,
  }) {
    final every = source.refreshInterval;
    if (every == null || !source.adaptive) return prev?.nextInterval;
    return adaptive.next(
      base: every,
      current: prev?.nextInterval,
      changed: changed,
      serverFresh: fresh,
    );
  }

  static bool _equalBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Forgets the cached copy of a source (e.g. after deletion).
  void forget(String sourceId) {
    final f = _cacheFile(sourceId);
    if (f.existsSync()) f.deleteSync();
  }

  /// Gives up the downloads in progress, which fail without leaving an error in
  /// the sources' state: for closing. Nothing can be downloaded afterwards.
  void abort() {
    _aborted = true;
    if (_ownsClient) _client.close(force: true);
  }

  bool _aborted = false;

  /// Closes the HTTP client, if created by this object.
  void close() {
    if (_ownsClient) _client.close();
  }

  // ------------------------------------------------------------------ URL

  Future<SourceLoad> _loadUrl(
    PlaylistSource source,
    bool force,
    SourceCredentials? creds,
  ) async {
    final c = creds ?? const SourceCredentials();
    final missing = c.missingFor(source.location);
    if (missing.isNotEmpty) throw MissingCredentialsException(missing);
    final url = Uri.parse(c.expand(source.location));
    final safe = redactUrl(source.location);
    final prev = store.sourceStatus(source.id);
    final cache = _cacheFile(source.id);
    final conditional =
        !force && cache.existsSync() && prev?.fetchedUrl == source.location;

    final now = _now();
    final response = isFtp(url)
        ? await _requestFtp(
            url,
            c.headersFor(source.location),
            conditional ? prev?.etag : null,
          )
        : YoutubeChannel.isLink('$url')
        ? await _requestYoutube(source, url)
        : XtreamLogin.isApi(url)
        ? await _requestXtream(source, url, c, now)
        : await _requestHttp(source, url, c, conditional ? prev : null, now);
    final (:etag, :lastModified, :fresh, :body, :status) = response;

    if (status == HttpStatus.notModified && conditional) {
      await body.drain<void>();
      final doc = M3uDocument.parse(await cache.readAsBytes());
      store.saveSourceStatus(
        source.id,
        SourceStatus(
          fetchedUrl: source.location,
          etag: etag ?? prev!.etag,
          lastModified: lastModified ?? prev!.lastModified,
          checkedAt: now,
          updatedAt: prev!.updatedAt,
          entries: doc.entries.length,
          nextInterval: _learn(source, prev, changed: false, fresh: fresh),
          unchanged: prev.unchanged + 1,
          serverFresh: fresh,
        ),
      );
      return SourceLoad(LoadedPlaylist(source, doc), LoadOrigin.notModified);
    }
    if (status != HttpStatus.ok) {
      await body.drain<void>();
      throw PlaylistHttpException(status, safe);
    }

    final (:doc, :data) = await _validate(await _read(body), url);
    // Same bytes as before (server without ETag/Last-Modified, or "Update
    // now"): it is not a change, neither for the date nor for the adaptive
    // update.
    final same =
        prev?.fetchedUrl == source.location &&
        cache.existsSync() &&
        _equalBytes(await cache.readAsBytes(), data);
    if (!same) await _writeCache(source.id, data);
    store.saveSourceStatus(
      source.id,
      SourceStatus(
        fetchedUrl: source.location,
        etag: etag,
        lastModified: lastModified,
        checkedAt: now,
        updatedAt: same ? prev!.updatedAt : now,
        entries: doc.entries.length,
        nextInterval: prev?.checkedAt == null
            ? null
            : _learn(source, prev, changed: !same, fresh: fresh),
        unchanged: same ? prev!.unchanged + 1 : 0,
        serverFresh: fresh,
      ),
    );
    return SourceLoad(LoadedPlaylist(source, doc), LoadOrigin.downloaded);
  }

  Future<Uint8List> _read(Stream<List<int>> body) async {
    final bytes = BytesBuilder(copy: false);
    final since = Stopwatch()..start();
    await for (final chunk in body.timeout(idleTimeout)) {
      // A few bytes now and then never trigger [idleTimeout].
      if (since.elapsed > maxTime) throw TimeoutException(null, maxTime);
      bytes.add(chunk);
      if (bytes.length > maxBytes) {
        throw InvalidPlaylistException(
          tr('larger than $maxBytes bytes', 'più grande di $maxBytes byte'),
        );
      }
    }
    return bytes.takeBytes();
  }

  /// Xtream Codes account: the API's responses become an M3U playlist, which
  /// from here on is a playlist like the others.
  Future<_Response> _requestXtream(
    PlaylistSource source,
    Uri url,
    SourceCredentials c,
    DateTime now,
  ) async {
    final login = XtreamLogin.fromLink(url.toString())!;
    Future<Uint8List> get(Uri uri) async {
      final r = await _requestHttp(source, uri, c, null, now);
      if (r.status != HttpStatus.ok) {
        await r.body.drain<void>();
        throw PlaylistHttpException(r.status, redactUrl(source.location));
      }
      return _read(r.body);
    }

    // One at a time: many accounts allow a single connection.
    final account = XtreamAccount.parse(await get(url));
    final text = login.playlist(
      account,
      categories: await get(login.action('get_live_categories')),
      streams: await get(login.action('get_live_streams')),
    );
    return (
      status: HttpStatus.ok,
      etag: null,
      lastModified: null,
      fresh: null,
      body: Stream.value(utf8.encode(text)),
    );
  }

  /// A YouTube channel: its live stream and latest videos become a playlist.
  Future<_Response> _requestYoutube(PlaylistSource source, Uri url) async {
    final channel = await YoutubeChannel.read('$url', name: source.name);
    return (
      status: HttpStatus.ok,
      etag: null,
      lastModified: null,
      fresh: null,
      body: Stream.value(utf8.encode(channel.toM3u())),
    );
  }

  /// Response to an http(s) request, conditional if [prev] is known.
  Future<_Response> _requestHttp(
    PlaylistSource source,
    Uri url,
    SourceCredentials c,
    SourceStatus? prev,
    DateTime now,
  ) async {
    final network = NetworkOptions.current;
    if (_ownsClient) _client.connectionTimeout = network.timeout;
    final request = await _client.getUrl(url);
    request.headers.set(
      HttpHeaders.userAgentHeader,
      source.userAgent ?? userAgent ?? network.userAgent,
    );
    if (prev != null) {
      if (prev.etag case final etag?) {
        request.headers.set(HttpHeaders.ifNoneMatchHeader, etag);
      }
      if (prev.lastModified case final lm?) {
        request.headers.set(HttpHeaders.ifModifiedSinceHeader, lm);
      }
    }
    c.headersFor(source.location).forEach(request.headers.set);
    await decorate?.call(source, request);
    final response = await request.answer(idleTimeout);
    return (
      status: response.statusCode,
      etag: response.headers.first(HttpHeaders.etagHeader),
      lastModified: response.headers.first(HttpHeaders.lastModifiedHeader),
      body: response,
      fresh: serverFreshness(
        cacheControl: response.headers.joined(HttpHeaders.cacheControlHeader),
        expires: response.headers.first(HttpHeaders.expiresHeader),
        date: response.headers.first(HttpHeaders.dateHeader),
        now: now,
      ),
    );
  }

  Future<_Response> _requestFtp(
    Uri url,
    Map<String, String> headers,
    String? tag,
  ) async {
    final file = await ftpGet(
      url,
      headers: headers,
      knownTag: tag,
      timeout: NetworkOptions.current.timeout,
    );
    return (
      status: file.body == null ? HttpStatus.notModified : HttpStatus.ok,
      etag: file.tag,
      lastModified: null,
      fresh: null,
      body: file.body ?? const Stream<List<int>>.empty(),
    );
  }

  // ---------------------------------------------------------------- files

  Future<SourceLoad> _loadFile(PlaylistSource source) async {
    final file = File(source.location);
    final stat = await file.stat().timeout(idleTimeout);
    if (stat.type == FileSystemEntityType.notFound) {
      throw FileSystemException(
        tr('File not found', 'File non trovato'),
        source.location,
      );
    }
    if (stat.size > maxBytes) {
      throw InvalidPlaylistException(
        tr('larger than $maxBytes bytes', 'più grande di $maxBytes byte'),
      );
    }
    final (:doc, :data) = await _validate(
      await file.readAsBytes().timeout(maxTime),
      file.absolute.uri,
    );
    final prev = store.sourceStatus(source.id);
    final modified = stat.modified.toUtc();
    final changed =
        prev == null ||
        prev.fileSize != stat.size ||
        prev.fileModified?.millisecondsSinceEpoch !=
            modified.millisecondsSinceEpoch;
    final cache = _cacheFile(source.id);
    // The copy is needed if the file disappears (e.g. NAS switched off).
    if (changed || !cache.existsSync()) await _writeCache(source.id, data);
    final now = _now();
    store.saveSourceStatus(
      source.id,
      SourceStatus(
        fileModified: modified,
        fileSize: stat.size,
        checkedAt: now,
        updatedAt: changed ? now : prev.updatedAt,
        entries: doc.entries.length,
      ),
    );
    return SourceLoad(LoadedPlaylist(source, doc), LoadOrigin.file);
  }

  // ---------------------------------------------------------------- shared

  /// A playlist is valid if it has at least one entry: an empty response, an
  /// HTML page or a sentence such as `Account expired` must never take the place
  /// of the good copy. Compressed lists (`.m3u.gz`) are opened, JSON and XML ones
  /// become M3U ([ForeignList]); [data] are the bytes to keep.
  Future<({M3uDocument doc, List<int> data})> _validate(
    List<int> data,
    Uri base,
  ) async {
    if (data.length > 2 && data[0] == 0x1f && data[1] == 0x8b) {
      data = await _read(Stream.value(data).transform(gzip.decoder));
    }
    if (data.isEmpty) {
      throw InvalidPlaylistException(tr('empty content', 'contenuto vuoto'));
    }
    // The M3U parser is tolerant: it would take the lines of an HTML page for
    // addresses. A playlist never starts with `<`.
    final String? converted;
    try {
      converted = ForeignList.toM3u(data, base: base);
    } on FormatException catch (e) {
      throw InvalidPlaylistException(e.message);
    }
    final bytes = converted == null ? data : utf8.encode(converted);
    final doc = M3uDocument.parse(bytes);
    if (!doc.entries.any(_looksReal)) {
      throw InvalidPlaylistException(tr('no channels', 'nessun canale'));
    }
    return (doc: doc, data: bytes);
  }

  /// A channel has its `#EXTINF`, or at least an address: to the parser any line
  /// of text is one.
  static bool _looksReal(M3uEntry e) =>
      e.extinfLine != null || _address.hasMatch(e.url.trim());

  /// `http://…`, `udp://@…`, or the path of a file with its extension.
  static final _address = RegExp(
    r'^[a-z][a-z0-9+.-]*://\S|^[^<>]*[^\s<>]\.[a-z0-9]{2,4}$',
    caseSensitive: false,
  );

  SourceLoad _fallback(
    PlaylistSource source,
    Object error,
    SourceCredentials? creds,
  ) {
    final message = _describe(error, source, creds);
    final prev = store.sourceStatus(source.id);
    final now = _now();
    store.saveSourceStatus(
      source.id,
      (prev ?? const SourceStatus()).withError(message, now),
    );
    final cache = _cacheFile(source.id);
    if (!cache.existsSync()) throw SourceLoadException(source.id, message);
    final doc = M3uDocument.parse(cache.readAsBytesSync());
    return SourceLoad(
      LoadedPlaylist(source, doc),
      LoadOrigin.cache,
      error: message,
    );
  }

  /// Error message without credentials (the full URL never appears).
  String _describe(Object e, PlaylistSource s, SourceCredentials? creds) {
    final text = switch (e) {
      PlaylistHttpException() ||
      FtpException() ||
      XtreamException() ||
      YoutubeException() ||
      InvalidPlaylistException() ||
      MissingCredentialsException() => e.toString(),
      TimeoutException(:final duration) when duration == maxTime => tr(
        'Not downloaded within ${maxTime.inMinutes} minutes',
        'Non scaricata entro ${maxTime.inMinutes} minuti',
      ),
      TimeoutException() => tr(
        'No data for ${idleTimeout.inSeconds} s',
        'Nessun dato per ${idleTimeout.inSeconds} s',
      ),
      SocketException(:final message, :final osError) => tr(
        'Network: ${osError?.message ?? message}',
        'Rete: ${osError?.message ?? message}',
      ),
      // On Windows a refused connection can arrive like this.
      OSError(:final message) => tr('Network: $message', 'Rete: $message'),
      HandshakeException() => tr(
        'TLS/certificate error',
        'Errore TLS/certificato',
      ),
      HttpException(:final message) => 'HTTP: $message',
      FileSystemException(:final message, :final osError) =>
        'File: ${osError?.message ?? message}',
      FormatException() => tr('Invalid address', 'Indirizzo non valido'),
      _ => e.runtimeType.toString(),
    };
    // Last defence: no piece of the original address in the message.
    final out = s.kind == SourceKind.url && s.location.isNotEmpty
        ? text.replaceAll(s.location, redactUrl(s.location))
        : text;
    // …nor the secret values, wherever they appear (in Xtream paths too).
    return creds?.redact(out) ?? out;
  }

  File _cacheFile(String sourceId) =>
      File('$cacheDir/${_safeName(sourceId)}.m3u');

  Future<void> _writeCache(String sourceId, List<int> data) async {
    final target = _cacheFile(sourceId);
    await target.parent.create(recursive: true);
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(data, flush: true);
    await tmp.rename(target.path);
  }

  /// Safe file name on every system; "strange" ids become hexadecimal.
  static String _safeName(String id) =>
      RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(id) && !isReservedFileName(id)
      ? id
      : '~${utf8.encode(id).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
}
