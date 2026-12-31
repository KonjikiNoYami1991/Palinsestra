// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Collegamento con il sidecar WorldLiveTV (`sidecar/wltv_resolver`):
/// trasforma i link `plugin://plugin.video.wltvhelper/...` in stream
/// riproducibili.
///
/// - [WltvClient] parla con un sidecar già in ascolto (API HTTP con token).
/// - [WltvSidecar] avvia il sidecar come processo figlio **solo quando
///   serve**, legge la riga `ready`, lo riavvia se è caduto e lo chiude alla
///   fine. Un crash del sidecar diventa un errore del canale, mai del player.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:storage_core/storage_core.dart';

import 'drm.dart';

/// Chi sa risolvere un link `plugin://` (il sidecar, o un finto nei test).
abstract interface class PluginResolver {
  /// `true` se [url] è un link che questo resolver conosce.
  bool handles(String url);

  /// Stream riproducibile; solleva [WltvException] se non si può.
  Future<ResolvedStream> resolve(String url);
}

/// Chi sa dire quali liste offre WorldLiveTV e comporne una (il sidecar, o
/// un finto nei test). Elenco e indirizzi li dà il componente di WorldLiveTV:
/// in Palinsestra non c'è né una lista né il suo indirizzo.
abstract interface class WltvCatalog {
  /// `null` = pronto, altrimenti che cosa manca (testo per l'utente).
  Future<String?> check();

  /// Le liste disponibili oggi, con i loro gruppi di canali.
  Future<List<WltvList>> lists();

  /// Indirizzo della lista con le scelte fatte: `{id lista: {id gruppi}}`;
  /// nessun gruppo = tutta la lista.
  Future<String> listUrl(Map<String, Set<String>> picks);
}

/// Una lista offerta da WorldLiveTV.
class WltvList {
  const WltvList(this.id, this.name, this.groups);

  factory WltvList.fromJson(Map<String, Object?> json) =>
      WltvList('${json['id'] ?? ''}', '${json['name'] ?? json['id'] ?? ''}', [
        for (final g in json['groups'] as List? ?? const [])
          if (g is Map && g['id'] != null)
            (id: '${g['id']}', name: '${g['name'] ?? g['id']}'),
      ]);

  final String id;
  final String name;
  final List<({String id, String name})> groups;
}

/// Stream restituito dal sidecar.
class ResolvedStream {
  const ResolvedStream({
    required this.url,
    this.headers = const {},
    this.manifest,
    this.drm,
    this.title = '',
  });

  factory ResolvedStream.fromJson(Map<String, Object?> json) {
    final headers = json['headers'];
    final manifest = json['manifest'] as String?;
    return ResolvedStream(
      url: json['url'] as String? ?? '',
      headers: headers is Map
          ? {
              for (final MapEntry(:key, :value) in headers.entries)
                '$key': '$value',
            }
          : const {},
      manifest: manifest,
      drm: DrmInfo.fromJson(json['drm'], manifest: manifest),
      title: json['title'] as String? ?? '',
    );
  }

  final String url;

  /// Header da mandare con lo stream (User-Agent, Referer, ...).
  final Map<String, String> headers;

  /// `hls`, `dash` oppure `null` (file o stream progressivo).
  final String? manifest;

  /// Protezione dichiarata, con le istruzioni per la licenza: `null` se lo
  /// stream è in chiaro. La gestisce il modulo DRM del sistema.
  final DrmInfo? drm;
  final String title;
}

/// Errore di risoluzione con un codice stabile (vedi il README del sidecar)
/// e un messaggio già adatto all'utente.
class WltvException implements Exception {
  const WltvException(this.code, this.message);

  /// Dalla risposta JSON di errore del sidecar.
  factory WltvException.fromJson(Map<String, Object?> json) {
    final code = json['error'] as String? ?? 'internal';
    final detail = json['message'] as String? ?? '';
    return WltvException(code, describe(code, detail));
  }

  /// Codici del sidecar, più quelli del lato Dart: `unavailable` (sidecar
  /// non avviabile o caduto).
  final String code;
  final String message;

  /// `true` se riprovare più tardi può servire (rete, sito lento, sidecar
  /// in avvio); `false` se l'errore è del link o di una scelta dell'utente.
  bool get transient => const {
    'timeout',
    'busy',
    'crash',
    'broadcaster_error',
    // Una VPN del Paese giusto può farlo aprire.
    'wrong_country',
    'not_installed',
    'update_failed',
    'unavailable',
    'internal',
  }.contains(code);

  static const _noRequests =
      'Per i canali WorldLiveTV manca un pezzo di Python ("requests"): '
      'rilancia il comando d\'installazione di Palinsestra';

