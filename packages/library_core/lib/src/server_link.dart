// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:m3u_core/m3u_core.dart' show M3uEntry;
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'official.dart';
import 'parental.dart';
import 'sync.dart';
import 'wltv.dart' show isWltvUrl;

/// Failed link to a Palinsestra server, with a message already suitable for the
/// user (never tokens or addresses).
final class ServerLinkException implements Exception {
  const ServerLinkException(
    this.message, {
    this.unauthorized = false,
    this.expired = false,
  });

  final String message;

  /// The token is not good (any more): it must be asked for again.
  final bool unauthorized;

  /// The code to link with has expired: waiting any longer is useless.
  final bool expired;

  @override
  String toString() => message;
}

/// Link to a Palinsestra Server (`server/`): checks address and token and
/// derives the address of the unified playlist, which the app then uses like
/// any other source (guide included).
///
/// Both the administration token and the players' one are fine: in the first
/// case the server is asked for the players' one and **only** that is kept.
final class ServerLink {
  const ServerLink._(this.playlistUrl, this.control);

  /// The server's default port.
  static const defaultPort = 8750;

  /// Unified playlist, with the players' token.
  final String playlistUrl;

  /// Token for recording (`null` if only the players' one was given, or if the
  /// server is a version that does not know it).
  final String? control;

  /// Base address from what the user types: `192.168.1.5`, `nas:9000`,
  /// `https://tv.example/iptv`, or the playlist address copied from the server
  /// page (then the token is there too). `null` if it is not valid.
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
      throw ServerLinkException(
        tr('Invalid server address', 'Indirizzo del server non valido'),
      );
    }
    final secret = token.trim().isEmpty ? parsed.token ?? '' : token.trim();
    if (secret.isEmpty || secret.contains(RegExp(r'[^\x21-\x7e]'))) {
      throw ServerLinkException(
        tr('Token missing or not valid', 'Token mancante o non valido'),
      );
    }
    return _talk(timeout, (c) => _connect(c, parsed.base, secret));
  }

  static Future<ServerLink> _connect(
    HttpClient client,
    Uri base,
    String token,
  ) async {
    await _checkServer(client, base);
    var player = token;
    String? control;
    final (code, status) = await _send(
      client,
      base.resolve('v1/status'),
      token: token,
    );
    if (code == HttpStatus.ok && status is Map) {
      final url = Uri.tryParse('${status['playlistUrl']}');
      player = url?.queryParameters['token'] ?? '';
      control = await controlFor(client, base, admin: token, player: player);
    } else {
      final (playlistCode, _) = await _send(
        client,
        base.resolve('playlist.m3u'),
        token: token,
        method: 'HEAD',
      );
      // 503: right token, the server is still loading the playlists.
      if (playlistCode != HttpStatus.ok &&
          playlistCode != HttpStatus.serviceUnavailable) {
        throw ServerLinkException(
          tr(
            'The server does not recognise the token',
            'Il server non riconosce il token',
          ),
        );
      }
    }
    if (player.isEmpty) {
      throw ServerLinkException(
        tr('Invalid answer from the server', 'Risposta del server non valida'),
      );
    }
    return ServerLink._(
      base
          .resolve('playlist.m3u')
          .replace(queryParameters: {'token': player})
          .toString(),
      control,
    );
  }

  /// Like [controlFor], for a server already linked.
  static Future<String?> askControl(Uri base, String admin, String player) =>
      _talk(
        const Duration(seconds: 10),
        (c) => controlFor(c, base, admin: admin, player: player),
      );

  /// With the administration token it asks for the recording token of whoever
  /// watches with [player], so only the second one stays on the device.
  static Future<String?> controlFor(
    HttpClient client,
    Uri base, {
    required String admin,
    required String player,
  }) async {
    final (code, data) = await _send(
      client,
      base.resolve('v1/control'),
      token: admin,
      method: 'POST',
      body: {'token': player},
    );
    if (code == HttpStatus.forbidden && data is Map) {
      throw ServerLinkException('${data['message']}');
    }
    final control = data is Map ? data['control'] : null;
    return code == HttpStatus.ok && control is String ? control : null;
  }
}

/// Linking with a code, for those who only have a remote control: the device
/// shows [code], the administrator types it in the server page ("Link a TV")
/// and the device collects its token with [collect]. It is the same pairing as
/// the LG TV's: no token to type.
final class ServerPairing {
  const ServerPairing._(this.base, this.code, this._key);

