// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:library_core/library_core.dart' show SecretStore, countryOfVpn;
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

/// An imported configuration (WireGuard or OpenVPN), without the keys.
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

  /// Server it connects to (`host:port`).
  final String endpoint;

  /// `wireguard` or `openvpn`.
  final String kind;

  /// Carries the whole Internet, or only some networks.
  final bool full;

  /// Wants user name and password.
  final bool login;

  /// If it drops it stops what must go through it, instead of using the normal
  /// network.
  final bool block;

  /// Country it exits from (lower-case ISO code); empty = unknown.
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

/// Which way a channel, group or playlist goes ([target] is a `RouteTarget`
/// name).
final class VpnRule {
  const VpnRule({
    required this.target,
    required this.label,
    this.vpn,
    this.auto,
  });

  final String target;

  /// Name to show: the channel may no longer be in any playlist.
  final String label;

  /// Id of the configuration; `null` = always the normal network.
  final String? vpn;

  /// Found by itself because of a block by country: the channel's targets, most
  /// specific first (`null` = chosen by the user, who always wins).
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

/// From least to most serious: the state of all of them together is the worst.
///
/// [idle] = ready, connects when needed; [connecting] also applies after a
/// drop, while restarting; [down] = the server no longer answers; [failed] =
/// the user is needed.
enum VpnState { off, idle, up, connecting, down, failed }

/// Error to show as it is (never with the keys).
base class VpnException implements Exception {
  const VpnException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The configuration is good but wants user name and password.
final class VpnLoginNeeded extends VpnException {
  VpnLoginNeeded()
    : super(
        tr(
          'The user name and password of the VPN are needed',
          'Servono nome utente e password della VPN',
        ),
      );
}

/// The app's VPNs: it imports the configuration files and decides what goes
/// through which. It only applies to Palinsestra, not to the rest of the
/// computer.
///
/// Each VPN in use has a separate program (`vpn/`, in Go), without
/// administrator permissions: it opens a proxy on 127.0.0.1, connects at the
/// first request and disconnects when no longer needed. The rules reach the
/// rest of the app as [NetworkRoutes].
///
/// The full configurations are in the keychain and reach the program through
/// its input; `vpn.json` only has names, servers and rules.
///
/// Without Flutter: the same in the app and in the server. Whoever wants to
/// know when something changes overrides [notifyListeners].
class VpnService {
  /// [apply] takes the rules to all isolates. [start] must be called before
  /// use.
  VpnService(
    this._file, {
    required this._secrets,
    required this._apply,
    String? helper,
    Map<String, String>? environment,
    this.log,
  }) : _helper = helper ?? findHelper(),
       _environment = environment ?? Platform.environment;

  /// Messages for whoever develops or administers, never with secrets.
  final void Function(String message)? log;

  /// Reads the saved state and prepares the VPNs in use: it must be awaited
  /// before any download.
  Future<void> start() async {
    await open();
    await ready;
  }

  /// Reads the saved state, without the keychain: from here on what goes
  /// through a VPN stays closed until [ready].
  Future<void> open() => _load();

  /// The VPNs in use can be used, or have been waited for long enough. Whoever
  /// asks first starts them: the keychain may stop everything until the user
  /// answers.
  late final Future<void> ready = _prepare();
  bool _waiting = false;

  Future<void> _prepare() async {
    if (!_waiting) return;
    await _sync().timeout(const Duration(seconds: 8), onTimeout: () {});
    _waiting = false;
    if (!_closed) await _sendRoutes();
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
  bool _auto = false;
  String? _problem;

  /// Secrets of this session: the keychain may not be there.
  final _known = <String, _VpnSecret>{};
  final _runners = <String, _Runner>{};

  /// Configurations being tested, even if nothing goes through them, and how
  /// many tests are running on each: the last one that ends turns it off.
  final _testing = <String, int>{};
  bool _closed = false;
  Future<void> _saving = Future.value();
  Future<void> _applying = Future.value();

  List<VpnProfile> get profiles => List.unmodifiable(_profiles);
  VpnProfile? profile(String? id) =>
      _profiles.where((p) => p.id == id).firstOrNull;

  /// Master switch: when off everything goes through the normal network, and
  /// the choices stay for next time.
  bool get enabled => _enabled;

  /// If a channel is not available from the country one is in, it tries the
  /// imported VPNs. Off by default: whoever is entitled to the channel turns it
  /// on.
  bool get auto => _auto;

  /// A rule found by itself, to tell the user.
  void foundRule(VpnRule rule) {}

  /// The user has already decided which way [route] goes.
  bool decided(List<String> route) =>
      _everything != null || route.any(_rules.containsKey);

  /// Rules, in the order they were given.
  Iterable<VpnRule> get rules => _rules.values;
  VpnRule? rule(String target) => _rules[target];

  /// Id of the VPN of everything that has no rule (`null` = none).
  String? get everything => _everything;

  /// What is wrong, besides the single VPNs.
  String? get problem => _problem;

  /// Which VPN [route] goes through now (`null` = normal network).
  VpnProfile? profileOf(List<String> route) {
    for (final t in route) {
      if (_rules[t] case final r?) return profile(r.vpn);
    }
    return profile(_everything);
  }

  /// The choice that decides which way [route] goes (`null` = the general one).
  VpnRule? reasonOf(List<String> route) {
    for (final t in route) {
      if (_rules[t] case final r?) return r;
    }
    return null;
  }

  bool inUse(String id) =>
      _everything == id || _rules.values.any((r) => r.vpn == id);

  VpnState stateOf(String id) => _runners[id]?.state ?? VpnState.off;
  String? problemOf(String id) => _runners[id]?.problem;

  /// The VPN in worst shape among those in use.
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

  /// The support program is installed.
  bool get available => _helper != null;

  /// The program is next to the app; in development, in `vpn/`. On macOS it is
  /// among the app's resources.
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
      // `selected`: the first version, with a single VPN for everything.
      _everything = (data['everything'] ?? data['selected']) as String?;
      _enabled = data['enabled'] != false;
      _auto = data['auto'] == true;
    } on Object {
      _profiles.clear();
      _rules.clear();
      _everything = null;
      _problem = tr(
        'Cannot read the VPN settings: import the files again. Meanwhile '
            'the normal network is used',
        'Non riesco a leggere le impostazioni della VPN: importa di nuovo '
            'i file. Intanto si usa la rete normale',
      );
      return;
    }
    // Whoever does not block would use the normal network until the program is
    // ready: for the first moments everyone blocks.
    _waiting = true;
    await _sendRoutes();
  }

  /// Checks and adds a configuration (the text of a `.conf` or `.ovpn` file).
  /// Throws [VpnLoginNeeded] if user name and password are needed,
  /// [VpnException] if it is no good.
  Future<VpnProfile> add(
    String name,
    String config, {
    String username = '',
    String password = '',
  }) async {
    final secret = _VpnSecret(config, username, password);
    final about = await _check(secret);
    if (about['login'] == true) throw VpnLoginNeeded();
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
      log?.call(
        tr(
          'Keychain not available (${e.runtimeType})',
          'Portachiavi non disponibile (${e.runtimeType})',
        ),
      );
      _problem = tr(
        'Keychain not available: “${p.name}” lasts only while Palinsestra '
            'stays open',
        'Portachiavi non disponibile: "${p.name}" vale solo finché '
            'Palinsestra resta aperto',
      );
    }
  }