  /// Testo per l'utente a partire dal codice (e dal dettaglio tecnico).
  static String describe(String code, String detail) {
    // L'addon WorldLiveTV ha bisogno del modulo Python `requests`.
    if (detail.contains("No module named 'requests'")) {
      return _noRequests;
    }
    return switch (code) {
      'invalid_url' => 'Link WorldLiveTV non riconosciuto',
      'other_addon' =>
        'Questo canale in Kodi si apre con un altro componente: Palinsestra '
            'non può aprirlo',
      'not_allowed' => 'Hai escluso questa emittente dai canali WorldLiveTV',
      'not_found' =>
        'Il canale WorldLiveTV non è disponibile in questo momento',
      'wrong_country' =>
        'Questo canale trasmette solo verso il suo Paese, e da qui risulti '
            'altrove (succede anche con una VPN accesa)',
      'timeout' => 'Il sito del canale non ha risposto in tempo',
      'not_installed' =>
        'Sto ancora scaricando il componente WorldLiveTV: ci vuole un minuto, '
            'solo la prima volta',
      'update_failed' =>
        'Il componente WorldLiveTV non si è scaricato: controlla la '
            'connessione a Internet',
      'busy' => 'Troppi canali WorldLiveTV aperti insieme',
      'broadcaster_error' || 'crash' =>
        'Il sito del canale ha dato una risposta che il componente '
            'WorldLiveTV non capisce',
      'unavailable' =>
        detail.isEmpty ? 'Il componente WorldLiveTV non risponde' : detail,
      _ => 'Il componente WorldLiveTV ha avuto un problema',
    };
  }

  @override
  String toString() => 'WltvException($code): $message';
}

/// Riconosce i link dell'addon WorldLiveTV.
bool isWltvUrl(String url) =>
    url.trim().toLowerCase().startsWith('plugin://plugin.video.wltvhelper');

/// Client dell'API HTTP del sidecar.
class WltvClient implements PluginResolver, WltvCatalog {
  WltvClient(
    this.base,
    this.token, {
    HttpClient? client,
    this.timeout = const Duration(seconds: 40),
  }) : _client = client ?? HttpClient();

  /// Indirizzo del sidecar, es. `http://127.0.0.1:41234`.
  final Uri base;
  final String token;

  /// Attesa massima di una risposta (il sidecar ha il suo timeout, più
  /// corto: questo copre solo un sidecar bloccato).
  final Duration timeout;
  final HttpClient _client;

  @override
  bool handles(String url) => isWltvUrl(url);

  /// [proxy] vale solo per questa richiesta: `''` = nessuno, `null` = quello
  /// con cui è partito il sidecar.
  @override
  Future<ResolvedStream> resolve(String url, {String? proxy}) async {
    final uri = base.replace(
      path: '/v1/resolve',
      queryParameters: {'url': url, 'proxy': ?proxy},
    );
    final (status, body) = await _get(uri);
    if (status == 200) {
      final stream = ResolvedStream.fromJson(body);
      if (stream.url.isEmpty) {
        throw const WltvException(
          'internal',
          'Il componente WorldLiveTV ha risposto male',
        );
      }
      return stream;
    }
    if (status == 401) {
      throw const WltvException(
        'unavailable',
        'Il componente WorldLiveTV rifiuta il collegamento',
      );
    }
    throw WltvException.fromJson(body);
  }

  @override
  Future<String?> check() => problem();

  /// Liste e gruppi che WorldLiveTV offre oggi.
  @override
  Future<List<WltvList>> lists() async {
    final (status, body) = await _get(base.replace(path: '/v1/lists'));
    if (status != 200) throw WltvException.fromJson(body);
    return [
      for (final item in body['lists'] as List? ?? const [])
        if (item is Map<String, Object?>) WltvList.fromJson(item),
    ];
  }

  /// Indirizzo della lista composta con [picks] (vedi [WltvCatalog.listUrl]).
  @override
  Future<String> listUrl(Map<String, Set<String>> picks) async {
    final uri = base.replace(
      path: '/v1/lists/url',
      queryParameters: {
        'pick': [
          for (final MapEntry(:key, :value) in picks.entries)
            value.isEmpty ? key : '$key:${value.join(',')}',
        ],
      },
    );
    final (status, body) = await _get(uri);
    final url = body['url'];
    if (status != 200 || url is! String || url.isEmpty) {
      throw WltvException.fromJson(body);
    }
    return url;
  }

