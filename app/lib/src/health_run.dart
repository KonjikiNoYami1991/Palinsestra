// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';

/// Un controllo di salute in corso (uno alla volta), avviato a mano dal
/// gestore delle playlist. Gli esiti si salvano a gruppi nell'archivio,
/// così un controllo interrotto non perde il lavoro fatto.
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

  /// Esiti di questo giro.
  final results = <VariantKey, ProbeResult>{};
  final _pending = <VariantKey, ProbeResult>{};
  StreamHealthChecker? _checker;

  int done = 0;
  int get total => variants.length;
  bool running = false;
  bool stopped = false;

  /// Esiti salvati ogni tanti controlli.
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

  /// Ferma il controllo (le richieste già partite finiscono).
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
