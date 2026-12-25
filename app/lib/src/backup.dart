// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart' show LibraryStore;
import 'package:storage_core/storage_core.dart';

import 'device_sync.dart';

/// Backup dell'app in una cartella: libreria (sorgenti, preferiti, ordini,
/// modifiche) e preferenze. **Mai** le credenziali, che stanno nel
/// portachiavi; la guida non serve, si riscarica.
abstract final class AppBackup {
  static const _library = LibraryStore.fileName;
  static const files = [
    'settings.json',
    'parental.json',
    'reminders.json',
    'record-rules.json',
    'viewing.json',
  ];

  static String _in(String dir, String name) =>
      '$dir${Platform.pathSeparator}$name';

  static String nameAt(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'Palinsestra-backup-${t.year}.${two(t.month)}.${two(t.day)}-'
        '${two(t.hour)}.${two(t.minute)}.${two(t.second)}';
  }

  /// Salva in una cartella nuova dentro [folder] e la restituisce. Le
  /// preferenze in memoria vanno scritte prima.
  static Future<Directory> save(
    Backend backend, {
    required String root,
    required String folder,
    DateTime? now,
  }) async {
    final target = Directory(_in(folder, nameAt(now ?? DateTime.now())))
      ..createSync(recursive: true);
    await _copyLibrary(backend, _in(target.path, _library));
    for (final name in files) {
      final f = File(_in(root, name));
      if (f.existsSync()) f.copySync(_in(target.path, name));
    }
    return target;
  }

  static Future<void> _copyLibrary(Backend backend, String target) =>
      backend.run((s) => s.library.backup(target));

  static String _staged(DataDir data) => _in(data.root, 'ripristino');

  /// Prepara il ripristino da [folder]; avviene alla prossima apertura
  /// ([applyPending]), quando gli archivi sono ancora chiusi. Lancia
  /// [FormatException] se la cartella non è un backup leggibile.
  static void stage(String folder, DataDir data) {
    final library = File(_in(folder, _library));
    if (!library.existsSync()) {
      throw const FormatException(
        'Qui non c\'è un backup di Palinsestra (manca $_library)',
      );
    }
    final part = Directory('${_staged(data)}.part');
    if (part.existsSync()) part.deleteSync(recursive: true);
    part.createSync(recursive: true);
    library.copySync(_in(part.path, _library));
    for (final name in files) {
      final f = File(_in(folder, name));
      if (f.existsSync()) f.copySync(_in(part.path, name));
    }
    // Un file rovinato si scopre adesso, non alla prossima apertura.
    try {
      LibraryStore.open(_in(part.path, _library)).close();
    } on Object {
      part.deleteSync(recursive: true);
      throw const FormatException('Il backup è rovinato o di un\'altra app');
    }
    final staged = Directory(_staged(data));
    if (staged.existsSync()) staged.deleteSync(recursive: true);
    part.renameSync(staged.path);
  }

  /// All'avvio, prima di aprire gli archivi: mette al loro posto i file di
  /// [stage]. Quelli di prima restano in `prima-del-ripristino`.
  static bool applyPending(DataDir data) {
    final staged = Directory(_staged(data));
    if (!staged.existsSync()) return false;
    final old = Directory(_in(data.root, 'prima-del-ripristino'));
    if (old.existsSync()) old.deleteSync(recursive: true);
    old.createSync(recursive: true);
    Directory(data.databases).createSync(recursive: true);
    final targets = {
      for (final name in files) name: _in(data.root, name),
      for (final suffix in ['', '-wal', '-shm'])
        '$_library$suffix': data.databasePath('$_library$suffix'),
    };
    for (final MapEntry(key: name, value: path) in targets.entries) {
      // Copia e non spostamento: gli archivi possono stare su un altro disco.
      if (File(path) case final current when current.existsSync()) {
        current.copySync(_in(old.path, name));
        current.deleteSync();
      }
      if (File(_in(staged.path, name)) case final next when next.existsSync()) {
        next.copySync(path);
      }
    }
    DeviceSync.forgetBase(File(_in(data.root, 'sync.json')));
    staged.deleteSync(recursive: true);
    return true;
  }
}
