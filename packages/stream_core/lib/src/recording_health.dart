// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';

/// Tratto che manca in una registrazione.
typedef RecordingHole = ({DateTime at, Duration length});

enum RecordingQuality { good, fair, poor }

/// Com'è venuta (o sta venendo) una registrazione: byte, velocità, tratti
/// persi ed errori nel flusso.
final class RecordingHealth {
  RecordingHealth();

  factory RecordingHealth.fromJson(Object? data) {
    final h = RecordingHealth();
    if (data is! Map<String, Object?>) return h;
    int number(String key) => switch (data[key]) {
      final int v when v >= 0 => v,
      _ => 0,
    };
    h
      ..bytes = number('bytes')
      ..recorded = Duration(milliseconds: number('recordedMs'))
      ..errors = number('errors')
      .._lostMore = Duration(seconds: number('lostMore'))
      .._more = number('more');
    if (data['holes'] case final List<Object?> holes) {
      for (final x in holes) {
        if (x case {'at': final String at, 'seconds': final int seconds}) {
          final t = DateTime.tryParse(at);
          if (t != null) {
            h.holes.add((at: t, length: Duration(seconds: seconds)));
          }
        }
      }
    }
    return h;
  }

  /// Sotto questa attesa non è un buco: i flussi arrivano a ondate.
  static const minHole = Duration(seconds: 3);
  static const _maxHoles = 200;
  static const _window = Duration(seconds: 15);

  int bytes = 0;

  /// Tempo effettivamente registrato, per la velocità media.
  Duration recorded = Duration.zero;

  /// Errori di continuità del flusso (pacchetti persi per strada).
  int errors = 0;
  final holes = <RecordingHole>[];

  /// Oltre un certo numero i buchi si contano e basta.
  int _more = 0;
  Duration _lostMore = Duration.zero;

  DateTime? _last;
  final _recent = <({DateTime at, int bytes})>[];

  int get holeCount => holes.length + _more;
  Duration get lost => holes.fold(_lostMore, (sum, h) => sum + h.length);

  /// Sono arrivati [count] byte all'istante [now]. [broken]: dopo
  /// un'interruzione. [steady]: un flusso continuo, dove anche un silenzio
  /// lungo vuol dire che la sorgente era caduta.
  void received(
    int count,
    DateTime now, {
    bool broken = false,
    bool steady = false,
  }) {
    final last = _last;
    if (last != null) {
      final pause = now.difference(last);
      if (broken && pause >= minHole || steady && pause >= minHole * 2) {
        hole(last, pause);
      } else if (!pause.isNegative) {
        recorded += pause;
      }
    }
    _last = now;
    bytes += count;
    _recent
      ..add((at: now, bytes: count))
      ..removeWhere((x) => now.difference(x.at) > _window);
  }

  /// Manca un tratto lungo [length] da [at].
  void hole(DateTime at, Duration length) {
    if (holes.length < _maxHoles) {
      holes.add((at: at, length: length));
    } else {
      _more++;
      _lostMore += length;
    }
  }

  /// La pausa voluta dall'utente non è un buco.
  void pause() {
    _last = null;
    _recent.clear();
  }

  /// Bit al secondo degli ultimi istanti (`null` = non si sa ancora).
  int? rate(DateTime now) {
    final recent = _recent.where((x) => now.difference(x.at) <= _window);
    if (recent.length < 2) return null;
    final span = now.difference(recent.first.at).inMilliseconds;
    if (span < 2000) return null;
    return recent.skip(1).fold(0, (s, x) => s + x.bytes) * 8000 ~/ span;
  }

  /// Bit al secondo in media.
  int? get averageRate =>
      recorded.inSeconds < 5 ? null : bytes * 8000 ~/ recorded.inMilliseconds;

  RecordingQuality get quality {
    final total = recorded + lost;
    final share = total == Duration.zero
        ? 0.0
        : lost.inMilliseconds / max(1, total.inMilliseconds);
    // Qualche pacchetto perso all'ora non si nota.
    final perMinute = errors / max(1, recorded.inSeconds / 60);
    if (share > 0.02 || perMinute > 20) return RecordingQuality.poor;
    if (holeCount > 0 || perMinute > 1) return RecordingQuality.fair;
    return RecordingQuality.good;
  }

  Map<String, Object?> toJson() => {
    'bytes': bytes,
    'recordedMs': recorded.inMilliseconds,
    'errors': errors,
    'holes': [
      for (final h in holes)
        {'at': h.at.toUtc().toIso8601String(), 'seconds': h.length.inSeconds},
    ],
    if (_more > 0) ...{'more': _more, 'lostMore': _lostMore.inSeconds},
  };
}

/// Conta i salti nella numerazione dei pacchetti MPEG-TS, senza mai toccare i
/// dati.
final class TsContinuity {
  static const _packet = 188;
  final _counters = <int, int>{};
  final _carry = <int>[];

  /// Salti trovati in [chunk].
  int scan(List<int> chunk) {
    final data = _carry.isEmpty ? chunk : [..._carry, ...chunk];
    _carry.clear();
    var jumps = 0, i = 0;
    while (true) {
      // Riallineamento: il byte di sincronia ogni 188.
      while (i < data.length &&
          (data[i] != 0x47 ||
              (i + _packet < data.length && data[i + _packet] != 0x47))) {
        i++;
      }
      if (i + _packet > data.length) break;
      final pid = (data[i + 1] & 0x1f) << 8 | data[i + 2];
      final control = data[i + 3] >> 4 & 3, counter = data[i + 3] & 0xf;
      final announced =
          control & 2 != 0 && data[i + 4] > 0 && data[i + 5] & 0x80 != 0;
      if (pid != 0x1fff && control & 1 != 0) {
        final before = _counters[pid];
        // Lo stesso numero due volte è un doppione ammesso.
        if (before != null &&
            !announced &&
            counter != before &&
            counter != (before + 1) % 16) {
          jumps++;
        }
        _counters[pid] = counter;
      }
      i += _packet;
    }
    if (i < data.length) _carry.addAll(data.skip(i));
    return jumps;
  }

  /// Il flusso è ripartito: la numerazione può ricominciare da capo.
  void reset() {
    _counters.clear();
    _carry.clear();
  }
}
