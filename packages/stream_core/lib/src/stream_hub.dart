// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart';

import 'hls.dart';
import 'outputs.dart';

/// Nessuna variante del canale è partita. Il messaggio non contiene mai
/// indirizzi (possono avere credenziali).
final class StreamUnavailable implements Exception {
  const StreamUnavailable(this.message, {this.official});

  /// Il canale c'è, ma si guarda solo col lettore ufficiale del servizio.
  final OfficialVideo? official;

  final String message;

  @override
  String toString() => message;
}

/// Uno stream in corso, per lo stato del server.
typedef ActiveStream = ({
  String channelId,
  String name,
  String source,
  String kind,
  int clients,
  int bytes,
  DateTime since,
});

/// Inoltra gli stream ai client.
///
/// - **Flusso continuo (MPEG-TS):** una sola connessione verso la sorgente,
///   distribuita a tutti i client dello stesso canale. Se cade si riprova
///   sulla stessa variante e poi sulle altre dello **stesso canale**
///   ([ServedChannel.relayable]), senza chiudere i client.
/// - **HLS:** la playlist si riscrive perché tutto passi dal server; ogni
///   segmento si scarica una volta sola e resta poco in memoria.
/// - **File (film, serie):** inoltro uno a uno, con `Range` per saltare.
/// - **DASH:** rinvio all'indirizzo originale, se non servono intestazioni.
///
/// Mai nessuna ricodifica.
final class StreamHub {
  StreamHub({
    this.resolver,
    HttpClient? client,
    this.userAgent,
    this.openTimeout = const Duration(seconds: 15),
    this.stallTimeout = const Duration(seconds: 12),
    this.giveUpAfter = const Duration(minutes: 2),
    this.retry = const RetryBackoff(
      base: Duration(seconds: 1),
      max: Duration(seconds: 15),
    ),
    this.cooldown = const Duration(seconds: 30),
    this.steadyAfter = const Duration(seconds: 10),
    this.maxLag = 16 * 1024 * 1024,
    this.maxCache = 96 * 1024 * 1024,
    this.playlistTtl = const Duration(seconds: 1),
  }) : _client = client ?? NetworkOptions.client(timeout: openTimeout) {
    // I byte si inoltrano come arrivano.
    _client.autoUncompress = false;
  }

  /// Per i link `plugin://` (sidecar WorldLiveTV), se configurato.
  final PluginResolver? resolver;

  /// `null` = that of the network preferences.
  final String? userAgent;

  /// Attesa massima della prima risposta di una sorgente.
  final Duration openTimeout;

  /// Senza dati per questo tempo un flusso si considera caduto.
  final Duration stallTimeout;

  /// Dopo quanto tempo senza dati si chiudono i client.
  final Duration giveUpAfter;
  final RetryBackoff retry;

  /// Per quanto una variante caduta si prova per ultima.
  final Duration cooldown;

  /// Una variante che ha retto per questo tempo merita un secondo tentativo
  /// prima di passare alle altre.
  final Duration steadyAfter;

  /// Byte in attesa oltre i quali un client troppo lento viene staccato.
  final int maxLag;

  /// Memoria massima per i segmenti HLS.
  final int maxCache;

  /// Per quanto più client ricevono la stessa copia di una playlist HLS.
  final Duration playlistTtl;

  /// Segmento più grande che si tiene in memoria.
  static const _maxPart = 32 * 1024 * 1024;
  static const _partTtl = Duration(seconds: 60);
  static const _sessionIdle = Duration(seconds: 30);

  final HttpClient _client;
  final _relays = <String, _Relay>{};
  final _locks = <String, Future<void>>{};
  final _sessions = <String, _HlsSession>{};
  final _cooling = <VariantKey, DateTime>{};
  final _parts = <String, _Part>{};
  final _fetching = <String, Future<_Part?>>{};
  var _cached = 0;
  bool _closed = false;

  /// Segreto per i nomi dei segmenti: da un nome non si risale all'indirizzo.
  final _secret = [
    for (var i = 0, r = Random.secure(); i < 32; i++) r.nextInt(256),
  ];

