// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart' show countryOfVpn;
import 'package:storage_core/storage_core.dart';

import 'keychain_vault.dart';

/// Una configurazione importata (WireGuard o OpenVPN), senza le chiavi.
@immutable
final class VpnProfile {
  const VpnProfile({
    required this.id,
    required this.name,
    this.endpoint = '',
    this.kind = '',
    this.full = true,
    this.login = false,
    this.block = false,
    this.country = '',
  });

  final String id;
  final String name;

  /// Server a cui si collega (`host:porta`).
  final String endpoint;

  /// `wireguard` o `openvpn`.
  final String kind;

  /// Porta tutta Internet, o solo alcune reti.
  final bool full;

  /// Vuole nome utente e password.
  final bool login;

  /// Se cade ferma ciò che ci deve passare, invece di usare la rete normale.
  final bool block;

  /// Paese da cui si esce (codice ISO in minuscolo); vuoto = non si sa.
  final String country;

  String get kindName => switch (kind) {
    'openvpn' => 'OpenVPN',
    'wireguard' => 'WireGuard',
    _ => 'VPN',
  };

  VpnProfile copyWith({bool? block, String? country}) => VpnProfile(
    id: id,
    name: name,
    endpoint: endpoint,
    kind: kind,
    full: full,
    login: login,
    block: block ?? this.block,
    country: country ?? this.country,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'endpoint': endpoint,
    'kind': kind,
    'full': full,
    'login': login,
    'block': block,
    'country': country,
  };

  static VpnProfile? fromJson(Object? data) => switch (data) {
    {'id': final String id, 'name': final String name} => VpnProfile(
      id: id,
      name: name,
      endpoint: data['endpoint'] as String? ?? '',
      kind: data['kind'] as String? ?? 'wireguard',
      full: data['full'] != false,
      login: data['login'] == true,
      block: data['block'] == true,
      country:
          data['country'] as String? ??
          countryOfVpn(name, data['endpoint'] as String? ?? '') ??
          '',
    ),
    _ => null,
  };
}

/// Da dove passa un canale, un gruppo o una playlist ([target] è un nome di
/// `RouteTarget`).
@immutable
final class VpnRule {
  const VpnRule({
    required this.target,
    required this.label,
    this.vpn,
    this.auto,
  });

  final String target;

  /// Nome da mostrare: il canale può non essere più in nessuna playlist.
  final String label;

  /// Id della configurazione; `null` = sempre rete normale.
  final String? vpn;

  /// Trovata da sola per un blocco del Paese: i bersagli del canale, dal più
  /// preciso (`null` = scelta dall'utente, che vince sempre).
  final List<String>? auto;

  Map<String, Object?> toJson() => {
    'target': target,
    'label': label,
    'vpn': vpn,
    'auto': ?auto,
  };

  static VpnRule? fromJson(Object? data) => switch (data) {
    {'target': final String target, 'label': final String label} => VpnRule(
      target: target,
      label: label,
      vpn: data['vpn'] as String?,
      auto: (data['auto'] as List?)?.cast(),
    ),
    _ => null,
  };
}

/// Dal meno al più grave: lo stato di tutte insieme è il peggiore.
///
/// [idle] = pronta, si collega quando serve; [connecting] vale anche dopo una
/// caduta, mentre riparte; [down] = il server non risponde più; [failed] =
/// serve l'utente.
enum VpnState { off, idle, up, connecting, down, failed }

