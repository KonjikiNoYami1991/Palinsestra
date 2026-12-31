// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'model.dart';
import 'sort.dart';

/// Channel numbers, to be typed with a keyboard or remote control.
///
/// The rule, the same everywhere:
/// 1. the number given by the user ([own], channel key → number);
/// 2. the playlist's `tvg-chno`; if two channels have the same one, the first
///    in the list on view wins, then the first in the library;
/// 3. the position in the list on view (from 1), but only if no channel in
///    the library has a `tvg-chno`: otherwise whoever has no number stays
///    without one.
class ChannelNumbers {
  const ChannelNumbers([this.own = const {}]);

  final Map<String, int> own;

  /// The user's or the playlist's number (`null` if it has none).
  num? of(ChannelNode c) => own[c.key.value] ?? channelNumber(c);

  /// The channel that answers to [n]: [visible] is the list on view, [all] the
  /// whole library. `null` if there is none.
  ChannelNode? find(
    int n, {
    required List<ChannelNode> visible,
    required Iterable<ChannelNode> all,
  }) {
    if (n <= 0) return null;
    for (final mine in [true, false]) {
      if (mine && !own.containsValue(n)) continue;
      for (final c in visible.followedBy(all)) {
        final given = own[c.key.value];
        if (mine ? given == n : given == null && channelNumber(c) == n) {
          return c;
        }
      }
    }
    final numbered = all.any((c) => channelNumber(c) != null);
    return !numbered && n <= visible.length ? visible[n - 1] : null;
  }
}
