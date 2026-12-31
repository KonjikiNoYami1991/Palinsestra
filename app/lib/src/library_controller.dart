// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart' show M3uDocument;
import 'package:storage_core/storage_core.dart' show NetworkOptions;

import 'health_run.dart';
import 'guide_data.dart';
import 'server_recorder.dart';
import 'keychain_vault.dart';

/// Stato della libreria per l'interfaccia: sorgenti, albero dei canali,
/// gruppo selezionato, ricerca ed errori.
///
/// Archivi e pianificatori girano nell'isolate del [Backend]: qui si tiene
/// una copia dell'ultimo stato ricevuto, così i getter restano sincroni.
/// Una playlist pronta per diventare un file.
typedef ExportedList = ({String text, int count, int secrets});

class LibraryController extends ChangeNotifier implements ListLibrary {
  LibraryController(this.backend, {DateTime Function()? clock, this._probe})
    : _now = clock ?? DateTime.now {
    _sub = backend.libraryUpdates.listen(_apply);
    _epgSub = backend.epgEvents.listen((e) {
      if (e.guideChanged) _guideChanged();
    });
    _keychain?.problem.addListener(notifyListeners);
    if (backend.latest case final u?) _apply(u);
  }

  @override
  final Backend backend;
  final DateTime Function() _now;

  /// Liste di WorldLiveTV da scegliere in «Aggiungi playlist»; `null` dove il
  /// suo componente non c'è (telefoni e TV: lì si passa dal server).
  WltvCatalog? worldLive;

  /// Dove restano le scelte fatte per ogni playlist WorldLiveTV (liste e
  /// gruppi), per poterle riaprire e cambiare. Non contiene indirizzi.
  File? worldLiveFile;

  Map<String, Map<String, Set<String>>> _worldLivePicks() {
    try {
      final data = jsonDecode(worldLiveFile!.readAsStringSync()) as Map;
      return {
        for (final MapEntry(:key, :value) in data.entries)
          '$key': {
            for (final e in (value as Map).entries)
              '${e.key}': {for (final g in e.value as List) '$g'},
          },
      };
    } on Object {
      return {}; // nessun file, o illeggibile: si riparte da capo
    }
  }

  /// Liste e gruppi scelti per la playlist [sourceId]; `null` se non è una
  /// playlist composta qui con WorldLiveTV.
  Map<String, Set<String>>? worldLivePicks(String sourceId) =>
      worldLive == null || worldLiveFile == null
      ? null
      : _worldLivePicks()[sourceId];

