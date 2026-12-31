// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

/// Failed Xtream Codes login, with a message already suitable for the user
/// (never addresses, user or password).
final class XtreamException implements Exception {
  const XtreamException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Server, user and password of an Xtream Codes login.
///
/// It is saved like any link source: [apiUrl] points to `player_api.php`, the
/// credentials become placeholders and go in the keychain. `PlaylistLoader`
/// recognises the address ([isApi]), queries the API and derives an M3U
/// playlist from it ([playlist]) with its guide.
final class XtreamLogin {
  const XtreamLogin(this.base, this.username, this.password);

  /// The server's address, with the trailing slash.
  final Uri base;
  final String username;
  final String password;

  /// Reads what the user types as the server: `tv.esempio.it:8080`,
  /// `http://tv.esempio.it`, or a full link (`get.php`, `player_api.php`,
  /// `xmltv.php`), which brings user and password with it. `null` if the
  /// address is not valid.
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
      return null; // Wrong `%` encoding.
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

  /// A `get.php` or `player_api.php` link with user and password; `null` for
  /// all others.
  static XtreamLogin? fromLink(String text) {
    final u = Uri.tryParse(text.trim());
    if (u == null || !_link.hasMatch(u.path)) return null;
    final login = parse(text);
    return login == null || login.username.isEmpty || login.password.isEmpty
        ? null
        : login;
  }

  /// Can the source saved with [location] be the playlist of a Palinsestra
  /// server?
  static bool maybeServer(String location) =>
      fromServer(location.replaceAll(RegExp('[{}]'), '')) != null;

  /// Films and series of a Palinsestra server, which provides them with the
  /// same API:
  /// [playlistUrl] is the address of its playlist, with the token. `null` for
  /// all other addresses.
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

  /// `true` if [url] (complete with credentials) is an Xtream login to be read
  /// with the API.
  static bool isApi(Uri url) =>
      url.path.endsWith('/player_api.php') &&
      !url.queryParameters.containsKey('action') &&
      fromLink(url.toString()) != null;

  /// The login a live channel's address comes from
  /// (`…/live/user/password/123.ts`); `null` for the others.
  static XtreamLogin? fromStream(String text) {
    final u = Uri.tryParse(text);
    if (u == null || !(u.isScheme('http') || u.isScheme('https'))) return null;
    final List<String> path;
    try {
      path = u.pathSegments;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null; // Wrong `%` encoding.
    }
    final i = path.length - 4;
    if (i < 0 || path[i] != 'live' || path[i + 1].isEmpty) return null;
    return XtreamLogin(
      Uri(
        scheme: u.scheme,
        host: u.host,
        port: u.hasPort ? u.port : null,
        // With empty `pathSegments` the trailing slash would be lost.
        path: ['', ...path.take(i).map(Uri.encodeComponent), ''].join('/'),
      ),
      path[i + 1],
      path[i + 2],
    );
  }

  static final _link = RegExp(r'/(get|player_api)\.php$', caseSensitive: false);

  String get apiUrl => _php('player_api');

  /// TV guide (XMLTV) of all the channels.
  String get guideUrl => _php('xmltv');

  /// Address of an API action.
  Uri action(String name) => Uri.parse('$apiUrl&action=$name');

  String _php(String file) =>
      '$base$file.php?username=${Uri.encodeQueryComponent(username)}'
      '&password=${Uri.encodeQueryComponent(password)}';

  /// Is the source saved with [location] (credentials already removed) an
  /// Xtream Codes login?
  static bool isSource(String location) =>
      Uri.tryParse(location.replaceAll(RegExp('[{}]'), ''))?.path
          .endsWith('/player_api.php') ??
      false;

  /// Address of a film, with the extension declared by the server.
  String movieUrl(int id, String format) => _file('movie', id, format);

  String episodeUrl(int id, String format) => _file('series', id, format);

  String _file(String kind, int id, String format) =>
      '$base$kind/${Uri.encodeComponent(username)}/'
      '${Uri.encodeComponent(password)}/$id.'
      '${RegExp(r'^[A-Za-z0-9]{1,8}$').hasMatch(format) ? format : 'mp4'}';

