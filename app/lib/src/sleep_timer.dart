// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'playback.dart';

/// What to do when the sleep timer expires.
enum SleepAction {
  /// Stops playback (the app stays open).
  stopPlayback,

  /// Stops playback and closes the app (orderly close, databases included).
  closeApp,
}

/// Sleep timer: after a chosen time or at the end of the programme on air. One
/// minute before, it warns ([warning]) with "Postpone"/"Cancel"; in the last
/// seconds it lowers the volume little by little, then runs [action] and puts
/// the volume back as it was.
class SleepTimer extends ChangeNotifier {
  SleepTimer(
    this.playback, {
    this.onCloseApp,
    DateTime Function()? now,
    this.warnBefore = const Duration(minutes: 1),
    this.fade = const Duration(seconds: 30),
  }) : _now = now ?? DateTime.now;

  final PlaybackController playback;

  /// Closes the app (in the real app: exit request to the system).
  Future<void> Function()? onCloseApp;

  /// iPhones and iPads do not let an app close itself.
  static bool get canCloseApp => defaultTargetPlatform != TargetPlatform.iOS;
  final Duration warnBefore;
  final Duration fade;
  final DateTime Function() _now;

  Timer? _tick;
  DateTime? _endsAt;
  bool _programmeEnd = false;
  bool _warning = false;
  double? _volumeBefore;
  bool _fading = false;
  int? _lastMinutes;

  /// The volume is going down by itself: it is not the one chosen.
  bool get fading => _fading;

  SleepAction _action = SleepAction.stopPlayback;

  /// What to do at the end (notifies listeners: the preferences remember it).
  SleepAction get action => _action;
  set action(SleepAction v) {
    if (v == SleepAction.closeApp && !canCloseApp) return;
    if (v == _action) return;
    _action = v;
    notifyListeners();
  }

  bool get active => _endsAt != null;

  /// End time (`null` if the timer is off).
  DateTime? get endsAt => _endsAt;

  /// `true` if the timer follows the end of the programme on air.
  bool get atProgrammeEnd => _programmeEnd;

  /// Less than [warnBefore] to go: the interface shows the warning.
  bool get warning => _warning;

  Duration get remaining {
    final end = _endsAt;
    if (end == null) return Duration.zero;
    final left = end.difference(_now());
    return left.isNegative ? Duration.zero : left;
  }

  /// Turns off in [duration].
  void start(Duration duration) => _arm(_now().add(duration), false);

  /// Turns off at the end of the programme on air ([end], from the EPG guide).
  void startAt(DateTime end) => _arm(end, true);

  /// Moves the end further ahead (15 minutes by default) and removes the
  /// warning.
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
    if (left <= fade && playback.channel != null && !playback.muted) {
      _fading = true;
      final before = _volumeBefore ??= playback.volume;
      final level = before * left.inMilliseconds / fade.inMilliseconds;
      unawaited(playback.setVolume(level));
    }
    // The countdown redraws when the minute changes (or the second, during the
    // warning), not at every tick.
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
    // The volume goes back to what it was for the next viewing.
    if (volume != null) await _putBack(volume);
    if (close) await onCloseApp?.call();
  }

  void _restoreVolume() {
    final v = _volumeBefore;
    _volumeBefore = null;
    if (v != null) unawaited(_putBack(v));
  }

  Future<void> _putBack(double volume) async {
    final muted = playback.muted; // while it was going down
    _fading = false;
    await playback.setVolume(volume);
    if (muted) await playback.toggleMute();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }
}

/// Short text of the time left ("12 min", "45 s").
String formatRemaining(Duration d) {
  if (d.inSeconds < 60) return '${d.inSeconds} s';
  final m = (d.inSeconds / 60).ceil();
  if (m < 60) return '$m min';
  final h = m ~/ 60, rest = m % 60;
  return rest == 0 ? '$h h' : '$h h $rest min';
}

/// "Are you still watching?": after [after] without keys, touches or mouse
/// movements it asks for confirmation; with no answer within [answerWithin] it
/// stops playback (no stream flowing for hours with nobody there). Off by
/// default.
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

  /// Something is being watched while the main player is stopped (multiview).
  bool Function()? elsewhere;
  final DateTime Function() _now;

  late DateTime _last;
  Duration? _after;
  Timer? _timer;
  bool _asking = false;

  /// Time without activity before the question (`null` = never).
  Duration? get after => _after;
  set after(Duration? v) {
    if (v == _after) return;
    _after = v;
    _asking = false;
    _last = _now();
    _schedule();
    notifyListeners();
  }

  /// The question is on screen.
  bool get asking => _asking;

  /// Someone is there: key, touch or mouse. It only costs an assignment: the
  /// timer looks at the last activity when it expires.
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
    final watching = playback.channel != null || (elsewhere?.call() ?? false);
    if (_now().difference(_last) < after || !watching) {
      if (!watching) _last = _now();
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
