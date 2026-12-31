// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';

/// A health check in progress (one at a time), started by hand from the
/// playlist manager. Results are saved to the database in groups, so an
/// interrupted check does not lose the work done.
class HealthRun extends ChangeNotifier {
  HealthRun({
    required this.sourceId,
    required this.variants,
    required this.probe,
    required this.save,
    this.concurrency = 1,
    this.pause = const Duration(milliseconds: 500),
  });

  final String sourceId;
  final List<ChannelVariant> variants;
  final Future<ProbeResult> Function(ChannelVariant v) probe;
  final Future<void> Function(Map<VariantKey, ProbeResult>) save;
  final int concurrency;
  final Duration pause;

  /// Results of this round.
  final results = <VariantKey, ProbeResult>{};
  final _pending = <VariantKey, ProbeResult>{};
  StreamHealthChecker? _checker;

  int done = 0;
  int get total => variants.length;
  bool running = false;
  bool stopped = false;

  /// Results are saved every this many checks.
  static const saveEvery = 10;

  Future<void> start() async {
    if (running) return;
    running = true;
    notifyListeners();
    final checker = _checker = StreamHealthChecker(
      probe: probe,
      concurrency: concurrency,
      pause: pause,
    );
    try {
      await for (final p in checker.run(variants)) {
        results[p.key] = p.result;
        _pending[p.key] = p.result;
        done = p.done;
        if (_pending.length >= saveEvery) await _flush();
        notifyListeners();
      }
    } finally {
      await _flush();
      running = false;
      notifyListeners();
    }
  }

  /// Stops the check (requests already sent run to completion).
  void stop() {
    stopped = true;
    _checker?.cancel();
    notifyListeners();
  }

  Future<void> _flush() async {
    if (_pending.isEmpty) return;
    final batch = Map.of(_pending);
    _pending.clear();
    await save(batch);
  }
}
