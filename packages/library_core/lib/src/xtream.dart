// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:storage_core/storage_core.dart';

/// Accesso Xtream Codes non riuscito, con un messaggio già adatto all'utente
/// (mai indirizzi, utente o password).
final class XtreamException implements Exception {
  const XtreamException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Server, utente e password di un accesso Xtream Codes.
///
/// Si salva come una sorgente da link qualsiasi: [apiUrl] punta a
/// `player_api.php`, le credenziali diventano segnaposto e vanno nel
/// portachiavi. `PlaylistLoader` riconosce l'indirizzo ([isApi]), interroga
/// l'API e ne ricava una playlist M3U ([playlist]) con la sua guida.
final class XtreamLogin {
  const XtreamLogin(this.base, this.username, this.password);

  /// Indirizzo del server, con la barra finale.
  final Uri base;
  final String username;
  final String password;

  /// Legge ciò che l'utente scrive come server: `tv.esempio.it:8080`,
  /// `http://tv.esempio.it`, oppure un link completo (`get.php`,
  /// `player_api.php`, `xmltv.php`), che porta con sé utente e password.
  /// `null` se l'indirizzo non è valido.
  static XtreamLogin? parse(String text) {
    final raw = text.trim();
    if (raw.isEmpty) return null;
    final u = Uri.tryParse(raw.contains('://') ? raw : 'http://$raw');
    if (u == null ||
        !(u.isScheme('http') || u.isScheme('https')) ||
        u.host.isEmpty) {
      return null;
    }
    final Map<String, String> query;
    try {
      query = u.queryParameters;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null; // Codifica `%` sbagliata.
    }
    final path = u.path
        .replaceFirst(RegExp(r'/[^/]+\.php$', caseSensitive: false), '')
        .replaceFirst(RegExp(r'/+$'), '');
    return XtreamLogin(
      Uri(
        scheme: u.scheme,
        host: u.host,
        port: u.hasPort ? u.port : null,
        path: '$path/',
      ),
      query['username'] ?? '',
      query['password'] ?? '',
    );
  }

  /// Un link `get.php` o `player_api.php` con utente e password; `null` per
  /// tutti gli altri.
  static XtreamLogin? fromLink(String text) {
    final u = Uri.tryParse(text.trim());
    if (u == null || !_link.hasMatch(u.path)) return null;
    final login = parse(text);
    return login == null || login.username.isEmpty || login.password.isEmpty
        ? null
        : login;
  }

  /// La sorgente salvata con [location] può essere la playlist di un server
  /// Palinsestra?
  static bool maybeServer(String location) =>
      fromServer(location.replaceAll(RegExp('[{}]'), '')) != null;

  /// Film e serie di un server Palinsestra, che li dà con la stessa API:
  /// [playlistUrl] è l'indirizzo della sua playlist, con il token. `null` per
  /// tutti gli altri indirizzi.
  static XtreamLogin? fromServer(String playlistUrl) {
    final u = Uri.tryParse(playlistUrl.trim());
    if (u == null ||
        !(u.isScheme('http') || u.isScheme('https')) ||
        !u.path.endsWith('/playlist.m3u')) {
      return null;
    }
    final token = u.queryParameters['token'] ?? '';
    return token.isEmpty
        ? null
        : XtreamLogin(
            Uri(
              scheme: u.scheme,
              host: u.host,
              port: u.hasPort ? u.port : null,
              path: u.path.replaceFirst(RegExp(r'[^/]+$'), ''),
            ),
            'palinsestra',
            token,
          );
  }

  /// `true` se [url] (completo di credenziali) è un accesso Xtream da
  /// leggere con l'API.
  static bool isApi(Uri url) =>
      url.path.endsWith('/player_api.php') &&
      !url.queryParameters.containsKey('action') &&
      fromLink(url.toString()) != null;

  /// L'accesso da cui viene l'indirizzo di un canale in diretta
  /// (`…/live/utente/password/123.ts`); `null` per gli altri.
  static XtreamLogin? fromStream(String text) {
    final u = Uri.tryParse(text);
    if (u == null || !(u.isScheme('http') || u.isScheme('https'))) return null;
    final List<String> path;
    try {
      path = u.pathSegments;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null; // Codifica `%` sbagliata.
    }
    final i = path.length - 4;
    if (i < 0 || path[i] != 'live' || path[i + 1].isEmpty) return null;
    return XtreamLogin(
      Uri(
        scheme: u.scheme,
        host: u.host,
        port: u.hasPort ? u.port : null,
        // Con `pathSegments` vuoti la barra finale andrebbe persa.
        path: ['', ...path.take(i).map(Uri.encodeComponent), ''].join('/'),
      ),
      path[i + 1],
      path[i + 2],
    );
  }

