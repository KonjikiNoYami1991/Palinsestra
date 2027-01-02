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
import 'package:storage_core/language.dart';

import 'dash.dart';
import 'hlg.dart';
import 'hls.dart';
import 'outputs.dart';
import 'source_cookies.dart';

/// No variant of the channel started. The message never contains addresses
/// (they may have credentials).
final class StreamUnavailable implements Exception {
  const StreamUnavailable(
    this.message, {
    this.official,
    this.protected = false,
    this.link,
  });

  /// The channel is there, but it can only be watched with the service's
  /// official player.
  final OfficialVideo? official;

  /// Protected by DRM: trying again is no use.
  final bool protected;

  /// WorldLiveTV link of a protected channel: public, and whoever asks may have
  /// the official module that is missing here.
  final String? link;

  final String message;

  @override
  String toString() => message;
}

/// A playlist whose channels no longer open: [channels] is how many were tried
/// in a row, [reason] what the last one said.
typedef SourceOutage = ({
  String id,
  String name,
  int channels,
  DateTime since,
  String reason,
});

/// A stream under way, for the server's status.
typedef ActiveStream = ({
  String channelId,
  String name,
  String source,
  String kind,
  int clients,
  int bytes,
  DateTime since,
});

/// Relays the streams to the clients.
///
/// - **Continuous stream (MPEG-TS):** a single connection to the source,
///   distributed to all the clients of the same channel. If it drops it retries
///   the same variant and then the others of the **same channel**
///   ([ServedChannel.relayable]), without closing the clients.
/// - **HLS:** the playlist is rewritten so that everything goes through the
///   server; each segment is downloaded only once and stays in memory briefly.
/// - **Files (films, series):** one-to-one relay, with `Range` for seeking.
/// - **DASH:** like HLS: the manifest is rewritten ([DashManifest]), and the
///   segments go through the server. Protected ones are refused.
///
/// Never any re-encoding.
final class StreamHub {
  StreamHub({
    this.resolver,
    HttpClient? client,
    this.userAgent,
    this.openTimeout = const Duration(seconds: 15),
    this.stallTimeout = const Duration(seconds: 12),
    this.fileStallTimeout = const Duration(seconds: 30),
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
    // Bytes are relayed as they arrive.
    _client.autoUncompress = false;
  }

  /// For `plugin://` links (WorldLiveTV sidecar), if configured.
  final PluginResolver? resolver;

  /// `null` = that of the network preferences.
  final String? userAgent;

  /// Maximum wait for a source's first response.
  final Duration openTimeout;

  /// Without data for this long a stream is considered down.
  final Duration stallTimeout;

  /// The same for films, which are neither reopened nor moved to another
  /// version: the player is told, and starts again from the same point.
  final Duration fileStallTimeout;

  /// How long without data before the clients are closed.
  final Duration giveUpAfter;
  final RetryBackoff retry;

  /// How long a variant that went down is tried last.
  final Duration cooldown;

  /// A variant that held for this long deserves a second attempt before moving
  /// on to the others.
  final Duration steadyAfter;

  /// Bytes waiting beyond which a client that is too slow is dropped.
  final int maxLag;

  /// Maximum memory for the HLS segments.
  final int maxCache;

  /// How long several clients receive the same copy of an HLS playlist.
  final Duration playlistTtl;

  /// Largest segment kept in memory.
  static const _maxPart = 32 * 1024 * 1024;
  static const _partTtl = Duration(seconds: 60);
  static const _sessionIdle = Duration(seconds: 30);

  final HttpClient _client;
  final _relays = <String, _Relay>{};
  final _locks = <String, Future<void>>{};
  final _sessions = <String, _HlsSession>{};
  final _cooling = <VariantKey, DateTime>{};
  final _outages = <String, _Outage>{};
  final _parts = <String, _Part>{};
  final _fetching = <String, Future<_Part?>>{};
  var _cached = 0;
  bool _closed = false;

  /// Secret for the names of the segments: the address cannot be traced back
  /// from a name.
  final _secret = [
    for (var i = 0, r = Random.secure(); i < 32; i++) r.nextInt(256),
  ];

  /// Different channels of a playlist that must fail in a row: one alone may
  /// just be off.
  static const _outageChannels = 3;

  /// Nobody tried again for this long: nothing is known any more.
  static const _outageMemory = Duration(hours: 1);

  /// Playlists that seem off, going by what was asked of them lately.
  List<SourceOutage> get outages {
    final now = DateTime.now();
    _outages.removeWhere((_, o) => now.difference(o.last) > _outageMemory);
    return [
      for (final MapEntry(key: id, value: o) in _outages.entries)
        if (o.failed.length >= _outageChannels)
          (
            id: id,
            name: o.name,
            channels: o.failed.length,
            since: o.since,
            reason: o.reason,
          ),
    ];
  }

  void _failed(ChannelVariant v, StreamUnavailable why) {
    // It answered: it is the channel that cannot pass through here.
    if (why.protected || why.official != null) {
      _outages.remove(v.source.id);
      return;
    }
    (_outages[v.source.id] ??= _Outage(v.source.name))
      ..last = DateTime.now()
      ..reason = why.message
      ..failed.add(v.key);
  }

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
            kind: s.dash ? 'dash' : 'hls',
            clients: s.clientsSince(now.subtract(_sessionIdle)),
            bytes: s.bytes,
            since: s.since,
          ),
    ];
  }

  /// Answers [req] with the stream of [channel]. [query] is added to the
  /// rewritten addresses (it contains the token). Throws [StreamUnavailable] if
  /// no variant starts. With [maxHeight] the main HLS playlist only offers the
  /// qualities within it (see [limitHls]): each viewer has their own limit.
  Future<void> serve(
    HttpRequest req,
    ServedChannel channel, {
    required String query,
    int? maxHeight,
  }) async {
    if (_closed) {
      throw StreamUnavailable(tr('Server closing', 'Server in chiusura'));
    }
    // One opening at a time per channel: the second client finds the stream
    // already there instead of opening another connection.
    _Client? joined;
    _Upstream? up;
    final asked = DateTime.now();
    await _locked(channel.id, () async {
      if (_relays[channel.id] case final relay?) {
        joined = relay.join();
        return;
      }
      // Whoever was in the queue while it was found out that it does not open
      // gets the same answer, instead of a wait of their own.
      if (_refused[channel.id] case (final at, final why)
          when !at.isBefore(asked)) {
        throw why;
      }
      if (_freshPlaylist(channel) case final playlist?) {
        _sendPlaylist(req, _sessions[channel.id]!, playlist, query, maxHeight);
        return;
      }
      if (await _refreshDash(channel) case final playlist?) {
        _sendPlaylist(req, _sessions[channel.id]!, playlist, query, maxHeight);
        return;
      }
      final range = _rangeOf(req);
      final file = isFile(channel.node.primary);
      var opened =
          await _sameAgain(channel) ??
          await _openAny(channel, range: file ? range : null);
      if (range != null && !file && opened.kind == _Kind.file) {
        // Only now it is known that it is a file, and that a part of it is
        // enough.
        await opened.cancel();
        opened = await _openVariant(opened.variant, range: range);
      }
      if (opened.kind == _Kind.live) {
        final relay = _Relay(this, channel, opened);
        _relays[channel.id] = relay;
        joined = relay.join();
        unawaited(relay.run());
      } else if (opened.kind == _Kind.playlist || opened.kind == _Kind.dash) {
        final now = DateTime.now();
        final old = _sessions[channel.id];
        final session = old != null && old.variant.key == opened.variant.key
            ? old
            : _HlsSession(channel, opened.variant, now);
        if (old != null && !identical(old, session)) {
          // Whoever was watching the other version goes on with its addresses.
          session.targets.addAll(old.targets);
        }
        session
          ..channel = channel
          ..headers = opened.headers
          ..jar = opened.jar
          ..dash = opened.kind == _Kind.dash
          ..master = opened.manifest ?? await _readPlaylist(opened, now);
        _sessions[channel.id] = session;
        _pruneSessions(now);
        _sendPlaylist(req, session, session.master!, query, maxHeight);
      } else {
        up = opened;
      }
    });
    if (joined case final client?) {
      await _sendLive(req, client);
    } else if (up case final upstream?) {
      await _sendFile(req, upstream);
    } else {
      await req.response.close();
    }
  }

  /// Part [name] (inner playlist, segment or key) of the HLS or DASH channel
  /// [channelId].
  Future<void> servePart(
    HttpRequest req,
    String channelId,
    String name, {
    required String query,
  }) async {
    final session = _sessions[channelId];
    final known = session?.targets[name];
    final sent = req.uri.queryParameters;
    final target = known?.fill(sent);
    if (session == null || target == null) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    session.touch(name, req.connectionInfo?.remoteAddress.address);
    var range = req.headers.value(HttpHeaders.rangeHeader);
    // HLG pieces are corrected whole (see SteadyHlg).
    if (range?.trim() == 'bytes=0-' && session.isHlg) range = null;
    if (range != null && !target.isPlaylist && !target.isPiece) {
      // A part from the middle does not show whether it is a playlist, whose
      // addresses must be rewritten: its beginning does.
      if (range.trim().startsWith('bytes=0-')) {
        target.isPiece = true;
      } else {
        final start = await _openTarget(target, range: 'bytes=0-63');
        await start.cancel();
        target.isPiece =
            start.kind != _Kind.playlist && start.kind != _Kind.dash;
      }
    }
    if (range != null && target.isPiece && !target.isPlaylist) {
      final up = await _openTarget(target, range: range);
      if (up.kind != _Kind.playlist && up.kind != _Kind.dash) {
        await _sendPart(req, up, session);
        return;
      }
      // Some players (Chrome) ask for everything with a range: a playlist is
      // always given whole, with its addresses rewritten.
      await up.cancel();
    }
    // The same template gives a different segment for each number.
    if (!identical(target, known)) name = '$name ${target.uri}';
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
        if (up.kind == _Kind.playlist || up.kind == _Kind.dash) {
          final playlist = await _readPlaylist(up, DateTime.now());
          part = _Part(
            Uint8List.fromList(utf8.encode(playlist.text)),
            up.contentType,
            playlistTtl,
            playlist: playlist,
          );
        } else if (up.status == HttpStatus.ok &&
            up.length <= _maxPart &&
            (up.length >= 0 || await up.gather(_maxPart, stallTimeout))) {
          final bytes = await up.readAll(stallTimeout);
          final learnt = session.dash
              ? null
              : SteadyHlg.learn(bytes, sure: session.isHlg);
          (learnt ?? session.hlg)?.apply(bytes);
          part = _Part(
            bytes,
            up.contentType,
            _keptFor(up.cacheControl),
            hlg: learnt,
          );
        } else {
          own = up; // too large: it just passes through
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
    if (part!.playlist case final playlist?) {
      target.isPlaylist = true;
      session.innerEnd = playlist.text.contains('#EXT-X-ENDLIST');
      _writePlaylist(req, session, playlist, query, '');
    } else {
      // From the copy in memory too: this session may be newer than it.
      if (part.hlg case final found?) session.hlg = found;
      session.bytes += part.bytes.length;
      req.response
        ..headers.set(HttpHeaders.contentTypeHeader, part.type)
        ..headers.set(
          HttpHeaders.cacheControlHeader,
          'private, max-age=${min(30, part.keep.inSeconds)}',
        )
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

  // -------------------------------------------------------------- openings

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

  /// Channels that did not open, and when it was found out.
  final _refused = <String, (DateTime, StreamUnavailable)>{};

  void _cool(ChannelVariant v) =>
      _cooling[v.key] = DateTime.now().add(cooldown);

  /// Variants to try: those that dropped recently go to the end.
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
        final up = await _openVariant(v, range: range);
        // Here it is found out whether it is protected: another variant may
        // not be.
        if (up.kind == _Kind.dash) {
          up.manifest = await _readPlaylist(up, DateTime.now());
        }
        _outages.remove(v.source.id);
        _refused.remove(channel.id);
        return up;
      } on StreamUnavailable catch (e) {
        _cool(v);
        _failed(v, e);
        // "Watch it on YouTube" says more than "it does not answer". Protected
        // only if every variant is.
        if (e.official != null || last?.official == null) {
          last = last != null && e.protected && !last.protected ? last : e;
        }
      }
    }
    final why =
        last ??
        StreamUnavailable(
          resolver == null && isWltvUrl(channel.node.primary.entry.streamUrl)
              ? tr(
                  'The server lacks the WorldLiveTV component: add it by running '
                      'its installation again with --worldlivetv',
                  'Sul server manca il componente WorldLiveTV: si aggiunge '
                      'rilanciando la sua installazione con --worldlivetv',
                )
              : tr(
                  'The server cannot open this channel',
                  'Il server non può aprire questo canale',
                ),
        );
    _refused[channel.id] = (DateTime.now(), why);
    throw why;
  }

  /// A simple HLS playlist is asked for every few seconds: as long as it
  /// answers, whoever is watching stays on the same version.
  Future<_Upstream?> _sameAgain(ServedChannel channel) async {
    final s = _sessions[channel.id];
    final m = s?.master;
    if (s == null ||
        m == null ||
        m.dash != null ||
        m.text.contains('#EXT-X-STREAM-INF') ||
        !channel.relayable(resolver).any((v) => v.key == s.variant.key) ||
        DateTime.now().difference(s.lastUsed) > _sessionIdle) {
      return null;
    }
    try {
      final up = await _openVariant(s.variant, jar: s.jar);
      if (up.kind == _Kind.playlist) return up;
      await up.cancel();
    } on StreamUnavailable {
      _cool(s.variant);
    }
    return null;
  }

  /// Through the channel's VPN, if it has one (to ask for the address too).
  Future<_Upstream> _openVariant(
    ChannelVariant v, {
    String? range,
    SourceCookies? jar,
  }) => NetworkOptions.via(
    v.route,
    () => _openRouted(v, range: range, jar: jar ?? SourceCookies()),
  );

  Future<_Upstream> _openRouted(
    ChannelVariant v, {
    required SourceCookies jar,
    String? range,
  }) async {
    var url = v.entry.streamUrl.trim();
    var headers = v.streamHeaders;
    if (!ServedChannel.isHttp(url)) {
      try {
        final r = await resolver!.resolve(url);
        if (r.drm != null) {
          throw StreamUnavailable(
            tr('Channel protected by DRM', 'Canale protetto da DRM'),
            protected: true,
            link: isWltvUrl(url) ? url : null,
          );
        }
        if (OfficialVideo.of(r.url) case final o?) {
          throw StreamUnavailable(
            tr(
              'This channel can be watched only with the ${o.service.label} player',
              'Questo canale si guarda solo col lettore di ${o.service.label}',
            ),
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
      throw StreamUnavailable(
        tr('Invalid channel address', 'Indirizzo del canale non valido'),
      );
    }
    return _open(uri, headers, v, jar, range: range);
  }

  Future<_Upstream> _openTarget(_Target t, {String? range}) =>
      NetworkOptions.via(
        t.variant.route,
        () => _open(
          t.uri,
          t.headers,
          t.variant,
          t.jar,
          range: range,
          isPart: true,
        ),
      );

  Future<_Upstream> _open(
    Uri uri,
    Map<String, String> headers,
    ChannelVariant variant,
    SourceCookies jar, {
    String? range,
    bool isPart = false,
  }) async {
    HttpClientRequest? req;
    _Upstream? up;
    var expired = false;
    Future<(HttpClientResponse, Uri)> ask(Uri uri) async {
      final login = uri.userInfo;
      final r = req = await _client.getUrl(
        login.isEmpty ? uri : uri.replace(userInfo: ''),
      );
      if (expired) {
        r.abort();
        throw StreamUnavailable(tr('Time expired', 'Tempo scaduto'));
      }
      r
        ..followRedirects = false
        ..headers.set(
          HttpHeaders.userAgentHeader,
          userAgent ?? NetworkOptions.current.userAgent,
        );
      if (login.isNotEmpty) {
        r.headers.set(
          HttpHeaders.authorizationHeader,
          'Basic ${base64.encode(utf8.encode(_plain(login)))}',
        );
      }
      headers.forEach(r.headers.set);
      // After the channel's headers: some lists copy a browser's, which asks for compression.
      r.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      if (range != null) r.headers.set(HttpHeaders.rangeHeader, range!);
      jar.send(uri, r.headers);
      final res = await r.close();
      jar.receive(uri, res);
      return (res, uri);
    }

    // By hand: `dart:io` loses the channel's headers along the way, and many
    // services send to another server the players they recognise from them.
    Future<(HttpClientResponse, Uri)> follow() async {
      var (res, at) = await ask(uri);
      for (var hop = 0; hop < 10; hop++) {
        final to = res.headers.first(HttpHeaders.locationHeader);
        if (!res.isRedirect || to == null) break;
        await _close(res);
        final next = at.resolve(to);
        if (next.origin != at.origin) headers = withoutLogin(headers);
        (res, at) = await ask(next);
      }
      return (res, at);
    }

    Future<_Upstream> attempt() async {
      final (res, at) = await follow();
      final u = up = _Upstream(res, at, headers, variant, jar);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw StreamUnavailable(
          tr(
            'The source answers with code ${res.statusCode}',
            'La sorgente risponde con il codice ${res.statusCode}',
          ),
        );
      }
      await u.peek(isPart: isPart);
      if (range != null && u.isManifest) {
        // A playlist is always taken whole, and given with its addresses
        // rewritten.
        await u.cancel();
        range = null;
        return attempt();
      }
      if (u.kind == _Kind.page || (u.isEmpty && !isPart)) {
        throw StreamUnavailable(
          tr(
            'The source does not send a stream',
            'La sorgente non manda uno stream',
          ),
        );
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
            ? tr(
                'The source does not answer in time',
                'La sorgente non risponde in tempo',
              )
            : tr('Source unreachable', 'Sorgente non raggiungibile'),
      );
    }
  }

  /// A login taken from an address, where `@` and the like are written `%40`.
  static String _plain(String login) {
    try {
      return Uri.decodeComponent(login);
    } on Object {
      return login;
    }
  }

  /// Gives up a response that nobody reads: until someone listens to it, its
  /// connection stays open for ever.
  static Future<void> _close(HttpClientResponse res) async {
    try {
      await res.listen((_) {}, onError: (_) {}).cancel();
    } on Object {
      // Already closed.
    }
  }

  /// `Range` to relay, only to files. Many players send `bytes=0-` regardless.
  static String? _rangeOf(HttpRequest req) {
    final range = req.headers.first(HttpHeaders.rangeHeader)?.trim();
    return range == 'bytes=0-' ? null : range;
  }

  static final _fileName = RegExp(
    r'\.(mp4|m4v|mkv|avi|mov|webm|mp3|m4a|flac)$',
    caseSensitive: false,
  );

  /// Films, series and the like: they have an end, so when they finish they are
  /// neither reopened nor shared.
  static bool isFile(ChannelVariant v) {
    final duration = double.tryParse(v.entry.duration ?? '') ?? -1;
    final path = Uri.tryParse(v.entry.streamUrl)?.path ?? '';
    return duration > 0 || _fileName.hasMatch(path) && !isRadio(v);
  }

  /// A radio: its address may end like that of a song.
  static bool isRadio(ChannelVariant v) =>
      v.entry.attributes['radio']?.toLowerCase() == 'true' &&
      (double.tryParse(v.entry.duration ?? '') ?? -1) <= 0;

  // -------------------------------------------------------------- responses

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
      // Client gone.
    } finally {
      client.leave();
    }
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
      // A film on pause does not count: nothing is asked of the source then.
      final body = up.chunks(fileStallTimeout);
      await res.addStream(
        (session?.hlg?.through(body) ?? body).map((c) {
          session?.bytes += c.length;
          return c;
        }),
      );
      await res.close();
    } on Object {
      // Client or source gone halfway: the response stays cut short, and the
      // client can tell from the length.
    } finally {
      await up.cancel();
    }
  }

  Future<void> _sendPart(HttpRequest req, _Upstream up, _HlsSession s) =>
      _sendFile(req, up, session: s);

  // -------------------------------------------------------------------- HLS

  /// Main playlist already there, if another client has just asked for it.
  _Playlist? _freshPlaylist(ServedChannel channel) {
    final m = _sessions[channel.id]?.master;
    return m == null || DateTime.now().difference(m.at) >= playlistTtl
        ? null
        : m;
  }

  /// A DASH player asks for the manifest every few seconds: it goes on from the
  /// address the source gave, without choosing the variant again. `null` =
  /// nobody was watching, or it no longer answers.
  Future<_Playlist?> _refreshDash(ServedChannel channel) async {
    final s = _sessions[channel.id];
    final m = s?.master;
    final dash = m?.dash;
    if (s == null ||
        m == null ||
        dash == null ||
        !identical(s.channel, channel) ||
        DateTime.now().difference(s.lastUsed) > const Duration(seconds: 30)) {
      return null;
    }
    try {
      final target = _Target(dash.again(m.uri), s.headers, s.variant, s.jar);
      final up = await _openTarget(target);
      if (up.kind == _Kind.dash) {
        return s.master = await _readPlaylist(up, DateTime.now());
      }
      await up.cancel();
    } on StreamUnavailable catch (e) {
      if (e.protected) rethrow;
    }
    return null;
  }

  /// Reads the whole playlist or DASH manifest.
  static Future<_Playlist> _readPlaylist(_Upstream up, DateTime now) async {
    // The source's clock: what comes from a cache has been waiting for `Age`.
    var skew = Duration.zero;
    try {
      final date = up.header(HttpHeaders.dateHeader);
      if (up.kind == _Kind.dash && date != null) {
        final age = int.tryParse(up.header('age') ?? '') ?? 0;
        skew = HttpDate.parse(date).add(Duration(seconds: age)).difference(now);
      }
    } on Object {
      // Date badly written: this computer's clock is used.
    }
    final text = await up.readText();
    DashManifest? dash;
    if (up.kind == _Kind.dash) {
      dash = DashManifest.parse(text);
      if (dash == null) {
        throw StreamUnavailable(
          tr('Unreadable DASH manifest', 'Manifest DASH non leggibile'),
        );
      }
      if (dash.protected) {
        throw StreamUnavailable(
          tr('Channel protected by DRM', 'Canale protetto da DRM'),
          protected: true,
        );
      }
    }
    return _Playlist(text, up.uri, now, dash: dash, skew: skew);
  }

  void _sendPlaylist(
    HttpRequest req,
    _HlsSession session,
    _Playlist playlist,
    String query,
    int? maxHeight,
  ) {
    session.touch(null, req.connectionInfo?.remoteAddress.address);
    _writePlaylist(
      req,
      session,
      playlist,
      query,
      '${session.channel.id}/',
      maxHeight: maxHeight,
    );
  }

  /// Relative addresses: they also work behind a proxy with a prefix.
  void _writePlaylist(
    HttpRequest req,
    _HlsSession session,
    _Playlist playlist,
    String query,
    String prefix, {
    int? maxHeight,
  }) {
    String link(Uri uri, {DashTemplate? template, String start = ''}) {
      final name = Hmac(
        sha256,
        _secret,
      ).convert(utf8.encode('${session.channel.id}\n$uri')).toString();
      session.add(
        name,
        _Target(
          uri,
          session.headers,
          session.variant,
          session.jar,
          template: template,
        ),
      );
      final own = template?.query ?? '';
      return '$start$name?${own.isEmpty ? '' : '$own&'}$query';
    }

    final out = switch (playlist.dash) {
      final dash? => dash.rewrite(
        playlist.uri,
        link: (t, {nested = false}) =>
            link(t.key, template: t, start: nested ? '' : prefix),
        now: DateTime.now().add(playlist.skew),
      ),
      null => rewriteHls(
        maxHeight == null ? playlist.text : limitHls(playlist.text, maxHeight),
        playlist.uri,
        (uri) => link(uri, start: prefix),
      ),
    };
    final bytes = utf8.encode(out);
    req.response
      ..headers.set(
        HttpHeaders.contentTypeHeader,
        playlist.dash == null
            ? 'application/vnd.apple.mpegurl'
            : 'application/dash+xml',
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

  /// A film stays paused for as long as one likes: its pieces have the same
  /// addresses when it is resumed.
  void _pruneSessions(DateTime now) {
    _sessions.removeWhere(
      (_, s) =>
          now.difference(s.lastUsed) >
          (s.hasEnd ? const Duration(hours: 12) : const Duration(minutes: 10)),
    );
    while (_sessions.length > _maxSessions) {
      _sessions.remove(
        _sessions.entries
            .reduce(
              (a, b) => a.value.lastUsed.isBefore(b.value.lastUsed) ? a : b,
            )
            .key,
      );
    }
  }

  static const _maxSessions = 200;

  /// How long a segment stays in memory. Its name normally never changes
  /// content; but there are encoders that use a few names in turn, and say so.
  static Duration _keptFor(String? cacheControl) {
    final c = cacheControl?.toLowerCase() ?? '';
    final age = RegExp(r'max-age=(\d+)').firstMatch(c)?[1];
    final said = c.contains('no-cache') || c.contains('no-store')
        ? Duration.zero
        : age == null
        ? _partTtl
        : Duration(seconds: int.tryParse(age) ?? 0);
    // Whoever watches the same channel is a few seconds away.
    const least = Duration(seconds: 8);
    return said < least
        ? least
        : said > _partTtl
        ? _partTtl
        : said;
  }
}

enum _Kind { live, file, playlist, dash, page }

/// Open response of a source, with the beginning already read to understand
/// what it is.
final class _Upstream {
  _Upstream(this._res, this.uri, this.headers, this.variant, this.jar)
    : _zipped = (_res.headers.joined('content-encoding') ?? '')
          .toLowerCase()
          .contains('gzip') {
    _it = StreamIterator(_zipped ? _res.transform(gzip.decoder) : _res);
  }

  final HttpClientResponse _res;
  final bool _zipped;
  late final StreamIterator<List<int>> _it;

  /// Final address, after the redirects.
  final Uri uri;
  final Map<String, String> headers;
  final ChannelVariant variant;
  final SourceCookies jar;
  final _head = BytesBuilder();
  late final _Kind kind;

  /// Already read, if it is a DASH channel.
  _Playlist? manifest;
  bool _cancelled = false;
  bool _listened = false;
  bool _ended = false;

  int get status => _res.statusCode;
  int get length => _zipped ? -1 : _res.contentLength;
  bool get isEmpty => _head.isEmpty;
  String? header(String name) => _res.headers.first(name);
  String? get cacheControl =>
      _res.headers.joined(HttpHeaders.cacheControlHeader);

  /// A playlist, also when only a part of it came.
  bool get isManifest =>
      kind == _Kind.playlist ||
      kind == _Kind.dash ||
      contentType.toLowerCase().contains('mpegurl') ||
      RegExp(r'\.(m3u8?|mpd)$', caseSensitive: false).hasMatch(uri.path);
  String get contentType =>
      header(HttpHeaders.contentTypeHeader) ?? 'application/octet-stream';

  Future<void> peek({required bool isPart}) async {
    _listened = true;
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
    } else if (start.startsWith('<!doctype html') ||
        start.startsWith('<html') ||
        // Scripts often say it of anything they send: the bytes decide.
        type.startsWith('text/html') &&
            (start.isEmpty || start.startsWith('<'))) {
      kind = _Kind.page;
    } else if (!isPart &&
        (type.startsWith('application/json') ||
            type.startsWith('text/plain') &&
                bytes.every((b) => b >= 32 && b < 127 || b == 10 || b == 13))) {
      // "Too many connections", answered as if all were well.
      kind = _Kind.page;
    } else if (length >= 0 ||
        status == HttpStatus.partialContent ||
        StreamHub.isFile(variant)) {
      kind = _Kind.file;
    } else {
      kind = _Kind.live;
    }
  }

  /// The whole content, beginning included. Without data for [stall] it ends
  /// with a [TimeoutException].
  ///
  /// The limit is here and not on the outside: a `timeout` around an `async*`
  /// stream cannot stop it while it waits for the source.
  Stream<List<int>> chunks(Duration stall) async* {
    if (_head.isNotEmpty) yield _head.takeBytes();
    while (!_ended && await _it.moveNext().timeout(stall)) {
      yield _it.current;
    }
  }

  /// Keeps what arrives, up to [max] bytes: `true` if that is all.
  Future<bool> gather(int max, Duration stall) async {
    try {
      while (_head.length <= max) {
        if (!await _it.moveNext().timeout(stall)) return _ended = true;
        _head.add(_it.current);
      }
      return false;
    } on Object {
      await cancel();
      throw StreamUnavailable(
        tr('The source was interrupted', 'La sorgente si è interrotta'),
      );
    }
  }

  Future<Uint8List> readAll(Duration stall, {int? max}) async {
    final out = BytesBuilder(copy: false);
    try {
      await for (final c in chunks(stall)) {
        out.add(c);
        if (max != null && out.length > max) {
          throw StreamUnavailable(
            tr('HLS playlist too large', 'Playlist HLS troppo grande'),
          );
        }
      }
    } on StreamUnavailable {
      rethrow;
    } on Object {
      throw StreamUnavailable(
        tr('The source was interrupted', 'La sorgente si è interrotta'),
      );
    } finally {
      await cancel();
    }
    if (length >= 0 && out.length != length) {
      throw StreamUnavailable(
        tr('The source was interrupted', 'La sorgente si è interrotta'),
      );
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
      _listened ? await _it.cancel() : await StreamHub._close(_res);
    } on Object {
      // Already closed.
    }
  }
}