  List<ActiveStream> get active {
    final now = DateTime.now();
    return [
      for (final r in _relays.values)
        (
          channelId: r.channel.id,
          name: r.channel.node.name,
          source: r.variant.source.name,
          kind: 'live',
          clients: r.clients.length,
          bytes: r.bytes,
          since: r.since,
        ),
      for (final s in _sessions.values)
        if (now.difference(s.lastUsed) < _sessionIdle)
          (
            channelId: s.channel.id,
            name: s.channel.node.name,
            source: s.variant.source.name,
            kind: 'hls',
            clients: s.clientsSince(now.subtract(_sessionIdle)),
            bytes: s.bytes,
            since: s.since,
          ),
    ];
  }

  /// Risponde a [req] con lo stream di [channel]. [query] si aggiunge agli
  /// indirizzi riscritti (contiene il token). Lancia [StreamUnavailable] se
  /// non parte nessuna variante.
  Future<void> serve(
    HttpRequest req,
    ServedChannel channel, {
    required String query,
  }) async {
    if (_closed) throw const StreamUnavailable('Server in chiusura');
    // Un'apertura alla volta per canale: il secondo client trova il flusso
    // già pronto invece di aprire un'altra connessione.
    _Client? joined;
    _Upstream? up;
    await _locked(channel.id, () async {
      if (_relays[channel.id] case final relay?) {
        joined = relay.join();
        return;
      }
      if (await _freshPlaylist(channel) case final text?) {
        _sendPlaylist(req, _sessions[channel.id]!, text, query);
        return;
      }
      final opened = await _openAny(channel, range: _rangeOf(req, channel));
      if (opened.kind == _Kind.live) {
        final relay = _Relay(this, channel, opened);
        _relays[channel.id] = relay;
        joined = relay.join();
        unawaited(relay.run());
      } else if (opened.kind == _Kind.playlist) {
        final now = DateTime.now();
        final old = _sessions[channel.id];
        final session = old != null && old.variant.key == opened.variant.key
            ? old
            : _HlsSession(channel, opened.variant, now);
        session
          ..channel = channel
          ..headers = opened.headers
          ..master = (await opened.readText(), opened.uri, now);
        _sessions[channel.id] = session;
        _pruneSessions(now);
        _sendPlaylist(req, session, session.master!.$1, query);
      } else {
        up = opened;
      }
    });
    if (joined case final client?) {
      await _sendLive(req, client);
    } else if (up case final upstream?) {
      if (upstream.kind == _Kind.dash) {
        await _sendDash(req, upstream);
      } else {
        await _sendFile(req, upstream);
      }
    } else {
      await req.response.close();
    }
  }

  /// Parte HLS [name] (playlist interna, segmento o chiave) di [channelId].
  Future<void> servePart(
    HttpRequest req,
    String channelId,
    String name, {
    required String query,
  }) async {
    final session = _sessions[channelId];
    final target = session?.targets[name];
    if (session == null || target == null) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    session.touch(name, req.connectionInfo?.remoteAddress.address);
    final range = req.headers.value(HttpHeaders.rangeHeader);
    if (range != null) {
      await _sendPart(req, await _openTarget(target, range: range), session);
      return;
    }
    _Upstream? own;
    var part = _cachedPart(name);
    if (part == null) {
      if (_fetching[name] case final other?) part = await other;
    }
    if (part == null) {
      final done = Completer<_Part?>();
      _fetching[name] = done.future;
      try {
        final up = await _openTarget(target);
        if (up.kind == _Kind.playlist) {
          part = _Part(
            Uint8List.fromList(utf8.encode(await up.readText())),
            up.contentType,
            DateTime.now().add(playlistTtl),
            base: up.uri,
          );
        } else if (up.status == HttpStatus.ok &&
            up.length >= 0 &&
            up.length <= _maxPart) {
          part = _Part(
            await up.readAll(stallTimeout),
            up.contentType,
            DateTime.now().add(_partTtl),
          );
        } else {
          own = up; // troppo grande o senza lunghezza: passa e basta
        }
        if (part != null) _store(name, part);
      } on StreamUnavailable {
        if (target.isPlaylist) _cool(session.variant);
        rethrow;
      } finally {
        unawaited(_fetching.remove(name));
        done.complete(part);
      }
    }
    if (own != null) {
      await _sendPart(req, own, session);
      return;
    }
    if (part!.base case final base?) {
      target.isPlaylist = true;
      _writePlaylist(req, session, utf8.decode(part.bytes), base, query, '');
    } else {
      session.bytes += part.bytes.length;
      req.response
        ..headers.set(HttpHeaders.contentTypeHeader, part.type)
        ..headers.set(HttpHeaders.cacheControlHeader, 'private, max-age=30')
        ..contentLength = part.bytes.length
        ..add(part.bytes);
    }
    await req.response.close();
  }

