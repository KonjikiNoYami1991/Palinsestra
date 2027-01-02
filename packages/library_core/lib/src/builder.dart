// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'filter.dart';
import 'model.dart';
import 'normalize.dart';
import 'rules.dart';
import 'source.dart';
import 'source_rules.dart';

/// Builds the [ChannelLibrary] from the playlists already read.
///
/// Principles:
/// - **playlist order**: sources by priority (then list order), and within each
///   source the order of its entries; groups, channels and variants appear in
///   the order of their first appearance. Never reorder;
/// - **separate playlists**: every source has its own groups and channels; if
///   there is more than one unit, each becomes a top-level group with the
///   playlist's name. To mix several playlists you create a derived playlist
///   (`derived.dart`): it is a source like the others;
/// - within a unit, groups with the same name are merged;
/// - in the same group, entries of the same channel become one node: same
///   `tvg-id`, or same normalised name if the `tvg-id`s do not conflict, or
///   confirmation by the user;
/// - the same channel in different groups stays in each (same key).
class LibraryBuilder {
  const LibraryBuilder([this.rules = const LibraryRules()]);

  final LibraryRules rules;

  ChannelLibrary build(List<LoadedPlaylist> playlists) {
    final norm = rules.normalizer;
    final root = GroupNode('', '', const [], '');
    final buckets = <GroupNode, List<ChannelVariant>>{root: []};

    final ordered =
        [for (var i = 0; i < playlists.length; i++) (i, playlists[i])]
          ..sort((a, b) {
            final p = a.$2.source.priority.compareTo(b.$2.source.priority);
            return p != 0 ? p : a.$1.compareTo(b.$1);
          });

    // Units (single source or union chosen by the user) in order of priority;
    // with several units each has its own top-level group.
    final unitNames = <String, List<String>>{};
    for (final (_, pl) in ordered) {
      if (!pl.source.enabled) continue;
      unitNames.putIfAbsent(pl.source.id, () => []).add(pl.source.name);
    }
    final unitRoots = <String, GroupNode>{};
    if (unitNames.length > 1) {
      final used = <String, int>{};
      for (final MapEntry(key: unit, value: names) in unitNames.entries) {
        var name = names.join(' + ');
        final n = used[name] = (used[name] ?? 0) + 1;
        if (n > 1) name = '$name ($n)';
        final key = '${GroupNode.unitKeyPrefix}$unit';
        final g = GroupNode(name, key, [name], key, unit: unit);
        root.groups.add(g);
        buckets[g] = [];
        unitRoots[unit] = g;
      }
    }

    // Subgroups by key: with thousands of groups the list is not scanned.
    final children = <GroupNode, Map<String, GroupNode>>{};
    var order = 0;
    for (final (_, pl) in ordered) {
      if (!pl.source.enabled) continue;
      final top = unitRoots[pl.source.id] ?? root;
      final seen = <String, int>{};
      final filter = rules.sourceFilters[pl.source.id] ?? SourceFilter.none;
      final auto = rules.sourceRules[pl.source.id] ?? const <SourceRule>[];
      final defaults = pl.document.headerAttributes;
      // The same few groups come back at every entry: each is worked out once.
      final out = <String?, bool>{};
      final nodes = <String?, GroupNode>{};
      for (final entry in pl.document.entries) {
        final title = entry.title;
        final ordinal = seen[title] ?? 0;
        seen[title] = ordinal + 1;
        final key = VariantKey(pl.source.id, title, ordinal);
        var group = entry.group;
        if (!filter.isEmpty &&
            (filter.excludedVariants.contains(key) ||
                (out[group] ??= filter.excludesGroup(groupPathKeyOf(group))))) {
          continue;
        }
        if (auto.isNotEmpty) {
          final result = applyRules(auto, entry);
          if (result.hidden) continue;
          group = result.group;
        }
        final variant = ChannelVariant(
          source: pl.source,
          entry: entry,
          key: key,
          order: order++,
          nameKey: norm.channelKey(title),
          excludedFromFailover: rules.excludedFromFailover.contains(key),
          epgIdOverride: rules.epgLinks[key],
          playlistDefaults: defaults,
        );
        if (nodes[group] case final known?) {
          buckets[known]!.add(variant);
          continue;
        }
        var g = top;
        for (final seg in splitGroupPathFor(group)) {
          final k = norm.groupKey(seg);
          var child = (children[g] ??= {for (final c in g.groups) c.key: c})[k];
          if (child == null) {
            child = GroupNode(seg, k, [
              ...g.path,
              seg,
            ], g.isRoot ? k : '${g.pathKey}${GroupNode.pathKeySeparator}$k');
            g.groups.add(child);
            children[g]![k] = child;
            buckets[child] = [];
          }
          g = child;
        }
        nodes[group] = g;
        buckets[g]!.add(variant);
      }
    }

    for (final MapEntry(key: group, value: variants) in buckets.entries) {
      final nodes = _groupVariants(variants);
      final chains = <String, List<String>>{};
      for (final n in nodes) {
        for (final v in n.variants) {
          v
            ..routeChannel = RouteTarget.channel(n.key)
            ..routeGroups = chains[v.source.id] ??= RouteTarget.chain(
              v.source.id,
              group.pathKey,
            );
        }
      }
      final saved =
          rules.customOrders[group.pathKey] ??
          rules.customOrders[_legacyOrderKey(group.pathKey, unitNames.keys)];
      group.channels.addAll(
        saved == null ? nodes : applyCustomOrder(nodes, saved),
      );
    }
    // Playlist waiting for a choice or excluded entirely: no empty folder.
    root.groups.removeWhere(
      (g) => g.unit != null && g.groups.isEmpty && g.channels.isEmpty,
    );
    return ChannelLibrary(
      root,
      norm,
      unitNames.length == 1 ? unitNames.keys.first : null,
    );
  }

