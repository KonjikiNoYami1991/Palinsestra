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

import 'library_controller.dart';
import 'remote_vpn.dart';
import 'vpn.dart';

/// Un telefono o un computer che può gestire le playlist da fuori. Della sua
/// chiave si tiene solo l'impronta.
@immutable
class RemoteDevice {
  const RemoteDevice({
    required this.name,
    required this.hash,
    this.app = false,
  });

  final String name;
  final String hash;

  /// È un'app Palinsestra: può sincronizzare, un browser no.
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

/// Gestione delle playlist da un altro dispositivo della rete di casa.
///
/// La pagina (`tv/remote/`) è la stessa dell'app per le TV LG, le regole
/// anche: `tv/webos/service/remote.js`. La porta è aperta solo mentre si
/// mostra il codice o se c'è almeno un dispositivo collegato.
class RemoteLists extends ChangeNotifier {
  RemoteLists({
    required this.library,
    this.file,
    this.port = defaultPort,
    Lcn? lcn,
    VpnController? vpn,
    String Function()? user,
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
  }) async {
    final remote = RemoteLists(
      library: library,
      file: file,
      vpn: vpn,
      user: user,
    );
    try {
      if (jsonDecode(await file.readAsString()) case {
        'devices': final List<Object?> all,
        'lists': final Object? lists,
      }) {
        remote._devices = [for (final d in all) ?RemoteDevice.fromJson(d)];
        remote._view.read(lists);
      }
    } on FileSystemException {
      // La prima volta non c'è.
    } on FormatException {
      // Rovinato: i dispositivi si ricollegano con un codice nuovo.
    }
    await remote._update();
    return remote;
  }

  /// La stessa dell'app per le TV LG: chi cerca Palinsestra in rete la prova.
  static const defaultPort = 8755;
  static const _maxDevices = 20;
  static const _maxWrong = 5;
  static const _maxBody = 200000;

  final LibraryController library;
  final File? file;

  /// Porta preferita; se è occupata se ne usa una libera.
  final int port;

  final RemoteView _view;
  RemoteVpn? _vpn;

  /// Le playlist come le vedono i dispositivi che si tengono uguali.
  late final records = ListRecords(library, _view, _save);

  late final _lists = ListManager(
    library,
    _view,
    device: deviceName,
    save: _save,
    vpn: () => _vpn?.about(),
    log: debugPrint,
  );

  /// Come questo dispositivo si presenta agli altri.
  static String get deviceName => switch (Platform.operatingSystem) {
    'macos' => 'Mac',
    'windows' => 'PC Windows',
    'linux' => 'PC Linux',
    'ios' => 'iPhone o iPad',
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

  /// Codice da scrivere sull'altro dispositivo (`null`: non se ne aspetta
  /// nessuno).
  String? get code => _code;

  /// Indirizzi da aprire nel browser dell'altro dispositivo.
  List<String> get urls => _urls;

  /// Perché non si può usare, se c'è un problema.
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

  Future<void> unpairAll() => _setDevices(const []);

  Future<void> _setDevices(List<RemoteDevice> devices) async {
    _devices = devices;
    await _save();
    await _update();
  }

  Future<void> _save() async {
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
      debugPrint('Dispositivi collegati non salvati: $e');
    }
  }

  void _follow() {
    if (_disposed) return;
    _lists.follow();
    _view.history?.changed();
  }