  Future<void> close() async {
    _closed = true;
    for (final r in _relays.values.toList()) {
      r.stop();
    }
    _client.close(force: true);
  }

  // -------------------------------------------------------------- aperture

  Future<void> _locked(String id, Future<void> Function() body) async {
    final before = _locks[id];
    final done = Completer<void>();
    _locks[id] = done.future;
    try {
      if (before != null) await before;
      await body();
    } finally {
      if (identical(_locks[id], done.future)) unawaited(_locks.remove(id));
      done.complete();
    }
  }

  void _cool(ChannelVariant v) =>
      _cooling[v.key] = DateTime.now().add(cooldown);

  /// Varianti da provare: quelle cadute da poco vanno in fondo.
  List<ChannelVariant> _candidates(ServedChannel channel) {
    final now = DateTime.now();
    _cooling.removeWhere((_, until) => !until.isAfter(now));
    final all = channel.relayable(resolver);
    return [
      ...all.where((v) => !_cooling.containsKey(v.key)),
      ...all.where((v) => _cooling.containsKey(v.key)),
    ];
  }

  Future<_Upstream> _openAny(ServedChannel channel, {String? range}) async {
    StreamUnavailable? last;
    for (final v in _candidates(channel)) {
      try {
        return await _openVariant(v, range: range);
      } on StreamUnavailable catch (e) {
        _cool(v);
        // «Si guarda su YouTube» dice più di «non risponde».
        if (e.official != null || last?.official == null) last = e;
      }
    }
    throw last ??
        StreamUnavailable(
          resolver == null && isWltvUrl(channel.node.primary.entry.streamUrl)
              ? 'Sul server manca il componente WorldLiveTV: si aggiunge '
                    'rilanciando la sua installazione con --worldlivetv'
              : 'Il server non può aprire questo canale',
        );
  }

  /// Dalla VPN del canale, se ne ha una (anche per chiedere l'indirizzo).
  Future<_Upstream> _openVariant(ChannelVariant v, {String? range}) =>
      NetworkOptions.via(v.route, () => _openRouted(v, range: range));

  Future<_Upstream> _openRouted(ChannelVariant v, {String? range}) async {
    var url = v.entry.streamUrl.trim();
    var headers = v.streamHeaders;
    if (!ServedChannel.isHttp(url)) {
      try {
        final r = await resolver!.resolve(url);
        if (r.drm != null) {
          throw const StreamUnavailable('Canale protetto da DRM');
        }
        if (OfficialVideo.of(r.url) case final o?) {
          throw StreamUnavailable(
            'Questo canale si guarda solo col lettore di ${o.service.label}',
            official: o,
          );
        }
        url = r.url;
        headers = {...headers, ...r.headers};
      } on WltvException catch (e) {
        throw StreamUnavailable(e.message);
      }
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !ServedChannel.isHttp(url) || uri.host.isEmpty) {
      throw const StreamUnavailable('Indirizzo del canale non valido');
    }
    return _open(uri, headers, v, range: range);
  }

