// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' show File;

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart' show M3uDocument;
import 'package:storage_core/storage_core.dart'
    show NetworkOptions, readDataFile;
import 'package:storage_core/language.dart';

import 'folders.dart';
import 'health_run.dart';
import 'guide_data.dart';
import 'server_recorder.dart';
import 'keychain_vault.dart';

/// Library state for the interface: sources, channel tree, selected group,
/// search and errors.
///
/// Databases and schedulers run in the [Backend] isolate: a copy of the last
/// state received is kept here, so the getters stay synchronous. A playlist
/// ready to become a file.
typedef ExportedList = ({String text, int count, int secrets});

/// Prepares a playlist to export. It runs in the archives' isolate, with its
/// own copy of the channels: with a huge list it takes more than a second, and
/// copying the library to another isolate would stop the interface as long.
ExportedList? Function(AppServices) _export(
  String id, {
  required bool credentials,
  required ({Map<String, List<String>> groupOrder, Map<String, int> numbers})?
  seen,
}) => (services) {
  final loaded = services.refresh.playlists;
  final M3uDocument? doc;
  if (seen != null) {
    final now = {for (final s in services.library.sources()) s.id: s};
    doc = loaded.isEmpty
        ? null
        : documentAsSeen(
            LibraryBuilder(services.library.loadRules()).build([
              for (final p in loaded)
                if (now[p.source.id] case final s?)
                  LoadedPlaylist(s, p.document),
            ]),
            id,
            groupOrder: seen.groupOrder,
            numbers: seen.numbers,
          );
  } else {
    doc =
        services.library.derivedState(id)?.document ??
        loaded.where((p) => p.source.id == id).firstOrNull?.document;
  }
  if (doc == null) return null;
  final clean = withoutCredentials(doc);
  return (
    text: (credentials ? doc : clean.document).toText(),
    count: doc.entries.length,
    secrets: clean.secrets,
  );
};

class LibraryController extends ChangeNotifier implements ListLibrary {
  LibraryController(this.backend, {DateTime Function()? clock, this._probe})
    : _now = clock ?? DateTime.now {
    _sub = backend.libraryUpdates.listen(_apply);
    _epgSub = backend.epgEvents.listen((e) {
      if (e.guideChanged) _guideChanged();
    });
    _keychain?.problem.addListener(notifyListeners);
    _protection = ProtectionMemory.current.changes.listen((_) {
      if (!_disposed) notifyListeners();
    });
    if (backend.latest case final u?) _apply(u);
  }

  @override
  final Backend backend;
  final DateTime Function() _now;

  /// WorldLiveTV lists to choose from in "Add playlist"; `null` where its
  /// component is missing (phones and TVs: there it goes through the server).
  WltvCatalog? worldLive;

  /// Where the choices made for each WorldLiveTV playlist (lists and groups)
  /// are kept, so they can be reopened and changed. It contains no addresses.
  File? worldLiveFile;

  static Map<String, Map<String, Set<String>>> _picksFrom(Object? json) => {
    for (final MapEntry(:key, :value) in (json! as Map).entries)
      '$key': {
        for (final e in (value as Map).entries)
          '${e.key}': {for (final g in e.value as List) '$g'},
      },
  };

  Map<String, Map<String, Set<String>>> _worldLivePicks() {
    try {
      return _picksFrom(jsonDecode(worldLiveFile!.readAsStringSync()));
    } on Object {
      return {}; // no file, or unreadable: start from scratch
    }
  }

  /// Lists and groups chosen for playlist [sourceId]; `null` if it is not a
  /// playlist composed here with WorldLiveTV.
  Map<String, Set<String>>? worldLivePicks(String sourceId) =>
      worldLive == null || worldLiveFile == null
      ? null
      : _worldLivePicks()[sourceId];

  /// Composes the WorldLiveTV playlist with [picks] (`{list: {groups}}`): adds
  /// it, or changes that of [sourceId]. The component provides the address; the
  /// feed remains WorldLiveTV's and the playlist updates by itself.
  Future<String> saveWorldLive(
    Map<String, Set<String>> picks, {
    String? sourceId,
  }) async {
    final url = await worldLive!.listUrl(picks);
    final String id;
    if (_sources.where((s) => s.id == sourceId).firstOrNull case final old?) {
      id = old.id;
      await editSource(old.copyWith(location: url));
      await refreshNow(sourceId: id);
    } else {
      id = await addSource(name: 'WorldLiveTV', location: url);
    }
    final read = worldLiveFile == null
        ? null
        : await readDataFile(
            worldLiveFile!,
            _picksFrom,
            name: tr('WorldLiveTV lists', 'Liste WorldLiveTV'),
            redo: tr('Choose them again', 'Sceglile di nuovo'),
            log: debugPrint,
          );
    if (read?.file case final file?) {
      final all = {...?read?.data}
        ..removeWhere((k, _) => !_sources.any((s) => s.id == k))
        ..[id] = picks;
      // Never half a file.
      File('${file.path}.tmp')
        ..writeAsStringSync(
          jsonEncode({
            for (final e in all.entries)
              e.key: {for (final p in e.value.entries) p.key: p.value.toList()},
          }),
        )
        ..renameSync(file.path);
    }
    notifyListeners();
    return id;
  }

  /// Check of one stream, replaceable in tests (otherwise [StreamProbe]).
  final Future<ProbeResult> Function(ChannelVariant v)? _probe;

  /// Programmes for the grid guide (cached in blocks).
  late final guide = GuideData(backend);
  late final StreamSubscription<LibraryUpdate> _sub;
  late final StreamSubscription<EpgRefreshEvent> _epgSub;
  late final StreamSubscription<void> _protection;

  void _guideChanged() {
    if (_disposed) return;
    _guide.clear();
    guide.clear();
    unawaited(_loadGuideLogos());
    _sameChannels();
  }

  KeychainVault? get _keychain => switch (backend.credentials) {
    final KeychainVault v => v,
    _ => null,
  };

  /// Keychain problem to show to the user (`null`: none).
  String? get credentialProblem => _keychain?.problem.value;

  ChannelLibrary? _library;
  Map<ChannelKey, ChannelNode> _byKey = const {};
  Favorites _favorites = (lists: const [], channels: const {});
  int? _favoriteList;
  bool _reordering = false;
  ChannelSort _sort = ChannelSort.playlist;
  bool Function(ChannelNode, ChannelLibrary)? _hideChannel;
  bool Function(GroupNode)? _hideGroup;
  var _applied = 0;
  List<PlaylistSource> _sources = const [];
  Map<String, SourceStatus> _statuses = const {};
  Set<String> _pending = const {};
  List<String> _groupPath = const [];
  bool _everything = false;
  String _query = '';
  Map<String, String> _errors = const {};
  bool _loading = false;
  bool _disposed = false;

  @override
  ChannelLibrary? get library => _library;
  @override
  List<PlaylistSource> get sources => _sources;

  /// Files the playlists are read from: an export must not replace them.
  List<String> get ownFiles => [
    for (final s in _sources)
      if (s.kind == SourceKind.file) s.location,
  ];
  @override
  SourceStatus? statusOf(String sourceId) => _statuses[sourceId];

  @override
  bool isPending(String sourceId) => _pending.contains(sourceId);

  /// Errors of the last update, by source (credentials already removed).
  @override
  Map<String, String> get errors => _errors;

  /// Why there is not a single channel: the playlists that did not load, each
  /// with its reason. Empty if there are channels.
  List<(PlaylistSource, String)> get failures => [
    if (!_loading && _byKey.isEmpty)
      for (final s in _sources)
        if (_errors[s.id] case final why?) (s, why),
  ];

