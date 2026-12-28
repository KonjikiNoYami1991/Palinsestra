// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/storage_core.dart';

import 'adaptive.dart';
import 'credentials.dart';
import 'foreign_list.dart';
import 'model.dart';
import 'redact.dart';
import 'source.dart';
import 'store.dart';
import 'xtream.dart';

/// Da dove arriva la playlist restituita da [PlaylistLoader.load].
enum LoadOrigin {
  /// Scaricata ora (contenuto nuovo o primo download).
  downloaded,

  /// Il server ha risposto `304`: copia in cache, ancora valida.
  notModified,

  /// Letta dal file locale.
  file,

  /// Sorgente non raggiungibile o non valida: si usa l'**ultima copia
  /// valida** in cache. L'errore è in [SourceLoad.error].
  cache,
}

/// Risultato del caricamento di una sorgente.
final class SourceLoad {
  const SourceLoad(this.playlist, this.origin, {this.error});

  final LoadedPlaylist playlist;
  final LoadOrigin origin;

  /// Errore che ha fatto ripiegare sulla cache (solo con [LoadOrigin.cache]).
  final Object? error;

  PlaylistSource get source => playlist.source;
  bool get isFallback => origin == LoadOrigin.cache;
}

/// Sorgente impossibile da caricare e senza una copia valida in cache.
final class SourceLoadException implements Exception {
  const SourceLoadException(this.sourceId, this.cause);

  final String sourceId;
  final Object cause;

  @override
  String toString() => 'SourceLoadException($sourceId): $cause';
}

/// Risposta HTTP diversa da 200/304. L'URL è già senza credenziali.
final class PlaylistHttpException implements IOException {
  const PlaylistHttpException(this.statusCode, this.safeUrl);

  final int statusCode;
  final String safeUrl;

  /// `401`/`403`: credenziali sbagliate o scadute (l'interfaccia le richiede).
  bool get isAuthError =>
      statusCode == HttpStatus.unauthorized ||
      statusCode == HttpStatus.forbidden;

  @override
  String toString() => 'HTTP $statusCode per $safeUrl';
}

/// L'indirizzo usa segnaposto (`{{password}}`…) che il portachiavi non ha.
final class MissingCredentialsException implements Exception {
  const MissingCredentialsException(this.names);

  final Set<String> names;

  @override
  String toString() => 'Credenziali mancanti: ${names.join(', ')}';
}

/// Contenuto ricevuto che non è una playlist usabile (pagina HTML d'errore,
/// risposta vuota, abbonamento scaduto…). Non sostituisce la copia buona.
final class InvalidPlaylistException implements Exception {
  const InvalidPlaylistException(this.message);

  final String message;

  @override
  String toString() => 'Playlist non valida: $message';
}

/// Aggiunge intestazioni a una richiesta (credenziali dal portachiavi,
/// header personalizzati). Chiamata prima dell'invio.
typedef RequestDecorator = FutureOr<void> Function(
  PlaylistSource source,
  HttpClientRequest request,
);

/// Quello che serve di una risposta, http o ftp.
typedef _Response = ({
  int status,
  String? etag,
  String? lastModified,
  Duration? fresh,
  Stream<List<int>> body,
});

