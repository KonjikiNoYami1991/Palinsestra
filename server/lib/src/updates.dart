// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:storage_core/language.dart';

/// Where the installed server comes from: the scripts write it in
/// `install.json`, next to the program.
final class ServerInstall {
  const ServerInstall({
    required this.commit,
    required this.date,
    required this.kind,
    this.command,
    this.version,
    this.fromSource = false,
  });

  final String commit;
  final DateTime date;

  /// `linux` (systemd, in an LXC container too) or `docker`.
  final String kind;

  /// The command that updates by hand.
  final String? command;

  /// Number of the release, when it comes from a ready-made package.
  final String? version;

  /// Whoever installed it asked to build it (`--build`): it follows the latest
  /// code, not the releases.
  final bool fromSource;

  /// `null` if the file is missing or damaged: the server does not know which
  /// version it is.
  static ServerInstall? read(File file) {
    try {
      if (jsonDecode(file.readAsStringSync())
          case {
                'commit': final String commit,
                'date': final String text,
                'kind': final String kind,
              } &&
              final all
          when RegExp(r'^[0-9a-f]{40,64}$').hasMatch(commit)) {
        final date = DateTime.tryParse(text);
        if (date == null) return null;
        return ServerInstall(
          commit: commit,
          date: date,
          kind: kind,
          command: all['command'] is String ? all['command'] as String : null,
          version: all['version'] is String ? all['version'] as String : null,
          fromSource: all['source'] == 'build',
        );
      }
    } on Object {
      // As if it were not there.
    }
    return null;
  }
}

/// Updates of the server: which version it is, whether there is a new one and,
/// where possible, the request to install it.
///
/// The server does not have the permissions to update itself and does not take
/// them: it only leaves an empty file, [request]. systemd sees it, and starts
/// as administrator always and only the install script
/// (`palinsestra-update.service`). The script reports how far it has got in
/// [jobDir], which the server can only read.
final class ServerUpdates {
  ServerUpdates({
    required this.install,
    required this.request,
    required this.jobDir,
    required this.hours,
    required this.log,
    Future<Object?> Function(Uri uri)? fetch,
  }) : _fetch = fetch ?? _github;

  /// The project on GitHub, public: it can be read without logging in.
  static const repository = 'KonjikiNoYami1991/Palinsestra';

  /// The parts of the repository that end up in the server.
  static const parts = [
    'server',
    'packages',
    'vpn',
    'install',
    'sidecar/wltv_resolver',
  ];

  final ServerInstall? install;
  final File request;
  final Directory jobDir;

  /// Every how many hours to check by itself (zero = never).
  final int Function() hours;
  final void Function(String message) log;
  final Future<Object?> Function(Uri uri) _fetch;

  /// The ready-made server of a release for this processor.
  static final package =
      'palinsestra-server-linux-'
      '${Abi.current() == Abi.linuxArm64 ? 'arm64' : 'x64'}.tar.gz';

  /// `unknown`, `checking`, `current`, `available`, `failed`.
  String stage = 'unknown';

  /// What changed, most recent first.
  List<String> changes = const [];
  DateTime? latest;

  /// Number of the new release; `null` if what is new is only on `main`.
  String? newVersion;
  DateTime? checkedAt;
  String? problem;

  Timer? _timer;
  DateTime? _asked;

  /// The "Update now" button only works where the script has prepared systemd.
  bool get canRun => install?.kind == 'linux' && jobDir.existsSync();

