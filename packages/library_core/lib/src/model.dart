// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

import 'drm.dart';
import 'marks.dart';
import 'normalize.dart';
import 'source.dart';

/// Identità stabile di una variante tra un aggiornamento e l'altro della
/// playlist: sorgente + titolo + numero d'ordine tra le voci con lo stesso
/// titolo nella sorgente. Non usa l'URL, che spesso contiene token che
/// cambiano a ogni download.
class VariantKey {
  const VariantKey(this.sourceId, this.title, [this.ordinal = 0]);

  final String sourceId;
  final String title;
  final int ordinal;

  @override
  bool operator ==(Object other) =>
      other is VariantKey &&
      other.sourceId == sourceId &&
      other.title == title &&
      other.ordinal == ordinal;

  @override
  int get hashCode => Object.hash(sourceId, title, ordinal);

  @override
  String toString() => 'VariantKey($sourceId, $title, #$ordinal)';
}

/// Identità stabile di un canale (nodo), usata da preferiti e ordini
/// personalizzati: `tvg-id` se c'è, altrimenti nome normalizzato + sorgente.
class ChannelKey {
  const ChannelKey(this.value);

  factory ChannelKey.tvgId(String id) => ChannelKey('id:${id.toLowerCase()}');
  factory ChannelKey.name(String normalized, String sourceId) =>
      ChannelKey('name:$normalized@$sourceId');
  factory ChannelKey.variant(VariantKey k) =>
      ChannelKey('variant:${k.sourceId}@${k.ordinal}@${k.title}');

  final String value;

  @override
  bool operator ==(Object other) => other is ChannelKey && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'ChannelKey($value)';
}

/// Nomi con cui le regole della VPN indicano canali, gruppi e playlist
/// (`NetworkRoutes.rules`).
abstract final class RouteTarget {
  static String channel(ChannelKey key) => 'c:${key.value}';
  static String source(String id) => 's:$id';

  /// [group] di una sola playlist: la stessa chiave anche quando le altre
  /// playlist si aggiungono o si tolgono. `null` se è vuoto.
  static String? group(GroupNode group) {
    final id = group.allChannels.firstOrNull?.primary.source.id;
    if (id == null) return null;
    if (group.unit != null) return source(id);
    return _group(id, _ownPath(group.pathKey));
  }

  /// Come [ChannelVariant.route], per un gruppo intero.
  static List<String> routeOf(GroupNode g) {
    final target = group(g);
    return [
      ...?g.allChannels.firstOrNull?.primary.routeGroups.skipWhile(
        (t) => t != target,
      ),
    ];
  }

  static String _group(String source, String path) => 'g:$source/$path';

  /// Senza il segmento della playlist, che c'è solo se sono più d'una.
  static String _ownPath(String pathKey) {
    if (!pathKey.startsWith(GroupNode.unitKeyPrefix)) return pathKey;
    final i = pathKey.indexOf(GroupNode.pathKeySeparator);
    return i < 0 ? '' : pathKey.substring(i + 1);
  }

  /// Dal gruppo [pathKey] in su, fino alla playlist.
  static List<String> chain(String source, String pathKey) {
    var path = _ownPath(pathKey);
    final out = <String>[];
    while (path.isNotEmpty) {
      out.add(_group(source, path));
      final cut = path.lastIndexOf(GroupNode.pathKeySeparator);
      path = cut < 0 ? '' : path.substring(0, cut);
    }
    return out..add(RouteTarget.source(source));
  }
}

/// Una voce della playlist vista come variante di un canale.
/// L'origine (sorgente e voce M3U) resta sempre tracciata.
class ChannelVariant {
  ChannelVariant({
    required this.source,
    required this.entry,
    required this.key,
    required this.order,
    required this.nameKey,
    required this.excludedFromFailover,
    String? epgIdOverride,
    this.playlistDefaults = const {},
  }) : tvgId = entry.tvgId?.toLowerCase(),
       epgId = epgIdOverride?.toLowerCase() ?? entry.tvgId?.toLowerCase(),
       epgLinked = epgIdOverride != null;

  final PlaylistSource source;

  /// Attributi di `#EXTM3U`: valori predefiniti di tutta la playlist (per il
  /// catch-up).
  final Map<String, String> playlistDefaults;

  /// Voce originale: le modifiche dell'editor passano da qui (chirurgiche).
  final M3uEntry entry;
  final VariantKey key;

  /// Posizione globale: priorità della sorgente, poi ordine nella playlist.
  final int order;

  /// Chiave del nome normalizzato (solo raggruppamento visivo).
  final String nameKey;

  /// `tvg-id` in minuscolo, se presente.
  final String? tvgId;

  /// Id del canale nella guida EPG (minuscolo): il `tvg-id`, oppure
  /// l'abbinamento scelto dall'utente. Vale **solo** per la guida: non
  /// rende mai due canali "lo stesso" per il failover.
  final String? epgId;

  /// L'utente ha abbinato a mano questa voce a un canale della guida.
  final bool epgLinked;
  final bool excludedFromFailover;

  /// Classe di failover dentro il nodo: varianti con la stessa classe sono
  /// lo **stesso canale** con certezza (`tvg-id` uguale o conferma utente).
  int failoverClass = -1;

  /// Per conto di chi si apre questa voce: canale, gruppi, playlist, dal più
  /// preciso (per `NetworkOptions.via`).
  List<String> get route => [?routeChannel, ...routeGroups];

