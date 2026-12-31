// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:epg_core/epg_core.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/storage_core.dart';

import 'library_controller.dart';
import 'parental.dart';
import 'settings.dart';

/// Finestre staccate: ognuna è un altro processo dello stesso programma, con
/// il suo player, spostabile su un altro schermo. Non apre archivi né
/// portachiavi: canali e preferenze arrivano da qui, attraverso un
/// collegamento locale (127.0.0.1) protetto da una chiave usa e getta.
///
/// Messaggi: un oggetto JSON per riga.
class DetachedWindows extends ChangeNotifier {
  DetachedWindows({
    required this.library,
    required this.settings,
    this.parental,
    this.resolver,
    this.start = _startProcess,
  }) {
    _routes = NetworkOptions.routesChanges.listen((routes) {
      for (final s in _open) {
        _send(s, {'routes': routes.toJson()});
      }
    });
  }

  late final StreamSubscription<NetworkRoutes> _routes;

  /// Variabile con cui la finestra sa dove collegarsi (`porta:chiave`).
  static const variable = 'PALINSESTRA_FINESTRA';

  final LibraryController library;
  final AppSettings settings;
  final ParentalControl? parental;
  final PluginResolver? resolver;

  /// Avvia un'altra copia del programma (sostituibile nei test).
  final Future<void> Function(Map<String, String> environment) start;

  /// Riporta un canale nella finestra principale.
  void Function(ChannelNode channel)? onReturn;

  ServerSocket? _server;

  /// Finestre avviate e non ancora collegate: chiave → canale da aprire.
  final _waiting = <String, ChannelNode>{};
  final _open = <Socket>{};

  /// Finestre aperte adesso.
  int get count => _open.length;

  static Future<void> _startProcess(Map<String, String> environment) async {
    final p = await Process.start(
      Platform.resolvedExecutable,
      const [],
      environment: environment,
    );
    // Le uscite vanno lette, altrimenti prima o poi il processo si blocca.
    unawaited(p.stdout.drain<void>());
    unawaited(p.stderr.drain<void>());
  }

  /// Apre [channel] in una finestra nuova. Lancia se non ci riesce.
  Future<void> open(ChannelNode channel) async {
    final server = _server ??=
        await ServerSocket.bind(InternetAddress.loopbackIPv4, 0)
          ..listen(_accept);
    final random = Random.secure();
    final key = [
      for (var i = 0; i < 32; i++) random.nextInt(16).toRadixString(16),
    ].join();
    _waiting[key] = channel;
    Timer(const Duration(minutes: 1), () => _waiting.remove(key));
    try {
      await start({variable: '${server.port}:$key'});
    } on Object {
      _waiting.remove(key);
      rethrow;
    }
  }

  void _accept(Socket socket) {
    ChannelNode? first;
    void close() {
      if (_open.remove(socket)) notifyListeners();
      socket.destroy();
    }

    unawaited(socket.done.then<void>((_) {}, onError: (_) {}));
    messagesOf(socket).listen(
      (m) async {
        if (first == null) {
          first = _waiting.remove(m['key']);
          if (first == null) return close();
          _open.add(socket);
          notifyListeners();
          _send(socket, _hello(first!));
          return;
        }
        switch (m) {
          case {'resolve': final int id, 'url': final String url}:
            final targets = [
              for (final t in m['route'] as List? ?? const []) '$t',
            ];
            _send(socket, {
              'id': id,
              ...await NetworkOptions.via(targets, () => _resolve(url)),
            });
          case {'locked': final int id}:
            _send(socket, {'id': id, 'locked': parental?.active ?? false});
          case {'now': final int id, 'channel': final String key}:
            _send(socket, {'id': id, ..._guideOn(key)});
          case {'back': final String key}:
            if (_find(key) case final c?) onReturn?.call(c);
            close();
        }
      },
      onError: (_) => close(),
      onDone: close,
      cancelOnError: true,
    );
  }

  ChannelNode? _find(String key) =>
      library.library?.allChannels.where((c) => c.key.value == key).firstOrNull;

  /// Programma in onda e successivo (niente = non si sa, o la guida sta
  /// arrivando).
  Map<String, Object?> _guideOn(String key) {
    final c = _find(key);
    if (c == null) return const {};
    final guide = library.nowNext(c.primary);
    Map<String, Object?>? pack(EpgProgramme? p) => p == null
        ? null
        : {
            'title': p.title,
            'start': p.start.millisecondsSinceEpoch,
            'stop': ?p.stop?.millisecondsSinceEpoch,
          };
    return {'now': ?pack(guide?.now), 'next': ?pack(guide?.next)};
  }

