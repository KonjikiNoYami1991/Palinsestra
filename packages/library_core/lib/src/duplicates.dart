// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'country.dart';
import 'model.dart';
import 'normalize.dart';

/// Why a set of entries is considered a duplicate.
enum DuplicateReason {
  /// Same stream address: certainly the same thing.
  sameUrl,

  /// Same `tvg-id` and name that says the same thing, in different groups:
  /// certainly the same channel.
  sameTvgId,

  /// Same normalised name, without a `tvg-id` to confirm it: **only a
  /// suggestion**, never to be merged without the user's confirmation.
  similarName;

  /// For the single set see [DuplicateSet.isCertain].
  bool get isCertain => this != similarName;
}

/// An entry of the library with the group it is in.
class DuplicateMember {
  const DuplicateMember(this.group, this.node, this.variant);

  final GroupNode group;
  final ChannelNode node;
  final ChannelVariant variant;

  VariantKey get key => variant.key;

  @override
  String toString() => 'DuplicateMember(${group.pathKey}: ${variant.title})';
}

/// A set of duplicate entries. The first is the one to keep (playlist order:
/// source with the highest priority, then first appearance).
class DuplicateSet {
  DuplicateSet(this.reason, this.members, {bool sameNames = true})
    : isCertain = reason.isCertain && sameNames;

  /// Certain duplicates can be hidden in bulk; the others only one set at a
  /// time. The same address under different names (a regional edition that now
  /// carries the national one, a `+1`) is for the user to judge.
  final bool isCertain;

  final DuplicateReason reason;
  final List<DuplicateMember> members;

  DuplicateMember get keep => members.first;

  /// The entries "Hide duplicates" would remove. For `tvg-id` and name the
  /// channel is removed in the other groups, not the variants of the kept node
  /// (failover needs them); for address those too.
  Iterable<DuplicateMember> get extras => reason == DuplicateReason.sameUrl
      ? members.skip(1)
      : members.where((m) => !identical(m.node, keep.node));

  /// Stable identity (to remember "keep separate"): it changes if the entries
  /// involved change, so a new duplicate is suggested again.
  String get id {
    final keys = [
      for (final m in members)
        '${m.key.sourceId}\u001f${m.key.title}\u001f${m.key.ordinal}',
    ]..sort();
    return '${reason.name}\u001e${keys.join('\u001e')}';
  }

  @override
  String toString() =>
      'DuplicateSet(${reason.name}, ${members.length} entries)';
}

/// Finds the library's duplicates, from the most to the least certain.
///
/// Each entry appears in at most one set (that of the most certain reason).
/// Variants already joined in a node by `tvg-id` or name are **not** duplicates
/// (failover needs them), unless they point to the same address. [dismissed]
/// are the [DuplicateSet.id]s the user has decided to keep.
List<DuplicateSet> findDuplicates(
  ChannelLibrary library, {
  Set<String> dismissed = const {},
  NameNormalizer names = const NameNormalizer(),
}) {
  final all = <DuplicateMember>[];
  void walk(GroupNode g) {
    for (final n in g.channels) {
      for (final v in n.variants) {
        all.add(DuplicateMember(g, n, v));
      }
    }
    g.groups.forEach(walk);
  }

  walk(library.root);
  all.sort((a, b) => a.variant.order.compareTo(b.variant.order));

  final used = <VariantKey>{};
  final result = <DuplicateSet>[];

  void collect(
    DuplicateReason reason,
    String? Function(DuplicateMember) keyOf, {
    bool Function(List<DuplicateMember>)? accept,
  }) {
    final buckets = <String, List<DuplicateMember>>{};
    for (final m in all) {
      if (used.contains(m.key)) continue;
      final k = keyOf(m);
      if (k != null) buckets.putIfAbsent(k, () => []).add(m);
    }
    for (final members in buckets.values) {
      if (members.length < 2) continue;
      if (accept != null && !accept(members)) continue;
      final set = DuplicateSet(
        reason,
        members,
        sameNames:
            members
                .map((m) => names.identityKey(m.variant.title))
                .toSet()
                .length ==
            1,
      );
      // Even if "kept separate", they are not suggested again for a weaker
      // reason: the user has already seen them.
      used.addAll(members.map((m) => m.key));
      if (!dismissed.contains(set.id)) result.add(set);
    }
  }

  collect(DuplicateReason.sameUrl, (m) => streamUrlKey(m.variant.entry.url));
  collect(
    DuplicateReason.sameTvgId,
    // Many lists repeat an id on regional editions and `+1`: those are other
    // channels.
    (m) => m.variant.tvgId == null
        ? null
        : '${m.variant.tvgId}\u0000${names.identityKey(m.variant.title)}',
    // Same id in the same node = failover variants, not duplicates.
    accept: (ms) => ms.map((m) => m.node).toSet().length > 1,
  );
  collect(
    DuplicateReason.similarName,
    (m) => m.variant.nameKey.isEmpty ? null : m.variant.nameKey,
    accept: (ms) {
      if (ms.map((m) => m.node).toSet().length < 2) return false;
      // Different `tvg-id`s = different channels (e.g. regional ones): no
      // suggestion.
      final ids = {for (final m in ms) ?m.variant.tvgId};
      return ids.length < 2;
    },
  );
  return result;
}