  @override
  bool get loading => _loading;
  bool get isEmpty => sources.isEmpty;

  /// Selected group (`[]` = all channels). It does not count if a favourites
  /// list is selected.
  List<String> get groupPath => _groupPath;
  String get query => _query;

  /// Selected favourites list (`null`: a group is being viewed).
  int? get favoriteListId => _favoriteList;
  List<FavoriteList> get favoriteLists => _favorites.lists;

  /// Channels of a list that exist in the current playlists, in its order.
  /// Those that disappeared stay saved and come back if they reappear.
  List<ChannelNode> favoritesOf(int listId) => [
    for (final k in _favorites.channels[listId] ?? const <ChannelKey>[])
      ?_byKey[k],
  ];

  /// Everything saved in a list, missing channels included.
  List<ChannelKey> favoriteKeys(int listId) =>
      List.unmodifiable(_favorites.channels[listId] ?? const <ChannelKey>[]);

  Future<void> setFavoriteKeys(int listId, List<ChannelKey> keys) async {
    if (listEquals(keys, favoriteKeys(listId))) return;
    _setFavorites(await backend.setFavorites(listId, keys));
  }

  /// Lists that contain the channel.
  List<int> listsContaining(ChannelKey key) => [
    for (final l in _favorites.lists)
      if (_favorites.channels[l.id]?.contains(key) ?? false) l.id,
  ];

  bool isFavorite(ChannelKey key) => listsContaining(key).isNotEmpty;

  /// [toggleFavorite] would take the channel away: what its menu entry says.
  bool isFavoriteHere(ChannelKey key) => switch (_favoriteList) {
    final id? => _favorites.channels[id]?.contains(key) ?? false,
    null => isFavorite(key),
  };

  /// Starts the periodic updates (playlists and EPG).
  ///
  /// The saved playlists show at once; downloads wait for [network] (the VPNs).
  Future<void> start({Future<void>? network}) async {
    _setLoading(true);
    final round = network == null
        ? backend.start()
        : backend.showCopies().then((_) async {
            await network;
            return backend.start();
          });
    try {
      // They do not depend on the sources: no need to wait for the slowest.
      await Future.wait([_readChoices(), round]);
      _apply(await round);
      await loadFamily();
    } finally {
      _started = true;
      _setLoading(false);
    }
  }

  Future<void> _readChoices() async {
    _setFavorites(await backend.favorites());
    _profiles = await backend.profiles();
    _family = await backend.derivedFamily();
    if (!_disposed) notifyListeners();
  }

  var _started = false;

  /// The saved playlists are still being read: nobody knows yet whether the
  /// library is empty.
  bool get starting => !_started && _sources.isEmpty && _loading;

  void selectGroup(List<String> path) {
    _groupPath = path;
    _everything = false;
    _favoriteList = null;
    _reordering = false;
    notifyListeners();
  }

  /// Shows "All" of playlist [g]: every channel once, by number.
  void selectEverything(GroupNode g) {
    _groupPath = g.path;
    _everything = true;
    _favoriteList = null;
    _reordering = false;
    notifyListeners();
  }

  /// "All" of the playlist in [groupPath] is being viewed. With a single
  /// playlist it is "All channels".
  bool get showsEverything =>
      _favoriteList == null &&
      (_groupPath.isEmpty ? _onlyPlaylist != null : _everything);

  bool isEverythingOf(GroupNode g) =>
      _favoriteList == null && _everything && listEquals(_groupPath, g.path);

  /// The playlist, if the library holds just one: the others have their own
  /// folder (`GroupNode.unit`).
  String? get _onlyPlaylist {
    final root = _library?.root;
    if (root == null || root.groups.any((g) => g.unit != null)) return null;
    return root.allChannels.firstOrNull?.primary.source.id;
  }

  /// Playlist in LCN order? `RemoteLists` knows, through the history.
  bool _usesLcn(String? sourceId) =>
      sourceId != null && history.view.lists.containsKey(sourceId);

  /// Which order "All" is shown in now (`null`: something else is being
  /// viewed).
  AllOrder? get everythingOrder {
    if (!showsEverything) return null;
    final lib = _library!;
    final group = _groupPath.isEmpty ? lib.root : lib.group(_groupPath);
    return group == null ? null : _everythingOf(group).order;
  }

  /// Channels of "All" of playlist [g], hidden ones excluded.
  Iterable<ChannelNode> everythingOf(GroupNode g) =>
      _shown(_everythingOf(g).channels);

  /// With a huge list redoing them at every draw would be slow: they hold as
  /// long as the library, the numbers and the chosen order stay the same.
  final _everythings =
      <
        String,
        ({
          GroupNode group,
          Map<String, int> numbers,
          bool lcn,
          AllOrder order,
          List<ChannelNode> channels,
        })
      >{};

  ({AllOrder order, List<ChannelNode> channels}) _everythingOf(GroupNode g) {
    final lcn = _usesLcn(g.unit ?? _onlyPlaylist);
    if (_everythings[g.pathKey] case final old?
        when identical(old.group, g) &&
            identical(old.numbers, _numbers) &&
            old.lcn == lcn) {
      return (order: old.order, channels: old.channels);
    }
    final channels = [
      for (final c in allInOrder(
        g.allChannels,
        node: (c) => c,
        numberOf: numberOf,
        // Whoever has an LCN, or a number given by hand, is among the saved
        // numbers.
        numbered: lcn ? (c) => _numbers.containsKey(c.key.value) : null,
        normalizer: _library!.normalizer,
      ))
        c.length == 1 ? c.first : JoinedChannel(c),
    ];
    final order = lcn
        ? AllOrder.lcn
        : channels.isNotEmpty && numberOf(channels.first) != null
        ? AllOrder.number
        : AllOrder.list;
    _everythings[g.pathKey] = (
      group: g,
      numbers: _numbers,
      lcn: lcn,
      order: order,
      channels: channels,
    );
    return (order: order, channels: channels);
  }

  /// Shows a favourites list.
  void selectFavorites(int listId) {
    if (!_favorites.lists.any((l) => l.id == listId)) return;
    _favoriteList = listId;
    _reordering = false;
    notifyListeners();
  }

  // View filters (search included): source, only with guide, only favourites.
  // They are not saved: they are a passing look.
  String? _filterSource;
  bool _filterGuide = false;
  bool _filterFavorites = false;
  bool _filterWorking = false;
  Set<VariantKey> _broken = const {};

  String? get filterSource => _filterSource;
  bool get filterGuide => _filterGuide;
  bool get filterFavorites => _filterFavorites;
  bool get filterWorking => _filterWorking;
  bool get hasFilters =>
      _filterSource != null ||
      _filterGuide ||
      _filterFavorites ||
      _filterWorking;

  /// Changes the given filters; `clearSource` removes the source one.
  void setFilters({
    String? source,
    bool clearSource = false,
    bool? withGuide,
    bool? favoritesOnly,
    bool? working,
  }) {
    if (working != null) {
      _filterWorking = working;
      if (working) unawaited(_readBroken());
    }
    if (clearSource) _filterSource = null;
    if (source != null) _filterSource = source;
    if (withGuide != null) _filterGuide = withGuide;
    if (favoritesOnly != null) _filterFavorites = favoritesOnly;
    if (hasFilters) _reordering = false;
    notifyListeners();
  }

