// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'settings.dart';

/// A che punto è l'aggiornamento.
enum UpdateStage {
  /// Non ancora controllato.
  unknown,
  checking,
  current,
  available,

  /// Lo script scarica e compila; l'app resta aperta.
  building,

  /// Compilata: prende il posto di questa alla chiusura.
  ready,
  failed,
}

/// Da dove viene la copia installata: lo scrive `install/app.sh` (o
/// `app.ps1`) in `install.json`, dentro la cartella dell'app.
final class InstallOrigin {
  const InstallOrigin({required this.source, required this.commit, this.date});

  /// Il clone da cui è stata compilata.
  final String source;
  final String commit;
  final DateTime? date;

  /// `null` se la copia non viene da un clone (ZIP, sviluppo, telefoni).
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
      // Manca o è rovinato: niente aggiornamenti dall'app.
    }
    return null;
  }
}

/// Aggiornamenti dell'app: si accorge delle versioni nuove e le installa con
/// lo stesso script dell'installazione, compilandole su questo computer.
///
/// Si compila con l'app aperta; la sostituzione avviene quando si chiude,
/// così nessuna visione o registrazione viene interrotta. Se qualcosa non
/// riesce resta la versione di prima.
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

  /// Le parti del repository che finiscono nell'app: una modifica alle sole
  /// guide non vale una compilazione.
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

  /// Cartella di servizio: stato e messaggi dello script.
  final Directory folder;

  /// Chiude l'app in ordine. Se torna, l'utente ha scelto di restare.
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

  /// Che cosa è cambiato, dal più recente.
  List<String> changes = const [];

  /// Di quando è la versione nuova, se si sa.
  DateTime? latest;

  /// Ultimo controllo riuscito.
  DateTime? checkedAt;

  /// A che passo è lo script mentre [stage] è [UpdateStage.building]:
  /// `null` (scarica), `tools`, `build`.
  String? step;

  /// Da quando lavora lo script.
  DateTime? buildingSince;

  /// Che cosa non ha funzionato, se [stage] è [UpdateStage.failed].
  String? problem;

  /// C'è qualcosa da far notare: un pallino sul pulsante della barra.
  bool get wantsAttention =>
      _stage == UpdateStage.available ||
      _stage == UpdateStage.ready ||
      _stage == UpdateStage.failed;

  /// L'avviso è stato chiuso: ricompare alla prossima apertura.
  bool dismissed = false;

  /// L'app è appena ripartita aggiornata.
  bool justUpdated = false;

  Timer? _timer;
  Timer? _poller;
  bool _disposed = false;

  File _file(String name) =>
      File('${folder.path}${Platform.pathSeparator}$name');

  /// Il comando da dare a mano quando dall'app non riesce.
  String get command => Platform.isWindows
      ? 'powershell -ExecutionPolicy Bypass -File '
            '"${origin.source}\\install\\app.ps1" -Update'
      : '"${origin.source}/install/app.sh" --update';

  /// Legge l'esito dell'ultimo aggiornamento e avvia i controlli periodici.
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
      // Solo un'informazione in meno.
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

  /// Un'app aperta dal Finder o dal menù non ha il PATH del terminale.
  static String get _path => [
    ?Platform.environment['PATH'],
    if (Platform.isMacOS) ...['/opt/homebrew/bin', '/usr/local/bin'],
  ].join(Platform.isWindows ? ';' : ':');

  /// Controlla se c'è una versione nuova. Con [quiet] un errore (per esempio
  /// senza rete) non si mostra: si riprova più tardi.
  Future<void> check({bool quiet = false}) async {
    if (_stage
        case UpdateStage.checking ||
            UpdateStage.building ||
            UpdateStage.ready) {
      return;
    }
    final before = _stage;
    _to(UpdateStage.checking);
    // Mai finestre che chiedono credenziali: vale solo l'accesso già salvato.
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
        throw const _UpdateProblem(
          'Non riesco a controllare: verifica la rete e l\'accesso a GitHub.',
        );
      }
      // Se la cronologia pubblicata è stata riscritta, la copia installata
      // non ha più antenati in comune con quella nuova: si guarda la data,
      // altrimenti ogni modifica di sempre sembrerebbe una novità.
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
          'La cartella ${origin.source} non corrisponde più a questa copia.',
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
        ProcessException() => 'Serve Git, e non lo trovo.',
        TimeoutException() => 'GitHub non risponde: riprova più tardi.',
        _ => 'Controllo non riuscito.',
      });
    }
  }

  /// L'accesso del programma di GitHub, se c'è; altrimenti quello di git.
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
      // gh non c'è.
    }
    return const [];
  }

  /// Scarica e compila la versione nuova, senza chiudere l'app.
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
        'PALINSESTRA_LANG': 'it',
        'PALINSESTRA_UPDATE_DIR': folder.path,
        'PALINSESTRA_UPDATE_PID': '$pid',
        // I percorsi passano da qui, così spazi e accenti non danno problemi.
        'PALINSESTRA_UPDATE_SCRIPT': Platform.isWindows
            ? '${origin.source}\\install\\app.ps1'
            : '${origin.source}/install/app.sh',
      };
      // Messaggi in un file e non in un tubo: lo script continua anche dopo
      // la chiusura dell'app.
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
          // Finché l'app è aperta lo script aspetta: se è finito, non è
          // riuscito.
          _poller?.cancel();
          if (!_disposed) _fail(_lastError());
        }),
      );
    } on Object catch (e) {
      debugPrint('Aggiornamento non avviato: $e');
      _fail('Non riesco ad avviare l\'aggiornamento.');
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
      return; // Non ancora scritto.
    }
    _poller?.cancel();
    dismissed = false;
    _to(UpdateStage.ready);
  }

  /// La riga con cui lo script spiega perché si è fermato.
  String _lastError() {
    try {
      final lines = const LineSplitter().convert(
        utf8.decode(_file('log.txt').readAsBytesSync(), allowMalformed: true),
      );
      final line = lines.lastWhere((l) => RegExp('^[✗X] ').hasMatch(l));
      return line.substring(2);
    } on Object {
      return 'L\'aggiornamento non è riuscito.';
    }
  }

  /// Chiude l'app, che si riapre aggiornata.
  Future<void> restart() async {
    if (_stage != UpdateStage.ready) return;
    final flag = _file('restart');
    try {
      flag.writeAsStringSync('');
    } on FileSystemException {
      // Si chiude soltanto: l'aggiornamento avviene lo stesso.
    }
    await quit();
    // Ancora qui: chi guarda ha scelto di non chiudere.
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
