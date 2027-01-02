// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:isolate';
import 'dart:io';

import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart' show M3uDocument;
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'epg_coverage.dart';
import 'programme_query.dart';
import 'services.dart';

/// Creates the services **inside** the worker isolate. It receives the remote
/// keychain (credentials stay in the main isolate).
///
/// It must be a top-level or static function, or a closure that only captures
/// values transferable between isolates.
typedef ServicesFactory = AppServices Function(CredentialVault credentials);

/// State of the library after an update round, computed in the worker isolate
/// (tree included) and copied to the interface. Content of a child's editor.
typedef EditorContent = ({
  List<EditorRow> rows,

  /// Problems found by the validator.
  List<EditorIssue> issues,

  /// True if there is a guide: only then are the `tvg-id`s checked.
  bool guideLoaded,

  String? undoLabel,
  String? redoLabel,
});

final class LibraryUpdate {
  const LibraryUpdate({
    required this.seq,
    required this.library,
    required this.errors,
    required this.sources,
    required this.statuses,
    this.pending = const {},
  });

  /// Sequence number: the same round can arrive twice (result of the call and
  /// event of the scheduler), it is applied only once.
  final int seq;

  /// Rebuilt tree; `null` if the playlists have not changed.
  final ChannelLibrary? library;

  /// Errors of this round, by source (credentials already removed).
  final Map<String, String> errors;
  final List<PlaylistSource> sources;
  final Map<String, SourceStatus> statuses;

  /// Sources waiting for the user to choose what to import.
  final Set<String> pending;
}

/// Favourites lists (in their order) and the channels of each.
typedef Favorites = ({
  List<FavoriteList> lists,
  Map<int, List<ChannelKey>> channels,
});

/// A duplicate in a light form for the interface (without the tree).
final class DuplicateView {
  const DuplicateView(
    this.id,
    this.reason,
    this.members, {
    required this.isCertain,
  });

  factory DuplicateView.of(DuplicateSet d) {
    final extras = d.extras.map((m) => m.key).toSet();
    return DuplicateView(d.id, d.reason, [
      for (final m in d.members)
        DuplicateItem(
          key: m.key,
          title: m.variant.title,
          group: m.group.path,
          source: m.variant.source.name,
          url: m.variant.entry.url,
          extra: extras.contains(m.key),
        ),
    ], isCertain: d.isCertain);
  }

  final String id;
  final DuplicateReason reason;

  /// It can be hidden in bulk, together with the others.
  final bool isCertain;
  final List<DuplicateItem> members;

  Set<VariantKey> get extras => {
    for (final m in members)
      if (m.extra) m.key,
  };
}

final class DuplicateItem {
  const DuplicateItem({
    required this.key,
    required this.title,
    required this.group,
    required this.source,
    required this.url,
    required this.extra,
  });

  final VariantKey key;
  final String title;
  final List<String> group;
  final String source;
  final String url;

  /// To hide with "Hide duplicates".
  final bool extra;
}

/// Key of an "on air / next" request.
typedef NowNextKey = ({String tvgId, Duration shift});

/// Access to the databases and schedulers, which run in a separate isolate:
/// SQLite has a synchronous API, and EPG imports or large playlists would block
/// the interface.
///
/// All calls are asynchronous. The keychain stays here (system plugins live in
/// the main isolate): the worker isolate uses it through messages.
final class Backend {
  Backend._(
    this._port,
    this._toWorker,
    this._isolate,
    this.credentials,
    this._log,
  ) {
    _port.handler = _onMessage;
  }

  /// Starts the worker isolate and creates the services in it with [open].
  /// Errors not tied to a call end up in [log].
  static Future<Backend> spawn(
    ServicesFactory open, {
    required CredentialVault credentials,
    void Function(String message) log = _logToStderr,
  }) async {
    final port = RawReceivePort(null, 'palinsestra-backend');
    final toWorker = Completer<SendPort>();
    port.handler = (Object? m) {
      if (toWorker.isCompleted) return;
      if (m is SendPort) {
        toWorker.complete(m);
      } else {
        toWorker.completeError(
          StateError(
            tr(
              'Starting the archives failed: $m',
              'Avvio degli archivi fallito: $m',
            ),
          ),
        );
      }
    };
    final Isolate isolate;
    try {
      isolate = await Isolate.spawn(
        _BackendWorker.main,
        (port.sendPort, open),
        debugName: 'palinsestra-backend',
        errorsAreFatal: false,
        onError: port.sendPort,
        onExit: port.sendPort,
      );
    } on Object {
      port.close();
      rethrow;
    }
    final SendPort worker;
    try {
      worker = await toWorker.future;
    } on Object {
      port.close();
      rethrow;
    }
    final backend = Backend._(port, worker, isolate, credentials, log);
    await backend._ready.future;
    return backend;
  }

  final RawReceivePort _port;
  final SendPort _toWorker;
  final Isolate _isolate;
  final void Function(String message) _log;

  static void _logToStderr(String message) => stderr.writeln(message);

  /// Real keychain (main isolate).
  final CredentialVault credentials;

  final _ready = Completer<void>();
  final _calls = <int, Completer<Object?>>{};
  final _libraryUpdates = StreamController<LibraryUpdate>.broadcast();
  final _epgEvents = StreamController<EpgRefreshEvent>.broadcast();
  var _nextCall = 0;
  LibraryUpdate? _latest;
  bool _closed = false;
  bool _shut = false;

  /// Library updates (those of the periodic rounds too).
  Stream<LibraryUpdate> get libraryUpdates => _libraryUpdates.stream;

  /// Rounds of the EPG schedulers.
  Stream<EpgRefreshEvent> get epgEvents => _epgEvents.stream;

  /// Last update received (`null` before the first round).
  LibraryUpdate? get latest => _latest;

  /// Runs [fn] in the worker isolate and returns its result.
  ///
  /// [fn] and the result must be transferable between isolates: no ports,
  /// databases or Flutter objects captured by mistake. Careful: a closure also
  /// carries along the variables used by **other** closures of the same block;
  /// when in doubt, create it in a function of its own.
  Future<T> run<T>(FutureOr<T> Function(AppServices services) fn) =>
      _call((w) => fn(w.services));

  /// First round: loads the playlists and starts the schedulers.
  Future<LibraryUpdate> start() => _update((w) => w.start());