  /// Orders saved when the units were different (a single playlist ↔ several
  /// playlists): same key with or without the unit's prefix.
  static String _legacyOrderKey(String pathKey, Iterable<String> units) =>
      pathKey.startsWith(GroupNode.unitKeyPrefix)
      ? GroupNode.ownPath(pathKey)
      : units.length == 1
      ? GroupNode.inUnit(units.first, pathKey)
      : pathKey;

  List<String> splitGroupPathFor(String? raw) =>
      splitGroupPath(raw, rules.groupSeparators);

  /// `GroupNode.pathKey` of the group an entry with `group-title` [raw] ends up
  /// in (the root has an empty key).
  String groupPathKeyOf(String? raw) =>
      splitGroupPathFor(raw)
          .map(rules.normalizer.groupKey)
          .join(GroupNode.pathKeySeparator);

  /// Joins a group's variants into nodes (in order of first appearance).
  List<ChannelNode> _groupVariants(List<ChannelVariant> vs) {
    final uf = _UnionFind(vs.length, [for (final v in vs) v.tvgId]);
    final split = [for (final v in vs) rules.splitVariants.contains(v.key)];
    final byId = <String, int>{};
    final byName = <String, int>{};
    for (var i = 0; i < vs.length; i++) {
      if (split[i]) continue;
      final id = vs[i].tvgId;
      if (id != null) {
        // The same id on different names (`Sports 1` and `Sports 2`) is a
        // mistake in the list: they are different channels.
        final same = '$id\n${rules.normalizer.identityKey(vs[i].title)}';
        final j = byId[same];
        if (j == null) {
          byId[same] = i;
        } else {
          uf.union(i, j, force: true);
        }
      }
      final j = byName[vs[i].nameKey];
      if (j == null) {
        byName[vs[i].nameKey] = i;
      } else {
        // Same name but different `tvg-id`s = different channels (e.g. regional
        // ones).
        uf.union(i, j);
      }
    }
    _applyLinks(vs, uf, (i) => !split[i]);

    final members = <int, List<ChannelVariant>>{};
    for (var i = 0; i < vs.length; i++) {
      members.putIfAbsent(uf.find(i), () => []).add(vs[i]);
    }
    final ids = <String>{};
    return [for (final list in members.values) _makeNode(list, ids)];
  }

