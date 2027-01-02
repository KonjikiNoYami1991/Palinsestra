// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:sqlite3/sqlite3.dart';
import 'package:storage_core/language.dart';

import 'database.dart';

/// True if [e] says that the content of a database file is damaged (power cut,
/// broken disk, file cut short): SQLITE_CORRUPT, SQLITE_NOTADB and
/// SQLITE_IOERR_SHORT_READ. Busy, full or read-only disks are something else,
/// and so is an archive of a newer version: those files must not be touched.
/// Source: https://www.sqlite.org/rescode.html
bool isDamaged(Object e) =>
    e is SqliteException &&
    (e.resultCode == 11 || e.resultCode == 26 || e.extendedResultCode == 522);

/// Opens database [path] with [open]; if it is damaged it is set aside as
/// `….rotto` (the last one only) and the newest readable file among [copies]
/// takes its place, or an empty database: a broken file must never keep the
/// program from starting. [log] gets what happened, in words for the user.
///
/// The content is checked only after an abrupt stop, or if [suspect] was called
/// for it: on a large database the check takes time. With [check] false it is
/// never done, and only a file that does not even open is replaced: for archives
/// of many hundred MB, where reading it all on a slow disk takes minutes (an
/// abrupt stop does not damage them anyway: SQLite undoes what was halfway).
T openOrRepair<T>(
  String path,
  T Function() open, {
  Iterable<String> Function()? copies,
  bool check = true,
  required void Function(String message) log,
}) {
  final doubt = File('$path.check');
  // A clean closing leaves no working files behind.
  final abrupt = ['-wal', '-journal'].any((s) {
    final f = File('$path$s');
    return f.existsSync() && f.lengthSync() > 0;
  });
  if (File(path).existsSync() &&
      (!check || !abrupt && !doubt.existsSync() || databaseIsSound(path))) {
    try {
      final db = open();
      if (doubt.existsSync()) doubt.deleteSync();
      return db;
    } on Object catch (e) {
      if (!isDamaged(e)) rethrow;
    }
  } else if (!File(path).existsSync()) {
    return open();
  }

  for (final s in ['-wal', '-shm', '-journal', '']) {
    final f = File('$path$s');
    final aside = File('$path.rotto$s');
    if (aside.existsSync()) aside.deleteSync();
    if (f.existsSync()) f.renameSync(aside.path);
  }
  if (doubt.existsSync()) doubt.deleteSync();
  final name = File(path).uri.pathSegments.last;
  final found = [
    for (final c in copies?.call() ?? const <String>[])
      if (File(c).existsSync()) File(c),
  ]..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
  for (final copy in found) {
    if (!databaseIsSound(copy.path)) continue;
    final date = copy.lastModifiedSync().toIso8601String().substring(0, 16);
    try {
      copy.copySync(path);
      final db = open();
      log(
        tr(
          '$name was damaged: the copy of ${date.replaceFirst('T', ' ')} is '
              'in its place (the damaged file is $path.rotto)',
          '$name era rovinato: al suo posto c\'è la copia del '
              '${date.replaceFirst('T', ' ')} (il file rovinato è $path.rotto)',
        ),
      );
      return db;
    } on Object catch (e) {
      // Of a newer version, or damaged in a way the check does not see.
      if (e is! SqliteException && e is! StateError) rethrow;
      for (final s in ['-wal', '-shm', '-journal', '']) {
        final f = File('$path$s');
        if (f.existsSync()) f.deleteSync();
      }
    }
  }
  log(
    tr(
      '$name was damaged: it starts again empty (the damaged file is '
          '$path.rotto)',
      '$name era rovinato: riparte vuoto (il file rovinato è $path.rotto)',
    ),
  );
  return open();
}

/// The next [openOrRepair] of [path] checks its content.
void suspect(String path) {
  try {
    File('$path.check').writeAsStringSync('');
  } on FileSystemException {
    // Without the mark the check is done after an abrupt stop, as usual.
  }
}

/// True if the content of the database file [path] is whole. A file that cannot
/// be read for other reasons (permissions, lock) counts as whole: whoever opens
/// it will say why.
bool databaseIsSound(String path) {
  Database? db;
  try {
    db = sqlite3.open(path);
    return isSound(db);
  } on SqliteException catch (e) {
    return !isDamaged(e);
  } finally {
    db?.close();
  }
}

/// True if the content of [db], already open, is whole.
bool isSound(Database db) {
  try {
    return db.select('PRAGMA quick_check(1)').first.columnAt(0) == 'ok';
  } on SqliteException catch (e) {
    return !isDamaged(e);
  }
}

/// Empties [db] even if it is damaged, without closing it.
/// Source: https://www.sqlite.org/c3ref/c_dbconfig_defensive.html
/// (SQLITE_DBCONFIG_RESET_DATABASE).
void resetDatabase(Database db) {
  const reset = 1009;
  db.config.setIntConfig(reset, 1);
  try {
    db.execute('VACUUM');
  } finally {
    db.config.setIntConfig(reset, 0);
  }
}

/// Keeps [copy] as the copy of [db] to go back to if its file gets damaged;
/// at most one a day, unless [now].
void keepCopy(Database db, String copy, {bool now = false}) {
  final f = File(copy);
  if (!now &&
      f.existsSync() &&
      DateTime.now().difference(f.lastModifiedSync()).inHours < 24) {
    return;
  }
  final part = File('$copy.part');
  if (part.existsSync()) part.deleteSync();
  backupDatabase(db, part.path);
  part.renameSync(copy);
}
