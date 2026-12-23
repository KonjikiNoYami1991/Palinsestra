// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import 'mounts.dart';

/// Modalità di journal richiesta.
enum JournalPreference {
  /// WAL su disco locale, `DELETE` su filesystem di rete o condivisi con una
  /// VM (NFS, SMB/CIFS, 9p, virtiofs, FUSE…). Predefinita.
  auto,

  /// Sempre WAL (se SQLite lo rifiuta resta la modalità precedente).
  wal,

  /// Journal classico: più lento, ma l'unico sensato su una condivisione di rete.
  delete,
}

/// Opzioni di apertura di un archivio SQLite.
final class DatabaseOptions {
  const DatabaseOptions({
    this.journal = JournalPreference.auto,
    this.busyTimeout = const Duration(seconds: 5),
  });

  /// Legge `PALINSESTRA_DB_JOURNAL` (`auto`, `wal`, `delete`).
  factory DatabaseOptions.fromEnvironment([Map<String, String>? environment]) {
    final raw = (environment ?? Platform.environment)[envJournal]
        ?.trim()
        .toLowerCase();
    if (raw == null || raw.isEmpty) return const DatabaseOptions();
    final j = JournalPreference.values.where((v) => v.name == raw).firstOrNull;
    if (j == null) {
      throw ArgumentError.value(
        raw,
        envJournal,
        'valori ammessi: auto, wal, delete',
      );
    }
    return DatabaseOptions(journal: j);
  }

  static const envJournal = 'PALINSESTRA_DB_JOURNAL';

  final JournalPreference journal;

  /// Attesa massima quando un altro processo tiene il blocco in scrittura.
  final Duration busyTimeout;
}

/// Apre (o crea) un archivio SQLite su file in modo adatto a volumi e bind
/// mount: crea la cartella, sceglie il journal secondo il filesystem e
/// imposta l'attesa sui blocchi.
///
/// Su filesystem di rete SQLite resta utilizzabile solo con **un processo
/// alla volta**: gli archivi andrebbero su un disco locale dell'host (volume
/// Docker o bind mount di una cartella locale), lasciando al NAS registrazioni
/// e backup. Fonti: https://www.sqlite.org/useovernet.html,
/// https://www.sqlite.org/wal.html
///
/// [mountsTable] sostituisce `/proc/self/mounts` nei test.
Database openDatabase(
  String path, {
  DatabaseOptions options = const DatabaseOptions(),
  String? mountsTable,
}) {
  final parent = File(path).absolute.parent;
  if (!parent.existsSync()) parent.createSync(recursive: true);

  final wantWal = switch (options.journal) {
    JournalPreference.wal => true,
    JournalPreference.delete => false,
    JournalPreference.auto => !_onUnsafeFilesystem(parent.path, mountsTable),
  };
  final db = sqlite3.open(path);
  try {
    db.execute('PRAGMA busy_timeout = ${options.busyTimeout.inMilliseconds}');
    // Se WAL non è possibile SQLite restituisce la modalità rimasta.
    final mode = db
        .select('PRAGMA journal_mode = ${wantWal ? 'WAL' : 'DELETE'}')
        .first
        .columnAt(0)
        .toString()
        .toLowerCase();
    db.execute('PRAGMA synchronous = ${mode == 'wal' ? 'NORMAL' : 'FULL'}');
  } catch (_) {
    db.close();
    rethrow;
  }
  return db;
}

/// Modalità di journal effettiva di un archivio aperto (`wal`, `delete`…).
String journalModeOf(Database db) =>
    db.select('PRAGMA journal_mode').first.columnAt(0).toString().toLowerCase();

bool _onUnsafeFilesystem(String dir, String? mountsTable) {
  // Cartella di rete di Windows (due barre rovesciate davanti al nome del NAS).
  if (dir.startsWith(r'\\')) return true;
  final fs = filesystemTypeOf(dir, mountsTable: mountsTable);
  return fs != null && isUnsafeForWal(fs);
}

/// Backup "a caldo" coerente di un archivio aperto, in un solo file
/// compatto (`VACUUM INTO`): non serve fermare il programma né copiare i
/// file `-wal`/`-shm`. [destination] non deve esistere.
/// Fonte: https://www.sqlite.org/lang_vacuum.html#vacuuminto
void backupDatabase(Database db, String destination) {
  final f = File(destination);
  if (f.existsSync()) {
    throw FileSystemException('Il file di backup esiste già', destination);
  }
  f.absolute.parent.createSync(recursive: true);
  db.execute('VACUUM INTO ?', [destination]);
}