  void clearFilters() => setFilters(
    clearSource: true,
    withGuide: false,
    favoritesOnly: false,
    working: false,
  );

  /// Entries that did not work at the last health check.
  Future<void> _readBroken() async {
    final out = <VariantKey>{};
    try {
      for (final s in sources) {
        for (final e in (await backend.health(s.id)).entries) {
          if (e.value.result.status.isProblem) out.add(e.key);
        }
      }
    } on Object {
      return; // Database closed: it stays as it was.
    }
    _broken = out;
    if (!_disposed) notifyListeners();
  }

  Iterable<ChannelNode> _filtered(Iterable<ChannelNode> all) {
    if (!hasFilters) return all;
    final source = _filterSource;
    final favorites = {
      if (_filterFavorites)
        for (final l in _favorites.lists) ...?_favorites.channels[l.id],
    };
    return all.where(
      (c) =>
          (source == null || c.variants.any((v) => v.source.id == source)) &&
          (!_filterGuide || c.variants.any((v) => epgKeyOf(v) != null)) &&
          (!_filterFavorites || favorites.contains(c.key)) &&
          // A channel never checked stays: nobody knows.
          (!_filterWorking ||
              !c.variants.every((v) => _broken.contains(v.key))),
    );
  }

  /// So many channels that a search takes a moment.
  bool get isHuge => _byKey.length > 10000;

  void search(String text) {
    _query = text.trim();
    if (_query.isNotEmpty) _reordering = false;
    notifyListeners();
  }

  /// Top-level groups (without the hidden ones, see [setVisibilityFilter]).
  List<GroupNode> get topGroups => subgroups(_library?.root);

  /// Custom order of the groups: for each parent group (`pathKey`, empty = top
  /// level) the children's keys in the chosen order. New groups go at the end,
  /// in playlist order. Saved in the preferences (`settings.json`), not in the
  /// database.
  @override
  Map<String, List<String>> get groupOrder => Map.unmodifiable(_groupOrder);
  Map<String, List<String>> _groupOrder = const {};

  @override
  void setGroupOrder(Map<String, List<String>> order) {
    if (_library case final lib?) order = rekeyGroups(order, lib);
    _groupOrder = {
      for (final e in order.entries)
        if (e.value.isNotEmpty) e.key: List.unmodifiable(e.value),
    };
    notifyListeners();
  }

  /// Playlists and groups collapsed in the list (`pathKey`): their subgroups
  /// are not shown. Saved in the preferences, like the order.
  Set<String> get closedGroups => Set.unmodifiable(_closedGroups);
  Set<String> _closedGroups = const {};

  void setClosedGroups(Set<String> keys) {
    if (setEquals(keys, _closedGroups)) return;
    _closedGroups = {...keys};
    notifyListeners();
  }

  /// Collapsed: it has subgroups, and they are not shown.
  bool isClosed(GroupNode g) => _closedGroups.contains(g.pathKey);

  void toggleGroup(GroupNode g) => setClosedGroups(
    isClosed(g)
        ? ({..._closedGroups}..remove(g.pathKey))
        : {..._closedGroups, g.pathKey},
  );

  /// Visible groups that can be collapsed, at every level.
  Iterable<GroupNode> get foldableGroups sync* {
    Iterable<GroupNode> inside(GroupNode? g) sync* {
      for (final s in subgroups(g)) {
        if (subgroups(s).isNotEmpty) yield s;
        yield* inside(s);
      }
    }

    yield* inside(_library?.root);
  }

  /// Collapses or expands all playlists and all groups.
  void setAllClosed(bool closed) => setClosedGroups({
    if (closed)
      for (final g in foldableGroups) g.pathKey,
  });

  /// The group to highlight is [g]: the chosen one, or the collapsed one
  /// containing it.
  bool isShownAsSelected(GroupNode g) {
    if (_favoriteList != null || _groupPath.length < g.path.length) {
      return false;
    }
    if (_everything && !isClosed(g)) return false; // its "All" entry
    return listEquals(_groupPath.sublist(0, g.path.length), g.path) &&
        (_groupPath.length == g.path.length || isClosed(g));
  }

  /// `true` if the children of [parent] have an order chosen by hand.
  bool hasGroupOrder(GroupNode? parent) =>
      _groupOrder.containsKey(parent?.pathKey ?? '');

