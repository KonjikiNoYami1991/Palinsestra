// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:storage_core/storage_core.dart';

import 'keychain_vault.dart';

/// Una configurazione WireGuard importata, senza le chiavi.
@immutable
final class VpnProfile {
  const VpnProfile({
    required this.id,
    required this.name,
    this.endpoint = '',
    this.full = true,
  });

  final String id;
  final String name;

  /// Server a cui si collega (`host:porta`).
  final String endpoint;

  /// Porta tutta Internet, o solo alcune reti.
  final bool full;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'endpoint': endpoint,
    'full': full,
  };

  static VpnProfile? fromJson(Object? data) => switch (data) {
    {'id': final String id, 'name': final String name} => VpnProfile(
      id: id,
      name: name,
      endpoint: data['endpoint'] as String? ?? '',
      full: data['full'] != false,
    ),
    _ => null,
  };
}

/// [connecting] vale anche dopo una caduta del programma d'appoggio, mentre
/// riparte; [down] = il server non risponde più; [failed] = serve l'utente.
enum VpnState { off, connecting, up, down, failed }

/// Errore da mostrare così com'è (mai con le chiavi).
final class VpnException implements Exception {
  const VpnException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// La VPN dell'app: importa i file `.conf` di WireGuard e fa passare dal
/// tunnel tutto il traffico di Palinsestra (non quello del computer).
///
/// Il tunnel lo tiene un programma a parte (`vpn/`, in Go), senza permessi di
/// amministratore: apre un proxy su 127.0.0.1 e l'app usa solo quello
/// ([NetworkTunnel]). Finché la VPN è accesa e il proxy non c'è, l'app non fa
/// uscire nulla.
///
/// Le configurazioni complete stanno nel portachiavi e al programma arrivano
/// dal suo ingresso; in `vpn.json` ci sono solo nomi e server.
class VpnController extends ChangeNotifier {
  VpnController._(
    this._file,
    this._secrets,
    this._apply,
    this._helper,
    this._environment,
  );

  /// Legge lo stato salvato e, se la VPN era accesa, blocca subito la rete:
  /// va aspettato prima di qualunque download. [apply] porta il tunnel a
  /// tutti gli isolate.
  static Future<VpnController> load(
    File file, {
    required SecretStore secrets,
    required Future<void> Function(NetworkTunnel? tunnel) apply,
    String? helper,
    Map<String, String>? environment,
  }) async {
    final vpn = VpnController._(
      file,
      secrets,
      apply,
      helper ?? findHelper(),
      environment ?? Platform.environment,
    );
    await vpn._load();
    return vpn;
  }

  static const _secretPrefix = 'palinsestra.vpn.';

  final File _file;
  final SecretStore _secrets;
  final Future<void> Function(NetworkTunnel?) _apply;
  final String? _helper;
  final Map<String, String> _environment;

  final _profiles = <VpnProfile>[];

  /// Configurazioni di questa sessione: il portachiavi può non esserci.
  final _configs = <String, String>{};
  String? _selected;
  VpnState _state = VpnState.off;
  String? _problem;
  bool _enabled = false;

  Process? _process;
  Timer? _restart;
  int _failures = 0;

  /// Cresce a ogni accensione e spegnimento: ciò che arriva da un programma
  /// di prima si scarta.
  int _run = 0;
  Future<void> _saving = Future.value();

  List<VpnProfile> get profiles => List.unmodifiable(_profiles);
  VpnProfile? get selected =>
      _profiles.where((p) => p.id == _selected).firstOrNull;
  bool get enabled => _enabled;
  VpnState get state => _state;

  /// Che cosa non va, da mostrare.
  String? get problem => _problem;

  /// Il programma d'appoggio è installato.
  bool get available => _helper != null;

  /// Il programma sta accanto all'app; in sviluppo, in `vpn/`. Su macOS è
  /// tra le risorse dell'app.
  static String? findHelper({String? executable, Map<String, String>? env}) {
    final chosen = (env ?? Platform.environment)['PALINSESTRA_VPN_HELPER'];
    if (chosen != null && chosen.isNotEmpty) {
      return File(chosen).existsSync() ? chosen : null;
    }
    final name = Platform.isWindows ? 'palinsestra-vpn.exe' : 'palinsestra-vpn';
    var dir = File(executable ?? Platform.resolvedExecutable).parent;
    for (var i = 0; i < 8; i++) {
      for (final rel in [name, 'vpn/$name', 'Resources/$name']) {
        final f = File('${dir.path}/$rel');
        if (f.existsSync()) return f.path;
      }
      if (dir.parent.path == dir.path) break;
      dir = dir.parent;
    }
    return null;
  }