  /// Stato del sidecar: `null` se è tutto a posto, altrimenti che cosa manca.
  Future<String?> problem() async {
    final (status, body) = await _get(base.replace(path: '/health'));
    if (status != 200) return 'Il componente WorldLiveTV non risponde';
    if (body['requests'] == false) {
      return WltvException._noRequests;
    }
    if (body['python_ok'] == false) {
      return 'Il Python di questo computer è troppo vecchio per i canali '
          'WorldLiveTV: rilancia il comando d\'installazione di Palinsestra';
    }
    if (body['addon'] == null) {
      final why = body['update_error'];
      return why == null
          ? 'Sto ancora scaricando il componente WorldLiveTV: riprova tra poco'
          : 'Il componente WorldLiveTV non si scarica ($why)';
    }
    return null;
  }

  /// `false` se al suo Python manca qualcosa che serve all'addon.
  Future<bool> usable() async {
    try {
      final (_, body) = await _get(base.replace(path: '/health'));
      return body['requests'] != false && body['python_ok'] != false;
    } on WltvException {
      return false;
    }
  }

  /// `true` se il sidecar risponde.
  Future<bool> ping() async {
    try {
      final (status, _) = await _get(base.replace(path: '/health'));
      return status == 200;
    } on WltvException {
      return false;
    }
  }

  Future<(int, Map<String, Object?>)> _get(Uri uri) async {
    try {
      final req = await _client.getUrl(uri).timeout(timeout);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final resp = await req.close().timeout(timeout);
      final text = await utf8.decodeStream(resp).timeout(timeout);
      final decoded = text.isEmpty ? null : jsonDecode(text);
      return (
        resp.statusCode,
        decoded is Map<String, Object?> ? decoded : <String, Object?>{},
      );
    } on TimeoutException {
      throw const WltvException(
        'timeout',
        'Il componente WorldLiveTV non ha risposto',
      );
    } on IOException {
      throw _unreachable;
    } on OSError {
      // Su Windows un collegamento rifiutato può arrivare così.
      throw _unreachable;
    } on FormatException {
      throw const WltvException(
        'internal',
        'Il componente WorldLiveTV ha risposto male',
      );
    }
  }

  static const _unreachable = WltvException(
    'unavailable',
    'Il componente WorldLiveTV non risponde',
  );

  void close() => _client.close(force: true);
}

/// Dove trovare Python e il sidecar.
class WltvSidecarConfig {
  const WltvSidecarConfig({
    required this.sidecarDir,
    this.python = const [],
    this.environment = const {},
    this.startTimeout = const Duration(seconds: 20),
  });

  /// Cartella `sidecar/wltv_resolver` (contiene il pacchetto `wltv_resolver`).
  final String sidecarDir;

  /// Interprete da usare (`['python3']`, `['py', '-3']`, ...). Vuoto =
  /// prova [defaultPythons].
  final List<String> python;

  /// Variabili aggiunte all'ambiente del sidecar (es. `PALINSESTRA_DATA_DIR`).
  final Map<String, String> environment;
  final Duration startTimeout;

  /// Ambiente Python preparato dagli script d'installazione accanto al
  /// sidecar (`python/`), con quel che serve all'addon.
  static List<String> _bundledPython(String dir) {
    final root = '${File(dir).parent.path}/python';
    for (final rel in const ['Scripts/python.exe', 'bin/python3']) {
      final f = File('$root/$rel');
      if (f.existsSync()) return [f.path];
    }
    return const [];
  }

  /// Interpreti provati in ordine.
  static List<List<String>> defaultPythons([String? os]) =>
      (os ?? Platform.operatingSystem) == 'windows'
      ? [
          ['py', '-3'],
          ['python'],
          ['python3'],
        ]
      : [
          // Un'app aperta dal Finder non vede il PATH di Homebrew.
          if ((os ?? Platform.operatingSystem) == 'macos') ...[
            ['/opt/homebrew/bin/python3'],
            ['/usr/local/bin/python3'],
          ],
          ['python3'],
          ['python'],
        ];