  /// The playlists as they were last time, for whoever has to wait before
  /// [start].
  Future<LibraryUpdate> showCopies() =>
      _update((w) => w._publish(w.services.refresh.showCopies()));

  /// "Update now" (one source or all).
  Future<LibraryUpdate> refreshNow({String? sourceId}) =>
      _update((w) => w.refreshNow(sourceId));

  /// Saves a source and returns the updated list.
  Future<List<PlaylistSource>> saveSource(PlaylistSource source) => _call((w) {
    w.services.library.saveSource(source);
    return w.services.library.sources();
  });

  /// Removes a source, its cache, its EPG guides and its credentials.
  Future<LibraryUpdate> removeSource(
    String id, {
    Map<String, Set<int>> removeFromChildren = const {},
  }) => _update((w) => w.removeSource(id, removeFromChildren));

  /// Current favourites. Proxy, timeouts and User-Agent, here and in the
  /// databases' isolate.
  Future<void> setNetwork(NetworkOptions options) {
    NetworkOptions.current = options;
    return _call((_) => NetworkOptions.current = options);
  }

  /// VPN on, off or stopped, here and in the databases' isolate.
  Future<void> setRoutes(NetworkRoutes routes) {
    NetworkOptions.routes = routes;
    return _call((_) => NetworkOptions.routes = routes);
  }

  Future<Favorites> favorites() => _call((w) => w.favorites());

  /// New favourites list (at the end); returns its id and the state.
  Future<({int id, Favorites favorites})> createFavoriteList(String name) =>
      _call((w) {
        final id = w.services.library.createFavoriteList(name);
        return (id: id, favorites: w.favorites());
      });

  Future<Favorites> renameFavoriteList(int listId, String name) =>
      _favorites((s) => s.renameFavoriteList(listId, name));

  Future<Favorites> deleteFavoriteList(int listId) =>
      _favorites((s) => s.deleteFavoriteList(listId));

  Future<Favorites> addFavorite(int listId, ChannelKey channel) =>
      _favorites((s) => s.addFavorite(listId, channel));

  Future<Favorites> removeFavorite(int listId, ChannelKey channel) =>
      _favorites((s) => s.removeFavorite(listId, channel));

  Future<Favorites> setFavoriteOrder(int listId, List<ChannelKey> order) =>
      _favorites((s) => s.setFavoriteOrder(listId, order));

  /// Replaces all the channels of the list.
  Future<Favorites> setFavorites(int listId, List<ChannelKey> channels) =>
      _favorites((s) => s.setFavorites(listId, channels));

  /// Custom order of a group's channels (`GroupNode.pathKey`; empty list =
  /// playlist order). The tree is rebuilt.
  Future<LibraryUpdate> setCustomOrder(
    String groupPathKey,
    List<ChannelKey> order,
  ) => setCustomOrders({groupPathKey: order});

  /// Like [setCustomOrder], for several groups: the tree is redone only once.
  Future<LibraryUpdate> setCustomOrders(Map<String, List<ChannelKey>> orders) =>
      _update((w) {
        w.services.library.setCustomOrders(orders);
        return w.rebuild();
      });

  // ---------------------------------------- partial import and duplicates

  /// Preview of playlist [sourceId] (already loaded) with respect to the rest
  /// of the library; `null` if the playlist is not available.
  Future<ImportPreview?> importPreview(String sourceId) => _call((w) {
    final pl = w.loaded(sourceId);
    if (pl == null) return null;
    final rules = w.services.library.loadRules();
    return ImportPreview.of(pl, w.library, rules: rules);
  });

  Future<SourceFilter> sourceFilter(String sourceId) =>
      _call((w) => w.services.library.sourceFilter(sourceId));

  /// Saves the import choice of [sourceId] and rebuilds the tree.
  Future<LibraryUpdate> setSourceFilter(String sourceId, SourceFilter filter) =>
      _update((w) {
        w.services.library.setSourceFilter(sourceId, filter);
        return w.rebuild();
      });

  /// Duplicates of the current library, except those "kept separate".
  Future<List<DuplicateView>> duplicates() => _call(
    (w) => [
      for (final d in findDuplicates(
        w.library,
        dismissed: w.services.library.dismissedDuplicates,
      ))
        DuplicateView.of(d),
    ],
  );

  /// Hides or shows entries again (duplicate cleanup); the tree is rebuilt.
  Future<LibraryUpdate> setHidden(Set<VariantKey> keys, bool hidden) =>
      _update((w) {
        w.services.library.setHidden(keys, hidden);
        return w.rebuild();
      });

  /// "Keep separate" a duplicate (or undo it).
  Future<void> setDuplicateDismissed(String id, bool dismissed) =>
      _call((w) => w.services.library.setDuplicateDismissed(id, dismissed));

  /// Hidden entries, with the name of the source (for "Show again").
  Future<List<({VariantKey key, String source})>> hiddenVariants() => _call((
    w,
  ) {
    final names = {for (final s in w.services.library.sources()) s.id: s.name};
    return [
      for (final MapEntry(key: id, value: f)
          in w.services.library.loadRules().sourceFilters.entries)
        for (final k in f.excludedVariants) (key: k, source: names[id] ?? id),
    ];
  });

  // ------------------------------------------------------ playlist manager

  /// Updates with changes of source [sourceId], most recent first.
  Future<List<ChangeRecord>> changeHistory(String sourceId) =>
      _call((w) => w.services.library.changeHistory(sourceId));

  /// EPG guide coverage for the visible entries of [sourceId].
  Future<EpgCoverage> epgCoverage(String sourceId, DateTime now) =>
      _call((w) async {
        final epg = w.services.epg;
        final variants = [
          for (final c in w.library.allChannels)
            for (final v in c.variants)
              if (v.source.id == sourceId) v,
        ];
        return computeEpgCoverage(
          variants: variants,
          guideEnds: await epg.guideEnds(
            wanted: {for (final v in variants) ?v.epgId},
          ),
          guideChannels: [
            for (final c in epg.channels())
              (id: c.id, names: [for (final n in c.displayNames) n.value]),
          ],
          now: now.toUtc(),
          normalizer: w.services.library.loadRules().normalizer,
        );
      });

