// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'device_service.dart';
import 'vpn.dart';

/// Un file d'installazione di Palinsestra, già controllato.
final class InstallPackage {
  const InstallPackage({
    required this.path,
    required this.kind,
    required this.version,
    this.minSdk = 0,
  });

  final String path;

  /// `android` o `lg`.
  final String kind;
  final String version;

  /// Android più vecchio su cui va (livello API).
  final int minSdk;

  /// Nome con cui si conserva e si scarica: uno per tipo.
  String get name => kind == 'lg'
      ? 'palinsestra-tv-lg.ipk'
      : minSdk >= 29
      ? 'palinsestra-standard.apk'
      : 'palinsestra-legacy.apk';

  String get label => switch (name) {
    'palinsestra-tv-lg.ipk' => 'TV LG',
    'palinsestra-standard.apk' => 'Android 10 e successivi',
    _ => 'Android 8 e 9',
  };

  static InstallPackage? fromJson(Map<String, Object?> data) => switch (data) {
    {
      'file': final String path,
      'kind': final String kind,
      'version': final String version,
    } =>
      InstallPackage(
        path: path,
        kind: kind,
        version: version,
        minSdk: data['minSdk'] as int? ?? 0,
      ),
    _ => null,
  };
}

/// Una TV che si lascia installare un'app: debug (Android) o modalità
/// sviluppatore (LG) accesi.
final class InstallTarget {
  const InstallTarget({
    required this.kind,
    required this.address,
    this.name = '',
    this.port = 0,
    this.pairPort = 0,
    this.wireless = false,
    this.keys = false,
  });

  final String kind;
  final String address;

  /// Come la chiama il router, se lo dice.
  final String name;

  /// Porta del debug; 0 = non ancora nota.
  final int port;

  /// Porta dell'abbinamento: c'è solo mentre la TV mostra il codice.
  final int pairPort;

  /// Debug senza fili di Android 11 e successivi: la prima volta si abbina.
  final bool wireless;

  /// TV LG con «Key Server» acceso.
  final bool keys;

  static InstallTarget? fromJson(Map<String, Object?> data) => switch (data) {
    {'kind': final String kind, 'address': final String address} =>
      InstallTarget(
        kind: kind,
        address: address,
        name: data['name'] as String? ?? '',
        port: data['port'] as int? ?? 0,
        pairPort: data['pair'] as int? ?? 0,
        wireless: data['wireless'] == true,
        keys: data['keys'] == true,
      ),
    _ => null,
  };

  /// Aggiunge ciò che si è scoperto dopo sullo stesso dispositivo. Il debug
  /// semplice, se c'è, vince su quello da abbinare.
  InstallTarget merge(InstallTarget o) {
    final plain = port > 0 && !wireless;
    return InstallTarget(
      kind: kind,
      address: address,
      name: o.name.isEmpty ? name : o.name,
      port: plain || o.port == 0 ? port : o.port,
      pairPort: o.pairPort == 0 ? pairPort : o.pairPort,
      wireless: !plain && (o.port == 0 ? wireless || o.wireless : o.wireless),
      keys: keys || o.keys,
    );
  }
}

/// A che punto è un'installazione.
enum InstallStage {
  idle,
  pairing,
  connect,

  /// La TV sta chiedendo il permesso a chi la guarda.
  authorize,
  send,
  install,

  /// Installata: si spegne il debug.
  off,
  done,
  failed;

  bool get busy => switch (this) {
    idle || done || failed => false,
    _ => true,
  };
}

/// Com'è finita.
final class InstallResult {
  const InstallResult({
    required this.kind,
    required this.name,
    required this.version,
    required this.updated,
    required this.opened,
    required this.off,
  });

  final String kind;
  final String name;
  final String version;

  /// C'era già: liste e preferenze sono rimaste.
  final bool updated;

  /// Aperta sulla TV.
  final bool opened;

  /// Il debug è spento davvero: la porta non risponde più.
  final bool off;

  Map<String, Object?> toJson() => {
    'kind': kind,
    'name': name,
    'version': version,
    'updated': updated,
    'opened': opened,
    'off': off,
  };
}

/// Installa Palinsestra sulle TV della rete di casa, senza chiavette.
///
/// Il lavoro lo fa il componente scritto in Go (`vpn/install.go`), che resta
/// aperto solo da [open] a [close]: la chiave con cui ci si presenta alla TV
/// vive lì e non finisce su disco. Chi vuole sapere quando cambia qualcosa
/// ridefinisce [notifyListeners].
class TvInstaller {
  TvInstaller({required this.folder, String? helper, this.ownPackage, this.log})
    : _helper = helper ?? VpnService.findHelper();

  /// Dove si conservano i file d'installazione.
  final Directory folder;