/// Whether two entries, of different playlists or groups too, are the same
/// channel. Same rule as `LibraryBuilder` within a group: the name must say the
/// same thing, and the `tvg-id`s, where there are both, must agree; the same id
/// alone is not enough. Each playlist writes the ids in its own way (`Rai1.it`,
/// `rai 1`), so here they are compared as names. Regional editions, `+1` and
/// channels of different countries stay separate.
///
/// [homeOf]: country of the channels of a playlist that do not say their own.
/// With it, when only one of the two countries is known they are not the same.
bool sameChannel(
  ChannelVariant a,
  ChannelVariant b, {
  NameNormalizer names = const NameNormalizer(),
  String? Function(ChannelVariant v)? homeOf,
}) {
  if (names.identityKey(a.title) != names.identityKey(b.title)) return false;
  final last = RegExp(r'\.([a-z]{2})(?:@.*)?$');
  Set<String> countries(ChannelVariant v) {
    var own = countriesOf(v);
    if (own.isEmpty) {
      // Also a country the app has no name for.
      final code = last.firstMatch(v.tvgId ?? '')?[1];
      own = {
        if (code != null && code != 'tv' && code != 'hd' && code != 'sd') code,
      };
    }
    if (own.isEmpty) own = {?homeOf?.call(v)};
    // They share the channels of Italy.
    return {for (final c in own) c == 'sm' || c == 'va' ? 'it' : c};
  }

  final x = countries(a), y = countries(b);
  if (homeOf != null && x.isEmpty != y.isEmpty) return false;
  if (x.isNotEmpty && y.isNotEmpty && x.intersection(y).isEmpty) return false;
  final i = a.tvgId ?? '', j = b.tvgId ?? '';
  if (i.isEmpty || j.isEmpty) return a.nameKey == b.nameKey;
  if (i == j) return true;
  String bare(String id) =>
      id.replaceFirst(last, '').split('@').first.replaceAll('.', ' ');
  String joined(String name) => names.channelKey(name).replaceAll(' ', '');
  // `Super Tv` is not `Super!`, nor `Italia 2 Tv` `Italia 2`: with different
  // ids the words that usually say nothing count.
  return names.identityKey(bare(i)) == names.identityKey(bare(j)) &&
      (joined(bare(i)) == joined(bare(j)) ||
          joined(a.title) == joined(b.title));
}

/// Comparable address: without spaces and fragment, scheme and host in lower
/// case (the path may be case-sensitive).
String? streamUrlKey(String s) {
  if (s.isEmpty) return null;
  final uri = Uri.tryParse(s);
  if (uri == null || !uri.hasScheme) return s;
  return uri.removeFragment().replace(host: uri.host.toLowerCase()).toString();
}