  Future<Map<String, Object?>> _resolve(String url) async {
    try {
      final r = resolver;
      if (r == null || !r.handles(url)) {
        throw const WltvException(
          'unavailable',
          'Qui manca il componente dei canali WorldLiveTV',
        );
      }
      final s = await r.resolve(url);
      return {'url': s.url, 'headers': s.headers, 'drm': ?s.drm?.toJson()};
    } on WltvException catch (e) {
      return {'error': e.code, 'message': e.message};
    }
  }

  Map<String, Object?> _hello(ChannelNode first) {
    final lib = library.library;
    final lock = parental;
    final seen = <ChannelKey>{};
    return {
      'channel': first.key.value,
      'settings': settings.shared(),
      // Le VPN le tiene la finestra principale: qui arrivano i loro proxy.
      'routes': NetworkOptions.routes.toJson(),
      'channels': [
        for (final c in lib?.allChannels ?? const <ChannelNode>[])
          // I canali bloccati non escono dalla finestra col controllo
          // parentale; quello scelto ha già passato il PIN.
          if (c.key == first.key ||
              !(library.isHidden(c) ||
                  (lock != null && lock.requiresPin(c, lib!))))
            if (seen.add(c.key)) channelToJson(c, number: library.numberOf(c)),
      ],
    };
  }

  static void _send(Socket socket, Map<String, Object?> message) {
    try {
      socket.add(utf8.encode('${jsonEncode(message)}\n'));
    } on Object {
      // Finestra già chiusa.
    }
  }

  Future<void> close() async {
    for (final s in _open.toList()) {
      s.destroy();
    }
    _open.clear();
    await _routes.cancel();
    await _server?.close();
  }
}

/// Messaggi in arrivo su [socket]; ciò che non si capisce si salta.
Stream<Map<String, Object?>> messagesOf(Socket socket) => socket
    .cast<List<int>>()
    .transform(utf8.decoder)
    .transform(const LineSplitter())
    .map((line) {
      try {
        final m = jsonDecode(line);
        return m is Map<String, Object?> ? m : const <String, Object?>{};
      } on FormatException {
        return const <String, Object?>{};
      }
    });

/// Il necessario per guardare [c] da un'altra finestra.
Map<String, Object?> channelToJson(ChannelNode c, {num? number}) => {
  'key': c.key.value,
  'logo': ?c.primary.entry.attribute('tvg-logo'),
  'number': ?number,
  'variants': [
    for (final v in c.variants)
      {
        'title': v.title,
        'url': v.entry.streamUrl,
        'headers': v.streamHeaders,
        'source': v.source.name,
        'class': v.failoverClass,
        'route': v.route,
        if (v.excludedFromFailover) 'alone': true,
        'drm': ?v.drm?.toJson(),
      },
  ],
};

ChannelNode? channelFromJson(Object? data) {
  if (data case {
    'key': final String key,
    'variants': final List<Object?> variants,
  }) {
    final all = <ChannelVariant>[];
    for (final v in variants) {
      if (v case {
        'title': final String title,
        'url': final String url,
        'headers': final Map<String, Object?> headers,
        'source': final String source,
        'class': final int failover,
      }) {
        all.add(
          _DetachedVariant(
            source: PlaylistSource(
              id: 's${all.length}',
              name: source,
              kind: SourceKind.url,
              location: '',
            ),
            entry: M3uEntry.create(
              title: title,
              url: url,
              attributes: {
                if (data['logo'] case final String logo) 'tvg-logo': logo,
                if (data['number'] case final num n) 'tvg-chno': '$n',
              },
            ),
            key: VariantKey('s${all.length}', title, all.length),
            order: all.length,
            nameKey: title,
            excludedFromFailover: v['alone'] == true,
            headers: {for (final e in headers.entries) e.key: '${e.value}'},
            drm: DrmInfo.fromJson(v['drm']),
            route: [for (final t in v['route'] as List? ?? const []) '$t'],
          )..failoverClass = failover,
        );
      }
    }
    if (all.isNotEmpty) return ChannelNode(ChannelKey(key), all);
  }
  return null;
}

/// Variante con le intestazioni già pronte.
class _DetachedVariant extends ChannelVariant {
  _DetachedVariant({
    required super.source,
    required super.entry,
    required super.key,
    required super.order,
    required super.nameKey,
    required super.excludedFromFailover,
    required this.headers,
    required this.drm,
    required this.route,
  });

