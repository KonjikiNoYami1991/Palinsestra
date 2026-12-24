// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:storage_core/storage_core.dart'
    show FtpException, NetworkOptions, RetryBackoff;

import 'store.dart';
import 'updater.dart';

/// Richiesta vera per una sorgente URL: indirizzo con le credenziali già
/// sostituite, intestazioni e valori segreti da togliere dai messaggi.
final class EpgRequest {
  const EpgRequest(
    this.url, {
    this.headers = const {},
    this.secrets = const [],
  });

  final Uri url;
  final Map<String, String> headers;
  final Iterable<String> secrets;
}

/// Prepara la richiesta di una sorgente (es. sostituisce `{{password}}` con
/// il valore del portachiavi).
typedef EpgRequestResolver = FutureOr<EpgRequest> Function(EpgFeed feed);

/// Esito di un giro dell'[EpgScheduler].
final class EpgRefreshEvent {
  const EpgRefreshEvent({
    required this.updated,
    required this.errors,
    this.pruned = 0,
  });

  /// Sorgenti con dati nuovi importati in questo giro.
  final Set<String> updated;

  /// Errori di questo giro (senza credenziali). I dati precedenti restano.
  final Map<String, String> errors;

  /// Programmi vecchi eliminati ([EpgScheduler.keepPast]).
  final int pruned;

  /// La guida va ridisegnata.
  bool get guideChanged => updated.isNotEmpty || pruned > 0;

  @override
  String toString() =>
      'EpgRefreshEvent(aggiornate: $updated, errori: ${errors.keys}, '
      'eliminati: $pruned)';
}

/// Tiene aggiornata la guida: legge le sorgenti configurate
/// (`EpgStore.saveFeed`) e a ogni giro (ogni [tick], o con [refreshNow])
/// aggiorna solo quelle che servono:
/// - **URL:** mai scaricate, indirizzo cambiato o intervallo scaduto
///   (richiesta condizionale: con `304` non si scarica nulla);
/// - **file:** data di modifica o dimensione cambiate.
///
/// Una sorgente che fallisce resta con i dati di prima e viene ritentata con
/// attesa crescente ([backoff]). Le importazioni sono una alla volta (la
/// connessione SQLite è una sola) e i giri non si sovrappongono. Dopo gli
/// aggiornamenti si eliminano i programmi finiti da più di [keepPast].
final class EpgScheduler {
  EpgScheduler({
    required this.store,
    required this.updater,
    this.tick = const Duration(minutes: 1),
    this.backoff = const RetryBackoff(base: Duration(minutes: 5)),
    this.keepPast = const Duration(days: 1),
    EpgRequestResolver? resolve,
    this.route,
    DateTime Function()? clock,
  }) : _resolve = resolve ?? _plain,
       _now = clock ?? (() => DateTime.now().toUtc());

  final EpgStore store;
  final EpgUpdater updater;
  final Duration tick;
  final RetryBackoff backoff;

  /// Quanto passato tenere nella guida (`null`: tutto).
  final Duration? keepPast;

  /// Per conto di chi si scarica una sorgente (vedi `NetworkOptions.via`).
  final List<String> Function(String feedName)? route;

  final EpgRequestResolver _resolve;
  final DateTime Function() _now;
  final _events = StreamController<EpgRefreshEvent>.broadcast();
  final _seen = <String, EpgFeed>{};
  final _failures = <String, int>{};
  final _retryAt = <String, DateTime>{};
  DateTime? _lastPrune;
  Timer? _timer;
  Future<EpgRefreshEvent>? _running;

  static EpgRequest _plain(EpgFeed f) => EpgRequest(Uri.parse(f.location));

  /// Pulizia dei programmi vecchi al massimo una volta ogni tanto, anche
  /// senza aggiornamenti.
  static const _pruneEvery = Duration(hours: 1);

  /// Eventi di ogni giro (broadcast).
  Stream<EpgRefreshEvent> get events => _events.stream;

  /// Quando una sorgente in errore verrà ritentata (`null` se non in errore).
  DateTime? retryAt(String name) => _retryAt[name];

  bool get isRunning => _timer != null;

