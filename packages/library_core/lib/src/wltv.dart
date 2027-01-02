// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Link with the WorldLiveTV sidecar (`sidecar/wltv_resolver`):
/// turns the `plugin://plugin.video.wltvhelper/...` links into playable
/// streams.
///
/// - [WltvClient] talks to a sidecar already listening (HTTP API with token).
/// - [WltvSidecar] starts the sidecar as a child process **only when it is
///   needed**, reads the `ready` line, restarts it if it went down and closes
///   it
///   at the end. A crash of the sidecar becomes an error of the channel, never
///   of
///   the player.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'drm.dart';
import 'protection.dart';

/// Whoever can resolve a `plugin://` link (the sidecar, or a fake in tests).
abstract interface class PluginResolver {
  /// `true` if [url] is a link this resolver knows.
  bool handles(String url);

  /// Playable stream; throws [WltvException] if it cannot.
  Future<ResolvedStream> resolve(String url);
}

/// Whoever can say which lists WorldLiveTV offers and put one together (the
/// sidecar, or a fake in tests). The list and the addresses come from the
/// WorldLiveTV add-on:
/// in Palinsestra there is neither a list nor its address.
abstract interface class WltvCatalog {
  /// `null` = ready, otherwise what is missing (text for the user).
  Future<String?> check();

  /// The lists available today, with their channel groups.
  Future<List<WltvList>> lists();

  /// Address of the list with the choices made: `{list id: {group ids}}`; no
  /// group = the whole list.
  Future<String> listUrl(Map<String, Set<String>> picks);
}

/// Whoever can say which version of the WorldLiveTV add-on is in use, update it
/// and go back to the previous one (the sidecar, or a fake in tests).
abstract interface class WltvAddon {
  Future<WltvAddonStatus> addonStatus();

  /// Installs the latest version right away, even the one set aside by
  /// [rollbackAddon].
  Future<WltvAddonStatus> updateAddon();

  /// Goes back to the previous version. The present one is set aside: the
  /// automatic check skips it until something newer comes out.
  Future<WltvAddonStatus> rollbackAddon();
}

/// Version and updates of the WorldLiveTV add-on (`GET /v1/addon`).
class WltvAddonStatus {
  const WltvAddonStatus({
    this.installed,
    this.installedAt,
    this.previous,
    this.skipped,
    this.checkedAt,
    this.error,
    this.updating = false,
  });

  factory WltvAddonStatus.fromJson(Map<String, Object?> json) {
    final installed = json['installed'];
    return WltvAddonStatus(
      installed: _release(installed),
      installedAt: installed is Map ? _time(installed['installed_at']) : null,
      previous: _release(json['previous']),
      skipped: _release(json['skipped']),
      checkedAt: _time(json['checked_at']),
      error: json['error'] as String?,
      updating: json['updating'] == true,
    );
  }

  /// For the server's pages.
  Map<String, Object?> toJson() => {
    'installed': installed,
    'installedAt': installedAt?.toUtc().toIso8601String(),
    'previous': previous,
    'skipped': skipped,
    'checkedAt': checkedAt?.toUtc().toIso8601String(),
    'error': error,
    'updating': updating,
  };

  /// `1.2.14, hotfix 121419`.
  static String? _release(Object? json) => switch (json) {
    {'version': final String version, 'hotfix': final int hotfix} =>
      hotfix == 0 ? version : '$version, hotfix $hotfix',
    _ => null,
  };

  static DateTime? _time(Object? seconds) => seconds is num
      ? DateTime.fromMillisecondsSinceEpoch((seconds * 1000).round())
      : null;

  final String? installed;
  final DateTime? installedAt;

  /// The one [WltvAddon.rollbackAddon] goes back to.
  final String? previous;

  /// The one gone back from.
  final String? skipped;
  final DateTime? checkedAt;

  /// Why the last check failed (technical text), `null` if it succeeded.
  final String? error;
  final bool updating;
}

