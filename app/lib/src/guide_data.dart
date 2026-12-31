// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:flutter/foundation.dart';
import 'package:storage_core/language.dart';

/// Programmes for the grid guide, read by the databases' isolate in blocks of
/// [blockSize] (aligned to the Unix epoch, hence equal in every time zone) and
/// kept in memory until the guide changes.
///
/// The requests of one frame are collected and leave together: one call per
/// block, with all the channels it takes.
class GuideData extends ChangeNotifier {
  GuideData(this.backend);

  final Backend backend;

  static const blockSize = Duration(hours: 6);

  final _blocks = <(NowNextKey, int), List<EpgProgramme>>{};
  final _wanted = <int, Set<NowNextKey>>{};
  final _loading = <(NowNextKey, int)>{};
  bool _scheduled = false;
  bool _disposed = false;
  var _generation = 0;

  /// Programmes of [key] that overlap [[from], [to]), by start.
  ///
  /// `null` until at least one block of the range has arrived (missing ones are
  /// requested from the isolate and, on arrival, listeners are notified); an
  /// empty list if there are no programmes.
  List<EpgProgramme>? programmes(NowNextKey key, DateTime from, DateTime to) {
    final first = _block(from), last = _block(to.subtract(_tiny));
    var any = false;
    final seen = <DateTime>{};
    final out = <EpgProgramme>[];
    for (var b = first; b <= last; b++) {
      final list = _blocks[(key, b)];
      if (list == null) {
        _want(key, b);
        continue;
      }
      any = true;
      for (final p in list) {
        final stop = p.stop ?? p.start.add(const Duration(minutes: 30));
        // A programme across two blocks appears in both.
        if (p.start.isBefore(to) && stop.isAfter(from) && seen.add(p.start)) {
          out.add(p);
        }
      }
    }
    if (!any) return null;
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }

  /// Forgets everything (guide updated).
  void clear() {
    _generation++;
    _blocks.clear();
    _wanted.clear();
    _loading.clear();
    if (!_disposed) notifyListeners();
  }

  static const _tiny = Duration(milliseconds: 1);

  static int _block(DateTime t) =>
      t.millisecondsSinceEpoch ~/ blockSize.inMilliseconds;

  static DateTime _blockStart(int b) => DateTime.fromMillisecondsSinceEpoch(
    b * blockSize.inMilliseconds,
    isUtc: true,
  );

  void _want(NowNextKey key, int block) {
    if (!_loading.add((key, block))) return;
    _wanted.putIfAbsent(block, () => {}).add(key);
    if (!_scheduled) {
      _scheduled = true;
      scheduleMicrotask(_fetch);
    }
  }

  Future<void> _fetch() async {
    _scheduled = false;
    if (_disposed) return;
    final batch = Map.of(_wanted);
    _wanted.clear();
    final generation = _generation;
    await Future.wait([
      for (final MapEntry(key: block, value: keys) in batch.entries)
        _fetchBlock(block, keys, generation),
    ]);
    if (!_disposed && generation == _generation) notifyListeners();
  }

  Future<void> _fetchBlock(int block, Set<NowNextKey> keys, int gen) async {
    try {
      final start = _blockStart(block);
      final result = await backend.programmes(
        keys,
        start,
        start.add(blockSize),
      );
      if (gen != _generation) return;
      for (final MapEntry(:key, :value) in result.entries) {
        _blocks[(key, block)] = value;
      }
    } on Object catch (e) {
      debugPrint(tr('Guide not available: $e', 'Guida non disponibile: $e'));
      // Block empty until the next guide update: retrying at every redraw would
      // cause an endless round of requests.
      if (gen == _generation) {
        for (final k in keys) {
          _blocks[(k, block)] = const [];
        }
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
