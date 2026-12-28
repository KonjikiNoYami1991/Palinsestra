// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:storage_core/storage_core.dart';

import 'sync.dart';

/// Collegamento a un server Palinsestra non riuscito, con un messaggio già
/// adatto all'utente (mai token o indirizzi).
final class ServerLinkException implements Exception {
  const ServerLinkException(this.message, {this.unauthorized = false});

  final String message;

  /// Il token non va (più) bene: va chiesto di nuovo.
  final bool unauthorized;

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
  const ServerLink._(this.playlistUrl, this.control);

  /// Porta predefinita del server.
  static const defaultPort = 8750;

  /// Playlist unificata, con il token dei player.
  final String playlistUrl;

  /// Token per registrare (`null` se si è dato solo quello dei player, o se
  /// il server è di una versione che non lo conosce).
  final String? control;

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
      control,
    );
  }

  /// Con il token di amministrazione chiede quello per registrare di chi
  /// guarda con [player], così sul dispositivo resta solo il secondo.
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

/// Una conversazione con un server: tempo massimo ed errori di rete tradotti
/// in [ServerLinkException].
Future<T> _talk<T>(
  Duration timeout,
  Future<T> Function(HttpClient client) body,
) async {
  final client = NetworkOptions.client(timeout: timeout);
  try {
    return await body(client).timeout(timeout * 2);
  } on TimeoutException {
    throw const ServerLinkException('Il server non risponde in tempo');
  } on HandshakeException {
    throw const ServerLinkException('Certificato HTTPS del server non valido');
  } on IOException {
    throw _unreachable;
  } on OSError {
    // Su Windows un collegamento rifiutato può arrivare così.
    throw _unreachable;
  } finally {
    client.close(force: true);
  }
}

const _unreachable = ServerLinkException(
  'Server non raggiungibile: controlla indirizzo e porta',
);

/// Prima di mandare un token si controlla con chi si sta parlando.
Future<void> _checkServer(HttpClient client, Uri base) async {
  final (code, health) = await _send(client, base.resolve('health'));
  if (code == HttpStatus.forbidden &&
      health is Map &&
      health['error'] == 'not_local') {
    throw const ServerLinkException(
      'Il server accetta solo dispositivi della rete locale',
    );
  }
  if (code != HttpStatus.ok || health is! Map || !health.containsKey('ready')) {
    throw const ServerLinkException(
      'A questo indirizzo non risponde un server Palinsestra',
    );
  }
}

/// Codice e corpo JSON della risposta (`null` se non è JSON).
Future<(int, Object?)> _send(
  HttpClient client,
  Uri uri, {
  String? token,
  String method = 'GET',
  Object? body,
}) async {
  final req = await client.openUrl(method, uri);
  // Un rinvio porterebbe il token altrove.
  req.followRedirects = false;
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
    return (res.statusCode, null); // Non è JSON: basta il codice.
  }
}

/// Una registrazione del server, vista dall'app.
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
  });

  final String id;
  final String channelId;
  final String title;

  /// Orario della trasmissione: il server registra anche i margini
  /// [before] e [after].
  final DateTime start;
  final DateTime stop;
  final Duration before;
  final Duration after;

  /// `scheduled`, `recording`, `done` o `failed`.
  final String state;

  /// Ultimo problema segnalato dal server.
  final String? error;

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
      );
    }
    return null;
  }
}

/// Registrazioni di un Palinsestra Server. Serve il token di
/// **amministrazione**: quello dei player permette solo di guardare.
final class ServerAdmin {
  const ServerAdmin(
    this.base,
    this.token, {
    this.timeout = const Duration(seconds: 10),
  });

  /// Indirizzo del server, con la barra finale.
  final Uri base;
  final String token;
  final Duration timeout;

  static final _stream = RegExp(r'^(.*/)stream/([0-9a-f]{20})$');

  /// Server e canale da un indirizzo di stream dato dal server
  /// (`…/stream/<id>?token=…`); `null` per tutti gli altri indirizzi.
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

