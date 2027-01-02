// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:sqlite3/sqlite3.dart';
import 'package:storage_core/language.dart';

import 'mounts.dart';

/// Requested journal mode.
enum JournalPreference {
  /// WAL on a local disk, `DELETE` on network filesystems or ones shared with a
  /// VM (NFS, SMB/CIFS, 9p, virtiofs, FUSE…). Default.
  auto,

  /// Always WAL (if SQLite refuses it the previous mode stays).
  wal,

  /// Classic journal: slower, but the only sensible one on a network share.
  delete,
}

/// Options for opening a SQLite database.
final class DatabaseOptions {
  const DatabaseOptions({
    this.journal = JournalPreference.auto,
    this.busyTimeout = const Duration(seconds: 5),
  });

  /// Reads `PALINSESTRA_DB_JOURNAL` (`auto`, `wal`, `delete`).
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
        tr(
          'allowed values: auto, wal, delete',
          'valori ammessi: auto, wal, delete',
        ),
      );
    }
    return DatabaseOptions(journal: j);
  }

  static const envJournal = 'PALINSESTRA_DB_JOURNAL';

  final JournalPreference journal;

  /// Maximum wait when another process holds the write lock.
  final Duration busyTimeout;
}

/// Opens (or creates) a SQLite database on file in a way suitable for volumes
/// and bind mounts: it creates the folder, chooses the journal according to the
/// filesystem and sets the wait on locks.
///
/// On network filesystems SQLite remains usable only with **one process at a
/// time**: databases should go on a local disk of the host (Docker volume or
/// bind mount of a local folder), leaving recordings and backups to the NAS.
/// Sources: https://www.sqlite.org/useovernet.html,
/// https://www.sqlite.org/wal.html
///
/// [mountsTable] replaces `/proc/self/mounts` in tests.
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
    // If WAL is not possible SQLite returns the mode that stayed.
    final mode = db
        .select('PRAGMA journal_mode = ${wantWal ? 'WAL' : 'DELETE'}')
        .first
        .columnAt(0)
        .toString()
        .toLowerCase();
    db
      ..execute('PRAGMA synchronous = ${mode == 'wal' ? 'NORMAL' : 'FULL'}')
      // After a large write the journal would stay as large as it was, next to
      // the database, until it is closed.
      ..execute('PRAGMA journal_size_limit = ${16 << 20}');
  } catch (_) {
    db.close();
    rethrow;
  }
  return db;
}

/// Actual journal mode of an open database (`wal`, `delete`…).
String journalModeOf(Database db) =>
    db.select('PRAGMA journal_mode').first.columnAt(0).toString().toLowerCase();

bool _onUnsafeFilesystem(String dir, String? mountsTable) {
  // Windows network folder (two backslashes before the NAS name).
  if (dir.startsWith(r'\\')) return true;
  final fs = filesystemTypeOf(dir, mountsTable: mountsTable);
  return fs != null && isUnsafeForWal(fs);
}

/// Consistent "hot" backup of an open database, in a single compact file
/// (`VACUUM INTO`): there is no need to stop the program or to copy the
/// `-wal`/`-shm` files. [destination] must not exist.
/// Source: https://www.sqlite.org/lang_vacuum.html#vacuuminto
void backupDatabase(Database db, String destination) {
  final f = File(destination);
  if (f.existsSync()) {
    throw FileSystemException(
      tr('The backup file already exists', 'Il file di backup esiste già'),
      destination,
    );
  }
  f.absolute.parent.createSync(recursive: true);
  db.execute('VACUUM INTO ?', [destination]);
}
