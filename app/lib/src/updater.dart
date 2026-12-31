// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:storage_core/language.dart';

import 'settings.dart';

/// How far the update has got.
enum UpdateStage {
  /// Not checked yet.
  unknown,
  checking,
  current,
  available,

  /// The script downloads and compiles; the app stays open.
  building,

  /// Compiled: it takes the place of this one on closing.
  ready,
  failed,
}

/// Where the installed copy comes from: `install/app.sh` (or `app.ps1`) writes
/// it in `install.json`, inside the app's folder.
final class InstallOrigin {
  const InstallOrigin({required this.source, required this.commit, this.date});

  /// The clone it was compiled from.
  final String source;
  final String commit;
  final DateTime? date;

  /// `null` if the copy does not come from a clone (ZIP, development, phones).
  static InstallOrigin? find({String? executable}) {
    final dir = File(executable ?? Platform.resolvedExecutable).parent;
    final file = File(
      Platform.isMacOS
          ? '${dir.parent.path}/Resources/install.json'
          : '${dir.path}${Platform.pathSeparator}install.json',
    );
    try {
      if (jsonDecode(file.readAsStringSync())
          case {
            'source': final String source,
            'commit': final String commit,
            'date': final String date,
          }
          when RegExp(r'^[0-9a-f]{40,64}$').hasMatch(commit)) {
        return InstallOrigin(
          source: source,
          commit: commit,
          date: DateTime.tryParse(date),
        );
      }
    } on Object {
      // Missing or broken: no updates from the app.
    }
    return null;
  }
}

/// App updates: it notices new versions and installs them with the same script
/// used for installing, compiling them on this computer.
///
/// It compiles while the app is open; the replacement happens when it closes,
/// so no viewing or recording is interrupted. If something fails the previous
/// version stays.
class AppUpdater extends ChangeNotifier {
  AppUpdater({
    required this.origin,
    required this.settings,
    required this.folder,
    required this.quit,
    this.run = Process.run,
    this.start = Process.start,
    this.poll = const Duration(seconds: 1),
  });

  static const firstCheck = Duration(seconds: 30);
  static const interval = Duration(hours: 6);

  /// The parts of the repository that end up in the app: a change to the guides
  /// alone is not worth a compilation.
  static const _parts = [
    'app/lib',
    'app/assets',
    'app/linux',
    'app/macos',
    'app/windows',
    'app/pubspec.lock',
    'packages/*/lib/*',
    'sidecar/wltv_resolver/wltv_resolver',
    'third_party',
    'vpn',
  ];

  final InstallOrigin origin;
  final AppSettings settings;

  /// Working folder: the script's state and messages.
  final Directory folder;

  /// Closes the app in an orderly way. If it returns, the user chose to stay.
  final Future<void> Function() quit;

  final Future<ProcessResult> Function(
    String,
    List<String>, {
    Map<String, String>? environment,
  })
  run;
  final Future<Process> Function(
    String,
    List<String>, {
    String? workingDirectory,
    Map<String, String>? environment,
  })
  start;
  final Duration poll;

  UpdateStage _stage = UpdateStage.unknown;
  UpdateStage get stage => _stage;

  /// What changed, most recent first.
  List<String> changes = const [];

  /// When the new version is from, if known.
  DateTime? latest;

  /// Last successful check.
  DateTime? checkedAt;

  /// Which step the script is at while [stage] is [UpdateStage.building]:
  /// `null` (download), `tools`, `build`.
  String? step;

  /// Since when the script has been working.
  DateTime? buildingSince;

  /// What did not work, if [stage] is [UpdateStage.failed].
  String? problem;

  /// There is something to point out: a dot on the toolbar button.
  bool get wantsAttention =>
      _stage == UpdateStage.available ||
      _stage == UpdateStage.ready ||
      _stage == UpdateStage.failed;

  /// The notice was closed: it comes back at the next start.
  bool dismissed = false;

  /// The app has just restarted updated.
  bool justUpdated = false;

  Timer? _timer;
  Timer? _poller;
  bool _disposed = false;

  File _file(String name) =>
      File('${folder.path}${Platform.pathSeparator}$name');

  /// The command to run by hand when it does not work from the app.
  String get command => Platform.isWindows
      ? 'powershell -ExecutionPolicy Bypass -File '
            '"${origin.source}\\install\\app.ps1" -Update'
      : '"${origin.source}/install/app.sh" --update';

