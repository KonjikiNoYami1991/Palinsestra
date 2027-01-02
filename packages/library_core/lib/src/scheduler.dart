// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:storage_core/storage_core.dart' show RetryBackoff;

import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/language.dart';

import 'derived.dart';
import 'loader.dart';
import 'source.dart';
import 'store.dart';

/// Outcome of a round of the [RefreshScheduler].
final class RefreshEvent {
  const RefreshEvent({
    required this.playlists,
    required this.changed,
    required this.errors,
  });

  /// Current playlists of the enabled sources, in list order:
  /// ready for `LibraryBuilder.build`.
  final List<LoadedPlaylist> playlists;

  /// Sources whose content or configuration changed (added, removed or disabled
  /// ones too): if it is not empty, the library must be rebuilt.
  final Set<String> changed;

  /// Errors of this round, already without credentials. A source with an error
  /// but with a cached copy appears here **and** in [playlists].
  final Map<String, String> errors;

  bool get libraryChanged => changed.isNotEmpty;

  @override
  String toString() =>
      'RefreshEvent(${playlists.length} playlists, changed: $changed, '
      'errors: ${errors.keys})';
}

/// Keeps the library's playlists up to date.
///
/// At every round (every [tick], or with [refreshNow]) it rereads the list of
/// sources from the database and reloads only those that need it:
/// - never loaded in this session, or with a changed address/type/User-Agent;
/// - files changed on disk or URLs whose interval has expired
///   (`PlaylistLoader.hasChanged`).
///
/// A source that fails is retried with a growing wait ([backoff]); in the
/// meantime the last valid copy stays in use. Rounds do not overlap. Events
/// arrive on [events].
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

  /// How often to check (files only cost a metadata read; URLs are downloaded
  /// only when their interval expires).
  final Duration tick;
  final RetryBackoff backoff;

  final DateTime Function() _now;
  final _events = StreamController<RefreshEvent>.broadcast();
  final _current = <String, LoadedPlaylist>{};
  final _failures = <String, int>{};
  final _retryAt = <String, DateTime>{};

  /// For each child: version of the state and documents of the parents used at
  /// the last synchronisation (if they do not change, it is not redone).
  final _derivedSig = <String, (int, List<M3uDocument?>)>{};
  Set<String> _published = {};

  /// Loaded by [showCopies] and not checked yet.
  final _unchecked = <String>{};
  Timer? _timer;
  Future<RefreshEvent>? _running;

  /// Events of every round (broadcast).
  Stream<RefreshEvent> get events => _events.stream;

  /// Current playlists, in the order of the list of enabled sources.
  List<LoadedPlaylist> get playlists => _snapshot(_enabledSources());

  /// When a source in error will be retried (`null` if not in error).
  DateTime? retryAt(String sourceId) => _retryAt[sourceId];

  bool get isRunning => _timer != null;

  /// Before [start]: the playlists as they were last time, from the copies on
  /// disk. Network and keychain can take long (or wait for the user), and
  /// meanwhile the library must not look empty. The first round checks them
  /// all anyway.
  RefreshEvent showCopies() {
    final sources = _enabledSources();
    for (final s in sources) {
      if (_current.containsKey(s.id)) continue;
      final copy = s.kind == SourceKind.derived
          ? switch (store.derivedState(s.id)) {
              final state? => LoadedPlaylist(s, state.document),
              _ => null,
            }
          : loader.cached(s);
      if (copy == null) continue;
      _current[s.id] = copy;
      _unchecked.add(s.id);
    }
    final playlists = _snapshot(sources);
    final shown = {for (final p in playlists) p.source.id};
    final changed = shown.difference(_published);
    _published = shown;
    return RefreshEvent(
      playlists: playlists,
      changed: changed,
      errors: const {},
    );
  }

  /// First round at once, then one every [tick].
  Future<RefreshEvent> start() {
    _timer ??= Timer.periodic(tick, (_) => refresh());
    return refresh();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Stops the scheduler and closes [events].
  Future<void> dispose() async {
    stop();
    await _running;
    await _events.close();
  }

  /// Automatic round: only what is needed, respecting the waits after errors.
  Future<RefreshEvent> refresh() => _run(force: false, only: null);

  /// "Update now", of one source ([sourceId]) or of all: ignores intervals and
  /// waits and downloads without a conditional request. For a derived playlist
  /// it means "Update from the parents now" (even if it is a frozen copy).
  Future<RefreshEvent> refreshNow({String? sourceId}) =>
      _run(force: true, only: sourceId);

  /// If a round is under way it is waited for and then another one is done, so
  /// a manual request is never lost.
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
    // The parents (even when off) of the active children are needed too: this
    // way only the mix can be kept on.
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

    // Removed or disabled: they leave the library.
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
    // "Update now" of a child: its parents too, if they are not loaded yet or
    // have changed (without forcing them).
    final onlyWith = only == null
        ? null
        : {only, ...ancestorsOf(only, parentsOf)};
    final todo = <PlaylistSource>[];
    for (final s in needed) {
      if (s.kind == SourceKind.derived) continue;
      final prev = _current[s.id];
      if (onlyWith != null && !onlyWith.contains(s.id)) {
        // Name or priority changed: same playlist, different view.
        if (prev != null && prev.source != s) {
          _current[s.id] = LoadedPlaylist(s, prev.document);
          changed.add(s.id);
        }
        continue;
      }
      // New or reconfigured: right away, even during the wait after an error.
      final forced = force && (only == null || s.id == only);
      final fresh =
          _unchecked.remove(s.id) ||
          forced ||
          prev == null ||
          !prev.source.sameFetchAs(s);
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
        // Comparison on the bytes: an "Update now" that downloads the same
        // content again must not cause the library to be rebuilt.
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

    // A parent loaded only for its children does not touch the library; what
    // counts is who enters or leaves the library.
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

  /// Synchronises the children with the parents, every parent before its
  /// children. [pull]: child to update even if frozen (`null` = all, `''` =
  /// none).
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
          label: tr(
            'Updated from the parent playlists',
            'Aggiornata dalle playlist di partenza',
          ),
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
