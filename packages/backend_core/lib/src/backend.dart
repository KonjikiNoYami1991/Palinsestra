// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:isolate';
import 'dart:io';

import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart' show M3uDocument;
import 'package:storage_core/storage_core.dart';

import 'epg_coverage.dart';
import 'programme_query.dart';
import 'services.dart';

/// Crea i servizi **dentro** l'isolate di lavoro. Riceve il portachiavi
/// remoto (le credenziali restano nell'isolate principale).
///
/// Deve essere una funzione di primo livello o statica, oppure una closure
/// che cattura solo valori trasferibili tra isolate.
typedef ServicesFactory = AppServices Function(CredentialVault credentials);

/// Stato della libreria dopo un giro di aggiornamento, calcolato
/// nell'isolate di lavoro (albero compreso) e copiato nell'interfaccia.
/// Contenuto dell'editor di una figlia.
typedef EditorContent = ({
  List<EditorRow> rows,

  /// Problemi trovati dal validatore.
  List<EditorIssue> issues,

  /// Vero se c'è una guida: solo allora si controllano i `tvg-id`.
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
  });

  /// Numero progressivo: lo stesso giro può arrivare due volte (risultato
  /// della chiamata ed evento del pianificatore), si applica una volta sola.
  final int seq;

  /// Albero ricostruito; `null` se le playlist non sono cambiate.
  final ChannelLibrary? library;

  /// Errori di questo giro, per sorgente (già senza credenziali).
  final Map<String, String> errors;
  final List<PlaylistSource> sources;
  final Map<String, SourceStatus> statuses;
}

/// Liste dei preferiti (nel loro ordine) e canali di ciascuna.
typedef Favorites = ({
  List<FavoriteList> lists,
  Map<int, List<ChannelKey>> channels,
});

/// Un doppione in forma leggera per l'interfaccia (senza l'albero).
final class DuplicateView {
  const DuplicateView(this.id, this.reason, this.members);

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
    ]);
  }

  final String id;
  final DuplicateReason reason;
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

  /// Da nascondere con "Nascondi i doppioni".
  final bool extra;
}

/// Chiave di una richiesta "in onda / successivo".
typedef NowNextKey = ({String tvgId, Duration shift});