  /// Where else the channels' logos may be, by `ChannelVariant.logoKey`: in the
  /// guides, then in the [LogoCollection]. The playlist's own comes before; the
  /// others are for when it gives none, or it is gone.
  Future<Map<String, List<String>>> channelLogos() => _call((w) => w.logos());

  /// Grows when [channelLogos] may have changed.
  int get logosVersion => _logosVersion;
  var _logosVersion = 0;

  /// The collection is being searched: other logos may be on their way.
  Future<bool> collectingLogos() => _call((w) => w._collecting > 0);

  /// Statistics of playlist [sourceId] (`null` if it is not loaded): on the
  /// original, with the entries left in the library and the last checks.
  Future<PlaylistStats?> sourceStats(String sourceId) => _call((w) {
    final pl = w.loaded(sourceId);
    if (pl == null) return null;
    final lib = w.services.library;
    return PlaylistStats.of(
      sourceId,
      pl.document,
      visible: {
        for (final c in w.library.allChannels)
          for (final v in c.variants)
            if (v.source.id == sourceId) v.key,
      },
      health: lib.health(sourceId),
      normalizer: lib.loadRules().normalizer,
    );
  });

  /// Last results of the health checks of [sourceId].
  Future<Map<VariantKey, HealthRecord>> health(String sourceId) =>
      _call((w) => w.services.library.health(sourceId));

  /// Saves health check results.
  Future<void> saveHealth(Map<VariantKey, ProbeResult> results) =>
      _call((w) => w.services.library.saveHealth(results));

  /// Channels of the loaded guides (to choose a match by hand).
  Future<List<GuideChannel>> guideChannels() => _call(
    (w) => [
      for (final c in w.services.epg.channels())
        (id: c.id, names: [for (final n in c.displayNames) n.value]),
    ],
  );

  /// Matches (id) or unlinks (`null`) entries to the guide; the tree is
  /// rebuilt.
  Future<LibraryUpdate> setEpgLinks(Map<VariantKey, String?> links) =>
      _update((w) {
        w.services.library.setEpgLinks(links);
        return w.rebuild();
      });

  /// Automatic rules of [sourceId].
  Future<List<SourceRule>> sourceRules(String sourceId) =>
      _call((w) => w.services.library.sourceRules(sourceId));

  /// Saves the automatic rules of [sourceId] and rebuilds the tree.
  Future<LibraryUpdate> setSourceRules(
    String sourceId,
    List<SourceRule> rules,
  ) => _update((w) {
    w.services.library.setSourceRules(sourceId, rules);
    return w.rebuild();
  });

  /// Current choices of [sourceId] (for exporting).
  Future<SourceChoices> choices(String sourceId) =>
      _call((w) => w.services.library.choices(sourceId));

  /// Restores or imports the choices of [sourceId] (can be undone).
  Future<LibraryUpdate> setChoices(
    String sourceId,
    SourceChoices choices, {
    String? label,
  }) => _update((w) {
    w.services.library.setChoices(sourceId, choices, label: label);
    return w.rebuild();
  });

  /// Names of the original groups of [sourceId] (help for writing rules).
  Future<List<String>> sourceGroups(String sourceId) => _call((w) {
    final pl = w.loaded(sourceId);
    if (pl == null) return const <String>[];
    final seen = <String>{};
    return [
      for (final e in pl.document.entries)
        if (e.group case final g? when seen.add(g)) g,
    ];
  });

  // ------------------------------------------------- derived playlists

  /// Summary of all derived playlists (child → summary).
  Future<Map<String, DerivedSummary>> derivedFamily() =>
      _call((w) => w.services.library.derivedSummaries());

  /// Creates a child of [parents] and fills it at once. "Ignore the new
  /// channels" applies from then on: those there are now get in.
  Future<LibraryUpdate> createDerived({
    required String id,
    required String name,
    required List<ParentLink> parents,
    required bool follow,
  }) => _update((w) async {
    final lib = w.services.library;
    lib.createDerived(
      id: id,
      name: name,
      parents: [
        for (final p in parents)
          p.newChannels == NewChannels.ignore ? ParentLink(p.parentId) : p,
      ],
      follow: follow,
    );
    final done = await w.refreshNow(id);
    if (!parents.any((p) => p.newChannels == NewChannels.ignore)) return done;
    lib.saveDerivedState(
      lib.derivedState(id)!..parents = parents,
      label: tr('Parent playlists changed', 'Playlist di partenza cambiate'),
    );
    return w.refreshDue();
  });

  /// Changes the parents or the "following / frozen copy" choice of a child. A
  /// removed parent leaves its entries as independent copies.
  Future<LibraryUpdate> updateDerived(
    String id, {
    bool? follow,
    List<ParentLink>? parents,
  }) => _update((w) {
    final lib = w.services.library;
    final st = lib.derivedState(id);
    if (st == null) return w.refreshDue();
    if (follow != null) st.follow = follow;
    if (parents != null) {
      final keep = {for (final p in parents) p.parentId};
      for (final old in st.parentIds.difference(keep)) {
        st.detachParent(old);
      }
      st.parents = parents;
    }
    lib.saveDerivedState(
      st,
      label: tr('Parent playlists changed', 'Playlist di partenza cambiate'),
    );
    return w.refreshDue();
  });

  /// Approves or discards the pending entries whose index is in [indexes].
  Future<LibraryUpdate> resolvePending(
    String id,
    Set<int> indexes, {
    required bool approve,
  }) => _update((w) {
    final lib = w.services.library;
    final st = lib.derivedState(id);
    if (st != null) {
      st.resolvePendingAt(indexes, approve: approve);
      lib.saveDerivedState(
        st,
        label: approve
            ? tr('New channels approved', 'Approvati canali nuovi')
            : tr('New channels discarded', 'Scartati canali nuovi'),
      );
    }
    return w.refreshDue();
  });

  /// Conflicts of entry [index] resolved with the parent's value.
  Future<LibraryUpdate> takeParentValues(String id, int index) => _update((w) {
    final lib = w.services.library;
    final st = lib.derivedState(id);
    if (st != null && index < st.origins.length) {
      st.takeParentValues(index);
      lib.saveDerivedState(
        st,
        label: tr(
          'Values taken from the parent playlist',
          'Presi i valori della playlist di partenza',
        ),
      );
    }
    return w.refreshDue();
  });

  // ----------------------------------------------------- version history

