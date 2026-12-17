// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:math';

import 'loader.dart';
import 'source.dart';
import 'store.dart';

/// Esito di un giro del [RefreshScheduler].
final class RefreshEvent {
  const RefreshEvent({
    required this.playlists,
    required this.changed,
    required this.errors,
  });

  /// Playlist correnti delle sorgenti abilitate, nell'ordine dell'elenco:
  /// pronte per `LibraryBuilder.build`.
  final List<LoadedPlaylist> playlists;

  /// Sorgenti il cui contenuto o la cui configurazione sono cambiati (anche
  /// aggiunte, rimosse o disabilitate): se non è vuoto, la libreria va
  /// ricostruita.
  final Set<String> changed;

  /// Errori di questo giro, già senza credenziali. Una sorgente in errore
  /// ma con copia in cache compare qui **e** in [playlists].
  final Map<String, String> errors;

  bool get libraryChanged => changed.isNotEmpty;

  @override
  String toString() =>
      'RefreshEvent(${playlists.length} playlist, cambiate: $changed, '
      'errori: ${errors.keys})';
}

/// Attesa crescente tra i tentativi falliti: [base], 2×, 4×… fino a [max].
final class RetryBackoff {
  const RetryBackoff({
    this.base = const Duration(minutes: 1),
    this.max = const Duration(hours: 1),
  });

  final Duration base;
  final Duration max;

  /// Attesa dopo [failures] fallimenti consecutivi (≥ 1).
  Duration after(int failures) {
    final factor = pow(2, min(failures - 1, 30)).toInt();
    final ms = base.inMilliseconds * factor;
    return ms >= max.inMilliseconds || ms <= 0
        ? max
        : Duration(milliseconds: ms);
  }
}

/// Tiene aggiornate le playlist della libreria.
///
/// A ogni giro (ogni [tick], oppure con [refreshNow]) rilegge l'elenco delle
/// sorgenti dall'archivio e ricarica solo quelle che servono:
/// - mai caricate in questa sessione, o con indirizzo/tipo/User-Agent cambiati;
/// - file cambiati su disco o URL con l'intervallo scaduto
///   (`PlaylistLoader.hasChanged`).
///
/// Una sorgente che fallisce viene ritentata con attesa crescente
/// ([backoff]); nel frattempo resta in uso l'ultima copia valida. I giri non
/// si sovrappongono. Gli eventi arrivano su [events].
final class RefreshScheduler {
  RefreshScheduler({
    required this.store,
    required this.loader,
    this.tick = const Duration(minutes: 1),
    this.backoff = const RetryBackoff(),
    DateTime Function()? clock,
  }) : _now = clock ?? (() => DateTime.now().toUtc());

  final LibraryStore store;
  final PlaylistLoader loader;

  /// Ogni quanto controllare (i file costano solo una lettura dei metadati;
  /// gli URL si scaricano solo allo scadere del loro intervallo).
  final Duration tick;
  final RetryBackoff backoff;

  final DateTime Function() _now;
  final _events = StreamController<RefreshEvent>.broadcast();
  final _current = <String, LoadedPlaylist>{};
  final _failures = <String, int>{};
  final _retryAt = <String, DateTime>{};
  Timer? _timer;
  Future<RefreshEvent>? _running;

  /// Eventi di ogni giro (broadcast).
  Stream<RefreshEvent> get events => _events.stream;

  /// Playlist correnti, nell'ordine dell'elenco delle sorgenti abilitate.
  List<LoadedPlaylist> get playlists => _snapshot(_enabledSources());

  /// Quando una sorgente in errore verrà ritentata (`null` se non in errore).
  DateTime? retryAt(String sourceId) => _retryAt[sourceId];

  bool get isRunning => _timer != null;

