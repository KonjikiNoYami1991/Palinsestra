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

  /// Come [controlFor], per un server già collegato.
  static Future<String?> askControl(Uri base, String admin, String player) =>
      _talk(
        const Duration(seconds: 10),
        (c) => controlFor(c, base, admin: admin, player: player),
      );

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

/// Collegamento con un codice, per chi ha solo un telecomando: il dispositivo
/// mostra [code], chi amministra lo scrive nella pagina del server («Collega
/// una TV») e il dispositivo ritira il suo token con [collect]. È lo stesso
/// abbinamento della TV LG: nessun token da scrivere.
final class ServerPairing {
  const ServerPairing._(this.base, this.code, this._key);

  /// Indirizzo del server, con la barra finale.
  final Uri base;

  /// Sei cifre, da mostrare. Vale dieci minuti e una volta sola.
  final String code;
  final String _key;

  /// Chiede un codice al server scritto in [address].
  static Future<ServerPairing> begin(
    String address, {
    Duration timeout = const Duration(seconds: 10),
  }) {
    final parsed = ServerLink.parseAddress(address);
    if (parsed == null) {
      throw const ServerLinkException('Indirizzo del server non valido');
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
      throw const ServerLinkException(
        'Il server è di una versione che non collega con il codice: '
        'aggiornalo, oppure usa il token',
      );
    });
  }

  /// `null` finché nessuno ha scritto il codice. Lancia
  /// [ServerLinkException] se il codice è scaduto.
  Future<ServerLink?> collect({
    Duration timeout = const Duration(seconds: 10),
  }) => _talk(timeout, (client) async {
    final (status, data) = await _send(client, base.resolve('tv/pair/$_key'));
    if (status == HttpStatus.notFound) {
      throw const ServerLinkException('Il codice è scaduto: chiedine un altro');
    }
    if (status != HttpStatus.ok || data is! Map) {
      throw const ServerLinkException('Risposta del server non valida');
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
    this.channel = '',
    this.bytes = 0,
    this.paused = false,
    this.url,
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

  /// Nome del canale.
  final String channel;
  final int bytes;
  final bool paused;

  /// Da guardare, se è finita (contiene il token dei player).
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

/// Una regola di registrazione automatica del server.
final class ServerRule {
  const ServerRule._(this._json);

  /// Così com'è arrivata: si rimanda intera.
  final Map<String, Object?> _json;

  String get id => _json['id']! as String;
  String get text => _json['text'] as String? ?? '';
  String? get channel => _json['channel'] as String?;
  bool get enabled => _json['enabled'] != false;

  /// Registrazioni già in programma.
  int get planned => _json['planned'] as int? ?? 0;

  static List<ServerRule> _all(Object? data) => [
    if (data is List)
      for (final j in data)
        if (j is Map<String, Object?> && j['id'] is String) ServerRule._(j),
  ];
}

/// Registrazioni di un Palinsestra Server. Serve il token per registrare
/// ([ServerLink.askControl]) o quello di amministrazione: quello dei player
/// permette solo di guardare.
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

  /// Elimina una registrazione, file compreso.
  Future<List<ServerRecording>> delete(String id) =>
      _call('DELETE', 'recordings/$id');

  Future<List<ServerRecording>> pause(String id, bool on) =>
      _call('POST', 'recordings/$id/${on ? 'pause' : 'resume'}');

  Future<List<ServerRule>> rules() async =>
      ServerRule._all(await _ask('GET', 'rules'));

  /// Registra ogni nuova puntata di [title] sul canale.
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

  Future<List<ServerRule>> deleteRule(String id) async =>
      ServerRule._all(await _ask('DELETE', 'rules/$id'));

  Future<List<ServerRecording>> _call(
    String method,
    String path, [
    Object? body,
  ]) async => [
    for (final j in await _ask(method, path, body)) ?ServerRecording._of(j),
  ];

  Future<List<Object?>> _ask(String method, String path, [Object? body]) =>
      _talk(timeout, (client) async {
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
        if (code >= 200 && code < 300 && data is List) return data;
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

/// Film cominciati, visti e "La mia lista", in comune tra i dispositivi che
/// guardano dallo stesso server. Le voci sono quelle di `server/`,
/// `viewing.dart`: vince la più recente.
final class ServerViewing {
  const ServerViewing(
    this.base,
    this.token, {
    this.timeout = const Duration(seconds: 10),
  });

  /// Indirizzo del server, con la barra finale.
  final Uri base;

  /// Token dei player: ognuno ha i suoi.
  final String token;
  final Duration timeout;

  /// Manda le modifiche (se ce ne sono) e riceve tutto.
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
      throw const ServerLinkException('Il server non tiene i film visti');
    }
    List<Map<String, Object?>> read(String key) => switch (data[key]) {
      final List<Object?> l => l.whereType<Map<String, Object?>>().toList(),
      _ => const [],
    };
    return (entries: read('entries'), list: read('list'));
  });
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