  /// Checks the login before saving it. Throws [XtreamException] if the server
  /// does not answer or does not accept it.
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
            tr(
              'The server refuses the login (HTTP $code): check user and password',
              'Il server rifiuta l\'accesso (HTTP $code): controlla utente e '
                  'password',
            ),
          );
        }
        if (code != HttpStatus.ok) {
          throw XtreamException(
            tr(
              'The server answers with an error: HTTP $code',
              'Il server risponde con un errore: HTTP $code',
            ),
          );
        }
        return XtreamAccount.parse(bytes);
      })().timeout(timeout * 2);
    } on TimeoutException {
      throw XtreamException(
        tr(
          'The server does not answer in time',
          'Il server non risponde in tempo',
        ),
      );
    } on HandshakeException {
      throw XtreamException(
        tr(
          'Invalid HTTPS certificate of the server',
          'Certificato HTTPS del server non valido',
        ),
      );
    } on IOException {
      throw _unreachable;
    } on OSError {
      // On Windows a refused connection can arrive like this.
      throw _unreachable;
    } finally {
      client.close(force: true);
    }
  }

  static XtreamException get _unreachable => XtreamException(
    tr(
      'Server unreachable: check address and port',
      'Server non raggiungibile: controlla indirizzo e porta',
    ),
  );

  /// M3U playlist of the live channels, in the server's order, from the
  /// responses of `get_live_categories` and `get_live_streams`.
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
        ..write(',${name.isEmpty ? tr('Channel $id', 'Canale $id') : name}\n')
        ..write('${base}live/$user/$pass/$id.${account.format}\n');
    }
    return out.toString();
  }
}

/// What is needed of the login response.
final class XtreamAccount {
  const XtreamAccount({
    this.format = 'ts',
    this.offsetHours = 0,
    this.maxConnections,
  });

  /// Reads the response of `player_api.php`. Throws [XtreamException] if the
  /// login is not valid or no longer active.
  factory XtreamAccount.parse(List<int> body) {
    final data = xtreamJson(body);
    final user = data is Map ? data['user_info'] : null;
    if (user is! Map) {
      throw XtreamException(
        tr(
          'No Xtream Codes server answers at this address',
          'A questo indirizzo non risponde un server Xtream Codes',
        ),
      );
    }
    if (xtreamInt(user['auth']) == 0) {
      throw XtreamException(
        tr(
          'The server does not recognise user or password',
          'Il server non riconosce utente o password',
        ),
      );
    }
    switch ('${user['status']}'.toLowerCase()) {
      case 'expired':
        throw XtreamException(
          tr('The subscription has expired', 'L\'abbonamento è scaduto'),
        );
      case 'banned' || 'disabled':
        throw XtreamException(
          tr(
            'The server has disabled this login',
            'Il server ha disattivato questo accesso',
          ),
        );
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
        _ => null, // zero means no limit, or not declared
      },
    );
  }

  /// Streams allowed at once (`null` = no limit, or it does not say).
  final int? maxConnections;

  /// Extension of the streams: `ts`, or `m3u8` if the server only gives that.
  final String format;

  /// Hours between the server's clock and UTC: catch-up addresses want the
  /// server's time.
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
    // To the quarter of an hour: time zones are no finer, and the result does
    // not change from one update to the next.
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

/// Text on one line, `null` if missing or empty.
String? xtreamText(Object? v) {
  final text = v is String || v is num ? _clean(v) : '';
  return text.isEmpty || text == 'null' ? null : text;
}

/// Address of an image (http only), inside a list too.
String? xtreamImage(Object? v) {
  final text = xtreamText(v is List ? v.firstOrNull : v);
  return text != null && text.startsWith(RegExp('https?://')) ? text : null;
}

/// Rating from 0 to 10; zero means "no rating".
double? xtreamRating(Object? v) {
  final n = double.tryParse('$v'.replaceFirst(',', '.'));
  return n == null || !(n > 0 && n <= 10) ? null : n;
}

/// List of objects. Some servers send it as an object with numeric keys.
Iterable<Map<Object?, Object?>> xtreamList(List<int> body) {
  final data = xtreamJson(body);
  final items = switch (data) {
    List() => data,
    Map() when !data.containsKey('user_info') => data.values,
    _ => throw XtreamException(
      tr(
        'The Xtream Codes server sent an invalid list',
        'Il server Xtream Codes ha mandato un elenco non valido',
      ),
    ),
  };
  return items.whereType<Map<Object?, Object?>>();
}

/// Servers mix numbers, texts and true/false.
int? xtreamInt(Object? v) => switch (v) {
  int() => v,
  bool() => v ? 1 : 0,
  num() => v.toInt(),
  String() => int.tryParse(v.trim()),
  _ => null,
};

/// Text on a single line: a line break would break the playlist.
String _clean(Object? v) =>
    v == null ? '' : '$v'.replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ').trim();