/// A shared continuous stream.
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

  /// Immediately closes the connection to the source (some allow only one).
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
        await for (final chunk in _up.chunks(hub.stallTimeout)) {
          if (_stopped) break;
          lastData = DateTime.now();
          bytes += chunk.length;
          for (final c in clients.toList()) {
            c.add(chunk);
          }
        }
      } on Object {
        // Interrupted or stuck: it is reopened below.
      }
      await _up.cancel();
      if (_stopped) break;
      // Dropped after working for a while: first the same one is retried.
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
        // Never in bursts: even a source that closes right away waits.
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
          // Another format cannot be attached to the same stream.
          await next.cancel();
          hub._cool(next.variant);
        } on StreamUnavailable {
          // No variant for now.
        }
      }
    }
  }
}

/// Channels of a playlist that did not open, since one last did.
final class _Outage {
  _Outage(this.name);

  final String name;
  final since = DateTime.now();
  final failed = <VariantKey>{};
  late DateTime last;
  late String reason;
}

/// A client of a [_Relay], with its queue.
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

/// Where a rewritten name leads.
final class _Target {
  _Target(this.uri, this.headers, this.variant, this.jar, {this.template});

  final Uri uri;
  final SourceCookies jar;
  final Map<String, String> headers;
  final ChannelVariant variant;

