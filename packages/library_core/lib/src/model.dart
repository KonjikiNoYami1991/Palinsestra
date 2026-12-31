// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

import 'drm.dart';
import 'marks.dart';
import 'normalize.dart';
import 'source.dart';

/// Stable identity of a variant between one update of the playlist and the
/// next: source + title + ordinal among the entries with the same title in the
/// source. It does not use the URL, which often contains tokens that change at
/// every download.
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

/// Stable identity of a channel (node), used by favourites and custom orders:
/// `tvg-id` if there is one, otherwise normalised name + source.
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

/// Names the VPN rules use to refer to channels, groups and playlists
/// (`NetworkRoutes.rules`).
abstract final class RouteTarget {
  static String channel(ChannelKey key) => 'c:${key.value}';
  static String source(String id) => 's:$id';

  /// [group] of a single playlist: the same key even when the other playlists
  /// are added or removed. `null` if it is empty.
  static String? group(GroupNode group) {
    final id = group.allChannels.firstOrNull?.primary.source.id;
    if (id == null) return null;
    if (group.unit != null) return source(id);
    return _group(id, _ownPath(group.pathKey));
  }

  /// Like [ChannelVariant.route], for a whole group.
  static List<String> routeOf(GroupNode g) {
    final target = group(g);
    return [
      ...?g.allChannels.firstOrNull?.primary.routeGroups.skipWhile(
        (t) => t != target,
      ),
    ];
  }

  static String _group(String source, String path) => 'g:$source/$path';

  /// Without the playlist's segment, which is only there if there is more than
  /// one.
  static String _ownPath(String pathKey) {
    if (!pathKey.startsWith(GroupNode.unitKeyPrefix)) return pathKey;
    final i = pathKey.indexOf(GroupNode.pathKeySeparator);
    return i < 0 ? '' : pathKey.substring(i + 1);
  }

  /// From group [pathKey] upwards, up to the playlist.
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

/// A playlist entry seen as a variant of a channel. The origin (source and M3U
/// entry) always stays traced.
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

  /// Attributes of `#EXTM3U`: default values of the whole playlist (for
  /// catch-up).
  final Map<String, String> playlistDefaults;

  /// Original entry: the editor's (surgical) edits go through here.
  final M3uEntry entry;
  final VariantKey key;

  /// Global position: source priority, then order in the playlist.
  final int order;

  /// Key of the normalised name (visual grouping only).
  final String nameKey;

  /// `tvg-id` in lower case, if present.
  final String? tvgId;

  /// Id of the channel in the EPG guide (lower case): the `tvg-id`, or the
  /// match chosen by the user. It **only** affects the guide: it never makes
  /// two channels "the same" for failover.
  final String? epgId;

  /// The user matched this entry to a guide channel by hand.
  final bool epgLinked;
  final bool excludedFromFailover;

  /// Failover class within the node: variants with the same class are certainly
  /// the **same channel** (equal `tvg-id` or user confirmation).
  int failoverClass = -1;

  /// On whose behalf this entry is opened: channel, groups, playlist, most
  /// specific first (for `NetworkOptions.via`).
  List<String> get route => [?routeChannel, ...routeGroups];

  String? routeChannel;

  /// Groups and playlist, shared among the entries of the same group.
  late List<String> routeGroups = [RouteTarget.source(source.id)];

  String get title => entry.title;

  /// Name to show: [title] without the list's marks (`Rai 1 Ⓖ`).
  late final String name = NameMarks.clean(title);

  /// The list says it is only visible from certain countries.
  late final bool geoBlocked = NameMarks.geoBlocked(title);

  /// [name], with what is worth knowing when choosing among variants.
  String get label => geoBlocked ? '$name · bloccato per Paese' : name;

  /// Protection declared in the playlist (`null` = clear channel).
  DrmInfo? get drm => drmOf(entry);

  /// Headers for the stream: the source's User-Agent as a base, then those of
  /// the channel in the playlist (`#EXTVLCOPT`, `|` suffix), which are more
  /// specific and win.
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

/// A channel in the tree, with one or more variants.
class ChannelNode {
  ChannelNode(this.key, this.variants);

  final ChannelKey key;

  /// Variants in playlist order, with those blocked by country at the end; the
  /// preferred one, if chosen, comes first.
  final List<ChannelVariant> variants;

  /// Variant to play first.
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