/// A list offered by WorldLiveTV.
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

/// Stream returned by the sidecar.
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

  /// Headers to send with the stream (User-Agent, Referer, ...).
  final Map<String, String> headers;

  /// `hls`, `dash` or `null` (file or progressive stream).
  final String? manifest;

  /// Declared protection, with the licence instructions: `null` if the stream
  /// is clear. The system's DRM module handles it.
  final DrmInfo? drm;
  final String title;
}

/// Resolution error with a stable code (see the sidecar's README) and a message
/// already suitable for the user.
class WltvException implements Exception {
  const WltvException(this.code, this.message);

  /// From the sidecar's JSON error response.
  factory WltvException.fromJson(Map<String, Object?> json) {
    final code = json['error'] as String? ?? 'internal';
    final detail = json['message'] as String? ?? '';
    return WltvException(code, describe(code, detail));
  }

  /// Codes of the sidecar, plus those of the Dart side: `unavailable` (sidecar
  /// cannot be started or went down).
  final String code;
  final String message;

  /// `true` if retrying later may help (network, slow site, sidecar starting);
  /// `false` if the error is about the link or a choice of the user.
  bool get transient => const {
    'timeout',
    'busy',
    'crash',
    'broadcaster_error',
    // A VPN of the right country can make it open.
    'wrong_country',
    'not_installed',
    'update_failed',
    'unavailable',
    'internal',
  }.contains(code);

  static String get _noRequests => tr(
    'For the WorldLiveTV channels a piece of Python (“requests”) is '
        'missing: run Palinsestra\'s installation command again',
    'Per i canali WorldLiveTV manca un pezzo di Python ("requests"): '
        'rilancia il comando d\'installazione di Palinsestra',
  );

  /// Text for the user starting from the code (and from the technical detail).
  static String describe(String code, String detail) {
    // The WorldLiveTV add-on needs the Python module `requests`.
    if (detail.contains("No module named 'requests'")) {
      return _noRequests;
    }
    return switch (code) {
      'invalid_url' => tr(
        'WorldLiveTV link not recognised',
        'Link WorldLiveTV non riconosciuto',
      ),
      'other_addon' => tr(
        'In Kodi this channel opens with another add-on: Palinsestra cannot '
            'open it',
        'Questo canale in Kodi si apre con un altro componente: Palinsestra '
            'non può aprirlo',
      ),
      'not_allowed' => tr(
        'You left this station out of the WorldLiveTV channels',
        'Hai escluso questa emittente dai canali WorldLiveTV',
      ),
      'not_found' => tr(
        'The WorldLiveTV channel is not available right now',
        'Il canale WorldLiveTV non è disponibile in questo momento',
      ),
      'wrong_country' => tr(
        'This channel broadcasts only to its own country, and you appear '
            'to be elsewhere (it also happens with a VPN on)',
        'Questo canale trasmette solo verso il suo Paese, e da qui risulti '
            'altrove (succede anche con una VPN accesa)',
      ),
      'timeout' => tr(
        'The channel\'s website did not answer in time',
        'Il sito del canale non ha risposto in tempo',
      ),
      'not_installed' => tr(
        'Still downloading the WorldLiveTV component: it takes a minute, '
            'only the first time',
        'Sto ancora scaricando il componente WorldLiveTV: ci vuole un minuto, '
            'solo la prima volta',
      ),
      'update_failed' => tr(
        'The WorldLiveTV component was not downloaded: check the Internet '
            'connection',
        'Il componente WorldLiveTV non si è scaricato: controlla la '
            'connessione a Internet',
      ),
      'busy' => tr(
        'Too many WorldLiveTV channels open together',
        'Troppi canali WorldLiveTV aperti insieme',
      ),
      'broadcaster_error' || 'crash' => tr(
        'The channel\'s website gave an answer the WorldLiveTV component '
            'does not understand',
        'Il sito del canale ha dato una risposta che il componente '
            'WorldLiveTV non capisce',
      ),
      'unavailable' =>
        detail.isEmpty
            ? tr(
                'The WorldLiveTV component does not answer',
                'Il componente WorldLiveTV non risponde',
              )
            : detail,
      _ => tr(
        'The WorldLiveTV component had a problem',
        'Il componente WorldLiveTV ha avuto un problema',
      ),
    };
  }