  List<GroupNode> _ordered(GroupNode? parent) {
    final all = parent?.groups ?? const <GroupNode>[];
    final order = _groupOrder[parent?.pathKey ?? ''];
    if (order == null) return all;
    final at = {for (final (i, k) in order.indexed) k: i};
    final indexed = [...all.indexed]
      ..sort((a, b) {
        final c = (at[a.$2.key] ?? order.length + a.$1).compareTo(
          at[b.$2.key] ?? order.length + b.$1,
        );
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    return [for (final (_, g) in indexed) g];
  }

  /// Moves [g] by one place (up with [delta] −1, down with +1) among the
  /// visible groups of the same parent. `false` if it is already at the edge.
  bool moveGroup(GroupNode g, int delta) {
    if (g.path.isEmpty) return false;
    final parent = _library?.group(g.path.sublist(0, g.path.length - 1));
    if (parent == null) return false;
    final visible = subgroups(parent);
    final i = visible.indexWhere((x) => x.key == g.key);
    final j = i + delta.sign;
    if (i < 0 || j < 0 || j >= visible.length) return false;
    final all = [for (final x in _ordered(parent)) x.key];
    final a = all.indexOf(g.key), b = all.indexOf(visible[j].key);
    all[a] = visible[j].key;
    all[b] = g.key;
    setGroupOrder({..._groupOrder, parent.pathKey: all});
    return true;
  }

  /// Back to playlist order for the children of [parent].
  void resetGroupOrder(GroupNode? parent) {
    final key = parent?.pathKey ?? '';
    if (!_groupOrder.containsKey(key)) return;
    setGroupOrder({..._groupOrder}..remove(key));
  }

  /// Visible subgroups of [g], in the chosen order.
  List<GroupNode> subgroups(GroupNode? g) {
    final hide = _hideGroup;
    final all = _ordered(g);
    return hide == null
        ? all
        : [
            for (final s in all)
              if (!hide(s)) s,
          ];
  }

  /// Hides channels and groups everywhere (list, search, guide, numbers,
  /// zapping): parental control uses it. `null` removes the filter.
  void setVisibilityFilter({
    bool Function(ChannelNode, ChannelLibrary)? channel,
    bool Function(GroupNode)? group,
  }) {
    _hideChannel = channel;
    _hideGroup = group;
    notifyListeners();
  }

  /// Hidden by the [setVisibilityFilter] filter.
  bool isHidden(ChannelNode c) {
    final hide = _hideChannel, lib = _library;
    return hide != null && lib != null && hide(c, lib);
  }

  Iterable<ChannelNode> _shown(Iterable<ChannelNode> all) {
    final hide = _hideChannel, lib = _library;
    return hide == null || lib == null ? all : all.where((c) => !hide(c, lib));
  }

  /// Channels to show: those of the selected group (with its subgroups) and, if
  /// there is a search, only those that match it (see `ChannelSearch`).
  ///
  /// Kept until something that decides it changes: with huge lists searching or
  /// sorting takes time, and the interface asks at every draw.
  List<ChannelNode> get visibleChannels =>
      _view ??= UnmodifiableListView(_visible());
  List<ChannelNode>? _view;

  /// Everything that decides [visibleChannels] passes from here.
  @override
  void notifyListeners() {
    _view = null;
    super.notifyListeners();
  }

  /// Something to redraw, but the channels to show are the same.
  void _sameChannels() => super.notifyListeners();

  List<ChannelNode> _visible() {
    final lib = _library;
    if (lib == null) return const [];
    final Iterable<ChannelNode> all;
    if (_favoriteList case final id?) {
      all = _filtered(_shown(favoritesOf(id)));
    } else {
      final group = _groupPath.isEmpty ? lib.root : lib.group(_groupPath);
      all = _filtered(
        group == null
            ? const <ChannelNode>[]
            : showsEverything
            ? everythingOf(group)
            : _shown(group.allChannels),
      );
    }
    if (_query.isEmpty) {
      return sortChannels(
        all,
        _sort,
        normalizer: lib.normalizer,
        numberOf: numberOf,
      );
    }
    // Tolerant search (accents, typos, group, number): with playlist order the
    // closest matches come first, otherwise the chosen sorting holds.
    final found = ChannelSearch(
      _query,
      normalizer: lib.normalizer,
      numberOf: numberOf,
    ).rank(all);
    return _sort == ChannelSort.playlist
        ? found
        : sortChannels(
            found,
            _sort,
            normalizer: lib.normalizer,
            numberOf: numberOf,
          );
  }

  /// Numbers the user gave to channels (channel key → number). They win over
  /// the playlist's, which is never touched. Saved in the preferences
  /// (`settings.json`), like the group order.
  @override
  Map<String, int> get numbers => Map.unmodifiable(_numbers);
  Map<String, int> _numbers = const {};

  @override
  void setNumbers(Map<String, int> numbers) {
    _numbers = Map.of(numbers);
    notifyListeners();
  }

  /// Number of a channel: the one given by the user, otherwise `tvg-chno`.
  @override
  num? numberOf(ChannelNode c) => ChannelNumbers(_numbers).of(c);

  /// Gives [n] to [c] (`null` = back to the playlist's number). A number
  /// belongs to one channel only: whoever had received it from the user loses
  /// it.
  void setNumber(ChannelNode c, int? n) => setNumbers({
    for (final MapEntry(:key, :value) in _numbers.entries)
      if (key != c.key.value && value != n) key: value,
    c.key.value: ?n,
  });

  /// Numbers [channels] in sequence starting from [from].
  void numberInOrder(Iterable<ChannelNode> channels, int from) {
    // The same channel can appear in several groups: it counts only once.
    final keys = {for (final c in channels) c.key.value};
    final given = {for (final (i, k) in keys.indexed) k: from + i};
    final taken = given.values.toSet();
    setNumbers({
      for (final MapEntry(:key, :value) in _numbers.entries)
        if (!taken.contains(value)) key: value,
      ...given,
    });
  }

  /// Channel with number [n] typed on the keyboard or remote control, following
  /// the rule of [ChannelNumbers]. `null` if there is none.
  ChannelNode? channelByNumber(int n) {
    final lib = _library;
    if (lib == null) return null;
    return ChannelNumbers(_numbers)
        .find(n, visible: visibleChannels, all: _shown(lib.root.allChannels));
  }

  /// Sorting of the view: playlist order by default. The others (alphabetical,
  /// by number) only change the view, never the playlist nor the custom order.
  ChannelSort get channelSort => _sort;

  void setChannelSort(ChannelSort sort) {
    _sort = sort;
    if (sort != ChannelSort.playlist) _reordering = false;
    notifyListeners();
  }

  /// Adds a source (file or link). Credentials in the address go to the
  /// keychain; the database keeps the address with placeholders.
  ///
  /// With [choose] the playlist stays "pending" (nothing gets in) until the
  /// user picks groups and channels with [applyImportChoice].
  @override
  Future<String> addSource({
    required String name,
    required String location,
    bool choose = false,
    Duration? refreshInterval,
    String? id,
  }) async {
    refreshInterval ??= YoutubeChannel.isLink(location)
        ? YoutubeChannel.refresh
        : const Duration(hours: 12);
    // Sharing links (Drive, Dropbox, OneDrive): direct download.
    final text = directDownloadUrl(location.trim());
    final isUrl = isRemoteUrl(text);
    var saved = text;
    id ??= 's${DateTime.now().microsecondsSinceEpoch}';
    if (isUrl) {
      final extracted = extractCredentials(text);
      saved = extracted.template;
      if (extracted.credentials case final c?) {
        await backend.credentials.write(id, c);
      }
    }
    _sources = await backend.saveSource(
      PlaylistSource(
        id: id,
        name: name.trim().isEmpty ? _defaultName(text) : name.trim(),
        kind: isUrl ? SourceKind.url : SourceKind.file,
        location: saved,
        priority: sources.length,
        refreshInterval: isUrl ? refreshInterval : null,
      ),
    );
    if (choose) {
      _apply(await backend.setSourceFilter(id, const SourceFilter.pending()));
    }
    notifyListeners();
    await refreshNow(sourceId: id);
    return id;
  }

  /// Links a Palinsestra server: its unified playlist becomes a source (the
  /// guide comes with it). Throws [ServerLinkException] without adding anything
  /// if the server does not answer or the token is wrong.
  Future<String> addServer({
    required String name,
    required String address,
    required String token,
  }) async {
    return addServerLink(
      name: name,
      link: await ServerLink.connect(address, token),
    );
  }

  /// Like [addServer], for a link already made (also with the code,
  /// [ServerPairing]).
  Future<String> addServerLink({
    required String name,
    required ServerLink link,
  }) async {
    final id = await addSource(
      name: name.trim().isEmpty ? 'Palinsestra Server' : name,
      location: link.playlistUrl,
      // It is at home and costs little: changes made on the server arrive soon.
      refreshInterval: const Duration(hours: 1),
    );
    if (link.control case final control?) {
      final base = XtreamLogin.fromServer(link.playlistUrl)!.base;
      await ServerRecorder(backend).remember(id, base, control);
    }
    return id;
  }

  /// Adds an Xtream Codes account: live channels and guide come from the
  /// server. Throws [XtreamException] without adding anything if the server
  /// does not answer or does not accept the login.
  Future<String> addXtream({
    required String name,
    required XtreamLogin login,
    bool choose = false,
    String? id,
  }) async {
    await login.check();
    return addSource(
      name: name.trim().isEmpty ? login.base.host : name,
      location: login.apiUrl,
      choose: choose,
      id: id,
    );
  }

  // ----------------------------------------------------- TV guides (XMLTV)

  /// Configured guides, in order of priority: those of the playlists and those
  /// added by hand.
  @override
  Future<List<EpgSource>> guides() async => [
    for (final g in await backend.guides())
      if (g.feed != null) g,
  ];

  /// Adds an XMLTV guide (link or file, `.gz` too). Returns the reason if it
  /// cannot (`null` = added, the download has started).
  @override
  Future<String?> addGuide({
    required String name,
    required String location,
    List<String> mirrors = const [],
  }) async {
    final text = directDownloadUrl(location.trim());
    if (text.isEmpty) {
      return tr(
        'Type a link or the path of a file',
        'Scrivi un link o il percorso di un file',
      );
    }
    final isUrl = isRemoteUrl(text);
    if (!isUrl) {
      if (text.contains('://')) {
        return tr(
          'The link must start with http, https, ftp or webdav',
          'Il link deve iniziare con http, https, ftp o webdav',
        );
      }
      if (!File(text).isAbsolute || !File(text).existsSync()) {
        return tr(
          'File not found: the full path is needed',
          'File non trovato: serve il percorso completo',
        );
      }
    } else if ((Uri.tryParse(text)?.host ?? '').isEmpty) {
      return tr('Invalid link', 'Link non valido');
    }
    final title = name.trim().isEmpty ? _defaultName(text) : name.trim();
    if (AppServices.isPlaylistGuide(title)) {
      return tr('Name not allowed', 'Nome non ammesso');
    }
    final extracted = isUrl ? extractCredentials(text) : null;
    final saved = extracted?.template ?? text;
    final all = await backend.guides();
    if (all.any((g) => g.name == title)) {
      return tr(
        'There is already a guide with this name: choose another one',
        'C\'è già una guida con questo nome: scegline un altro',
      );
    }
    if (all.any((g) => g.feed?.location == saved)) {
      return tr('This guide is already there', 'Questa guida c\'è già');
    }
    if (extracted?.credentials case final c?) {
      await backend.credentials.write(AppServices.epgCredentialKey(title), c);
    }
    await backend.saveGuide(
      EpgFeed(
        name: title,
        kind: isUrl ? EpgFeedKind.url : EpgFeedKind.file,
        location: saved,
        mirrors: mirrors,
      ),
    );
    return null;
  }

  /// The guides to choose from, by country.
  final guideSources = GuideSources();

  /// Deletes a guide added by hand, with its programmes.
  @override
  Future<void> removeGuide(String name) async {
    final gone = (await backend.guides()).where((g) => g.name == name);
    await backend.removeGuide(name);
    _guideChanged();
    if (gone.firstOrNull?.feed case final feed?) {
      await AppFolders.forgetPicked(feed.location);
    }
  }

  // ---------------------------------------- partial import and duplicates

  /// Preview of an already loaded playlist (`null` if not available).
  @override
  Future<ImportPreview?> importPreview(String sourceId) =>
      backend.importPreview(sourceId);

  /// Current import choice of a playlist.
  @override
  Future<SourceFilter> sourceFilter(String sourceId) =>
      backend.sourceFilter(sourceId);

  /// Saves what to import from a playlist (reapplied at every update).
  @override
  Future<void> applyImportChoice(String sourceId, SourceFilter filter) async =>
      _apply(await backend.setSourceFilter(sourceId, filter));

  Future<List<DuplicateView>> duplicates() => backend.duplicates();

  // ------------------------------------------------------ playlist manager

  // ------------------------------------------------- derived playlists

  Map<String, DerivedSummary> _family = const {};

  /// Derived playlists ("children"): child → summary.
  Map<String, DerivedSummary> get family => _family;

  /// Parents of each child.
  Map<String, Set<String>> get parentsOf => {
    for (final MapEntry(:key, :value) in _family.entries) key: value.parentIds,
  };

  Future<void> loadFamily() async {
    final f = await backend.derivedFamily();
    if (_disposed) return;
    _family = f;
    _sameChannels();
  }

  /// Creates a child of [parents]; returns its id.
  Future<String> createDerived({
    required String name,
    required List<ParentLink> parents,
    bool follow = true,
  }) async {
    final id = 'd${DateTime.now().microsecondsSinceEpoch}';
    _apply(
      await backend.createDerived(
        id: id,
        name: name.trim(),
        parents: parents,
        follow: follow,
      ),
    );
    await loadFamily();
    return id;
  }

  Future<void> updateDerived(
    String id, {
    bool? follow,
    List<ParentLink>? parents,
  }) async {
    _apply(await backend.updateDerived(id, follow: follow, parents: parents));
    await loadFamily();
  }

  /// Approves or discards the pending entries whose index is in [indexes].
  Future<void> resolvePending(
    String id,
    Set<int> indexes, {
    required bool approve,
  }) async {
    _apply(await backend.resolvePending(id, indexes, approve: approve));
    await loadFamily();
  }

  /// Resolves an entry's conflicts with the parent's value.
  Future<void> takeParentValues(String id, int index) async {
    _apply(await backend.takeParentValues(id, index));
    await loadFamily();
  }

  // ------------------------------------------------------------ editor

  /// Editor rows of a child (`null` if it is not a child).
  Future<EditorContent?> editorView(String id) => backend.editorView(id);

  /// Edits a child (can be undone). Throws [ArgumentError] if the edit is not
  /// valid (for example an empty name). Returns `false` if nothing changed (and
  /// then there is nothing to undo).
  Future<bool> editDerived(
    String id,
    String label,
    void Function(DerivedState state) op, {
    bool alone = false,
  }) async {
    final u = await backend.editDerived(id, label, op, alone: alone);
    if (u == null) return false;
    _apply(u);
    await loadFamily();
    return true;
  }

  Future<String?> derivedText(String id) => backend.derivedText(id);
  Future<List<TvgSuggestion>> tvgSuggestions(String id) =>
      backend.tvgSuggestions(id);
  Future<String?> exportDerived(String id, {bool withCredentials = false}) =>
      backend.exportDerived(id, withCredentials: withCredentials);

  /// Playlist [id] to put in a file: as seen here ([seen]) or as the provider
  /// supplied it. `null` if it is not loaded; `secrets` is the number of
  /// channels with a login in the address, removed without [credentials].
  Future<ExportedList?> exportList(
    String id, {
    bool seen = true,
    bool credentials = false,
  }) => backend.run(
    _export(
      id,
      credentials: credentials,
      seen: seen ? (groupOrder: groupOrder, numbers: numbers) : null,
    ),
  );

  /// Version history. `RemoteLists` replaces it to follow order changes on its
  /// own, as it also knows about playlists in LCN order.
  late ListHistory history = ListHistory(
    RemoteView(this, Lcn()),
    save: () async {},
  );

  /// Versions of a playlist, or of the order of everything without [id].
  Future<List<HistoryVersion>> versions(HistoryScope scope, String? id) =>
      history.versions(scope, id);

  Future<VersionDiff?> compareVersions(
    HistoryScope scope,
    String? id,
    int from, [
    int? to,
  ]) => history.compare(scope, id, from, to);

  /// Restores a version. It is an edit like any other: the present one stays in
  /// the history. Returns a notice if something stayed as it was; throws
  /// [RemoteRefused] if the version no longer exists.
  Future<String?> restoreVersion(
    HistoryScope scope,
    String? id,
    int version,
  ) async {
    final note = await history.restore(scope, id, version);
    if (scope == HistoryScope.editor) await loadFamily();
    return note;
  }

  Future<void> undoEdit(String id, {bool redo = false}) async {
    _apply(await backend.undoEdit(id, redo: redo));
    await loadFamily();
  }

  Future<Map<String, List<({int index, String title})>>> entriesFromParent(
    String parentId,
  ) => backend.entriesFromParent(parentId);

  Future<bool> canAddParent(String childId, String parentId) =>
      backend.canAddParent(childId, parentId);

  /// Updates with changes (channels added, removed, changed).
  Future<List<ChangeRecord>> changeHistory(String sourceId) =>
      backend.changeHistory(sourceId);

  // ------------------------------------------------------ stream health

  /// Health check in progress or just finished (one at a time).
  HealthRun? get healthRun => _healthRun;
  HealthRun? _healthRun;

  /// Last saved results of a playlist's checks.
  Future<Map<VariantKey, HealthRecord>> health(String sourceId) =>
      backend.health(sourceId);

  /// Visible entries of a playlist, in playlist order.
  List<ChannelVariant> variantsOf(String sourceId) => [
    for (final c in _library?.allChannels ?? const <ChannelNode>[])
      for (final v in c.variants)
        if (v.source.id == sourceId) v,
  ]..sort((a, b) => a.order.compareTo(b.order));

  /// Starts **by hand** the check of [variants] of a playlist: few simultaneous
  /// connections and a pause between requests, so as not to bother the
  /// provider. Returns `null` if another check is in progress.
  HealthRun? startHealthCheck(
    String sourceId,
    List<ChannelVariant> variants, {
    int concurrency = 1,
    Duration pause = const Duration(milliseconds: 500),
  }) {
    if (_healthRun?.running ?? false) return null;
    final probe = _probe == null ? StreamProbe() : null;
    final run = _healthRun = HealthRun(
      sourceId: sourceId,
      variants: variants,
      concurrency: concurrency,
      pause: pause,
      probe:
          _probe ??
          (v) => NetworkOptions.via(
            v.route,
            () =>
                probe!.probe(v.entry.streamUrl, userAgent: v.source.userAgent),
          ),
      save: backend.saveHealth,
    );
    _sameChannels();
    unawaited(
      // An error while saving (database closed) must do no harm.
      run.start().catchError((Object _) {}).whenComplete(() {
        probe?.close();
        if (_filterWorking) unawaited(_readBroken());
        if (!_disposed) _sameChannels();
      }),
    );
    return run;
  }

  void stopHealthCheck() => _healthRun?.stop();

  /// EPG guide coverage of a playlist.
  Future<EpgCoverage> epgCoverage(String sourceId) =>
      backend.epgCoverage(sourceId, _now());

  Future<List<GuideChannel>> guideChannels() => backend.guideChannels();

  /// Matches (id of the guide channel) or unlinks (`null`) entries to the
  /// guide. It only affects the guide: failover does not change.
  Future<void> setEpgLinks(Map<VariantKey, String?> links) async {
    if (links.isEmpty) return;
    _apply(await backend.setEpgLinks(links));
  }

  /// Automatic rules of a playlist (reapplied at every update, on top of the
  /// original).
  Future<List<SourceRule>> sourceRules(String sourceId) =>
      backend.sourceRules(sourceId);

  @override
  Future<void> setSourceRules(String sourceId, List<SourceRule> rules) async =>
      _apply(await backend.setSourceRules(sourceId, rules));

  /// Names of a playlist's original groups.
  // ----------------------------------------------------- source profiles

  List<SourceProfile> _profiles = const [];

  /// Source profiles (loaded with [loadProfiles]).
  List<SourceProfile> get profiles => _profiles;

  /// Playlists on right now.
  Set<String> get enabledSources => {
    for (final s in sources)
      if (s.enabled) s.id,
  };

  /// The profile matching the playlists on right now, if any.
  SourceProfile? get activeSourceProfile =>
      activeProfile(_profiles, enabledSources, {for (final s in sources) s.id});

  Future<void> loadProfiles() async {
    final p = await backend.profiles();
    if (_disposed) return;
    _profiles = p;
    _sameChannels();
  }

  /// Saves the playlists on right now as a profile (new, or [id] to update).
  Future<int> saveProfile(String name, {int? id, Set<String>? sources}) async {
    final out = await backend.saveProfile(
      name,
      sources ?? enabledSources,
      id: id,
    );
    await loadProfiles();
    return out;
  }

  Future<void> removeProfile(int id) async {
    await backend.removeProfile(id);
    await loadProfiles();
  }

  /// Applies a profile; returns the playlists that were on before (to undo with
  /// [setEnabledSources]), `null` if there is nothing to do.
  Future<Set<String>?> applyProfile(int id) async {
    final p = _profiles.where((p) => p.id == id).firstOrNull;
    final existing = {for (final s in sources) s.id};
    if (p == null || p.sources.intersection(existing).isEmpty) return null;
    final before = enabledSources;
    await setEnabledSources(p.sources.intersection(existing));
    return before;
  }

  Future<void> setEnabledSources(Set<String> ids) async {
    _setLoading(true);
    try {
      _apply(await backend.setEnabledSources(ids));
    } finally {
      _setLoading(false);
    }
  }

  /// Playlist statistics (`null` if not loaded yet).
  Future<PlaylistStats?> sourceStats(String sourceId) =>
      backend.sourceStats(sourceId);

  Future<List<String>> sourceGroups(String sourceId) =>
      backend.sourceGroups(sourceId);

  /// JSON text with a playlist's choices (to copy or save).
  Future<String> exportChoices(String sourceId) async =>
      (await backend.choices(sourceId)).encode();

  /// Applies exported choices; throws [FormatException] if the text is not
  /// valid. The previous state stays in the history.
  Future<void> importChoices(String sourceId, String text) async {
    final choices = SourceChoices.decode(sourceId, text);
    _apply(
      await backend.setChoices(
        sourceId,
        choices,
        label: tr('Rules import', 'Importazione regole'),
      ),
    );
  }

  /// Moves a source by [delta] places (priority: first = highest).
  Future<void> moveSource(String id, int delta) async {
    final j = sources.indexWhere((s) => s.id == id) + delta;
    if (j >= 0 && j < sources.length) await placeSource(id, j);
  }

  /// Takes a source to place [j] of the list (-1 = to the end).
  @override
  Future<void> placeSource(String id, int j) async {
    final ids = [for (final s in sources) s.id];
    final i = ids.indexOf(id);
    if (i < 0) return;
    if (j < 0 || j >= ids.length) j = ids.length - 1;
    ids
      ..removeAt(i)
      ..insert(j, id);
    _apply(await backend.reorderSources(ids));
  }

  /// Saves the edits to a source (name, link, User-Agent, interval, on/off).
  /// Credentials in the link go to the keychain.
  @override
  Future<void> editSource(PlaylistSource source) async {
    var s = source;
    if (s.kind == SourceKind.url) {
      s = s.copyWith(location: directDownloadUrl(s.location));
      final extracted = extractCredentials(s.location);
      if (extracted.credentials case final c?) {
        await backend.credentials.write(s.id, c);
        s = s.copyWith(location: extracted.template);
      }
    }
    _setLoading(true);
    try {
      _apply(await backend.editSource(s));
    } finally {
      _setLoading(false);
    }
  }

  Future<PlaylistComparison?> compareSources(String a, String b) =>
      backend.compareSources(a, b);

  /// Playlists already present that are very similar to the one just loaded.
  Future<List<PlaylistComparison>> sisters(String sourceId) =>
      backend.sisters(sourceId);

  /// "It is a new version of [oldId]": [oldId] takes the link (and credentials)
  /// of [newId], which is removed. The choices made on [oldId] (groups, hidden,
  /// order) stay.
  Future<void> replaceSource(String oldId, String newId) async {
    final old = sources.where((s) => s.id == oldId).firstOrNull;
    final fresh = sources.where((s) => s.id == newId).firstOrNull;
    if (old == null || fresh == null) return;
    final c = await backend.credentials.read(newId);
    final before = await backend.credentials.read(oldId);
    if (c != null) {
      await backend.credentials.write(oldId, c);
    } else if (_keychain?.isUnread(newId) ?? false) {
      // Going on would throw away both logins; the page already says why.
      return;
    } else {
      await backend.credentials.delete(oldId);
    }
    // The new one goes last: stopped half way, its link is still somewhere.
    try {
      _sources = await backend.saveSource(
        old.copyWith(
          kind: fresh.kind,
          location: fresh.location,
          userAgent: fresh.userAgent,
        ),
      );
    } on Object {
      await (before == null
          ? backend.credentials.delete(oldId)
          : backend.credentials.write(oldId, before));
      rethrow;
    }
    await refreshNow(sourceId: oldId);
    await removeSource(newId);
  }

  /// Hides (or shows again) entries: they stay in the playlist, not in the
  /// list.
  Future<void> setHidden(Set<VariantKey> keys, bool hidden) async {
    if (keys.isEmpty) return;
    _apply(await backend.setHidden(keys, hidden));
  }

  /// "Keep separate": the duplicate is no longer suggested.
  Future<void> setDuplicateDismissed(String id, bool dismissed) =>
      backend.setDuplicateDismissed(id, dismissed);

  Future<List<({VariantKey key, String source})>> hiddenVariants() =>
      backend.hiddenVariants();

  // --------------------------------------------------------- favourites

  /// New favourites list; returns its id.
  Future<int> createFavoriteList(String name) async {
    final r = await backend.createFavoriteList(
      name.trim().isEmpty ? tr('Favourites', 'Preferiti') : name.trim(),
    );
    _setFavorites(r.favorites);
    return r.id;
  }

  Future<void> renameFavoriteList(int listId, String name) async {
    if (name.trim().isEmpty) return;
    _setFavorites(await backend.renameFavoriteList(listId, name.trim()));
  }

  Future<void> deleteFavoriteList(int listId) async =>
      _setFavorites(await backend.deleteFavoriteList(listId));

  Future<void> addFavorite(int listId, ChannelNode channel) async =>
      _setFavorites(await backend.addFavorite(listId, channel.key));

  Future<void> removeFavorite(int listId, ChannelNode channel) async =>
      _setFavorites(await backend.removeFavorite(listId, channel.key));

  /// Quick access: adds or removes the channel in the selected list. Without
  /// one it is removed from every list or, if it is in none, added to the first
  /// (created if there is none).
  Future<void> toggleFavorite(ChannelNode channel) async {
    if (isFavoriteHere(channel.key)) {
      final lists = switch (_favoriteList) {
        final id? => [id],
        null => listsContaining(channel.key),
      };
      for (final id in lists) {
        await removeFavorite(id, channel);
      }
      return;
    }
    final listId =
        _favoriteList ??
        _favorites.lists.firstOrNull?.id ??
        await (_firstList ??= createFavoriteList(tr('Favourites', 'Preferiti'))
            .whenComplete(() => _firstList = null));
    await addFavorite(listId, channel);
  }

  /// The first list, while it is being created: two stars in a row want the
  /// same one.
  Future<int>? _firstList;

  // --------------------------------------------------------- custom order

  /// The selected group, if its channels can be reordered: only groups without
  /// subgroups (the view shows exactly their channels).
  GroupNode? get _orderableGroup {
    if (_favoriteList != null || _groupPath.isEmpty) return null;
    final g = _library?.group(_groupPath);
    return g != null && g.groups.isEmpty ? g : null;
  }

  /// Can the current view be reordered (favourites list or "leaf" group,
  /// without search)?
  bool get canReorder =>
      _query.isEmpty &&
      !hasFilters &&
      _sort == ChannelSort.playlist &&
      (_favoriteList != null || _orderableGroup != null);

  /// "Edit order" mode: the order only changes on request.
  bool get reordering => _reordering && canReorder;

  /// Editable custom order only for groups (favourites always have their own).
  bool get canResetOrder => _orderableGroup != null;

  void setReordering(bool on) {
    _reordering = on && canReorder;
    notifyListeners();
  }

  /// Moves a channel of the current view from [oldIndex] to [newIndex] (final
  /// position, like `ReorderableListView.onReorderItem`).
  Future<void> reorder(int oldIndex, int newIndex) async {
    if (!canReorder) return;
    final list = [...visibleChannels];
    if (oldIndex < 0 || oldIndex >= list.length || oldIndex == newIndex) {
      return;
    }
    final moved = list.removeAt(oldIndex);
    list.insert(newIndex.clamp(0, list.length), moved);
    final keys = [for (final c in list) c.key];
    if (_favoriteList case final id?) {
      // Right away in the view.
      _favorites = _withOrder(_favorites, id, keys);
      notifyListeners();
      await _saveOrder(id, const [], keys, (keys) async {
        _setFavorites(await backend.setFavoriteOrder(id, keys));
      });
    } else if (_orderableGroup case final g?) {
      g.channels
        ..clear()
        ..addAll(list);
      notifyListeners();
      await _saveGroupOrder(g, keys);
    }
  }

  /// [f] with list [id] in the order of [keys]; the channels not among them
  /// (missing from the playlists) stay at the end.
  static Favorites _withOrder(Favorites f, int id, List<ChannelKey> keys) {
    final saved = {...?f.channels[id]}, moved = keys.toSet();
    return (
      lists: f.lists,
      channels: {
        ...f.channels,
        id: [
          ...moved.where(saved.contains),
          ...saved.where((k) => !moved.contains(k)),
        ],
      },
    );
  }

  /// Orders changed here and still being saved, by group (`pathKey`) or
  /// favourites list (id): always the newest.
  final _moved = <Object, ({List<String> path, List<ChannelKey> keys})>{};

  Future<void> _saveGroupOrder(GroupNode g, List<ChannelKey> keys) =>
      _saveOrder(g.pathKey, g.path, keys, (keys) async {
        _apply(await backend.setCustomOrder(g.pathKey, keys));
      });

  /// One save at a time: with a huge library each takes a while, and its answer
  /// carries the order of when it was asked, not that of the moves made since.
  Future<void> _saveOrder(
    Object of,
    List<String> path,
    List<ChannelKey> keys,
    Future<void> Function(List<ChannelKey> keys) save,
  ) async {
    final saving = _moved.containsKey(of);
    _moved[of] = (path: path, keys: keys);
    if (saving) return; // whoever is saving goes on with this one
    try {
      for (var done = false; !done;) {
        final sent = _moved[of]!.keys;
        try {
          await save(sent);
        } on Object {
          // A newer order still has its chance.
          if (identical(sent, _moved[of]!.keys)) rethrow;
        }
        done = identical(sent, _moved[of]!.keys);
      }
    } finally {
      _moved.remove(of);
    }
  }

  /// Channel order of several groups (`GroupNode.pathKey` → keys, empty = the
  /// playlist's): for whoever changes it from outside the view.
  @override
  Future<void> setChannelOrders(Map<String, List<ChannelKey>> orders) async {
    if (orders.isNotEmpty) _apply(await backend.setCustomOrders(orders));
  }

  /// Back to playlist order for the selected group.
  Future<void> resetOrder() async {
    final g = _orderableGroup;
    if (g == null) return;
    await _saveGroupOrder(g, const []);
  }

  /// Deletes a playlist. The entries listed in [removeFromChildren] (child →
  /// indexes) leave its children; the others stay as independent copies.
  @override
  Future<void> removeSource(
    String id, {
    Map<String, Set<int>> removeFromChildren = const {},
  }) async {
    final gone = _sources.where((s) => s.id == id).firstOrNull;
    _apply(
      await backend.removeSource(id, removeFromChildren: removeFromChildren),
    );
    await backend.credentials.delete(AppServices.serverCredentialKey(id));
    // "New version of": another playlist may read the same file.
    if (gone != null && !_sources.any((s) => s.location == gone.location)) {
      await AppFolders.forgetPicked(gone.location);
    }
    await loadFamily();
  }

  /// "Update now" (one source or all). User name saved for a source. The
  /// password never goes back to the interface: it can only be replaced.
  Future<String?> usernameOf(String sourceId) async =>
      (await backend.credentials.read(sourceId))?.username;

  /// Updates a source's credentials in the keychain; then [refreshNow].
  /// `null` (or empty) for [password] and [token] = leave them as they are; an
  /// empty [username] removes it.
  Future<void> updateCredentials(
    String sourceId, {
    required String username,
    String? password,
    String? token,
  }) async {
    final old =
        await backend.credentials.read(sourceId) ?? const SourceCredentials();
    String? keep(String? v, String? previous) =>
        v == null || v.isEmpty ? previous : v;
    final user = username.trim();
    await backend.credentials.write(
      sourceId,
      SourceCredentials(
        username: user.isEmpty ? null : user,
        password: keep(password, old.password),
        token: keep(token, old.token),
        headers: old.headers,
        values: old.values,
      ),
    );
  }

  @override
  Future<void> refreshNow({String? sourceId}) async {
    _setLoading(true);
    try {
      _apply(await backend.refreshNow(sourceId: sourceId));
    } finally {
      _setLoading(false);
    }
  }

  // "On air / next" guide: read from the isolate in blocks, kept until the
  // programme on air ends.
  final _guide = <NowNextKey, ({NowNext value, DateTime until})>{};
  final _wanted = <NowNextKey>{};
  bool _fetching = false;

  /// Programme on air and next for a variant (through `tvg-id`).
  ///
  /// Returns the last known value right away (even `null` the first time) and,
  /// if needed, asks the isolate: on arrival the interface redraws.
  NowNext? nowNext(ChannelVariant v) {
    final key = epgKeyOf(v);
    if (key == null) return null;
    final cached = _guide[key];
    if (cached == null || !_now().isBefore(cached.until)) {
      if (_wanted.add(key) && !_fetching) scheduleMicrotask(_fetchGuide);
    }
    return cached?.value;
  }

  Future<void> _fetchGuide() async {
    if (_fetching || _wanted.isEmpty || _disposed) return;
    _fetching = true;
    final keys = _wanted.toList();
    _wanted.clear();
    final at = _now();
    try {
      final result = await backend.nowNext(keys, at);
      if (_disposed) return;
      for (final MapEntry(:key, :value) in result.entries) {
        _guide[key] = (value: value, until: _validUntil(value, at));
      }
      _sameChannels();
    } on Object catch (e) {
      debugPrint(tr('Guide not available: $e', 'Guida non disponibile: $e'));
    } finally {
      _fetching = false;
    }
    if (_wanted.isNotEmpty) unawaited(_fetchGuide());
  }

  /// The data holds until the programme on air ends or the next one starts;
  /// without programmes it is retried after a few minutes.
  static DateTime _validUntil(NowNext v, DateTime at) {
    final limit = at.add(const Duration(minutes: 5));
    final end = v.now?.stop ?? v.next?.start;
    if (end == null || end.isAfter(limit)) return limit;
    return end.isAfter(at) ? end : at.add(const Duration(seconds: 30));
  }

  /// Applies an update that arrived from the isolate (only once: the same round
  /// arrives both as a result and as an event).
  void _apply(LibraryUpdate u) {
    if (_disposed || u.seq <= _applied) return;
    _applied = u.seq;
    _errors = u.errors;
    _sources = u.sources;
    _statuses = u.statuses;
    _pending = u.pending;
    // Removed or switched off: nothing of it is left to show.
    if (!_sources.any((s) => s.id == _filterSource && s.enabled)) {
      _filterSource = null;
    }
    // An update of the parents can change the children (pending, missing).
    if (_family.isNotEmpty) unawaited(loadFamily().catchError((Object _) {}));
    if (u.library case final lib?) {
      // One playlist or several: the same group has another key.
      final before = _library?.only;
      _groupOrder = rekeyGroups(_groupOrder, lib, before: before);
      _closedGroups = {
        ...rekeyGroups(
          {for (final k in _closedGroups) k: true},
          lib,
          before: before,
        ).keys,
      };
      _library = lib;
      _byKey = {};
      for (final c in lib.allChannels) {
        _byKey.putIfAbsent(c.key, () => c);
      }
      if (_groupPath.isNotEmpty && lib.group(_groupPath) == null) {
        _groupPath = const [];
        _everything = false;
      }
      for (final (:path, :keys) in _moved.values) {
        if (path.isEmpty || keys.isEmpty) continue;
        if (lib.group(path)?.channels case final channels?) {
          final list = applyCustomOrder(channels, keys);
          channels
            ..clear()
            ..addAll(list);
        }
      }
      _everythings.clear();
      _askProtection(lib);
      unawaited(_loadGuideLogos());
    }
    notifyListeners();
  }

  /// Logos from the guides and the collection, see [logosOf].
  Future<void> _loadGuideLogos() async {
    try {
      final found = await backend.channelLogos();
      final same =
          found.length == _otherLogos.length &&
          found.entries.every((e) => listEquals(_otherLogos[e.key], e.value));
      if (_disposed || same) return;
      _otherLogos = found;
      _sameChannels();
    } on Object catch (e) {
      // Without them there are the initials.
      debugPrint('Guide logos: $e');
    }
  }

  /// Once per start at most: it opens the WorldLiveTV component.
  void _askProtection(ChannelLibrary lib) {
    final component = worldLive;
    if (component == null || _askedProtection) return;
    _askedProtection = true;
    unawaited(
      ProtectionMemory.current
          .prepare(lib, component)
          .catchError((Object _) {}),
    );
  }

  var _askedProtection = false;

  void _setFavorites(Favorites f) {
    if (_disposed) return;
    for (final MapEntry(key: id, :value) in _moved.entries) {
      if (id is int && f.channels.containsKey(id)) {
        f = _withOrder(f, id, value.keys);
      }
    }
    _favorites = f;
    if (_favoriteList case final id? when !f.lists.any((l) => l.id == id)) {
      _favoriteList = null;
      _reordering = false;
    }
    notifyListeners();
  }

  static String _defaultName(String location) {
    final uri = Uri.tryParse(location);
    final last =
        (uri?.pathSegments.where((s) => s.isNotEmpty).lastOrNull) ??
        location.split(RegExp(r'[\\/]')).last;
    return last.isEmpty ? (uri?.host ?? 'Playlist') : last;
  }

  void _setLoading(bool v) {
    if (_disposed) return;
    _loading = v;
    _sameChannels();
  }

  @override
  void dispose() {
    _disposed = true;
    _healthRun?.stop();
    _sub.cancel();
    _epgSub.cancel();
    _protection.cancel();
    guide.dispose();
    _keychain?.problem.removeListener(notifyListeners);
    super.dispose();
  }
}

/// See [logosOf].
Map<String, List<String>> _otherLogos = const {};

/// Where the logo of a channel may be: the playlist's, the guide's, the
/// collection's. The first one that loads is shown.
List<String> logosOf(ChannelVariant v) => [
  ?v.entry.tvgLogo,
  ...?_otherLogos[v.logoKey],
];

String? logoOf(ChannelVariant v) => logosOf(v).firstOrNull;

/// EPG key of a variant: `tvg-id` and the `tvg-shift` offset (hours, fractions
/// too). `null` without `tvg-id`.
NowNextKey? epgKeyOf(ChannelVariant v) {
  final id = v.epgId;
  if (id == null || id.isEmpty) return null;
  final shift = double.tryParse(v.entry.attribute('tvg-shift') ?? '');
  return (tvgId: id, shift: Duration(minutes: ((shift ?? 0) * 60).round()));
}
