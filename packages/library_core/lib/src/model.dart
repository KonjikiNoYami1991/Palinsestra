// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/language.dart';

import 'drm.dart';
import 'marks.dart';
import 'normalize.dart';
import 'protection.dart';
import 'official.dart';
import 'source.dart';
import 'wltv.dart';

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
    return _group(id, GroupNode.ownPath(group.pathKey));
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

  /// From group [pathKey] upwards, up to the playlist.
  static List<String> chain(String source, String pathKey) {
    var path = GroupNode.ownPath(pathKey);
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

  /// What the logos found outside the playlist are kept by: playlists repeat an
  /// id on other channels.
  String get logoKey => '${epgId ?? ''}\n$name';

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
  String get label => geoBlocked
      ? tr('$name · blocked by country', '$name · bloccato per Paese')
      : name;

  /// Protection declared in the playlist (`null` = clear channel).
  DrmInfo? get drm => drmOf(entry);

  /// What is known about its protection, also when the playlist does not
  /// declare it: from past openings, or from the Palinsestra server.
  Protection get protection => drm != null
      ? Protection.protected
      : isWltvUrl(entry.streamUrl)
      ? ProtectionMemory.current.of(entry.streamUrl)
      : switch (Protection.fromCode(entry.attribute(Protection.attribute))) {
          Protection.maybe
              when ProtectionMemory.current.provenFree(entry.streamUrl) =>
            Protection.free,
          final known => known,
        };

  /// It is playing and no licence was needed: for the channels marked “perhaps”
  /// by a Palinsestra server, which are not opened by the component here.
  void playsFreely() {
    if (!isWltvUrl(entry.streamUrl) && protection == Protection.maybe) {
      ProtectionMemory.current.learn(entry.streamUrl, protected: false);
    }
  }

  /// Attribute the Palinsestra server adds to its playlist when it joins several:
  /// the name of the one the channel comes from.
  static const originAttribute = 'x-palinsestra-source';

  /// Playlist the channel comes from, also through a Palinsestra server.
  String get origin => entry.attribute(originAttribute) ?? source.name;

  /// Service whose official player shows it (YouTube, Twitch); `null` = none.
  late final OfficialService? service = OfficialVideo.of(entry.streamUrl)
      ?.service;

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
  ChannelNode(this.key, this.variants, {this.chosen = false});

  final ChannelKey key;

  /// Variants in playlist order, with those blocked by country at the end; the
  /// preferred one, if chosen, comes first.
  final List<ChannelVariant> variants;

  /// The first variant was chosen by the user: nothing else replaces it.
  final bool chosen;

  /// Variant to play first.
  ChannelVariant get primary => variants.first;
  String get name => primary.name;

  /// No free variant: the one to play is blocked by country.
  bool get geoBlocked => primary.geoBlocked;

  /// See [protectionFrom], for the variant played first.
  Protection get protection => protectionFrom(primary);

  /// Protection of the channel starting from variant [v]: with a free version
  /// of the **same** channel it is not protected.
  Protection protectionFrom(ChannelVariant v) => [
    v,
    ...failoverCandidates(v),
  ].map((v) => v.protection).reduce((a, b) => a.index <= b.index ? a : b);

  /// A node with a single variant is shown flat, without sub-levels.
  bool get isFlat => variants.length == 1;

  /// Variants it is safe to switch to if [current] drops, in order.
  ///
  /// Only variants that are certainly the **same channel**: never channels
  /// merely "similar" by name, never outside this node. Empty list = no
  /// failover possible: you stay on the channel and retry (never zapping).
  List<ChannelVariant> failoverCandidates(ChannelVariant current) => [
    for (final v in variants)
      if (!identical(v, current) &&
          !v.excludedFromFailover &&
          v.failoverClass == current.failoverClass)
        v,
  ];

  /// With data saving, the variant to play first: the best one within [max]
  /// lines or else the lightest, judging by the names. Never a heavier one than
  /// [primary], nor one that could be another channel, or cannot be watched as
  /// easily. Without a mark in the name it is usually the SD one. [max] 0 = the
  /// lightest.
  ChannelVariant lightest(int max) {
    if (chosen) return primary;
    int level(ChannelVariant v) => declaredHeight(v.name) ?? 600;
    final first = primary, top = level(first);
    final able = [
      first,
      for (final v in failoverCandidates(first))
        if (level(v) < top &&
            (!v.geoBlocked || first.geoBlocked) &&
            v.protection.index <= first.protection.index)
          v,
    ];
    final within = [
      for (final v in able)
        if (max > 0 && level(v) <= max) v,
    ];
    return within.isEmpty
        ? able.reduce((a, b) => level(b) < level(a) ? b : a)
        : within.reduce((a, b) => level(b) > level(a) ? b : a);
  }

  @override
  String toString() => 'ChannelNode($name, ${variants.length} variants)';
}

