// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data' show BytesBuilder;

import 'package:backend_core/backend_core.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';
import 'package:storage_core/storage_core.dart';

import 'data_saver.dart';
import 'library_controller.dart';
import 'remote_vpn.dart';
import 'settings.dart';
import 'vpn.dart';

/// A phone or computer that can manage the playlists from outside. Only the
/// fingerprint of its key is kept.
@immutable
class RemoteDevice {
  const RemoteDevice({
    required this.name,
    required this.hash,
    this.app = false,
  });

  final String name;
  final String hash;

  /// It is a Palinsestra app: it can sync, a browser cannot.
  final bool app;

  static RemoteDevice? fromJson(Object? json) => switch (json) {
    {'name': final String name, 'hash': final String hash} &&
            final Map<String, Object?> data
        when hash.length == 64 =>
      RemoteDevice(name: name, hash: hash, app: data['app'] == true),
    _ => null,
  };

  Map<String, Object?> toJson() => {
    'name': name,
    'hash': hash,
    if (app) 'app': true,
  };
}

/// Playlist management from another device on the home network.
///
/// The page (`tv/remote/`) is the same as in the app for LG TVs, and so are the
/// rules: `tv/webos/service/remote.js`. The port is open only while the code is
/// shown or if at least one device is linked.
class RemoteLists extends ChangeNotifier {
  RemoteLists({
    required this.library,
    this.file,
    this.port = defaultPort,
    Lcn? lcn,
    VpnController? vpn,
    String Function()? user,
    this.settings,
  }) : _view = RemoteView(library, lcn ?? Lcn()) {
    library.history = _view.history = ListHistory(
      _view,
      save: _save,
      user: user,
      log: debugPrint,
    );
    if (vpn != null && vpn.available) {
      _vpn = RemoteVpn(vpn, library, _view);
      _view.ruleOf = _vpn!.ruleOf;
    }
    library.addListener(_follow);
  }

  static Future<RemoteLists> load(
    File file, {
    required LibraryController library,
    VpnController? vpn,
    String Function()? user,
    AppSettings? settings,
    void Function(String message)? log,
  }) async {
    final read = await readDataFile(
      file,
      (json) => switch (json) {
        {'devices': final List<Object?> all} => (
          devices: [for (final d in all) ?RemoteDevice.fromJson(d)],
          lists: json['lists'],
        ),
        _ => throw const FormatException(),
      },
      name: tr('Linked devices', 'Dispositivi collegati'),
      redo: tr(
        'Link them again, and choose the TV order (LCN) again for the '
            'playlists that had it',
        'Collegali di nuovo, e scegli di nuovo l\'ordine della TV (LCN) per '
            'le playlist che lo avevano',
      ),
      log: log ?? debugPrint,
    );
    final remote = RemoteLists(
      library: library,
      file: read.file,
      vpn: vpn,
      user: user,
      settings: settings,
    );
    if (read.data case final data?) {
      remote._devices = data.devices;
      remote._view.read(data.lists);
    }
    // Without waiting: the port may still be busy, and the page follows.
    unawaited(remote._update());
    return remote;
  }

  /// The same as in the app for LG TVs: whoever looks for Palinsestra on the
  /// network tries it.
  static const defaultPort = 8755;
  static const _maxDevices = 20;
  static const _maxWrong = 5;
  static const _maxBody = 200000;

  final LibraryController library;
  final File? file;

  /// Preferred port; if it is busy a free one is used.
  final int port;

  /// Whose data saving can be changed from outside.
  final AppSettings? settings;

  final RemoteView _view;
  RemoteVpn? _vpn;

  /// The playlists as seen by the devices that keep themselves equal.
  late final records = ListRecords(library, _view, _save);

  late final _lists = ListManager(
    library,
    _view,
    device: deviceName,
    save: _save,
    vpn: () => _vpn?.about(),
    saver: () => switch (settings) {
      final s? => {
        'max': s.qualityLimit,
        if (s.metered != null) 'mobile': s.saverOnMetered,
      },
      _ => null,
    },
    log: debugPrint,
    guideSources: library.guideSources,
  );

