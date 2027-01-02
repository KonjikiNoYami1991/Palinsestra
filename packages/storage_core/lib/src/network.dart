// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:storage_core/language.dart';

/// Network preferences for the whole process: proxy, waits, User-Agent. Each
/// isolate has its own: whoever changes them also sends them to the databases'
/// one.
final class NetworkOptions {
  const NetworkOptions({
    this.proxy,
    this.timeout = defaultTimeout,
    this.userAgent = defaultUserAgent,
    this.saving = false,
  });

  static const defaultTimeout = Duration(seconds: 30);
  static const defaultUserAgent = 'Palinsestra';

  static NetworkOptions current = const NetworkOptions();

  /// `host:port` of an HTTP proxy; `null` = that of the environment variables
  /// (`HTTP_PROXY`, `HTTPS_PROXY`), if any.
  final String? proxy;

  /// Maximum wait for connecting.
  final Duration timeout;
  final String userAgent;

  /// Data saving: playlists and guides from the Internet are updated by
  /// themselves once a day at most (see [interval]).
  final bool saving;

  /// How often [address] is updated by itself, when [every] was chosen. What is
  /// at home costs nothing and keeps its own pace.
  static Duration interval(String address, Duration every) {
    const day = Duration(days: 1);
    if (!current.saving || every >= day) return every;
    final host = Uri.tryParse(address)?.host ?? '';
    return host.isNotEmpty && isLocal(host) ? every : day;
  }

  /// Proxy typed by hand, cleaned up: the leading `http://` and the trailing
  /// slash are not needed. [FormatException] if it is not an HTTP proxy
  /// `host:port`.
  static String? parseProxy(String text) {
    var t = text.trim();
    if (t.isEmpty) return null;
    if (!t.contains('://')) t = 'http://$t';
    final uri = Uri.tryParse(t);
    if (uri == null || uri.scheme != 'http') {
      throw FormatException(
        tr(
          'An HTTP proxy is needed, such as 192.168.1.5:3128',
          'Serve un proxy HTTP, come 192.168.1.5:3128',
        ),
      );
    }
    if (uri.userInfo.isNotEmpty) {
      throw FormatException(
        tr(
          'Proxies with a user name are not supported',
          'Proxy con nome utente non gestiti',
        ),
      );
    }
    if (uri.host.isEmpty ||
        uri.host.contains('%') ||
        // `hasPort` keeps quiet about port 80.
        !RegExp(r':\d+/?$').hasMatch(t) ||
        uri.port < 1 ||
        uri.port > 65535 ||
        !(uri.path.isEmpty || uri.path == '/') ||
        uri.hasQuery) {
      throw FormatException(
        tr(
          'Type address and port: 192.168.1.5:3128',
          'Scrivi indirizzo e porta: 192.168.1.5:3128',
        ),
      );
    }
    final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
    return '$host:${uri.port}';
  }

  /// The computer itself and the home network never go through the proxy.
  static bool isLocal(String host) {
    final ip = InternetAddress.tryParse(host);
    if (ip == null) {
      final h = host.toLowerCase();
      return !h.contains('.') || h.endsWith('.local') || h.endsWith('.lan');
    }
    if (ip.isLoopback || ip.isLinkLocal) return true;
    final b = ip.rawAddress;
    return b.length == 4
        ? b[0] == 10 ||
              b[0] == 172 && b[1] >= 16 && b[1] < 32 ||
              b[0] == 192 && b[1] == 168
        : b[0] & 0xfe == 0xfc;
  }

  /// VPNs that are on and what goes through them. These too must be given to
  /// every isolate. When they change, the direct connections that now belong to
  /// a VPN are closed: they start again by themselves, but through the tunnel.
  static NetworkRoutes get routes => _routes;
  static NetworkRoutes _routes = const NetworkRoutes();
  static set routes(NetworkRoutes value) {
    if (value == _routes) return;
    _routes = value;
    for (final MapEntry(key: socket, value: (host, targets))
        in _direct.entries.toList()) {
      if (tunnelFor(targets)?.covers(host) ?? false) socket.destroy();
    }
    _routesChanges.add(value);
  }

  static final _routesChanges = StreamController<NetworkRoutes>.broadcast(
    sync: true,
  );

  /// VPNs switched on, off and restarted, and changes to the rules.
  static Stream<NetworkRoutes> get routesChanges => _routesChanges.stream;

  static final _zoneKey = Object();

  /// Runs [body], and everything that comes from it, on behalf of [targets] (a
  /// channel, its groups, its playlist: from the most specific to the widest).
  /// Network requests follow the first rule they find.
  static R via<R>(List<String> targets, R Function() body) =>
      runZoned(body, zoneValues: {_zoneKey: targets});