  static final _link = RegExp(r'/(get|player_api)\.php$', caseSensitive: false);

  String get apiUrl => _php('player_api');

  /// Guida TV (XMLTV) di tutti i canali.
  String get guideUrl => _php('xmltv');

  /// Indirizzo di un'azione dell'API.
  Uri action(String name) => Uri.parse('$apiUrl&action=$name');

  String _php(String file) =>
      '$base$file.php?username=${Uri.encodeQueryComponent(username)}'
      '&password=${Uri.encodeQueryComponent(password)}';

  /// La sorgente salvata con [location] (credenziali già tolte) è un accesso
  /// Xtream Codes?
  static bool isSource(String location) =>
      Uri.tryParse(location.replaceAll(RegExp('[{}]'), ''))?.path
          .endsWith('/player_api.php') ??
      false;

  /// Indirizzo di un film, con l'estensione dichiarata dal server.
  String movieUrl(int id, String format) => _file('movie', id, format);

  String episodeUrl(int id, String format) => _file('series', id, format);

  String _file(String kind, int id, String format) =>
      '$base$kind/${Uri.encodeComponent(username)}/'
      '${Uri.encodeComponent(password)}/$id.'
      '${RegExp(r'^[A-Za-z0-9]{1,8}$').hasMatch(format) ? format : 'mp4'}';

  /// Controlla l'accesso prima di salvarlo. Lancia [XtreamException] se il
  /// server non risponde o non lo accetta.
  Future<XtreamAccount> check({
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final client = NetworkOptions.client(timeout: timeout);
    try {
      return await (() async {
        final request = await client.getUrl(Uri.parse(apiUrl));
        request.headers.set(
          HttpHeaders.userAgentHeader,
          NetworkOptions.current.userAgent,
        );
        final response = await request.close();
        final bytes = <int>[];
        await for (final chunk in response) {
          bytes.addAll(chunk);
          if (bytes.length > 1024 * 1024) break;
        }
        final code = response.statusCode;
        if (code == HttpStatus.unauthorized || code == HttpStatus.forbidden) {
          throw XtreamException(
            'Il server rifiuta l\'accesso (HTTP $code): controlla utente e '
            'password',
          );
        }
        if (code != HttpStatus.ok) {
          throw XtreamException('Il server risponde con un errore: HTTP $code');
        }
        return XtreamAccount.parse(bytes);
      })().timeout(timeout * 2);
    } on TimeoutException {
      throw const XtreamException('Il server non risponde in tempo');
    } on HandshakeException {
      throw const XtreamException('Certificato HTTPS del server non valido');
    } on IOException {
      throw _unreachable;
    } on OSError {
      // Su Windows un collegamento rifiutato può arrivare così.
      throw _unreachable;
    } finally {
      client.close(force: true);
    }
  }

  static const _unreachable = XtreamException(
    'Server non raggiungibile: controlla indirizzo e porta',
  );

  /// Playlist M3U dei canali in diretta, nell'ordine del server, dalle
  /// risposte di `get_live_categories` e `get_live_streams`.
  String playlist(
    XtreamAccount account, {
    required List<int> categories,
    required List<int> streams,
  }) {
    final groups = {
      for (final c in xtreamList(categories))
        '${c['category_id']}': _clean(c['category_name']),
    };
    final user = Uri.encodeComponent(username);
    final pass = Uri.encodeComponent(password);
    final out = StringBuffer('#EXTM3U url-tvg="$guideUrl"\n');
    for (final s in xtreamList(streams)) {
      final id = xtreamInt(s['stream_id']);
      if (id == null) continue;
      final name = _clean(s['name']);
      void attribute(String key, String value) {
        if (value.isNotEmpty) {
          out.write(' $key="${value.replaceAll('"', "'")}"');
        }
      }

      out.write('#EXTINF:-1');
      attribute('tvg-id', _clean(s['epg_channel_id']));
      attribute('tvg-logo', _clean(s['stream_icon']));
      if (xtreamInt(s['num']) case final n? when n > 0) {
        attribute('tvg-chno', '$n');
      }
      attribute('group-title', groups['${s['category_id']}'] ?? '');
      if (xtreamInt(s['tv_archive']) == 1) {
        attribute('catchup', 'xc');
        final days = xtreamInt(s['tv_archive_duration']) ?? 0;
        if (days > 0) attribute('catchup-days', '$days');
        if (account.offsetHours != 0) {
          attribute('catchup-correction', '${account.offsetHours}');
        }
      }
      out
        ..write(',${name.isEmpty ? 'Canale $id' : name}\n')
        ..write('${base}live/$user/$pass/$id.${account.format}\n');
    }
    return out.toString();
  }
}

/// Quello che serve della risposta di accesso.
final class XtreamAccount {
  const XtreamAccount({
    this.format = 'ts',
    this.offsetHours = 0,
    this.maxConnections,
  });

