// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'drm_license.dart';

/// A protected channel to open in the player page.
final class DrmSession {
  const DrmSession({
    required this.url,
    required this.drm,
    this.headers = const {},
    this.title = '',
  });

  final String url;
  final DrmInfo drm;
  final Map<String, String> headers;
  final String title;
}

/// Serves the protected player's page and acts as its go-between, only on this
/// computer (127.0.0.1, with a secret code in the address).
///
/// Decryption is done **only** by the official DRM module of the browser that
/// opens the page (EME). What passes through here is still encrypted data and
/// ready-made licence requests: it is needed because a web page can neither
/// send the User-Agent and Referer the source asks for, nor read from other
/// sites.
final class DrmGateway {
  DrmGateway._(this._http, this._assets, this._client) {
    _http.listen((r) => unawaited(_handle(r)));
  }

  /// [assets] provides the page's files (`player.html`, `player.js`, …).
  static Future<DrmGateway> start(
    Future<List<int>> Function(String name) assets, {
    HttpClient? client,
  }) async => DrmGateway._(
    await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    assets,
    client ?? NetworkOptions.client(timeout: const Duration(seconds: 15)),
  );

  static const _files = {
    '': ('player.html', 'text/html; charset=utf-8'),
    'player.js': ('player.js', 'text/javascript; charset=utf-8'),
    'shaka-player.js': ('shaka-player.js', 'text/javascript; charset=utf-8'),
    'official': ('official.html', 'text/html; charset=utf-8'),
    'official.js': ('official.js', 'text/javascript; charset=utf-8'),
  };

  final HttpServer _http;
  final Future<List<int>> Function(String name) _assets;
  final HttpClient _client;
  final _token = [
    for (var i = 0, r = Random.secure(); i < 32; i++)
      r.nextInt(16).toRadixString(16),
  ].join();

  WebSocket? _page;
  Map<String, Object?>? _open;
  DrmSession? _session;

  /// Serves the page of the official players (YouTube, Twitch), not that of
  /// protected channels.
  bool _official = false;

  /// On whose behalf it was opened: decides which VPN it goes through.
  List<String> _route = const [];
  var _id = 0;
  final _cookies = <String, Map<String, Cookie>>{};
  final _events = StreamController<Map<String, Object?>>.broadcast();

  Uri get address => Uri.parse('http://127.0.0.1:${_http.port}/$_token/');

  /// The page with the official YouTube or Twitch player.
  Uri get officialAddress => address.resolve('official');

  /// The page is open and answering.
  bool get connected => _page != null;

  /// Messages of the page about the current channel (old ones are discarded).
  Stream<Map<String, Object?>> get events => _events.stream;

  /// From the next opening it serves the other page: the previous one closes.
  void _switch({required bool official}) {
    if (_official == official) return;
    _official = official;
    final old = _page;
    _page = null;
    unawaited(old?.close(4000, 'another page'));
  }

  /// Starts [video] in its service's official player. Nothing of the video
  /// passes through here: the page takes it from the service, and that is all.
  void openOfficial(
    OfficialVideo video, {
    String title = '',
    Map<String, Object?> options = const {},
  }) {
    _switch(official: true);
    _session = null;
    _open = {
      'cmd': 'open',
      'id': ++_id,
      'title': title,
      ...video.toJson(),
      ...options,
    };
    _send(_open!);
  }

  /// Starts [session] in the page, now or as soon as it connects.
  void open(DrmSession session, {Map<String, Object?> options = const {}}) {
    _switch(official: false);
    _session = session;
    _route = NetworkOptions.targets;
    _cookies.clear();
    final configs = session.drm.configs;
    _open = {
      'cmd': 'open',
      'id': ++_id,
      'url': session.url,
      'title': session.title,
      'type': session.drm.manifest,
      'servers': {
        for (final c in configs)
          if (c.licenseUrl != null) c.system.id: 'https://licenza.invalid/',
      },
      'systems': [for (final c in configs) c.system.id],
      'keys': {for (final c in configs) ...c.keys},
      'certificates': {for (final c in configs) c.system.id: ?c.certificate},
      ...options,
    };
    _send(_open!);
  }