  @override
  String toString() => 'WltvException($code): $message';
}

/// Recognises the links of the WorldLiveTV add-on.
bool isWltvUrl(String url) =>
    url.trim().toLowerCase().startsWith('plugin://plugin.video.wltvhelper');

/// The TV guides for a WorldLiveTV playlist, which declares none (same ones in
/// `tv/webos/service/wltv.js`). Each has its other servers after the first.
///
/// The first is the one the add-on itself uses, made for its lists by
/// epg-guide.com, which offers it for free: it allows 5 downloads an hour. The
/// second, Rytec's for Italy, fills its gaps and is there if it stops.
const wltvGuides = [
  ['http://epg-guide.com/wltv.xz'],
  [
    'http://www.xmltvepg.nl/rytecIT_Basic.xz',
    'http://rytecepg.wanwizard.eu/rytecIT_Basic.xz',
    'http://epg.vuplus-community.net/rytecIT_Basic.xz',
  ],
];

/// Client of the sidecar's HTTP API.
class WltvClient implements PluginResolver, WltvCatalog, WltvAddon {
  WltvClient(
    this.base,
    this.token, {
    HttpClient? client,
    this.timeout = const Duration(seconds: 40),
  }) : _client = client ?? HttpClient();

  /// Address of the sidecar, e.g. `http://127.0.0.1:41234`.
  final Uri base;
  final String token;

  /// Maximum wait for a response (the sidecar has its own, shorter timeout:
  /// this only covers a stuck sidecar).
  final Duration timeout;
  final HttpClient _client;

  @override
  bool handles(String url) => isWltvUrl(url);