  Future<_Upstream> _openTarget(_Target t, {String? range}) =>
      NetworkOptions.via(
        t.variant.route,
        () => _open(t.uri, t.headers, t.variant, range: range, isPart: true),
      );

  Future<_Upstream> _open(
    Uri uri,
    Map<String, String> headers,
    ChannelVariant variant, {
    String? range,
    bool isPart = false,
  }) async {
    HttpClientRequest? req;
    _Upstream? up;
    var expired = false;
    Future<_Upstream> attempt() async {
      final r = req = await _client.getUrl(uri);
      if (expired) {
        r.abort();
        throw const StreamUnavailable('Tempo scaduto');
      }
      r.headers.set(
        HttpHeaders.userAgentHeader,
        userAgent ?? NetworkOptions.current.userAgent,
      );
      r.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      headers.forEach(r.headers.set);
      if (range != null) r.headers.set(HttpHeaders.rangeHeader, range);
      final res = await r.close();
      final u = up = _Upstream(res, uri, headers, variant);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw StreamUnavailable(
          'La sorgente risponde con il codice ${res.statusCode}',
        );
      }
      await u.peek();
      if (u.kind == _Kind.page || (u.isEmpty && !isPart)) {
        throw const StreamUnavailable('La sorgente non manda uno stream');
      }
      return u;
    }