  /// Who makes the changes, for the history. It applies to everything called
  /// inside [as]; outside, [author] applies.
  static R as<R>(String who, R Function() body) =>
      runZoned(body, zoneValues: {_authorKey: who});
  static const _authorKey = #palinsestraAuthor;
  static String? get currentAuthor => Zone.current[_authorKey] as String?;

  /// Whoever uses this device.
  String? author;

  /// Versions of [target], most recent first.
  Future<List<HistoryVersion>> versions(HistoryScope scope, String target) =>
      _call((w) => w.services.library.history.versions(scope, target));

  /// Gives a version a name (empty = removes it): that way it is never deleted.
  Future<void> nameVersion(int id, String name) =>
      _call((w) => w.services.library.history.rename(id, name));

  /// What changes from one version to another (`null` = as it is now).
  Future<VersionDiff?> compareVersions(
    HistoryScope scope,
    String target,
    int from, [
    int? to,
  ]) =>
      _call((w) => w.services.library.compareVersions(scope, target, from, to));

  /// Channels of a version of the editor.
  Future<List<EditorRow>?> versionRows(String id, int version) => _call((w) {
    final st = w.services.library.editorVersion(id, version);
    return st == null ? null : editorRows(st);
  });

  /// Puts an editor playlist back as it was: it is an edit like any other, so
  /// it can be undone and stays in the history. `null` if the version no longer
  /// exists.
  Future<LibraryUpdate?> restoreEditor(String id, int version) async {
    final done = await _call<bool>((w) {
      final lib = w.services.library;
      final st = lib.derivedState(id), old = lib.editorVersion(id, version);
      if (st == null || old == null) return false;
      final label = lib.restoreLabel(version);
      final h = w.history(id)..record(st, label);
      if (!h.keepIfChanged(old)) return true;
      lib.saveDerivedState(old, label: label, alone: true);
      return true;
    });
    return done ? _update((w) => w.refreshDue()) : null;
  }

  /// Restores a playlist's settings and choices. `keptLink`: the link stayed
  /// the current one, because it led to another server.
  Future<({LibraryUpdate update, bool keptLink})?> restorePlaylist(
    String id,
    int version,
  ) async {
    final got = await _call<({bool keptLink, bool reload})?>((w) {
      final lib = w.services.library;
      final now = lib.sources().where((s) => s.id == id).firstOrNull;
      final old = lib.playlistVersion(id, version);
      if (now == null || old == null) return null;
      lib.restorePlaylist(id, version);
      return (keptLink: old.keptLink, reload: !now.sameFetchAs(old.source));
    });
    if (got == null) return null;
    final update = await _update((w) async {
      if (got.reload) return w.refreshNow(id);
      await w.refreshDue();
      return w.rebuild();
    });
    return (update: update, keptLink: got.keptLink);
  }

  /// Records the order of playlists, groups and channels, if it has changed.
  Future<void> recordOrder(
    String user,
    Map<String, Object?> view, {
    String? label,
    bool alone = false,
  }) => _call(
    (w) =>
        w.services.library.recordOrder(user, view, label: label, alone: alone),
  );

  /// Restores the order of playlists and channels; `view` is the part kept by
  /// whoever shows the channels.
  Future<({LibraryUpdate update, Map<String, Object?> view, String label})?>
  restoreOrder(String user, int version) async {
    final got = await _call<(Map<String, Object?>, String)?>((w) {
      final lib = w.services.library;
      final label = lib.restoreLabel(version);
      final view = lib.restoreOrder(user, version);
      return view == null ? null : (view, label);
    });
    if (got == null) return null;
    final update = await _update((w) => w.rebuild());
    return (update: update, view: got.$1, label: got.$2);
  }

  /// Space taken by the history and maximum space.
  Future<({int bytes, int limitMb})> historySpace() => _call((w) {
    final h = w.services.library.history;
    return (bytes: h.size, limitMb: h.limitMb);
  });

  Future<void> setHistoryLimit(int mb) =>
      _call((w) => w.services.library.history.limitMb = mb);

  // ------------------------------------------------------------ editor

  /// Rows of a child's editor, with the undo/redo state.
  Future<EditorContent?> editorView(String id) => _call((w) {
    final st = w.services.library.derivedState(id);
    if (st == null) return null;
    final h = w.history(id);
    final guide = {for (final c in w.services.epg.channels()) c.id};
    return (
      rows: editorRows(st),
      issues: validateDocument(
        st.document,
        guideIds: guide.isEmpty ? null : guide,
      ),
      guideLoaded: guide.isNotEmpty,
      undoLabel: h.undoLabel,
      redoLabel: h.redoLabel,
    );
  });

  /// Edits a child with [op] (recorded for undo/redo as [label]). If [op] fails
  /// nothing changes and the error comes back here. Returns `null` if the edit
  /// changed nothing.
  ///
  /// The edit goes into the version history: together with those just made or,
  /// with [alone], in a version all of its own.
  Future<LibraryUpdate?> editDerived(
    String id,
    String label,
    void Function(DerivedState state) op, {
    bool alone = false,
  }) async {
    final changed = await _call<bool>((w) {
      final lib = w.services.library;
      final st = lib.derivedState(id);
      if (st == null) {
        throw StateError(
          tr('Derived playlist gone', 'Playlist derivata sparita'),
        );
      }
      final h = w.history(id)..record(st, label);
      try {
        op(st);
      } catch (_) {
        h.dropLast();
        rethrow;
      }
      if (!h.keepIfChanged(st)) return false;
      lib.saveDerivedState(st, label: label, alone: alone);
      return true;
    });
    return changed ? _update((w) => w.refreshDue()) : null;
  }

  /// Text of the child (raw view).
  Future<String?> derivedText(String id) =>
      _call((w) => w.services.library.derivedState(id)?.rawText);

  /// `tvg-id` suggestions from the guide for a child's entries.
  Future<List<TvgSuggestion>> tvgSuggestions(String id) => _call((w) {
    final st = w.services.library.derivedState(id);
    if (st == null) return const <TvgSuggestion>[];
    return suggestTvgIds(editorRows(st), [
      for (final c in w.services.epg.channels())
        (id: c.id, names: [for (final n in c.displayNames) n.value]),
    ], normalizer: w.services.library.loadRules().normalizer);
  });