  /// L'APK di questa stessa app: un telefono con Palinsestra la può dare alla
  /// TV senza scaricare niente.
  final String? ownPackage;
  final void Function(String message)? log;
  final String? _helper;

  Process? _process;
  Future<void>? _opening;
  Completer<void>? _inspecting;
  Completer<void>? _scanning;
  Completer<void>? _working;
  List<InstallPackage> _seen = [];
  Map<String, InstallTarget> _fresh = {};
  final _paired = <String>{};
  bool _closed = false;

  List<InstallPackage> packages = const [];
  List<InstallTarget> targets = const [];
  InstallStage stage = InstallStage.idle;

  /// Quanto file è arrivato, mentre [stage] è [InstallStage.send].
  int percent = 0;

  /// Che cosa non va, e un codice che dice quale passo rifare.
  String? problem;
  String? problemCode;
  InstallResult? result;

  bool get available => _helper != null;
  bool get searching => _scanning != null;

  void notifyListeners() {}

  /// Già abbinata con il codice, da quando è aperto l'installatore?
  bool isPaired(InstallTarget t) => _paired.contains(t.address);

  /// Quale tipo di file c'è già.
  bool has(String kind) => packages.any((p) => p.kind == kind);

  /// Avvia il componente e guarda quali file ci sono già.
  Future<void> open() => _opening ??= _open();

