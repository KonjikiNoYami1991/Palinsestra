// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart';

/// Backup a caldo di `library.db` (le scelte dell'utente) con rotazione.
/// La guida non serve salvarla: si riscarica.
final class BackupJob {
  BackupJob(
    this.backend, {
    required this.directory,
    required this.every,
    required this.keep,
    required this.log,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  final Backend backend;
  final String directory;

  /// Modificabili dalle impostazioni ([Duration.zero] = mai).
  Duration every;
  int keep;
  final void Function(String message) log;
  final DateTime Function() _now;
  Timer? _timer;
  Future<void> _last = Future.value();

  static final _name = RegExp(r'^library-\d{8}-\d{6}\.db$');

  /// Controlla ogni ora se è il momento: così un riavvio al giorno non fa
  /// saltare né ripetere i backup.
  void start() {
    unawaited(_ifDue());
    _timer = Timer.periodic(const Duration(hours: 1), (_) => _ifDue());
  }

  void stop() => _timer?.cancel();

  Future<void> _ifDue() async {
    if (every == Duration.zero) return;
    try {
      final last = existing().lastOrNull;
      if (last != null) {
        final age = _now().difference(last.lastModifiedSync());
        if (age < every) return;
      }
      final file = await run();
      log('Backup salvato: ${file.path}');
    } on Object catch (e) {
      log('Backup non riuscito: $e');
    }
  }

  /// Copie presenti, dalla più vecchia. Solo i file creati da qui.
  List<File> existing() {
    final dir = Directory(directory);
    if (!dir.existsSync()) return const [];
    return [
      for (final f in dir.listSync().whereType<File>())
        if (_name.hasMatch(f.uri.pathSegments.last)) f,
    ]..sort((a, b) => a.path.compareTo(b.path));
  }

  /// Fa subito una copia e toglie le più vecchie oltre [keep].
  Future<File> run() {
    final next = _last.then((_) => _run());
    _last = next.then((_) {}, onError: (Object _) {});
    return next;
  }

  Future<File> _run() async {
    final t = _now().toUtc().toIso8601String();
    final stamp =
        '${t.substring(0, 10).replaceAll('-', '')}-'
        '${t.substring(11, 19).replaceAll(':', '')}';
    final target = '$directory/library-$stamp.db';
    if (!File(target).existsSync()) await _copy(target);
    final all = existing();
    for (final old in all.take(all.length > keep ? all.length - keep : 0)) {
      old.deleteSync();
    }
    return File(target);
  }

  /// A parte, perché la closure mandata all'isolate non si porti dietro
  /// questo oggetto (che contiene un timer).
  Future<void> _copy(String target) => _backupTo(backend, target);
}

Future<void> _backupTo(Backend backend, String target) => backend.run((s) {
  final part = '$target.part';
  if (File(part).existsSync()) File(part).deleteSync();
  s.library.backup(part);
  File(part).renameSync(target);
});
