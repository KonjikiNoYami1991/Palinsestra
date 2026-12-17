// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:epg_core/epg_core.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';

import 'keychain_vault.dart';
import 'services.dart';

/// Stato della libreria per l'interfaccia: sorgenti, albero dei canali,
/// gruppo selezionato, ricerca ed errori. Si ricostruisce da solo quando il
/// [RefreshScheduler] segnala playlist cambiate.
class LibraryController extends ChangeNotifier {
  LibraryController(this.services) {
    _sub = services.refresh.events.listen(_onRefresh);
    _epgSub = services.epgScheduler.events.listen((e) {
      if (e.guideChanged) notifyListeners();
    });
    _keychain?.problem.addListener(notifyListeners);
  }

  KeychainVault? get _keychain => switch (services.credentials) {
    final KeychainVault v => v,
    _ => null,
  };

  /// Problema del portachiavi da mostrare all'utente (`null`: nessuno).
  String? get credentialProblem => _keychain?.problem.value;

  final AppServices services;
  late final StreamSubscription<RefreshEvent> _sub;
  late final StreamSubscription<EpgRefreshEvent> _epgSub;

  ChannelLibrary? _library;
  RefreshEvent? _last;
  List<String> _groupPath = const [];
  String _query = '';
  Map<String, String> _errors = const {};
  bool _loading = false;

  ChannelLibrary? get library => _library;
  List<PlaylistSource> get sources => services.library.sources();
  SourceStatus? statusOf(String sourceId) =>
      services.library.sourceStatus(sourceId);

  /// Errori dell'ultimo aggiornamento, per sorgente (già senza credenziali).
  Map<String, String> get errors => _errors;
  bool get loading => _loading;
  bool get isEmpty => sources.isEmpty;

  /// Gruppo selezionato (`[]` = tutti i canali).
  List<String> get groupPath => _groupPath;
  String get query => _query;

  /// Avvia gli aggiornamenti periodici (playlist ed EPG).
  Future<void> start() async {
    _setLoading(true);
    try {
      _onRefresh(await services.refresh.start());
    } finally {
      _setLoading(false);
    }
    unawaited(services.epgScheduler.start());
    unawaited(services.pruneCredentials());
  }

  void selectGroup(List<String> path) {
    _groupPath = path;
    notifyListeners();
  }

  void search(String text) {
    _query = text.trim();
    notifyListeners();
  }

  /// Gruppi di primo livello.
  List<GroupNode> get topGroups => _library?.root.groups ?? const [];

  /// Canali da mostrare: del gruppo selezionato (con i sottogruppi) e, se
  /// c'è una ricerca, solo quelli il cui nome la contiene.
  List<ChannelNode> get visibleChannels {
    final lib = _library;
    if (lib == null) return const [];
    final group = _groupPath.isEmpty ? lib.root : lib.group(_groupPath);
    final all = group?.allChannels ?? const <ChannelNode>[];
    if (_query.isEmpty) return all.toList();
    final q = lib.normalizer.channelKey(_query);
    final plain = _query.toLowerCase();
    return [
      for (final c in all)
        if (c.name.toLowerCase().contains(plain) ||
            (q.isNotEmpty && lib.normalizer.channelKey(c.name).contains(q)))
          c,
    ];
  }

  /// Aggiunge una sorgente (file o link). Le credenziali nell'indirizzo
  /// vanno nel portachiavi; nell'archivio resta l'indirizzo con i segnaposto.
  Future<String> addSource({
    required String name,
    required String location,
  }) async {
    final text = location.trim();
    final isUrl = _isUrl(text);
    var saved = text;
    final id = 's${DateTime.now().microsecondsSinceEpoch}';
    if (isUrl) {
      final extracted = extractCredentials(text);
      saved = extracted.template;
      if (extracted.credentials case final c?) {
        await services.credentials.write(id, c);
      }
    }
    services.library.saveSource(
      PlaylistSource(
        id: id,
        name: name.trim().isEmpty ? _defaultName(text) : name.trim(),
        kind: isUrl ? SourceKind.url : SourceKind.file,
        location: saved,
        priority: sources.length,
        refreshInterval: isUrl ? const Duration(hours: 12) : null,
      ),
    );
    notifyListeners();
    await refreshNow(sourceId: id);
    return id;
  }