  void stop() {
    _open = null;
    _session = null;
    _send({'cmd': 'stop'});
  }

  /// Command for the page (`pause`, `volume`, `seek`, …).
  void command(String name, [Object? value]) =>
      _send({'cmd': name, 'value': value});

  void _send(Map<String, Object?> message) => _page?.add(jsonEncode(message));

  Future<void> close() async {
    await _page?.close().timeout(
      const Duration(seconds: 1),
      onTimeout: () => null,
    );
    _client.close(force: true);
    await _http.close(force: true);
    await _events.close();
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final path = req.uri.pathSegments;
      // The Host header stops sites that pretend to be "127.0.0.1".
      if (req.headers.value(HttpHeaders.hostHeader) !=
              '127.0.0.1:${_http.port}' ||
          path.length != 2 ||
          path.first != _token) {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      res.headers
        ..set(HttpHeaders.cacheControlHeader, 'no-store')
        ..set('Referrer-Policy', 'no-referrer')
        ..set('X-Content-Type-Options', 'nosniff');
      final name = path.last;
      if (name == 'ws' || name == 'official-ws') {
        if (req.headers.value('origin') != address.origin) {
          res.statusCode = HttpStatus.forbidden;
          return;
        }
        return await _connect(
          await WebSocketTransformer.upgrade(req),
          official: name == 'official-ws',
        );
      }
      if (_files[name] case (final file, final type)) {
        res.headers
          ..set(HttpHeaders.contentTypeHeader, type)
          ..set(
            'Content-Security-Policy',
            name == 'official'
                ? _officialPolicy
                : "default-src 'none'; script-src 'self'; style-src 'unsafe-inline'; "
                      "connect-src 'self' ws://127.0.0.1:${_http.port} data:; "
                      "media-src 'self' blob:; worker-src 'self' blob:",
          );
        // YouTube wants to know who hosts its player: only the origin, never
        // the secret code.
        if (name == 'official') {
          res.headers.set('Referrer-Policy', 'strict-origin-when-cross-origin');
        }
        res.add(await _assets(file));
        return;
      }
      final session = _session;
      final target = Uri.tryParse(req.uri.queryParameters['u'] ?? '');
      if (session == null || req.uri.queryParameters['id'] != '$_id') {
        res.statusCode = HttpStatus.gone;
        return;
      }
      if (name == 'license' && req.method == 'POST') {
        await _license(req, session, target);
      } else if (name == 'get' &&
          (req.method == 'GET' || req.method == 'HEAD')) {
        await _relay(req, session, target);
      } else {
        res.statusCode = HttpStatus.notFound;
      }
    } on Object {
      // Source unreachable or page gone. If the headers have already left, all
      // that can be done is close.
      try {
        res.statusCode = HttpStatus.badGateway;
      } on Object {
        // Already halfway.
      }
    } finally {
      if (!(req.uri.pathSegments.lastOrNull ?? '').endsWith('ws') ||
          _page == null) {
        try {
          await res.close();
        } on Object {
          // Page closed.
        }
      }
    }
  }

  /// Only the two official players and their scripts.
  String get _officialPolicy {
    const players = 'https://www.youtube.com https://player.twitch.tv';
    return "default-src 'none'; script-src 'self' $players; "
        "style-src 'unsafe-inline'; frame-src $players; "
        "connect-src 'self' ws://127.0.0.1:${_http.port}";
  }

  Future<void> _connect(WebSocket socket, {required bool official}) async {
    if (official != _official) {
      // A tab left from before: now the other page is served.
      return socket.close(4000, 'another page').then((_) {});
    }
    // A single page: the last one opened.
    unawaited(_page?.close(4000, 'another page'));
    _page = socket..pingInterval = const Duration(seconds: 10);
    _events.add({'ev': 'connected'});
    if (_open case final open?) _send(open);
    socket.listen(
      (data) {
        if (!identical(_page, socket)) return;
        try {
          final m = jsonDecode('$data');
          if (m is Map<String, Object?> && m['id'] == _id) _events.add(m);
        } on FormatException {
          // Not one of our messages.
        }
      },
      onError: (_) {},
      onDone: () {
        if (!identical(_page, socket) || _events.isClosed) return;
        _page = null;
        _events.add({'ev': 'disconnected'});
      },
    );
  }