  /// Programma una registrazione; senza [start] comincia subito. Senza
  /// [title] il server usa quello della sua guida.
  Future<List<ServerRecording>> record({
    required String channelId,
    required DateTime stop,
    DateTime? start,
    String? title,
  }) {
    // Il server rifiuta caratteri di controllo e titoli oltre 200.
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

  /// Toglie una registrazione in programma; se intanto è cominciata la ferma
  /// **tenendo il file**. Quelle finite non si toccano.
  Future<List<ServerRecording>> cancel(String id) async {
    final all = await recordings();
    final r = all.where((r) => r.id == id).firstOrNull;
    if (r == null) return all;
    if (r.recording) return _call('POST', 'recordings/$id/stop');
    if (r.scheduled) return _call('DELETE', 'recordings/$id');
    return all;
  }

  Future<List<ServerRecording>> _call(
    String method,
    String path, [
    Object? body,
  ]) => _talk(timeout, (client) async {
    if (token.isEmpty || token.contains(RegExp(r'[^\x21-\x7e]'))) {
      throw const ServerLinkException(
        'Token mancante o non valido',
        unauthorized: true,
      );
    }
    await _checkServer(client, base);
    final (code, data) = await _send(
      client,
      base.resolve('v1/$path'),
      token: token,
      method: method,
      body: body,
    );
    if (code == HttpStatus.unauthorized) {
      throw const ServerLinkException(
        'Il server non accetta il token: per registrare serve quello di '
        'amministrazione',
        unauthorized: true,
      );
    }
    if (code >= 200 && code < 300 && data is List) {
      return [for (final j in data) ?ServerRecording._of(j)];
    }
    final message = data is Map ? data['message'] : null;
    if (message is! String) {
      throw const ServerLinkException('Risposta del server non valida');
    }
    throw ServerLinkException(
      message.startsWith('channel:')
          ? 'Il server non ha più questo canale: aggiorna la playlist'
          : message,
    );
  });
}

/// Stato condiviso tra i dispositivi di chi usa lo stesso token dei player.
final class ServerSync {
  const ServerSync(
    this.base,
    this.token, {
    this.timeout = const Duration(seconds: 10),
  });

  /// Indirizzo del server, con la barra finale.
  final Uri base;

  /// Token dei player (di tutti o di un utente): ognuno ha il suo stato.
  final String token;
  final Duration timeout;

  /// Legge lo stato, lo passa a [change] e salva il risultato. Se intanto un
  /// altro dispositivo ha scritto, si ricomincia da ciò che c'è adesso.
  Future<SyncState> update(SyncState Function(SyncState remote) change) =>
      _talk(timeout, (client) async {
        await _checkServer(client, base);
        var (code, data) = await _send(
          client,
          base.resolve('sync'),
          token: token,
        );
        for (var i = 0; i < 5; i++) {
          final (rev, remote) = _read(code, data);
          final next = change(remote);
          if (next.sameAs(remote)) return next;
          (code, data) = await _send(
            client,
            base.resolve('sync'),
            token: token,
            method: 'PUT',
            body: {'rev': rev, 'state': next.toJson()},
          );
          if (code == HttpStatus.ok) return next;
        }
        throw const ServerLinkException('Il server è occupato: riprovo dopo');
      });

  static (int, SyncState) _read(int code, Object? data) {
    if ((code == HttpStatus.ok || code == HttpStatus.conflict) &&
        data is Map &&
        data['rev'] is int) {
      return (data['rev'] as int, SyncState.fromJson(data['state']));
    }
    throw switch (code) {
      HttpStatus.unauthorized => const ServerLinkException(
        'Il server non riconosce il token: collegalo di nuovo',
        unauthorized: true,
      ),
      HttpStatus.notFound => const ServerLinkException(
        'Il server è di una versione che non sincronizza: aggiornalo',
      ),
      HttpStatus.requestEntityTooLarge => const ServerLinkException(
        'Preferiti e promemoria sono troppi per il server',
      ),
      _ => const ServerLinkException('Risposta del server non valida'),
    };
  }
}

/// Da dove passa un canale del server, il suo gruppo o la sua playlist.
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
  });

  /// `channel`, `group` o `playlist`, e quali di questi si possono scegliere.
  final String level;
  final List<String> levels;
  final String label;

  /// Le VPN del server sono accese.
  final bool enabled;

  /// Chi guarda può cambiare la scelta, che vale per tutto il server.
  final bool editable;

  /// C'è una scelta fatta proprio a questo livello.
  final bool own;

  /// Id della VPN da cui passa adesso, e di quella che si userebbe senza la
  /// scelta di questo livello (`null` = rete normale).
  final String? vpn;
  final String? inherited;

  /// Id e nome di ogni VPN del server.
  final List<({String id, String name})> profiles;

  String nameOf(String? id) =>
      profiles.where((p) => p.id == id).firstOrNull?.name ?? 'rete normale';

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
      ),
    _ => null,
  };
}

/// Le VPN di un Palinsestra Server, scelte da un'app collegata: il flusso
/// arriva già dal server, quindi è lui che deve passare dalla VPN.
final class ServerVpn {
  const ServerVpn(
    this.base,
    this.token,
    this.channelId, {
    this.timeout = const Duration(seconds: 20),
  });

  /// Da un indirizzo di stream dato dal server; `null` per tutti gli altri.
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

  /// Passa dalla VPN [id]; `null` = rete normale.
  Future<ServerVpnChoice> choose(String level, String? id) =>
      _call(level, {'vpn': id});

  /// Torna a seguire il gruppo, la playlist o la scelta generale.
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
        HttpStatus.notFound =>
          'Il server non conosce questo canale, o è di una versione senza '
              'VPN: aggiorna la playlist e il server',
        HttpStatus.unauthorized => 'Il server non riconosce il token',
        _ when data is Map && data['message'] is String => '${data['message']}',
        _ => 'Risposta del server non valida',
      });
    },
  );
}