  /// [proxy] applies only to this request: `''` = none, `null` = the one the
  /// sidecar started with.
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
        throw WltvException(
          'internal',
          tr(
            'The WorldLiveTV component gave a bad answer',
            'Il componente WorldLiveTV ha risposto male',
          ),
        );
      }
      ProtectionMemory.current.learn(url, protected: stream.drm != null);
      unawaited(_learnBroadcasters());
      return stream;
    }
    if (status == 401) {
      throw WltvException(
        'unavailable',
        tr(
          'The WorldLiveTV component refuses the connection',
          'Il componente WorldLiveTV rifiuta il collegamento',
        ),
      );
    }
    throw WltvException.fromJson(body);
  }

  @override
  Future<String?> check() => problem();

  /// The component updates by itself: every now and then it is asked again.
  DateTime? _asked;

  /// Asks the component which broadcasters never use a licence, without opening
  /// any channel (see [ProtectionMemory]).
  Future<void> _learnBroadcasters() async {
    final now = DateTime.now();
    if (_asked case final last?
        when now.difference(last) < const Duration(hours: 12)) {
      return;
    }
    _asked = now;
    try {
      final (status, body) = await _get(base.replace(path: '/v1/unprotected'));
      if (status != 200) return;
      if (body['broadcasters'] case final List<Object?> names) {
        ProtectionMemory.current.learnBroadcasters({
          for (final n in names) '$n',
        });
      }
    } on WltvException {
      // An older component, or gone in the meantime: they stay to be found out.
    }
  }

  /// Lists and groups WorldLiveTV offers today.
  @override
  Future<List<WltvList>> lists() async {
    final (status, body) = await _get(base.replace(path: '/v1/lists'));
    if (status != 200) throw WltvException.fromJson(body);
    return [
      for (final item in body['lists'] as List? ?? const [])
        if (item is Map<String, Object?>) WltvList.fromJson(item),
    ];
  }

  /// Address of the list composed with [picks] (see [WltvCatalog.listUrl]).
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

  @override
  Future<WltvAddonStatus> addonStatus() => _addon('GET', '/v1/addon');

  @override
  Future<WltvAddonStatus> updateAddon() => _addon('POST', '/v1/update');

  @override
  Future<WltvAddonStatus> rollbackAddon() => _addon('POST', '/v1/rollback');

  Future<WltvAddonStatus> _addon(String method, String path) async {
    final post = method == 'POST';
    final (status, body) = await _send(
      method,
      base.replace(path: path),
      // It downloads the add-on, perhaps on a slow line.
      post ? timeout * 4 : timeout,
    );
    if (status == 404 || status == 200 && !body.containsKey('installed')) {
      throw WltvException(
        'unavailable',
        tr(
          'The WorldLiveTV component is older than Palinsestra and cannot do '
              'this: update Palinsestra where the component is',
          'Il componente WorldLiveTV è più vecchio di Palinsestra e non sa '
              'farlo: aggiorna Palinsestra dove sta il componente',
        ),
      );
    }
    if (status != 200) throw WltvException.fromJson(body);
    if (post) _asked = null;
    return WltvAddonStatus.fromJson(body);
  }

  /// State of the sidecar: `null` if everything is fine, otherwise what is
  /// missing.
  Future<String?> problem() async {
    final (status, body) = await _get(base.replace(path: '/health'));
    if (status != 200) {
      return tr(
        'The WorldLiveTV component does not answer',
        'Il componente WorldLiveTV non risponde',
      );
    }
    if (body['requests'] == false) {
      return WltvException._noRequests;
    }
    if (body['python_ok'] == false) {
      return tr(
        'The Python on this computer is too old for the WorldLiveTV channels: '
            'run Palinsestra\'s installation command again',
        'Il Python di questo computer è troppo vecchio per i canali '
            'WorldLiveTV: rilancia il comando d\'installazione di Palinsestra',
      );
    }
    if (body['addon'] == null) {
      final why = body['update_error'];
      return why == null
          ? tr(
              'Still downloading the WorldLiveTV component: try again shortly',
              'Sto ancora scaricando il componente WorldLiveTV: riprova tra poco',
            )
          : tr(
              'The WorldLiveTV component does not download ($why)',
              'Il componente WorldLiveTV non si scarica ($why)',
            );
    }
    unawaited(_learnBroadcasters());
    return null;
  }

  /// `false` if its Python lacks something the add-on needs.
  Future<bool> usable() async {
    try {
      final (_, body) = await _get(base.replace(path: '/health'));
      return body['requests'] != false && body['python_ok'] != false;
    } on WltvException {
      return false;
    }
  }

  /// `true` if the sidecar answers.
  Future<bool> ping() async {
    try {
      final (status, _) = await _get(base.replace(path: '/health'));
      return status == 200;
    } on WltvException {
      return false;
    }
  }

  Future<(int, Map<String, Object?>)> _get(Uri uri) =>
      _send('GET', uri, timeout);

  Future<(int, Map<String, Object?>)> _send(
    String method,
    Uri uri,
    Duration timeout,
  ) async {
    try {
      final req = await _client.openUrl(method, uri).timeout(timeout);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final resp = await req.close().timeout(timeout);
      final text = await utf8.decodeStream(resp).timeout(timeout);
      final decoded = text.isEmpty ? null : jsonDecode(text);
      return (
        resp.statusCode,
        decoded is Map<String, Object?> ? decoded : <String, Object?>{},
      );
    } on TimeoutException {
      throw WltvException(
        'timeout',
        tr(
          'The WorldLiveTV component did not answer',
          'Il componente WorldLiveTV non ha risposto',
        ),
      );
    } on IOException {
      throw _unreachable;
    } on OSError {
      // On Windows a refused connection can arrive like this.
      throw _unreachable;
    } on FormatException {
      throw WltvException(
        'internal',
        tr(
          'The WorldLiveTV component gave a bad answer',
          'Il componente WorldLiveTV ha risposto male',
        ),
      );
    }
  }

  static WltvException get _unreachable => WltvException(
    'unavailable',
    tr(
      'The WorldLiveTV component does not answer',
      'Il componente WorldLiveTV non risponde',
    ),
  );

  void close() => _client.close(force: true);
}

