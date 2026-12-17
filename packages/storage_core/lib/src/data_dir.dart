// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

/// Dove Palinsestra tiene i suoi dati.
///
/// Pensata per container e homelab: ogni percorso si può spostare con una
/// variabile d'ambiente, così gli archivi stanno su un volume Docker o su un
/// bind mount (`-v /srv/palinsestra/db:/data/db`) invece che dentro il
/// container. Precedenza, per ogni percorso:
/// 1. valore esplicito passato dal programma (es. opzione da riga di comando);
/// 2. variabile d'ambiente;
/// 3. predefinito del sistema operativo.
///
/// | Variabile | Contenuto | Predefinito |
/// |---|---|---|
/// | `PALINSESTRA_DATA_DIR` | radice dei dati | vedi [platformDefault] |
/// | `PALINSESTRA_DB_DIR` | archivi SQLite | `<dati>/db` |
/// | `PALINSESTRA_CACHE_DIR` | dati ricreabili (loghi, playlist scaricate) | `<dati>/cache` |
final class DataDir {
  const DataDir({
    required this.root,
    required this.databases,
    required this.cache,
  });

  static const envData = 'PALINSESTRA_DATA_DIR';
  static const envDb = 'PALINSESTRA_DB_DIR';
  static const envCache = 'PALINSESTRA_CACHE_DIR';

  /// Radice dei dati.
  final String root;

  /// Cartella degli archivi SQLite (meglio su un disco locale: vedi
  /// `openDatabase`).
  final String databases;

  /// Cartella dei dati ricreabili: si può perdere senza danni.
  final String cache;

  /// Risolve i percorsi. [environment] e [os] sono sostituibili nei test.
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

  /// Cartella predefinita per sistema operativo.
  /// Nell'immagine Docker del server `PALINSESTRA_DATA_DIR=/data`.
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
        // Sulle app mobili il percorso arriva dal framework (path_provider):
        // va passato esplicitamente.
        throw UnsupportedError(
          'Su $os la cartella dei dati va passata esplicitamente',
        );
      default:
        final xdg = env['XDG_DATA_HOME'];
        return _join(
          xdg == null || xdg.isEmpty ? _join(home, '.local/share') : xdg,
          'palinsestra',
        );
    }
  }

  /// Percorso completo di un archivio (es. `databasePath('epg.db')`).
  String databasePath(String fileName) => _join(databases, fileName);

  /// Crea le cartelle e verifica di poterci scrivere, con un messaggio
  /// chiaro nel caso tipico del bind mount di proprietà di un altro utente.
  void ensure() {
    for (final dir in {root, databases, cache}) {
      try {
        Directory(dir).createSync(recursive: true);
        final probe = File(_join(dir, '.palinsestra-write-test'));
        probe.writeAsStringSync('ok');
        probe.deleteSync();
      } on FileSystemException catch (e) {
        throw FileSystemException(
          'Cartella non scrivibile: $dir. Se è un volume o un bind mount '
          'Docker, controlla che appartenga all\'utente del container '
          '(PUID/PGID) o correggi i permessi sull\'host (chown).',
          dir,
          e.osError,
        );
      }
    }
  }

  static String _join(String a, String b) {
    final sep = a.contains('\\') && !a.contains('/') ? '\\' : '/';
    return a.endsWith('/') || a.endsWith('\\') ? '$a$b' : '$a$sep$b';
  }

  @override
  String toString() => 'DataDir(dati: $root, db: $databases, cache: $cache)';
}