  /// Primo giro subito, poi uno ogni [tick].
  Future<RefreshEvent> start() {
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
  Future<RefreshEvent> refresh() => _run(force: false, only: null);

  /// "Aggiorna ora", di una sorgente ([sourceId]) o di tutte: ignora
  /// intervalli e attese e scarica senza richiesta condizionale.
  Future<RefreshEvent> refreshNow({String? sourceId}) =>
      _run(force: true, only: sourceId);

  /// Se un giro è in corso si aspetta quello e poi se ne fa un altro, così
  /// una richiesta manuale non va mai persa.
  Future<RefreshEvent> _run({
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

  Future<RefreshEvent> _doRun({
    required bool force,
    required String? only,
  }) async {
    final sources = _enabledSources();
    final ids = {for (final s in sources) s.id};
    final changed = <String>{};
    final errors = <String, String>{};

    // Rimosse o disabilitate: escono dalla libreria.
    for (final id in _current.keys.toList()) {
      if (!ids.contains(id)) {
        _current.remove(id);
        _failures.remove(id);
        _retryAt.remove(id);
        changed.add(id);
      }
    }

    final now = _now();
    final todo = <PlaylistSource>[];
    for (final s in sources) {
      final prev = _current[s.id];
      if (only != null && s.id != only) {
        // Nome o priorità cambiati: stessa playlist, vista diversa.
        if (prev != null && prev.source != s) {
          _current[s.id] = LoadedPlaylist(s, prev.document);
          changed.add(s.id);
        }
        continue;
      }
      // Nuova o riconfigurata: subito, anche durante l'attesa dopo un errore.
      final fresh = force || prev == null || !prev.source.sameFetchAs(s);
      final waiting = _retryAt[s.id]?.isAfter(now) ?? false;
      if (fresh || (!waiting && loader.hasChanged(s))) {
        todo.add(s);
      } else if (prev.source != s) {
        _current[s.id] = LoadedPlaylist(s, prev.document);
        changed.add(s.id);
      }
    }

    final results = await Future.wait([
      for (final s in todo)
        loader
            .load(s, force: force)
            .then<Object>((l) => l, onError: (Object e) => e),
    ]);
    for (var i = 0; i < todo.length; i++) {
      final s = todo[i];
      final r = results[i];
      final prev = _current[s.id];
      if (r is SourceLoad) {
        // Confronto sui byte: un "Aggiorna ora" che riscarica lo stesso
        // contenuto non deve far ricostruire la libreria.
        if (prev == null ||
            !prev.source.sameFetchAs(s) ||
            !_sameBytes(prev, r.playlist)) {
          _current[s.id] = r.playlist;
          changed.add(s.id);
        } else if (prev.source != s) {
          _current[s.id] = LoadedPlaylist(s, prev.document);
          changed.add(s.id);
        }
        if (r.isFallback) {
          errors[s.id] = '${r.error}';
          _fail(s.id, now);
        } else {
          _failures.remove(s.id);
          _retryAt.remove(s.id);
        }
      } else {
        errors[s.id] = r is SourceLoadException ? '${r.cause}' : '$r';
        _fail(s.id, now);
      }
    }

    final event = RefreshEvent(
      playlists: _snapshot(sources),
      changed: changed,
      errors: errors,
    );
    if (!_events.isClosed) _events.add(event);
    return event;
  }

  void _fail(String id, DateTime now) {
    final n = (_failures[id] ?? 0) + 1;
    _failures[id] = n;
    _retryAt[id] = now.add(backoff.after(n));
  }

  List<PlaylistSource> _enabledSources() =>
      store.sources().where((s) => s.enabled).toList();

  List<LoadedPlaylist> _snapshot(List<PlaylistSource> sources) => [
    for (final s in sources)
      if (_current[s.id] case final p?) p,
  ];

  static bool _sameBytes(LoadedPlaylist a, LoadedPlaylist b) {
    final x = a.document.toBytes(), y = b.document.toBytes();
    if (x.length != y.length) return false;
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }
}