  /// Primo giro subito, poi uno ogni [tick].
  Future<EpgRefreshEvent> start() {
    _timer ??= Timer.periodic(tick, (_) => refresh());
    return refresh();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Ferma il pianificatore e chiude [events].
  Future<void> dispose() async {
    stop();
    await _running;
    await _events.close();
  }

  /// Giro automatico: solo ciò che serve, rispettando le attese dopo gli errori.
  Future<EpgRefreshEvent> refresh() => _run(force: false, only: null);

  /// "Aggiorna ora", di una sorgente ([name]) o di tutte: ignora intervalli
  /// e attese, e scarica senza richiesta condizionale.
  Future<EpgRefreshEvent> refreshNow({String? name}) =>
      _run(force: true, only: name);

  Future<EpgRefreshEvent> _run({
    required bool force,
    required String? only,
  }) async {
    while (_running != null) {
      await _running;
    }
    final run = _doRun(force: force, only: only);
    _running = run;
    try {
      return await run;
    } finally {
      _running = null;
    }
  }

  Future<EpgRefreshEvent> _doRun({
    required bool force,
    required String? only,
  }) async {
    final now = _now();
    final updated = <String>{};
    final errors = <String, String>{};
    final feeds = store.feeds();
    final names = {for (final f in feeds) f.name};
    for (final gone in _seen.keys.where((n) => !names.contains(n)).toList()) {
      _seen.remove(gone);
      _failures.remove(gone);
      _retryAt.remove(gone);
    }

    for (final feed in feeds) {
      if (only != null && feed.name != only) continue;
      final before = _seen[feed.name];
      _seen[feed.name] = feed;
      // Indirizzo o tipo cambiati durante la sessione: subito, senza attese.
      final fresh =
          force ||
          (before != null &&
              (before.kind != feed.kind || before.location != feed.location));
      final wait = _retryAt[feed.name];
      if (!fresh && wait != null && now.isBefore(wait)) continue;
      if (!fresh && !_due(feed, now)) continue;

      EpgRequest? request;
      try {
        final EpgUpdateResult result;
        switch (feed.kind) {
          case EpgFeedKind.file:
            result = await updater.importFile(
              feed.name,
              feed.location,
              force: force,
            );
          case EpgFeedKind.url:
            request = await _resolve(feed);
            final EpgRequest(:url, :headers) = request;
            result = await NetworkOptions.via(
              route?.call(feed.name) ?? const [],
              () => updater.update(
                feed.name,
                url,
                force: force,
                savedUrl: feed.location,
                headers: headers,
              ),
            );
        }
        _failures.remove(feed.name);
        _retryAt.remove(feed.name);
        if (result.status == EpgUpdateStatus.updated) updated.add(feed.name);
      } catch (e) {
        final message = _describe(e, feed, request);
        store.markFailed(feed.name, message);
        errors[feed.name] = message;
        final n = (_failures[feed.name] ?? 0) + 1;
        _failures[feed.name] = n;
        _retryAt[feed.name] = now.add(backoff.after(n));
      }
    }

    var pruned = 0;
    if (keepPast case final keep?) {
      final last = _lastPrune;
      if (updated.isNotEmpty ||
          last == null ||
          !now.isBefore(last.add(_pruneEvery))) {
        pruned = store.pruneBefore(now.subtract(keep));
        _lastPrune = now;
      }
    }

    final event = EpgRefreshEvent(
      updated: updated,
      errors: errors,
      pruned: pruned,
    );
    if (!_events.isClosed) _events.add(event);
    return event;
  }

  bool _due(EpgFeed feed, DateTime now) {
    final info = store.sourceInfo(feed.name);
    switch (feed.kind) {
      case EpgFeedKind.file:
        // `null`: file sparito; si prova lo stesso per registrare l'errore.
        return updater.fileChanged(feed.name, feed.location) ?? true;
      case EpgFeedKind.url:
        final checked = info?.checkedAt;
        if (checked == null ||
            info!.importedAt == null ||
            info.url != feed.location) {
          return true;
        }
        final every = feed.refreshInterval;
        return every != null && !now.isBefore(checked.add(every));
    }
  }

  /// Messaggio d'errore senza credenziali.
  static String _describe(Object e, EpgFeed feed, EpgRequest? request) {
    var text = switch (e) {
      EpgHttpException(:final statusCode) => 'HTTP $statusCode',
      FtpException() => e.toString(),
      TimeoutException() => 'Nessun dato dal server',
      SocketException(:final message, :final osError) =>
        'Rete: ${osError?.message ?? message}',
      // Su Windows un collegamento rifiutato può arrivare così.
      OSError(:final message) => 'Rete: $message',
      HandshakeException() => 'Errore TLS/certificato',
      HttpException(:final message) => 'HTTP: $message',
      FileSystemException(:final message, :final osError) =>
        'File: ${osError?.message ?? message}',
      FormatException(:final message) => 'XMLTV non valido: $message',
      StateError(:final message) => message,
      _ => e.runtimeType.toString(),
    };
    if (request != null) {
      text = text.replaceAll(request.url.toString(), feed.location);
      final secrets = {
        for (final s in request.secrets)
          if (s.length >= 3) ...[s, Uri.encodeComponent(s)],
      }.toList()..sort((a, b) => b.length.compareTo(a.length));
      for (final s in secrets) {
        text = text.replaceAll(s, '***');
      }
    }
    return text;
  }
}