  /// Compone la playlist WorldLiveTV con [picks] (`{lista: {gruppi}}`): la
  /// aggiunge, oppure cambia quella di [sourceId]. L'indirizzo lo dà il
  /// componente; il feed resta di WorldLiveTV e la playlist si aggiorna da sé.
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
    if (worldLiveFile case final file?) {
      final all = _worldLivePicks()
        ..removeWhere((k, _) => !_sources.any((s) => s.id == k))
        ..[id] = picks;
      file.writeAsStringSync(
        jsonEncode({
          for (final e in all.entries)
            e.key: {for (final p in e.value.entries) p.key: p.value.toList()},
        }),
      );
    }
    notifyListeners();
    return id;
  }

  /// Controllo di uno stream sostituibile nei test (altrimenti [StreamProbe]).
  final Future<ProbeResult> Function(ChannelVariant v)? _probe;

  /// Programmi per la guida a griglia (cache a blocchi).
  late final guide = GuideData(backend);
  late final StreamSubscription<LibraryUpdate> _sub;
  late final StreamSubscription<EpgRefreshEvent> _epgSub;

  void _guideChanged() {
    if (_disposed) return;
    _guide.clear();
    guide.clear();
    notifyListeners();
  }

  KeychainVault? get _keychain => switch (backend.credentials) {
    final KeychainVault v => v,
    _ => null,
  };

  /// Problema del portachiavi da mostrare all'utente (`null`: nessuno).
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
  @override
  SourceStatus? statusOf(String sourceId) => _statuses[sourceId];

  /// Errori dell'ultimo aggiornamento, per sorgente (già senza credenziali).
  @override
  Map<String, String> get errors => _errors;
  @override
  bool get loading => _loading;
  bool get isEmpty => sources.isEmpty;

  /// Gruppo selezionato (`[]` = tutti i canali). Non conta se è
  /// selezionata una lista di preferiti.
  List<String> get groupPath => _groupPath;
  String get query => _query;

  /// Lista di preferiti selezionata (`null`: si sta guardando un gruppo).
  int? get favoriteListId => _favoriteList;
  List<FavoriteList> get favoriteLists => _favorites.lists;

  /// Canali di una lista che esistono nelle playlist attuali, nel suo
  /// ordine. Quelli spariti restano salvati e tornano se ricompaiono.
  List<ChannelNode> favoritesOf(int listId) => [
    for (final k in _favorites.channels[listId] ?? const <ChannelKey>[])
      ?_byKey[k],
  ];

  /// Tutto ciò che è salvato in una lista, canali spariti compresi.
  List<ChannelKey> favoriteKeys(int listId) =>
      List.unmodifiable(_favorites.channels[listId] ?? const <ChannelKey>[]);

  Future<void> setFavoriteKeys(int listId, List<ChannelKey> keys) async {
    if (listEquals(keys, favoriteKeys(listId))) return;
    _setFavorites(await backend.setFavorites(listId, keys));
  }

  /// Liste che contengono il canale.
  List<int> listsContaining(ChannelKey key) => [
    for (final l in _favorites.lists)
      if (_favorites.channels[l.id]?.contains(key) ?? false) l.id,
  ];

  bool isFavorite(ChannelKey key) => listsContaining(key).isNotEmpty;

  /// Avvia gli aggiornamenti periodici (playlist ed EPG).
  Future<void> start() async {
    _setLoading(true);
    try {
      _apply(await backend.start());
      _setFavorites(await backend.favorites());
      _profiles = await backend.profiles();
      _family = await backend.derivedFamily();
    } finally {
      _setLoading(false);
    }
    unawaited(_pruneCredentials());
  }

  void selectGroup(List<String> path) {
    _groupPath = path;
    _everything = false;
    _favoriteList = null;
    _reordering = false;
    notifyListeners();
  }

  /// Mostra «Tutti» della playlist [g]: ogni canale una volta, per numero.
  void selectEverything(GroupNode g) {
    _groupPath = g.path;
    _everything = true;
    _favoriteList = null;
    _reordering = false;
    notifyListeners();
  }

  /// Si guarda «Tutti» della playlist in [groupPath]. Con una playlist sola è
  /// «Tutti i canali».
  bool get showsEverything =>
      _favoriteList == null &&
      (_groupPath.isEmpty ? _onlyPlaylist != null : _everything);

  bool isEverythingOf(GroupNode g) =>
      _favoriteList == null && _everything && listEquals(_groupPath, g.path);

  /// La playlist, se in libreria ce n'è una sola: le altre hanno la loro
  /// cartella (`GroupNode.unit`).
  String? get _onlyPlaylist {
    final root = _library?.root;
    if (root == null || root.groups.any((g) => g.unit != null)) return null;
    return root.allChannels.firstOrNull?.primary.source.id;
  }

  /// Playlist in ordine LCN? Lo sa `RemoteLists`, tramite la cronologia.
  bool _usesLcn(String? sourceId) =>
      sourceId != null && history.view.lists.containsKey(sourceId);

  /// Con che ordine si vede «Tutti» adesso (`null`: si guarda altro).
  AllOrder? get everythingOrder {
    if (!showsEverything) return null;
    final lib = _library!;
    final group = _groupPath.isEmpty ? lib.root : lib.group(_groupPath);
    return group == null ? null : _everythingOf(group).order;
  }

  /// Canali di «Tutti» della playlist [g], nascosti esclusi.
  Iterable<ChannelNode> everythingOf(GroupNode g) =>
      _shown(_everythingOf(g).channels);

  /// Con un listone rifarli a ogni disegno sarebbe lento: valgono finché
  /// restano la libreria, i numeri e l'ordine scelto.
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
        // Chi ha un LCN, o un numero dato a mano, sta tra i numeri salvati.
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

  /// Mostra una lista di preferiti.
  void selectFavorites(int listId) {
    if (!_favorites.lists.any((l) => l.id == listId)) return;
    _favoriteList = listId;
    _reordering = false;
    notifyListeners();
  }

  // Filtri della vista (ricerca compresa): sorgente, solo con guida, solo
  // preferiti. Non si salvano: sono uno sguardo del momento.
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

  /// Cambia i filtri indicati; `clearSource` toglie quello per sorgente.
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

  /// Voci che all'ultimo controllo di salute non andavano.
  Future<void> _readBroken() async {
    final out = <VariantKey>{};
    try {
      for (final s in sources) {
        for (final e in (await backend.health(s.id)).entries) {
          if (e.value.result.status.isProblem) out.add(e.key);
        }
      }
    } on Object {
      return; // Archivio chiuso: resta com'era.
    }
    _broken = out;
    if (!_disposed) notifyListeners();
  }

  Iterable<ChannelNode> _filtered(Iterable<ChannelNode> all) {
    if (!hasFilters) return all;
    final source = _filterSource;
    return all.where(
      (c) =>
          (source == null || c.variants.any((v) => v.source.id == source)) &&
          (!_filterGuide || c.variants.any((v) => epgKeyOf(v) != null)) &&
          (!_filterFavorites || listsContaining(c.key).isNotEmpty) &&
          // Un canale mai controllato resta: non si sa.
          (!_filterWorking ||
              !c.variants.every((v) => _broken.contains(v.key))),
    );
  }

  void search(String text) {
    _query = text.trim();
    if (_query.isNotEmpty) _reordering = false;
    notifyListeners();
  }

  /// Gruppi di primo livello (senza quelli nascosti, vedi
  /// [setVisibilityFilter]).
  List<GroupNode> get topGroups => subgroups(_library?.root);

  /// Ordine personalizzato dei gruppi: per ogni gruppo padre (`pathKey`,
  /// vuoto = primo livello) le chiavi dei figli nell'ordine scelto. I gruppi
  /// nuovi vanno in fondo, nell'ordine della playlist. Salvato nelle
  /// preferenze (`settings.json`), non nell'archivio.
  @override
  Map<String, List<String>> get groupOrder => Map.unmodifiable(_groupOrder);
  Map<String, List<String>> _groupOrder = const {};

  @override
  void setGroupOrder(Map<String, List<String>> order) {
    _groupOrder = {
      for (final e in order.entries)
        if (e.value.isNotEmpty) e.key: List.unmodifiable(e.value),
    };
    notifyListeners();
  }

  /// Playlist e gruppi chiusi nell'elenco (`pathKey`): i loro sottogruppi non
  /// si vedono. Salvati nelle preferenze, come l'ordine.
  Set<String> get closedGroups => Set.unmodifiable(_closedGroups);
  Set<String> _closedGroups = const {};

  void setClosedGroups(Set<String> keys) {
    if (setEquals(keys, _closedGroups)) return;
    _closedGroups = {...keys};
    notifyListeners();
  }

  /// Chiuso: ha dei sottogruppi, e non si vedono.
  bool isClosed(GroupNode g) => _closedGroups.contains(g.pathKey);

  void toggleGroup(GroupNode g) => setClosedGroups(
    isClosed(g)
        ? ({..._closedGroups}..remove(g.pathKey))
        : {..._closedGroups, g.pathKey},
  );

  /// Gruppi visibili che si possono chiudere, a ogni livello.
  Iterable<GroupNode> get foldableGroups sync* {
    Iterable<GroupNode> inside(GroupNode? g) sync* {
      for (final s in subgroups(g)) {
        if (subgroups(s).isNotEmpty) yield s;
        yield* inside(s);
      }
    }

    yield* inside(_library?.root);
  }

  /// Chiude o apre tutte le playlist e tutti i gruppi.
  void setAllClosed(bool closed) => setClosedGroups({
    if (closed)
      for (final g in foldableGroups) g.pathKey,
  });

  /// Il gruppo da evidenziare è [g]: quello scelto, o quello chiuso che lo
  /// contiene.
  bool isShownAsSelected(GroupNode g) {
    if (_favoriteList != null || _groupPath.length < g.path.length) {
      return false;
    }
    if (_everything && !isClosed(g)) return false; // la sua voce «Tutti»
    return listEquals(_groupPath.sublist(0, g.path.length), g.path) &&
        (_groupPath.length == g.path.length || isClosed(g));
  }

  /// `true` se i figli di [parent] hanno un ordine scelto a mano.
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

  /// Sposta [g] di un posto (su con [delta] −1, giù con +1) tra i gruppi
  /// visibili dello stesso padre. `false` se è già al bordo.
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

  /// Torna all'ordine della playlist per i figli di [parent].
  void resetGroupOrder(GroupNode? parent) {
    final key = parent?.pathKey ?? '';
    if (!_groupOrder.containsKey(key)) return;
    setGroupOrder({..._groupOrder}..remove(key));
  }

  /// Sottogruppi visibili di [g], nell'ordine scelto.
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

  /// Nasconde canali e gruppi ovunque (lista, ricerca, guida, numeri,
  /// zapping): serve al controllo parentale. `null` toglie il filtro.
  void setVisibilityFilter({
    bool Function(ChannelNode, ChannelLibrary)? channel,
    bool Function(GroupNode)? group,
  }) {
    _hideChannel = channel;
    _hideGroup = group;
    notifyListeners();
  }

  /// Nascosto dal filtro di [setVisibilityFilter].
  bool isHidden(ChannelNode c) {
    final hide = _hideChannel, lib = _library;
    return hide != null && lib != null && hide(c, lib);
  }

  Iterable<ChannelNode> _shown(Iterable<ChannelNode> all) {
    final hide = _hideChannel, lib = _library;
    return hide == null || lib == null ? all : all.where((c) => !hide(c, lib));
  }

  /// Canali da mostrare: del gruppo selezionato (con i sottogruppi) e, se
  /// c'è una ricerca, solo quelli che le corrispondono (vedi
  /// `ChannelSearch`).
  List<ChannelNode> get visibleChannels {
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
    // Ricerca tollerante (accenti, refusi, gruppo, numero): con l'ordine
    // della playlist vengono prima i più somiglianti, altrimenti vale
    // l'ordinamento scelto.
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

  /// Numeri dati dall'utente ai canali (chiave del canale → numero). Vincono
  /// su quelli della playlist, che non viene mai toccata. Salvati nelle
  /// preferenze (`settings.json`), come l'ordine dei gruppi.
  @override
  Map<String, int> get numbers => Map.unmodifiable(_numbers);
  Map<String, int> _numbers = const {};

  @override
  void setNumbers(Map<String, int> numbers) {
    _numbers = Map.of(numbers);
    notifyListeners();
  }

  /// Numero di un canale: quello dato dall'utente, altrimenti il `tvg-chno`.
  @override
  num? numberOf(ChannelNode c) => ChannelNumbers(_numbers).of(c);

  /// Dà [n] a [c] (`null` = torna al numero della playlist). Un numero sta su
  /// un canale solo: chi l'aveva ricevuto dall'utente lo perde.
  void setNumber(ChannelNode c, int? n) => setNumbers({
    for (final MapEntry(:key, :value) in _numbers.entries)
      if (key != c.key.value && value != n) key: value,
    c.key.value: ?n,
  });

  /// Numera [channels] di seguito a partire da [from].
  void numberInOrder(Iterable<ChannelNode> channels, int from) {
    // Lo stesso canale può comparire in più gruppi: conta una volta sola.
    final keys = {for (final c in channels) c.key.value};
    final given = {for (final (i, k) in keys.indexed) k: from + i};
    final taken = given.values.toSet();
    setNumbers({
      for (final MapEntry(:key, :value) in _numbers.entries)
        if (!taken.contains(value)) key: value,
      ...given,
    });
  }

  /// Canale con il numero [n] digitato da tastiera o telecomando, con la
  /// regola di [ChannelNumbers]. `null` se non c'è.
  ChannelNode? channelByNumber(int n) {
    final lib = _library;
    if (lib == null) return null;
    return ChannelNumbers(_numbers)
        .find(n, visible: visibleChannels, all: _shown(lib.root.allChannels));
  }

  /// Ordinamento della vista: di base quello della playlist. Gli altri
  /// (alfabetico, per numero) cambiano solo la vista, mai la playlist né
  /// l'ordine personalizzato.
  ChannelSort get channelSort => _sort;

  void setChannelSort(ChannelSort sort) {
    _sort = sort;
    if (sort != ChannelSort.playlist) _reordering = false;
    notifyListeners();
  }

  /// Aggiunge una sorgente (file o link). Le credenziali nell'indirizzo
  /// vanno nel portachiavi; nell'archivio resta l'indirizzo con i segnaposto.
  ///
  /// Con [choose] la playlist resta "in attesa" (non entra nulla) finché
  /// l'utente non sceglie gruppi e canali con [applyImportChoice].
  @override
  Future<String> addSource({
    required String name,
    required String location,
    bool choose = false,
    Duration refreshInterval = const Duration(hours: 12),
    String? id,
  }) async {
    // Link di condivisione (Drive, Dropbox, OneDrive): scaricamento diretto.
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

  /// Collega un server Palinsestra: la sua playlist unificata diventa una
  /// sorgente (la guida arriva con lei). Lancia [ServerLinkException] senza
  /// aggiungere nulla se il server non risponde o il token è sbagliato.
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

  /// Come [addServer], per un collegamento già fatto (anche con il codice,
  /// [ServerPairing]).
  Future<String> addServerLink({
    required String name,
    required ServerLink link,
  }) async {
    final id = await addSource(
      name: name.trim().isEmpty ? 'Palinsestra Server' : name,
      location: link.playlistUrl,
      // È in casa e costa poco: le modifiche fatte sul server arrivano presto.
      refreshInterval: const Duration(hours: 1),
    );
    if (link.control case final control?) {
      final base = XtreamLogin.fromServer(link.playlistUrl)!.base;
      await ServerRecorder(backend).remember(id, base, control);
    }
    return id;
  }

  /// Aggiunge un accesso Xtream Codes: canali in diretta e guida arrivano
  /// dal server. Lancia [XtreamException] senza aggiungere nulla se il
  /// server non risponde o non accetta l'accesso.
  Future<String> addXtream({
    required String name,
    required XtreamLogin login,
    bool choose = false,
  }) async {
    await login.check();
    return addSource(
      name: name.trim().isEmpty ? login.base.host : name,
      location: login.apiUrl,
      choose: choose,
    );
  }

  // ------------------------------------------------------ guide TV (XMLTV)

  /// Guide configurate, in ordine di priorità: quelle delle playlist e quelle
  /// aggiunte a mano.
  @override
  Future<List<EpgSource>> guides() async => [
    for (final g in await backend.guides())
      if (g.feed != null) g,
  ];

  /// Aggiunge una guida XMLTV (link o file, anche `.gz`). Restituisce il
  /// motivo se non si può (`null` = aggiunta, il download è partito).
  @override
  Future<String?> addGuide({
    required String name,
    required String location,
  }) async {
    final text = directDownloadUrl(location.trim());
    if (text.isEmpty) return 'Scrivi un link o il percorso di un file';
    final isUrl = isRemoteUrl(text);
    if (!isUrl) {
      if (text.contains('://')) {
        return 'Il link deve iniziare con http, https, ftp o webdav';
      }
      if (!File(text).isAbsolute || !File(text).existsSync()) {
        return 'File non trovato: serve il percorso completo';
      }
    } else if ((Uri.tryParse(text)?.host ?? '').isEmpty) {
      return 'Link non valido';
    }
    final title = name.trim().isEmpty ? _defaultName(text) : name.trim();
    if (AppServices.isPlaylistGuide(title)) return 'Nome non ammesso';
    final extracted = isUrl ? extractCredentials(text) : null;
    final saved = extracted?.template ?? text;
    final all = await backend.guides();
    if (all.any((g) => g.name == title)) {
      return 'C\'è già una guida con questo nome: scegline un altro';
    }
    if (all.any((g) => g.feed?.location == saved)) {
      return 'Questa guida c\'è già';
    }
    if (extracted?.credentials case final c?) {
      await backend.credentials.write(AppServices.epgCredentialKey(title), c);
    }
    await backend.saveGuide(
      EpgFeed(
        name: title,
        kind: isUrl ? EpgFeedKind.url : EpgFeedKind.file,
        location: saved,
      ),
    );
    return null;
  }

  /// Elimina una guida aggiunta a mano, con i suoi programmi.
  @override
  Future<void> removeGuide(String name) async {
    await backend.removeGuide(name);
    _guideChanged();
  }

  // ------------------------------------- importazione parziale e doppioni

  /// Anteprima di una playlist già caricata (`null` se non disponibile).
  @override
  Future<ImportPreview?> importPreview(String sourceId) =>
      backend.importPreview(sourceId);

  /// Scelta d'importazione attuale di una playlist.
  @override
  Future<SourceFilter> sourceFilter(String sourceId) =>
      backend.sourceFilter(sourceId);

  /// Salva cosa importare di una playlist (si riapplica a ogni
  /// aggiornamento).
  @override
  Future<void> applyImportChoice(String sourceId, SourceFilter filter) async =>
      _apply(await backend.setSourceFilter(sourceId, filter));

  Future<List<DuplicateView>> duplicates() => backend.duplicates();

  // ------------------------------------------------ gestore delle playlist

  // ------------------------------------------------- playlist derivate

  Map<String, DerivedSummary> _family = const {};

  /// Playlist derivate ("figlie"): figlia → riepilogo.
  Map<String, DerivedSummary> get family => _family;

  /// Madri di ogni figlia.
  Map<String, Set<String>> get parentsOf => {
    for (final MapEntry(:key, :value) in _family.entries) key: value.parentIds,
  };

  Future<void> loadFamily() async {
    final f = await backend.derivedFamily();
    if (_disposed) return;
    _family = f;
    notifyListeners();
  }

  /// Crea una figlia di [parents]; restituisce il suo id.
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

  /// Approva o scarta le voci in attesa con indice in [indexes].
  Future<void> resolvePending(
    String id,
    Set<int> indexes, {
    required bool approve,
  }) async {
    _apply(await backend.resolvePending(id, indexes, approve: approve));
    await loadFamily();
  }

  /// Risolve i conflitti di una voce col valore della madre.
  Future<void> takeParentValues(String id, int index) async {
    _apply(await backend.takeParentValues(id, index));
    await loadFamily();
  }

  // ------------------------------------------------------------ editor

  /// Righe dell'editor di una figlia (`null` se non è una figlia).
  Future<EditorContent?> editorView(String id) => backend.editorView(id);

  /// Modifica una figlia (si può annullare). Lancia [ArgumentError] se la
  /// modifica non è valida (per esempio un nome vuoto). Restituisce `false`
  /// se non è cambiato niente (e allora non c'è nulla da annullare).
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

  /// La playlist [id] da mettere in un file: come si vede qui ([seen]) o come
  /// l'ha data il fornitore. `null` se non è caricata; `secrets` è il numero
  /// di canali con un accesso nell'indirizzo, tolto senza [credentials].
  Future<ExportedList?> exportList(
    String id, {
    bool seen = true,
    bool credentials = false,
  }) async {
    final M3uDocument doc;
    if (seen) {
      final all = library;
      if (all == null) return null;
      doc = documentAsSeen(all, id, groupOrder: groupOrder, numbers: numbers);
    } else {
      final text = await exportDerived(id, withCredentials: true);
      if (text == null) return null;
      doc = M3uDocument.parseString(text);
    }
    final clean = withoutCredentials(doc);
    return (
      text: (credentials ? doc : clean.document).toText(),
      count: doc.entries.length,
      secrets: clean.secrets,
    );
  }

  /// Cronologia delle versioni. Per seguire da sola i cambi d'ordine la
  /// sostituisce `RemoteLists`, che sa anche delle playlist in ordine LCN.
  late ListHistory history = ListHistory(
    RemoteView(this, Lcn()),
    save: () async {},
  );

  /// Versioni di una playlist, o dell'ordine di tutto senza [id].
  Future<List<HistoryVersion>> versions(HistoryScope scope, String? id) =>
      history.versions(scope, id);

  Future<VersionDiff?> compareVersions(
    HistoryScope scope,
    String? id,
    int from, [
    int? to,
  ]) => history.compare(scope, id, from, to);

  /// Rimette una versione. È una modifica come le altre: quella di adesso
  /// resta in cronologia. Restituisce un avviso, se qualcosa è rimasto com'era;
  /// lancia [RemoteRefused] se la versione non c'è più.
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

  /// Aggiornamenti con cambiamenti (canali aggiunti, tolti, cambiati).
  Future<List<ChangeRecord>> changeHistory(String sourceId) =>
      backend.changeHistory(sourceId);

  // ------------------------------------------------ salute degli stream

  /// Controllo di salute in corso o appena finito (uno alla volta).
  HealthRun? get healthRun => _healthRun;
  HealthRun? _healthRun;

  /// Ultimi esiti salvati dei controlli di una playlist.
  Future<Map<VariantKey, HealthRecord>> health(String sourceId) =>
      backend.health(sourceId);

  /// Voci visibili di una playlist, nell'ordine della playlist.
  List<ChannelVariant> variantsOf(String sourceId) => [
    for (final c in _library?.allChannels ?? const <ChannelNode>[])
      for (final v in c.variants)
        if (v.source.id == sourceId) v,
  ]..sort((a, b) => a.order.compareTo(b.order));

  /// Avvia **a mano** il controllo di [variants] di una playlist: poche
  /// connessioni insieme e una pausa tra le richieste, per non disturbare
  /// il provider. Restituisce `null` se un altro controllo è in corso.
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
    notifyListeners();
    unawaited(
      // Un errore nel salvataggio (archivio chiuso) non deve far danni.
      run.start().catchError((Object _) {}).whenComplete(() {
        probe?.close();
        if (_filterWorking) unawaited(_readBroken());
        if (!_disposed) notifyListeners();
      }),
    );
    return run;
  }

  void stopHealthCheck() => _healthRun?.stop();

  /// Copertura della guida EPG di una playlist.
  Future<EpgCoverage> epgCoverage(String sourceId) =>
      backend.epgCoverage(sourceId, _now());

  Future<List<GuideChannel>> guideChannels() => backend.guideChannels();

  /// Abbina (id del canale della guida) o scollega (`null`) voci alla guida.
  /// Vale solo per la guida: il failover non cambia.
  Future<void> setEpgLinks(Map<VariantKey, String?> links) async {
    if (links.isEmpty) return;
    _apply(await backend.setEpgLinks(links));
  }

  /// Regole automatiche di una playlist (si riapplicano a ogni
  /// aggiornamento, sopra l'originale).
  Future<List<SourceRule>> sourceRules(String sourceId) =>
      backend.sourceRules(sourceId);

  @override
  Future<void> setSourceRules(String sourceId, List<SourceRule> rules) async =>
      _apply(await backend.setSourceRules(sourceId, rules));

  /// Nomi dei gruppi originali di una playlist.
  // ------------------------------------------------- profili di sorgenti

  List<SourceProfile> _profiles = const [];

  /// Profili di sorgenti (si caricano con [loadProfiles]).
  List<SourceProfile> get profiles => _profiles;

  /// Playlist accese ora.
  Set<String> get enabledSources => {
    for (final s in sources)
      if (s.enabled) s.id,
  };

  /// Il profilo che corrisponde alle playlist accese ora, se c'è.
  SourceProfile? get activeSourceProfile =>
      activeProfile(_profiles, enabledSources, {for (final s in sources) s.id});

  Future<void> loadProfiles() async {
    final p = await backend.profiles();
    if (_disposed) return;
    _profiles = p;
    notifyListeners();
  }

  /// Salva le playlist accese ora come profilo (nuovo, o [id] da aggiornare).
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

  /// Applica un profilo; restituisce le playlist accese prima (per
  /// annullare con [setEnabledSources]), `null` se non c'è nulla da fare.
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

  /// Statistiche della playlist (`null` se non è ancora caricata).
  Future<PlaylistStats?> sourceStats(String sourceId) =>
      backend.sourceStats(sourceId);

  Future<List<String>> sourceGroups(String sourceId) =>
      backend.sourceGroups(sourceId);

  /// Testo JSON con le scelte di una playlist (da copiare o salvare).
  Future<String> exportChoices(String sourceId) async =>
      (await backend.choices(sourceId)).encode();

  /// Applica scelte esportate; lancia [FormatException] se il testo non è
  /// valido. Lo stato precedente resta in cronologia.
  Future<void> importChoices(String sourceId, String text) async {
    final choices = SourceChoices.decode(sourceId, text);
    _apply(
      await backend.setChoices(sourceId, choices, label: 'Importazione regole'),
    );
  }

  /// Sposta una sorgente di [delta] posizioni (priorità: prima = più alta).
  Future<void> moveSource(String id, int delta) async {
    final j = sources.indexWhere((s) => s.id == id) + delta;
    if (j >= 0 && j < sources.length) await placeSource(id, j);
  }

  /// Porta una sorgente al posto [j] dell'elenco (-1 = in fondo).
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

  /// Salva le modifiche a una sorgente (nome, link, User-Agent, intervallo,
  /// abilitazione). Le credenziali nel link vanno nel portachiavi.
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

  /// Playlist già presenti molto simili a quella appena caricata.
  Future<List<PlaylistComparison>> sisters(String sourceId) =>
      backend.sisters(sourceId);

  /// "È una nuova versione di [oldId]": [oldId] prende il link (e le
  /// credenziali) di [newId], che viene tolta. Le scelte fatte su [oldId]
  /// (gruppi, nascosti, ordine) restano.
  Future<void> replaceSource(String oldId, String newId) async {
    final old = sources.where((s) => s.id == oldId).firstOrNull;
    final fresh = sources.where((s) => s.id == newId).firstOrNull;
    if (old == null || fresh == null) return;
    final c = await backend.credentials.read(newId);
    if (c != null) {
      await backend.credentials.write(oldId, c);
    } else {
      await backend.credentials.delete(oldId);
    }
    await removeSource(newId);
    await editSource(
      old.copyWith(
        kind: fresh.kind,
        location: fresh.location,
        userAgent: fresh.userAgent,
      ),
    );
  }

  /// Nasconde (o rimostra) voci: restano nella playlist, non nell'elenco.
  Future<void> setHidden(Set<VariantKey> keys, bool hidden) async {
    if (keys.isEmpty) return;
    _apply(await backend.setHidden(keys, hidden));
  }

  /// "Tieni separati": il doppione non viene più proposto.
  Future<void> setDuplicateDismissed(String id, bool dismissed) =>
      backend.setDuplicateDismissed(id, dismissed);

  Future<List<({VariantKey key, String source})>> hiddenVariants() =>
      backend.hiddenVariants();

  // ---------------------------------------------------------- preferiti

  /// Nuova lista di preferiti; restituisce il suo id.
  Future<int> createFavoriteList(String name) async {
    final r = await backend.createFavoriteList(
      name.trim().isEmpty ? 'Preferiti' : name.trim(),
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

  /// Accesso rapido: mette o toglie il canale dalla lista selezionata o,
  /// altrimenti, dalla prima (creata se non ce n'è nessuna).
  Future<void> toggleFavorite(ChannelNode channel) async {
    final listId =
        _favoriteList ??
        _favorites.lists.firstOrNull?.id ??
        await createFavoriteList('Preferiti');
    if (_favorites.channels[listId]?.contains(channel.key) ?? false) {
      await removeFavorite(listId, channel);
    } else {
      await addFavorite(listId, channel);
    }
  }

  // ------------------------------------------------ ordine personalizzato

  /// Il gruppo selezionato, se i suoi canali si possono riordinare: solo
  /// gruppi senza sottogruppi (la vista mostra proprio i loro canali).
  GroupNode? get _orderableGroup {
    if (_favoriteList != null || _groupPath.isEmpty) return null;
    final g = _library?.group(_groupPath);
    return g != null && g.groups.isEmpty ? g : null;
  }

  /// Si può riordinare la vista attuale (lista di preferiti o gruppo
  /// "foglia", senza ricerca)?
  bool get canReorder =>
      _query.isEmpty &&
      !hasFilters &&
      _sort == ChannelSort.playlist &&
      (_favoriteList != null || _orderableGroup != null);

  /// Modalità "modifica ordine": l'ordine cambia solo su richiesta.
  bool get reordering => _reordering && canReorder;

  /// Ordine personalizzato modificabile solo per i gruppi (i preferiti
  /// hanno sempre il loro).
  bool get canResetOrder => _orderableGroup != null;

  void setReordering(bool on) {
    _reordering = on && canReorder;
    notifyListeners();
  }

  /// Sposta un canale della vista attuale da [oldIndex] a [newIndex]
  /// (posizione finale, come `ReorderableListView.onReorderItem`).
  Future<void> reorder(int oldIndex, int newIndex) async {
    if (!canReorder) return;
    final list = visibleChannels;
    if (oldIndex < 0 || oldIndex >= list.length || oldIndex == newIndex) {
      return;
    }
    final moved = list.removeAt(oldIndex);
    list.insert(newIndex.clamp(0, list.length), moved);
    final keys = [for (final c in list) c.key];
    if (_favoriteList case final id?) {
      // Subito nella vista; i canali spariti restano in fondo alla lista.
      final saved = _favorites.channels[id] ?? const <ChannelKey>[];
      _favorites = (
        lists: _favorites.lists,
        channels: {
          ..._favorites.channels,
          id: [...keys, ...saved.where((k) => !keys.contains(k))],
        },
      );
      notifyListeners();
      _setFavorites(await backend.setFavoriteOrder(id, keys));
    } else if (_orderableGroup case final g?) {
      g.channels
        ..clear()
        ..addAll(list);
      notifyListeners();
      _apply(await backend.setCustomOrder(g.pathKey, keys));
    }
  }

  /// Ordine dei canali di più gruppi (`GroupNode.pathKey` → chiavi, vuoto =
  /// quello della playlist): per chi lo cambia da fuori della vista.
  @override
  Future<void> setChannelOrders(Map<String, List<ChannelKey>> orders) async {
    if (orders.isNotEmpty) _apply(await backend.setCustomOrders(orders));
  }

  /// Torna all'ordine della playlist per il gruppo selezionato.
  Future<void> resetOrder() async {
    final g = _orderableGroup;
    if (g == null) return;
    _apply(await backend.setCustomOrder(g.pathKey, const []));
  }

  /// Elimina una playlist. Dalle sue figlie escono le voci indicate in
  /// [removeFromChildren] (figlia → indici); le altre restano come copie
  /// autonome.
  @override
  Future<void> removeSource(
    String id, {
    Map<String, Set<int>> removeFromChildren = const {},
  }) async {
    _apply(
      await backend.removeSource(id, removeFromChildren: removeFromChildren),
    );
    await backend.credentials.delete(AppServices.serverCredentialKey(id));
    await loadFamily();
  }

  /// "Aggiorna ora" (una sorgente o tutte).
  /// Nome utente salvato per una sorgente. La password non torna mai
  /// all'interfaccia: si può solo sostituire.
  Future<String?> usernameOf(String sourceId) async =>
      (await backend.credentials.read(sourceId))?.username;

  /// Aggiorna le credenziali di una sorgente nel portachiavi e la riscarica.
  /// `null` (o vuoto) per [password] e [token] = lasciale come sono;
  /// [username] vuoto lo toglie.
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
    await refreshNow(sourceId: sourceId);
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

  // Guida "in onda / successivo": letta dall'isolate in blocchi, tenuta
  // finché il programma in onda non finisce.
  final _guide = <NowNextKey, ({NowNext value, DateTime until})>{};
  final _wanted = <NowNextKey>{};
  bool _fetching = false;

  /// Programma in onda e successivo per una variante (via `tvg-id`).
  ///
  /// Restituisce subito l'ultimo valore noto (anche `null` la prima volta)
  /// e, se serve, lo chiede all'isolate: all'arrivo l'interfaccia si
  /// ridisegna.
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
      notifyListeners();
    } on Object catch (e) {
      debugPrint('Guida non disponibile: $e');
    } finally {
      _fetching = false;
    }
    if (_wanted.isNotEmpty) unawaited(_fetchGuide());
  }

  /// Il dato vale finché finisce il programma in onda o inizia il
  /// successivo; senza programmi si riprova dopo qualche minuto.
  static DateTime _validUntil(NowNext v, DateTime at) {
    final limit = at.add(const Duration(minutes: 5));
    final end = v.now?.stop ?? v.next?.start;
    if (end == null || end.isAfter(limit)) return limit;
    return end.isAfter(at) ? end : at.add(const Duration(seconds: 30));
  }

  /// Applica un aggiornamento arrivato dall'isolate (una volta sola: lo
  /// stesso giro arriva sia come risultato sia come evento).
  void _apply(LibraryUpdate u) {
    if (_disposed || u.seq <= _applied) return;
    _applied = u.seq;
    _errors = u.errors;
    _sources = u.sources;
    _statuses = u.statuses;
    // Un aggiornamento delle madri può cambiare le figlie (attese, sparite).
    if (_family.isNotEmpty) unawaited(loadFamily().catchError((Object _) {}));
    if (u.library case final lib?) {
      _library = lib;
      _byKey = {};
      for (final c in lib.allChannels) {
        _byKey.putIfAbsent(c.key, () => c);
      }
      if (_groupPath.isNotEmpty && lib.group(_groupPath) == null) {
        _groupPath = const [];
        _everything = false;
      }
      _everythings.clear();
    }
    notifyListeners();
  }

  void _setFavorites(Favorites f) {
    if (_disposed) return;
    _favorites = f;
    if (_favoriteList case final id? when !f.lists.any((l) => l.id == id)) {
      _favoriteList = null;
      _reordering = false;
    }
    notifyListeners();
  }

  /// Toglie dal portachiavi le credenziali di sorgenti che non esistono più.
  Future<void> _pruneCredentials() async {
    final vault = _keychain;
    if (vault == null) return;
    try {
      await vault.prune(await backend.credentialKeys());
    } on Object catch (e) {
      debugPrint('Pulizia del portachiavi non riuscita: $e');
    }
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
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _healthRun?.stop();
    _sub.cancel();
    _epgSub.cancel();
    guide.dispose();
    _keychain?.problem.removeListener(notifyListeners);
    super.dispose();
  }
}

/// Chiave EPG di una variante: `tvg-id` e spostamento `tvg-shift` (ore,
/// anche frazionarie). `null` senza `tvg-id`.
NowNextKey? epgKeyOf(ChannelVariant v) {
  final id = v.epgId;
  if (id == null || id.isEmpty) return null;
  final shift = double.tryParse(v.entry.attribute('tvg-shift') ?? '');
  return (tvgId: id, shift: Duration(minutes: ((shift ?? 0) * 60).round()));
}