/// Accesso agli archivi e ai pianificatori, che girano in un isolate
/// separato: SQLite ha un'API sincrona e le importazioni EPG o le playlist
/// grandi bloccherebbero l'interfaccia.
///
/// Tutte le chiamate sono asincrone. Il portachiavi resta qui (i plugin di
/// sistema vivono nell'isolate principale): l'isolate di lavoro lo usa con
/// messaggi.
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

  /// Avvia l'isolate di lavoro e vi crea i servizi con [open]. Gli errori
  /// non legati a una chiamata finiscono in [log].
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
        toWorker.completeError(StateError('Avvio degli archivi fallito: $m'));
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

  /// Portachiavi vero (isolate principale).
  final CredentialVault credentials;

  final _ready = Completer<void>();
  final _calls = <int, Completer<Object?>>{};
  final _libraryUpdates = StreamController<LibraryUpdate>.broadcast();
  final _epgEvents = StreamController<EpgRefreshEvent>.broadcast();
  var _nextCall = 0;
  LibraryUpdate? _latest;
  bool _closed = false;
  bool _shut = false;

  /// Aggiornamenti della libreria (anche quelli dei giri periodici).
  Stream<LibraryUpdate> get libraryUpdates => _libraryUpdates.stream;

  /// Giri dei pianificatori EPG.
  Stream<EpgRefreshEvent> get epgEvents => _epgEvents.stream;

  /// Ultimo aggiornamento ricevuto (`null` prima del primo giro).
  LibraryUpdate? get latest => _latest;

  /// Esegue [fn] nell'isolate di lavoro e ne restituisce il risultato.
  ///
  /// [fn] e il risultato devono essere trasferibili tra isolate: niente
  /// porte, archivi o oggetti di Flutter catturati per sbaglio. Attenzione:
  /// una closure si porta dietro anche le variabili usate da **altre**
  /// closure dello stesso blocco; nel dubbio, crearla in una funzione a sé.
  Future<T> run<T>(FutureOr<T> Function(AppServices services) fn) =>
      _call((w) => fn(w.services));

  /// Primo giro: carica le playlist e avvia i pianificatori.
  Future<LibraryUpdate> start() => _update((w) => w.start());

  /// "Aggiorna ora" (una sorgente o tutte).
  Future<LibraryUpdate> refreshNow({String? sourceId}) =>
      _update((w) => w.refreshNow(sourceId));

  /// Salva una sorgente e restituisce l'elenco aggiornato.
  Future<List<PlaylistSource>> saveSource(PlaylistSource source) => _call((w) {
    w.services.library.saveSource(source);
    return w.services.library.sources();
  });

  /// Rimuove una sorgente, la sua cache, le sue guide EPG e le credenziali.
  Future<LibraryUpdate> removeSource(
    String id, {
    Map<String, Set<int>> removeFromChildren = const {},
  }) => _update((w) => w.removeSource(id, removeFromChildren));

  /// Preferiti attuali.
  /// Proxy, attese e User-Agent, qui e nell'isolate degli archivi.
  Future<void> setNetwork(NetworkOptions options) {
    NetworkOptions.current = options;
    return _call((_) => NetworkOptions.current = options);
  }

  /// VPN accesa, spenta o ferma, qui e nell'isolate degli archivi.
  Future<void> setRoutes(NetworkRoutes routes) {
    NetworkOptions.routes = routes;
    return _call((_) => NetworkOptions.routes = routes);
  }

  Future<Favorites> favorites() => _call((w) => w.favorites());

  /// Nuova lista di preferiti (in fondo); restituisce il suo id e lo stato.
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

  /// Sostituisce tutti i canali della lista.
  Future<Favorites> setFavorites(int listId, List<ChannelKey> channels) =>
      _favorites((s) => s.setFavorites(listId, channels));

  /// Ordine personalizzato dei canali di un gruppo (`GroupNode.pathKey`;
  /// lista vuota = ordine della playlist). L'albero si ricostruisce.
  Future<LibraryUpdate> setCustomOrder(
    String groupPathKey,
    List<ChannelKey> order,
  ) => setCustomOrders({groupPathKey: order});

  /// Come [setCustomOrder], per più gruppi: l'albero si rifà una volta sola.
  Future<LibraryUpdate> setCustomOrders(Map<String, List<ChannelKey>> orders) =>
      _update((w) {
        w.services.library.setCustomOrders(orders);
        return w.rebuild();
      });

  // ------------------------------------- importazione parziale e doppioni

  /// Anteprima della playlist [sourceId] (già caricata) rispetto al resto
  /// della libreria; `null` se la playlist non è disponibile.
  Future<ImportPreview?> importPreview(String sourceId) => _call((w) {
    final pl = w.loaded(sourceId);
    if (pl == null) return null;
    final rules = w.services.library.loadRules();
    return ImportPreview.of(pl, w.library, rules: rules);
  });

  Future<SourceFilter> sourceFilter(String sourceId) =>
      _call((w) => w.services.library.sourceFilter(sourceId));

  /// Salva la scelta d'importazione di [sourceId] e ricostruisce l'albero.
  Future<LibraryUpdate> setSourceFilter(String sourceId, SourceFilter filter) =>
      _update((w) {
        w.services.library.setSourceFilter(sourceId, filter);
        return w.rebuild();
      });

  /// Doppioni della libreria attuale, esclusi quelli "tenuti separati".
  Future<List<DuplicateView>> duplicates() => _call(
    (w) => [
      for (final d in findDuplicates(
        w.library,
        dismissed: w.services.library.dismissedDuplicates,
      ))
        DuplicateView.of(d),
    ],
  );

  /// Nasconde o rimostra voci (pulizia doppioni); l'albero si ricostruisce.
  Future<LibraryUpdate> setHidden(Set<VariantKey> keys, bool hidden) =>
      _update((w) {
        w.services.library.setHidden(keys, hidden);
        return w.rebuild();
      });

  /// "Tieni separati" un doppione (o annulla).
  Future<void> setDuplicateDismissed(String id, bool dismissed) =>
      _call((w) => w.services.library.setDuplicateDismissed(id, dismissed));

  /// Voci nascoste, con il nome della sorgente (per "Rimostra").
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

  // ------------------------------------------------ gestore delle playlist

  /// Aggiornamenti con cambiamenti della sorgente [sourceId], dal più recente.
  Future<List<ChangeRecord>> changeHistory(String sourceId) =>
      _call((w) => w.services.library.changeHistory(sourceId));

  /// Copertura della guida EPG per le voci visibili di [sourceId].
  Future<EpgCoverage> epgCoverage(String sourceId, DateTime now) => _call((w) {
    final epg = w.services.epg;
    return computeEpgCoverage(
      variants: [
        for (final c in w.library.allChannels)
          for (final v in c.variants)
            if (v.source.id == sourceId) v,
      ],
      guideEnds: epg.guideEnds(),
      guideChannels: [
        for (final c in epg.channels())
          (id: c.id, names: [for (final n in c.displayNames) n.value]),
      ],
      now: now.toUtc(),
      normalizer: w.services.library.loadRules().normalizer,
    );
  });

  /// Statistiche della playlist [sourceId] (`null` se non è caricata):
  /// sull'originale, con le voci rimaste in libreria e gli ultimi controlli.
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

  /// Ultimi esiti dei controlli di salute di [sourceId].
  Future<Map<VariantKey, HealthRecord>> health(String sourceId) =>
      _call((w) => w.services.library.health(sourceId));

  /// Salva esiti di controlli di salute.
  Future<void> saveHealth(Map<VariantKey, ProbeResult> results) =>
      _call((w) => w.services.library.saveHealth(results));

  /// Canali delle guide caricate (per scegliere un abbinamento a mano).
  Future<List<GuideChannel>> guideChannels() => _call(
    (w) => [
      for (final c in w.services.epg.channels())
        (id: c.id, names: [for (final n in c.displayNames) n.value]),
    ],
  );

  /// Abbina (id) o scollega (`null`) voci alla guida; l'albero si ricostruisce.
  Future<LibraryUpdate> setEpgLinks(Map<VariantKey, String?> links) =>
      _update((w) {
        w.services.library.setEpgLinks(links);
        return w.rebuild();
      });

  /// Regole automatiche di [sourceId].
  Future<List<SourceRule>> sourceRules(String sourceId) =>
      _call((w) => w.services.library.sourceRules(sourceId));

  /// Salva le regole automatiche di [sourceId] e ricostruisce l'albero.
  Future<LibraryUpdate> setSourceRules(
    String sourceId,
    List<SourceRule> rules,
  ) => _update((w) {
    w.services.library.setSourceRules(sourceId, rules);
    return w.rebuild();
  });

  /// Scelte attuali di [sourceId] (per l'esportazione).
  Future<SourceChoices> choices(String sourceId) =>
      _call((w) => w.services.library.choices(sourceId));

  /// Ripristina o importa le scelte di [sourceId] (annullabile).
  Future<LibraryUpdate> setChoices(
    String sourceId,
    SourceChoices choices, {
    String label = 'Ripristino',
  }) => _update((w) {
    w.services.library.setChoices(sourceId, choices, label: label);
    return w.rebuild();
  });

  /// Nomi dei gruppi originali di [sourceId] (aiuto per scrivere le regole).
  Future<List<String>> sourceGroups(String sourceId) => _call((w) {
    final pl = w.loaded(sourceId);
    if (pl == null) return const <String>[];
    final seen = <String>{};
    return [
      for (final e in pl.document.entries)
        if (e.group case final g? when seen.add(g)) g,
    ];
  });

  // ------------------------------------------------- playlist derivate

  /// Riepilogo di tutte le playlist derivate (figlia → riepilogo).
  Future<Map<String, DerivedSummary>> derivedFamily() =>
      _call((w) => w.services.library.derivedSummaries());

  /// Crea una figlia di [parents] e la riempie subito.
  Future<LibraryUpdate> createDerived({
    required String id,
    required String name,
    required List<ParentLink> parents,
    required bool follow,
  }) => _update((w) {
    w.services.library.createDerived(
      id: id,
      name: name,
      parents: parents,
      follow: follow,
    );
    return w.refreshNow(id);
  });

  /// Cambia le madri o la scelta "segue / copia ferma" di una figlia. Una
  /// madre tolta lascia le sue voci come copie autonome.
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
    lib.saveDerivedState(st, label: 'Playlist di partenza cambiate');
    return w.refreshDue();
  });

  /// Approva o scarta le voci in attesa con indice in [indexes].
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
        label: approve ? 'Approvati canali nuovi' : 'Scartati canali nuovi',
      );
    }
    return w.refreshDue();
  });

  /// Conflitti della voce [index] risolti col valore della madre.
  Future<LibraryUpdate> takeParentValues(String id, int index) => _update((w) {
    final lib = w.services.library;
    final st = lib.derivedState(id);
    if (st != null && index < st.origins.length) {
      st.takeParentValues(index);
      lib.saveDerivedState(
        st,
        label: 'Presi i valori della playlist di partenza',
      );
    }
    return w.refreshDue();
  });

  // ------------------------------------------- cronologia delle versioni

  /// Chi fa le modifiche, per la cronologia. Vale per tutto ciò che si chiama
  /// dentro [as]; fuori vale [author].
  static R as<R>(String who, R Function() body) =>
      runZoned(body, zoneValues: {_authorKey: who});
  static const _authorKey = #palinsestraAuthor;
  static String? get currentAuthor => Zone.current[_authorKey] as String?;

  /// Chi usa questo dispositivo.
  String? author;

  /// Versioni di [target], dalla più recente.
  Future<List<HistoryVersion>> versions(HistoryScope scope, String target) =>
      _call((w) => w.services.library.history.versions(scope, target));

  /// Dà un nome a una versione (vuoto = lo toglie): così non si cancella mai.
  Future<void> nameVersion(int id, String name) =>
      _call((w) => w.services.library.history.rename(id, name));

  /// Che cosa cambia da una versione a un'altra (`null` = com'è adesso).
  Future<VersionDiff?> compareVersions(
    HistoryScope scope,
    String target,
    int from, [
    int? to,
  ]) =>
      _call((w) => w.services.library.compareVersions(scope, target, from, to));

  /// Canali di una versione dell'editor.
  Future<List<EditorRow>?> versionRows(String id, int version) => _call((w) {
    final st = w.services.library.editorVersion(id, version);
    return st == null ? null : editorRows(st);
  });

  /// Rimette una playlist dell'editor com'era: è una modifica come le altre,
  /// quindi si può annullare e resta in cronologia. `null` se la versione non
  /// c'è più.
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

  /// Rimette impostazioni e scelte di una playlist. `keptLink`: il link è
  /// rimasto quello di adesso, perché portava a un altro server.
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

  /// Segna l'ordine di playlist, gruppi e canali, se è cambiato.
  Future<void> recordOrder(
    String user,
    Map<String, Object?> view, {
    String? label,
    bool alone = false,
  }) => _call(
    (w) =>
        w.services.library.recordOrder(user, view, label: label, alone: alone),
  );

  /// Rimette l'ordine di playlist e canali; `view` è la parte che tiene chi
  /// mostra i canali.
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

  /// Spazio occupato dalla cronologia e spazio massimo.
  Future<({int bytes, int limitMb})> historySpace() => _call((w) {
    final h = w.services.library.history;
    return (bytes: h.size, limitMb: h.limitMb);
  });

  Future<void> setHistoryLimit(int mb) =>
      _call((w) => w.services.library.history.limitMb = mb);

  // ------------------------------------------------------------ editor

  /// Righe dell'editor di una figlia, con lo stato di annulla/ripeti.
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

  /// Modifica una figlia con [op] (registrata per annulla/ripeti come
  /// [label]). Se [op] fallisce non cambia nulla e l'errore torna qui.
  /// Restituisce `null` se la modifica non ha cambiato niente.
  ///
  /// La modifica va nella cronologia delle versioni: insieme a quelle appena
  /// fatte o, con [alone], in una versione tutta sua.
  Future<LibraryUpdate?> editDerived(
    String id,
    String label,
    void Function(DerivedState state) op, {
    bool alone = false,
  }) async {
    final changed = await _call<bool>((w) {
      final lib = w.services.library;
      final st = lib.derivedState(id);
      if (st == null) throw StateError('Playlist derivata sparita');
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

  /// Testo della figlia (vista grezza).
  Future<String?> derivedText(String id) =>
      _call((w) => w.services.library.derivedState(id)?.rawText);

  /// Proposte di `tvg-id` dalla guida per le voci di una figlia.
  Future<List<TvgSuggestion>> tvgSuggestions(String id) => _call((w) {
    final st = w.services.library.derivedState(id);
    if (st == null) return const <TvgSuggestion>[];
    return suggestTvgIds(editorRows(st), [
      for (final c in w.services.epg.channels())
        (id: c.id, names: [for (final n in c.displayNames) n.value]),
    ], normalizer: w.services.library.loadRules().normalizer);
  });

  /// Testo da esportare di una playlist, figlia o originale (senza
  /// credenziali, salvo [withCredentials]). L'originale non cambia.
  Future<String?> exportDerived(String id, {bool withCredentials = false}) =>
      _call((w) {
        final doc = w.documentOf(id);
        return doc == null
            ? null
            : exportText(doc, withCredentials: withCredentials);
      });

  /// Scrive l'esportazione in [path] o, senza, nella cartella
  /// "esportazioni" dei dati; restituisce il percorso scritto.
  Future<String?> exportDerivedFile(
    String id, {
    bool withCredentials = false,
    String? path,
  }) => _call((w) {
    final lib = w.services.library;
    final doc = w.documentOf(id);
    if (doc == null) return null;
    var target = path;
    if (target == null) {
      final root = w.services.dataDir?.root;
      if (root == null) throw StateError('Nessuna cartella dei dati');
      final name = lib.sources().firstWhere((s) => s.id == id).name;
      target = createFreeFile(
        '$root${Platform.pathSeparator}esportazioni',
        safeFileName(name, fallback: 'playlist'),
        'm3u',
      ).path;
    }
    File(target).writeAsStringSync(
      exportText(doc, withCredentials: withCredentials),
      flush: true,
    );
    return target;
  });

  /// Annulla ([redo] falso) o ripete l'ultima modifica di una figlia.
  Future<LibraryUpdate> undoEdit(String id, {bool redo = false}) =>
      _update((w) {
        final lib = w.services.library;
        final st = lib.derivedState(id);
        if (st != null) {
          final h = w.history(id);
          final what = redo ? h.redoLabel : h.undoLabel;
          if ((redo ? h.redo(st) : h.undo(st)) case final back?) {
            lib.saveDerivedState(
              back,
              label: '${redo ? 'Ripetuto' : 'Annullato'}: $what',
            );
          }
        }
        return w.refreshDue();
      });

  /// Voci delle figlie venute da [parentId] (per il dialogo di rimozione).
  Future<Map<String, List<({int index, String title})>>> entriesFromParent(
    String parentId,
  ) => _call((w) => w.services.library.entriesFromParent(parentId));

  /// Si può collegare [parentId] come madre di [childId] (niente cicli)?
  Future<bool> canAddParent(String childId, String parentId) =>
      _call((w) => w.services.library.canAddParent(childId, parentId));

  /// Nuovo ordine (= priorità) delle sorgenti.
  Future<LibraryUpdate> reorderSources(List<String> ids) => _update((w) {
    final lib = w.services.library;
    final byId = {for (final s in lib.sources()) s.id: s};
    lib.setSourceOrder(ids);
    for (var i = 0; i < ids.length; i++) {
      if (byId[ids[i]] case final s?) lib.saveSource(s.copyWith(priority: i));
    }
    return w.rebuild();
  });

  /// Modifica una sorgente: se cambia cosa si scarica la ricarica, altrimenti
  /// ricostruisce solo l'albero (nome, abilitazione…).
  Future<LibraryUpdate> editSource(PlaylistSource source) => _update((w) {
    final old = w.services.library.sources().where((s) => s.id == source.id);
    w.services.library.saveSource(source);
    if (old.isEmpty || !old.first.sameFetchAs(source)) {
      return w.refreshNow(source.id);
    }
    // Accesa o spenta: va caricata o tolta subito, non al prossimo giro.
    if (old.first.enabled != source.enabled) return w.refreshDue();
    return w.rebuild();
  });

  // ------------------------------------------------- profili di sorgenti

  Future<List<SourceProfile>> profiles() =>
      _call((w) => w.services.library.profiles());

  /// Crea (senza [id]) o modifica un profilo; restituisce l'id.
  Future<int> saveProfile(String name, Set<String> sources, {int? id}) =>
      _call((w) => w.services.library.saveProfile(name, sources, id: id));

  Future<void> removeProfile(int id) =>
      _call((w) => w.services.library.removeProfile(id));

  /// Accende esattamente le playlist [ids] (un profilo, o un annullamento).
  Future<LibraryUpdate> setEnabledSources(Set<String> ids) => _update((w) {
    w.services.library.setEnabledSources(ids);
    return w.refreshDue();
  });

  /// Confronto tra due playlist caricate (`null` se una manca).
  Future<PlaylistComparison?> compareSources(String a, String b) => _call((w) {
    final pa = w.loaded(a), pb = w.loaded(b);
    return pa == null || pb == null ? null : PlaylistComparison.of(pa, pb);
  });

  /// Playlist già presenti molto simili a [sourceId].
  Future<List<PlaylistComparison>> sisters(String sourceId) => _call((w) {
    final p = w.loaded(sourceId);
    if (p == null) return const <PlaylistComparison>[];
    return findSisters(p, w.currentPlaylists(w.services.refresh.playlists));
  });

  /// Programmi in onda e successivi per più canali, con una sola chiamata.
  Future<Map<NowNextKey, NowNext>> nowNext(
    Iterable<NowNextKey> keys,
    DateTime at,
  ) {
    final list = keys.toList();
    return _call(
      (w) => {
        for (final k in list)
          k: w.services.epg.nowNext(k.tvgId, at.toUtc(), shift: k.shift),
      },
    );
  }

  /// Programmi di più canali nell'intervallo [[from], [to]), con una sola
  /// chiamata (guida a griglia).
  Future<Map<NowNextKey, List<EpgProgramme>>> programmes(
    Iterable<NowNextKey> keys,
    DateTime from,
    DateTime to,
  ) {
    final list = keys.toList();
    final lo = from.toUtc(), hi = to.toUtc();
    return _call(
      (w) => {
        for (final k in list)
          k: w.services.epg.programmes(
            k.tvgId,
            from: lo,
            to: hi,
            shift: k.shift,
          ),
      },
    );
  }

  /// Cerca nella guida, dal programma più vicino. Gli orari sono quelli della
  /// guida, senza il `tvg-shift` dei canali.
  Future<List<EpgProgramme>> searchProgrammes(
    ProgrammeQuery query,
    DateTime from,
    DateTime to, {
    int limit = 500,
  }) {
    if (query.isEmpty) return Future.value(const []);
    final lo = from.toUtc(), hi = to.toUtc();
    return _call(
      (w) => w.services.epg.search(
        query.text,
        from: lo,
        to: hi,
        test: query.matches,
        everywhere: query.everywhere,
        limit: limit,
      ),
    );
  }

  /// Guide EPG con il loro stato, in ordine di priorità.
  Future<List<EpgSource>> guides() =>
      _call((w) => w.services.epg.sourceInfos());

  /// Salva una guida EPG e la scarica in sottofondo (l'esito arriva da
  /// [epgEvents]). Le credenziali vanno già scritte nel portachiavi.
  Future<void> saveGuide(EpgFeed feed) => _call((w) {
    w.services.epg.saveFeed(feed);
    unawaited(w.services.epgScheduler.refresh());
    return null;
  });

  /// Elimina una guida EPG con programmi e credenziali; `false` se non c'è.
  Future<bool> removeGuide(String name) async {
    final found = await _removeGuide(name);
    if (found) await credentials.delete(AppServices.epgCredentialKey(name));
    return found;
  }

  Future<bool> _removeGuide(String name) => _call((w) {
    if (w.services.epg.sourceInfo(name) == null) return false;
    w.services.epg.removeSource(name);
    return true;
  });

  /// Chiavi del portachiavi ancora in uso (sorgenti e guide EPG).
  Future<Set<String>> credentialKeys() => _call(
    (w) => {
      for (final s in w.services.library.sources()) ...[
        s.id,
        AppServices.serverCredentialKey(s.id),
      ],
      for (final f in w.services.epg.feeds())
        AppServices.epgCredentialKey(f.name),
    },
  );

  /// Chiude archivi e pianificatori, poi l'isolate.
  Future<void> close() async {
    if (_closed) return;
    try {
      await _call((w) => w.close()).timeout(const Duration(seconds: 10));
    } on Object catch (e) {
      _log('Chiusura degli archivi non riuscita: $e');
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

  /// Le operazioni che aggiornano la libreria restituiscono il numero del
  /// giro; l'aggiornamento vero arriva prima, come evento (stessa porta,
  /// messaggi in ordine).
  Future<LibraryUpdate> _update(
    FutureOr<int> Function(_BackendWorker w) fn,
  ) async {
    final seq = await _call<int>(fn);
    final latest = _latest;
    if (latest == null || latest.seq < seq) {
      throw StateError('Aggiornamento $seq della libreria non ricevuto');
    }
    return latest;
  }

  Future<T> _call<T>(FutureOr<Object?> Function(_BackendWorker w) fn) async {
    if (_closed) throw StateError('Archivi già chiusi');
    final id = _nextCall++;
    // Se il messaggio non è trasferibile, send() fallisce qui, subito.
    _toWorker.send(_Call(id, fn, currentAuthor ?? author));
    final done = Completer<Object?>();
    _calls[id] = done;
    return await done.future as T;
  }

  void _onMessage(Object? m) {
    switch (m) {
      case _Ready():
        _ready.complete();
      case _Failure(id: -1, :final error, :final stack):
        // Servizi non creati (es. archivio illeggibile).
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
        _epgEvents.add(m);
      case final _VaultRequest r:
        unawaited(_answerVault(r));
      case [final String error, final String? stack]:
        // Errore non gestito nell'isolate di lavoro (non fatale).
        _log('Errore negli archivi: $error\n${stack ?? ''}');
      case null:
        // L'isolate è terminato.
        if (!_closed) _log('Isolate degli archivi terminato');
        if (!_ready.isCompleted) {
          _ready.completeError(StateError('Isolate degli archivi terminato'));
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
      c.completeError(StateError('Archivi chiusi'));
    }
    _calls.clear();
    _port.close();
    unawaited(_libraryUpdates.close());
    unawaited(_epgEvents.close());
  }
}

/// Lato isolate di lavoro: possiede servizi e archivi.
final class _BackendWorker {
  /// Annulla/ripeti di ogni figlia (per questa sessione).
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
        case _Call(:final id, :final fn, :final author):
          worker.services.library.history.author = author;
          unawaited(worker._run(id, fn));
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
  var _seq = 0;
  ChannelLibrary? _library;

  Future<void> _run(
    int id,
    FutureOr<Object?> Function(_BackendWorker) fn,
  ) async {
    try {
      _toMain.send(_Result(id, await fn(this)));
    } on Object catch (e, st) {
      _sendFailure(_toMain, id, e, st);
    }
  }

  Future<int> start() async {
    final seq = _publish(await services.refresh.start());
    unawaited(services.epgScheduler.start());
    return seq;
  }

  /// Giro normale del pianificatore: carica le playlist appena accese
  /// (dalla copia o con richiesta condizionale) e toglie quelle spente.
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
    // Anche le guide EPG dichiarate da quella playlist.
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

  /// Albero attuale (costruito ora se non c'è ancora).
  ChannelLibrary get library =>
      _library ??
      LibraryBuilder(services.library.loadRules())
          .build(currentPlaylists(services.refresh.playlists));

  /// Le playlist caricate con i dati **attuali** delle sorgenti (nome,
  /// priorità, abilitazione possono cambiare senza ricaricare).
  List<LoadedPlaylist> currentPlaylists(List<LoadedPlaylist> loaded) {
    final byId = {for (final s in services.library.sources()) s.id: s};
    return [
      for (final p in loaded)
        if (byId[p.source.id] case final s?) LoadedPlaylist(s, p.document),
    ];
  }

  /// Documento di una playlist: la figlia salvata o l'originale caricato.
  M3uDocument? documentOf(String id) =>
      services.library.derivedState(id)?.document ?? loaded(id)?.document;

  LoadedPlaylist? loaded(String sourceId) =>
      currentPlaylists(services.refresh.playlists)
          .where((p) => p.source.id == sourceId)
          .firstOrNull;

  /// Ricostruisce l'albero con le playlist attuali (regole cambiate).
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

  /// Manda all'interfaccia lo stato dopo un giro (una volta per giro) e ne
  /// restituisce il numero.
  int _publish(RefreshEvent e) {
    if (identical(e, _lastEvent)) return _seq;
    _lastEvent = e;
    _seq++;
    _recordChanges(e);
    ChannelLibrary? rebuilt;
    if (e.libraryChanged || _library == null) {
      rebuilt = _library = LibraryBuilder(services.library.loadRules())
          .build(currentPlaylists(e.playlists));
      unawaited(_syncEpgFeeds(e.playlists));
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
      ),
    );
    return _seq;
  }

  /// Cronologia degli aggiornamenti: confronta le playlist ricaricate con
  /// il riassunto precedente. Un errore qui non deve fermare la libreria.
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
        // Cronologia persa per questo giro: pazienza.
      }
    }
  }

  /// Ogni quanto riscaricare la guida di una playlist: come la playlist, ma
  /// tra 3 e 12 ore (le guide sono grandi e cambiano poche volte al giorno).
  static Duration _guideInterval(Duration? playlist) {
    const min = Duration(hours: 3), max = Duration(hours: 12);
    if (playlist == null || playlist > max) return max;
    return playlist < min ? min : playlist;
  }

  /// Le guide dichiarate dalle playlist (`url-tvg` / `x-tvg-url`) diventano
  /// sorgenti EPG. Eventuali credenziali vanno nel portachiavi.
  Future<void> _syncEpgFeeds(List<LoadedPlaylist> playlists) async {
    final epg = services.epg;
    final known = {for (final f in epg.feeds()) f.name: f};
    // Una figlia ripete le guide delle madri: la stessa guida non si
    // scarica due volte.
    // Indirizzi confrontati con schema e host senza maiuscole.
    final locations = <String, String>{
      for (final f in known.values) streamUrlKey(f.location) ?? '': f.name,
    };
    var added = false;
    for (final p in playlists) {
      final raw = declaredEpgUrls(p.document.headerAttributes);
      if (raw == null) continue;
      // Alcune playlist ne elencano più di una, separate da virgole.
      final urls = raw
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty);
      var i = 0;
      for (final url in urls) {
        if (!isRemoteUrl(url)) continue;
        final name = 'playlist:${p.source.id}${i == 0 ? '' : ':$i'}';
        i++;
        final extracted = extractCredentials(url);
        if (extracted.credentials case final c?) {
          await services.credentials.write(
            AppServices.epgCredentialKey(name),
            c,
          );
        }
        final location = streamUrlKey(extracted.template) ?? '';
        if (locations[location] case final other? when other != name) {
          continue;
        }
        final feed = EpgFeed(
          name: name,
          kind: EpgFeedKind.url,
          location: extracted.template,
          refreshInterval: _guideInterval(p.source.refreshInterval),
        );
        locations[location] = name;
        if (known[name] != feed) {
          epg.saveFeed(feed);
          added = true;
        }
      }
    }
    if (added) await services.epgScheduler.refresh();
  }
}

/// Guide dichiarate nell'intestazione di una playlist: `url-tvg`, oppure
/// `x-tvg-url` se manca; i nomi degli attributi si confrontano senza
/// maiuscole (`URL-TVG` vale come `url-tvg`). `null` se non ce ne sono.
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

/// Indirizzo da scaricare (http, https, ftp, ftps) e non un file?
bool isRemoteUrl(String s) =>
    RegExp(r'^(https?|ftps?)://', caseSensitive: false).hasMatch(s);

/// Portachiavi visto dall'isolate di lavoro: inoltra all'isolate principale.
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

// Messaggi tra i due isolate.

final class _Ready {
  const _Ready();
}

final class _Call {
  const _Call(this.id, this.fn, this.author);
  final String? author;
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

/// L'errore viaggia com'è se è trasferibile, altrimenti come testo.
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