  // ----------------------------------------------------------------- source

  static bool _isHttp(Uri? u) =>
      u != null &&
      (u.isScheme('http') || u.isScheme('https')) &&
      u.host.isNotEmpty;

  /// Response and address it really comes from. Redirects are followed by hand:
  /// `dart:io` loses the source's headers along the way.
  Future<(HttpClientResponse, Uri)> _fetch(
    String method,
    Uri uri,
    Map<String, String> headers, {
    List<int>? body,
  }) => NetworkOptions.via(
    _route,
    () => _follow(method, uri, headers, body: body),
  );

  Future<(HttpClientResponse, Uri)> _follow(
    String method,
    Uri uri,
    Map<String, String> headers, {
    List<int>? body,
  }) async {
    for (var hop = 0; hop < 10; hop++) {
      final req = await _client.openUrl(method, uri);
      req
        ..followRedirects = false
        ..headers.set(
          HttpHeaders.userAgentHeader,
          NetworkOptions.current.userAgent,
        );
      headers.forEach(req.headers.set);
      final cookies = [
        ?req.headers.value(HttpHeaders.cookieHeader),
        for (final c in _cookies[_site(uri)]?.values ?? const <Cookie>[])
          '${c.name}=${c.value}',
      ];
      if (cookies.isNotEmpty) {
        req.headers.set(HttpHeaders.cookieHeader, cookies.join('; '));
      }
      if (body != null) {
        req
          ..contentLength = body.length
          ..add(body);
      }
      final res = await req.close();
      try {
        final jar = _cookies.putIfAbsent(_site(uri), () => {});
        for (final c in res.cookies) {
          jar[c.name] = c;
        }
      } on Object {
        // Cookies badly written by the server: do without.
      }
      final to = res.headers.value(HttpHeaders.locationHeader);
      if (!const {301, 302, 303, 307, 308}.contains(res.statusCode) ||
          to == null) {
        return (res, uri);
      }
      await res.drain<void>();
      final next = uri.resolve(to);
      if (!_isHttp(next)) break;
      if (next.origin != uri.origin) {
        // Credentials written for one site do not go to another.
        headers = {
          for (final MapEntry(:key, :value) in headers.entries)
            if (!const {'authorization', 'cookie'}.contains(key.toLowerCase()))
              key: value,
        };
      }
      uri = next;
      if (method == 'POST' && res.statusCode < 307) {
        method = 'GET';
        body = null;
      }
    }
    throw HttpException(tr('Too many redirects', 'Troppi rinvii'));
  }

  /// Cookies are valid only for the host that gave them.
  static String _site(Uri u) => u.host.toLowerCase();

  static Map<String, String> _merge(List<Map<String, String>> all) {
    final out = <String, String>{};
    for (final headers in all) {
      for (final MapEntry(:key, :value) in headers.entries) {
        out.removeWhere((k, _) => k.toLowerCase() == key.toLowerCase());
        out[key] = value;
      }
    }
    return out;
  }

  /// Manifest and segments, just as they arrive (still encrypted).
  Future<void> _relay(HttpRequest req, DrmSession s, Uri? target) async {
    final res = req.response;
    if (!_isHttp(target)) {
      res.statusCode = HttpStatus.badRequest;
      return;
    }
    final manifest = req.uri.queryParameters['t'] == 'manifest';
    final range = req.headers.value(HttpHeaders.rangeHeader);
    final (up, from) = await _fetch(
      req.method,
      target!,
      _merge([
        s.headers,
        manifest ? s.drm.manifestHeaders : s.drm.streamHeaders,
        {HttpHeaders.rangeHeader: ?range},
      ]),
    );
    final plain =
        up.compressionState == HttpClientResponseCompressionState.notCompressed;
    res
      ..statusCode = up.statusCode
      ..bufferOutput = false
      ..headers.set('X-Final-Url', Uri.encodeComponent('$from'));
    for (final h in const [
      HttpHeaders.contentTypeHeader,
      HttpHeaders.contentRangeHeader,
      HttpHeaders.acceptRangesHeader,
      HttpHeaders.dateHeader,
      HttpHeaders.lastModifiedHeader,
    ]) {
      if (up.headers.value(h) case final v?) res.headers.set(h, v);
    }
    if (manifest && req.method == 'GET') {
      final bytes = [for (final part in await up.toList()) ...part];
      if (publishedKeysNotAllowed(s.drm, latin1.decode(bytes))) {
        res.statusCode = HttpStatus.forbidden;
        _events.add({'ev': 'refused', 'id': _id});
        return;
      }
      res.add(bytes);
      return;
    }
    if (plain && up.contentLength >= 0) res.contentLength = up.contentLength;
    await res.addStream(up);
  }