  /// Configurazione dalle variabili d'ambiente (`PALINSESTRA_WLTV_PYTHON`,
  /// `PALINSESTRA_WLTV_SIDECAR_DIR`) o cercando la cartella del sidecar
  /// accanto all'eseguibile e nelle cartelle superiori (sviluppo).
  /// `null` se il sidecar non si trova.
  static WltvSidecarConfig? discover({
    Map<String, String>? env,
    String? executable,
    Map<String, String> environment = const {},
  }) {
    env ??= Platform.environment;
    final python = (env['PALINSESTRA_WLTV_PYTHON'] ?? '')
        .split(' ')
        .where((p) => p.isNotEmpty)
        .toList();
    final explicit = env['PALINSESTRA_WLTV_SIDECAR_DIR'];
    String? dir;
    if (explicit != null && explicit.isNotEmpty) {
      dir = explicit;
    } else {
      var current = File(executable ?? Platform.resolvedExecutable).parent;
      for (var i = 0; i < 8 && dir == null; i++) {
        for (final rel in const [
          'sidecar/wltv_resolver',
          'wltv_resolver',
          'Resources/sidecar/wltv_resolver', // dentro l'app su macOS
        ]) {
          final candidate = Directory('${current.path}/$rel');
          if (File('${candidate.path}/wltv_resolver/__main__.py')
              .existsSync()) {
            dir = candidate.path;
            break;
          }
        }
        if (current.parent.path == current.path) break;
        current = current.parent;
      }
    }
    if (dir == null) return null;
    return WltvSidecarConfig(
      sidecarDir: dir,
      python: python.isEmpty ? _bundledPython(dir) : python,
      environment: environment,
    );
  }
}

/// Avvia un processo: comando e variabili d'ambiente aggiuntive.
typedef SidecarSpawn = Future<Process> Function(
  List<String> command,
  Map<String, String> env,
);

/// Avvia e controlla il sidecar; risolve i link passando da [WltvClient].
class WltvSidecar implements PluginResolver, WltvCatalog {
  WltvSidecar(this.config, {SidecarSpawn? spawn})
    : _spawn = spawn ?? _defaultSpawn(config);

  final WltvSidecarConfig config;
  final SidecarSpawn _spawn;

  Process? _process;
  WltvClient? _client;
  Future<WltvClient>? _starting;
  String? _lastError;

  /// Ultimo errore di avvio (per la diagnosi), senza dati sensibili.
  String? get lastError => _lastError;

  bool get running => _client != null;

  @override
  bool handles(String url) => isWltvUrl(url);

  @override
  Future<ResolvedStream> resolve(String url) async {
    final client = await _ensureStarted();
    try {
      return await client.resolve(url, proxy: _ownProxy());
    } on WltvException catch (e) {
      if (e.code != 'unavailable') rethrow;
      // Il sidecar è caduto: un solo riavvio, poi si rinuncia.
      await _reset();
      return (await _ensureStarted()).resolve(url, proxy: _ownProxy());
    }
  }

  @override
  Future<List<WltvList>> lists() async => (await _ensureStarted()).lists();

  @override
  Future<String> listUrl(Map<String, Set<String>> picks) async =>
      (await _ensureStarted()).listUrl(picks);

  /// Avvia il sidecar e dice che cosa manca (`null` = pronto). Al primo avvio
  /// aspetta un po' che l'addon si scarichi.
  @override
  Future<String?> check({
    Duration wait = const Duration(seconds: 20),
    Duration every = const Duration(seconds: 1),
  }) async {
    try {
      final client = await _ensureStarted();
      final watch = Stopwatch()..start();
      while (true) {
        final problem = await client.problem();
        if (problem == null || watch.elapsed >= wait) return problem;
        await Future<void>.delayed(every);
      }
    } on WltvException catch (e) {
      return e.message;
    }
  }

  /// Il proxy del sidecar stesso, che scarica il componente WorldLiveTV:
  /// quello di chi non ha una regola sua.
  static String? _proxy() => switch (NetworkOptions.tunnelFor(const [])) {
    final t? => t.proxy,
    _ => NetworkOptions.current.proxy,
  };

  /// Il proxy del canale chiesto adesso, se non è quello del sidecar.
  String? _ownProxy() {
    final own = switch (NetworkOptions.tunnel) {
      final t? => t.proxy ?? (throw _vpnDown),
      _ => NetworkOptions.current.proxy,
    };
    return own == _startedWith ? null : own ?? '';
  }

  static final _vpnDown = WltvException(
    'unavailable',
    const VpnDownException().message,
  );

