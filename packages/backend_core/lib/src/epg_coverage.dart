// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:epg_core/epg_core.dart' show GuideIds;
import 'package:library_core/library_core.dart';

/// Guide state for a playlist entry.
enum CoverageStatus {
  /// The guide is there and covers the next hours.
  covered,

  /// The guide is there but ends soon (it needs updating).
  ending,

  /// The channel is in the guide, but its programmes are over.
  expired,

  /// It has a `tvg-id` that no guide knows.
  unknownId,

  /// Without `tvg-id` (nor a manual match).
  noId;

  bool get hasGuide => this == covered || this == ending;
}

/// Guide channel suggested for an entry (matching by name).
class EpgSuggestion {
  const EpgSuggestion(this.id, this.name, {required this.hasData});

  final String id;
  final String name;

  /// It has programmes from now on.
  final bool hasData;
}

/// A playlist entry with its state in the guide.
class CoverageItem {
  const CoverageItem({
    required this.key,
    required this.title,
    required this.group,
    required this.epgId,
    required this.linked,
    required this.status,
    this.until,
    this.suggestions = const [],
  });

  final VariantKey key;
  final String title;
  final String? group;

  /// Id used for the guide (`tvg-id` or manual match), lower case.
  final String? epgId;
  final bool linked;
  final CoverageStatus status;

  /// End of the last programme in the guide.
  final DateTime? until;
  final List<EpgSuggestion> suggestions;

  /// A single guide channel with the same name and with programmes: the match
  /// is suggested in bulk too ("match the safe suggestions").
  EpgSuggestion? get sureSuggestion =>
      suggestions.length == 1 && suggestions.single.hasData
      ? suggestions.single
      : null;
}

/// EPG coverage of a playlist.
class EpgCoverage {
  const EpgCoverage(this.items, {required this.guideChannels});

  final List<CoverageItem> items;

  /// Channels present in the loaded guides (0 = no guide).
  final int guideChannels;

  int count(CoverageStatus s) => items.where((i) => i.status == s).length;

  /// Share of entries with a guide (0–1).
  double get ratio => items.isEmpty
      ? 0
      : items.where((i) => i.status.hasGuide).length / items.length;

  Iterable<CoverageItem> get sure =>
      items.where((i) => !i.status.hasGuide && i.sureSuggestion != null);
}

/// Guide channel, in a light form: id and names.
typedef GuideChannel = ({String id, List<String> names});

/// Key for matching by name: the name's key without spaces or signs (`Rai 1 HD`
/// → `rai1`, `rai1.it` → `rai1`), in lower case.
String guideNameKey(String s, NameNormalizer n) => n
    .channelKey(s)
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}+]', unicode: true), '');

/// Computes the coverage of the entries [variants] of a playlist.
///
/// [guideEnds]: end of the guide by id (lower case), see `EpgStore.guideEnds`.
/// A guide that ends within [soon] of [now] is "expiring".
EpgCoverage computeEpgCoverage({
  required Iterable<ChannelVariant> variants,
  required Map<String, DateTime> guideEnds,
  required List<GuideChannel> guideChannels,
  required DateTime now,
  NameNormalizer normalizer = const NameNormalizer(),
  Duration soon = const Duration(hours: 12),
}) {
  final byName = <String, Map<String, String>>{};
  final known = <String>{};
  final ids = GuideIds();
  for (final c in guideChannels) {
    final id = c.id.toLowerCase();
    known.add(id);
    ids.add(id);
    final label = c.names.firstOrNull ?? c.id;
    final dot = c.id.indexOf('.');
    for (final n in [...c.names, dot > 0 ? c.id.substring(0, dot) : c.id]) {
      final k = guideNameKey(n, normalizer);
      if (k.isEmpty) continue;
      byName.putIfAbsent(k, () => {})[id] = label;
    }
  }
  bool live(String id) => guideEnds[id]?.isAfter(now) ?? false;

  List<EpgSuggestion> suggest(String title, String? exclude) {
    final hits = byName[guideNameKey(title, normalizer)];
    if (hits == null) return const [];
    final list = [
      for (final MapEntry(key: id, value: name) in hits.entries)
        if (id != exclude) EpgSuggestion(id, name, hasData: live(id)),
    ]..sort((a, b) => (b.hasData ? 1 : 0) - (a.hasData ? 1 : 0));
    return list.take(3).toList();
  }

  final items = <CoverageItem>[];
  for (final v in variants) {
    final id = v.epgId;
    final until = id == null ? null : guideEnds[id];
    final status = switch (id) {
      null => CoverageStatus.noId,
      _ when until == null =>
        ids.find(id) != null
            ? CoverageStatus.expired
            : CoverageStatus.unknownId,
      _ when !until.isAfter(now) => CoverageStatus.expired,
      _ when until.isBefore(now.add(soon)) => CoverageStatus.ending,
      _ => CoverageStatus.covered,
    };
    items.add(
      CoverageItem(
        key: v.key,
        title: v.title,
        group: v.entry.group,
        epgId: id,
        linked: v.epgLinked,
        status: status,
        until: until,
        suggestions: status.hasGuide ? const [] : suggest(v.title, id),
      ),
    );
  }
  return EpgCoverage(items, guideChannels: known.length);
}