  String? routeChannel;

  /// Gruppi e playlist, in comune tra le voci dello stesso gruppo.
  late List<String> routeGroups = [RouteTarget.source(source.id)];

  String get title => entry.title;

  /// Nome da mostrare: [title] senza i segni della lista (`Rai 1 Ⓖ`).
  late final String name = NameMarks.clean(title);

  /// La lista dice che si vede solo da certi Paesi.
  late final bool geoBlocked = NameMarks.geoBlocked(title);

  /// [name], con ciò che conviene sapere scegliendo tra le varianti.
  String get label => geoBlocked ? '$name · bloccato per Paese' : name;

  /// Protezione dichiarata nella playlist (`null` = canale in chiaro).
  DrmInfo? get drm => drmOf(entry);

  /// Intestazioni per lo stream: lo User-Agent della sorgente come base,
  /// poi quelle del canale nella playlist (`#EXTVLCOPT`, suffisso `|`), che
  /// sono più specifiche e vincono.
  Map<String, String> get streamHeaders {
    final out = <String, String>{'User-Agent': ?source.userAgent};
    for (final MapEntry(:key, :value) in entry.httpHeaders.entries) {
      out.removeWhere((k, _) => k.toLowerCase() == key.toLowerCase());
      out[key] = value;
    }
    return out;
  }

  @override
  String toString() => 'ChannelVariant(${source.id}: $title)';
}

/// Un canale nell'albero, con una o più varianti.
class ChannelNode {
  ChannelNode(this.key, this.variants);

  final ChannelKey key;

  /// Varianti nell'ordine della playlist, con quelle bloccate per Paese in
  /// fondo; la preferita, se scelta, è prima.
  final List<ChannelVariant> variants;

  /// Variante da riprodurre per prima.
  ChannelVariant get primary => variants.first;
  String get name => primary.name;

  /// Nessuna variante libera: quella da riprodurre è bloccata per Paese.
  bool get geoBlocked => primary.geoBlocked;

  /// Un nodo con una sola variante si mostra piatto, senza sotto-livelli.
  bool get isFlat => variants.length == 1;

  /// Varianti su cui è sicuro passare se [current] cade, in ordine.
  ///
  /// Solo varianti dello **stesso canale** con certezza: mai canali solo
  /// "simili" per nome, mai fuori da questo nodo. Lista vuota = nessun
  /// failover possibile: si resta sul canale e si riprova (mai zapping).
  List<ChannelVariant> failoverCandidates(ChannelVariant current) => [
    for (final v in variants)
      if (!identical(v, current) &&
          !v.excludedFromFailover &&
          v.failoverClass == current.failoverClass)
        v,
  ];

  @override
  String toString() => 'ChannelNode($name, ${variants.length} varianti)';
}

/// Un gruppo dell'albero (la radice ha nome vuoto).
class GroupNode {
  GroupNode(this.name, this.key, this.path, this.pathKey, {this.unit});

  /// Prefisso della chiave dei gruppi "playlist" (vedi [unit]).
  static const unitKeyPrefix = '@';

  /// Se questo gruppo è una playlist (o un insieme di playlist unite) messa
  /// al primo livello perché le sorgenti restano separate: il suo id
  /// (id della sorgente, oppure `m<n>` per un'unione). `null` altrimenti.
  final String? unit;

  /// Separatore dei segmenti in [pathKey] (non compare nei nomi reali).
  static const pathKeySeparator = '\u001f';

  /// Nome mostrato: quello della prima apparizione.
  final String name;

  /// Chiave normalizzata: gruppi con la stessa chiave vengono uniti.
  final String key;

  /// Percorso completo dei nomi, radice esclusa.
  final List<String> path;

  /// Chiave stabile del percorso (chiavi normalizzate dei segmenti unite da
  /// [pathKeySeparator]; la radice ha chiave vuota). Usata per salvare
  /// l'ordine personalizzato del gruppo.
  final String pathKey;
  final List<GroupNode> groups = [];
  final List<ChannelNode> channels = [];

  bool get isRoot => path.isEmpty;

  /// Tutti i canali di questo gruppo e dei sottogruppi, in ordine.
  Iterable<ChannelNode> get allChannels sync* {
    yield* channels;
    for (final g in groups) {
      yield* g.allChannels;
    }
  }

  @override
  String toString() => 'GroupNode(${path.join(' › ')})';
}

/// La libreria costruita: albero dei gruppi con i canali.
class ChannelLibrary {
  ChannelLibrary(this.root, [this.normalizer = const NameNormalizer()]);

  final GroupNode root;
  final NameNormalizer normalizer;

  Iterable<ChannelNode> get allChannels => root.allChannels;

  /// Tutti i nodi con questa chiave (lo stesso canale può comparire in più
  /// gruppi: ogni gruppo ha il suo nodo, con la stessa chiave).
  List<ChannelNode> findAll(ChannelKey key) =>
      allChannels.where((c) => c.key == key).toList();

  /// Il gruppo al percorso indicato (confronto senza maiuscole/spazi).
  GroupNode? group(List<String> path) {
    var g = root;
    for (final seg in path) {
      final k = normalizer.groupKey(seg);
      final next = g.groups.where(
        (c) =>
            c.key == k ||
            (c.unit != null && c.name.toLowerCase() == seg.toLowerCase()),
      );
      if (next.isEmpty) return null;
      g = next.first;
    }
    return g;
  }
}
