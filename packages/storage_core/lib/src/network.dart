// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

/// Preferenze di rete valide per tutto il processo: proxy, attese,
/// User-Agent. Ogni isolate ha le sue: chi le cambia le manda anche a quello
/// degli archivi.
final class NetworkOptions {
  const NetworkOptions({
    this.proxy,
    this.timeout = defaultTimeout,
    this.userAgent = defaultUserAgent,
  });

  static const defaultTimeout = Duration(seconds: 30);
  static const defaultUserAgent = 'Palinsestra';

  static NetworkOptions current = const NetworkOptions();

  /// `host:porta` di un proxy HTTP; `null` = quello delle variabili
  /// d'ambiente (`HTTP_PROXY`, `HTTPS_PROXY`), se ci sono.
  final String? proxy;

  /// Attesa massima per collegarsi.
  final Duration timeout;
  final String userAgent;

  /// Proxy scritto a mano, ripulito: `http://` davanti e barra in fondo non
  /// servono. [FormatException] se non è un proxy HTTP `host:porta`.
  static String? parseProxy(String text) {
    var t = text.trim();
    if (t.isEmpty) return null;
    if (!t.contains('://')) t = 'http://$t';
    final uri = Uri.tryParse(t);
    if (uri == null || uri.scheme != 'http') {
      throw const FormatException('Serve un proxy HTTP, come 192.168.1.5:3128');
    }
    if (uri.userInfo.isNotEmpty) {
      throw const FormatException('Proxy con nome utente non gestiti');
    }
    if (uri.host.isEmpty ||
        uri.host.contains('%') ||
        // `hasPort` tace sulla porta 80.
        !RegExp(r':\d+/?$').hasMatch(t) ||
        uri.port < 1 ||
        uri.port > 65535 ||
        !(uri.path.isEmpty || uri.path == '/') ||
        uri.hasQuery) {
      throw const FormatException('Scrivi indirizzo e porta: 192.168.1.5:3128');
    }
    final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
    return '$host:${uri.port}';
  }

  /// Il computer stesso e la rete di casa non passano mai dal proxy.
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

  /// VPN accesa (`null` = spenta). Anche questa va data a ogni isolate. Chi
  /// l'accende chiude i collegamenti diretti già aperti: ripartono da soli,
  /// ma dal tunnel.
  static NetworkTunnel? get tunnel => _tunnel;
  static NetworkTunnel? _tunnel;
  static set tunnel(NetworkTunnel? value) {
    if (value == _tunnel) return;
    _tunnel = value;
    if (value != null) {
      for (final s in _direct.toList()) {
        s.destroy();
      }
    }
    _tunnelChanges.add(value);
  }

  static final _tunnelChanges = StreamController<NetworkTunnel?>.broadcast(
    sync: true,
  );

  /// Accensione, spegnimento e riavvio della VPN.
  static Stream<NetworkTunnel?> get tunnelChanges => _tunnelChanges.stream;

  /// Collegamenti aperti fuori dal tunnel, tranne quelli in casa.
  static final _direct = <Socket>{};

  /// Proxy da usare per [url], o `null` per andare diretti. Con la VPN accesa
  /// ma ferma lancia [VpnDownException]: mai in chiaro di nascosto.
  String? proxyFor(Uri url) => switch (_tunnel) {
    final t? =>
      t.covers(url.host) ? t.proxy ?? (throw const VpnDownException()) : null,
    _ => isLocal(url.host) ? null : proxy,
  };

  String _find(Uri url) => _tunnel == null && proxy == null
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

  /// Un collegamento diretto appena aperto: da chiudere se si accende la VPN.
  static Socket _watched(Socket s, String host) {
    if (isLocal(s.remoteAddress.address)) return s;
    // Accesa mentre ci si collegava.
    if (_tunnel?.covers(host) ?? false) {
      s.destroy();
      throw const VpnDownException();
    }
    _direct.add(s);
    s.done.whenComplete(() => _direct.remove(s)).ignore();
    return s;
  }

  /// Client HTTP che segue sempre le preferenze di adesso, anche se cambiano
  /// dopo. Con [timeout] l'attesa è quella e basta.
  static HttpClient client({Duration? timeout}) => HttpClient()
    ..connectionTimeout = timeout ?? current.timeout
    ..connectionFactory = _connect
    ..findProxy = (url) => current._find(url);

  /// Collegamento TCP grezzo che rispetta la VPN, per i protocolli che non
  /// sono HTTP (FTP).
  static Future<Socket> connect(
    String host,
    int port, {
    required Duration timeout,
  }) async {
    final t = _tunnel;
    if (t == null || !t.covers(host)) {
      return _watched(await Socket.connect(host, port, timeout: timeout), host);
    }
    final proxy = Uri.parse(
      'http://${t.proxy ?? (throw const VpnDownException())}',
    );
    return _throughProxy(proxy, host, port, timeout);
  }

  /// Un `Socket` già ascoltato non si può più cifrare: la risposta del proxy
  /// la legge un ponte locale, e chi chiama riceve un collegamento intatto.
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
          throw const SocketException('La VPN non risponde');
        }
        head.addAll(data.current);
        end = String.fromCharCodes(head).indexOf('\r\n\r\n');
      }
      if (!String.fromCharCodes(head).startsWith(RegExp(r'HTTP/1\.\d 200 '))) {
        throw const SocketException('Non raggiungibile dalla VPN');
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
        // Un altro programma si è infilato nel ponte.
        inner.destroy();
        near.destroy();
        throw const SocketException('Collegamento locale disturbato');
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

/// La VPN accesa: tutto quello che non è in casa passa dal suo proxy locale.
final class NetworkTunnel {
  const NetworkTunnel({this.proxy, this.private = const []});

  /// `127.0.0.1:porta`; `null` = accesa ma ferma, quindi non esce nulla.
  final String? proxy;

  /// Reti private che stanno dall'altra parte (`192.168.1.0/24`), come la
  /// rete di casa quando si è fuori.
  final List<String> private;

  /// [host] passa dal proxy del tunnel? Il computer stesso e gli indirizzi
  /// di casa no. I nomi sì, anche quelli di casa (`nas`): il proxy li apre
  /// direttamente, ma solo se portano davvero a un indirizzo di casa.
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

  Map<String, Object?> toJson() => {'proxy': proxy, 'private': private};

  /// Ricevuto da un altro processo: se non si capisce, resta tutto fermo.
  static NetworkTunnel? fromJson(Object? data) => switch (data) {
    null => null,
    {'proxy': final String? proxy, 'private': final List<Object?> private} =>
      NetworkTunnel(proxy: proxy, private: private.cast()),
    _ => const NetworkTunnel(),
  };

  @override
  bool operator ==(Object other) =>
      other is NetworkTunnel &&
      other.proxy == proxy &&
      other.private.join(' ') == private.join(' ');

  @override
  int get hashCode => Object.hash(proxy, private.join(' '));
}

/// La VPN è accesa ma non funziona: la richiesta non parte.
final class VpnDownException extends SocketException {
  const VpnDownException() : super('La VPN è accesa ma ferma: non esce nulla');
}
