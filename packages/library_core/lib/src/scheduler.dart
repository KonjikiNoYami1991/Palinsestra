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
    this.number,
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

  /// Grows with every round, so that an older one is never taken for news;
  /// `null` if it is not the outcome of a round.
  final int? number;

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
/// meantime the last valid copy stays in use. Every source is downloaded on its
/// own, once at a time: a round waits for what was asked for, and for the rest no
/// longer than [patience]. Events arrive on [events].
final class RefreshScheduler {
  RefreshScheduler({
    required this.store,
    required this.loader,
    this.tick = const Duration(minutes: 1),
    this.backoff = const RetryBackoff(),
    this.patience = const Duration(seconds: 10),
    DateTime Function()? clock,
  }) : _now = clock ?? (() => DateTime.now().toUtc());

  final LibraryStore store;
  final PlaylistLoader loader;

  /// How often to check (files only cost a metadata read; URLs are downloaded
  /// only when their interval expires).
  final Duration tick;
  final RetryBackoff backoff;

  /// How long a round waits for the sources nobody asked for.
  final Duration patience;

  final DateTime Function() _now;
  final _events = StreamController<RefreshEvent>.broadcast();
  final _current = <String, LoadedPlaylist>{};
  final _failures = <String, int>{};
  final _retryAt = <String, DateTime>{};

  /// The last configuration each source was loaded with in this session.
  final _tried = <String, PlaylistSource>{};

  /// Downloads in progress.
  final _loading = <String, _Loading>{};
  final _rounds = <Future<void>>{};
  bool _disposed = false;

  /// What happened since the last event.
  var _changed = <String>{};
  var _errors = <String, String>{};
  var _number = 0;

  /// For each child: version of the state, parents and their documents at the
  /// last synchronisation (if they do not change, it is not redone).
  final _derivedSig = <String, (int, List<String>, List<M3uDocument?>)>{};
  Set<String> _published = {};

  /// Loaded by [showCopies] and not checked yet.
  final _unchecked = <String>{};
  Timer? _timer;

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