/// Where to find Python and the sidecar.
class WltvSidecarConfig {
  const WltvSidecarConfig({
    required this.sidecarDir,
    this.python = const [],
    this.environment = const {},
    this.startTimeout = const Duration(seconds: 20),
  });

  /// `sidecar/wltv_resolver` folder (it contains the `wltv_resolver` package).
  final String sidecarDir;

  /// Interpreter to use (`['python3']`, `['py', '-3']`, ...). Empty = try
  /// [defaultPythons].
  final List<String> python;

  /// Variables added to the sidecar's environment (e.g.
  /// `PALINSESTRA_DATA_DIR`).
  final Map<String, String> environment;
  final Duration startTimeout;

  /// Python next to the sidecar (`python/`), with what the add-on needs: that
  /// of the ready-made packages or the environment of the install scripts.
  static List<String> _bundledPython(String dir) {
    final root = '${File(dir).parent.path}/python';
    for (final rel in const [
      'python.exe',
      'Scripts/python.exe',
      'bin/python3',
    ]) {
      final f = File('$root/$rel');
      if (f.existsSync()) return [f.path];
    }
    return const [];
  }

  /// Interpreters tried in order.
  static List<List<String>> defaultPythons([String? os]) =>
      (os ?? Platform.operatingSystem) == 'windows'
      ? [
          ['py', '-3'],
          ['python'],
          ['python3'],
        ]
      : [
          // An app opened from the Finder does not see Homebrew's PATH.
          if ((os ?? Platform.operatingSystem) == 'macos') ...[
            ['/opt/homebrew/bin/python3'],
            ['/usr/local/bin/python3'],
          ],
          ['python3'],
          ['python'],
        ];

  /// Configuration from the environment variables (`PALINSESTRA_WLTV_PYTHON`,
  /// `PALINSESTRA_WLTV_SIDECAR_DIR`) or by looking for the sidecar folder next
  /// to the executable and in the folders above (development). `null` if the
  /// sidecar is not found.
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
          'Resources/sidecar/wltv_resolver', // inside the app on macOS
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

/// Starts a process: command and additional environment variables.
typedef SidecarSpawn = Future<Process> Function(
  List<String> command,
  Map<String, String> env,
);

/// Starts and supervises the sidecar; resolves links through [WltvClient].
class WltvSidecar implements PluginResolver, WltvCatalog, WltvAddon {
  WltvSidecar(this.config, {SidecarSpawn? spawn})
    : _spawn = spawn ?? _defaultSpawn(config);

  final WltvSidecarConfig config;
  final SidecarSpawn _spawn;

  Process? _process;
  WltvClient? _client;
  Future<WltvClient>? _starting;
  String? _lastError;