  /// For DASH segments: the address is completed with the numbers sent by the
  /// player.
  final DashTemplate? template;
  bool isPlaylist = false;

  /// Its beginning was seen and it is not a playlist.
  bool isPiece = false;

  /// Where it leads with the numbers in [values]; `null` if some are missing.
  _Target? fill(Map<String, String> values) {
    final t = template;
    if (t == null || t.query.isEmpty) return this;
    final to = t.fill(values);
    return to == null ? null : _Target(to, headers, variant, jar);
  }
}

/// Text, address and time of a playlist or of a DASH manifest.
final class _Playlist {
  const _Playlist(
    this.text,
    this.uri,
    this.at, {
    this.dash,
    this.skew = Duration.zero,
  });

  final String text;
  final Uri uri;
  final DateTime at;

  /// `null` = HLS.
  final DashManifest? dash;

  /// How far ahead the source's clock is.
  final Duration skew;
}

/// Content kept in memory briefly. [playlist] is there only for playlists.
final class _Part {
  _Part(this.bytes, this.type, this.keep, {this.playlist, this.hlg})
    : expires = DateTime.now().add(keep);

  final Uint8List bytes;
  final String type;
  final Duration keep;
  final DateTime expires;
  final _Playlist? playlist;

  /// Found in this MP4 header: what to correct in the pieces that follow.
  final SteadyHlg? hlg;
}

