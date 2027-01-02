// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart' show EpgStore;
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:library_core/library_core.dart' show LibraryStore;
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'device_sync.dart';

/// Backup of the app into a folder: library (sources, favourites, orders,
/// edits) and preferences. **Never** the credentials, which live in the
/// keychain; the guide is not needed, it is downloaded again.
abstract final class AppBackup {
  static const _library = LibraryStore.fileName;
  static const files = [
    'settings.json',
    'parental.json',
    'reminders.json',
    'record-rules.json',
    'viewing.json',
    'worldlive.json',
    _order,
  ];

  /// Which playlists follow the TV numbers: of `remote.json` only this part,
  /// never the linked devices with their keys.
  static const _order = 'lists.json';

  /// Older backups do not have them: then the ones in use stay.
  static const _recent = {'worldlive.json', _order};

  static String _in(String dir, String name) =>
      '$dir${Platform.pathSeparator}$name';

  static String nameAt(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'Palinsestra-backup-${t.year}.${two(t.month)}.${two(t.day)}-'
        '${two(t.hour)}.${two(t.minute)}.${two(t.second)}';
  }

  /// Saves into a new folder inside [folder] and returns it. In-memory
  /// preferences must be written first.
  static Future<Directory> save(
    Backend backend, {
    required String root,
    required String folder,
    DateTime? now,
  }) async {
    final target = Directory(_in(folder, nameAt(now ?? DateTime.now())))
      ..createSync(recursive: true);
    await _copyLibrary(backend, _in(target.path, _library));
    _copyPreferences(root, target.path);
    return target;
  }

  static Future<void> _copyLibrary(Backend backend, String target) =>
      backend.run((s) => s.library.backup(target));

  static void _copyPreferences(String root, String folder) {
    for (final name in files) {
      final target = _in(folder, name);
      if (name == _order) {
        final lists = _read(_in(root, _remote))['lists'];
        File(target).writeAsStringSync(jsonEncode(lists ?? const {}));
      } else if (File(_in(root, name)) case final f when f.existsSync()) {
        f.copySync(target);
      }
    }
  }

  static const _remote = 'remote.json';

  static Map<String, Object?> _read(String path) {
    try {
      if (jsonDecode(File(path).readAsStringSync())
          case final Map<String, Object?> data) {
        return data;
      }
    } on FileSystemException {
      // It is not there.
    } on FormatException {
      // Broken: like an empty one, as for whoever uses it.
    }
    return const {};
  }

  static String _staged(DataDir data) => _in(data.root, 'ripristino');

  /// Prepares the restore from [folder]; it happens at the next start
  /// ([restoreAtStart]), while the databases are still closed. Throws
  /// [FormatException] if the folder is not a readable backup.
  static void stage(String folder, DataDir data) {
    final library = File(_in(folder, _library));
    if (!library.existsSync()) {
      throw FormatException(
        tr(
          'There is no Palinsestra backup here ($_library is missing)',
          'Qui non c\'è un backup di Palinsestra (manca $_library)',
        ),
      );
    }
    final part = Directory('${_staged(data)}.part');
    if (part.existsSync()) part.deleteSync(recursive: true);
    part.createSync(recursive: true);
    library.copySync(_in(part.path, _library));
    // The journals are there in `before-restore`, if the app had been killed.
    for (final name in ['$_library-wal', '$_library-journal', ...files]) {
      final f = File(_in(folder, name));
      if (f.existsSync()) f.copySync(_in(part.path, name));
    }
    // A broken file is found out now, not at the next start.
    try {
      LibraryStore.open(_in(part.path, _library)).close();
    } on Object catch (e) {
      part.deleteSync(recursive: true);
      throw FormatException(
        e is StateError
            ? tr(
                'The backup was made with a newer version of Palinsestra: '
                    'update this one first',
                'Il backup è di una versione più recente di Palinsestra: '
                    'prima aggiorna questa',
              )
            : tr(
                'The backup is damaged or belongs to another app',
                'Il backup è rovinato o di un\'altra app',
              ),
      );
    }
    final staged = Directory(_staged(data));
    if (staged.existsSync()) staged.deleteSync(recursive: true);
    part.renameSync(staged.path);
  }

  /// At startup, before opening the databases: does the restore prepared by
  /// [stage]. Returns what to tell the user, `null` if there was none.
  static String? restoreAtStart(DataDir data) {
    final old = _old(data).path;
    try {
      if (!applyPending(data)) return null;
      return tr(
        'The backup has been restored. The data from before are in $old: if '
            'you change your mind, restore that folder.',
        'Il backup è stato ripristinato. I dati di prima sono in $old: se ci '
            'ripensi, ripristina quella cartella.',
      );
    } on Object catch (e) {
      debugPrint(tr('Restore failed: $e', 'Ripristino non riuscito: $e'));
      final what = _halfDone(data).existsSync()
          ? tr(
              'The restore stopped half way: some of the data are those of '
                  'the backup, others those of before. The data from before '
                  'are safe in $old.',
              'Il ripristino si è fermato a metà: alcuni dati sono quelli del '
                  'backup, altri quelli di prima. I dati di prima sono al '
                  'sicuro in $old.',
            )
          : tr(
              'The restore did not work and nothing has changed: playlists '
                  'and settings are still those of before, in ${data.root}.',
              'Il ripristino non è riuscito e non è cambiato niente: playlist '
                  'e impostazioni sono ancora quelle di prima, in '
                  '${data.root}.',
            );
      return tr(
        '$what\n\nCheck that the disk is not full and that no other program '
            'is using that folder, then close and reopen Palinsestra: it '
            'tries again.',
        '$what\n\nControlla che il disco non sia pieno e che nessun altro '
            'programma stia usando quella cartella, poi chiudi e riapri '
            'Palinsestra: ci riprova.',
      );
    }
  }