  /// Last start error (for diagnosis), without sensitive data.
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
      // The sidecar went down: a single restart, then it gives up.
      await _reset();
      return (await _ensureStarted()).resolve(url, proxy: _ownProxy());
    }
  }

  @override
  Future<List<WltvList>> lists() async => (await _ensureStarted()).lists();

  @override
  Future<String> listUrl(Map<String, Set<String>> picks) async =>
      (await _ensureStarted()).listUrl(picks);

  @override
  Future<WltvAddonStatus> addonStatus() async =>
      (await _ensureStarted()).addonStatus();

  @override
  Future<WltvAddonStatus> updateAddon() async =>
      (await _ensureStarted()).updateAddon();

  @override
  Future<WltvAddonStatus> rollbackAddon() async =>
      (await _ensureStarted()).rollbackAddon();

  /// Starts the sidecar and says what is missing (`null` = ready). On the first
  /// start it waits a little for the add-on to be downloaded.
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

  /// The proxy of the sidecar itself, which downloads the WorldLiveTV add-on:
  /// that of whoever has no rule of their own.
  static String? _proxy() => switch (NetworkOptions.tunnelFor(const [])) {
    final t? => t.proxy,
    _ => NetworkOptions.current.proxy,
  };

  /// The proxy of the channel asked for now, if it is not the sidecar's.
  String? _ownProxy() {
    final own = switch (NetworkOptions.tunnel) {
      final t? => t.proxy ?? (throw _vpnDown),
      _ => NetworkOptions.current.proxy,
    };
    return own == _startedWith ? null : own ?? '';
  }

  static WltvException get _vpnDown =>
      WltvException('unavailable', VpnDownException().message);

  Future<WltvClient> _ensureStarted() async {
    for (final t in [
      NetworkOptions.tunnel,
      NetworkOptions.tunnelFor(const []),
    ]) {
      if (t != null && t.proxy == null) throw _vpnDown;
    }
    // It reads the proxy only at start: if it changed, restart.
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
            // The token goes through the environment: no token on the command
            // line.
          ],
          {'PALINSESTRA_WLTV_TOKEN': token},
        );
      } on ProcessException catch (e) {
        failure = e;
        continue; // interpreter not installed: try the next one
      }
      try {
        final client = await _waitReady(process, token);
        final usable = await client.usable();
        if (!usable && spare == null) {
          // It starts, but lacks something: another Python may have it.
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
    // None is complete: with the first one at least we can say what is missing.
    if (spare case (final p, final c)?) return _adopt(p, c);
    _lastError = switch (failure) {
      WltvException(:final message) => message,
      _ => tr(
        'Python 3 not found: it is needed for the WorldLiveTV channels',
        'Python 3 non trovato: serve per i canali WorldLiveTV',
      ),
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
        // lines that are not JSON: ignored
      }
    });
    unawaited(
      process.exitCode.then((code) async {
        // Wait for stderr to the very end: it contains the reason for closing.
        await stderrDone.timeout(const Duration(seconds: 2), onTimeout: () {});
        if (ready.isCompleted) return;
        final hint = errors.any((l) => l.contains('No module named'))
            ? tr(
                'The WorldLiveTV component is incomplete: run Palinsestra\'s installation '
                    'command again',
                'Il componente WorldLiveTV non è completo: rilancia il comando '
                    'd\'installazione di Palinsestra',
              )
            : tr(
                'The WorldLiveTV component closed on start (code $code)',
                'Il componente WorldLiveTV si è chiuso all\'avvio (codice $code)',
              );
        ready.completeError(WltvException('unavailable', hint));
      }),
    );
    try {
      return await ready.future.timeout(config.startTimeout);
    } on TimeoutException {
      throw WltvException(
        'unavailable',
        tr(
          'The WorldLiveTV component did not start in time',
          'Il componente WorldLiveTV non è partito in tempo',
        ),
      );
    }
  }

  Future<void> _reset() async {
    _client?.close();
    _client = null;
    _process?.kill();
    _process = null;
  }

  /// Closes the sidecar (when leaving the app).
  Future<void> dispose() => _reset();

  /// Windows may write messages in another encoding: they must not stop the
  /// diagnosis.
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
            // Lower and upper case: these always win.
            for (final name in const ['http_proxy', 'https_proxy']) ...{
              name: 'http://$p',
              name.toUpperCase(): 'http://$p',
              'no_proxy': 'localhost,127.0.0.1',
              'NO_PROXY': 'localhost,127.0.0.1',
            },
        },
      );
}