final class _HlsSession {
  _HlsSession(this.channel, this.variant, this.since) : lastUsed = since;

  ServedChannel channel;
  final ChannelVariant variant;
  Map<String, String> headers = const {};

  /// Cookies the source gave with the playlist and wants with the pieces.
  SourceCookies jar = SourceCookies();
  final DateTime since;
  DateTime lastUsed;
  int bytes = 0;

  /// The last main playlist.
  _Playlist? master;
  bool dash = false;

  /// What to correct in the pieces; `null` = they pass just as they are.
  SteadyHlg? hlg;

  /// A recorded programme or a film: see [StreamHub._pruneSessions].
  bool innerEnd = false;
  bool get hasEnd =>
      StreamHub.isFile(variant) ||
      innerEnd ||
      (master?.text.contains('#EXT-X-ENDLIST') ?? false);

  bool get isHlg =>
      hlg != null || (!dash && SteadyHlg.inPlaylist(master?.text ?? ''));

  /// Rewritten names, least used first: beyond [_maxTargets] they are
  /// forgotten.
  final targets = <String, _Target>{};
  final _clients = <String, DateTime>{};
  static const _maxTargets = 20000;

  void add(String name, _Target t) {
    final old = targets.remove(name);
    if (old != null) {
      t
        ..isPlaylist = old.isPlaylist
        ..isPiece = old.isPiece;
    }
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