  /// Text to export of a playlist, child or original (without credentials,
  /// unless [withCredentials]). The original does not change.
  Future<String?> exportDerived(String id, {bool withCredentials = false}) =>
      _call((w) {
        final doc = w.documentOf(id);
        return doc == null
            ? null
            : exportText(doc, withCredentials: withCredentials);
      });

  /// Undoes ([redo] false) or redoes the last edit of a child.
  Future<LibraryUpdate> undoEdit(String id, {bool redo = false}) => _update((
    w,
  ) {
    final lib = w.services.library;
    final st = lib.derivedState(id);
    if (st != null) {
      final h = w.history(id);
      final what = redo ? h.redoLabel : h.undoLabel;
      if ((redo ? h.redo(st) : h.undo(st)) case final back?) {
        lib.saveDerivedState(
          back,
          label:
              '${redo ? tr('Redone', 'Ripetuto') : tr('Undone', 'Annullato')}: $what',
        );
      }
    }
    return w.refreshDue();
  });

  /// Entries of the children that came from [parentId] (for the removal
  /// dialog).
  Future<Map<String, List<({int index, String title})>>> entriesFromParent(
    String parentId,
  ) => _call((w) => w.services.library.entriesFromParent(parentId));

  /// Can [parentId] be linked as a parent of [childId] (no cycles)?
  Future<bool> canAddParent(String childId, String parentId) =>
      _call((w) => w.services.library.canAddParent(childId, parentId));

  /// New order (= priority) of the sources.
  Future<LibraryUpdate> reorderSources(List<String> ids) => _update((w) {
    final lib = w.services.library;
    final byId = {for (final s in lib.sources()) s.id: s};
    lib.setSourceOrder(ids);
    for (var i = 0; i < ids.length; i++) {
      if (byId[ids[i]] case final s?) lib.saveSource(s.copyWith(priority: i));
    }
    return w.rebuild();
  });

  /// Edits a source: if what is downloaded changes it reloads it, otherwise it
  /// only rebuilds the tree (name, on/off…).
  Future<LibraryUpdate> editSource(PlaylistSource source) => _update((w) {
    final old = w.services.library.sources().where((s) => s.id == source.id);
    w.services.library.saveSource(source);
    if (old.isEmpty || !old.first.sameFetchAs(source)) {
      return w.refreshNow(source.id);
    }
    // On or off: it must be loaded or removed at once, not at the next round.
    if (old.first.enabled != source.enabled) return w.refreshDue();
    return w.rebuild();
  });

  // ----------------------------------------------------- source profiles

  Future<List<SourceProfile>> profiles() =>
      _call((w) => w.services.library.profiles());

  /// Creates (without [id]) or edits a profile; returns the id.
  Future<int> saveProfile(String name, Set<String> sources, {int? id}) =>
      _call((w) => w.services.library.saveProfile(name, sources, id: id));

  Future<void> removeProfile(int id) =>
      _call((w) => w.services.library.removeProfile(id));

  /// Turns on exactly the playlists [ids] (a profile, or an undo).
  Future<LibraryUpdate> setEnabledSources(Set<String> ids) => _update((w) {
    w.services.library.setEnabledSources(ids);
    return w.refreshDue();
  });

  /// Comparison between two loaded playlists (`null` if one is missing).
  Future<PlaylistComparison?> compareSources(String a, String b) => _call((w) {
    final pa = w.loaded(a), pb = w.loaded(b);
    return pa == null || pb == null ? null : PlaylistComparison.of(pa, pb);
  });

  /// Playlists already present that are very similar to [sourceId].
  Future<List<PlaylistComparison>> sisters(String sourceId) => _call((w) {
    final p = w.loaded(sourceId);
    if (p == null) return const <PlaylistComparison>[];
    return findSisters(p, w.currentPlaylists(w.services.refresh.playlists));
  });

  /// Programmes on air and next for several channels, with a single call.
  Future<Map<NowNextKey, NowNext>> nowNext(
    Iterable<NowNextKey> keys,
    DateTime at,
  ) {
    final list = keys.toList();
    return _call(
      (w) => _each(
        list,
        (k) => w.services.epg.nowNext(k.tvgId, at.toUtc(), shift: k.shift),
      ),
    );
  }

  /// Programmes of several channels in the range [[from], [to]), with a single
  /// call (grid guide).
  Future<Map<NowNextKey, List<EpgProgramme>>> programmes(
    Iterable<NowNextKey> keys,
    DateTime from,
    DateTime to,
  ) {
    final list = keys.toList();
    final lo = from.toUtc(), hi = to.toUtc();
    return _call(
      (w) => _each(
        list,
        (k) => w.services.epg.programmes(
          k.tvgId,
          from: lo,
          to: hi,
          shift: k.shift,
        ),
      ),
    );
  }

  /// A playlist can have tens of thousands of channels: meanwhile the other
  /// requests go through.
  static Future<Map<K, V>> _each<K, V>(
    List<K> keys,
    V Function(K key) read,
  ) async {
    final pace = Pace(), out = <K, V>{};
    for (final k in keys) {
      out[k] = read(k);
      await pace.rest();
    }
    return out;
  }

  /// Searches the guide, nearest programme first. Times are the guide's,
  /// without the channels' `tvg-shift`. With [guideIds] only those
  /// channels of the guide are read.
  Future<List<EpgProgramme>> searchProgrammes(
    ProgrammeQuery query,
    DateTime from,
    DateTime to, {
    int limit = 500,
    Set<String>? guideIds,
  }) {
    if (query.isEmpty) return Future.value(const []);
    final lo = from.toUtc(), hi = to.toUtc();
    return _call(
      (w) => w.services.epg.search(
        query.hint,
        from: lo,
        to: hi,
        test: query.matches,
        everywhere: query.everywhere,
        limit: limit,
        channels: guideIds,
      ),
    );
  }

  /// What the user should know about the opening of the archives, in words
  /// (empty = nothing).
  Future<List<String>> notices() => _call((w) => w.services.notices);

  /// EPG guides with their state, in order of priority.
  Future<List<EpgSource>> guides() =>
      _call((w) => w.services.epg.sourceInfos());

  /// Saves an EPG guide and downloads it in the background (the outcome comes
  /// from [epgEvents]). Credentials must already be written in the keychain.
  Future<void> saveGuide(EpgFeed feed) => _call((w) {
    w.services.epg.saveFeed(feed);
    w.services.rememberGuides();
    unawaited(w.services.epgScheduler.refresh());
    return null;
  });