  Future<void> _open() async {
    final helper = _helper;
    if (helper == null) return;
    _closed = false;
    try {
      final process = await Process.start(helper, const []);
      _process = process;
      // Chi scrive a un componente già chiuso non deve far cadere l'app.
      unawaited(process.stdin.done.then((_) {}, onError: (_) {}));
      process.stderr.listen((_) {});
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_event, onDone: () => _ended(process));
      process.stdin.writeln(jsonEncode({'install': true}));
    } on ProcessException catch (e) {
      log?.call('Installatore non avviato: ${e.message}');
      _fail('failed', 'L\'installatore non parte');
      _opening = null;
      return;
    }
    await refreshPackages();
  }

  void _send(Map<String, Object?> order) =>
      _process?.stdin.writeln(jsonEncode(order));

  void _ended(Process process) {
    if (_process != process) return;
    _process = null;
    _opening = null;
    _paired.clear();
    for (final c in [_inspecting, _scanning, _working]) {
      if (c != null && !c.isCompleted) c.complete();
    }
    _scanning = null;
    if (stage.busy && !_closed) {
      _fail('failed', 'L\'installatore si è chiuso: riprova');
    }
  }

  void _fail(String code, String message) {
    problemCode = code;
    problem = message;
    _to(InstallStage.failed);
  }

  void _to(InstallStage s) {
    stage = s;
    if (!_closed) notifyListeners();
  }

  void _event(String line) {
    final Object? e;
    try {
      e = jsonDecode(line);
    } on FormatException {
      return;
    }
    if (e is! Map<String, Object?>) return;
    switch (e['event']) {
      case 'package':
        if (InstallPackage.fromJson(e) case final p?) _seen.add(p);
      case 'inspected':
        _inspecting?.complete();
      case 'found':
        if (InstallTarget.fromJson(e) case final t?) {
          final key = '${t.kind} ${t.address}';
          _fresh.update(key, (old) => old.merge(t), ifAbsent: () => t);
          // Chi risponde si vede subito.
          targets = [
            ..._fresh.values,
            for (final old in targets)
              if (!_fresh.containsKey('${old.kind} ${old.address}')) old,
          ];
          if (!_closed) notifyListeners();
        }
      case 'scanned':
        _scanning?.complete();
      case 'paired':
        _to(InstallStage.idle);
        _working?.complete();
      case 'step':
        percent = e['percent'] as int? ?? 0;
        _to(InstallStage.values.asNameMap()[e['step']] ?? InstallStage.connect);
      case 'done':
        result = InstallResult(
          kind: _kind,
          name: e['name'] as String? ?? '',
          version: e['version'] as String? ?? '',
          updated: e['updated'] == true,
          opened: e['opened'] == true,
          off: e['off'] == true,
        );
        _to(InstallStage.done);
        _working?.complete();
      case 'error':
        _fail(
          e['code'] as String? ?? 'failed',
          e['message'] as String? ?? 'Non è riuscito',
        );
        if (!(_working?.isCompleted ?? true)) _working!.complete();
    }
  }

  // -------------------------------------------------------------------- file

  /// Rilegge i file conservati (e l'APK di quest'app).
  Future<void> refreshPackages() async {
    packages = await _inspect([
      ?ownPackage,
      if (folder.existsSync())
        for (final f in folder.listSync().whereType<File>())
          if (f.path.endsWith('.apk') || f.path.endsWith('.ipk')) f.path,
    ]);
    if (!_closed) notifyListeners();
  }

  Future<List<InstallPackage>> _inspect(List<String> files) async {
    while (_inspecting != null) {
      await _inspecting!.future;
    }
    if (files.isEmpty || _process == null) return const [];
    final done = _inspecting = Completer();
    _seen = [];
    _send({'do': 'inspect', 'files': files});
    await done.future;
    _inspecting = null;
    return _seen;
  }

  /// Controlla [file] e ne tiene una copia. Restituisce il problema, se non è
  /// un file d'installazione di Palinsestra.
  Future<String?> add(File file) async {
    await open();
    final p = (await _inspect([file.path])).firstOrNull;
    if (p == null) {
      return 'Non è un file d\'installazione di Palinsestra: serve un .apk '
          '(Android, Fire TV) o un .ipk (TV LG)';
    }
    try {
      await folder.create(recursive: true);
      final target = '${folder.path}${Platform.pathSeparator}${p.name}';
      if (File(target).absolute.path != file.absolute.path) {
        await file.copy('$target.part');
        await File('$target.part').rename(target);
      }
    } on FileSystemException {
      return 'Non riesco a conservare il file: guarda se c\'è spazio';
    }
    await refreshPackages();
    return null;
  }

  // ----------------------------------------------------------------- ricerca

  /// Cerca le TV pronte. [near] come in [DeviceService.search]; con [host] si
  /// guarda solo quell'indirizzo.
  Future<void> search({
    Iterable<InternetAddress> near = const [],
    String? host,
  }) async {
    await open();
    if (_scanning != null) return _scanning!.future;
    if (_process == null) return;
    final done = _scanning = Completer();
    _fresh = {};
    notifyListeners();
    final cards = <InternetAddress>[];
    if (host == null) {
      try {
        for (final card in await NetworkInterface.list(
          type: InternetAddressType.IPv4,
        )) {
          cards.addAll(card.addresses);
        }
      } on SocketException {
        // Restano gli altri.
      }
    }
    _send({
      'do': 'scan',
      'nets': host != null
          ? const <String>[]
          : DeviceService.homeNets([...near, ...cards]).take(4).toList(),
      'hosts': [?host],
    });
    await done.future.timeout(const Duration(seconds: 60), onTimeout: () {});
    // Chi non risponde più ha spento il debug.
    targets = [
      ..._fresh.values,
      if (host != null)
        for (final t in targets)
          if (t.address != host) t,
    ];
    _scanning = null;
    if (!_closed) notifyListeners();
  }

  // ----------------------------------------------------------- installazione

  String _kind = 'android';

  Future<void> _work(InstallStage first, Map<String, Object?> order) async {
    if (stage.busy) return;
    await open();
    if (_process == null) return;
    final done = _working = Completer();
    problem = problemCode = null;
    result = null;
    percent = 0;
    _to(first);
    _send(order);
    await done.future;
  }

  /// Abbina una TV con Android 11 o successivo. [port] è quella accanto al
  /// codice.
  Future<bool> pair(String address, int port, String code) async {
    await _work(InstallStage.pairing, {
      'do': 'pair',
      'address': '$address:$port',
      'code': code,
    });
    if (stage != InstallStage.idle) return false;
    _paired.add(address);
    return true;
  }

  /// Installa su [target]. [code] è la «Passphrase» delle TV LG; con [off] su
  /// Android alla fine si spegne il debug.
  Future<void> install(
    InstallTarget target, {
    String code = '',
    bool off = true,
  }) async {
    _kind = target.kind;
    await _work(InstallStage.connect, {
      'do': 'install',
      'kind': target.kind,
      'address': target.kind == 'lg' || target.port == 0
          ? target.address
          : '${target.address}:${target.port}',
      'code': code,
      'files': [for (final p in packages) p.path],
      'off': off,
    });
  }

  /// Torna all'inizio, per un'altra TV.
  void reset() {
    if (stage.busy) return;
    problem = problemCode = null;
    result = null;
    _to(InstallStage.idle);
  }

  /// Chiude il componente e ne butta la chiave.
  Future<void> close() async {
    _closed = true;
    final process = _process;
    if (process == null) return;
    _ended(process);
    stage = InstallStage.idle;
    process.kill();
    await process.exitCode;
  }

  Map<String, Object?> toJson() => {
    'available': available,
    'searching': searching,
    'stage': stage.name,
    'busy': stage.busy,
    'percent': percent,
    'problem': problem,
    'code': problemCode,
    'result': result?.toJson(),
    'packages': [
      for (final p in packages)
        {
          'name': p.name,
          'kind': p.kind,
          'label': p.label,
          'version': p.version,
        },
    ],
    'targets': [
      for (final t in targets)
        {
          'kind': t.kind,
          'address': t.address,
          'name': t.name,
          'port': t.port,
          'pair': t.pairPort,
          'wireless': t.wireless,
          'paired': isPaired(t),
          'keys': t.keys,
        },
    ],
  };
}