  /// The server's address, with the trailing slash.
  final Uri base;

  /// Six digits, to be shown. Valid for ten minutes and only once.
  final String code;
  final String _key;

  /// Asks the server typed in [address] for a code.
  static Future<ServerPairing> begin(
    String address, {
    Duration timeout = const Duration(seconds: 10),
  }) {
    final parsed = ServerLink.parseAddress(address);
    if (parsed == null) {
      throw ServerLinkException(
        tr('Invalid server address', 'Indirizzo del server non valido'),
      );
    }
    return _talk(timeout, (client) async {
      await _checkServer(client, parsed.base);
      final (status, data) = await _send(
        client,
        parsed.base.resolve('tv/pair'),
        method: 'POST',
      );
      if (status == HttpStatus.ok &&
          data is Map &&
          data['code'] is String &&
          data['key'] is String) {
        return ServerPairing._(
          parsed.base,
          data['code'] as String,
          data['key'] as String,
        );
      }
      throw ServerLinkException(
        tr(
          'The server\'s version cannot link with a code: update it, or '
              'use the token',
          'Il server è di una versione che non collega con il codice: '
              'aggiornalo, oppure usa il token',
        ),
      );
    });
  }

  /// `null` until someone types the code. Throws [ServerLinkException] if the
  /// code has expired.
  Future<ServerLink?> collect({
    Duration timeout = const Duration(seconds: 10),
  }) => _talk(timeout, (client) async {
    final (status, data) = await _send(client, base.resolve('tv/pair/$_key'));
    if (status == HttpStatus.notFound) {
      throw ServerLinkException(
        tr(
          'The code has expired: ask for another one',
          'Il codice è scaduto: chiedine un altro',
        ),
        expired: true,
      );
    }
    if (status != HttpStatus.ok || data is! Map) {
      throw ServerLinkException(
        tr('Invalid answer from the server', 'Risposta del server non valida'),
      );
    }
    final token = data['token'], control = data['control'];
    if (token is! String || token.isEmpty) return null;
    return ServerLink._(
      base
          .resolve('playlist.m3u')
          .replace(queryParameters: {'token': token})
          .toString(),
      control is String ? control : null,
    );
  });
}