  /// Reads the outcome of the last update and starts the periodic checks.
  void begin() {
    try {
      final state = _file('state');
      if (state.existsSync()) {
        final last = state.readAsStringSync();
        state.deleteSync();
        justUpdated = last == 'done';
        if (last == 'failed') _fail(_lastError());
      }
    } on FileSystemException {
      // Just one piece of information less.
    }
    _schedule(firstCheck);
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, () async {
      if (settings.checkUpdates) await check(quiet: true);
      if (!_disposed) _schedule(interval);
    });
  }

  void _to(UpdateStage stage) {
    if (_disposed) return;
    _stage = stage;
    notifyListeners();
  }

  void _fail(String text) {
    problem = text;
    dismissed = false;
    _to(UpdateStage.failed);
  }

  /// An app opened from the Finder or the menu does not have the terminal's
  /// PATH.
  static String get _path => [
    ?Platform.environment['PATH'],
    if (Platform.isMacOS) ...['/opt/homebrew/bin', '/usr/local/bin'],
  ].join(Platform.isWindows ? ';' : ':');

  /// Checks whether there is a new version. With [quiet] an error (for example
  /// without network) is not shown: it is retried later.
  Future<void> check({bool quiet = false}) async {
    if (_stage
        case UpdateStage.checking ||
            UpdateStage.building ||
            UpdateStage.ready) {
      return;
    }
    final before = _stage;
    _to(UpdateStage.checking);
    // Never windows asking for credentials: only the login already saved
    // counts.
    final environment = {
      'PATH': _path,
      'GIT_TERMINAL_PROMPT': '0',
      'GIT_ASKPASS': '',
      'GCM_INTERACTIVE': 'never',
    };
    Future<ProcessResult> git(List<String> args) => run('git', [
      '-C',
      origin.source,
      ...args,
    ], environment: environment).timeout(const Duration(minutes: 2));
    try {
      final access = await _githubLogin(environment);
      final fetched = await git([...access, 'fetch', '--quiet']);
      if (fetched.exitCode != 0) {
        throw _UpdateProblem(
          tr(
            'Cannot check: verify the network and the access to GitHub.',
            'Non riesco a controllare: verifica la rete e l\'accesso a GitHub.',
          ),
        );
      }
      // If the published history has been rewritten, the installed copy no
      // longer has ancestors in common with the new one: the date is used,
      // otherwise every change ever made would look like news.
      final known = await git([
        'merge-base',
        '--is-ancestor',
        origin.commit,
        '@{upstream}',
      ]);
      final since = origin.date?.toUtc().add(const Duration(seconds: 1));
      final log = await git([
        'log',
        '--no-merges',
        '--format=%s',
        if (known.exitCode == 1 && since != null) ...[
          '--since=${since.toIso8601String()}',
          '@{upstream}',
        ] else
          '${origin.commit}..@{upstream}',
        '--',
        ..._parts,
      ]);
      if (log.exitCode != 0) {
        throw _UpdateProblem(
          tr(
            'The folder ${origin.source} no longer matches this copy.',
            'La cartella ${origin.source} non corrisponde più a questa copia.',
          ),
        );
      }
      final found = const LineSplitter()
          .convert('${log.stdout}')
          .where((l) => l.trim().isNotEmpty)
          .toList();
      if (!listEquals(found, changes)) dismissed = false;
      changes = found;
      final last = await git(['log', '-1', '--format=%cI', '@{upstream}']);
      latest = last.exitCode == 0
          ? DateTime.tryParse('${last.stdout}'.trim())
          : null;
      checkedAt = DateTime.now();
      problem = null;
      _to(found.isEmpty ? UpdateStage.current : UpdateStage.available);
    } on Object catch (e) {
      if (quiet) return _to(before);
      _fail(switch (e) {
        _UpdateProblem(:final text) => text,
        ProcessException() => tr(
          'Git is needed, and it was not found.',
          'Serve Git, e non lo trovo.',
        ),
        TimeoutException() => tr(
          'GitHub does not answer: try again later.',
          'GitHub non risponde: riprova più tardi.',
        ),
        _ => tr('Check failed.', 'Controllo non riuscito.'),
      });
    }
  }

  /// The login of the GitHub program, if present; otherwise git's.
  Future<List<String>> _githubLogin(Map<String, String> environment) async {
    try {
      final status = await run('gh', [
        'auth',
        'status',
        '--hostname',
        'github.com',
      ], environment: environment).timeout(const Duration(seconds: 30));
      if (status.exitCode == 0) {
        return const [
          '-c',
          'credential.https://github.com.helper=',
          '-c',
          'credential.https://github.com.helper=!gh auth git-credential',
        ];
      }
    } on Object {
      // gh is not there.
    }
    return const [];
  }

  /// Downloads and compiles the new version, without closing the app.
  Future<void> install() async {
    if (_stage != UpdateStage.available && _stage != UpdateStage.failed) return;
    problem = null;
    dismissed = false;
    step = null;
    buildingSince = DateTime.now();
    _to(UpdateStage.building);
    try {
      if (folder.existsSync()) folder.deleteSync(recursive: true);
      folder.createSync(recursive: true);
      final environment = {
        'PATH': _path,
        'PALINSESTRA_LANG': language,
        'PALINSESTRA_UPDATE_DIR': folder.path,
        'PALINSESTRA_UPDATE_PID': '$pid',
        // Paths go through here, so spaces and accents cause no trouble.
        'PALINSESTRA_UPDATE_SCRIPT': Platform.isWindows
            ? '${origin.source}\\install\\app.ps1'
            : '${origin.source}/install/app.sh',
      };
      // Messages in a file and not in a pipe: the script goes on even after the
      // app closes.
      final Process script;
      if (Platform.isWindows) {
        _file('update.cmd').writeAsStringSync(
          '@powershell.exe -NoProfile -ExecutionPolicy Bypass '
          '-File "%PALINSESTRA_UPDATE_SCRIPT%" -Update '
          '< nul > "%PALINSESTRA_UPDATE_DIR%\\log.txt" 2>&1\r\n',
        );
        script = await start(
          'cmd.exe',
          ['/d', '/c', 'update.cmd'],
          workingDirectory: folder.path,
          environment: environment,
        );
      } else {
        script = await start(
          '/bin/sh',
          [
            '-c',
            'trap "" HUP; exec bash "\$PALINSESTRA_UPDATE_SCRIPT" --update '
                '</dev/null >"\$PALINSESTRA_UPDATE_DIR/log.txt" 2>&1',
          ],
          workingDirectory: folder.path,
          environment: environment,
        );
      }
      unawaited(script.stdout.drain<void>().catchError((_) {}));
      unawaited(script.stderr.drain<void>().catchError((_) {}));
      _poller = Timer.periodic(poll, (_) => _look());
      unawaited(
        script.exitCode.then((_) {
          // As long as the app is open the script waits: if it has ended, it
          // failed.
          _poller?.cancel();
          if (!_disposed) _fail(_lastError());
        }),
      );
    } on Object catch (e) {
      debugPrint(tr('Update not started: $e', 'Aggiornamento non avviato: $e'));
      _fail(
        tr(
          'Cannot start the update.',
          'Non riesco ad avviare l\'aggiornamento.',
        ),
      );
    }
  }

  void _look() {
    try {
      final now = _file('state').readAsStringSync();
      if (now != 'ready') {
        if (now != step && now.length < 20) {
          step = now;
          notifyListeners();
        }
        return;
      }
    } on FileSystemException {
      return; // Not written yet.
    }
    _poller?.cancel();
    dismissed = false;
    _to(UpdateStage.ready);
  }

  /// The line in which the script explains why it stopped.
  String _lastError() {
    try {
      final lines = const LineSplitter().convert(
        utf8.decode(_file('log.txt').readAsBytesSync(), allowMalformed: true),
      );
      final line = lines.lastWhere((l) => RegExp('^[✗X] ').hasMatch(l));
      return line.substring(2);
    } on Object {
      return tr('The update failed.', 'L\'aggiornamento non è riuscito.');
    }
  }

  /// Closes the app, which reopens updated.
  Future<void> restart() async {
    if (_stage != UpdateStage.ready) return;
    final flag = _file('restart');
    try {
      flag.writeAsStringSync('');
    } on FileSystemException {
      // It just closes: the update happens anyway.
    }
    await quit();
    // Still here: the viewer chose not to close.
    if (flag.existsSync()) flag.deleteSync();
  }

  void dismiss() {
    dismissed = true;
    justUpdated = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _poller?.cancel();
    super.dispose();
  }
}

final class _UpdateProblem implements Exception {
  const _UpdateProblem(this.text);

  final String text;
}