  /// Apre o chiude la porta secondo il bisogno. Una richiesta alla volta.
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
        _problem = 'Questo dispositivo non è collegato alla rete di casa';
      }
    } on IOException {
      _problem = 'La rete non permette il collegamento';
    }
    if (!_disposed) notifyListeners();
  });

  Future<HttpServer> _bind() async {
    // La porta può liberarsi un attimo dopo: un'altra costringerebbe a
    // riscrivere l'indirizzo, quindi prima si insiste.
    for (var i = 0; i < 10; i++) {
      try {
        return await HttpServer.bind(InternetAddress.anyIPv4, port);
      } on SocketException {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
    return HttpServer.bind(InternetAddress.anyIPv4, 0);
  }

  /// Solo reti private, o la stessa di questo dispositivo: la pagina non deve
  /// mai rispondere a Internet.
  static Future<bool> _atHome(InternetAddress address) async {
    if (isHomeAddress(address)) return true;
    final p = address.rawAddress;
    if (p.length != 4) return false;
    return (await _ownAddresses()).any((a) {
      final mine = a.rawAddress;
      return mine[0] == p[0] && mine[1] == p[1] && mine[2] == p[2];
    });
  }

  // ------------------------------------------------------------- richieste

  /// La pagina con stile e codice dentro: una sola richiesta, così una rete
  /// incerta ha meno occasioni di fermarla. Le impronte dicono al browser che
  /// si esegue solo questo codice. Come in tv/webos/service/remote.js.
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

  Future<void> _handle(HttpRequest req) async {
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
        // Per farsi trovare dall'app in rete: dice solo che cosa c'è qui, e
        // con l'inizio delle impronte chi è già collegato ci riconosce.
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
            'message':
                'Dispositivo non collegato: serve il codice mostrato da '
                'Palinsestra',
          });
        }
        answer = await _route(req, path, device);
      }
      await _reply(
        res,
        answer == null ? HttpStatus.notFound : HttpStatus.ok,
        answer ?? {'message': 'Non trovato'},
      );
    } on RemoteRefused catch (e) {
      await _reply(res, HttpStatus.badRequest, {'message': e.message});
    } on XtreamException catch (e) {
      await _reply(res, HttpStatus.badRequest, {'message': e.message});
    } on Object catch (e) {
      debugPrint('Gestione a distanza: ${e.runtimeType}');
      await _reply(res, HttpStatus.internalServerError, {
        'message': 'Operazione non riuscita',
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
      // L'altro dispositivo se n'è andato.
    }
  }

  static Future<Map<String, Object?>> _body(
    HttpRequest req, [
    int max = _maxBody,
  ]) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in req) {
      bytes.add(chunk);
      if (bytes.length > max) throw const RemoteRefused('Troppi dati');
    }
    try {
      if (jsonDecode(utf8.decode(bytes.takeBytes()))
          case final Map<String, Object?> data) {
        return data;
      }
    } on FormatException {
      // Sotto.
    }
    throw const RemoteRefused('Dati non validi');
  }

  static String _hash(String s) => '${sha256.convert(utf8.encode(s))}';

  /// Confronto che impiega sempre lo stesso tempo.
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
      throw const RemoteRefused(
        'Palinsestra non sta mostrando nessun codice: apri Impostazioni › '
        'Altri dispositivi',
      );
    }
    // Sei cifre bastano solo se non si può provare a oltranza.
    if (_wrong >= _maxWrong) {
      throw const RemoteRefused(
        'Troppi codici sbagliati: su Palinsestra annulla e chiedi un codice '
        'nuovo',
      );
    }
    if (!_same(_hash('${data['code']}'), _hash(code))) {
      _wrong++;
      throw const RemoteRefused(
        'Codice sbagliato: è quello mostrato sullo schermo',
      );
    }
    _code = null; // Vale una volta sola.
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
    for (final (part, name) in const [
      ('iPhone', 'iPhone'),
      ('iPad', 'iPad'),
      ('Android', 'Android'),
      ('Windows', 'PC Windows'),
      ('Macintosh', 'Mac'),
      ('Linux', 'PC Linux'),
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
      '/api/history',
      '/api/compare',
    }.contains(path)) {
      return _lists.read(path, await _body(req));
    }
    if (path == '/api/export') {
      // Con le password solo alle app collegate: mai a un browser, che qui
      // parla senza cifratura.
      final data = await _body(req);
      return _lists.read(path, {
        ...data,
        'credentials': device.app && data['credentials'] == true,
        'full': device.app,
      });
    }
    // Con la sincronia passano anche indirizzi e password: mai a un browser.
    if (const {'/api/pull', '/api/put', '/api/order'}.contains(path) &&
        !device.app) {
      throw const RemoteRefused(
        'Solo un\'app Palinsestra collegata può sincronizzare',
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
      '/api/put' => _put,
      '/api/order' => _order,
      _ => _lists.action(path),
    };
    if (action == null && !leave) return null;
    final data = await _body(req, 4000000);
    if (action == null) {
      // Prima la risposta: senza più dispositivi la porta si chiude.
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

  /// Le stesse richieste della pagina, da questo dispositivo: così si gestisce
  /// tutto anche col solo telecomando.
  Future<Map<String, Object?>> call(
    String path, [
    Map<String, Object?>? data,
  ]) async {
    try {
      if (data == null) return _lists.state();
      if (_lists.read('/api/$path', data) case final answer?) {
        return (await answer)! as Map<String, Object?>;
      }
      final action = path == 'vpn' ? _vpn?.change : _lists.action('/api/$path');
      if (action == null) throw const DeviceException('Qui non si può fare');
      return await _lists.run(action, data);
    } on DeviceException {
      rethrow;
    } on RemoteRefused catch (e) {
      throw DeviceException(e.message);
    } on XtreamException catch (e) {
      throw DeviceException(e.message);
    } on Object catch (e) {
      debugPrint('Gestione da qui: ${e.runtimeType}');
      throw const DeviceException('Operazione non riuscita');
    }
  }

  // ------------------------------------------------------------- playlist

  Future<void> _put(Map<String, Object?> data) async {
    final list = data['list'];
    if (list is! Map<String, Object?>) {
      throw const RemoteRefused('Dati non validi');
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
    unawaited(_server?.close(force: true));
    super.dispose();
  }
}

Future<List<InternetAddress>> _ownAddresses() async => [
  for (final card in await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  ))
    ...card.addresses,
];

/// Indirizzi di questo dispositivo da aprire da un altro della stessa rete, il
/// più probabile per primo: le `172.16`-`172.31` di solito sono di Docker.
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
