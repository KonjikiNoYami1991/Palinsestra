// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra_server/palinsestra_server.dart';
import 'package:storage_core/language.dart';

/// Usage: `palinsestra_server [serve|healthcheck]` (default: `serve`).
Future<void> main(List<String> args) async {
  try {
    switch (args) {
      case [] || ['serve']:
        await _guarded(_serve);
      case ['healthcheck']:
        exit(await _healthy() ? 0 : 1);
      default:
        stderr.writeln(
          tr(
            'Usage: palinsestra_server [serve|healthcheck]',
            'Uso: palinsestra_server [serve|healthcheck]',
          ),
        );
        exit(64);
    }
  } on FormatException catch (e) {
    stderr.writeln(
      tr(
        'Invalid configuration: ${e.message}',
        'Configurazione non valida: ${e.message}',
      ),
    );
    exit(78);
  } on FileSystemException catch (e) {
    stderr.writeln('${e.message} ${e.path ?? ''}');
    exit(74);
  } on SocketException catch (e) {
    stderr.writeln(
      tr(
        'Port not available: ${e.message}',
        'Porta non disponibile: ${e.message}',
      ),
    );
    exit(69);
  }
}

/// An error nobody was waiting for (a disk that fills up, a connection that
/// drops at a bad moment) must not switch the server off for everyone: it goes
/// in the log. Those of [body] itself, such as a port in use, come out of here.
Future<void> _guarded(Future<void> Function() body) {
  final end = Completer<void>();
  runZonedGuarded(
    () async {
      try {
        await body();
        end.complete();
      } on Object catch (e, trace) {
        end.completeError(e, trace);
      }
    },
    (e, trace) => _log(
      tr(
        'Unexpected error, the server goes on: $e\n$trace',
        'Errore imprevisto, il server continua: $e\n$trace',
      ),
    ),
  );
  return end.future;
}

void _log(String message) =>
    print('${DateTime.now().toIso8601String().substring(0, 19)} $message');

Future<void> _serve() async {
  final config = ServerConfig.fromEnvironment();
  config.dataDir.ensure();
  final tokenFile = File('${config.dataDir.root}/server-token');
  final tokens = AccessTokens.load(config.token, tokenFile);
  // If the start stops halfway, the log says where.
  _log(tr('Opening the archives…', 'Apro gli archivi…'));
  final backend = await Backend.spawn(
    _opening(config.backupDir),
    credentials: ServerVault.fromEnvironment(),
    log: _log,
  );
  (await backend.notices()).forEach(_log);
  final server = await PalinsestraServer.start(
    config,
    backend: backend,
    tokens: tokens,
    hub: StreamHub(resolver: _resolver()),
    log: _log,
  );
  _log(
    tr(
      'Palinsestra Server listening on port ${server.port}',
      'Palinsestra Server in ascolto sulla porta ${server.port}',
    ),
  );
  if (config.token == null) {
    _log(
      tr(
        'Administration token in ${tokenFile.path}',
        'Token di amministrazione in ${tokenFile.path}',
      ),
    );
  }
  // `docker stop` and systemd send SIGTERM.
  final stop = Completer<void>();
  void ask(ProcessSignal _) {
    if (!stop.isCompleted) stop.complete();
  }

  ProcessSignal.sigint.watch().listen(ask);
  if (!Platform.isWindows) ProcessSignal.sigterm.watch().listen(ask);
  await stop.future;
  _log(tr('Closing…', 'Chiusura…'));
  await server.close();
  exit(0);
}

/// Outside [_serve], so the function sent to the isolate carries only the path.
ServicesFactory _opening(String backups) =>
    (vault) => AppServices.open(vault, copies: [backups]);

/// WorldLiveTV sidecar already started elsewhere (usually another container).
PluginResolver? _resolver() {
  final url = Platform.environment['PALINSESTRA_WLTV_URL']?.trim() ?? '';
  if (url.isEmpty) return null;
  final uri = Uri.tryParse(url);
  if (uri == null || !url.startsWith(RegExp('https?://')) || uri.host.isEmpty) {
    throw FormatException(
      tr(
        'PALINSESTRA_WLTV_URL: invalid address',
        'PALINSESTRA_WLTV_URL: indirizzo non valido',
      ),
    );
  }
  final token = Platform.environment['PALINSESTRA_WLTV_TOKEN']?.trim() ?? '';
  return WltvClient(uri, token);
}

/// For Docker's `HEALTHCHECK`: the image does not contain curl.
Future<bool> _healthy() async {
  final config = ServerConfig.fromEnvironment();
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  try {
    final any = const {'0.0.0.0', '::', ''}.contains(config.host);
    final req = await client.get(
      any ? '127.0.0.1' : config.host,
      config.port,
      '/health',
    );
    final res = await req.close().timeout(const Duration(seconds: 5));
    await res.drain<void>();
    return res.statusCode == HttpStatus.ok;
  } on Exception {
    return false;
  } finally {
    client.close(force: true);
  }
}
