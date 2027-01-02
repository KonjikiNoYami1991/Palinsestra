// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:storage_core/language.dart';

/// Where Palinsestra keeps its data.
///
/// Designed for containers and homelabs: every path can be moved with an environment
/// variable, so the databases live on a Docker volume or on a
/// bind mount (`-v /srv/palinsestra/db:/data/db`) instead of inside the
/// container. Precedence, for every path:
/// 1. explicit value passed by the program (e.g. command-line option);
/// 2. environment variable;
/// 3. default of the operating system.
///
/// | Variable | Content | Default |
/// |---|---|---|
/// | `PALINSESTRA_DATA_DIR` | root of the data | see [platformDefault] |
/// | `PALINSESTRA_DB_DIR` | SQLite databases | `<data>/db` |
/// | `PALINSESTRA_CACHE_DIR` | re-creatable data (logos, downloaded playlists) |
/// `<data>/cache` |
final class DataDir {
  const DataDir({
    required this.root,
    required this.databases,
    required this.cache,
  });

  static const envData = 'PALINSESTRA_DATA_DIR';
  static const envDb = 'PALINSESTRA_DB_DIR';
  static const envCache = 'PALINSESTRA_CACHE_DIR';

  /// Root of the data.
  final String root;

  /// Folder of the SQLite databases (better on a local disk: see
  /// `openDatabase`).
  final String databases;

  /// Folder of the re-creatable data: it can be lost without harm.
  final String cache;

  /// Resolves the paths. [environment] and [os] can be replaced in tests.
  factory DataDir.resolve({
    String? root,
    String? databases,
    String? cache,
    Map<String, String>? environment,
    String? os,
  }) {
    final env = environment ?? Platform.environment;
    String? pick(String? explicit, String key) {
      final v = explicit ?? env[key];
      return v == null || v.trim().isEmpty ? null : v.trim();
    }

    final r =
        pick(root, envData) ??
        platformDefault(env, os ?? Platform.operatingSystem);
    return DataDir(
      root: r,
      databases: pick(databases, envDb) ?? _join(r, 'db'),
      cache: pick(cache, envCache) ?? _join(r, 'cache'),
    );
  }

  /// Default folder per operating system. In the server's Docker image
  /// `PALINSESTRA_DATA_DIR=/data`.
  static String platformDefault(Map<String, String> env, String os) {
    final home = env['HOME'] ?? env['USERPROFILE'] ?? '.';
    switch (os) {
      case 'windows':
        return _join(
          env['APPDATA'] ?? _join(home, 'AppData\\Roaming'),
          'Palinsestra',
        );
      case 'macos':
        return _join(home, 'Library/Application Support/Palinsestra');
      case 'android' || 'ios':
        // On mobile apps the path comes from the framework (path_provider):
        // it must be passed explicitly.
        throw UnsupportedError(
          tr(
            'On $os the data folder must be given explicitly',
            'Su $os la cartella dei dati va passata esplicitamente',
          ),
        );
      default:
        final xdg = env['XDG_DATA_HOME'];
        return _join(
          xdg == null || xdg.isEmpty ? _join(home, '.local/share') : xdg,
          'palinsestra',
        );
    }
  }

  /// Full path of a database (e.g. `databasePath('epg.db')`).
  String databasePath(String fileName) => _join(databases, fileName);

  /// Creates the folders and checks that they are writable, with a clear
  /// message in the typical case of a bind mount owned by another user.
  void ensure() {
    for (final dir in {root, databases, cache}) {
      try {
        Directory(dir).createSync(recursive: true);
        final probe = File(_join(dir, '.palinsestra-write-test'));
        probe.writeAsStringSync('ok');
        probe.deleteSync();
        if (dir != root) _onlyForOwner(dir);
      } on FileSystemException catch (e) {
        if (isDiskFull(e)) {
          throw FileSystemException(
            tr(
              'The disk is full: free some space in',
              'Il disco è pieno: libera un po\' di spazio in',
            ),
            dir,
            e.osError,
          );
        }
        throw FileSystemException(
          tr(
            'Folder not writable: $dir. If it is a Docker volume or bind mount, '
                'check that it belongs to the container\'s user (PUID/PGID) or '
                'fix the permissions on the host (chown).',
            'Cartella non scrivibile: $dir. Se è un volume o un bind mount '
                'Docker, controlla che appartenga all\'utente del container '
                '(PUID/PGID) o correggi i permessi sull\'host (chown).',
          ),
          dir,
          e.osError,
        );
      }
    }
  }

  /// Playlists and archives may hold the login of a subscription: the other
  /// users of the computer do not read them.
  static void _onlyForOwner(String dir) {
    if (!Platform.isLinux && !Platform.isMacOS) return;
    if (FileStat.statSync(dir).mode & 0x3f == 0) return;
    try {
      // On network folders and FAT disks it may not be possible: never mind.
      Process.runSync('chmod', ['go-rwx', dir]);
    } on ProcessException {
      // As above.
    }
  }

  static String _join(String a, String b) {
    final sep = a.contains('\\') && !a.contains('/') ? '\\' : '/';
    return a.endsWith('/') || a.endsWith('\\') ? '$a$b' : '$a$sep$b';
  }

  @override
  String toString() => 'DataDir(data: $root, db: $databases, cache: $cache)';
}

/// True if [e] is a full disk (ENOSPC or an exhausted quota; on Windows
/// ERROR_DISK_FULL and ERROR_HANDLE_DISK_FULL).
bool isDiskFull(FileSystemException e) =>
    (Platform.isWindows
            ? const {112, 39}
            : Platform.isMacOS || Platform.isIOS
            ? const {28, 69}
            : const {28, 122})
        .contains(e.osError?.errorCode);
