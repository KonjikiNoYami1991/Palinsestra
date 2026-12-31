// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'model.dart';
import 'normalize.dart';

/// Which order "All" is shown in within a playlist.
enum AllOrder {
  /// TV numbers: a country or region has been chosen for the playlist.
  lcn,

  /// No LCN chosen: the playlist's numbers and those given by hand.
  number,

  /// No channel has a number: playlist order stays.
  list,
}

/// "All": the channels of a playlist, each only once, by number; whoever has no
/// number stays at the end, in playlist order.
///
/// [numbered] says who has a number that counts: in LCN order a `tvg-chno` that
/// is not an LCN is not enough. Each element of the result is the set of
/// occurrences of the same channel in different groups (usually just one): they
/// are joined with [JoinedChannel].
///
/// Same rules as `everyChannel` in `tv/webos/service/view.js`.
List<List<T>> allInOrder<T>(
  Iterable<T> channels, {
  required ChannelNode Function(T c) node,
  required num? Function(ChannelNode c) numberOf,
  bool Function(ChannelNode c)? numbered,
  NameNormalizer normalizer = const NameNormalizer(),
}) {
  final byKey = <String, List<List<T>>>{};
  final all = <List<T>>[];
  for (final c in channels) {
    final n = node(c);
    final same = byKey[n.key.value] ??= [];
    // The same `tvg-id` on different names is a mistake in the list: they are
    // different channels, as in `LibraryBuilder`.
    final found = same.isEmpty
        ? null
        : same
              .where((s) => _sameName(node(s.first), n, normalizer))
              .firstOrNull;
    if (found != null) {
      found.add(c);
    } else {
      final fresh = [c];
      same.add(fresh);
      all.add(fresh);
    }
  }
  final first = <(num, int, List<T>)>[];
  final rest = <List<T>>[];
  for (final (i, c) in all.indexed) {
    final n = node(c.first);
    final number = numbered?.call(n) ?? true ? numberOf(n) : null;
    if (number == null) {
      rest.add(c);
    } else {
      first.add((number, i, c));
    }
  }
  first.sort((a, b) {
    final c = a.$1.compareTo(b.$1);
    return c != 0 ? c : a.$2.compareTo(b.$2);
  });
  return [for (final (_, _, c) in first) c, ...rest];
}

bool _sameName(ChannelNode a, ChannelNode b, NameNormalizer norm) =>
    a.primary.nameKey == b.primary.nameKey ||
    norm.identityKey(a.name) == norm.identityKey(b.name);

/// The same channel taken from several groups, with everyone's variants.
class JoinedChannel extends ChannelNode {
  JoinedChannel(this.parts)
    : super(parts.first.key, [
        for (final blocked in [false, true])
          for (final p in parts)
            for (final v in p.variants)
              if (v.geoBlocked == blocked) v,
      ]);

  final List<ChannelNode> parts;

  /// Failover classes hold within a group: between different groups only the
  /// same `tvg-id` gives certainty.
  @override
  List<ChannelVariant> failoverCandidates(ChannelVariant current) {
    final own = parts.where((p) => p.variants.contains(current)).firstOrNull;
    final safe = {...?own?.failoverCandidates(current)};
    return [
      for (final v in variants)
        if (safe.contains(v) ||
            (own != null &&
                current.tvgId != null &&
                v.tvgId == current.tvgId &&
                !v.excludedFromFailover &&
                !own.variants.contains(v)))
          v,
    ];
  }
}
