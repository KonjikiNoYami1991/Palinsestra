// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Da dove viene il server installato: lo scrivono gli script in
/// `install.json`, accanto al programma.
final class ServerInstall {
  const ServerInstall({
    required this.commit,
    required this.date,
    required this.kind,
    this.command,
  });

  final String commit;
  final DateTime date;

  /// `linux` (systemd, anche in un container LXC) oppure `docker`.
  final String kind;

  /// Il comando che aggiorna a mano.
  final String? command;

  /// `null` se il file manca o è rovinato: il server non sa che versione è.
  static ServerInstall? read(File file) {
    try {
      if (jsonDecode(file.readAsStringSync())
          case {
                'commit': final String commit,
                'date': final String text,
                'kind': final String kind,
              } &&
              final all
          when RegExp(r'^[0-9a-f]{40,64}$').hasMatch(commit)) {
        final date = DateTime.tryParse(text);
        if (date == null) return null;
        return ServerInstall(
          commit: commit,
          date: date,
          kind: kind,
          command: all['command'] is String ? all['command'] as String : null,
        );
      }
    } on Object {
      // Come se non ci fosse.
    }
    return null;
  }
}

/// Aggiornamenti del server: che versione è, se ce n'è una nuova e, dove si
/// può, la richiesta di installarla.
///
/// Il server non ha i permessi per aggiornarsi e non li prende: lascia solo
/// un file vuoto, [request]. Lo vede systemd, che avvia come amministratore
/// sempre e solo lo script d'installazione (`palinsestra-update.service`).
/// Lo script racconta a che punto è in [jobDir], che il server può solo
/// leggere.
final class ServerUpdates {
  ServerUpdates({
    required this.install,
    required this.request,
    required this.jobDir,
    required this.hours,
    required this.log,
    Future<List<Object?>> Function(Uri uri)? fetch,
  }) : _fetch = fetch ?? _github;

  /// Il progetto su GitHub, pubblico: si legge senza accesso.
  static const repository = 'KonjikiNoYami1991/Palinsestra';

  /// Le parti del repository che finiscono nel server.
  static const parts = [
    'server',
    'packages',
    'vpn',
    'install',
    'sidecar/wltv_resolver',
  ];

  final ServerInstall? install;
  final File request;
  final Directory jobDir;

  /// Ogni quante ore controllare da solo (zero = mai).
  final int Function() hours;
  final void Function(String message) log;
  final Future<List<Object?>> Function(Uri uri) _fetch;

  /// `unknown`, `checking`, `current`, `available`, `failed`.
  String stage = 'unknown';

  /// Che cosa è cambiato, dal più recente.
  List<String> changes = const [];
  DateTime? latest;
  DateTime? checkedAt;
  String? problem;

  Timer? _timer;
  DateTime? _asked;

  /// Il pulsante «Aggiorna adesso» funziona solo dove lo script ha preparato
  /// systemd.
  bool get canRun => install?.kind == 'linux' && jobDir.existsSync();

