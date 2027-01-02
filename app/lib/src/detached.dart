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
import 'package:storage_core/language.dart';

import 'library_controller.dart';
import 'parental.dart';
import 'settings.dart';

/// Detached windows: each is another process of the same program, with its own
/// player, that can be moved to another screen. It opens neither databases nor
/// keychain: channels and preferences come from here, through a local
/// connection (127.0.0.1) protected by a single-use key.
///
/// Messages: one JSON object per line.
class DetachedWindows extends ChangeNotifier {
  DetachedWindows({
    required this.library,
    required this.settings,
    this.parental,
    this.resolver,
    this.start = _startProcess,
    this.patience = const Duration(seconds: 30),
  }) {
    parental?.addListener(_sendBlocked);
    _routes = NetworkOptions.routesChanges.listen((routes) {
      for (final s in _open) {
        _send(s, {'routes': routes.toJson()});
      }
    });
  }

  late final StreamSubscription<NetworkRoutes> _routes;

  /// Variable that tells the window where to connect (`port:key`).
  static const variable = 'PALINSESTRA_FINESTRA';

  final LibraryController library;
  final AppSettings settings;
  final ParentalControl? parental;
  final PluginResolver? resolver;

  /// Starts another copy of the program, and says when it has [ended]
  /// (replaceable in tests).
  final Future<void> Function(
    Map<String, String> environment,
    void Function() ended,
  )
  start;

  /// How long a started window may take to connect.
  final Duration patience;

  /// Brings a channel back to the main window.
  void Function(ChannelNode channel)? onReturn;

  ServerSocket? _server;

  /// Windows started and not yet connected, by key.
  final _waiting = <String, ({ChannelNode channel, Completer<void> arrived})>{};
  final _open = <Socket>{};

  /// Windows open right now.
  int get count => _open.length;

  static Future<void> _startProcess(
    Map<String, String> environment,
    void Function() ended,
  ) async {
    final p = await Process.start(
      Platform.resolvedExecutable,
      const [],
      environment: environment,
    );
    // The outputs must be read, otherwise the process sooner or later blocks.
    unawaited(p.stdout.drain<void>());
    unawaited(p.stderr.drain<void>());
    unawaited(p.exitCode.then((_) => ended()));
  }

  /// Opens [channel] in a new window, and waits for it to arrive. Throws if it
  /// does not.
  Future<void> open(ChannelNode channel) async {
    final server = _server ??=
        await ServerSocket.bind(InternetAddress.loopbackIPv4, 0)
          ..listen(_accept);
    final random = Random.secure();
    final key = [
      for (var i = 0; i < 32; i++) random.nextInt(16).toRadixString(16),
    ].join();
    final arrived = Completer<void>();
    // If it ends while [start] is still in progress nobody is listening yet.
    arrived.future.ignore();
    _waiting[key] = (channel: channel, arrived: arrived);
    try {
      await start({variable: '${server.port}:$key'}, () {
        if (arrived.isCompleted) return;
        arrived.completeError(StateError('The window closed at once'));
      });
      await arrived.future.timeout(patience);
    } finally {
      _waiting.remove(key);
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
          final asked = _waiting.remove(m['key']);
          if (asked == null) return close();
          first = asked.channel;
          _open.add(socket);
          notifyListeners();
          _send(socket, _hello(first!));
          if (!asked.arrived.isCompleted) asked.arrived.complete();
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
            final c = _find(key) ?? (first!.key.value == key ? first : null);
            if (c != null) onReturn?.call(c);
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

  /// Programme on air and the next one (nothing = unknown, or the guide is on
  /// its way).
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
        throw WltvException(
          'unavailable',
          tr(
            'The WorldLiveTV channel component is missing here',
            'Qui manca il componente dei canali WorldLiveTV',
          ),
        );
      }
      final s = await r.resolve(url);
      return {'url': s.url, 'headers': s.headers, 'drm': ?s.drm?.toJson()};
    } on WltvException catch (e) {
      return {'error': e.code, 'message': e.message};
    }
  }

  /// Channels that take the PIN now: there is nowhere to type it in the
  /// windows, which keep them closed.
  List<String> _blocked() {
    final lib = library.library, lock = parental;
    return [
      if (lib != null && lock != null && lock.active)
        for (final c in lib.allChannels)
          if (lock.requiresPin(c, lib)) c.key.value,
    ];
  }

  /// Unlocked, locked again, or other blocks chosen.
  void _sendBlocked() {
    if (_open.isEmpty) return;
    final message = {'blocked': _blocked()};
    for (final s in _open) {
      _send(s, message);
    }
  }

  Map<String, Object?> _hello(ChannelNode first) {
    final lib = library.library;
    final lock = parental;
    final seen = <ChannelKey>{};
    final links = lib == null ? const <String, String>{} : wltvLinks(lib);
    return {
      'channel': first.key.value,
      'settings': settings.shared(),
      // The main window holds the VPNs: their proxies arrive here.
      'routes': NetworkOptions.routes.toJson(),
      'blocked': _blocked(),
      'channels': [
        // The chosen one is always there, even if an update of the playlist has
        // just removed it.
        for (final c in [...?lib?.allChannels, first])
          // Blocked channels do not leave the window with parental control; the
          // chosen one has already passed the PIN.
          if (c.key == first.key ||
              !(library.isHidden(c) ||
                  (lock != null && lock.requiresPin(c, lib!))))
            if (seen.add(c.key))
              channelToJson(c, number: library.numberOf(c), links: links),
      ],
    };
  }

  static void _send(Socket socket, Map<String, Object?> message) {
    try {
      socket.add(utf8.encode('${jsonEncode(message)}\n'));
    } on Object {
      // Window already closed.
    }
  }

  Future<void> close() async {
    for (final s in _open.toList()) {
      s.destroy();
    }
    _open.clear();
    parental?.removeListener(_sendBlocked);
    await _routes.cancel();
    await _server?.close();
  }
}