  static Directory _old(DataDir data) =>
      Directory(_in(data.root, 'before-restore'));

  /// It is there while the files are being swapped. If it is found at the
  /// start the swap was cut short: it must be finished, and [_old], the only
  /// copy of the data from before, not touched.
  static File _halfDone(DataDir data) =>
      File(_in(_old(data).path, 'half-done'));

  static const _journals = ['-wal', '-shm', '-journal'];

  /// Puts the files of [stage] in place of those in use, which stay in
  /// `before-restore`: all of them or, with an exception, none.
  @visibleForTesting
  static bool applyPending(DataDir data) {
    final staged = Directory(_staged(data));
    final halfDone = _halfDone(data);
    final resumed = halfDone.existsSync();
    if (!staged.existsSync()) {
      if (resumed) halfDone.deleteSync();
      return false;
    }
    // The journals first: they must not stay beside the new database.
    final databases = [for (final s in _journals) '$_library$s', _library];
    final targets = {
      for (final name in files)
        name: _in(data.root, name == _order ? _remote : name),
      for (final name in databases) name: data.databasePath(name),
    };
    final old = _old(data);
    final part = Directory('${old.path}.part');
    final ready = <String>{};
    void dropCopies() {
      for (final f in [
        part,
        for (final path in targets.values) File('$path.new'),
      ]) {
        try {
          f.deleteSync(recursive: true);
        } on FileSystemException {
          // It was not there.
        }
      }
    }

    // Everything is copied first: a full disk stops it here.
    try {
      if (!resumed) {
        if (part.existsSync()) part.deleteSync(recursive: true);
        part.createSync(recursive: true);
        _copyPreferences(data.root, part.path);
        for (final name in databases) {
          final f = File(targets[name]!);
          if (f.existsSync()) f.copySync(_in(part.path, name));
        }
      }
      Directory(data.databases).createSync(recursive: true);
      for (final MapEntry(key: name, value: path) in targets.entries) {
        if (_prepare(name, staged.path, path)) ready.add(name);
      }
      if (!resumed) {
        // Only the last restore is kept, also under the name used until 2026.
        for (final d in [
          old,
          Directory(_in(data.root, 'prima-del-ripristino')),
        ]) {
          if (d.existsSync()) d.deleteSync(recursive: true);
        }
        part.renameSync(old.path);
      }
      halfDone.writeAsStringSync('');
    } on Object {
      dropCopies();
      rethrow;
    }
    final swapped = <String>[];
    try {
      for (final MapEntry(key: name, value: path) in targets.entries) {
        if (ready.contains(name)) {
          File('$path.new').renameSync(path);
        } else if (!_recent.contains(name) && File(path).existsSync()) {
          File(path).deleteSync();
        } else {
          continue;
        }
        swapped.add(name);
      }
      DeviceSync.forgetBase(File(_in(data.root, 'sync.json')));
      // The guides to follow are in the library: the archive is made again from
      // those of the backup.
      for (final s in ['', ..._journals]) {
        final f = File(data.databasePath('${EpgStore.fileName}$s'));
        if (f.existsSync()) f.deleteSync();
      }
    } on Object {
      // Somebody is holding a file: back to how it was. After a cut short swap
      // what had been done is not known: it is finished next time.
      if (resumed) rethrow;
      for (final name in swapped.reversed) {
        final path = targets[name]!;
        _prepare(name, old.path, path)
            ? File('$path.new').renameSync(path)
            : File(path).deleteSync();
      }
      halfDone.deleteSync();
      dropCopies();
      rethrow;
    }
    // Renamed first: a folder deleted by half must not be restored next time.
    final done = Directory('${staged.path}.part');
    if (done.existsSync()) done.deleteSync(recursive: true);
    staged.renameSync(done.path);
    halfDone.deleteSync();
    try {
      done.deleteSync(recursive: true);
    } on FileSystemException {
      // The next restore removes it.
    }
    return true;
  }

  /// Writes beside [path] what [folder] has for it; false if it has nothing.
  static bool _prepare(String name, String folder, String path) {
    final from = File(_in(folder, name));
    if (!from.existsSync()) return false;
    if (name == _order) {
      File('$path.new').writeAsStringSync(
        jsonEncode({
          'devices': const <Object>[],
          ..._read(path),
          'lists': _read(from.path),
        }),
      );
    } else {
      from.copySync('$path.new');
    }
    return true;
  }
}