  /// Delivers the DRM module's request to the licence server.
  Future<void> _license(HttpRequest req, DrmSession s, Uri? embedded) async {
    final system = DrmSystem.parse(req.uri.queryParameters['system'] ?? '');
    final config = s.drm.configs.where((c) => c.system == system).firstOrNull;
    final info = jsonDecode(
      Uri.decodeComponent(req.headers.value('x-drm') ?? '%7B%7D'),
    );
    final meta = info is Map ? info : const <Object?, Object?>{};
    final c = LicenseChallenge(
      [for (final part in await req.toList()) ...part],
      sessionId: '${meta['session'] ?? ''}',
      keyId: '${meta['kid'] ?? ''}',
      initData: base64.decode('${meta['init'] ?? ''}'),
    );
    final template = config?.licenseUrl;
    final uri = template == null
        ? embedded
        : Uri.tryParse(licenseUrl(template, c));
    if (config == null || !_isHttp(uri)) {
      req.response.statusCode = HttpStatus.badRequest;
      return;
    }
    // A server that wants the request in the address wants it as GET.
    final get =
        config.useGet ||
        (template != null && template.contains('{CHA-') && config.body == null);
    final (up, _) = await _fetch(
      get ? 'GET' : 'POST',
      uri!,
      _merge([
        s.headers,
        {HttpHeaders.contentTypeHeader: _licenseType(config.system)},
        // PlayReady: SOAPAction and the like are written by the DRM module.
        if (meta['headers'] case final Map<Object?, Object?> h)
          {for (final e in h.entries) '${e.key}': '${e.value}'},
        config.headers,
      ]),
      body: get ? null : licenseBody(config, c),
    );
    final bytes = [for (final part in await up.toList()) ...part];
    if (up.statusCode < 200 || up.statusCode >= 300) {
      req.response.statusCode = up.statusCode;
      return;
    }
    req.response.add(licenseFrom(config, bytes));
  }

  static String _licenseType(DrmSystem system) => switch (system) {
    DrmSystem.playready => 'text/xml; charset=utf-8',
    DrmSystem.clearkey => 'application/json',
    _ => 'application/octet-stream',
  };
}

/// True if the playlist carries keys in clear (or a server that gives them) for
/// a channel the broadcaster protects **only** with a commercial DRM: the
/// broadcaster did not publish them, so they are not used. Real ClearKey,
/// declared by the manifest, passes.
bool publishedKeysNotAllowed(DrmInfo drm, String manifest) {
  if (!drm.configs.any((c) => c.keys.isNotEmpty) &&
      !drm.configs.every((c) => c.system == DrmSystem.clearkey)) {
    return false;
  }
  final m = manifest.toLowerCase();
  const commercial = [
    'edef8ba9-79d6-4ace-a3c8-27dcd51d21ed', // Widevine
    '9a04f079-9840-4286-ab92-e65be0885f95', // PlayReady
    'com.microsoft.playready',
    'com.widevine',
    'com.apple.streamingkeydelivery', // FairPlay
    '94ce86fb-07ff-4f43-adb8-93d2fa968ca2',
  ];
  const open = [
    'e2719d58-a985-b3c9-781a-b030af78d30e', // ClearKey (DASH-IF)
    '1077efec-c0b2-4d02-ace3-3c1e52e2fb4b', // ClearKey (W3C)
    'org.w3.clearkey',
  ];
  return commercial.any(m.contains) && !open.any(m.contains);
}