  /// On whose behalf work is being done now (see [via]).
  static List<String> get targets =>
      Zone.current[_zoneKey] as List<String>? ?? const [];

  /// The VPN [targets] go through now; `null` = normal network, also because
  /// the VPN is down and blocking was not requested.
  static NetworkTunnel? tunnelFor(List<String> targets) {
    final t = _routes.of(targets);
    return t == null || (t.proxy == null && !t.block) ? null : t;
  }

  /// Like [tunnelFor], for whoever work is being done for now.
  static NetworkTunnel? get tunnel => tunnelFor(targets);

  /// Connections open outside the tunnels, except those at home.
  static final _direct = <Socket, (String, List<String>)>{};

  /// Proxy to use for [url], or `null` to go direct. If it must go through a
  /// VPN that is down it throws [VpnDownException].
  String? proxyFor(Uri url) => switch (tunnel) {
    final t? =>
      t.covers(url.host) ? t.proxy ?? (throw VpnDownException()) : null,
    _ => isLocal(url.host) ? null : proxy,
  };

  String _find(Uri url) => tunnel == null && proxy == null
      ? HttpClient.findProxyFromEnvironment(url)
      : switch (proxyFor(url)) {
          final p? => 'PROXY $p',
          _ => 'DIRECT',
        };

  static Future<ConnectionTask<Socket>> _connect(
    Uri url,
    String? proxyHost,
    int? proxyPort,
  ) async {
    if (proxyHost != null) return Socket.startConnect(proxyHost, proxyPort!);
    final task = url.isScheme('https')
        ? await SecureSocket.startConnect(url.host, url.port)
        : await Socket.startConnect(url.host, url.port);
    return ConnectionTask.fromSocket(
      task.socket.then((s) => _watched(s, url.host)),
      task.cancel,
    );
  }

  /// A direct connection just opened: to be closed if a VPN then takes over.
  static Socket _watched(Socket s, String host) {
    if (isLocal(s.remoteAddress.address)) return s;
    // Switched on while connecting.
    if (tunnel?.covers(host) ?? false) {
      s.destroy();
      throw VpnDownException();
    }
    _direct[s] = (host, targets);
    s.done.whenComplete(() => _direct.remove(s)).ignore();
    return s;
  }

  /// HTTP client that always follows the current preferences, even if they
  /// change later. With [timeout] the wait is that and nothing else.
  static HttpClient client({Duration? timeout}) => _RoutedClient(
    () => HttpClient()
      ..connectionTimeout = timeout ?? current.timeout
      ..connectionFactory = _connect
      ..findProxy = (url) => current._find(url),
  );

  /// Raw TCP connection that respects the VPN, for protocols that are not HTTP
  /// (FTP).
  static Future<Socket> connect(
    String host,
    int port, {
    required Duration timeout,
  }) async {
    final t = tunnel;
    if (t == null || !t.covers(host)) {
      return _watched(await Socket.connect(host, port, timeout: timeout), host);
    }
    final proxy = Uri.parse('http://${t.proxy ?? (throw VpnDownException())}');
    return _throughProxy(proxy, host, port, timeout);
  }

  /// A `Socket` already listened to can no longer be encrypted: a local bridge
  /// reads the proxy's response, and the caller receives an untouched
  /// connection.
  static Future<Socket> _throughProxy(
    Uri proxy,
    String host,
    int port,
    Duration timeout,
  ) async {
    final target = '${host.contains(':') ? '[$host]' : host}:$port';
    final far = await Socket.connect(proxy.host, proxy.port, timeout: timeout);
    far.done.ignore();
    ServerSocket? bridge;
    try {
      far.add('CONNECT $target HTTP/1.1\r\nHost: $target\r\n\r\n'.codeUnits);
      final data = StreamIterator(far);
      final head = <int>[];
      var end = -1;
      while (end < 0) {
        if (head.length > 8192 || !await data.moveNext().timeout(timeout)) {
          throw SocketException(
            tr('The VPN does not answer', 'La VPN non risponde'),
          );
        }
        head.addAll(data.current);
        end = String.fromCharCodes(head).indexOf('\r\n\r\n');
      }
      if (!String.fromCharCodes(head).startsWith(RegExp(r'HTTP/1\.\d 200 '))) {
        throw SocketException(
          tr('Not reachable from the VPN', 'Non raggiungibile dalla VPN'),
        );
      }
      bridge = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final accepted = bridge.first;
      final near = await Socket.connect(
        InternetAddress.loopbackIPv4,
        bridge.port,
        timeout: timeout,
      );
      final inner = await accepted.timeout(timeout);
      if (inner.remotePort != near.port) {
        // Another program slipped into the bridge.
        inner.destroy();
        near.destroy();
        throw SocketException(
          tr('Local connection disturbed', 'Collegamento locale disturbato'),
        );
      }
      inner.done.ignore();
      Stream<List<int>> incoming() async* {
        if (head.length > end + 4) yield head.sublist(end + 4);
        while (await data.moveNext()) {
          yield data.current;
        }
      }

      unawaited(
        inner
            .addStream(incoming())
            .then((_) => inner.close())
            .catchError((Object _) => inner.destroy()),
      );
      unawaited(
        far
            .addStream(inner)
            .then((_) => far.close())
            .catchError((Object _) => far.destroy()),
      );
      return near;
    } on Object {
      far.destroy();
      rethrow;
    } finally {
      unawaited(bridge?.close());
    }
  }
}