  Future<void> _load() async {
    try {
      if (!_file.existsSync()) return;
      final data = jsonDecode(await _file.readAsString()) as Map;
      _profiles.addAll([
        for (final p in data['profiles'] as List) ?VpnProfile.fromJson(p),
      ]);
      _selected = data['selected'] as String?;
      _enabled = data['enabled'] == true;
      if (_enabled) await _start();
    } on Object {
      // Era accesa o no? Nel dubbio non esce nulla, e lo si dice.
      _enabled = true;
      await _fail('Non riesco a leggere le impostazioni della VPN');
    }
  }

  /// Controlla e aggiunge una configurazione (il testo di un file `.conf`).
  /// Lancia [VpnException] se non va bene.
  Future<VpnProfile> add(String name, String config) async {
    final about = await _check(config);
    final id = List.generate(
      16,
      (_) => Random.secure().nextInt(16).toRadixString(16),
    ).join();
    final clean = name.trim();
    final profile = VpnProfile(
      id: id,
      name: clean.isEmpty ? 'VPN' : clean,
      endpoint: about['endpoint'] as String? ?? '',
      full: about['full'] != false,
    );
    _configs[id] = config;
    String? warning;
    try {
      await _secrets.write('$_secretPrefix$id', config);
    } on Object catch (e) {
      debugPrint('Portachiavi non disponibile (${e.runtimeType})');
      warning =
          'Portachiavi non disponibile: "${profile.name}" vale solo finché '
          'l\'app resta aperta';
    }
    _profiles.add(profile);
    _selected ??= id;
    if (!_enabled) _problem = warning;
    _save();
    notifyListeners();
    return profile;
  }

  Future<Map<String, Object?>> _check(String config) async {
    final Process process;
    try {
      process = await _spawn(config, check: true);
    } on ProcessException {
      throw const VpnException('Il componente della VPN non parte');
    }
    try {
      await for (final m in _messages(process)) {
        switch (m) {
          case {'event': 'checked'}:
            return m;
          case {'event': 'error', 'message': final String message}:
            throw VpnException('Configurazione non valida: $message');
        }
      }
    } finally {
      process.kill();
    }
    throw const VpnException('Il componente della VPN non risponde');
  }

  Future<void> remove(String id) async {
    if (id == _selected) {
      await setEnabled(false);
      _selected = null;
    }
    _profiles.removeWhere((p) => p.id == id);
    _configs.remove(id);
    _selected ??= _profiles.firstOrNull?.id;
    _save();
    notifyListeners();
    try {
      await _secrets.delete('$_secretPrefix$id');
    } on Object catch (e) {
      debugPrint('Portachiavi non disponibile (${e.runtimeType})');
    }
  }

  /// Sceglie la configurazione; con la VPN accesa ci passa subito.
  Future<void> select(String id) async {
    if (id == _selected || !_profiles.any((p) => p.id == id)) return;
    _selected = id;
    _save();
    if (_enabled) {
      _failures = 0;
      await _start();
    } else {
      notifyListeners();
    }
  }

  Future<void> setEnabled(bool on) async {
    if (on == _enabled) return;
    if (on && selected == null) return;
    _enabled = on;
    _failures = 0;
    _save();
    if (on) return _start();
    _run++;
    _stopProcess();
    _state = VpnState.off;
    _problem = null;
    notifyListeners();
    await _apply(null);
  }

  /// Riprova subito dopo un errore.
  Future<void> retry() async {
    if (!_enabled) return;
    _failures = 0;
    await _start();
  }

