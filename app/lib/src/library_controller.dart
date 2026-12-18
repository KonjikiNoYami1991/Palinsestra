// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:epg_core/epg_core.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';

import 'backend.dart';
import 'keychain_vault.dart';

/// Stato della libreria per l'interfaccia: sorgenti, albero dei canali,
/// gruppo selezionato, ricerca ed errori.
///
/// Archivi e pianificatori girano nell'isolate del [Backend]: qui si tiene
/// una copia dell'ultimo stato ricevuto, così i getter restano sincroni.
class LibraryController extends ChangeNotifier {
  LibraryController(this.backend, {DateTime Function()? clock})
    : _now = clock ?? DateTime.now {
    _sub = backend.libraryUpdates.listen(_apply);
    _epgSub = backend.epgEvents.listen((e) {
      if (e.guideChanged) {
        _guide.clear();
        notifyListeners();
      }
    });
    _keychain?.problem.addListener(notifyListeners);
    if (backend.latest case final u?) _apply(u);
  }

  final Backend backend;
  final DateTime Function() _now;
  late final StreamSubscription<LibraryUpdate> _sub;
  late final StreamSubscription<EpgRefreshEvent> _epgSub;

  KeychainVault? get _keychain => switch (backend.credentials) {
    final KeychainVault v => v,
    _ => null,
  };

  /// Problema del portachiavi da mostrare all'utente (`null`: nessuno).
  String? get credentialProblem => _keychain?.problem.value;

  ChannelLibrary? _library;
  var _applied = 0;
  List<PlaylistSource> _sources = const [];
  Map<String, SourceStatus> _statuses = const {};
  List<String> _groupPath = const [];
  String _query = '';
  Map<String, String> _errors = const {};
  bool _loading = false;
  bool _disposed = false;

  ChannelLibrary? get library => _library;
  List<PlaylistSource> get sources => _sources;
  SourceStatus? statusOf(String sourceId) => _statuses[sourceId];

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
      _apply(await backend.start());
    } finally {
      _setLoading(false);
    }
    unawaited(_pruneCredentials());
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
    final isUrl = isHttpUrl(text);
    var saved = text;
    final id = 's${DateTime.now().microsecondsSinceEpoch}';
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
        refreshInterval: isUrl ? const Duration(hours: 12) : null,
      ),
    );
    notifyListeners();
    await refreshNow(sourceId: id);
    return id;
  }

  Future<void> removeSource(String id) async =>
      _apply(await backend.removeSource(id));

  /// "Aggiorna ora" (una sorgente o tutte).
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
    final id = v.tvgId;
    if (id == null || id.isEmpty) return null;
    final shift = double.tryParse(v.entry.attribute('tvg-shift') ?? '');
    final key = (
      tvgId: id,
      shift: Duration(minutes: ((shift ?? 0) * 60).round()),
    );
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
    if (u.library case final lib?) {
      _library = lib;
      if (_groupPath.isNotEmpty && lib.group(_groupPath) == null) {
        _groupPath = const [];
      }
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
    _sub.cancel();
    _epgSub.cancel();
    _keychain?.problem.removeListener(notifyListeners);
    super.dispose();
  }
}