/// One client per way out. `HttpClient` files the tunnels opened through a
/// proxy under the site's name alone: with a single client a channel outside
/// the VPN would find one still open, use it, and keep the VPN connected.
class _RoutedClient implements HttpClient {
  _RoutedClient(this._create);

  final HttpClient Function() _create;
  final _clients = <String, HttpClient>{};
  final _settings = <String, void Function(HttpClient)>{};
  bool _closed = false;

  HttpClient get _client {
    if (_closed) throw StateError('Client is closed');
    final way = NetworkOptions.tunnel?.proxy ?? '';
    final found = _clients[way];
    if (found != null) return found;
    final open = {
      '',
      for (final t in NetworkOptions.routes.tunnels.values) ?t.proxy,
    };
    _clients.removeWhere((old, client) {
      if (open.contains(old)) return false;
      client.close();
      return true;
    });
    final client = _clients[way] = _create();
    for (final set in _settings.values) {
      set(client);
    }
    return client;
  }

  void _set(String name, void Function(HttpClient client) set) {
    _settings[name] = set;
    _clients.values.forEach(set);
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      // Without `async`: whoever is refused knows it right away, as before.
      _client.openUrl(method, url);

  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) => _client.open(method, host, port, path);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);

  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      open('GET', host, port, path);
  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      open('HEAD', host, port, path);
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      open('POST', host, port, path);
  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      open('PUT', host, port, path);
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      open('PATCH', host, port, path);
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      open('DELETE', host, port, path);

  @override
  void close({bool force = false}) {
    _closed = true;
    for (final client in _clients.values) {
      client.close(force: force);
    }
    _clients.clear();
  }

  @override
  bool get autoUncompress => _client.autoUncompress;
  @override
  set autoUncompress(bool on) =>
      _set('autoUncompress', (c) => c.autoUncompress = on);

  @override
  Duration? get connectionTimeout => _client.connectionTimeout;
  @override
  set connectionTimeout(Duration? d) =>
      _set('connectionTimeout', (c) => c.connectionTimeout = d);

  @override
  Duration get idleTimeout => _client.idleTimeout;
  @override
  set idleTimeout(Duration d) => _set('idleTimeout', (c) => c.idleTimeout = d);

  @override
  int? get maxConnectionsPerHost => _client.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? n) =>
      _set('maxConnectionsPerHost', (c) => c.maxConnectionsPerHost = n);

  @override
  String? get userAgent => _client.userAgent;
  @override
  set userAgent(String? name) => _set('userAgent', (c) => c.userAgent = name);

  /// The way out is decided here: nobody else can change it.
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

/// What goes through which VPN.
final class NetworkRoutes {
  const NetworkRoutes({
    this.tunnels = const {},
    this.rules = const {},
    this.everything,
  });

  /// A single VPN, for everything.
  NetworkRoutes.all(NetworkTunnel tunnel)
    : this(tunnels: {'': tunnel}, everything: '');

  /// VPNs in use, by id.
  final Map<String, NetworkTunnel> tunnels;

  /// Channel, group or playlist → id of the VPN; `null` = normal network.
  final Map<String, String?> rules;

  /// VPN of everything that has no rule of its own (`null` = normal network).
  final String? everything;

  /// The rule of the first target that has one wins. A VPN that no longer
  /// exists is the same as the normal network.
  NetworkTunnel? of(List<String> targets) {
    for (final t in targets) {
      if (rules.containsKey(t)) return tunnels[rules[t]];
    }
    return tunnels[everything];
  }

