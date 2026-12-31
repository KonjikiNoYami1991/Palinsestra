// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

import 'duplicates.dart';
import 'source.dart';

/// Comparison between two playlists: entries in common and entries of only one
/// or the other. An entry is "in common" only by certain criteria: same address
/// or same `tvg-id` (never by similar name). Each entry is matched at most
/// once.
class PlaylistComparison {
  PlaylistComparison._(this.a, this.b, this.common, this.onlyA, this.onlyB);

  /// Compares [a] with [b].
  factory PlaylistComparison.of(LoadedPlaylist a, LoadedPlaylist b) {
    final ea = a.document.entries;
    final eb = b.document.entries;
    final byUrl = <String, List<int>>{};
    final byId = <String, List<int>>{};
    for (var j = 0; j < eb.length; j++) {
      if (streamUrlKey(eb[j].url) case final u?) {
        byUrl.putIfAbsent(u, () => []).add(j);
      }
      if (eb[j].tvgId?.toLowerCase() case final id?) {
        byId.putIfAbsent(id, () => []).add(j);
      }
    }
    final taken = <int>{};
    int? take(List<int>? candidates) {
      for (final j in candidates ?? const <int>[]) {
        if (taken.add(j)) return j;
      }
      return null;
    }

    final common = <(M3uEntry, M3uEntry)>[];
    final onlyA = <M3uEntry>[];
    final pending = <int>[];
    // First the addresses (more certain), then the `tvg-id`s for the remaining
    // entries.
    final matchOf = List<int?>.filled(ea.length, null);
    for (var i = 0; i < ea.length; i++) {
      final j = take(byUrl[streamUrlKey(ea[i].url)]);
      if (j == null) {
        pending.add(i);
      } else {
        matchOf[i] = j;
      }
    }
    for (final i in pending) {
      matchOf[i] = take(byId[ea[i].tvgId?.toLowerCase()]);
    }
    for (var i = 0; i < ea.length; i++) {
      final j = matchOf[i];
      if (j == null) {
        onlyA.add(ea[i]);
      } else {
        common.add((ea[i], eb[j]));
      }
    }
    final onlyB = [
      for (var j = 0; j < eb.length; j++)
        if (!taken.contains(j)) eb[j],
    ];
    return PlaylistComparison._(a.source, b.source, common, onlyA, onlyB);
  }

  final PlaylistSource a;
  final PlaylistSource b;

  /// Pairs `(entry of a, entry of b)` in the order of [a].
  final List<(M3uEntry, M3uEntry)> common;
  final List<M3uEntry> onlyA;
  final List<M3uEntry> onlyB;

  int get sizeA => common.length + onlyA.length;
  int get sizeB => common.length + onlyB.length;

  /// Share of the smaller list contained in the other (0–1): 1 means that one
  /// of the two is entirely inside the other.
  double get overlap {
    final small = sizeA < sizeB ? sizeA : sizeB;
    return small == 0 ? 0 : common.length / small;
  }

  /// Overall similarity (in common / all distinct entries, 0–1).
  double get similarity {
    final all = sizeA + sizeB - common.length;
    return all == 0 ? 0 : common.length / all;
  }
}

/// "Sister" playlists of [candidate]: those with which it shares at least
/// [threshold] of the smaller list (e.g. the same list with a few channels of
/// difference). Most similar first.
List<PlaylistComparison> findSisters(
  LoadedPlaylist candidate,
  Iterable<LoadedPlaylist> others, {
  double threshold = 0.8,
}) {
  final result = [
    for (final o in others)
      if (o.source.id != candidate.source.id)
        PlaylistComparison.of(candidate, o),
  ].where((c) => c.common.isNotEmpty && c.overlap >= threshold).toList();
  result.sort((x, y) {
    final s = y.similarity.compareTo(x.similarity);
    return s != 0 ? s : y.overlap.compareTo(x.overlap);
  });
  return result;
}