  /// Legge la risposta di `player_api.php`. Lancia [XtreamException] se
  /// l'accesso non è valido o non è più attivo.
  factory XtreamAccount.parse(List<int> body) {
    final data = xtreamJson(body);
    final user = data is Map ? data['user_info'] : null;
    if (user is! Map) {
      throw const XtreamException(
        'A questo indirizzo non risponde un server Xtream Codes',
      );
    }
    if (xtreamInt(user['auth']) == 0) {
      throw const XtreamException('Il server non riconosce utente o password');
    }
    switch ('${user['status']}'.toLowerCase()) {
      case 'expired':
        throw const XtreamException('L\'abbonamento è scaduto');
      case 'banned' || 'disabled':
        throw const XtreamException('Il server ha disattivato questo accesso');
    }
    final formats = user['allowed_output_formats'];
    final server = (data as Map)['server_info'];
    return XtreamAccount(
      format:
          formats is List && !formats.contains('ts') && formats.contains('m3u8')
          ? 'm3u8'
          : 'ts',
      offsetHours: server is Map ? _offset(server) : 0,
      maxConnections: switch (xtreamInt(user['max_connections'])) {
        final int n when n > 0 => n,
        _ => null, // zero vuol dire senza limite, o non dichiarato
      },
    );
  }

  /// Flussi permessi insieme (`null` = senza limite, o non lo dice).
  final int? maxConnections;

  /// Estensione dei flussi: `ts`, o `m3u8` se il server dà solo quella.
  final String format;

  /// Ore tra l'orologio del server e UTC: gli indirizzi del replay vogliono
  /// l'ora del server.
  final double offsetHours;

  static double _offset(Map<Object?, Object?> server) {
    final stamp = xtreamInt(server['timestamp_now']);
    final local = DateTime.tryParse(
      '${server['time_now']}'.trim().replaceFirst(' ', 'T'),
    );
    if (stamp == null || local == null) return 0;
    final wall = DateTime.utc(
      local.year,
      local.month,
      local.day,
      local.hour,
      local.minute,
      local.second,
    );
    // Al quarto d'ora: i fusi non sono più fini, e il risultato non cambia
    // da un aggiornamento all'altro.
    final quarters = ((wall.millisecondsSinceEpoch ~/ 1000 - stamp) / 900)
        .round();
    return quarters.abs() > 14 * 4 ? 0 : quarters / 4;
  }
}

Object? xtreamJson(List<int> body) {
  try {
    return jsonDecode(utf8.decode(body, allowMalformed: true));
  } on FormatException {
    return null;
  }
}

/// Testo su una riga, `null` se manca o è vuoto.
String? xtreamText(Object? v) {
  final text = v is String || v is num ? _clean(v) : '';
  return text.isEmpty || text == 'null' ? null : text;
}

/// Indirizzo di un'immagine (solo http), anche dentro un elenco.
String? xtreamImage(Object? v) {
  final text = xtreamText(v is List ? v.firstOrNull : v);
  return text != null && text.startsWith(RegExp('https?://')) ? text : null;
}

/// Voto da 0 a 10; zero vuol dire "nessun voto".
double? xtreamRating(Object? v) {
  final n = double.tryParse('$v'.replaceFirst(',', '.'));
  return n == null || !(n > 0 && n <= 10) ? null : n;
}

/// Elenco di oggetti. Alcuni server lo mandano come oggetto con chiavi
/// numeriche.
Iterable<Map<Object?, Object?>> xtreamList(List<int> body) {
  final data = xtreamJson(body);
  final items = switch (data) {
    List() => data,
    Map() when !data.containsKey('user_info') => data.values,
    _ => throw const XtreamException(
      'Il server Xtream Codes ha mandato un elenco non valido',
    ),
  };
  return items.whereType<Map<Object?, Object?>>();
}

/// I server mescolano numeri, testi e vero/falso.
int? xtreamInt(Object? v) => switch (v) {
  int() => v,
  bool() => v ? 1 : 0,
  num() => v.toInt(),
  String() => int.tryParse(v.trim()),
  _ => null,
};

/// Testo su una riga sola: un a capo romperebbe la playlist.
String _clean(Object? v) =>
    v == null ? '' : '$v'.replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ').trim();
