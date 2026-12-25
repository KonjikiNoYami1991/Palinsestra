// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'playback.dart';

/// Cosa fare quando il timer di spegnimento scade.
enum SleepAction {
  /// Ferma la riproduzione (l'app resta aperta).
  stopPlayback,

  /// Ferma la riproduzione e chiude l'app (chiusura ordinata, archivi
  /// compresi).
  closeApp,
}

/// Timer di spegnimento: a una durata scelta o alla fine del programma in
/// onda. Un minuto prima avvisa ([warning]) con "Rimanda"/"Annulla", negli
/// ultimi secondi abbassa il volume piano piano, poi esegue [action] e
/// rimette il volume com'era.
class SleepTimer extends ChangeNotifier {
  SleepTimer(
    this.playback, {
    this.onCloseApp,
    DateTime Function()? now,
    this.warnBefore = const Duration(minutes: 1),
    this.fade = const Duration(seconds: 30),
  }) : _now = now ?? DateTime.now;

  final PlaybackController playback;

  /// Chiude l'app (nell'app vera: richiesta di uscita al sistema).
  Future<void> Function()? onCloseApp;
  final Duration warnBefore;
  final Duration fade;
  final DateTime Function() _now;

  Timer? _tick;
  DateTime? _endsAt;
  bool _programmeEnd = false;
  bool _warning = false;
  double? _volumeBefore;
  int? _lastMinutes;

  SleepAction _action = SleepAction.stopPlayback;

  /// Cosa fare alla fine (avvisa chi ascolta: le preferenze lo ricordano).
  SleepAction get action => _action;
  set action(SleepAction v) {
    if (v == _action) return;
    _action = v;
    notifyListeners();
  }

  bool get active => _endsAt != null;

  /// Ora di fine (`null` se il timer è spento).
  DateTime? get endsAt => _endsAt;

  /// `true` se il timer segue la fine del programma in onda.
  bool get atProgrammeEnd => _programmeEnd;

  /// Manca meno di [warnBefore]: l'interfaccia mostra l'avviso.
  bool get warning => _warning;

  Duration get remaining {
    final end = _endsAt;
    if (end == null) return Duration.zero;
    final left = end.difference(_now());
    return left.isNegative ? Duration.zero : left;
  }

  /// Spegne tra [duration].
  void start(Duration duration) => _arm(_now().add(duration), false);

  /// Spegne alla fine del programma in onda ([end], dalla guida EPG).
  void startAt(DateTime end) => _arm(end, true);

  /// Sposta la fine più avanti (di base 15 minuti) e toglie l'avviso.
  void snooze([Duration by = const Duration(minutes: 15)]) {
    final end = _endsAt;
    if (end == null) return;
    final base = end.isBefore(_now()) ? _now() : end;
    _restoreVolume();
    _arm(base.add(by), false);
  }

  void cancel() {
    _restoreVolume();
    _tick?.cancel();
    _tick = null;
    _endsAt = null;
    _programmeEnd = false;
    _warning = false;
    _lastMinutes = null;
    notifyListeners();
  }

  void _arm(DateTime end, bool programmeEnd) {
    _endsAt = end;
    _programmeEnd = programmeEnd;
    _warning = false;
    _lastMinutes = null;
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    notifyListeners();
    _onTick();
  }

  void _onTick() {
    final left = remaining;
    if (left == Duration.zero) {
      unawaited(_expire());
      return;
    }
    var changed = false;
    if (!_warning && left <= warnBefore) {
      _warning = true;
      changed = true;
    }
    if (left <= fade && playback.channel != null) {
      final before = _volumeBefore ??= playback.volume;
      final level = before * left.inMilliseconds / fade.inMilliseconds;
      unawaited(playback.setVolume(level));
    }
    // Il conto alla rovescia si ridisegna al cambio del minuto (o del
    // secondo durante l'avviso), non a ogni giro.
    final shown = _warning ? left.inSeconds : (left.inSeconds / 60).ceil();
    if (shown != _lastMinutes) {
      _lastMinutes = shown;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  Future<void> _expire() async {
    final close = action == SleepAction.closeApp;
    final volume = _volumeBefore;
    _volumeBefore = null;
    cancel();
    await playback.stopAll();
    // Il volume torna com'era per la prossima visione.
    if (volume != null) await playback.setVolume(volume);
    if (close) await onCloseApp?.call();
  }

  void _restoreVolume() {
    final v = _volumeBefore;
    _volumeBefore = null;
    if (v != null) unawaited(playback.setVolume(v));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }
}

/// Testo breve del tempo che manca ("12 min", "45 s").
String formatRemaining(Duration d) {
  if (d.inSeconds < 60) return '${d.inSeconds} s';
  final m = (d.inSeconds / 60).ceil();
  if (m < 60) return '$m min';
  final h = m ~/ 60, rest = m % 60;
  return rest == 0 ? '$h h' : '$h h $rest min';
}

/// "Stai ancora guardando?": dopo [after] senza tasti, tocchi o movimenti
/// del mouse chiede conferma; senza risposta entro [answerWithin] ferma la
/// riproduzione (niente flusso che scorre ore a vuoto). Spento di base.
class IdleCheck extends ChangeNotifier {
  IdleCheck(
    this.playback, {
    DateTime Function()? now,
    this.answerWithin = const Duration(minutes: 1),
  }) : _now = now ?? DateTime.now {
    _last = _now();
  }

  final PlaybackController playback;
  final Duration answerWithin;
  final DateTime Function() _now;

  late DateTime _last;
  Duration? _after;
  Timer? _timer;
  bool _asking = false;

  /// Tempo senza attività prima della domanda (`null` = mai).
  Duration? get after => _after;
  set after(Duration? v) {
    if (v == _after) return;
    _after = v;
    _asking = false;
    _last = _now();
    _schedule();
    notifyListeners();
  }

  /// La domanda è a schermo.
  bool get asking => _asking;

  /// Qualcuno c'è: tasto, tocco o mouse. Costa solo un'assegnazione: il
  /// timer guarda l'ultima attività quando scade.
  void activity() {
    _last = _now();
    if (_asking) {
      _asking = false;
      _schedule();
      notifyListeners();
    }
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    final after = _after;
    if (after == null) return;
    final left = after - _now().difference(_last);
    _timer = Timer(left.isNegative ? Duration.zero : left, _check);
  }

  void _check() {
    final after = _after;
    if (after == null) return;
    if (_now().difference(_last) < after || playback.channel == null) {
      if (playback.channel == null) _last = _now();
      _schedule();
      return;
    }
    _asking = true;
    notifyListeners();
    _timer = Timer(answerWithin, () {
      _asking = false;
      _last = _now();
      notifyListeners();
      playback.stopAll();
      _schedule();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
