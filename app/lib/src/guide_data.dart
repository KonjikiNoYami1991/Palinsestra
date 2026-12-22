// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:flutter/foundation.dart';

/// Programmi per la guida a griglia, letti dall'isolate degli archivi a
/// blocchi di [blockSize] (allineati all'epoca Unix, quindi uguali in ogni
/// fuso) e tenuti in memoria finché la guida non cambia.
///
/// Le richieste di un fotogramma si raccolgono e partono insieme: una
/// chiamata per blocco, con tutti i canali che servono.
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

  /// Programmi di [key] che si sovrappongono a [[from], [to]), per inizio.
  ///
  /// `null` finché nessun blocco dell'intervallo è arrivato (i mancanti si
  /// chiedono all'isolate e, all'arrivo, si notifica); lista vuota se non
  /// ci sono programmi.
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
        // Un programma a cavallo di due blocchi compare in entrambi.
        if (p.start.isBefore(to) && stop.isAfter(from) && seen.add(p.start)) {
          out.add(p);
        }
      }
    }
    if (!any) return null;
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }

  /// Dimentica tutto (guida aggiornata).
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
      debugPrint('Guida non disponibile: $e');
      // Blocco vuoto fino al prossimo aggiornamento della guida: ritentare a
      // ogni ridisegno farebbe un giro senza fine di richieste.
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