    try {
      return await attempt().timeout(openTimeout);
    } on Object catch (e) {
      expired = true;
      req?.abort();
      await up?.cancel();
      if (e is StreamUnavailable) rethrow;
      throw StreamUnavailable(
        e is TimeoutException
            ? 'La sorgente non risponde in tempo'
            : 'Sorgente non raggiungibile',
      );
    }
  }

  /// `Range` da inoltrare: sempre per i file, mai per una diretta (molti
  /// player mandano `bytes=0-` a prescindere).
  static String? _rangeOf(HttpRequest req, ServedChannel channel) {
    final range = req.headers.value(HttpHeaders.rangeHeader);
    if (range == null) return null;
    return range.trim() == 'bytes=0-' && !isFile(channel.node.primary)
        ? null
        : range;
  }

  static final _fileName = RegExp(
    r'\.(mp4|m4v|mkv|avi|mov|webm|mp3|m4a|flac)$',
    caseSensitive: false,
  );

  /// Film, serie e simili: hanno una fine, quindi quando finiscono non si
  /// riaprono e non si condividono.
  static bool isFile(ChannelVariant v) {
    final duration = double.tryParse(v.entry.duration ?? '') ?? -1;
    final path = Uri.tryParse(v.entry.streamUrl)?.path ?? '';
    return duration > 0 || _fileName.hasMatch(path);
  }

  // --------------------------------------------------------------- risposte

  Future<void> _sendLive(HttpRequest req, _Client client) async {
    final res = req.response
      ..bufferOutput = false
      ..headers.set(HttpHeaders.contentTypeHeader, client.relay.type)
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..persistentConnection = false;
    unawaited(
      res.done.then((_) {}, onError: (_) {}).whenComplete(client.leave),
    );
    try {
      await res.addStream(client.stream);
      await res.close();
    } on Object {
      // Client andato via.
    } finally {
      client.leave();
    }
  }

  Future<void> _sendDash(HttpRequest req, _Upstream up) async {
    await up.cancel();
    final own = up.headers.keys.any((k) => k.toLowerCase() != 'user-agent');
    if (own) {
      throw const StreamUnavailable(
        'Stream DASH con intestazioni proprie: non ancora inoltrabile',
      );
    }
    req.response
      ..statusCode = HttpStatus.found
      ..headers.set(HttpHeaders.locationHeader, '${up.uri}');
    await req.response.close();
  }

  static const _forwarded = [
    HttpHeaders.contentRangeHeader,
    HttpHeaders.acceptRangesHeader,
    HttpHeaders.etagHeader,
    HttpHeaders.lastModifiedHeader,
  ];

  Future<void> _sendFile(
    HttpRequest req,
    _Upstream up, {
    _HlsSession? session,
  }) async {
    final res = req.response
      ..statusCode = up.status
      ..headers.set(HttpHeaders.contentTypeHeader, up.contentType)
      ..contentLength = up.length;
    for (final h in _forwarded) {
      if (up.header(h) case final v?) res.headers.set(h, v);
    }
    unawaited(res.done.then((_) {}, onError: (_) {}).whenComplete(up.cancel));
    try {
      await res.addStream(
        up.chunks().map((c) {
          session?.bytes += c.length;
          return c;
        }),
      );
      await res.close();
    } on Object {
      // Client o sorgente andati via a metà: la risposta resta monca, e il
      // client lo capisce dalla lunghezza.
    } finally {
      await up.cancel();
    }
  }

  Future<void> _sendPart(HttpRequest req, _Upstream up, _HlsSession s) =>
      _sendFile(req, up, session: s);

  // -------------------------------------------------------------------- HLS

  /// Playlist principale già pronta, se un altro client l'ha appena chiesta.
  Future<String?> _freshPlaylist(ServedChannel channel) async {
    final m = _sessions[channel.id]?.master;
    if (m == null || DateTime.now().difference(m.$3) >= playlistTtl) {
      return null;
    }
    return m.$1;
  }

  void _sendPlaylist(
    HttpRequest req,
    _HlsSession session,
    String text,
    String query,
  ) {
    session.touch(null, req.connectionInfo?.remoteAddress.address);
    _writePlaylist(
      req,
      session,
      text,
      session.master!.$2,
      query,
      '${session.channel.id}/',
    );
  }

  /// Indirizzi relativi: funzionano anche dietro un proxy con un prefisso.
  void _writePlaylist(
    HttpRequest req,
    _HlsSession session,
    String text,
    Uri base,
    String query,
    String prefix,
  ) {
    final out = rewriteHls(text, base, (uri) {
      final name = Hmac(
        sha256,
        _secret,
      ).convert(utf8.encode('${session.channel.id}\n$uri')).toString();
      session.add(name, _Target(uri, session.headers, session.variant));
      return '$prefix$name?$query';
    });
    final bytes = utf8.encode(out);
    req.response
      ..headers.set(
        HttpHeaders.contentTypeHeader,
        'application/vnd.apple.mpegurl',
      )
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..contentLength = bytes.length
      ..add(bytes);
  }

  _Part? _cachedPart(String name) {
    final p = _parts[name];
    if (p == null) return null;
    if (p.expires.isAfter(DateTime.now())) return p;
    _drop(name);
    return null;
  }

  void _store(String name, _Part part) {
    _drop(name);
    final now = DateTime.now();
    for (final old in _parts.keys.toList()) {
      if (!_parts[old]!.expires.isAfter(now)) _drop(old);
    }
    if (part.bytes.length > maxCache) return;
    while (_cached + part.bytes.length > maxCache) {
      _drop(_parts.keys.first);
    }
    _parts[name] = part;
    _cached += part.bytes.length;
  }

  void _drop(String name) {
    final p = _parts.remove(name);
    if (p != null) _cached -= p.bytes.length;
  }

  void _pruneSessions(DateTime now) => _sessions.removeWhere(
    (_, s) => now.difference(s.lastUsed) > const Duration(minutes: 10),
  );
}

enum _Kind { live, file, playlist, dash, page }

/// Risposta aperta di una sorgente, con l'inizio già letto per capire cos'è.
final class _Upstream {
  _Upstream(this._res, Uri asked, this.headers, this.variant)
    : uri = _res.redirects.fold(asked, (u, r) => u.resolveUri(r.location)),
      _zipped = (_res.headers.value('content-encoding') ?? '')
          .toLowerCase()
          .contains('gzip') {
    _it = StreamIterator(_zipped ? _res.transform(gzip.decoder) : _res);
  }

  final HttpClientResponse _res;
  final bool _zipped;
  late final StreamIterator<List<int>> _it;

