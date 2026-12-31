// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'config.dart';
import 'json_file.dart';

import 'package:storage_core/language.dart';

/// General settings of the server, adjustable from the web page.
///
/// Only the values chosen there are saved: the others come from the environment
/// variables ([ServerConfig]), which remain the starting value.
final class ServerSettings {
  ServerSettings._(this._config, this._file, this._saved);

  factory ServerSettings.load(
    ServerConfig config,
    File file,
    void Function(String message) log,
  ) {
    final saved = <String, Object>{};
    if (readJsonFile(file, log) case final Map<String, Object?> data) {
      for (final MapEntry(:key, :value) in data.entries) {
        // A value that is no longer valid counts as "not chosen".
        if (value != null && _problem(key, value) == null) saved[key] = value;
      }
    }
    return ServerSettings._(config, file, saved);
  }

  final ServerConfig _config;
  final File _file;
  final Map<String, Object> _saved;

  static const _limits = {
    'minFreeGb': (1, 100000),
    'marginBefore': (0, 60),
    'marginAfter': (0, 180),
    'backupHours': (0, 24 * 90),
    'backupKeep': (1, 365),
    'maxConversions': (0, 16),
    'updateHours': (0, 720),
  };

  String get recordingsDir =>
      _saved['recordingsDir'] as String? ?? _config.recordingsDir;
  int get minFreeGb => _saved['minFreeGb'] as int? ?? _config.minFreeGb;

  /// Extra minutes before and after each recording.
  int get marginBefore => _saved['marginBefore'] as int? ?? defaultMarginBefore;
  int get marginAfter => _saved['marginAfter'] as int? ?? defaultMarginAfter;
  static const defaultMarginBefore = 2;
  static const defaultMarginAfter = 10;

  /// How many videos are converted together for browsers (zero = none).
  int get maxConversions =>
      _saved['maxConversions'] as int? ?? defaultMaxConversions;
  static const defaultMaxConversions = 2;

  /// Every how many hours to ask GitHub whether there is a new version (zero =
  /// never).
  int get updateHours => _saved['updateHours'] as int? ?? defaultUpdateHours;
  static const defaultUpdateHours = 6;

  /// Zero = never.
  int get backupHours =>
      _saved['backupHours'] as int? ?? _config.backupEvery.inHours;
  int get backupKeep => _saved['backupKeep'] as int? ?? _config.backupKeep;

  static String? _problem(String key, Object value) {
    if (key == 'recordingsDir') {
      return value is String && Directory(value).isAbsolute
          ? null
          : tr(
              'The folder must be written in full, for example /data/recordings',
              'La cartella va scritta per intero, per esempio /data/recordings',
            );
    }
    final limits = _limits[key];
    if (limits == null) {
      return tr('$key: unknown setting', '$key: impostazione sconosciuta');
    }
    final (min, max) = limits;
    return value is int && value >= min && value <= max
        ? null
        : tr(
            '$key: a whole number between $min and $max is needed',
            '$key: serve un numero intero tra $min e $max',
          );
  }

  /// Applies [changes] all together or none; `null` goes back to the starting
  /// value. Throws [FormatException] with a message to show.
  void update(Map<String, Object?> changes) {
    final next = {..._saved};
    for (final MapEntry(:key, :value) in changes.entries) {
      if (!_defaults.containsKey(key)) {
        throw FormatException(
          tr('$key: unknown setting', '$key: impostazione sconosciuta'),
        );
      }
      if (value != null) {
        if (_problem(key, value) case final problem?) {
          throw FormatException(problem);
        }
      }
      value == null ? next.remove(key) : next[key] = value;
    }
    if (next['recordingsDir'] case final String dir
        when dir != _saved['recordingsDir']) {
      _checkWritable(dir);
    }
    writeJsonFile(_file, next);
    _saved
      ..clear()
      ..addAll(next);
  }

  static void _checkWritable(String dir) {
    try {
      Directory(dir).createSync(recursive: true);
      File('$dir${Platform.pathSeparator}.palinsestra-write-test')
        ..writeAsStringSync('ok', flush: true)
        ..deleteSync();
    } on FileSystemException {
      throw FormatException(
        tr(
          'The server cannot write to that folder: check that it exists '
              'and its permissions (with Docker it must first be linked to the '
              'container)',
          'Il server non riesce a scrivere in quella cartella: controlla che '
              'esista e i permessi (con Docker va prima collegata al container)',
        ),
      );
    }
  }

  Map<String, Object> get _defaults => {
    'recordingsDir': _config.recordingsDir,
    'minFreeGb': _config.minFreeGb,
    'marginBefore': defaultMarginBefore,
    'marginAfter': defaultMarginAfter,
    'backupHours': _config.backupEvery.inHours,
    'backupKeep': _config.backupKeep,
    'maxConversions': defaultMaxConversions,
    'updateHours': defaultUpdateHours,
  };

  Map<String, Object?> toJson() => {
    'recordingsDir': recordingsDir,
    'minFreeGb': minFreeGb,
    'marginBefore': marginBefore,
    'marginAfter': marginAfter,
    'backupHours': backupHours,
    'backupKeep': backupKeep,
    'maxConversions': maxConversions,
    'updateHours': updateHours,
    'defaults': _defaults,
  };
}
