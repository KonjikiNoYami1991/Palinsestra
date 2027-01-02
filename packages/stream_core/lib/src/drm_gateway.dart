// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart';

import 'drm_relay.dart';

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
    // On a Mac a connection closed before it is accepted is an error of the
    // server's own stream: it concerns nobody.
    runZonedGuarded(
      () => _http.listen((r) => unawaited(_handle(r))),
      (_, _) {},
    );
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
  DrmRelay? _relay;

  /// Serves the page of the official players (YouTube, Twitch), not that of
  /// protected channels.
  bool _official = false;

  var _id = 0;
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
    release();
  }

  /// The open page is no longer wanted: what is opened next waits for another.
  void release() {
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
    _relay = null;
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
    final id = _id + 1;
    _relay = DrmRelay(
      _client,
      session,
      // On whose behalf it was opened: decides which VPN it goes through.
      route: NetworkOptions.targets,
      onRefused: () => _events.add({'ev': 'refused', 'id': id}),
    );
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
      'contentId': ?configs.firstOrNull?.contentId,
      ...options,
    };
    _send(_open!);
  }

  void stop() {
    _open = null;
    _relay = null;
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
      final relay = _relay;
      final target = Uri.tryParse(req.uri.queryParameters['u'] ?? '');
      if (relay == null || req.uri.queryParameters['id'] != '$_id') {
        res.statusCode = HttpStatus.gone;
        return;
      }
      if (name == 'license' && req.method == 'POST') {
        final info = jsonDecode(
          Uri.decodeComponent(req.headers.value('x-drm') ?? '%7B%7D'),
        );
        await relay.license(
          req,
          [for (final part in await req.toList()) ...part],
          system: req.uri.queryParameters['system'] ?? '',
          embedded: target,
          about: info is Map ? info : const {},
        );
        _events.add({
          'ev': 'trace',
          'id': _id,
          'what': 'licence server: ${res.statusCode}',
        });
      } else if (name == 'get' &&
          (req.method == 'GET' || req.method == 'HEAD')) {
        final kind = req.uri.queryParameters['t'];
        final id = '$_id';
        await relay.fetch(
          req,
          target,
          manifest: kind == 'manifest' || kind == 'hls',
          limit: int.tryParse(req.uri.queryParameters['h'] ?? ''),
          link: kind != 'hls'
              ? null
              : (to, {required playlist}) =>
                    '${address.resolve('get')}'
                    '?id=$id&t=${playlist ? 'hls' : 'media'}'
                    '&u=${Uri.encodeQueryComponent('$to')}',
        );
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
}