/// Errore da mostrare così com'è (mai con le chiavi).
base class VpnException implements Exception {
  const VpnException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// La configurazione è buona ma vuole nome utente e password.
final class VpnLoginNeeded extends VpnException {
  const VpnLoginNeeded() : super('Servono nome utente e password della VPN');
}

/// Le VPN dell'app: importa i file di configurazione e decide che cosa passa
/// da quale. Vale solo per Palinsestra, non per il resto del computer.
///
/// Ogni VPN in uso ha un programma a parte (`vpn/`, in Go), senza permessi di
/// amministratore: apre un proxy su 127.0.0.1, si collega alla prima
/// richiesta e si scollega quando non serve più. Le regole arrivano al resto
/// dell'app come [NetworkRoutes].
///
/// Le configurazioni complete stanno nel portachiavi e al programma arrivano
/// dal suo ingresso; in `vpn.json` ci sono solo nomi, server e regole.
class VpnController extends ChangeNotifier {
  VpnController._(
    this._file,
    this._secrets,
    this._apply,
    this._helper,
    this._environment,
  );

  /// Legge lo stato salvato e prepara le VPN in uso: va aspettato prima di
  /// qualunque download. [apply] porta le regole a tutti gli isolate.
  static Future<VpnController> load(
    File file, {
    required SecretStore secrets,
    required Future<void> Function(NetworkRoutes routes) apply,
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
  final Future<void> Function(NetworkRoutes) _apply;
  final String? _helper;
  final Map<String, String> _environment;

  final _profiles = <VpnProfile>[];
  final _rules = <String, VpnRule>{};
  String? _everything;
  bool _enabled = true;
  bool _auto = true;
  String? _problem;

  /// Segreti di questa sessione: il portachiavi può non esserci.
  final _known = <String, _VpnSecret>{};
  final _runners = <String, _Runner>{};

  /// Configurazioni in prova, anche se non ci passa nulla.
  final _testing = <String>{};
  bool _closed = false;
  Future<void> _saving = Future.value();
  Future<void> _applying = Future.value();

  List<VpnProfile> get profiles => List.unmodifiable(_profiles);
  VpnProfile? profile(String? id) =>
      _profiles.where((p) => p.id == id).firstOrNull;

  /// Interruttore generale: da spento tutto va dalla rete normale, e le
  /// scelte restano per la prossima volta.
  bool get enabled => _enabled;

  /// Se un canale è bloccato per Paese, cerca da sola la VPN giusta.
  bool get auto => _auto;

  /// L'ultima regola trovata da sola, da dire all'utente.
  final found = ValueNotifier<VpnRule?>(null);

  /// L'utente ha già deciso da dove passa [route].
  bool decided(List<String> route) =>
      _everything != null || route.any(_rules.containsKey);

  /// Regole, nell'ordine in cui sono state date.
  Iterable<VpnRule> get rules => _rules.values;
  VpnRule? rule(String target) => _rules[target];

  /// Id della VPN di tutto ciò che non ha una regola (`null` = nessuna).
  String? get everything => _everything;

  /// Che cosa non va, oltre alle singole VPN.
  String? get problem => _problem;

  /// Da che VPN passa adesso [route] (`null` = rete normale).
  VpnProfile? profileOf(List<String> route) {
    for (final t in route) {
      if (_rules[t] case final r?) return profile(r.vpn);
    }
    return profile(_everything);
  }

  bool inUse(String id) =>
      _everything == id || _rules.values.any((r) => r.vpn == id);

  VpnState stateOf(String id) => _runners[id]?.state ?? VpnState.off;
  String? problemOf(String id) => _runners[id]?.problem;

  /// La VPN messa peggio tra quelle in uso.
  VpnProfile? get worst {
    VpnProfile? out;
    for (final p in _profiles) {
      if (_runners.containsKey(p.id) &&
          (out == null || stateOf(p.id).index > stateOf(out.id).index)) {
        out = p;
      }
    }
    return out;
  }

  VpnState get state => switch (worst) {
    final p? => stateOf(p.id),
    _ => VpnState.off,
  };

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
      for (final r in data['rules'] as List? ?? const []) {
        if (VpnRule.fromJson(r) case final rule?) _rules[rule.target] = rule;
      }
      // `selected`: la prima versione, con una VPN sola per tutto.
      _everything = (data['everything'] ?? data['selected']) as String?;
      _enabled = data['enabled'] != false;
      _auto = data['auto'] != false;
    } on Object {
      _profiles.clear();
      _rules.clear();
      _everything = null;
      _problem =
          'Non riesco a leggere le impostazioni della VPN: importa di nuovo '
          'i file. Intanto si usa la rete normale';
      return;
    }
    // Chi non blocca userebbe la rete normale finché il programma non è
    // pronto: al primo download deve già esserlo.
    await _sync().timeout(const Duration(seconds: 8), onTimeout: () {});
  }

  /// Controlla e aggiunge una configurazione (il testo di un file `.conf` o
  /// `.ovpn`). Lancia [VpnLoginNeeded] se servono nome utente e password,
  /// [VpnException] se non va bene.
  Future<VpnProfile> add(
    String name,
    String config, {
    String username = '',
    String password = '',
  }) async {
    final secret = _VpnSecret(config, username, password);
    final about = await _check(secret);
    if (about['login'] == true) throw const VpnLoginNeeded();
    final id = List.generate(
      16,
      (_) => Random.secure().nextInt(16).toRadixString(16),
    ).join();
    final clean = name.trim();
    final profile = VpnProfile(
      id: id,
      name: clean.isEmpty ? 'VPN' : clean,
      endpoint: about['endpoint'] as String? ?? '',
      kind: about['kind'] as String? ?? '',
      full: about['full'] != false,
      login: username.isNotEmpty,
      country: countryOfVpn(clean, about['endpoint'] as String? ?? '') ?? '',
    );
    _problem = null;
    await _remember(profile, secret);
    _profiles.add(profile);
    _save();
    notifyListeners();
    return profile;
  }

  Future<void> _remember(VpnProfile p, _VpnSecret secret) async {
    _known[p.id] = secret;
    try {
      await _secrets.write('$_secretPrefix${p.id}', secret.encode());
    } on Object catch (e) {
      debugPrint('Portachiavi non disponibile (${e.runtimeType})');
      _problem =
          'Portachiavi non disponibile: "${p.name}" vale solo finché l\'app '
          'resta aperta';
    }
  }

  /// Nuovi nome utente e password per una configurazione che li chiede.
  Future<void> setLogin(String id, String username, String password) async {
    final p = profile(id);
    if (p == null) return;
    final _VpnSecret secret;
    try {
      secret = await _secretOf(p);
    } on VpnException catch (e) {
      _problem = e.message;
      notifyListeners();
      return;
    }
    await _remember(p, _VpnSecret(secret.config, username, password));
    await _restart(id);
  }

  Future<_VpnSecret> _secretOf(VpnProfile p) async {
    try {
      return _known[p.id] ??= _VpnSecret.decode(
        await _secrets.read('$_secretPrefix${p.id}') ??
            (throw const FormatException()),
      );
    } on Object {
      throw VpnException(
        'Le chiavi di "${p.name}" non sono nel portachiavi: importa di nuovo '
        'il file',
      );
    }
  }

  Future<Map<String, Object?>> _check(_VpnSecret secret) async {
    final Process process;
    try {
      process = await _spawn(secret, check: true);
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

  /// Toglie una configurazione e le regole che la usano.
  Future<void> remove(String id) async {
    _profiles.removeWhere((p) => p.id == id);
    _rules.removeWhere((_, r) => r.vpn == id);
    if (_everything == id) _everything = null;
    _known.remove(id);
    _testing.remove(id);
    await _changed();
    try {
      await _secrets.delete('$_secretPrefix$id');
    } on Object catch (e) {
      debugPrint('Portachiavi non disponibile (${e.runtimeType})');
    }
  }

  Future<void> setEnabled(bool on) async {
    if (on == _enabled) return;
    _enabled = on;
    await _changed();
  }

  /// La VPN di tutto ciò che non ha una regola sua (`null` = nessuna).
  Future<void> setEverything(String? id) async {
    if (id == _everything) return;
    _everything = id;
    await _changed();
  }

  void setAuto(bool on) {
    _auto = on;
    _save();
    notifyListeners();
  }

  void setCountry(String id, String country) {
    final i = _profiles.indexWhere((p) => p.id == id);
    if (i < 0) return;
    _profiles[i] = _profiles[i].copyWith(country: country);
    _save();
    notifyListeners();
  }

  Future<void> setRule(VpnRule rule) async {
    // Scegliere un gruppo o una playlist annulla ciò che si era trovato da
    // solo per i loro canali.
    if (rule.auto == null) {
      _rules.removeWhere((_, r) => r.auto?.contains(rule.target) ?? false);
    }
    _rules[rule.target] = rule;
    await _changed();
  }

  /// [target] torna a seguire il suo gruppo, la sua playlist o la scelta
  /// generale.
  Future<void> clearRule(String target) async {
    if (_rules.remove(target) != null) await _changed();
  }

  Future<void> setBlock(String id, bool block) async {
    final i = _profiles.indexWhere((p) => p.id == id);
    if (i < 0 || _profiles[i].block == block) return;
    _profiles[i] = _profiles[i].copyWith(block: block);
    _save();
    await _restart(id);
  }

  Future<void> _changed() {
    _save();
    notifyListeners();
    return _sync();
  }

  /// Riprova subito dopo un errore.
  Future<void> retry(String id) => _restart(id);

  Future<void> _restart(String id) {
    _runners.remove(id)?.stop();
    notifyListeners();
    return _sync();
  }

  /// Si collega davvero, anche se non ci passa ancora nulla. Dice com'è
  /// andata (`null` = bene).
  Future<String?> test(String id) => through(id, (problem) => problem);

  /// Collega la VPN [id] ed esegue [body] passando da lì, qualunque siano le
  /// regole. [body] riceve il problema, se non si è collegata.
  Future<T> through<T>(
    String id,
    FutureOr<T> Function(String? problem) body,
  ) async {
    _testing.add(id);
    try {
      final problem = await _connect(id);
      return await NetworkOptions.via([_only(id)], () async => body(problem));
    } finally {
      _testing.remove(id);
      await _sync();
    }
  }

  static String _only(String id) => 'v:$id';

  Future<String?> _connect(String id) async {
    await _sync();
    final runner = _runners[id];
    if (runner == null) return 'La VPN non c\'è più';
    runner.send({'connect': true});
    final limit = DateTime.now().add(const Duration(seconds: 40));
    while (DateTime.now().isBefore(limit)) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (_runners[id] != runner) return 'Prova interrotta';
      switch (runner.state) {
        case VpnState.up:
          return null;
        case VpnState.failed:
          return runner.problem ?? 'Collegamento non riuscito';
        default:
      }
    }
    return runner.problem ?? 'Il server non risponde';
  }

  /// Fa partire e ferma i programmi d'appoggio secondo le regole, e manda le
  /// regole a tutta l'app. Finisce quando ognuno è pronto o ha un problema.
  Future<void> _sync() async {
    if (_closed) return;
    bool wanted(String id) =>
        profile(id) != null &&
        (_testing.contains(id) || (_enabled && inUse(id)));
    for (final id in _runners.keys.toList()) {
      if (!wanted(id)) _runners.remove(id)?.stop();
    }
    final started = <Future<void>>[];
    for (final p in _profiles) {
      if (!wanted(p.id) || _runners.containsKey(p.id)) continue;
      final r = _runners[p.id] = _Runner(p);
      started.add(_start(r));
    }
    // Chi blocca deve bloccare già adesso.
    await _sendRoutes();
    if (started.isEmpty) return;
    notifyListeners();
    await Future.wait(started);
  }

  Future<void> _sendRoutes() {
    final routes = !_enabled && _testing.isEmpty
        ? const NetworkRoutes()
        : NetworkRoutes(
            tunnels: {
              for (final p in _profiles)
                if (_testing.contains(p.id) || _enabled && inUse(p.id))
                  p.id: NetworkTunnel(
                    proxy: _runners[p.id]?.proxy,
                    private: _runners[p.id]?.private ?? const [],
                    block: p.block,
                  ),
            },
            rules: {
              if (_enabled)
                for (final r in _rules.values) r.target: r.vpn,
              for (final id in _testing) _only(id): id,
            },
            everything: _enabled ? _everything : null,
          );
    return _applying = _applying.then((_) => _apply(routes));
  }

  Future<void> _start(_Runner r) async {
    final p = r.profile;
    void fail(String message) {
      if (r.stopped) return;
      r
        ..release()
        ..state = VpnState.failed
        ..problem = message;
      notifyListeners();
      unawaited(_sendRoutes());
    }

    if (_leakyNoProxy()) {
      return fail(
        'La variabile no_proxy di questo computer farebbe uscire alcuni canali '
        'senza VPN: toglila e riapri l\'app',
      );
    }
    final Process process;
    try {
      process = await _spawn(await _secretOf(p), block: p.block);
    } on VpnException catch (e) {
      return fail(e.message);
    } on ProcessException {
      return fail('Il componente della VPN non parte');
    }
    if (r.stopped) {
      process.kill();
      return;
    }
    r.process = process;
    final ready = Completer<void>();
    void done() {
      if (!ready.isCompleted) ready.complete();
    }

    _messages(process).listen(
      (m) {
        if (r.stopped || r.process != process) return;
        switch (m) {
          case {'event': 'ready', 'port': final int port}:
            r
              ..proxy = '127.0.0.1:$port'
              ..private = [...(m['private'] as List? ?? const []).cast()]
              ..state = VpnState.idle
              ..problem = null;
            notifyListeners();
            unawaited(_sendRoutes().whenComplete(done));
          case {'event': 'status', 'state': final String state}:
            _onStatus(
              r,
              state,
              m['problem'] as String?,
              direct: m['direct'] == true,
            );
          case {'event': 'error', 'message': final String message}:
            fail('VPN non partita: $message');
        }
      },
      onDone: () {
        done();
        if (r.stopped || r.process != process) return;
        // Caduto da solo: riparte, sempre più di rado.
        r
          ..release()
          ..state = VpnState.connecting
          ..problem = 'Il componente della VPN si è chiuso: lo riavvio';
        notifyListeners();
        unawaited(_sendRoutes());
        r.restart = Timer(
          Duration(seconds: min(30, 1 << min(5, r.failures++))),
          () => unawaited(_start(r)),
        );
      },
    );
    await ready.future;
  }

  void _onStatus(
    _Runner r,
    String name,
    String? problem, {
    required bool direct,
  }) {
    final state = switch (name) {
      'idle' => VpnState.idle,
      'up' => VpnState.up,
      'down' => VpnState.down,
      'failed' => VpnState.failed,
      // Riprova, ma intanto si sta facendo senza: va detto.
      _ when direct || problem != null => VpnState.down,
      _ => VpnState.connecting,
    };
    if (state == VpnState.up) r.failures = 0;
    if (state == r.state && problem == r.problem) return;
    r
      ..state = state
      ..problem = problem;
    notifyListeners();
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

  Future<Process> _spawn(
    _VpnSecret secret, {
    bool check = false,
    bool block = false,
  }) async {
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
      jsonEncode({
        ...secret.toJson(),
        if (check) 'check': true,
        if (block) 'block': true,
      }),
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

  void _save() {
    final text = const JsonEncoder.withIndent('  ').convert({
      'enabled': _enabled,
      'auto': _auto,
      'everything': ?_everything,
      'profiles': [for (final p in _profiles) p.toJson()],
      'rules': [for (final r in _rules.values) r.toJson()],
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

  @override
  void notifyListeners() {
    if (!_closed) super.notifyListeners();
  }

  /// Attende la fine dei salvataggi in corso (uscita, test).
  Future<void> flush() => _saving;

  /// Chiusura dell'app: le regole restano com'erano, i programmi si fermano.
  Future<void> close() async {
    _closed = true;
    for (final r in _runners.values) {
      r.stop();
    }
    _runners.clear();
    await flush();
  }
}

/// Il contenuto del portachiavi per una configurazione.
final class _VpnSecret {
  const _VpnSecret(this.config, [this.username = '', this.password = '']);

  final String config;
  final String username;
  final String password;

  Map<String, String> toJson() => {
    'config': config,
    if (username.isNotEmpty) 'username': username,
    if (password.isNotEmpty) 'password': password,
  };

  String encode() => jsonEncode(toJson());

  /// Senza JSON è della prima versione: solo il testo del file.
  static _VpnSecret decode(String text) {
    if (!text.startsWith('{')) return _VpnSecret(text);
    final m = jsonDecode(text) as Map;
    return _VpnSecret(
      m['config'] as String,
      m['username'] as String? ?? '',
      m['password'] as String? ?? '',
    );
  }
}

/// Il programma d'appoggio di una configurazione.
final class _Runner {
  _Runner(this.profile);

  final VpnProfile profile;
  Process? process;
  Timer? restart;
  int failures = 0;
  bool stopped = false;
  String? proxy;
  List<String> private = const [];
  VpnState state = VpnState.connecting;
  String? problem;

  void send(Map<String, Object?> command) {
    try {
      process?.stdin.writeln(jsonEncode(command));
    } on Object {
      // Già chiuso: se ne accorge chi ascolta le sue uscite.
    }
  }

  /// Il programma non c'è più, o non serve più.
  void release() {
    restart?.cancel();
    restart = null;
    process?.kill();
    process = null;
    proxy = null;
  }

  void stop() {
    stopped = true;
    release();
  }
}