  /// Indirizzo finale, dopo i rinvii.
  final Uri uri;
  final Map<String, String> headers;
  final ChannelVariant variant;
  final _head = BytesBuilder();
  late final _Kind kind;
  bool _cancelled = false;

  int get status => _res.statusCode;
  int get length => _zipped ? -1 : _res.contentLength;
  bool get isEmpty => _head.isEmpty;
  String? header(String name) => _res.headers.value(name);
  String get contentType =>
      header(HttpHeaders.contentTypeHeader) ?? 'application/octet-stream';

  Future<void> peek() async {
    while (_head.length < 16 && await _it.moveNext()) {
      _head.add(_it.current);
    }
    final bytes = _head.toBytes();
    final type = contentType.toLowerCase();
    final start = latin1
        .decode(bytes.take(256).toList())
        .trimLeft()
        .toLowerCase();
    if (looksLikePlaylist(bytes)) {
      kind = _Kind.playlist;
    } else if (type.contains('dash+xml') || start.contains('<mpd')) {
      kind = _Kind.dash;
    } else if (type.startsWith('text/html') ||
        start.startsWith('<!doctype html') ||
        start.startsWith('<html')) {
      kind = _Kind.page;
    } else if (length >= 0 ||
        status == HttpStatus.partialContent ||
        StreamHub.isFile(variant)) {
      kind = _Kind.file;
    } else {
      kind = _Kind.live;
    }
  }

  /// Tutto il contenuto, inizio compreso.
  Stream<List<int>> chunks() async* {
    if (_head.isNotEmpty) yield _head.takeBytes();
    while (await _it.moveNext()) {
      yield _it.current;
    }
  }

  Future<Uint8List> readAll(Duration stall, {int? max}) async {
    final out = BytesBuilder(copy: false);
    try {
      await for (final c in chunks().timeout(stall)) {
        out.add(c);
        if (max != null && out.length > max) {
          throw const StreamUnavailable('Playlist HLS troppo grande');
        }
      }
    } on StreamUnavailable {
      rethrow;
    } on Object {
      throw const StreamUnavailable('La sorgente si è interrotta');
    } finally {
      await cancel();
    }
    if (length >= 0 && out.length != length) {
      throw const StreamUnavailable('La sorgente si è interrotta');
    }
    return out.takeBytes();
  }

  Future<String> readText() async => utf8.decode(
    await readAll(const Duration(seconds: 10), max: 8 * 1024 * 1024),
    allowMalformed: true,
  );

  Future<void> cancel() async {
    if (_cancelled) return;
    _cancelled = true;
    try {
      await _it.cancel();
    } on Object {
      // Già chiusa.
    }
  }
}

/// Un flusso continuo condiviso.
final class _Relay {
  _Relay(this.hub, this.channel, this._up) : type = _liveType(_up.contentType);

  final StreamHub hub;
  final ServedChannel channel;
  final String type;
  _Upstream _up;
  final clients = <_Client>{};
  final since = DateTime.now();
  int bytes = 0;
  bool _stopped = false;
  final _stop = Completer<void>();

  ChannelVariant get variant => _up.variant;

  static String _liveType(String t) =>
      t.startsWith('video/') || t.startsWith('audio/') ? t : 'video/mp2t';

  _Client join() {
    final c = _Client(this);
    clients.add(c);
    return c;
  }

  void leave(_Client c) {
    if (clients.remove(c) && clients.isEmpty) stop();
  }

  /// Chiude subito la connessione verso la sorgente (alcune ne permettono
  /// una sola).
  void stop() {
    if (_stopped) return;
    _stopped = true;
    if (identical(hub._relays[channel.id], this)) {
      hub._relays.remove(channel.id);
    }
    _stop.complete();
    unawaited(_up.cancel());
    for (final c in clients.toList()) {
      c.end();
    }
  }