  /// How this device introduces itself to the others.
  static String get deviceName => switch (Platform.operatingSystem) {
    'macos' => 'Mac',
    'windows' => tr('Windows PC', 'PC Windows'),
    'linux' => tr('Linux PC', 'PC Linux'),
    'ios' => tr('iPhone or iPad', 'iPhone o iPad'),
    _ => 'Android',
  };

  @visibleForTesting
  RemoteView get view => _view;

  final _random = Random.secure();
  List<RemoteDevice> _devices = const [];
  String? _code;
  int _wrong = 0;
  HttpServer? _server;
  List<String> _urls = const [];
  String? _problem;
  Future<void> _updating = Future.value();
  bool _disposed = false;

  List<RemoteDevice> get devices => _devices;

  /// Code to type on the other device (`null`: none is expected).
  String? get code => _code;

  /// Addresses to open in the other device's browser.
  List<String> get urls => _urls;

  /// Why it cannot be used, if there is a problem.
  String? get problem => _problem;

  Future<void> startPairing() async {
    _code = '${_random.nextInt(1000000)}'.padLeft(6, '0');
    _wrong = 0;
    await _update();
  }

  Future<void> stopPairing() async {
    if (_code == null) return;
    _code = null;
    await _update();
  }

  /// Looks up the addresses again: the network may have changed since.
  Future<void> refresh() => _update();

  Future<void> unpairAll() => _setDevices(const []);

  Future<void> _setDevices(List<RemoteDevice> devices) async {
    _devices = devices;
    await _save();
    await _update();
  }

  /// One at a time: the history, the order of the playlists and the linked
  /// devices all save here, and two together would mix in the same file.
  Future<void> _save() => _saving = _saving.then((_) => _write());
  Future<void> _saving = Future.value();