  Future<void> _start() async {
    final run = ++_run;
    _stopProcess();
    _state = VpnState.connecting;
    _problem = null;
    notifyListeners();
    // Prima si chiude tutto, poi si cerca il tunnel.
    await _apply(const NetworkTunnel());
    if (run != _run) return;
    final profile = selected;
    if (profile == null) return _fail('Nessuna configurazione scelta');
    if (_leakyNoProxy()) {
      return _fail(
        'La variabile no_proxy di questo computer farebbe uscire alcuni canali '
        'senza VPN: toglila e riapri l\'app',
      );
    }
    final String? config;
    try {
      config = _configs[profile.id] ??=
          await _secrets.read('$_secretPrefix${profile.id}') ??
          (throw const FormatException());
    } on Object {
      if (run != _run) return;
      return _fail(
        'Le chiavi di "${profile.name}" non sono nel portachiavi: importa di '
        'nuovo il file',
      );
    }
    if (run != _run) return;
    final Process process;
    try {
      process = await _spawn(config);
    } on VpnException catch (e) {
      if (run == _run) await _fail(e.message);
      return;
    } on ProcessException {
      if (run == _run) await _fail('Il componente della VPN non parte');
      return;
    }
    if (run != _run) {
      process.kill();
      return;
    }
    _process = process;
    var refused = false;
    _messages(process).listen(
      (m) {
        if (run != _run) return;
        switch (m) {
          case {'event': 'ready', 'port': final int port}:
            unawaited(
              _apply(
                NetworkTunnel(
                  proxy: '127.0.0.1:$port',
                  private: [...(m['private'] as List? ?? const []).cast()],
                ),
              ),
            );
          case {'event': 'status', 'state': final String state}:
            _onStatus(state, m['problem'] as String?);
          case {'event': 'error', 'message': final String message}:
            refused = true;
            unawaited(_fail('VPN non partita: $message'));
        }
      },
      onDone: () {
        if (run != _run || refused) return;
        // Caduto da solo: la rete resta chiusa finché non riparte.
        _process = null;
        _state = VpnState.connecting;
        _problem = 'Il componente della VPN si è chiuso: lo riavvio';
        notifyListeners();
        unawaited(_apply(const NetworkTunnel()));
        _restart = Timer(
          Duration(seconds: min(30, 1 << min(5, _failures++))),
          () => unawaited(_start()),
        );
      },
    );
  }

  void _onStatus(String name, String? problem) {
    final state = switch (name) {
      'up' => VpnState.up,
      'down' => VpnState.down,
      _ => VpnState.connecting,
    };
    if (state == VpnState.up) _failures = 0;
    if (state == _state && problem == _problem) return;
    _state = state;
    _problem = problem;
    notifyListeners();
  }

  Future<void> _fail(String message) async {
    _run++;
    _stopProcess();
    _state = VpnState.failed;
    _problem = message;
    notifyListeners();
    await _apply(const NetworkTunnel());
  }

  /// libmpv salta il proxy per i nomi in `no_proxy`, e non c'è modo di
  /// dirgli di no: va bene solo se ci sono indirizzi di casa.
  bool _leakyNoProxy() {
    final names = [
      for (final MapEntry(:key, :value) in _environment.entries)
        if (key.toLowerCase() == 'no_proxy')
          ...value.split(RegExp(r'[,\s]+')).where((n) => n.isNotEmpty),
    ];
    return names.any((n) {
      final host = n.replaceFirst(RegExp(r'^\*?\.'), '').split('/').first;
      return host != 'local' && host != 'lan' && !NetworkOptions.isLocal(host);
    });
  }

  Future<Process> _spawn(String config, {bool check = false}) async {
    final helper = _helper;
    if (helper == null) {
      throw const VpnException(
        'Manca il componente della VPN: rilancia lo script d\'installazione',
      );
    }
    final process = await Process.start(helper, const []);
    process.stdin.done.ignore();
    unawaited(process.stderr.drain<void>().catchError((Object _) {}));
    // Dall'ingresso: la riga di comando la vedono anche gli altri programmi.
    // Resta aperto: se l'app si chiude, anche male, si chiude anche il tunnel.
    process.stdin.writeln(
      jsonEncode({'config': config, if (check) 'check': true}),
    );
    return process;
  }

  static Stream<Map<String, Object?>> _messages(Process process) => process
      .stdout
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter())
      .map((line) {
        try {
          final m = jsonDecode(line);
          return m is Map<String, Object?> ? m : const <String, Object?>{};
        } on FormatException {
          return const <String, Object?>{};
        }
      });

  void _stopProcess() {
    _restart?.cancel();
    _restart = null;
    _process?.kill();
    _process = null;
  }

  void _save() {
    final text = const JsonEncoder.withIndent('  ').convert({
      'enabled': _enabled,
      'selected': ?_selected,
      'profiles': [for (final p in _profiles) p.toJson()],
    });
    _saving = _saving.then((_) async {
      try {
        await _file.parent.create(recursive: true);
        final tmp = File('${_file.path}.tmp');
        await tmp.writeAsString(text, flush: true);
        await tmp.rename(_file.path);
      } on FileSystemException {
        // Vale comunque per questa sessione.
      }
    });
  }

  /// Attende la fine dei salvataggi in corso (uscita, test).
  Future<void> flush() => _saving;

  /// Chiusura dell'app: la rete resta com'è, il programma si ferma.
  Future<void> close() async {
    _run++;
    _stopProcess();
    await flush();
  }
}