  /// [ids]: `tvg-id`s already used as a key in the group; the second channel
  /// with the same id is recognised by its name.
  ChannelNode _makeNode(List<ChannelVariant> vs, Set<String> ids) {
    final first = vs.first;
    final ChannelKey key;
    if (vs.length == 1 && rules.splitVariants.contains(first.key)) {
      key = ChannelKey.variant(first.key);
    } else {
      final id = vs.map((v) => v.tvgId).nonNulls.firstOrNull;
      key = id != null && ids.add(id)
          ? ChannelKey.tvgId(id)
          : ChannelKey.name(first.nameKey, first.source.id);
    }
    // First the variants that can be watched from anywhere.
    if (vs.length > 1 && vs.any((v) => v.geoBlocked)) {
      vs = [
        ...vs.where((v) => !v.geoBlocked),
        ...vs.where((v) => v.geoBlocked),
      ];
    }
    final preferred = rules.preferredVariants[key];
    var chosen = false;
    if (preferred != null) {
      final i = vs.indexWhere((v) => v.key == preferred);
      chosen = i >= 0;
      if (i > 0) vs.insert(0, vs.removeAt(i));
    }
    // Failover classes: only equal `tvg-id` or confirmation by the user.
    final uf = _UnionFind(vs.length, const []);
    final byId = <String, int>{};
    for (var i = 0; i < vs.length; i++) {
      final id = vs[i].tvgId;
      if (id == null) continue;
      final j = byId.putIfAbsent(id, () => i);
      if (j != i) uf.union(i, j, force: true);
    }
    _applyLinks(vs, uf, (_) => true);
    for (var i = 0; i < vs.length; i++) {
      vs[i].failoverClass = uf.find(i);
    }
    return ChannelNode(key, vs, chosen: chosen);
  }

  void _applyLinks(
    List<ChannelVariant> vs,
    _UnionFind uf,
    bool Function(int) allowed,
  ) {
    for (final link in rules.confirmedLinks) {
      int? first;
      for (var i = 0; i < vs.length; i++) {
        if (!allowed(i) || !link.contains(vs[i].key)) continue;
        if (first == null) {
          first = i;
        } else {
          uf.union(i, first, force: true);
        }
      }
    }
  }
}

/// Applies a saved custom order ([saved], channel keys) to a group's nodes in
/// playlist order ([nodes]).
///
/// The channels present in [saved] follow that order; new ones (that appeared
/// after saving) are inserted right after the channel that precedes them in the
/// playlist, that is near their original "neighbours", and not at the end.
/// Saved keys of channels that disappeared are ignored (and count again if the
/// channel reappears).
List<ChannelNode> applyCustomOrder(
  List<ChannelNode> nodes,
  List<ChannelKey> saved,
) {
  final byKey = <ChannelKey, List<ChannelNode>>{};
  for (final n in nodes) {
    byKey.putIfAbsent(n.key, () => []).add(n);
  }
  // Every channel with a place, and the new ones that follow it in the playlist.
  final placed = Map<ChannelNode, List<ChannelNode>>.identity();
  for (final k in saved) {
    final queue = byKey[k];
    if (queue == null || queue.isEmpty) continue;
    placed[queue.removeAt(0)] = [];
  }
  final head = <ChannelNode>[]; // new channels at the top go to the top
  var near = head;
  for (final n in nodes) {
    if (placed[n] case final own?) {
      near = own;
    } else {
      near.add(n);
    }
  }
  return [
    ...head,
    for (final MapEntry(key: n, value: followers) in placed.entries) ...[
      n,
      ...followers,
    ],
  ];
}

/// Union-find that keeps track of the `tvg-id`s of each set, to refuse
/// (unforced) unions between channels with different `tvg-id`s.
class _UnionFind {
  _UnionFind(int n, List<String?> ids)
    : _parent = List.generate(n, (i) => i),
      _ids = List.generate(
        n,
        (i) => {if (i < ids.length && ids[i] != null) ids[i]!},
      );

  final List<int> _parent;
  final List<Set<String>> _ids;

  int find(int i) {
    while (_parent[i] != i) {
      _parent[i] = _parent[_parent[i]];
      i = _parent[i];
    }
    return i;
  }

  /// Joins; the root remains the one with the lower index (first appearance).
  bool union(int a, int b, {bool force = false}) {
    var ra = find(a), rb = find(b);
    if (ra == rb) return true;
    final merged = {..._ids[ra], ..._ids[rb]};
    if (!force && merged.length > 1) return false;
    if (rb > ra) (ra, rb) = (rb, ra);
    _parent[ra] = rb;
    _ids[rb] = merged;
    return true;
  }
}