  void start() => _schedule(const Duration(seconds: 40));

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, () async {
      if (hours() > 0) await check(quiet: true);
      _schedule(Duration(hours: hours() > 0 ? hours() : 6));
    });
  }

  void close() => _timer?.cancel();

  /// Asks GitHub for a release newer than the installed version, or what has
  /// changed on `main` for whoever builds the server. With [quiet] an
  /// error (for example without a network) is not shown.
  Future<void> check({bool quiet = false}) async {
    final from = install;
    if (from == null || stage == 'checking') return;
    final before = stage;
    stage = 'checking';
    try {
      final release = from.fromSource ? null : await _release(from);
      final found = <String, (DateTime, String)>{};
      for (final part in [if (from.fromSource || release != null) ...parts]) {
        final list = await _fetch(
          Uri.https('api.github.com', '/repos/$repository/commits', {
            'sha': release?.$1 ?? 'main',
            'path': part,
            'since': from.date
                .toUtc()
                .add(const Duration(seconds: 1))
                .toIso8601String(),
            'per_page': '30',
          }),
        );
        for (final item in list! as List<Object?>) {
          if (item
              case {
                'sha': final String sha,
                'commit': {
                  'message': final String message,
                  'committer': {'date': final String date},
                },
              }
              when sha != from.commit) {
            // Merges say nothing to the reader.
            if (item['parents'] case final List<Object?> p when p.length > 1) {
              continue;
            }
            final at = DateTime.tryParse(date);
            if (at == null) continue;
            found[sha] = (at, const LineSplitter().convert(message).first);
          }
        }
      }
      final sorted = found.values.toList()
        ..sort((a, b) => b.$1.compareTo(a.$1));
      changes = [for (final (_, title) in sorted) title];
      latest = release?.$2 ?? sorted.firstOrNull?.$1;
      newVersion = release?.$1.replaceFirst('v', '');
      checkedAt = DateTime.now();
      problem = null;
      stage = release == null && sorted.isEmpty ? 'current' : 'available';
    } on Object catch (e) {
      log(
        tr(
          'Updates: check failed (${e.runtimeType})',
          'Aggiornamenti: controllo non riuscito (${e.runtimeType})',
        ),
      );
      if (quiet) {
        stage = before;
        return;
      }
      problem = tr(
        'Cannot ask GitHub if there is a new version: check that the server '
            'reaches the internet and try again in a while.',
        'Non riesco a chiedere a GitHub se c\'è una versione nuova: '
            'controlla che il server arrivi a internet e riprova tra un po\'.',
      );
      stage = 'failed';
    }
  }

  /// Tag and date of the latest release, if it is newer than [from] and has a
  /// server for this computer.
  Future<(String, DateTime)?> _release(ServerInstall from) async {
    final release = await _fetch(
      Uri.https('api.github.com', '/repos/$repository/releases/latest'),
    );
    if (release case {
      'tag_name': final String tag,
      // The date of the commit, like the one in `install.json`.
      'created_at': final String date,
      'assets': final List<Object?> assets,
    }) {
      final at = DateTime.tryParse(date);
      final ready = assets.any((a) => a is Map && a['name'] == package);
      if (at != null && ready && at.isAfter(from.date)) return (tag, at);
      return null;
    }
    throw const FormatException('release');
  }

  /// How far the update requested from the page has got.
  Map<String, Object?>? get job {
    final state = File('${jobDir.path}/state');
    String? step;
    DateTime? at;
    try {
      step = state.readAsStringSync().trim();
      at = state.lastModifiedSync();
    } on FileSystemException {
      // Never done from here.
    }
    if (request.existsSync()) {
      final asked = _asked ?? request.lastModifiedSync();
      if (DateTime.now().difference(asked) < const Duration(seconds: 30)) {
        return {'step': 'asked'};
      }
      // Nobody picked it up: systemd was not prepared, or is stopped.
      try {
        request.deleteSync();
      } on FileSystemException {
        // It stays there: nothing changes.
      }
      return {'step': 'ignored'};
    }
    if (step == null || step.isEmpty || step.length > 20) return null;
    return {
      'step': step,
      'at': at?.toUtc().toIso8601String(),
      if (step == 'failed') 'error': _lastError(),
    };
  }

  bool get running => switch (job?['step']) {
    null || 'done' || 'failed' || 'ignored' => false,
    _ => true,
  };

  /// Requests the update. The caller has already checked that it is the right
  /// moment (no recording under way).
  void ask() {
    request.writeAsStringSync('');
    _asked = DateTime.now();
    log(
      tr(
        'Update requested from the administration page',
        'Aggiornamento chiesto dalla pagina di amministrazione',
      ),
    );
  }

  /// The line in which the script explains why it stopped.
  String? _lastError() {
    try {
      final lines = const LineSplitter().convert(
        utf8.decode(
          File('${jobDir.path}/log.txt').readAsBytesSync(),
          allowMalformed: true,
        ),
      );
      return lines.lastWhere((l) => l.startsWith('✗ ')).substring(2);
    } on Object {
      return null;
    }
  }

  Map<String, Object?> toJson() => {
    'known': install != null,
    if (install case final i?) ...{
      'commit': i.commit.substring(0, 7),
      'date': i.date.toUtc().toIso8601String(),
      'kind': i.kind,
      'command': i.command,
      'version': i.version,
    },
    'stage': stage,
    'changes': changes.take(30).toList(),
    'newVersion': newVersion,
    'latest': latest?.toUtc().toIso8601String(),
    'checkedAt': checkedAt?.toUtc().toIso8601String(),
    'problem': problem,
    'canRun': canRun,
    'job': job,
  };

  static Future<Object?> _github(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..findProxy = HttpClient.findProxyFromEnvironment
      ..userAgent = 'Palinsestra-Server';
    try {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 30));
      final text = await utf8.decodeStream(res);
      if (res.statusCode != HttpStatus.ok) {
        throw HttpException('GitHub ${res.statusCode}', uri: uri);
      }
      return jsonDecode(text);
    } finally {
      client.close(force: true);
    }
  }
}