/// Messages arriving on [socket]; whatever is not understood is skipped.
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

/// What is needed to watch [c] from another window.
/// [links]: the WorldLiveTV ones (see [wltvLinks]), for what a server cannot relay.
Map<String, Object?> channelToJson(
  ChannelNode c, {
  num? number,
  Map<String, String> links = const {},
}) => {
  'key': c.key.value,
  'logo': ?logoOf(c.primary),
  'number': ?number,
  'variants': [
    for (final v in c.variants)
      {
        'title': v.title,
        'url':
            (v.protection == Protection.protected &&
                    ServerAdmin.parseStream(v.entry.streamUrl) != null &&
                    !ServerLocks.shared.closes(v.entry)
                ? links[v.nameKey]
                : null) ??
            ServerLocks.shared.urlFor(v.entry.streamUrl),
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

/// Variant with its headers already prepared.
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

/// The detached window's end of the connection.
class DetachedLink extends ChangeNotifier implements PluginResolver {
  DetachedLink._(this._socket);

  final Socket _socket;
  final _answers = <int, Completer<Map<String, Object?>>>{};
  int _next = 0;

  late final List<ChannelNode> channels;
  late final ChannelNode first;
  late final AppSettings settings;

  /// Channels that take the PIN now. Notifies when they change.
  Set<String> _blocked = const {};
  List<ChannelNode>? _allowed;

  bool allows(ChannelNode channel) => !_blocked.contains(channel.key.value);

  /// The [channels] that can be watched now.
  List<ChannelNode> get allowed => _blocked.isEmpty
      ? channels
      : _allowed ??= channels.where(allows).toList();

  final _closed = Completer<void>();

  /// The main window has closed.
  Future<void> get closed => _closed.future;

  /// [address] is the value of [DetachedWindows.variable].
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
        hello.completeError(
          SocketException(tr('Connection refused', 'Collegamento rifiutato')),
        );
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
        if (m['blocked'] case final List<Object?> keys) {
          link
            .._blocked = {for (final k in keys) '$k'}
            .._allowed = null
            ..notifyListeners();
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

  /// On air and right after on [channel], if the guide knows.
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

  /// Parental control is blocking now (also if the main window does not
  /// answer): there is nowhere to type the PIN here.
  Future<bool> locked() async =>
      (await _ask((id) => {'locked': id}))['locked'] != false;

  /// The channel goes back to the main window.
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
      m['message'] as String? ??
          tr(
            'The main window does not answer',
            'La finestra principale non risponde',
          ),
    );
  }

  void close() => _socket.destroy();
}