  Future<void> _write() async {
    final f = file;
    if (f == null) return;
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'devices': [for (final d in _devices) d.toJson()],
          'lists': _view.toJson(),
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } on FileSystemException catch (e) {
      debugPrint(
        tr(
          'Linked devices not saved: $e',
          'Dispositivi collegati non salvati: $e',
        ),
      );
    }
  }

  void _follow() {
    if (_disposed) return;
    _lists.follow();
    _view.history?.changed();
  }

  /// Opens or closes the port as needed. One request at a time.
  Future<void> _update() => _updating = _updating.then((_) async {
    final wanted = !_disposed && (_code != null || _devices.isNotEmpty);
    _problem = null;
    try {
      if (wanted && _server == null) {
        _server = await _bind();
        _server!.listen(_handle, onError: (Object _) {});
      } else if (!wanted) {
        await _server?.close(force: true);
        _server = null;
      }
      _urls = wanted ? await homeUrls(_server!.port) : const [];
      if (wanted && _urls.isEmpty) {
        _problem = tr(
          'This device is not connected to the home network',
          'Questo dispositivo non è collegato alla rete di casa',
        );
      }
    } on IOException {
      _problem = tr(
        'The network does not allow the connection',
        'La rete non permette il collegamento',
      );
    }
    if (!_disposed) notifyListeners();
  });

  Future<HttpServer> _bind() async {
    // The port may become free a moment later: another one would force the
    // address to be typed again, so insist first.
    for (var i = 0; i < 10; i++) {
      try {
        return await HttpServer.bind(InternetAddress.anyIPv4, port);
      } on SocketException {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
    return HttpServer.bind(InternetAddress.anyIPv4, 0);
  }

  /// Only private networks, or this device's own: the page must never answer
  /// the Internet.
  static Future<bool> _atHome(InternetAddress address) async {
    if (isHomeAddress(address)) return true;
    final p = address.rawAddress;
    if (p.length != 4) return false;
    return (await _ownAddresses()).any((a) {
      final mine = a.rawAddress;
      return mine[0] == p[0] && mine[1] == p[1] && mine[2] == p[2];
    });
  }

  // -------------------------------------------------------------- requests

  /// The page with style and code inside: a single request, so a flaky network
  /// has fewer chances to stop it. The hashes tell the browser that only this
  /// code may run. As in tv/webos/service/remote.js.
  static final _page = remoteHtml
      .replaceFirst(
        '<link rel="stylesheet" href="remote.css">',
        '<style>$remoteCss</style>',
      )
      .replaceFirst(
        '<script src="remote.js"></script>',
        '<script>$remoteJs</script>',
      );
  static final _policy =
      "default-src 'none'; script-src ${_sum(remoteJs)}; "
      "style-src ${_sum(remoteCss)}; connect-src 'self'; "
      "form-action 'none'; base-uri 'none'; frame-ancestors 'none'";
  static String _sum(String text) =>
      "'sha256-${base64.encode(sha256.convert(utf8.encode(text)).bytes)}'";

  Future<void> _handle(HttpRequest req) => withLanguage(
    acceptedLanguage(req.headers.value(HttpHeaders.acceptLanguageHeader)),
    () => _answer(req),
  );

  Future<void> _answer(HttpRequest req) async {
    final res = req.response;
    try {
      if (!await _atHome(req.connectionInfo!.remoteAddress)) {
        (await res.detachSocket(writeHeaders: false)).destroy();
        return;
      }
      res.headers
        ..set('Content-Security-Policy', _policy)
        ..set('X-Content-Type-Options', 'nosniff')
        ..set('Referrer-Policy', 'no-referrer')
        ..set('Cache-Control', 'no-store');
      final path = req.uri.path;
      if (req.method == 'GET' && path == '/') {
        res.headers.set('Content-Type', 'text/html; charset=utf-8');
        res.write(_page);
        await res.close();
        return;
      }
      final Object? answer;
      if (req.method == 'GET' && path == '/hello') {
        // To be found by the app on the network: it only says what is here, and
        // with the beginning of the fingerprints whoever is already linked
        // recognises us.
        answer = {
          'app': 'palinsestra',
          'device': deviceName,
          'pairing': _code != null,
          'keys': [for (final d in _devices) d.hash.substring(0, 16)],
        };
      } else if (req.method == 'POST' && path == '/login') {
        answer = await _login(req);
      } else {
        final device = _deviceOf(req);
        if (device == null) {
          return await _reply(res, HttpStatus.unauthorized, {
            'message': tr(
              'Device not linked: the code shown by Palinsestra is needed',
              'Dispositivo non collegato: serve il codice mostrato da '
                  'Palinsestra',
            ),
          });
        }
        answer = await _route(req, path, device);
      }
      await _reply(
        res,
        answer == null ? HttpStatus.notFound : HttpStatus.ok,
        answer ?? {'message': tr('Not found', 'Non trovato')},
      );
    } on RemoteRefused catch (e) {
      await _reply(res, HttpStatus.badRequest, {'message': e.message});
    } on XtreamException catch (e) {
      await _reply(res, HttpStatus.badRequest, {'message': e.message});
    } on Object catch (e) {
      debugPrint(
        tr(
          'Remote management: ${e.runtimeType}',
          'Gestione a distanza: ${e.runtimeType}',
        ),
      );
      await _reply(res, HttpStatus.internalServerError, {
        'message': tr('Operation failed', 'Operazione non riuscita'),
      });
    }
  }

  static Future<void> _reply(HttpResponse res, int status, Object data) async {
    try {
      res
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(data));
      await res.close();
    } on Object {
      // The other device has gone.
    }
  }

  static Future<Map<String, Object?>> _body(
    HttpRequest req, [
    int max = _maxBody,
  ]) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in req) {
      bytes.add(chunk);
      if (bytes.length > max) {
        throw RemoteRefused(tr('Too much data', 'Troppi dati'));
      }
    }
    try {
      if (jsonDecode(utf8.decode(bytes.takeBytes()))
          case final Map<String, Object?> data) {
        return data;
      }
    } on FormatException {
      // Below.
    }
    throw RemoteRefused(tr('Invalid data', 'Dati non validi'));
  }

  static String _hash(String s) => '${sha256.convert(utf8.encode(s))}';

  /// Comparison that always takes the same time.
  static bool _same(String a, String b) {
    if (a.length != b.length) return false;
    var different = 0;
    for (var i = 0; i < a.length; i++) {
      different |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return different == 0;
  }

  RemoteDevice? _deviceOf(HttpRequest req) {
    final given = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final hash = _hash(
      given.replaceFirst(RegExp('^bearer ', caseSensitive: false), ''),
    );
    return _devices.where((d) => _same(d.hash, hash)).firstOrNull;
  }

  Future<Object> _login(HttpRequest req) async {
    final data = await _body(req);
    final code = _code;
    if (code == null) {
      throw RemoteRefused(
        tr(
          'Palinsestra is not showing any code: open Settings › Other devices',
          'Palinsestra non sta mostrando nessun codice: apri Impostazioni › '
              'Altri dispositivi',
        ),
      );
    }
    // Six digits are only enough if one cannot keep trying forever.
    if (_wrong >= _maxWrong) {
      throw RemoteRefused(
        tr(
          'Too many wrong codes: in Palinsestra cancel and ask for a new code',
          'Troppi codici sbagliati: su Palinsestra annulla e chiedi un codice '
              'nuovo',
        ),
      );
    }
    if (!_same(_hash('${data['code']}'), _hash(code))) {
      _wrong++;
      throw RemoteRefused(
        tr(
          'Wrong code: use the one shown on the screen',
          'Codice sbagliato: è quello mostrato sullo schermo',
        ),
      );
    }
    _code = null; // It is valid only once.
    final token = [
      for (var i = 0; i < 32; i++)
        _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    final all = [
      ..._devices,
      RemoteDevice(
        name: switch (_name(data['name'])) {
          '' => _nameOf(req.headers.value(HttpHeaders.userAgentHeader) ?? ''),
          final name => name,
        },
        hash: _hash(token),
        app: data['app'] == true,
      ),
    ];
    await _setDevices(all.sublist(max(0, all.length - _maxDevices)));
    return {'token': token};
  }

  static String _name(Object? v) {
    final name = v is String ? v.trim() : '';
    return name.length > 40 ? name.substring(0, 40) : name;
  }

  static String _nameOf(String agent) {
    for (final (part, name) in [
      ('iPhone', 'iPhone'),
      ('iPad', 'iPad'),
      ('Android', 'Android'),
      ('Windows', tr('Windows PC', 'PC Windows')),
      ('Macintosh', 'Mac'),
      ('Linux', tr('Linux PC', 'PC Linux')),
    ]) {
      if (agent.contains(part)) return name;
    }
    return 'Browser';
  }

  Future<Object?> _route(
    HttpRequest req,
    String path,
    RemoteDevice device,
  ) async {
    if (req.method == 'GET' && path == '/api/state') return _lists.state();
    if (req.method != 'POST') return null;
    if (const {
      '/api/groups',
      '/api/channels',
      '/api/settings',
      '/api/guideSources',
      '/api/guideCheck',
      '/api/history',
      '/api/compare',
    }.contains(path)) {
      return _lists.read(path, await _body(req));
    }
    if (path == '/api/export') {
      // With passwords only to linked apps: never to a browser, which talks
      // without encryption here.
      final data = await _body(req);
      return _lists.read(path, {
        ...data,
        'credentials': device.app && data['credentials'] == true,
        'full': device.app,
      });
    }
    // Sync also carries addresses and passwords: never to a browser.
    if (const {'/api/pull', '/api/put', '/api/order'}.contains(path) &&
        !device.app) {
      throw RemoteRefused(
        tr(
          'Only a linked Palinsestra app can synchronise',
          'Solo un\'app Palinsestra collegata può sincronizzare',
        ),
      );
    }
    if (path == '/api/pull') {
      final known = (await _body(req))['known'];
      final lists = await records.read();
      final stamp = '${sha1.convert(utf8.encode(jsonEncode(lists)))}';
      return known == stamp ? {'same': true} : {'stamp': stamp, 'lists': lists};
    }
    final leave = path == '/api/leave';
    final action = switch (path) {
      '/api/vpn' => _vpn?.change,
      '/api/saver' when settings != null => _saver,
      '/api/put' => _put,
      '/api/order' => _order,
      _ => _lists.action(path),
    };
    if (action == null && !leave) return null;
    final data = await _body(req, 4000000);
    if (action == null) {
      // The answer first: with no devices left the port closes.
      Timer(
        const Duration(milliseconds: 200),
        () => unawaited(
          _setDevices([
            for (final d in _devices)
              if (d != device) d,
          ]),
        ),
      );
      return const <String, Object?>{};
    }
    return Backend.as(device.name, () => _lists.run(action, data));
  }

  /// The same requests as the page, from this device: this way everything can
  /// be managed with just the remote control.
  Future<Map<String, Object?>> call(
    String path, [
    Map<String, Object?>? data,
  ]) async {
    try {
      if (data == null) return _lists.state();
      if (_lists.read('/api/$path', data) case final answer?) {
        return (await answer)! as Map<String, Object?>;
      }
      final action = switch (path) {
        'vpn' => _vpn?.change,
        'saver' when settings != null => _saver,
        _ => _lists.action('/api/$path'),
      };
      if (action == null) {
        throw DeviceException(
          tr('This cannot be done here', 'Qui non si può fare'),
        );
      }
      return await _lists.run(action, data);
    } on DeviceException {
      rethrow;
    } on RemoteRefused catch (e) {
      throw DeviceException(e.message);
    } on XtreamException catch (e) {
      throw DeviceException(e.message);
    } on Object catch (e) {
      debugPrint(
        tr(
          'Management from here: ${e.runtimeType}',
          'Gestione da qui: ${e.runtimeType}',
        ),
      );
      throw DeviceException(tr('Operation failed', 'Operazione non riuscita'));
    }
  }

  // ------------------------------------------------------------ playlists

  Future<void> _saver(Map<String, Object?> data) async {
    final max = data['max'];
    if (max != null && !DataSaver.choices.contains(max)) {
      throw RemoteRefused(tr('Invalid data', 'Dati non validi'));
    }
    settings!.qualityLimit = max as int?;
    if (data['mobile'] case final bool v) settings!.saverOnMetered = v;
    await settings!.flush();
  }

  Future<void> _put(Map<String, Object?> data) async {
    final list = data['list'];
    if (list is! Map<String, Object?>) {
      throw RemoteRefused(tr('Invalid data', 'Dati non validi'));
    }
    final id = list['id'];
    await (id is String && library.sources.any((s) => s.id == id)
        ? records.patch(id, list)
        : records.create(list, id: id is String ? id : null));
  }

  Future<void> _order(Map<String, Object?> data) => records.order([
    ...switch (data['ids']) {
      final List<Object?> ids => ids.whereType<String>(),
      _ => const <String>[],
    },
  ]);

  @override
  void dispose() {
    _disposed = true;
    _view.history?.close();
    library.removeListener(_follow);
    // At once, and after the opening that may be at work.
    unawaited(_server?.close(force: true));
    unawaited(_update());
    super.dispose();
  }
}

Future<List<InternetAddress>> _ownAddresses() async => [
  for (final card in await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  ))
    ...card.addresses,
];

/// Addresses of this device to open from another one on the same network, most
/// likely first: `172.16`-`172.31` usually belong to Docker.
Future<List<String>> homeUrls(int port) async {
  bool inner(InternetAddress a) =>
      a.rawAddress[0] == 172 && a.rawAddress[1] >= 16 && a.rawAddress[1] < 32;
  final own = await _ownAddresses();
  return [
    for (final last in [false, true])
      for (final a in own)
        if (inner(a) == last) 'http://${a.address}:$port',
  ];
}