/// Legge le sorgenti della libreria, file locali o link remoti.
///
/// - **URL:** download condizionale (`ETag` / `Last-Modified`): con `304`
///   non si scarica nulla. Il nuovo contenuto si scrive prima in un file
///   temporaneo, si controlla che sia una playlist vera e solo allora
///   sostituisce la copia in cache (rinomina atomica).
/// - **File:** letti dal disco; [hasChanged] confronta data di modifica e
///   dimensione con l'ultima lettura (funziona anche su NAS e bind mount,
///   dove le notifiche del filesystem spesso non arrivano).
/// - **Ultima copia valida:** se la sorgente non risponde, risponde male o
///   manda qualcosa che non è una playlist, si usa la copia in cache e
///   l'errore finisce nello stato della sorgente (senza credenziali).
///
/// La cache sta in [cacheDir] (di solito `DataDir.cache/playlists`).
final class PlaylistLoader {
  PlaylistLoader({
    required this.store,
    required this.cacheDir,
    HttpClient? client,
    this.idleTimeout = const Duration(seconds: 60),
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

  /// Tempo massimo senza ricevere byte prima di abbandonare il download.
  final Duration idleTimeout;

  /// Dimensione massima accettata per una playlist.
  final int maxBytes;

  /// User-Agent predefinito (la sorgente può averne uno suo); `null` = quello
  /// delle preferenze di rete.
  final String? userAgent;
  final RequestDecorator? decorate;

  /// Portachiavi da cui leggere le credenziali delle sorgenti URL. Nella
  /// `location` salvata i segreti sono segnaposto `{{nome}}` (vedi
  /// [extractCredentials]); qui vengono sostituiti solo per la richiesta.
  final CredentialVault? credentials;

  /// Regole dell'aggiornamento adattivo.
  final AdaptiveRefresh adaptive;

  final HttpClient _client;
  final bool _ownsClient;
  final DateTime Function() _now;

  /// Carica la sorgente. Con [force] il download non è condizionale.
  /// Lancia [SourceLoadException] solo se non c'è nemmeno una copia in cache.
  Future<SourceLoad> load(PlaylistSource source, {bool force = false}) =>
      NetworkOptions.via([
        RouteTarget.source(source.id),
      ], () => _load(source, force));

  Future<SourceLoad> _load(PlaylistSource source, bool force) async {
    if (source.kind == SourceKind.derived) {
      throw ArgumentError('Le playlist derivate si ricavano dalle madri');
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
      return _fallback(source, e, creds);
    }
  }

  /// Carica tutte le sorgenti abilitate in parallelo, nell'ordine dato.
  /// Gli errori di una sorgente non fermano le altre.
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

  /// Vero se conviene ricaricare la sorgente:
  /// - file: data di modifica o dimensione diverse dall'ultima lettura;
  /// - URL: mai controllata, o passato l'intervallo di aggiornamento
  ///   (senza intervallo: solo su richiesta).
  bool hasChanged(PlaylistSource source) {
    final st = store.sourceStatus(source.id);
    switch (source.kind) {
      case SourceKind.file:
        final f = File(source.location);
        if (!f.existsSync()) return st?.fileSize != null;
        final stat = f.statSync();
        return st == null ||
            st.fileSize != stat.size ||
            st.fileModified?.millisecondsSinceEpoch !=
                stat.modified.toUtc().millisecondsSinceEpoch;
      case SourceKind.url:
        final checked = st?.checkedAt;
        if (checked == null || st?.fetchedUrl != source.location) return true;
        final every = currentInterval(source);
        return every != null && !_now().isBefore(checked.add(every));
      case SourceKind.derived:
        return false;
    }
  }

  /// Intervallo che vale ora per una sorgente da link: quello imparato se
  /// l'aggiornamento è adattivo, altrimenti quello scelto. `null` = manuale.
  Duration? currentInterval(PlaylistSource source) {
    final every = source.refreshInterval;
    if (every == null || source.kind != SourceKind.url) return every;
    if (!source.adaptive) return every;
    return adaptive.effective(
      every,
      store.sourceStatus(source.id)?.nextInterval,
    );
  }

  /// Quando è previsto il prossimo controllo automatico (`null` se manuale o
  /// file locale, che si controlla di continuo).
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

  /// Dimentica la copia in cache di una sorgente (es. dopo l'eliminazione).
  void forget(String sourceId) {
    final f = _cacheFile(sourceId);
    if (f.existsSync()) f.deleteSync();
  }

  /// Chiude il client HTTP, se creato da questo oggetto.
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

    final (:doc, :data) = _validate(await _read(body), url);
    // Stessi byte di prima (server senza ETag/Last-Modified, o "Aggiorna
    // ora"): non è un cambiamento, né per la data né per l'adattivo.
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
    await for (final chunk in body.timeout(idleTimeout)) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) {
        throw InvalidPlaylistException('più grande di $maxBytes byte');
      }
    }
    return bytes.takeBytes();
  }

  /// Accesso Xtream Codes: le risposte dell'API diventano una playlist M3U,
  /// che da qui in poi è una playlist come le altre.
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

    // Una alla volta: molti accessi permettono una sola connessione.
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

  /// Risposta a una richiesta http(s), condizionale se si conosce [prev].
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
    final response = await request.close();
    return (
      status: response.statusCode,
      etag: response.headers.value(HttpHeaders.etagHeader),
      lastModified: response.headers.value(HttpHeaders.lastModifiedHeader),
      body: response,
      fresh: serverFreshness(
        cacheControl: response.headers.value(HttpHeaders.cacheControlHeader),
        expires: response.headers.value(HttpHeaders.expiresHeader),
        date: response.headers.value(HttpHeaders.dateHeader),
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

  // ----------------------------------------------------------------- file

  Future<SourceLoad> _loadFile(PlaylistSource source) async {
    final file = File(source.location);
    final stat = await file.stat();
    if (stat.type == FileSystemEntityType.notFound) {
      throw FileSystemException('File non trovato', source.location);
    }
    if (stat.size > maxBytes) {
      throw InvalidPlaylistException('più grande di $maxBytes byte');
    }
    final (:doc, :data) = _validate(
      await file.readAsBytes(),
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
    // La copia serve se il file sparisce (es. NAS spento).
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

  // ---------------------------------------------------------------- comuni

  /// Una playlist è valida se ha almeno una voce: una risposta vuota o una
  /// pagina HTML non deve mai prendere il posto della copia buona. Le liste
  /// JSON e XML diventano M3U ([ForeignList]); [data] sono i byte da tenere.
  ({M3uDocument doc, List<int> data}) _validate(List<int> data, Uri base) {
    if (data.isEmpty) throw const InvalidPlaylistException('contenuto vuoto');
    // Il parser M3U è tollerante: prenderebbe le righe di una pagina HTML
    // per indirizzi. Una playlist non inizia mai con `<`.
    final String? converted;
    try {
      converted = ForeignList.toM3u(data, base: base);
    } on FormatException catch (e) {
      throw InvalidPlaylistException(e.message);
    }
    final bytes = converted == null ? data : utf8.encode(converted);
    final doc = M3uDocument.parse(bytes);
    if (doc.entries.isEmpty) {
      throw const InvalidPlaylistException('nessun canale');
    }
    return (doc: doc, data: bytes);
  }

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

  /// Messaggio d'errore senza credenziali (l'URL completo non compare mai).
  String _describe(Object e, PlaylistSource s, SourceCredentials? creds) {
    final text = switch (e) {
      PlaylistHttpException() ||
      FtpException() ||
      XtreamException() ||
      InvalidPlaylistException() ||
      MissingCredentialsException() => e.toString(),
      TimeoutException() => 'Nessun dato per ${idleTimeout.inSeconds} s',
      SocketException(:final message, :final osError) =>
        'Rete: ${osError?.message ?? message}',
      // Su Windows un collegamento rifiutato può arrivare così.
      OSError(:final message) => 'Rete: $message',
      HandshakeException() => 'Errore TLS/certificato',
      HttpException(:final message) => 'HTTP: $message',
      FileSystemException(:final message, :final osError) =>
        'File: ${osError?.message ?? message}',
      FormatException() => 'Indirizzo non valido',
      _ => e.runtimeType.toString(),
    };
    // Ultima difesa: nessun pezzo dell'indirizzo originale nel messaggio.
    final out = s.kind == SourceKind.url && s.location.isNotEmpty
        ? text.replaceAll(s.location, redactUrl(s.location))
        : text;
    // …né i valori segreti, ovunque compaiano (anche nei percorsi Xtream).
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

  /// Nome di file sicuro su ogni sistema; gli id "strani" diventano esadecimali.
  static String _safeName(String id) =>
      RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(id) && !isReservedFileName(id)
      ? id
      : '~${utf8.encode(id).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
}