  /// Deletes an EPG guide with its programmes and credentials; `false` if it
  /// does not exist.
  Future<bool> removeGuide(String name) async {
    final found = await _removeGuide(name);
    if (found) await credentials.delete(AppServices.epgCredentialKey(name));
    return found;
  }

  Future<bool> _removeGuide(String name) => _call((w) {
    if (w.services.epg.sourceInfo(name) == null) return false;
    w.services.epg.removeSource(name);
    w.services.rememberGuides();
    // Its programmes are deleted without making anyone wait.
    unawaited(w.services.epgScheduler.refresh());
    return true;
  });

  /// Closes databases and schedulers, then the isolate.
  Future<void> close() async {
    if (_closed) return;
    try {
      await _call((w) => w.close()).timeout(const Duration(seconds: 10));
    } on Object catch (e) {
      _log(
        tr(
          'Closing the archives failed: $e',
          'Chiusura degli archivi non riuscita: $e',
        ),
      );
    }
    _closed = true;
    _isolate.kill(priority: Isolate.immediate);
    _shutdown();
  }

  Future<Favorites> _favorites(void Function(LibraryStore store) change) =>
      _call((w) {
        change(w.services.library);
        return w.favorites();
      });

  /// Operations that update the library return the round number; the real
  /// update arrives first, as an event (same port, messages in order).
  Future<LibraryUpdate> _update(
    FutureOr<int> Function(_BackendWorker w) fn,
  ) async {
    final seq = await _call<int>(fn);
    final latest = _latest;
    if (latest == null || latest.seq < seq) {
      throw StateError(
        tr(
          'Library update $seq not received',
          'Aggiornamento $seq della libreria non ricevuto',
        ),
      );
    }
    return latest;
  }

  Future<T> _call<T>(FutureOr<Object?> Function(_BackendWorker w) fn) async {
    if (_closed) {
      throw StateError(tr('Archives already closed', 'Archivi già chiusi'));
    }
    final id = _nextCall++;
    // If the message is not transferable, send() fails here, at once.
    _toWorker.send(_Call(id, fn, currentAuthor ?? author, language));
    final done = Completer<Object?>();
    _calls[id] = done;
    return await done.future as T;
  }

  void _onMessage(Object? m) {
    switch (m) {
      case _Ready():
        _ready.complete();
      case _Failure(id: -1, :final error, :final stack):
        // Services not created (e.g. unreadable database).
        _ready.completeError(error, StackTrace.fromString(stack));
        _closed = true;
        _isolate.kill(priority: Isolate.immediate);
        _shutdown();
      case _Result(:final id, :final value):
        _calls.remove(id)?.complete(value);
      case _Failure(:final id, :final error, :final stack):
        _calls.remove(id)?.completeError(error, StackTrace.fromString(stack));
      case final LibraryUpdate u:
        if (_latest == null || u.seq > _latest!.seq) _latest = u;
        _libraryUpdates.add(u);
      case EpgRefreshEvent():
        if (m.updated.isNotEmpty || m.logos) _logosVersion++;
        _epgEvents.add(m);
      case final _VaultRequest r:
        unawaited(_answerVault(r));
      case [final String error, final String? stack]:
        // Unhandled error in the worker isolate (not fatal).
        _log(
          tr(
            'Error in the archives: $error\n${stack ?? ''}',
            'Errore negli archivi: $error\n${stack ?? ''}',
          ),
        );
      case null:
        // The isolate has ended.
        if (!_closed) {
          _log(tr('Archive isolate ended', 'Isolate degli archivi terminato'));
        }
        if (!_ready.isCompleted) {
          _ready.completeError(
            StateError(
              tr('Archive isolate ended', 'Isolate degli archivi terminato'),
            ),
          );
        }
        _closed = true;
        _shutdown();
    }
  }

  Future<void> _answerVault(_VaultRequest r) async {
    try {
      SourceCredentials? value;
      switch (r.op) {
        case _VaultOp.read:
          value = await credentials.read(r.key);
        case _VaultOp.write:
          await credentials.write(r.key, r.credentials!);
        case _VaultOp.delete:
          await credentials.delete(r.key);
      }
      _toWorker.send(_Result(r.id, value));
    } on Object catch (e, st) {
      _sendFailure(_toWorker, r.id, e, st);
    }
  }

  void _shutdown() {
    if (_shut) return;
    _shut = true;
    for (final c in _calls.values) {
      c.completeError(StateError(tr('Archives closed', 'Archivi chiusi')));
    }
    _calls.clear();
    _port.close();
    unawaited(_libraryUpdates.close());
    unawaited(_epgEvents.close());
  }
}

/// Worker isolate side: it owns services and databases.
final class _BackendWorker {
  /// Undo/redo of each child (for this session).
  final _histories = <String, EditHistory>{};
  EditHistory history(String id) => _histories.putIfAbsent(id, EditHistory.new);

  _BackendWorker(this.services, this._toMain) {
    _subs = [
      services.refresh.events.listen(_publish),
      services.epgScheduler.events.listen(_toMain.send),
    ];
  }

  static void main((SendPort, ServicesFactory) args) {
    final (toMain, open) = args;
    final port = RawReceivePort(null, 'palinsestra-backend-worker');
    toMain.send(port.sendPort);
    final vault = _RemoteVault(toMain);
    final _BackendWorker worker;
    try {
      worker = _BackendWorker(open(vault), toMain);
    } on Object catch (e, st) {
      _sendFailure(toMain, -1, e, st);
      port.close();
      return;
    }
    port.handler = (Object? m) {
      switch (m) {
        case _Call(:final id, :final fn, :final author, :final language):
          worker.services.library.history.author = author;
          withLanguage(language, () => unawaited(worker._run(id, fn)));
        case _Result(:final id, :final value):
          vault._complete(id, value);
        case _Failure(:final id, :final error, :final stack):
          vault._fail(id, error, stack);
      }
    };
    toMain.send(const _Ready());
  }

  final AppServices services;
  final SendPort _toMain;
  late final List<StreamSubscription<Object?>> _subs;

  RefreshEvent? _lastEvent;
  var _lastRound = 0;
  var _seq = 0;
  ChannelLibrary? _library;