  void start() => _schedule(const Duration(seconds: 40));

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, () async {
      if (hours() > 0) await check(quiet: true);
      _schedule(Duration(hours: hours() > 0 ? hours() : 6));
    });
  }

  void close() => _timer?.cancel();

  /// Chiede a GitHub che cosa è cambiato dopo la versione installata. Con
  /// [quiet] un errore (per esempio senza rete) non si mostra.
  Future<void> check({bool quiet = false}) async {
    final from = install;
    if (from == null || stage == 'checking') return;
    final before = stage;
    stage = 'checking';
    try {
      final found = <String, (DateTime, String)>{};
      for (final part in parts) {
        final list = await _fetch(
          Uri.https('api.github.com', '/repos/$repository/commits', {
            'sha': 'main',
            'path': part,
            'since': from.date
                .toUtc()
                .add(const Duration(seconds: 1))
                .toIso8601String(),
            'per_page': '30',
          }),
        );
        for (final item in list) {
          if (item
              case {
                'sha': final String sha,
                'commit': {
                  'message': final String message,
                  'committer': {'date': final String date},
                },
              }
              when sha != from.commit) {
            // Le unioni non dicono niente a chi legge.
            if (item['parents'] case final List<Object?> p when p.length > 1) {
              continue;
            }
            final at = DateTime.tryParse(date);
            if (at == null) continue;
            found[sha] = (at, const LineSplitter().convert(message).first);
          }
        }
      }
      final sorted = found.values.toList()
        ..sort((a, b) => b.$1.compareTo(a.$1));
      changes = [for (final (_, title) in sorted) title];
      latest = sorted.isEmpty ? null : sorted.first.$1;
      checkedAt = DateTime.now();
      problem = null;
      stage = sorted.isEmpty ? 'current' : 'available';
    } on Object catch (e) {
      log('Aggiornamenti: controllo non riuscito (${e.runtimeType})');
      if (quiet) {
        stage = before;
        return;
      }
      problem =
          'Non riesco a chiedere a GitHub se c\'è una versione nuova: '
          'controlla che il server arrivi a internet e riprova tra un po\'.';
      stage = 'failed';
    }
  }

  /// A che punto è l'aggiornamento chiesto dalla pagina.
  Map<String, Object?>? get job {
    final state = File('${jobDir.path}/state');
    String? step;
    DateTime? at;
    try {
      step = state.readAsStringSync().trim();
      at = state.lastModifiedSync();
    } on FileSystemException {
      // Mai fatto da qui.
    }
    if (request.existsSync()) {
      final asked = _asked ?? request.lastModifiedSync();
      if (DateTime.now().difference(asked) < const Duration(seconds: 30)) {
        return {'step': 'asked'};
      }
      // Nessuno l'ha raccolta: systemd non è stato preparato, o è fermo.
      try {
        request.deleteSync();
      } on FileSystemException {
        // Resta lì: non cambia nulla.
      }
      return {'step': 'ignored'};
    }
    if (step == null || step.isEmpty || step.length > 20) return null;
    return {
      'step': step,
      'at': at?.toUtc().toIso8601String(),
      if (step == 'failed') 'error': _lastError(),
    };
  }

  bool get running => switch (job?['step']) {
    null || 'done' || 'failed' || 'ignored' => false,
    _ => true,
  };

  /// Chiede l'aggiornamento. Chi chiama ha già controllato che sia il
  /// momento giusto (nessuna registrazione in corso).
  void ask() {
    request.writeAsStringSync('');
    _asked = DateTime.now();
    log('Aggiornamento chiesto dalla pagina di amministrazione');
  }

  /// La riga con cui lo script spiega perché si è fermato.
  String? _lastError() {
    try {
      final lines = const LineSplitter().convert(
        utf8.decode(
          File('${jobDir.path}/log.txt').readAsBytesSync(),
          allowMalformed: true,
        ),
      );
      return lines.lastWhere((l) => l.startsWith('✗ ')).substring(2);
    } on Object {
      return null;
    }
  }

  Map<String, Object?> toJson() => {
    'known': install != null,
    if (install case final i?) ...{
      'commit': i.commit.substring(0, 7),
      'date': i.date.toUtc().toIso8601String(),
      'kind': i.kind,
      'command': i.command,
    },
    'stage': stage,
    'changes': changes.take(30).toList(),
    'latest': latest?.toUtc().toIso8601String(),
    'checkedAt': checkedAt?.toUtc().toIso8601String(),
    'problem': problem,
    'canRun': canRun,
    'job': job,
  };

  static Future<List<Object?>> _github(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..findProxy = HttpClient.findProxyFromEnvironment
      ..userAgent = 'Palinsestra-Server';
    try {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 30));
      final text = await utf8.decodeStream(res);
      if (res.statusCode != HttpStatus.ok) {
        throw HttpException('GitHub ${res.statusCode}', uri: uri);
      }
      return jsonDecode(text) as List<Object?>;
    } finally {
      client.close(force: true);
    }
  }
}
