// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

/// Configuration of the server, all from environment variables (handy with
/// Docker and systemd). The full list is in `server/README.md`.
final class ServerConfig {
  const ServerConfig({
    required this.dataDir,
    required this.playlistDir,
    required this.backupDir,
    required this.recordingsDir,
    this.host = '0.0.0.0',
    this.port = defaultPort,
    this.token,
    this.publicUrl,
    this.allowRemote = false,
    this.backupEvery = const Duration(hours: 24),
    this.backupKeep = 7,
    this.minFreeGb = 5,
    this.installFile,
    this.updateDir = '/var/lib/palinsestra-update',
  });

  factory ServerConfig.fromEnvironment([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    String? read(String key) {
      final v = env[key]?.trim();
      return v == null || v.isEmpty ? null : v;
    }

    int number(String key, int fallback, {required int min, int? max}) {
      final raw = read(key);
      if (raw == null) return fallback;
      final n = int.tryParse(raw);
      if (n == null || n < min || (max != null && n > max)) {
        throw FormatException(
          tr('$key: invalid value “$raw”', '$key: valore non valido "$raw"'),
        );
      }
      return n;
    }

    final publicUrl = read(envPublicUrl);
    if (publicUrl != null) {
      final u = Uri.tryParse(publicUrl);
      if (u == null ||
          !(u.isScheme('http') || u.isScheme('https')) ||
          u.host.isEmpty) {
        throw FormatException(
          tr(
            '$envPublicUrl: a full http(s) address is needed',
            '$envPublicUrl: serve un indirizzo http(s) completo',
          ),
        );
      }
    }
    final data = DataDir.resolve(environment: env);
    return ServerConfig(
      dataDir: data,
      host: read(envHost) ?? '0.0.0.0',
      port: number(envPort, defaultPort, min: 0, max: 65535),
      token: read(envToken),
      publicUrl: publicUrl?.replaceFirst(RegExp(r'/+$'), ''),
      allowRemote: const {
        '1',
        'true',
        'si',
        'yes',
      }.contains(read(envAllowRemote)?.toLowerCase()),
      playlistDir: read(envPlaylistDir) ?? '${data.root}/playlists',
      backupDir: read(envBackupDir) ?? '${data.root}/backups',
      recordingsDir: read(envRecordingsDir) ?? '${data.root}/recordings',
      backupEvery: Duration(hours: number(envBackupHours, 24, min: 0)),
      minFreeGb: number(envMinFreeGb, 5, min: 1),
      backupKeep: number(envBackupKeep, 7, min: 1),
      // Next to the program: <folder>/bin/palinsestra_server.
      installFile:
          '${File(Platform.resolvedExecutable).parent.parent.path}/install.json',
    );
  }

  static const defaultPort = 8750;
  static const envHost = 'PALINSESTRA_HOST';
  static const envPort = 'PALINSESTRA_PORT';
  static const envToken = 'PALINSESTRA_TOKEN';
  static const envPublicUrl = 'PALINSESTRA_PUBLIC_URL';
  static const envAllowRemote = 'PALINSESTRA_ALLOW_REMOTE';
  static const envPlaylistDir = 'PALINSESTRA_PLAYLIST_DIR';
  static const envBackupDir = 'PALINSESTRA_BACKUP_DIR';
  static const envRecordingsDir = 'PALINSESTRA_RECORDINGS_DIR';
  static const envMinFreeGb = 'PALINSESTRA_RECORDINGS_MIN_FREE_GB';
  static const envBackupHours = 'PALINSESTRA_BACKUP_HOURS';
  static const envBackupKeep = 'PALINSESTRA_BACKUP_KEEP';

  final DataDir dataDir;
  final String host;
  final int port;

  /// Administration token; `null` = generated and saved in the data.
  final String? token;

  /// Address to write in the playlists (useful behind a reverse proxy); `null`
  /// = the one used by the client.
  final String? publicUrl;

  /// Also accepts clients outside the local network.
  final bool allowRemote;

  /// The only folder from which playlists can be added from file.
  final String playlistDir;
  final String backupDir;
  final String recordingsDir;

  /// How often to back up ([Duration.zero] = never).
  final Duration backupEvery;
  final int backupKeep;

  /// GB to always leave free on the recordings disk.
  final int minFreeGb;

  /// Where the scripts write which version the server comes from.
  final String? installFile;

  /// Where the script reports on the update requested from the page: a folder
  /// of the administrator, which the server can only read.
  final String updateDir;
}