  Future<void> removeSource(String id) async {
    services.library.removeSource(id);
    services.loader.forget(id);
    // Anche le guide EPG dichiarate da quella playlist.
    for (final f in services.epg.feeds()) {
      if (f.name == 'playlist:$id' || f.name.startsWith('playlist:$id:')) {
        services.epg.removeSource(f.name);
        await services.credentials.delete(AppServices.epgCredentialKey(f.name));
      }
    }
    await services.credentials.delete(id);
    _onRefresh(await services.refresh.refresh());
  }

  /// "Aggiorna ora" (una sorgente o tutte).
  Future<void> refreshNow({String? sourceId}) async {
    _setLoading(true);
    try {
      _onRefresh(await services.refresh.refreshNow(sourceId: sourceId));
    } finally {
      _setLoading(false);
    }
  }

  /// Programma in onda e successivo per una variante (via `tvg-id`).
  NowNext? nowNext(ChannelVariant v, [DateTime? at]) {
    final id = v.tvgId;
    if (id == null || id.isEmpty) return null;
    final shift = double.tryParse(v.entry.attribute('tvg-shift') ?? '');
    return services.epg.nowNext(
      id,
      (at ?? DateTime.now()).toUtc(),
      shift: Duration(minutes: ((shift ?? 0) * 60).round()),
    );
  }

  /// Gli eventi arrivano sia come risultato delle chiamate sia dallo
  /// stream del pianificatore: lo stesso evento si applica una volta sola.
  void _onRefresh(RefreshEvent e) {
    if (identical(e, _last)) return;
    _last = e;
    _errors = e.errors;
    if (e.libraryChanged || _library == null) {
      _library = LibraryBuilder(services.library.loadRules())
          .build(e.playlists);
      if (_groupPath.isNotEmpty && _library!.group(_groupPath) == null) {
        _groupPath = const [];
      }
      unawaited(_syncEpgFeeds(e.playlists));
    }
    notifyListeners();
  }

  /// Le guide dichiarate dalle playlist (`url-tvg` / `x-tvg-url`) diventano
  /// sorgenti EPG. Eventuali credenziali vanno nel portachiavi.
  Future<void> _syncEpgFeeds(List<LoadedPlaylist> playlists) async {
    final epg = services.epg;
    final known = {for (final f in epg.feeds()) f.name: f};
    var added = false;
    for (final p in playlists) {
      final header = p.document.headerAttributes;
      final raw = header['url-tvg'] ?? header['x-tvg-url'];
      if (raw == null || raw.trim().isEmpty) continue;
      // Alcune playlist ne elencano più di una, separate da virgole.
      final urls = raw
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty);
      var i = 0;
      for (final url in urls) {
        if (!_isUrl(url)) continue;
        final name = 'playlist:${p.source.id}${i == 0 ? '' : ':$i'}';
        i++;
        final extracted = extractCredentials(url);
        if (extracted.credentials case final c?) {
          await services.credentials.write(
            AppServices.epgCredentialKey(name),
            c,
          );
        }
        final feed = EpgFeed(
          name: name,
          kind: EpgFeedKind.url,
          location: extracted.template,
        );
        if (known[name] != feed) {
          epg.saveFeed(feed);
          added = true;
        }
      }
    }
    if (added) await services.epgScheduler.refresh();
  }

  static bool _isUrl(String s) =>
      RegExp(r'^https?://', caseSensitive: false).hasMatch(s);

  static String _defaultName(String location) {
    final uri = Uri.tryParse(location);
    final last =
        (uri?.pathSegments.where((s) => s.isNotEmpty).lastOrNull) ??
        location.split(RegExp(r'[\\/]')).last;
    return last.isEmpty ? (uri?.host ?? 'Playlist') : last;
  }

  void _setLoading(bool v) {
    _loading = v;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub.cancel();
    _epgSub.cancel();
    _keychain?.problem.removeListener(notifyListeners);
    super.dispose();
  }
}
