// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Collegamento a un server Palinsestra non riuscito, con un messaggio già
/// adatto all'utente (mai token o indirizzi).
final class ServerLinkException implements Exception {
  const ServerLinkException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Collegamento a un Palinsestra Server (`server/`): controlla indirizzo e
/// token e ricava l'indirizzo della playlist unificata, che l'app usa poi
/// come una sorgente qualsiasi (guida compresa).
///
/// Va bene sia il token di amministrazione sia quello dei player: nel primo
/// caso si chiede al server quello dei player e si tiene **solo** quello.
final class ServerLink {
  const ServerLink._(this.playlistUrl);

  /// Porta predefinita del server.
  static const defaultPort = 8750;

  /// Playlist unificata, con il token dei player.
  final String playlistUrl;

  /// Indirizzo base da ciò che scrive l'utente: `192.168.1.5`, `nas:9000`,
  /// `https://tv.example/iptv`, o l'indirizzo della playlist copiato dalla
  /// pagina del server (allora c'è anche il token). `null` se non è valido.
  static ({Uri base, String? token})? parseAddress(String text) {
    final raw = text.trim();
    if (raw.isEmpty) return null;
    final typedScheme = raw.contains('://');
    var u = Uri.tryParse(typedScheme ? raw : 'http://$raw');
    if (u == null ||
        !(u.isScheme('http') || u.isScheme('https')) ||
        u.host.isEmpty) {
      return null;
    }
    if (!typedScheme && !u.hasPort) u = u.replace(port: defaultPort);
    final path = u.path
        .replaceFirst(RegExp(r'/playlist\.m3u8?$'), '')
        .replaceFirst(RegExp(r'/+$'), '');
    return (
      base: Uri(
        scheme: u.scheme,
        host: u.host,
        port: u.hasPort ? u.port : null,
        path: '$path/',
      ),
      token: u.queryParameters['token'],
    );
  }

  static Future<ServerLink> connect(
    String address,
    String token, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final parsed = parseAddress(address);
    if (parsed == null) {
      throw const ServerLinkException('Indirizzo del server non valido');
    }
    final secret = token.trim().isEmpty ? parsed.token ?? '' : token.trim();
    if (secret.isEmpty || secret.contains(RegExp(r'[^\x21-\x7e]'))) {
      throw const ServerLinkException('Token mancante o non valido');
    }
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      return await _connect(client, parsed.base, secret).timeout(timeout * 2);
    } on TimeoutException {
      throw const ServerLinkException('Il server non risponde in tempo');
    } on HandshakeException {
      throw const ServerLinkException(
        'Certificato HTTPS del server non valido',
      );
    } on IOException {
      throw const ServerLinkException(
        'Server non raggiungibile: controlla indirizzo e porta',
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<ServerLink> _connect(
    HttpClient client,
    Uri base,
    String token,
  ) async {
    // Prima di mandare il token si controlla con chi si sta parlando.
    final (healthCode, health) = await _get(client, base.resolve('health'));
    if (healthCode == HttpStatus.forbidden && health['error'] == 'not_local') {
      throw const ServerLinkException(
        'Il server accetta solo dispositivi della rete locale',
      );
    }
    if (healthCode != HttpStatus.ok || !health.containsKey('ready')) {
      throw const ServerLinkException(
        'A questo indirizzo non risponde un server Palinsestra',
      );
    }
    var player = token;
    final (code, status) = await _get(
      client,
      base.resolve('v1/status'),
      token: token,
    );
    if (code == HttpStatus.ok) {
      final url = Uri.tryParse('${status['playlistUrl']}');
      player = url?.queryParameters['token'] ?? '';
    } else {
      final (playlistCode, _) = await _get(
        client,
        base.resolve('playlist.m3u'),
        token: token,
        method: 'HEAD',
      );
      // 503: token giusto, il server sta ancora caricando le playlist.
      if (playlistCode != HttpStatus.ok &&
          playlistCode != HttpStatus.serviceUnavailable) {
        throw const ServerLinkException('Il server non riconosce il token');
      }
    }
    if (player.isEmpty) {
      throw const ServerLinkException('Risposta del server non valida');
    }
    return ServerLink._(
      base
          .resolve('playlist.m3u')
          .replace(queryParameters: {'token': player})
          .toString(),
    );
  }

  static Future<(int, Map<String, Object?>)> _get(
    HttpClient client,
    Uri uri, {
    String? token,
    String method = 'GET',
  }) async {
    final req = await client.openUrl(method, uri);
    // Un rinvio porterebbe il token altrove.
    req.followRedirects = false;
    if (token != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    final res = await req.close();
    final bytes = <int>[];
    await for (final chunk in res) {
      bytes.addAll(chunk);
      if (bytes.length > 1024 * 1024) break;
    }
    try {
      final data = jsonDecode(utf8.decode(bytes));
      if (data is Map<String, Object?>) return (res.statusCode, data);
    } on FormatException {
      // Non è JSON: basta il codice.
    }
    return (res.statusCode, const <String, Object?>{});
  }
}
