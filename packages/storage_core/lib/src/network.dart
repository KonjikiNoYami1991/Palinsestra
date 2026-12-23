// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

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

  /// Proxy da usare per [url], o `null` per andare diretti.
  String? proxyFor(Uri url) => isLocal(url.host) ? null : proxy;

  String _find(Uri url) => proxy == null
      ? HttpClient.findProxyFromEnvironment(url)
      : switch (proxyFor(url)) {
          final p? => 'PROXY $p',
          _ => 'DIRECT',
        };

  /// Client HTTP che segue sempre le preferenze di adesso, anche se cambiano
  /// dopo. Con [timeout] l'attesa è quella e basta.
  static HttpClient client({Duration? timeout}) => HttpClient()
    ..connectionTimeout = timeout ?? current.timeout
    ..findProxy = (url) => current._find(url);
}
