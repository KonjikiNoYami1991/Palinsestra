// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:storage_core/storage_core.dart' show RetryBackoff;

import 'package:m3u_core/m3u_core.dart';

import 'derived.dart';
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

  /// Per ogni figlia: versione dello stato e documenti delle madri usati
  /// all'ultima sincronizzazione (se non cambiano, non si rifà).
  final _derivedSig = <String, (int, List<M3uDocument?>)>{};
  Set<String> _published = {};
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
  /// intervalli e attese e scarica senza richiesta condizionale. Per una
  /// playlist derivata vuol dire "Aggiorna dalle madri ora" (anche se è una
  /// copia ferma).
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
    final enabledIds = {for (final s in sources) s.id};
    // Servono anche le madri (pure disattivate) delle figlie attive: così
    // si può tenere attivo solo il "mischione".
    final parentsOf = store.derivedParents();
    final neededIds = {...enabledIds};
    for (final id in enabledIds) {
      if (parentsOf.containsKey(id)) {
        neededIds.addAll(ancestorsOf(id, parentsOf));
      }
    }
    final needed = [
      for (final s in store.sources())
        if (neededIds.contains(s.id)) s,
    ];
    final changed = <String>{};
    final errors = <String, String>{};

    // Rimosse o disabilitate: escono dalla libreria.
    for (final id in _current.keys.toList()) {
      if (!neededIds.contains(id)) {
        _current.remove(id);
        _failures.remove(id);
        _retryAt.remove(id);
        _derivedSig.remove(id);
        changed.add(id);
      }
    }

    final now = _now();
    // "Aggiorna ora" di una figlia: anche le sue madri, se non sono ancora
    // caricate o sono cambiate (senza forzarle).
    final onlyWith = only == null
        ? null
        : {only, ...ancestorsOf(only, parentsOf)};
    final todo = <PlaylistSource>[];
    for (final s in needed) {
      if (s.kind == SourceKind.derived) continue;
      final prev = _current[s.id];
      if (onlyWith != null && !onlyWith.contains(s.id)) {
        // Nome o priorità cambiati: stessa playlist, vista diversa.
        if (prev != null && prev.source != s) {
          _current[s.id] = LoadedPlaylist(s, prev.document);
          changed.add(s.id);
        }
        continue;
      }
      // Nuova o riconfigurata: subito, anche durante l'attesa dopo un errore.
      final forced = force && (only == null || s.id == only);
      final fresh = forced || prev == null || !prev.source.sameFetchAs(s);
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
            .load(s, force: force && (only == null || s.id == only))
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

    _syncDerived(needed, parentsOf, now, changed, pull: force ? only : '');

    // Una madre caricata solo per le figlie non tocca la libreria; conta
    // invece chi entra o esce dalla libreria.
    final playlists = _snapshot(sources);
    final published = {for (final p in playlists) p.source.id};
    changed
      ..retainWhere(published.contains)
      ..addAll(_published.difference(published))
      ..addAll(published.difference(_published));
    _published = published;
    final event = RefreshEvent(
      playlists: playlists,
      changed: changed,
      errors: errors,
    );
    if (!_events.isClosed) _events.add(event);
    return event;
  }

  /// Sincronizza le figlie con le madri, ogni madre prima delle sue figlie.
  /// [pull]: figlia da aggiornare anche se ferma (`null` = tutte, `''` =
  /// nessuna).
  void _syncDerived(
    List<PlaylistSource> needed,
    Map<String, Set<String>> parentsOf,
    DateTime now,
    Set<String> changed, {
    required String? pull,
  }) {
    final byId = {for (final s in needed) s.id: s};
    for (final id in derivedOrder(parentsOf)) {
      final s = byId[id];
      if (s == null) continue;
      final state = store.derivedState(id);
      if (state == null) continue;
      final docs = <String, M3uDocument>{
        for (final p in state.parentIds)
          if (_current[p] case final lp?) p: lp.document,
      };
      final sig = [for (final p in state.parentIds) docs[p]];
      final prev = _current[id];
      final pulled = pull == null || pull == id;
      final old = _derivedSig[id];
      if (!pulled &&
          prev != null &&
          old != null &&
          old.$1 == state.version &&
          _sameDocs(old.$2, sig)) {
        if (prev.source != s) {
          _current[id] = LoadedPlaylist(s, prev.document);
          changed.add(id);
        }
        continue;
      }
      final bytes = state.document.toBytes();
      final meta = state.encodeMeta();
      syncDerived(state, docs, pull: pulled);
      final after = state.document.toBytes();
      final updated = !_equal(bytes, after);
      if (updated || meta != state.encodeMeta()) {
        store.saveDerivedState(
          state,
          label: 'Aggiornata dalle playlist di partenza',
          auto: true,
        );
      }
      _derivedSig[id] = (state.version, sig);
      final st = store.sourceStatus(id);
      store.saveSourceStatus(
        id,
        SourceStatus(
          checkedAt: now,
          updatedAt: updated || st?.updatedAt == null ? now : st!.updatedAt,
          entries: state.document.entries.length,
        ),
      );
      if (prev == null ||
          prev.source != s ||
          !_equal(prev.document.toBytes(), after)) {
        _current[id] = LoadedPlaylist(s, state.document);
        changed.add(id);
      }
    }
  }

  static bool _sameDocs(List<M3uDocument?> a, List<M3uDocument?> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  void _fail(String id, DateTime now) {
    final n = (_failures[id] ?? 0) + 1;
    _failures[id] = n;
    _retryAt[id] = now.add(backoff.after(n));
  }

  List<PlaylistSource> _enabledSources() =>
      store.sources().where((s) => s.enabled).toList();

  List<LoadedPlaylist> _snapshot(List<PlaylistSource> sources) => [
    for (final s in sources) ?_current[s.id],
  ];

  static bool _sameBytes(LoadedPlaylist a, LoadedPlaylist b) =>
      _equal(a.document.toBytes(), b.document.toBytes());

  static bool _equal(List<int> x, List<int> y) {
    if (x.length != y.length) return false;
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }
}