  Future<WltvClient> _ensureStarted() async {
    for (final t in [
      NetworkOptions.tunnel,
      NetworkOptions.tunnelFor(const []),
    ]) {
      if (t != null && t.proxy == null) throw _vpnDown;
    }
    // Il proxy lo legge solo all'avvio: se è cambiato si riparte.
    if (_client != null && _startedWith != _proxy()) await _reset();
    if (_client case final c?) return c;
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  String? _startedWith;

  Future<WltvClient> _start() async {
    final token = _token();
    _startedWith = _proxy();
    final candidates = config.python.isNotEmpty
        ? [config.python]
        : WltvSidecarConfig.defaultPythons();
    Object? failure;
    (Process, WltvClient)? spare;
    for (final python in candidates) {
      final Process process;
      try {
        process = await _spawn(
          [
            ...python,
            '-m',
            'wltv_resolver',
            'serve',
            '--host',
            '127.0.0.1',
            '--port',
            '0',
            // Il token passa dall'ambiente: niente token nella riga di comando.
          ],
          {'PALINSESTRA_WLTV_TOKEN': token},
        );
      } on ProcessException catch (e) {
        failure = e;
        continue; // interprete non installato: si prova il successivo
      }
      try {
        final client = await _waitReady(process, token);
        final usable = await client.usable();
        if (!usable && spare == null) {
          // Parte, ma gli manca qualcosa: un altro Python può averlo.
          spare = (process, client);
          continue;
        }
        final (oldProcess, oldClient) = usable
            ? spare ?? (null, null)
            : (process, client);
        oldClient?.close();
        oldProcess?.kill();
        if (usable) return _adopt(process, client);
      } on WltvException catch (e) {
        process.kill();
        failure = e;
      }
    }
    // Nessuno è completo: con il primo almeno si sa dire che cosa manca.
    if (spare case (final p, final c)?) return _adopt(p, c);
    _lastError = switch (failure) {
      WltvException(:final message) => message,
      _ => 'Python 3 non trovato: serve per i canali WorldLiveTV',
    };
    throw WltvException('unavailable', _lastError!);
  }

  WltvClient _adopt(Process process, WltvClient client) {
    _process = process;
    _client = client;
    _lastError = null;
    unawaited(
      process.exitCode.then((_) {
        if (identical(_process, process)) {
          _process = null;
          _client?.close();
          _client = null;
        }
      }),
    );
    return client;
  }

  Future<WltvClient> _waitReady(Process process, String token) async {
    final ready = Completer<WltvClient>();
    final errors = <String>[];
    final stderrDone = process.stderr
        .transform(_text)
        .transform(const LineSplitter())
        .forEach((line) {
          if (errors.length > 20) errors.removeAt(0);
          errors.add(line);
        });
    process.stdout.transform(_text).transform(const LineSplitter()).listen((
      line,
    ) {
      if (ready.isCompleted) return;
      try {
        final json = jsonDecode(line);
        if (json is Map && json['event'] == 'ready') {
          final port = json['port'] as int;
          ready.complete(
            WltvClient(Uri.parse('http://127.0.0.1:$port'), token),
          );
        }
      } on FormatException {
        // righe che non sono JSON: si ignorano
      }
    });
    unawaited(
      process.exitCode.then((code) async {
        // Si aspetta stderr fino in fondo: contiene il motivo della chiusura.
        await stderrDone.timeout(const Duration(seconds: 2), onTimeout: () {});
        if (ready.isCompleted) return;
        final hint = errors.any((l) => l.contains('No module named'))
            ? 'Il componente WorldLiveTV non è completo: rilancia il comando '
                  'd\'installazione di Palinsestra'
            : 'Il componente WorldLiveTV si è chiuso all\'avvio (codice $code)';
        ready.completeError(WltvException('unavailable', hint));
      }),
    );
    try {
      return await ready.future.timeout(config.startTimeout);
    } on TimeoutException {
      throw const WltvException(
        'unavailable',
        'Il componente WorldLiveTV non è partito in tempo',
      );
    }
  }

  Future<void> _reset() async {
    _client?.close();
    _client = null;
    _process?.kill();
    _process = null;
  }

  /// Chiude il sidecar (all'uscita dall'app).
  Future<void> dispose() => _reset();

  /// Windows può scrivere messaggi in un'altra codifica: non devono fermare
  /// la diagnosi.
  static const _text = Utf8Decoder(allowMalformed: true);

  static String _token() {
    final rnd = Random.secure();
    return base64Url.encode(List.generate(24, (_) => rnd.nextInt(256)));
  }

  static SidecarSpawn _defaultSpawn(WltvSidecarConfig config) =>
      (command, env) => Process.start(
        command.first,
        command.sublist(1),
        workingDirectory: config.sidecarDir,
        environment: {
          ...config.environment,
          ...env,
          'PYTHONPATH': config.sidecarDir,
          'PYTHONIOENCODING': 'utf-8',
          if (_proxy() case final p?)
            // Minuscole e maiuscole: vincono sempre queste.
            for (final name in const ['http_proxy', 'https_proxy']) ...{
              name: 'http://$p',
              name.toUpperCase(): 'http://$p',
              'no_proxy': 'localhost,127.0.0.1',
              'NO_PROXY': 'localhost,127.0.0.1',
            },
        },
      );
}
