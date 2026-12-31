// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'filter.dart';
import 'model.dart';
import 'normalize.dart';
import 'source_rules.dart';

/// User rules that correct the automatic building of the tree.
class LibraryRules {
  const LibraryRules({
    this.groupSeparators = const ['|', '/', '›'],
    this.normalizer = const NameNormalizer(),
    this.confirmedLinks = const [],
    this.splitVariants = const {},
    this.excludedFromFailover = const {},
    this.preferredVariants = const {},
    this.customOrders = const {},
    this.sourceFilters = const {},
    this.sourceRules = const {},
    this.epgLinks = const {},
  });

  /// Separators that create the group hierarchy.
  final List<String> groupSeparators;
  final NameNormalizer normalizer;

  /// Sets of variants the user has confirmed as the **same channel**:
  /// they are joined in the same node and can fail over to each other.
  final List<Set<VariantKey>> confirmedLinks;

  /// Manual "Separate": these variants always stay in a node of their own.
  final Set<VariantKey> splitVariants;

  /// Variants never used as a failover destination.
  final Set<VariantKey> excludedFromFailover;

  /// Preferred variant per channel: it becomes the first of the node.
  final Map<ChannelKey, VariantKey> preferredVariants;

  /// Custom order of the channels per group (`GroupNode.pathKey`).
  final Map<String, List<ChannelKey>> customOrders;

  /// Partial import per source (id → filter); absent = everything.
  final Map<String, SourceFilter> sourceFilters;

  /// Automatic rules per source (hide, rename, move), applied after the import
  /// filter, in order.
  final Map<String, List<SourceRule>> sourceRules;

  /// Matches chosen by the user between entries and EPG guide channels (guide
  /// only, never failover).
  final Map<VariantKey, String> epgLinks;
}