  /// First round at once, then one every [tick]. It ends within [patience], also
  /// with sources never loaded before.
  Future<RefreshEvent> start() {
    _timer ??= Timer.periodic(tick, (_) => refresh());
    return _run(force: false, only: null, starting: true);
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Stops the scheduler and closes [events]. What is being downloaded is given
  /// up: it is tried again next time.
  Future<void> dispose() async {
    stop();
    _disposed = true;
    if (_rounds.isNotEmpty) loader.abort();
    await Future.wait(_rounds.toList())
        .timeout(const Duration(seconds: 5), onTimeout: () => const []);
    await _events.close();
  }

  /// Automatic round: only what is needed, respecting the waits after errors.
  Future<RefreshEvent> refresh() => _run(force: false, only: null);

  /// "Update now", of one source ([sourceId]) or of all: ignores intervals and
  /// waits and downloads without a conditional request. For a derived playlist
  /// it means "Update from the parents now" (even if it is a frozen copy).
  Future<RefreshEvent> refreshNow({String? sourceId}) =>
      _run(force: true, only: sourceId);

  Future<RefreshEvent> _run({
    required bool force,
    required String? only,
    bool starting = false,
  }) => _tracked(_doRun(force: force, only: only, starting: starting));

  /// Remembered until it ends, for [dispose].
  Future<T> _tracked<T>(Future<T> work) {
    late final Future<void> end;
    void forget(Object? _) => _rounds.remove(end);
    end = work.then<void>(forget, onError: forget);
    _rounds.add(end);
    return work;
  }

  /// Starts the downloads that are needed and waits for the ones asked for. The
  /// others have [patience] and then arrive with an event of their own: a server
  /// that does not answer must not stop everybody else.
  Future<RefreshEvent> _doRun({
    required bool force,
    required String? only,
    required bool starting,
  }) async {
    final (:asked, :others) = _begin(force: force, only: only);
    final pull = force ? only : '';
    final all = Future.wait([...asked, ...others]);
    final inTime = await all
        .then((_) => true)
        .timeout(patience, onTimeout: () => false);
    if (inTime) return _finish(pull: pull);
    final soFar = _finish(pull: '');
    if (!starting && asked.isNotEmpty) {
      await Future.wait(asked);
      unawaited(_tracked(all.then((_) => _finish(pull: ''))));
      return _finish(pull: pull);
    }
    unawaited(_tracked(all.then((_) => _finish(pull: pull))));
    return soFar;
  }

  /// The sources that count now: those enabled and the parents, even when off,
  /// of the active children (this way only the mix can be kept on).
  ({
    List<PlaylistSource> enabled,
    List<PlaylistSource> needed,
    Map<String, Set<String>> parentsOf,
  })
  _sources() {
    final all = store.sources();
    final enabled = [
      for (final s in all)
        if (s.enabled) s,
    ];
    final parentsOf = store.derivedParents();
    final ids = {for (final s in enabled) s.id};
    for (final s in enabled) {
      if (parentsOf.containsKey(s.id)) ids.addAll(ancestorsOf(s.id, parentsOf));
    }
    return (
      enabled: enabled,
      needed: [
        for (final s in all)
          if (ids.contains(s.id)) s,
      ],
      parentsOf: parentsOf,
    );
  }

  /// Starts what must be downloaded: `asked` is new, changed or the one wanted by
  /// the user, `others` were only due.
  ({List<Future<void>> asked, List<Future<void>> others}) _begin({
    required bool force,
    required String? only,
  }) {
    final (:enabled, :needed, :parentsOf) = _sources();
    final neededIds = {for (final s in needed) s.id};

    // Removed or disabled: they leave the library.
    _tried.removeWhere((id, _) => !neededIds.contains(id));
    for (final id in _current.keys.toList()) {
      if (!neededIds.contains(id)) {
        _current.remove(id);
        _failures.remove(id);
        _retryAt.remove(id);
        _derivedSig.remove(id);
        _changed.add(id);
      }
    }

    final now = _now();
    // "Update now" of a child: its parents too, if they are not loaded yet or
    // have changed (without forcing them).
    final onlyWith = only == null
        ? null
        : {only, ...ancestorsOf(only, parentsOf)};
    final asked = <Future<void>>[], others = <Future<void>>[];
    for (final s in needed) {
      if (s.kind == SourceKind.derived) continue;
      final prev = _current[s.id];
      if (prev != null && prev.source.sameFetchAs(s) && prev.source != s) {
        // Name or priority changed: same playlist, different view.
        _current[s.id] = LoadedPlaylist(s, prev.document);
        _changed.add(s.id);
      }
      if (onlyWith != null && !onlyWith.contains(s.id)) continue;
      // New or reconfigured: right away, even during the wait after an error.
      final forced = force && (only == null || s.id == only);
      final isNew = !(_tried[s.id]?.sameFetchAs(s) ?? false);
      final waiting = _retryAt[s.id]?.isAfter(now) ?? false;
      final certain =
          _unchecked.remove(s.id) ||
          forced ||
          isNew ||
          !waiting && prev?.source.sameFetchAs(s) != true;
      if (!certain && (waiting || !loader.mayHaveChanged(s))) continue;
      final busy = _loading[s.id];
      if (busy != null && !forced && busy.source.sameFetchAs(s)) continue;
      _tried[s.id] = s;
      (only != null || isNew ? asked : others).add(
        _load(s, force: forced, certain: certain),
      );
    }
    return (asked: asked, others: others);
  }

  /// Loads [s] when its previous download has ended, and puts the outcome in
  /// place as soon as there is one. Without [certain] a file is read again only
  /// if it changed.
  Future<void> _load(
    PlaylistSource s, {
    required bool force,
    required bool certain,
  }) {
    final before = _loading[s.id]?.done;
    final done = () async {
      await before?.then((_) {}, onError: (_) {});
      if (_disposed) return;
      Object result;
      try {
        if (!certain && !await loader.hasChanged(s)) return;
        result = await loader.load(s, force: force);
      } on Object catch (e) {
        result = e;
      }
      if (!_disposed) _settle(s, result);
    }();
    final mine = _Loading(s, done);
    _loading[s.id] = mine;
    return done.whenComplete(() {
      if (identical(_loading[s.id], mine)) _loading.remove(s.id);
    });
  }

  /// The outcome of the download of [asked]: a [SourceLoad] or the error.
  void _settle(PlaylistSource asked, Object result) {
    final s = store.sources().where((x) => x.id == asked.id).firstOrNull;
    if (s == null) return loader.forget(asked.id); // Removed in the meantime.
    // Changed in the meantime: this is the content of another address.
    if (!s.sameFetchAs(asked)) return;
    final now = _now();
    final prev = _current[s.id];
    if (result is SourceLoad) {
      // Comparison on the bytes: an "Update now" that downloads the same
      // content again must not cause the library to be rebuilt.
      if (prev == null ||
          !prev.source.sameFetchAs(s) ||
          !_sameBytes(prev, result.playlist)) {
        _current[s.id] = LoadedPlaylist(s, result.playlist.document);
        _changed.add(s.id);
      } else if (prev.source != s) {
        _current[s.id] = LoadedPlaylist(s, prev.document);
        _changed.add(s.id);
      }
      if (result.isFallback) {
        _errors[s.id] = '${result.error}';
        _fail(s.id, now);
      } else {
        _errors.remove(s.id);
        _failures.remove(s.id);
        _retryAt.remove(s.id);
      }
    } else {
      _errors[s.id] = result is SourceLoadException
          ? '${result.cause}'
          : '$result';
      _fail(s.id, now);
    }
  }

  /// Brings the children up to date and tells what changed since the last event.
  RefreshEvent _finish({required String? pull}) {
    final changed = _changed, errors = _errors;
    _changed = {};
    _errors = {};
    if (_disposed) {
      return RefreshEvent(
        playlists: const [],
        changed: const {},
        errors: errors,
      );
    }
    final (:enabled, :needed, :parentsOf) = _sources();
    _syncDerived(needed, parentsOf, _now(), changed, pull: pull);

    // A parent loaded only for its children does not touch the library; what
    // counts is who enters or leaves the library.
    final playlists = _snapshot(enabled);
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
      number: ++_number,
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
      final prev = _current[id];
      final pulled = pull == null || pull == id;
      // Every round comes here: the child is read only if something changed.
      if (_derivedSig[id] case (final version, final parents, final docs)
          when !pulled &&
              prev != null &&
              version == store.derivedVersion(id) &&
              _sameDocs(docs, [
                for (final p in parents) _current[p]?.document,
              ])) {
        if (prev.source != s) {
          _current[id] = LoadedPlaylist(s, prev.document);
          changed.add(id);
        }
        continue;
      }
      final state = store.derivedState(id);
      if (state == null) continue;
      final docs = <String, M3uDocument>{
        for (final p in state.parentIds)
          if (_current[p] case final lp?) p: lp.document,
      };
      final sig = [for (final p in state.parentIds) docs[p]];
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
      _derivedSig[id] = (state.version, [...state.parentIds], sig);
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

/// A download in progress: [done] ends with it.
final class _Loading {
  _Loading(this.source, this.done);
  final PlaylistSource source;
  final Future<void> done;
}