  Future<void> run() async {
    var lastData = DateTime.now();
    var failures = 0;
    while (!_stopped) {
      final opened = DateTime.now();
      try {
        await for (final chunk in _up.chunks().timeout(hub.stallTimeout)) {
          if (_stopped) break;
          lastData = DateTime.now();
          bytes += chunk.length;
          for (final c in clients.toList()) {
            c.add(chunk);
          }
        }
      } on Object {
        // Interrotta o ferma: si riapre qui sotto.
      }
      await _up.cancel();
      if (_stopped) break;
      // Caduta dopo aver funzionato per un po': prima si riprova la stessa.
      if (lastData.difference(opened) >= hub.steadyAfter) {
        failures = 0;
      } else {
        hub._cool(_up.variant);
      }
      while (!_stopped) {
        if (DateTime.now().difference(lastData) > hub.giveUpAfter) {
          stop();
          break;
        }
        failures++;
        // Mai a raffica: anche una sorgente che chiude subito aspetta.
        await Future.any([
          Future<void>.delayed(hub.retry.after(failures)),
          _stop.future,
        ]);
        if (_stopped) break;
        try {
          final next = await hub._openAny(channel);
          if (next.kind == _Kind.live) {
            _up = next;
            if (_stopped) await next.cancel();
            break;
          }
          // Un altro formato non si può attaccare allo stesso flusso.
          await next.cancel();
          hub._cool(next.variant);
        } on StreamUnavailable {
          // Nessuna variante per ora.
        }
      }
    }
  }
}

/// Un client di un [_Relay], con la sua coda.
final class _Client {
  _Client(this.relay);

  final _Relay relay;
  final _queue = Queue<List<int>>();
  int _pending = 0;
  bool _done = false;
  Completer<void>? _wake;

  void add(List<int> chunk) {
    if (_done) return;
    _queue.add(chunk);
    _pending += chunk.length;
    if (_pending > relay.hub.maxLag) {
      _queue.clear();
      leave();
      return;
    }
    _notify();
  }

  void end() {
    _done = true;
    _notify();
  }

  void leave() {
    end();
    relay.leave(this);
  }

  void _notify() {
    final w = _wake;
    _wake = null;
    w?.complete();
  }

  Stream<List<int>> get stream async* {
    while (true) {
      while (_queue.isNotEmpty) {
        final chunk = _queue.removeFirst();
        yield chunk;
        _pending -= chunk.length;
      }
      if (_done) return;
      await (_wake ??= Completer<void>()).future;
    }
  }
}

/// Dove porta un nome riscritto.
final class _Target {
  _Target(this.uri, this.headers, this.variant);

  final Uri uri;
  final Map<String, String> headers;
  final ChannelVariant variant;
  bool isPlaylist = false;
}

/// Contenuto tenuto in memoria per poco. [base] c'è solo per le playlist.
final class _Part {
  const _Part(this.bytes, this.type, this.expires, {this.base});

  final Uint8List bytes;
  final String type;
  final DateTime expires;
  final Uri? base;
}

final class _HlsSession {
  _HlsSession(this.channel, this.variant, this.since) : lastUsed = since;

  ServedChannel channel;
  final ChannelVariant variant;
  Map<String, String> headers = const {};
  final DateTime since;
  DateTime lastUsed;
  int bytes = 0;

  /// Testo, indirizzo e ora dell'ultima playlist principale.
  (String, Uri, DateTime)? master;

  /// Nomi riscritti, dal meno usato: oltre [_maxTargets] si dimenticano.
  final targets = <String, _Target>{};
  final _clients = <String, DateTime>{};
  static const _maxTargets = 20000;

  void add(String name, _Target t) {
    final old = targets.remove(name);
    if (old != null) t.isPlaylist = old.isPlaylist;
    targets[name] = t;
    while (targets.length > _maxTargets) {
      targets.remove(targets.keys.first);
    }
  }

  void touch(String? name, String? client) {
    lastUsed = DateTime.now();
    if (client != null) _clients[client] = lastUsed;
    if (name != null) {
      if (targets.remove(name) case final t?) targets[name] = t;
    }
  }

  int clientsSince(DateTime t) {
    _clients.removeWhere((_, at) => at.isBefore(t));
    return _clients.length;
  }
}
