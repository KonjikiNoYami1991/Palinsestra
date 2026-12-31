// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'model.dart';
import 'normalize.dart';

/// Sorting of the channel view. The default always remains the playlist order:
/// the others are used only if the user chooses them, and change neither the
/// playlist nor the saved custom order.
enum ChannelSort {
  /// Playlist order (or custom, if saved).
  playlist,

  /// Alphabetical, ignoring case and accents, with numbers in natural order
  /// (`Rai 2` before `Rai 10`).
  name,

  /// By channel number (`tvg-chno`); whoever has none goes to the end.
  number,
}

/// Sorts [channels] according to [sort]. The sort is **stable**: on a tie the
/// starting order stays (that of the playlist).
List<ChannelNode> sortChannels(
  Iterable<ChannelNode> channels,
  ChannelSort sort, {
  NameNormalizer normalizer = const NameNormalizer(),
  num? Function(ChannelNode c) numberOf = channelNumber,
}) {
  final list = channels.toList();
  switch (sort) {
    case ChannelSort.playlist:
      return list;
    case ChannelSort.name:
      final keys = {
        for (final c in list) c: _nameParts(normalizer.fold(c.name).trim()),
      };
      return _stableSort(list, (a, b) => _compareParts(keys[a]!, keys[b]!));
    case ChannelSort.number:
      final nums = {for (final c in list) c: numberOf(c)};
      return _stableSort(list, (a, b) {
        final x = nums[a], y = nums[b];
        if (x == null || y == null) {
          return x == null ? (y == null ? 0 : 1) : -1;
        }
        return x.compareTo(y);
      });
  }
}

/// Channel number: the `tvg-chno` of the first variant with a valid one
/// (decimal too, e.g. `5.1`). `null` if none has it. The numbers given by the
/// user live in the app: whoever knows them passes its own `numberOf`.
num? channelNumber(ChannelNode c) {
  for (final v in c.variants) {
    final raw = v.entry.tvgChno?.trim();
    if (raw == null) continue;
    final n = num.tryParse(raw.replaceAll(',', '.'));
    if (n != null && n.isFinite) return n;
  }
  return null;
}

List<ChannelNode> _stableSort(
  List<ChannelNode> list,
  int Function(ChannelNode, ChannelNode) compare,
) {
  final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
  indexed.sort((a, b) {
    final c = compare(a.$2, b.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final (_, c) in indexed) c];
}

final _parts = RegExp(r'\d+|\D+');

/// Name split into pieces of digits (compared as numbers) and of text.
List<Object> _nameParts(String name) => [
  for (final m in _parts.allMatches(name))
    if (m[0]!.codeUnitAt(0) >= 0x30 && m[0]!.codeUnitAt(0) <= 0x39)
      BigInt.parse(m[0]!)
    else
      m[0]!,
];

int _compareParts(List<Object> a, List<Object> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    final x = a[i], y = b[i];
    final int c;
    if (x is BigInt && y is BigInt) {
      c = x.compareTo(y);
    } else if (x is BigInt) {
      c = -1; // digits before letters
    } else if (y is BigInt) {
      c = 1;
    } else {
      c = (x as String).compareTo(y as String);
    }
    if (c != 0) return c;
  }
  return a.length.compareTo(b.length);
}