  Map<String, Object?> toJson() => {
    'tunnels': {
      for (final MapEntry(:key, :value) in tunnels.entries) key: value.toJson(),
    },
    'rules': rules,
    'everything': everything,
  };

  /// Received from another process: if they cannot be understood, everything
  /// stays still.
  static NetworkRoutes fromJson(Object? data) => switch (data) {
    {
      'tunnels': final Map<String, Object?> tunnels,
      'rules': final Map<String, Object?> rules,
    } =>
      NetworkRoutes(
        tunnels: {
          for (final MapEntry(:key, :value) in tunnels.entries)
            key: NetworkTunnel.fromJson(value),
        },
        rules: rules.cast(),
        everything: data['everything'] as String?,
      ),
    _ => NetworkRoutes.all(const NetworkTunnel(block: true)),
  };

  static bool _same<V>(Map<String, V> a, Map<String, V> b) =>
      a.length == b.length &&
      a.entries.every((e) => b.containsKey(e.key) && b[e.key] == e.value);

  @override
  bool operator ==(Object other) =>
      other is NetworkRoutes &&
      other.everything == everything &&
      _same(other.tunnels, tunnels) &&
      _same(other.rules, rules);

  @override
  int get hashCode => Object.hash(everything, tunnels.length, rules.length);
}

/// A VPN: what goes through it is sent to its local proxy, except home traffic.
final class NetworkTunnel {
  const NetworkTunnel({
    this.proxy,
    this.private = const [],
    this.block = false,
  });

  /// `127.0.0.1:port`; `null` = down.
  final String? proxy;

  /// Private networks on the other side (`192.168.1.0/24`), such as the home
  /// network when you are out.
  final List<String> private;

  /// When down it lets nothing out, instead of switching to the normal network.
  final bool block;

  /// Does [host] go through the tunnel's proxy? The computer itself and home
  /// addresses do not. Names do, home ones too (`nas`): the proxy opens them
  /// directly, but only if they really lead to a home address.
  bool covers(String host) {
    final ip = InternetAddress.tryParse(host);
    if (ip == null) return host.toLowerCase() != 'localhost';
    if (!NetworkOptions.isLocal(host)) return true;
    return !ip.isLoopback && private.any((r) => _within(ip, r));
  }

  static bool _within(InternetAddress ip, String range) {
    final [net, bits] = range.split('/');
    final a = ip.rawAddress;
    final b = InternetAddress(net).rawAddress;
    if (a.length != b.length) return false;
    var left = int.parse(bits);
    for (var i = 0; i < a.length && left > 0; i++, left -= 8) {
      final mask = left >= 8 ? 0xff : 0xff << (8 - left) & 0xff;
      if (a[i] & mask != b[i] & mask) return false;
    }
    return true;
  }

  Map<String, Object?> toJson() => {
    'proxy': proxy,
    'private': private,
    'block': block,
  };

  /// Received from another process: if it cannot be understood, it stays down.
  static NetworkTunnel fromJson(Object? data) => switch (data) {
    {'proxy': final String? proxy, 'private': final List<Object?> private} =>
      NetworkTunnel(
        proxy: proxy,
        private: private.cast(),
        block: data['block'] != false,
      ),
    _ => const NetworkTunnel(block: true),
  };

  @override
  bool operator ==(Object other) =>
      other is NetworkTunnel &&
      other.proxy == proxy &&
      other.block == block &&
      other.private.join(' ') == private.join(' ');

  @override
  int get hashCode => Object.hash(proxy, block, private.join(' '));
}

/// The VPN is down and blocks what must go through it: the request does not
/// leave.
final class VpnDownException extends SocketException {
  VpnDownException()
    : super(
        tr(
          'The VPN is stopped and blocks this request',
          'La VPN è ferma e blocca questa richiesta',
        ),
      );
}

/// How long a server that accepted the connection has to start its answer.
const answerTimeout = Duration(seconds: 60);

extension AnswerInTime on HttpClientRequest {
  /// Like [close], for servers that accept the connection and then say nothing:
  /// without a limit they would be waited for for ever. Throws
  /// [TimeoutException].
  Future<HttpClientResponse> answer([Duration limit = answerTimeout]) =>
      close().timeout(
        limit,
        onTimeout: () {
          abort();
          throw TimeoutException(null, limit);
        },
      );
}

extension RepeatedHeaders on HttpHeaders {
  /// The first value of header [name]. [value] throws if a server repeats it,
  /// which is common (two `Cache-Control`, for example).
  String? first(String name) => this[name]?.firstOrNull;

  /// All the values of header [name], as if they were on one line.
  String? joined(String name) => this[name]?.join(', ');
}