/// A group in the tree (the root has an empty name).
class GroupNode {
  GroupNode(this.name, this.key, this.path, this.pathKey, {this.unit});

  /// Prefix of the key of "playlist" groups (see [unit]).
  static const unitKeyPrefix = '@';

  /// If this group is a playlist (or a set of merged playlists) placed at the
  /// top level because the sources stay separate: its id (the source's id, or
  /// `m<n>` for a union). `null` otherwise.
  final String? unit;

  /// Separator of the segments in [pathKey] (it does not appear in real names).
  static const pathKeySeparator = '\u001f';

  /// Name shown: that of the first appearance.
  final String name;

  /// Normalised key: groups with the same key are merged.
  final String key;

  /// Full path of the names, root excluded.
  final List<String> path;

  /// Stable key of the path (normalised keys of the segments joined by
  /// [pathKeySeparator]; the root has an empty key). Used to save the group's
  /// custom order.
  final String pathKey;
  final List<GroupNode> groups = [];
  final List<ChannelNode> channels = [];

  bool get isRoot => path.isEmpty;

  /// A [pathKey] without the playlist's segment, which is only there if there
  /// is more than one.
  static String ownPath(String pathKey) {
    if (!pathKey.startsWith(unitKeyPrefix)) return pathKey;
    final i = pathKey.indexOf(pathKeySeparator);
    return i < 0 ? '' : pathKey.substring(i + 1);
  }

  /// The opposite: [own] inside playlist [unit], which has its own folder.
  static String inUnit(String unit, String own) => own.isEmpty
      ? '$unitKeyPrefix$unit'
      : '$unitKeyPrefix$unit$pathKeySeparator$own';

  /// All the groups below this one.
  Iterable<GroupNode> get allGroups sync* {
    for (final g in groups) {
      yield g;
      yield* g.allGroups;
    }
  }

  /// All the channels of this group and its subgroups, in order.
  Iterable<ChannelNode> get allChannels sync* {
    yield* channels;
    for (final g in groups) {
      yield* g.allChannels;
    }
  }

  @override
  String toString() => 'GroupNode(${path.join(' › ')})';
}

/// The finished library: tree of groups with the channels.
class ChannelLibrary {
  ChannelLibrary(
    this.root, [
    this.normalizer = const NameNormalizer(),
    this.only,
  ]);

  final GroupNode root;
  final NameNormalizer normalizer;

  /// Id of the playlist when there is a single one: its groups are right under
  /// the root. `null` = none, or several (see [GroupNode.unit]).
  final String? only;

  Iterable<ChannelNode> get allChannels => root.allChannels;

  /// All the nodes with this key (the same channel can appear in several
  /// groups: each group has its own node, with the same key).
  List<ChannelNode> findAll(ChannelKey key) =>
      allChannels.where((c) => c.key == key).toList();

  /// The group at the given path (compared ignoring case/spaces).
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