  /// New user name and password for a configuration that asks for them.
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
        tr(
          'The keys of “${p.name}” are not in the keychain: import the file '
              'again',
          'Le chiavi di "${p.name}" non sono nel portachiavi: importa di nuovo '
              'il file',
        ),
      );
    }
  }

  Future<Map<String, Object?>> _check(_VpnSecret secret) async {
    final Process process;
    try {
      process = await _spawn(secret, check: true);
    } on ProcessException {
      throw VpnException(
        tr(
          'The VPN component does not start',
          'Il componente della VPN non parte',
        ),
      );
    }
    try {
      await for (final m in _messages(process)) {
        switch (m) {
          case {'event': 'checked'}:
            return m;
          case {'event': 'error', 'message': final String message}:
            throw VpnException(
              tr(
                'Invalid configuration: $message',
                'Configurazione non valida: $message',
              ),
            );
        }
      }
    } finally {
      process.kill();
    }
    throw VpnException(
      tr(
        'The VPN component does not answer',
        'Il componente della VPN non risponde',
      ),
    );
  }

  /// Removes a configuration and the rules that use it.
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
      log?.call(
        tr(
          'Keychain not available (${e.runtimeType})',
          'Portachiavi non disponibile (${e.runtimeType})',
        ),
      );
    }
  }

  Future<void> setEnabled(bool on) async {
    if (on == _enabled) return;
    _enabled = on;
    await _changed();
  }

  /// The VPN of everything that has no rule of its own (`null` = none).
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

  Future<void> setRule(VpnRule rule) => setRules([rule]);

  /// Several choices at once: the connections are dropped only once.
  Future<void> setRules(Iterable<VpnRule> rules) async {
    if (rules.isEmpty) return;
    rules.forEach(_put);
    await _changed();
  }

  /// The choice for [route] from its level [at] on, which is called [label].
  ///
  /// With [only] it means "just this one": with a VPN, the wider choices
  /// (group, playlist) that use one are dropped; without, the choice made here
  /// is removed, and the normal network is imposed only if a wider one would
  /// still send it through a VPN.
  Future<void> choose(
    List<String> route,
    int at,
    String label,
    String? vpn, {
    bool only = false,
  }) => chooseAll([(route, at, label)], vpn, only: only);

  /// [choose] for many: the connections are dropped only once.
  Future<void> chooseAll(
    Iterable<(List<String> route, int at, String label)> what,
    String? vpn, {
    bool only = false,
  }) async {
    for (final (route, at, label) in what) {
      _choose(route, at, label, vpn, only: only);
    }
    await _changed();
  }

  void _choose(
    List<String> route,
    int at,
    String label,
    String? vpn, {
    required bool only,
  }) {
    final target = route[at], wider = route.sublist(at + 1);
    if (only && vpn != null) {
      wider
          .where((t) => _rules[t]?.vpn != null)
          .toList()
          .forEach(_rules.remove);
    }
    if (only && vpn == null && profileOf(wider) == null) {
      _rules.remove(target);
    } else {
      _put(VpnRule(target: target, label: label, vpn: vpn));
    }
  }

  void _put(VpnRule rule) {
    // Choosing a group or a playlist cancels what had been found by itself for
    // their channels.
    if (rule.auto == null) {
      _rules.removeWhere((_, r) => r.auto?.contains(rule.target) ?? false);
    }
    _rules[rule.target] = rule;
  }

  /// [target] goes back to following its group, its playlist or the general
  /// choice.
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

  /// Tries again right after an error.
  Future<void> retry(String id) => _restart(id);

  Future<void> _restart(String id) {
    _runners.remove(id)?.stop();
    notifyListeners();
    return _sync();
  }

  /// Really connects, even if nothing goes through it yet. Says how it went
  /// (`null` = well).
  Future<String?> test(String id) => through(id, (problem) => problem);

  /// Connects VPN [id] and runs [body] through it, whatever the rules are.
  /// [body] receives the problem, if it did not connect.
  Future<T> through<T>(
    String id,
    FutureOr<T> Function(String? problem) body,
  ) async {
    _testing.update(id, (n) => n + 1, ifAbsent: () => 1);
    try {
      final problem = await _connect(id);
      return await NetworkOptions.via([_only(id)], () async => body(problem));
    } finally {
      // Removed meanwhile: nothing left to count.
      if (_testing[id] case final n?) {
        n > 1 ? _testing[id] = n - 1 : _testing.remove(id);
      }
      await _sync();
    }
  }

  /// Disconnects right away; at the next use it connects again.
  void disconnect(String id) => _runners[id]?.send({'connect': false});

  static String _only(String id) => 'v:$id';

  Future<String?> _connect(String id) async {
    await _sync();
    final runner = _runners[id];
    if (runner == null) {
      return tr('The VPN is no longer there', 'La VPN non c\'è più');
    }
    runner.send({'connect': true});
    final limit = DateTime.now().add(const Duration(seconds: 40));
    while (DateTime.now().isBefore(limit)) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (_runners[id] != runner) {
        return tr('Test interrupted', 'Prova interrotta');
      }
      switch (runner.state) {
        case VpnState.up:
          return null;
        case VpnState.failed:
          return runner.problem ??
              tr('Connection failed', 'Collegamento non riuscito');
        default:
      }
    }
    return runner.problem ??
        tr('The server does not answer', 'Il server non risponde');
  }

  /// Starts and stops the support programs according to the rules, and sends
  /// the rules to the whole app. It ends when each one is ready or has a
  /// problem.
  Future<void> _sync() async {
    if (_closed) return;
    bool wanted(String id) =>
        profile(id) != null &&
        (_testing.containsKey(id) || (_enabled && inUse(id)));
    for (final id in _runners.keys.toList()) {
      if (!wanted(id)) _runners.remove(id)?.stop();
    }
    final started = <Future<void>>[];
    for (final p in _profiles) {
      if (!wanted(p.id) || _runners.containsKey(p.id)) continue;
      final r = _runners[p.id] = _Runner(p);
      started.add(_start(r));
    }
    // Whoever blocks must block right now.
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
                if (_testing.containsKey(p.id) || _enabled && inUse(p.id))
                  p.id: NetworkTunnel(
                    proxy: _runners[p.id]?.proxy,
                    private: _runners[p.id]?.private ?? const [],
                    block: p.block || _waiting,
                  ),
            },
            rules: {
              if (_enabled)
                for (final r in _rules.values) r.target: r.vpn,
              for (final id in _testing.keys) _only(id): id,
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
        tr(
          'The no_proxy variable of this computer would let some channels '
              'out without the VPN: remove it and reopen the app',
          'La variabile no_proxy di questo computer farebbe uscire alcuni canali '
              'senza VPN: toglila e riapri l\'app',
        ),
      );
    }
    final Process process;
    try {
      process = await _spawn(await _secretOf(p), block: p.block);
    } on VpnException catch (e) {
      return fail(e.message);
    } on ProcessException {
      return fail(
        tr(
          'The VPN component does not start',
          'Il componente della VPN non parte',
        ),
      );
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
            fail(tr('VPN not started: $message', 'VPN non partita: $message'));
        }
      },
      onDone: () {
        done();
        if (r.stopped || r.process != process) return;
        // Dropped by itself: it restarts, less and less often.
        r
          ..release()
          ..state = VpnState.connecting
          ..problem = tr(
            'The VPN component closed: restarting it',
            'Il componente della VPN si è chiuso: lo riavvio',
          );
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
      // It retries, but meanwhile it is doing without: that must be said.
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

  /// libmpv skips the proxy for the names in `no_proxy`, and there is no way to
  /// tell it not to: it is fine only if they are home addresses.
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
      throw VpnException(
        tr('The VPN component is missing', 'Manca il componente della VPN'),
      );
    }
    final process = await Process.start(
      helper,
      const [],
      environment: {'PALINSESTRA_LANG': language},
    );
    process.stdin.done.ignore();
    unawaited(process.stderr.drain<void>().catchError((Object _) {}));
    // Through its input: other programs can see the command line too. It stays
    // open: if the app closes, even badly, the tunnel closes too.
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
        // It holds for this session anyway.
      }
    });
  }

  bool get closed => _closed;

  /// Something has changed: state, rules or configurations.
  void notifyListeners() {}

  /// Waits for the saves in progress to finish (exit, tests).
  Future<void> flush() => _saving;

  /// App closing: the rules stay as they were, the programs stop.
  Future<void> close() async {
    _closed = true;
    for (final r in _runners.values) {
      r.stop();
    }
    _runners.clear();
    await flush();
  }
}

/// The keychain content for a configuration.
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

  /// Without JSON it is from the first version: only the text of the file.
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

/// The support program of a configuration.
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
      // Already closed: whoever listens to its outputs notices.
    }
  }

  /// The program is gone, or is no longer needed.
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