/// A conversation with a server: maximum time and network errors translated
/// into [ServerLinkException].
Future<T> _talk<T>(
  Duration timeout,
  Future<T> Function(HttpClient client) body,
) async {
  final client = NetworkOptions.client(timeout: timeout);
  try {
    return await body(client).timeout(timeout * 2);
  } on TimeoutException {
    throw ServerLinkException(
      tr(
        'The server does not answer in time',
        'Il server non risponde in tempo',
      ),
    );
  } on HandshakeException {
    throw ServerLinkException(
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

ServerLinkException get _unreachable => ServerLinkException(
  tr(
    'Server unreachable: check address and port',
    'Server non raggiungibile: controlla indirizzo e porta',
  ),
);

/// Before sending a token, check who you are talking to.
Future<void> _checkServer(HttpClient client, Uri base) async {
  final (code, health) = await _send(client, base.resolve('health'));
  if (code == HttpStatus.forbidden &&
      health is Map &&
      health['error'] == 'not_local') {
    throw ServerLinkException(
      tr(
        'The server accepts only devices of the local network',
        'Il server accetta solo dispositivi della rete locale',
      ),
    );
  }
  if (code != HttpStatus.ok || health is! Map || !health.containsKey('ready')) {
    throw ServerLinkException(
      tr(
        'No Palinsestra server answers at this address',
        'A questo indirizzo non risponde un server Palinsestra',
      ),
    );
  }
}

/// Code and JSON body of the response (`null` if it is not JSON).
Future<(int, Object?)> _send(
  HttpClient client,
  Uri uri, {
  String? token,
  String method = 'GET',
  Object? body,
}) async {
  final req = await client.openUrl(method, uri);
  // A redirect would take the token elsewhere.
  req.followRedirects = false;
  req.headers.set(HttpHeaders.acceptLanguageHeader, language);
  if (token != null) {
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) {
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(jsonEncode(body)));
  }
  final res = await req.close();
  final bytes = <int>[];
  await for (final chunk in res) {
    bytes.addAll(chunk);
    if (bytes.length > 4 * 1024 * 1024) break;
  }
  try {
    return (res.statusCode, jsonDecode(utf8.decode(bytes)));
  } on FormatException {
    return (res.statusCode, null); // It is not JSON: the code is enough.
  }
}

/// Why the server does not pass a channel on. A player only sees that the
/// address does not open; the reason is in the body of the answer.
final class ServerRefusal {
  const ServerRefusal({
    this.official,
    this.message,
    this.protected = false,
    this.locked = false,
    this.link,
  });

  /// The channel plays only on YouTube or Twitch, with their player.
  final OfficialVideo? official;
  final String? message;

  /// Protected by DRM: trying again is pointless.
  final bool protected;

  /// WorldLiveTV link of a protected channel, to open it here with the official
  /// module (servers after 0.10.1).
  final String? link;

  /// Blocked by the server's parental control: it takes the PIN.
  final bool locked;

  /// Asks about [url], an address given by the server; `null` for all others,
  /// if the channel opens after all or if the server does not answer.
  static Future<ServerRefusal?> of(String url) async {
    if (ServerAdmin.parseStream(url) == null) return null;
    try {
      return await _talk(const Duration(seconds: 10), (client) async {
        final req = await client.getUrl(
          Uri.parse(ServerLocks.shared.urlFor(url.trim())),
        );
        // A redirect would take the token elsewhere.
        req.followRedirects = false;
        req.headers.set(HttpHeaders.acceptLanguageHeader, language);
        final res = await req.close();
        // It opens: no need to receive the video, closing is enough.
        if (res.statusCode < 400) return null;
        final data = jsonDecode(await utf8.decodeStream(res));
        if (data is! Map) return null;
        final link = data['official'];
        return ServerRefusal(
          official: link is Map ? OfficialVideo.of('${link['url']}') : null,
          message: data['message'] is String ? '${data['message']}' : null,
          protected: data['protected'] == true,
          locked: data['error'] == 'locked',
          link: switch (data['link']) {
            final String link when isWltvUrl(link) => link,
            _ => null,
          },
        );
      });
    } on ServerLinkException {
      return null;
    } on FormatException {
      return null;
    }
  }
}

/// A recording of the server, as seen by the app.
final class ServerRecording {
  const ServerRecording({
    required this.id,
    required this.channelId,
    required this.title,
    required this.start,
    required this.stop,
    required this.state,
    this.before = Duration.zero,
    this.after = Duration.zero,
    this.error,
    this.channel = '',
    this.bytes = 0,
    this.paused = false,
    this.url,
  });

  final String id;
  final String channelId;
  final String title;

  /// Time of the programme: the server also records the margins [before] and
  /// [after].
  final DateTime start;
  final DateTime stop;
  final Duration before;
  final Duration after;

  /// `scheduled`, `recording`, `done` or `failed`.
  final String state;

  /// Last problem reported by the server.
  final String? error;

  /// Name of the channel.
  final String channel;
  final int bytes;
  final bool paused;

  /// To watch, if it is finished (it contains the players' token).
  final String? url;

  bool get done => state == 'done';
  bool get scheduled => state == 'scheduled';
  bool get recording => state == 'recording';

  static ServerRecording? _of(Object? j) {
    if (j case {
      'id': final String id,
      'channelId': final String channelId,
      'title': final String title,
      'start': final String start,
      'stop': final String stop,
      'state': final String state,
    }) {
      final from = DateTime.tryParse(start), to = DateTime.tryParse(stop);
      if (from == null || to == null) return null;
      return ServerRecording(
        id: id,
        channelId: channelId,
        title: title,
        start: from,
        stop: to,
        state: state,
        before: Duration(seconds: j['before'] as int? ?? 0),
        after: Duration(seconds: j['after'] as int? ?? 0),
        error: j['error'] as String?,
        channel: j['channel'] as String? ?? '',
        bytes: j['bytes'] as int? ?? 0,
        paused: j['paused'] == true,
        url: j['url'] as String?,
      );
    }
    return null;
  }
}

/// Something the server wants to say: space running out, a recording that
/// failed, a playlist that is off.
final class ServerAlert {
  const ServerAlert._(this._json);

  final Map<String, Object?> _json;

  String get id => _json['id']! as String;
  String get title => _json['title'] as String? ?? '';
  String get text => _json['text'] as String? ?? '';
  DateTime? get at =>
      DateTime.tryParse(_json['at'] as String? ?? '')?.toLocal();
  bool get urgent => _json['urgent'] == true;

  /// It goes away with [ServerAdmin.seen]; the others when they are solved.
  bool get dismissible => _json['dismissible'] == true;

  static List<ServerAlert> _all(Object? data) => [
    if (data is List)
      for (final j in data)
        if (j is Map<String, Object?> && j['id'] is String) ServerAlert._(j),
  ];
}

/// An automatic recording rule of the server.
final class ServerRule {
  const ServerRule._(this._json);

  /// Just as it arrived: it is sent back whole.
  final Map<String, Object?> _json;

  /// Every option, for the window that edits them.
  Map<String, Object?> get json => Map.of(_json);

  String get id => _json['id']! as String;
  String get text => (_json['label'] ?? _json['text']) as String? ?? '';
  String? get channel => _json['channel'] as String?;
  bool get enabled => _json['enabled'] != false;

  /// Recordings already scheduled.
  int get planned => _json['planned'] as int? ?? 0;

  static List<ServerRule> _all(Object? data) => [
    if (data is List)
      for (final j in data)
        if (j is Map<String, Object?> && j['id'] is String) ServerRule._(j),
  ];
}

/// Recordings of a Palinsestra Server. They need the recording token
/// ([ServerLink.askControl]) or the administration one: the players' one only
/// allows watching.
final class ServerAdmin {
  const ServerAdmin(
    this.base,
    this.token, {
    this.timeout = const Duration(seconds: 10),
  });

  /// The server's address, with the trailing slash.
  final Uri base;
  final String token;
  final Duration timeout;

  static final _stream = RegExp(r'^(.*/)stream/([0-9a-f]{20})$');

  /// Server and channel from a stream address given by the server
  /// (`…/stream/<id>?token=…`); `null` for all other addresses.
  static ({Uri base, String channelId})? parseStream(String url) {
    final u = Uri.tryParse(url.trim());
    if (u == null || !(u.isScheme('http') || u.isScheme('https'))) return null;
    final m = _stream.firstMatch(u.path);
    if (m == null ||
        u.host.isEmpty ||
        !u.queryParameters.containsKey('token')) {
      return null;
    }
    return (
      base: Uri(
        scheme: u.scheme,
        host: u.host,
        port: u.hasPort ? u.port : null,
        path: m[1],
      ),
      channelId: m[2]!,
    );
  }

  Future<List<ServerRecording>> recordings() => _call('GET', 'recordings');

  /// Schedules a recording; without [start] it begins right away. Without
  /// [title] the server uses the one from its guide.
  Future<List<ServerRecording>> record({
    required String channelId,
    required DateTime stop,
    DateTime? start,
    String? title,
  }) {
    // The server refuses control characters and titles over 200.
    var name = (title ?? '').replaceAll(RegExp(r'[\x00-\x1f]+'), ' ').trim();
    if (name.length > 200) {
      name = String.fromCharCodes(name.runes.take(100)).trim();
    }
    return _call('POST', 'recordings', {
      'channel': channelId,
      'start': ?start?.toUtc().toIso8601String(),
      'stop': stop.toUtc().toIso8601String(),
      if (name.isNotEmpty) 'title': name,
    });
  }

  /// Removes a scheduled recording; if it has begun in the meantime it stops it
  /// **keeping the file**. Finished ones are not touched.
  Future<List<ServerRecording>> cancel(String id) async {
    final all = await recordings();
    final r = all.where((r) => r.id == id).firstOrNull;
    if (r == null) return all;
    if (r.recording) return _call('POST', 'recordings/$id/stop');
    if (r.scheduled) return _call('DELETE', 'recordings/$id');
    return all;
  }

  /// Deletes a recording, file included.
  Future<List<ServerRecording>> delete(String id) =>
      _call('DELETE', 'recordings/$id');

  Future<List<ServerRecording>> pause(String id, bool on) =>
      _call('POST', 'recordings/$id/${on ? 'pause' : 'resume'}');

  /// What calls for attention (empty with a server that does not know it yet).
  Future<List<ServerAlert>> alerts() async {
    try {
      return ServerAlert._all(await _ask('GET', 'alerts'));
    } on ServerLinkException catch (e) {
      if (e.unauthorized) rethrow;
      return const [];
    }
  }

  Future<List<ServerAlert>> seen(String id) async => ServerAlert._all(
    await _ask('POST', 'alerts/seen', {
      'ids': [id],
    }),
  );

  Future<List<ServerRule>> rules() async =>
      ServerRule._all(await _ask('GET', 'rules'));

  /// Records every new episode of [title] on the channel.
  Future<List<ServerRule>> always(String title, String channelId) async =>
      ServerRule._all(
        await _ask('POST', 'rules', {
          'text': title,
          'match': 'exact',
          'channelId': channelId,
        }),
      );

  Future<List<ServerRule>> enableRule(ServerRule rule, bool on) async =>
      ServerRule._all(
        await _ask('PUT', 'rules/${rule.id}', {...rule._json, 'enabled': on}),
      );

  /// Creates a rule or, with [id], changes it: [rule] holds every option.
  Future<List<ServerRule>> saveRule(
    Map<String, Object?> rule, {
    String? id,
  }) async => ServerRule._all(
    await _ask(
      id == null ? 'POST' : 'PUT',
      id == null ? 'rules' : 'rules/$id',
      rule,
    ),
  );

  /// What [rule] would record in the coming days.
  Future<List<({String title, String channel, DateTime start, DateTime stop})>>
  previewRule(Map<String, Object?> rule) async => [
    for (final j in await _ask('POST', 'rules/preview', rule))
      if (j case {
        'title': final String title,
        'channel': final String channel,
        'start': final String start,
        'stop': final String stop,
      })
        (
          title: title,
          channel: channel,
          start: DateTime.parse(start),
          stop: DateTime.parse(stop),
        ),
  ];

  /// The server's channels, each with its group, to choose those of a rule.
  Future<List<({String id, String name, List<String> group})>>
  channels() async {
    final data = await _request('GET', 'tv/channels');
    return [
      if (data case {'channels': final List<Object?> all})
        for (final j in all)
          if (j case {'id': final String id, 'name': final String name})
            (
              id: id,
              name: name,
              group: [
                if (j['group'] case final List<Object?> g)
                  ...g.whereType<String>(),
              ],
            ),
    ];
  }

  Future<List<ServerRule>> deleteRule(String id) async =>
      ServerRule._all(await _ask('DELETE', 'rules/$id'));

  /// The server's parental control; with [change], what to change. It takes the
  /// administration token and, if there is a PIN, having unlocked it
  /// ([ServerLocks]).
  Future<Map<String, Object?>> parental([Map<String, Object?>? change]) async {
    final data = await _request(
      change == null ? 'GET' : 'PATCH',
      'v1/parental',
      change,
    );
    if (data is Map<String, Object?>) return data;
    throw ServerLinkException(
      tr('Invalid answer from the server', 'Risposta del server non valida'),
    );
  }

  Future<List<ServerRecording>> _call(
    String method,
    String path, [
    Object? body,
  ]) async => [
    for (final j in await _ask(method, path, body)) ?ServerRecording._of(j),
  ];

  Future<List<Object?>> _ask(String method, String path, [Object? body]) async {
    final data = await _request(method, 'v1/$path', body);
    if (data is List) return data;
    throw ServerLinkException(
      tr('Invalid answer from the server', 'Risposta del server non valida'),
    );
  }

  Future<Object?> _request(
    String method,
    String path, [
    Object? body,
  ]) => _talk(timeout, (client) async {
    if (token.isEmpty || token.contains(RegExp(r'[^\x21-\x7e]'))) {
      throw ServerLinkException(
        tr('Token missing or not valid', 'Token mancante o non valido'),
        unauthorized: true,
      );
    }
    await _checkServer(client, base);
    final (code, data) = await _send(
      client,
      base.resolve(path),
      token: ServerLocks.shared.tokenFor(base, token),
      method: method,
      body: body,
    );
    if (code == HttpStatus.unauthorized) {
      throw ServerLinkException(
        tr(
          'The server does not accept the token: to record the administration '
              'one is needed',
          'Il server non accetta il token: per registrare serve quello di '
              'amministrazione',
        ),
        unauthorized: true,
      );
    }
    if (code >= 200 && code < 300) return data;
    final message = data is Map ? data['message'] : null;
    if (message is! String) {
      throw ServerLinkException(
        tr('Invalid answer from the server', 'Risposta del server non valida'),
      );
    }
    throw ServerLinkException(
      message.startsWith('channel:')
          ? tr(
              'The server no longer has this channel: update the playlist',
              'Il server non ha più questo canale: aggiorna la playlist',
            )
          : message,
    );
  });
}

/// State shared among the devices of whoever uses the same players' token.
final class ServerSync {
  const ServerSync(
    this.base,
    this.token, {
    this.timeout = const Duration(seconds: 10),
  });

  /// The server's address, with the trailing slash.
  final Uri base;

  /// Players' token (everyone's or a user's): each has its own state.
  final String token;
  final Duration timeout;

  /// Reads the state, passes it to [change] and saves the result. If another
  /// device has written in the meantime, it starts again from what is there
  /// now.
  ///
  /// [revision] gets that of the state about to be passed to [change], then
  /// that of the saved one. It only grows: a lower one than before means that
  /// the server has started again from nothing, or from an old copy.
  Future<SyncState> update(
    SyncState Function(SyncState remote) change, {
    void Function(int rev)? revision,
  }) => _talk(timeout, (client) async {
    await _checkServer(client, base);
    var (code, data) = await _send(client, base.resolve('sync'), token: token);
    for (var i = 0; i < 5; i++) {
      final (rev, remote) = _read(code, data);
      revision?.call(rev);
      final next = change(remote);
      if (next.sameAs(remote)) return next;
      (code, data) = await _send(
        client,
        base.resolve('sync'),
        token: token,
        method: 'PUT',
        body: {'rev': rev, 'state': next.toJson()},
      );
      if (code == HttpStatus.ok) {
        revision?.call(rev + 1);
        return next;
      }
    }
    throw ServerLinkException(
      tr(
        'The server is busy: trying again later',
        'Il server è occupato: riprovo dopo',
      ),
    );
  });

  static (int, SyncState) _read(int code, Object? data) {
    if ((code == HttpStatus.ok || code == HttpStatus.conflict) &&
        data is Map &&
        data['rev'] is int) {
      return (data['rev'] as int, SyncState.fromJson(data['state']));
    }
    throw switch (code) {
      HttpStatus.unauthorized => ServerLinkException(
        tr(
          'The server does not recognise the token: link it again',
          'Il server non riconosce il token: collegalo di nuovo',
        ),
        unauthorized: true,
      ),
      HttpStatus.notFound => ServerLinkException(
        tr(
          'The server\'s version cannot synchronise: update it',
          'Il server è di una versione che non sincronizza: aggiornalo',
        ),
      ),
      HttpStatus.requestEntityTooLarge => ServerLinkException(
        tr(
          'Favourites and reminders are too many for the server',
          'Preferiti e promemoria sono troppi per il server',
        ),
      ),
      _ => ServerLinkException(
        tr('Invalid answer from the server', 'Risposta del server non valida'),
      ),
    };
  }
}

/// Films begun, watched and "My list", shared among the devices that watch from
/// the same server. The entries are those of `server/`, `viewing.dart`: the
/// most recent wins.
final class ServerViewing {
  const ServerViewing(
    this.base,
    this.token, {
    this.timeout = const Duration(seconds: 10),
  });

  /// The server's address, with the trailing slash.
  final Uri base;

  /// Players' token: each has their own.
  final String token;
  final Duration timeout;

  /// Sends the edits (if any) and receives everything.
  Future<
    ({List<Map<String, Object?>> entries, List<Map<String, Object?>> list})
  >
  exchange({
    List<Map<String, Object?>> entries = const [],
    List<Map<String, Object?>> list = const [],
  }) => _talk(timeout, (client) async {
    await _checkServer(client, base);
    final send = entries.isNotEmpty || list.isNotEmpty;
    final (code, data) = await _send(
      client,
      base.resolve('viewing'),
      token: token,
      method: send ? 'POST' : 'GET',
      body: send ? {'entries': entries, 'list': list} : null,
    );
    if (code != HttpStatus.ok || data is! Map) {
      throw ServerLinkException(
        tr(
          'The server does not keep the watched films',
          'Il server non tiene i film visti',
        ),
      );
    }
    List<Map<String, Object?>> read(String key) => switch (data[key]) {
      final List<Object?> l => l.whereType<Map<String, Object?>>().toList(),
      _ => const [],
    };
    return (entries: read('entries'), list: read('list'));
  });
}

/// Which way a channel of the server, its group or its playlist goes.
final class ServerVpnChoice {
  const ServerVpnChoice({
    required this.level,
    required this.levels,
    required this.label,
    required this.enabled,
    required this.editable,
    required this.own,
    required this.vpn,
    required this.inherited,
    required this.profiles,
    this.scopes = const [],
    this.reason,
  });

  /// The choice made at each level (`vpn` null = normal network); empty from an
  /// older server.
  final List<({String level, String label, bool own, String? vpn})> scopes;

  /// The name of the choice in force, if any.
  final String? reason;

  /// `channel`, `group` or `playlist`, and which of these can be chosen.
  final String level;
  final List<String> levels;
  final String label;

  /// The server's VPNs are on.
  final bool enabled;

  /// The viewer can change the choice, which applies to the whole server.
  final bool editable;

  /// There is a choice made at this very level.
  final bool own;

  /// Id of the VPN it goes through now, and of the one that would be used
  /// without this level's choice (`null` = normal network).
  final String? vpn;
  final String? inherited;

  /// Id and name of each VPN of the server.
  final List<({String id, String name})> profiles;

  String nameOf(String? id) =>
      profiles.where((p) => p.id == id).firstOrNull?.name ??
      tr('normal network', 'rete normale');

  static ServerVpnChoice? _of(String level, Object? j) => switch (j) {
    {
      'levels': final List<Object?> levels,
      'profiles': final List<Object?> profiles,
    } =>
      ServerVpnChoice(
        level: level,
        levels: [...levels.whereType<String>()],
        label: '${j['label'] ?? ''}',
        enabled: j['enabled'] != false,
        editable: j['editable'] == true,
        own: j['own'] == true,
        vpn: j['vpn'] as String?,
        inherited: j['inherited'] as String?,
        profiles: [
          for (final p in profiles)
            if (p case {'id': final String id, 'name': final String name})
              (id: id, name: name),
        ],
        scopes: [
          if (j['scopes'] case final List<Object?> all)
            for (final x in all)
              if (x case {'of': final String of})
                (
                  level: of,
                  label: '${x['label'] ?? ''}',
                  own: x['own'] == true,
                  vpn: x['vpn'] as String?,
                ),
        ],
        reason: switch (j['why']) {
          {'label': final String label} => label,
          _ => null,
        },
      ),
    _ => null,
  };
}

/// The VPNs of a Palinsestra Server, chosen from a linked app: the stream
/// already comes from the server, so it is the server that must go through the
/// VPN.
final class ServerVpn {
  const ServerVpn(
    this.base,
    this.token,
    this.channelId, {
    this.timeout = const Duration(seconds: 20),
  });

  /// From a stream address given by the server; `null` for all others.
  static ServerVpn? ofStream(String url) {
    final s = ServerAdmin.parseStream(url);
    final token = Uri.tryParse(url.trim())?.queryParameters['token'];
    return s == null || token == null || token.isEmpty
        ? null
        : ServerVpn(s.base, token, s.channelId);
  }

  final Uri base;
  final String token;
  final String channelId;
  final Duration timeout;

  Future<ServerVpnChoice> read([String level = 'channel']) => _call(level);

  /// Goes through VPN [id]; `null` = normal network.
  ///
  /// With [only]: just this one. The wider choices that use a VPN are dropped,
  /// or, without a VPN, nothing is left behind if it is not needed.
  Future<ServerVpnChoice> choose(
    String level,
    String? id, {
    bool only = false,
  }) => _call(level, {'vpn': id, if (only) 'only': true});

  /// Name of the VPN of every channel of the server that goes through one, by
  /// id; empty from an older server.
  Future<Map<String, String>> marks() => _talk(timeout, (client) async {
    final (code, data) = await _send(
      client,
      base.resolve('tv/vpn'),
      token: token,
    );
    return {
      if (code == HttpStatus.ok)
        if (data case {'channels': final Map<String, Object?> all})
          for (final MapEntry(:key, :value) in all.entries)
            if (value is String) key: value,
    };
  });

  /// Goes back to following the group, the playlist or the general choice.
  Future<ServerVpnChoice> inherit(String level) =>
      _call(level, const {'inherit': true});

  Future<ServerVpnChoice> _call(String level, [Object? body]) => _talk(
    timeout,
    (client) async {
      final (code, data) = await _send(
        client,
        base
            .resolve('tv/vpn')
            .replace(queryParameters: {'channel': channelId, 'of': level}),
        token: token,
        method: body == null ? 'GET' : 'PUT',
        body: body,
      );
      final choice = ServerVpnChoice._of(level, data);
      if (code == HttpStatus.ok && choice != null) return choice;
      throw ServerLinkException(switch (code) {
        HttpStatus.notFound => tr(
          'The server does not know this channel, or its version has no '
              'VPN: update the playlist and the server',
          'Il server non conosce questo canale, o è di una versione senza '
              'VPN: aggiorna la playlist e il server',
        ),
        HttpStatus.unauthorized => tr(
          'The server does not recognise the token',
          'Il server non riconosce il token',
        ),
        _ when data is Map && data['message'] is String => '${data['message']}',
        _ => tr(
          'Invalid answer from the server',
          'Risposta del server non valida',
        ),
      });
    },
  );
}

/// A server or a TV did not accept the PIN.
final class PinNotAccepted implements Exception {
  const PinNotAccepted({this.wait});

  /// Too many wrong ones: how long before trying again.
  final Duration? wait;
}

/// The linked servers that have been unlocked with the PIN. The server gives a
/// temporary token that takes the place of the usual one, in the addresses and
/// in the requests, until it expires: here it is never saved.
final class ServerLocks {
  ServerLocks({DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// Those of this copy of the app.
  static final shared = ServerLocks();

  final DateTime Function() _now;

  /// By the token it takes the place of.
  final _open = <String, ({Uri base, String token, DateTime until})>{};

  /// Is some server unlocked?
  bool get any {
    _clean();
    return _open.isNotEmpty;
  }

  void _clean() {
    final now = _now();
    _open.removeWhere((_, g) => !now.isBefore(g.until));
  }

  /// [url] with the temporary token, if its server is unlocked.
  String urlFor(String url) {
    _clean();
    for (final MapEntry(key: token, value: g) in _open.entries) {
      if (url.startsWith('${g.base}')) return url.replaceAll(token, g.token);
    }
    return url;
  }

  String tokenFor(Uri base, String token) {
    _clean();
    final g = _open[token];
    return g != null && g.base == base ? g.token : token;
  }

  /// Is [url] a channel that its server marked as blocked, and not unlocked?
  bool closes(M3uEntry entry) =>
      entry.attribute(ParentalView.attribute) != null &&
      ServerAdmin.parseStream(entry.streamUrl) != null &&
      urlFor(entry.streamUrl) == entry.streamUrl;

  /// The parental control of [base] for whoever has [token]: `null` = off, or
  /// it does not concern them. Throws [ServerLinkException].
  Future<({bool locked})?> state(Uri base, String token) =>
      _talk(const Duration(seconds: 5), (client) async {
        final (code, data) = await _send(
          client,
          base.resolve('parental'),
          token: tokenFor(base, token),
        );
        return switch (data) {
          {'state': {'locked': final bool locked}} when code == HttpStatus.ok =>
            (locked: locked),
          // An older server has no parental control.
          _ => null,
        };
      });

  /// Unlocks [base] for [length] (`null` = as long as possible, 12 hours).
  /// Throws [PinNotAccepted] and [ServerLinkException].
  Future<void> unlock(Uri base, String token, String pin, {Duration? length}) =>
      _talk(const Duration(seconds: 10), (client) async {
        final (code, data) = await _send(
          client,
          base.resolve('parental/unlock'),
          token: tokenFor(base, token),
          method: 'POST',
          body: {
            'pin': pin,
            'minutes': (length?.inMinutes ?? 720).clamp(1, 720),
          },
        );
        switch (data) {
          case {'token': final String given, 'until': final String until}
              when code == HttpStatus.ok:
            // Its length counts, not the time: the two clocks may differ.
            final end = _now().add(length ?? const Duration(hours: 12));
            final said = DateTime.tryParse(until);
            _open[token] = (
              base: base,
              token: given,
              until: said != null && said.isBefore(end) && said.isAfter(_now())
                  ? said
                  : end,
            );
          case {'state': _} when code == HttpStatus.ok:
            return; // Off, or already unlocked.
          case {'error': 'pin_wait', 'wait': final num seconds}:
            throw PinNotAccepted(wait: Duration(seconds: seconds.ceil()));
          case {'error': 'pin' || 'pin_wait'}:
            throw const PinNotAccepted();
          default:
            throw ServerLinkException(
              data is Map && data['message'] is String
                  ? '${data['message']}'
                  : tr(
                      'Invalid answer from the server',
                      'Risposta del server non valida',
                    ),
            );
        }
      });

  /// Locks everything again, telling the servers too.
  Future<void> lock() async {
    _clean();
    final all = [..._open.values];
    _open.clear();
    for (final g in all) {
      try {
        await _talk(
          const Duration(seconds: 5),
          (client) => _send(
            client,
            g.base.resolve('parental/lock'),
            token: g.token,
            method: 'POST',
          ),
        );
      } on ServerLinkException {
        // It expires by itself; here the token is already forgotten.
      }
    }
  }
}