  Future<void> _run(
    int id,
    FutureOr<Object?> Function(_BackendWorker) fn,
  ) async {
    try {
      _toMain.send(_Result(id, await fn(this)));
    } on Object catch (e, st) {
      services.heal(e);
      _sendFailure(_toMain, id, e, st);
    }
  }

  Future<int> start() async {
    // Playlists visible at once, and the guide does not wait for them.
    _publish(services.refresh.showCopies());
    unawaited(services.epgScheduler.start());
    return _publish(await services.refresh.start());
  }

  /// Normal round of the scheduler: loads playlists just turned on (from the
  /// copy or with a conditional request) and removes those turned off.
  Future<int> refreshDue() async => _publish(await services.refresh.refresh());

  Future<int> refreshNow(String? sourceId) async =>
      _publish(await services.refresh.refreshNow(sourceId: sourceId));

  Future<int> removeSource(
    String id, [
    Map<String, Set<int>> removeFromChildren = const {},
  ]) async {
    services.library.removeSource(id, removeFromChildren: removeFromChildren);
    services.loader.forget(id);
    services.media.forget(id);
    // Also the EPG guides declared by that playlist.
    for (final f in services.epg.feeds()) {
      if (f.name == 'playlist:$id' || f.name.startsWith('playlist:$id:')) {
        services.epg.removeSource(f.name);
        await services.credentials.delete(AppServices.epgCredentialKey(f.name));
      }
    }
    await services.credentials.delete(id);
    return _publish(await services.refresh.refresh());
  }

  Favorites favorites() {
    final lists = services.library.favoriteLists();
    return (
      lists: lists,
      channels: {for (final l in lists) l.id: services.library.favorites(l.id)},
    );
  }

  /// Current tree (built now if it does not exist yet).
  ChannelLibrary get library =>
      _library ??
      LibraryBuilder(services.library.loadRules())
          .build(currentPlaylists(services.refresh.playlists));

  /// The loaded playlists with the sources' **current** data (name, priority,
  /// on/off can change without reloading).
  List<LoadedPlaylist> currentPlaylists(List<LoadedPlaylist> loaded) {
    final byId = {for (final s in services.library.sources()) s.id: s};
    return [
      for (final p in loaded)
        if (byId[p.source.id] case final s?) LoadedPlaylist(s, p.document),
    ];
  }

  /// A playlist's document: the saved child or the loaded original.
  M3uDocument? documentOf(String id) =>
      services.library.derivedState(id)?.document ?? loaded(id)?.document;

  LoadedPlaylist? loaded(String sourceId) =>
      currentPlaylists(services.refresh.playlists)
          .where((p) => p.source.id == sourceId)
          .firstOrNull;

  /// Rebuilds the tree with the current playlists (rules changed).
  int rebuild() {
    _library = null;
    return _publish(
      RefreshEvent(
        playlists: services.refresh.playlists,
        changed: const {},
        errors: _lastEvent?.errors ?? const {},
      ),
    );
  }

  Future<void> close() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await services.close();
  }

  /// Sends the interface the state after a round (once per round) and returns
  /// its number.
  int _publish(RefreshEvent e) {
    if (e.number case final n?) {
      if (n <= _lastRound) return _seq;
      _lastRound = n;
    }
    _lastEvent = e;
    _seq++;
    _recordChanges(e);
    ChannelLibrary? rebuilt;
    if (e.libraryChanged || _library == null) {
      rebuilt = _library = LibraryBuilder(services.library.loadRules())
          .build(currentPlaylists(e.playlists));
      unawaited(_syncEpgFeeds(e.playlists));
      unawaited(_collectLogos(rebuilt));
    }
    final sources = services.library.sources();
    _toMain.send(
      LibraryUpdate(
        seq: _seq,
        library: rebuilt,
        errors: e.errors,
        sources: sources,
        statuses: {
          for (final s in sources) s.id: ?services.library.sourceStatus(s.id),
        },
        pending: services.library.pendingSources(),
      ),
    );
    return _seq;
  }

  /// See [Backend.channelLogos].
  Map<String, List<String>> logos() {
    final channels = [for (final c in library.allChannels) c.primary];
    final icons = services.epg.icons({
      for (final v in channels)
        if (v.entry.tvgLogo == null || _collected.containsKey(v.logoKey))
          ?v.epgId,
    });
    return {
      for (final v in channels)
        if ([?icons[v.epgId], ...?_collected[v.logoKey]] case final all
            when all.isNotEmpty)
          v.logoKey: all,
    };
  }

  var _collected = const <String, List<String>>{};
  var _collecting = 0;

  /// The collection is asked only if some channel has no logo of its own.
  Future<void> _collectLogos(ChannelLibrary lib) async {
    final collection = services.logos;
    if (collection == null) return;
    final channels = [for (final c in lib.allChannels) c.primary];
    _collecting++;
    final found = channels.every((v) => v.entry.tvgLogo != null)
        ? const <String, List<String>>{}
        : await collection.find([
            for (final v in channels)
              (
                key: v.logoKey,
                id: v.epgId ?? '',
                name: v.name,
                country:
                    v.entry.attribute('tvg-country') ??
                    (isWltvUrl(v.entry.url) ? 'it' : ''),
                list: v.source.id,
              ),
          ]);
    _collecting--;
    // Meanwhile the library may have changed: its own search follows.
    if (!identical(lib, _library)) return;
    final same =
        found.length == _collected.length &&
        found.entries.every((e) => '${_collected[e.key]}' == '${e.value}');
    _collected = found;
    if (!same) {
      _toMain.send(const EpgRefreshEvent(updated: {}, errors: {}, logos: true));
    }
  }

  /// Update history: compares the reloaded playlists with the previous summary.
  /// An error here must not stop the library.
  void _recordChanges(RefreshEvent e) {
    if (e.changed.isEmpty) return;
    for (final p in e.playlists) {
      if (!e.changed.contains(p.source.id)) continue;
      try {
        services.library.recordUpdate(
          p.source.id,
          EntrySummary.ofDocument(p.document),
        );
      } on Object {
        // History lost for this round: never mind.
      }
    }
  }

  /// How often to download a playlist's guide again: like the playlist, but
  /// between 3 and 12 hours (guides are large and change a few times a day).
  static Duration _guideInterval(Duration? playlist) {
    const min = Duration(hours: 3), max = Duration(hours: 12);
    if (playlist == null || playlist > max) return max;
    return playlist < min ? min : playlist;
  }

  /// The guides of the playlists (see [playlistGuides]) become EPG sources.
  /// They come after those already there, so they only fill what is missing.
  /// Any credentials go to the keychain.
  Future<void> _syncEpgFeeds(List<LoadedPlaylist> playlists) async {
    final epg = services.epg;
    final known = {for (final f in epg.feeds()) f.name: f};
    // A child repeats its parents' guides: the same guide is not downloaded
    // twice. Addresses are compared with lower-case scheme and host.
    final locations = <String, String>{
      for (final f in known.values)
        for (final l in [f.location, ...f.mirrors])
          streamUrlKey(l) ?? '': f.name,
    };
    var added = false;
    for (final p in playlists) {
      final declared = declaredEpgUrls(p.document.headerAttributes) != null;
      var i = 0;
      for (final [url, ...mirrors] in playlistGuides(p.document)) {
        if (!isRemoteUrl(url)) continue;
        final name = 'playlist:${p.source.id}${i == 0 ? '' : ':$i'}';
        i++;
        final extracted = extractCredentials(url);
        final key = AppServices.epgCredentialKey(name);
        if (extracted.credentials case final c?) {
          await services.credentials.write(key, c);
        } else if (known[name]?.location case final before?
            when before != extracted.template &&
                !SourceCredentials.placeholder.hasMatch(extracted.template)) {
          // They were for another guide, maybe of another provider.
          await services.credentials.delete(key);
        }
        final location = streamUrlKey(extracted.template) ?? '';
        if (locations[location] case final other? when other != name) {
          continue;
        }
        final feed = EpgFeed(
          name: name,
          kind: EpgFeedKind.url,
          location: extracted.template,
          // WorldLiveTV's is made once a day.
          refreshInterval: _guideInterval(
            declared ? p.source.refreshInterval : null,
          ),
          mirrors: mirrors,
        );
        locations[location] = name;
        if (known[name] != feed) {
          epg.saveFeed(feed);
          added = true;
        }
      }
      // It declares fewer than before: the others are no longer its guides.
      final others = 'playlist:${p.source.id}:';
      for (final name in known.keys) {
        if (i == 0 || !name.startsWith(others)) continue;
        if ((int.tryParse(name.substring(others.length)) ?? 0) < i) continue;
        epg.removeSource(name);
        await services.credentials.delete(AppServices.epgCredentialKey(name));
      }
    }
    if (added) await services.epgScheduler.refresh();
  }
}

