// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'device_service.dart';
import 'vpn.dart';

import 'package:storage_core/language.dart';

/// A Palinsestra install file, already checked.
final class InstallPackage {
  const InstallPackage({
    required this.path,
    required this.kind,
    required this.version,
    this.minSdk = 0,
  });

  final String path;

  /// `android` or `lg`.
  final String kind;
  final String version;

  /// Oldest Android it runs on (API level).
  final int minSdk;

  /// Name it is stored and downloaded with: one per kind.
  String get name => kind == 'lg'
      ? 'palinsestra-tv-lg.ipk'
      : minSdk >= 29
      ? 'palinsestra-standard.apk'
      : 'palinsestra-legacy.apk';

  String get label => switch (name) {
    'palinsestra-tv-lg.ipk' => tr('LG TV', 'TV LG'),
    'palinsestra-standard.apk' => tr(
      'Android 10 and later',
      'Android 10 e successivi',
    ),
    _ => tr('Android 8 and 9', 'Android 8 e 9'),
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

/// A TV that lets an app be installed: debugging (Android) or developer mode
/// (LG) turned on.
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

  /// What the router calls it, if it says so.
  final String name;

  /// Debugging port; 0 = not known yet.
  final int port;

  /// Pairing port: it only exists while the TV shows the code.
  final int pairPort;

  /// Wireless debugging of Android 11 and later: it pairs the first time.
  final bool wireless;

  /// LG TV with "Key Server" on.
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

  /// Adds what was found out later about the same device. Plain debugging, if
  /// present, wins over the kind that needs pairing.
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

/// How far an install has got.
enum InstallStage {
  idle,
  pairing,
  connect,

  /// The TV is asking whoever is watching it for permission.
  authorize,
  send,
  install,

  /// Installed: debugging is being turned off.
  off,
  done,
  failed;

  bool get busy => switch (this) {
    idle || done || failed => false,
    _ => true,
  };
}

/// How it ended.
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

  /// It was already there: lists and preferences stayed.
  final bool updated;

  /// Opened on the TV.
  final bool opened;

  /// Debugging is really off: the port no longer answers.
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

/// Installs Palinsestra on the TVs of the home network, without USB sticks.
///
/// The work is done by the component written in Go (`vpn/install.go`), which
/// stays open only from [open] to [close]: the key used to introduce ourselves
/// to the TV lives there and does not end up on disk. Whoever wants to know
/// when something changes overrides [notifyListeners].
class TvInstaller {
  TvInstaller({required this.folder, String? helper, this.ownPackage, this.log})
    : _helper = helper ?? VpnService.findHelper();

  /// Where the install files are kept.
  final Directory folder;

  /// The APK of this very app: a phone with Palinsestra can give it to the TV
  /// without downloading anything.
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

  /// How much of the file has arrived, while [stage] is [InstallStage.send].
  int percent = 0;

  /// What is wrong, and a code saying which step to redo.
  String? problem;
  String? problemCode;
  InstallResult? result;

  bool get available => _helper != null;
  bool get searching => _scanning != null;

  void notifyListeners() {}

  /// Already paired with the code, since the installer was opened?
  bool isPaired(InstallTarget t) => _paired.contains(t.address);

  /// Which kinds of file are already there.
  bool has(String kind) => packages.any((p) => p.kind == kind);

  /// Starts the component and checks which files are already there.
  Future<void> open() => _opening ??= _open();

  Future<void> _open() async {
    final helper = _helper;
    if (helper == null) return;
    _closed = false;
    try {
      final process = await Process.start(
        helper,
        const [],
        environment: {'PALINSESTRA_LANG': language},
      );
      _process = process;
      // Writing to a component already closed must not bring the app down.
      unawaited(process.stdin.done.then((_) {}, onError: (_) {}));
      process.stderr.listen((_) {});
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_event, onDone: () => _ended(process));
      process.stdin.writeln(jsonEncode({'install': true}));
    } on ProcessException catch (e) {
      log?.call(
        tr(
          'Installer not started: ${e.message}',
          'Installatore non avviato: ${e.message}',
        ),
      );
      _fail(
        'failed',
        tr('The installer does not start', 'L\'installatore non parte'),
      );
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
      _fail(
        'failed',
        tr(
          'The installer closed: try again',
          'L\'installatore si è chiuso: riprova',
        ),
      );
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
          // Whoever answers shows up at once.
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
          e['message'] as String? ?? tr('It failed', 'Non è riuscito'),
        );
        if (!(_working?.isCompleted ?? true)) _working!.complete();
    }
  }

  // ------------------------------------------------------------------- files

  /// Reads the stored files again (and this app's APK).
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

  /// Checks [file] and keeps a copy. Returns the problem, if it is not a
  /// Palinsestra install file.
  Future<String?> add(File file) async {
    await open();
    final p = (await _inspect([file.path])).firstOrNull;
    if (p == null) {
      return tr(
        'This is not a Palinsestra installation file: an .apk (Android, '
            'Fire TV) or an .ipk (LG TV) is needed',
        'Non è un file d\'installazione di Palinsestra: serve un .apk '
            '(Android, Fire TV) o un .ipk (TV LG)',
      );
    }
    try {
      await folder.create(recursive: true);
      final target = '${folder.path}${Platform.pathSeparator}${p.name}';
      if (File(target).absolute.path != file.absolute.path) {
        await file.copy('$target.part');
        await File('$target.part').rename(target);
      }
    } on FileSystemException {
      return tr(
        'Cannot keep the file: check if there is space',
        'Non riesco a conservare il file: guarda se c\'è spazio',
      );
    }
    await refreshPackages();
    return null;
  }

  // ------------------------------------------------------------------ search

  /// Looks for ready TVs. [near] as in [DeviceService.search]; with [host] only
  /// that address is checked.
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
        // The others stay.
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
    // Whoever no longer answers has turned debugging off.
    targets = [
      ..._fresh.values,
      if (host != null)
        for (final t in targets)
          if (t.address != host) t,
    ];
    _scanning = null;
    if (!_closed) notifyListeners();
  }

  // ------------------------------------------------------------ installation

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

  /// Pairs a TV with Android 11 or later. [port] is the one next to the code.
  Future<bool> pair(String address, int port, String code) async {
    await _work(InstallStage.pairing, {
      'do': 'pair',
      'address': '$address:$port',
      'code': code,
    });
    // Without the component it was cancelled.
    if (stage != InstallStage.idle || _process == null) return false;
    _paired.add(address);
    return true;
  }

  /// Installs on [target]. [code] is the "Passphrase" of LG TVs; with [off] on
  /// Android debugging is turned off at the end.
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

  /// Back to the beginning, for another TV.
  void reset() {
    if (stage.busy) return;
    problem = problemCode = null;
    result = null;
    _to(InstallStage.idle);
  }

  /// Gives up the work in progress: the component ends, and with it the
  /// connection to the TV. The next [open] starts it again.
  Future<void> cancel() async {
    final process = _process;
    if (process == null || !stage.busy) return;
    stage = InstallStage.idle;
    _ended(process);
    process.kill();
    if (!_closed) notifyListeners();
    await process.exitCode;
  }

  /// Closes the component and throws away its key.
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