  @override
  final List<String> route;

  @override
  final DrmInfo? drm;

  final Map<String, String> headers;

  @override
  Map<String, String> get streamHeaders => {...headers};
}

/// Il capo del collegamento dalla parte della finestra staccata.
class DetachedLink implements PluginResolver {
  DetachedLink._(this._socket);

  final Socket _socket;
  final _answers = <int, Completer<Map<String, Object?>>>{};
  int _next = 0;

  late final List<ChannelNode> channels;
  late final ChannelNode first;
  late final AppSettings settings;

  final _closed = Completer<void>();

  /// La finestra principale si è chiusa.
  Future<void> get closed => _closed.future;

  /// [address] è il valore di [DetachedWindows.variable].
  static Future<DetachedLink> connect(String address) async {
    final parts = address.split(':');
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      int.parse(parts.first),
      timeout: const Duration(seconds: 10),
    );
    final link = DetachedLink._(socket);
    unawaited(socket.done.then<void>((_) {}, onError: (_) {}));
    final hello = Completer<Map<String, Object?>>();
    void end() {
      if (!hello.isCompleted) {
        hello.completeError(const SocketException('Collegamento rifiutato'));
      }
      if (!link._closed.isCompleted) link._closed.complete();
      for (final a in link._answers.values) {
        a.complete(const {});
      }
      link._answers.clear();
    }

    messagesOf(socket).listen(
      (m) {
        if (m.containsKey('routes')) {
          NetworkOptions.routes = NetworkRoutes.fromJson(m['routes']);
        }
        if (!hello.isCompleted) return hello.complete(m);
        link._answers.remove(m['id'])?.complete(m);
      },
      onError: (_) => end(),
      onDone: end,
      cancelOnError: true,
    );
    DetachedWindows._send(socket, {'key': parts.last});
    final m = await hello.future.timeout(const Duration(seconds: 20));
    link.channels = [
      for (final c in m['channels'] as List<Object?>? ?? const [])
        ?channelFromJson(c),
    ];
    link.first = link.channels.firstWhere((c) => c.key.value == m['channel']);
    link.settings = AppSettings.fromJson(
      m['settings'] as Map<String, Object?>? ?? const {},
    );
    return link;
  }

  Future<Map<String, Object?>> _ask(
    Map<String, Object?> Function(int id) message,
  ) {
    if (_closed.isCompleted) return Future.value(const {});
    final id = _next++;
    final answer = _answers[id] = Completer();
    DetachedWindows._send(_socket, message(id));
    return answer.future;
  }

  /// In onda e subito dopo su [channel], se la guida lo sa.
  Future<NowNext?> nowOn(ChannelNode channel) async {
    final m = await _ask((id) => {'now': id, 'channel': channel.key.value});
    EpgProgramme? unpack(Object? p) => switch (p) {
      {'title': final String title, 'start': final int start} => EpgProgramme(
        channelId: channel.key.value,
        titles: [EpgText(title)],
        start: DateTime.fromMillisecondsSinceEpoch(start, isUtc: true),
        stop: switch (p['stop']) {
          final int stop => DateTime.fromMillisecondsSinceEpoch(
            stop,
            isUtc: true,
          ),
          _ => null,
        },
      ),
      _ => null,
    };
    final now = unpack(m['now']), next = unpack(m['next']);
    return now == null && next == null ? null : (now: now, next: next);
  }

  /// Il controllo parentale adesso blocca (anche se la finestra principale non
  /// risponde): qui non c'è dove scrivere il PIN.
  Future<bool> locked() async =>
      (await _ask((id) => {'locked': id}))['locked'] != false;

  /// Il canale torna nella finestra principale.
  Future<void> giveBack(ChannelNode channel) async {
    DetachedWindows._send(_socket, {'back': channel.key.value});
    await _socket.flush();
  }

  @override
  bool handles(String url) => url.toLowerCase().startsWith('plugin://');

  @override
  Future<ResolvedStream> resolve(String url) async {
    final m = await _ask(
      (id) => {'resolve': id, 'url': url, 'route': NetworkOptions.targets},
    );
    if (m['url'] is String) return ResolvedStream.fromJson(m);
    throw WltvException(
      m['error'] as String? ?? 'unavailable',
      m['message'] as String? ?? 'La finestra principale non risponde',
    );
  }

  void close() => _socket.destroy();
}