/// The guides of a playlist, each followed by its other servers: those it
/// declares or, if it declares none and has WorldLiveTV channels, [wltvGuides]
/// (`PALINSESTRA_WLTV_GUIDE=no` leaves them out; the tests do).
List<List<String>> playlistGuides(
  M3uDocument document, {
  Map<String, String>? environment,
}) {
  if (declaredEpgUrls(document.headerAttributes) case final raw?) {
    return [
      // Some playlists list more than one, separated by commas.
      for (final url in raw.split(','))
        if (url.trim() case final u when u.isNotEmpty) [u],
    ];
  }
  final env = environment ?? Platform.environment;
  return env['PALINSESTRA_WLTV_GUIDE'] != 'no' &&
          document.entries.any((e) => isWltvUrl(e.url))
      ? wltvGuides
      : const [];
}

/// Guides declared in a playlist's header: `url-tvg`, or `x-tvg-url` if it is
/// missing; attribute names are compared case-insensitively (`URL-TVG` counts
/// as `url-tvg`). `null` if there are none.
String? declaredEpgUrls(Map<String, String> header) {
  String? find(String name) {
    for (final e in header.entries) {
      if (e.key.toLowerCase() == name && e.value.trim().isNotEmpty) {
        return e.value;
      }
    }
    return null;
  }

  return find('url-tvg') ?? find('x-tvg-url');
}

/// Address to download (http, https, ftp, ftps) and not a file?
bool isRemoteUrl(String s) =>
    RegExp(r'^(https?|ftps?)://', caseSensitive: false).hasMatch(s);

/// Keychain as seen by the worker isolate: it forwards to the main isolate.
final class _RemoteVault implements CredentialVault {
  _RemoteVault(this._toMain);

  final SendPort _toMain;
  final _pending = <int, Completer<Object?>>{};
  var _next = 0;

  Future<Object?> _ask(_VaultOp op, String key, [SourceCredentials? c]) {
    final id = _next++;
    final done = Completer<Object?>();
    _pending[id] = done;
    _toMain.send(_VaultRequest(id, op, key, c));
    return done.future;
  }

  void _complete(int id, Object? value) => _pending.remove(id)?.complete(value);

  void _fail(int id, Object error, String stack) =>
      _pending.remove(id)?.completeError(error, StackTrace.fromString(stack));

  @override
  Future<SourceCredentials?> read(String sourceId) async =>
      await _ask(_VaultOp.read, sourceId) as SourceCredentials?;

  @override
  Future<void> write(String sourceId, SourceCredentials credentials) =>
      _ask(_VaultOp.write, sourceId, credentials);

  @override
  Future<void> delete(String sourceId) => _ask(_VaultOp.delete, sourceId);
}

// Messages between the two isolates.

final class _Ready {
  const _Ready();
}

final class _Call {
  const _Call(this.id, this.fn, this.author, this.language);
  final String? author;

  /// Of whoever asks: the texts of the answer are in it.
  final String language;
  final int id;
  final FutureOr<Object?> Function(_BackendWorker w) fn;
}

final class _Result {
  const _Result(this.id, this.value);
  final int id;
  final Object? value;
}

final class _Failure {
  const _Failure(this.id, this.error, this.stack);
  final int id;
  final Object error;
  final String stack;
}

/// The error travels as it is if transferable, otherwise as text.
void _sendFailure(SendPort to, int id, Object error, StackTrace st) {
  try {
    to.send(_Failure(id, error, st.toString()));
  } on Object {
    to.send(_Failure(id, RemoteError(error.toString(), ''), st.toString()));
  }
}

enum _VaultOp { read, write, delete }

final class _VaultRequest {
  const _VaultRequest(this.id, this.op, this.key, this.credentials);
  final int id;
  final _VaultOp op;
  final String key;
  final SourceCredentials? credentials;
}
