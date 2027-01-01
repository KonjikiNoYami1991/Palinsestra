// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:library_core/library_core.dart';

import 'access.dart';
import 'json_file.dart';

/// Why a PIN was not accepted.
final class PinRefused implements Exception {
  const PinRefused({this.wait});

  /// Too many wrong ones: how long before trying again.
  final Duration? wait;
}

/// A device that typed the right PIN. Its [token] is temporary: it takes the
/// place of the viewer's own, so the addresses made with it stop working when
/// the unlock expires, wherever they have ended up.
final class ParentalGrant {
  ParentalGrant._(this.token, this.base, this.until);

  final String token;

  /// What the viewer had shown to be recognised.
  final String base;
  DateTime until;
}

/// The server's parental control: what it blocks, the PIN (only its
/// fingerprint) and who has unlocked it. Without a PIN it blocks nothing.
final class ServerParental {
  ServerParental(
    this._file,
    this._log, {
    required this.changed,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now {
    if (readJsonFile(_file, _log) case final Map<String, Object?> data) {
      _pin = ParentalPin.fromJson(data);
      rules = ParentalRules.fromJson(data);
      _attempts = PinAttempts.fromJson(data['attempts']);
      if (data['freeUsers'] case final List<Object?> l) {
        freeUsers.addAll(l.whereType<String>());
      }
    }
  }

  final File _file;
  final void Function(String message) _log;
  final DateTime Function() _now;

  /// Something may have just been blocked again: rules, PIN, end of an unlock.
  final void Function() changed;

  static const maxUnlock = Duration(hours: 12);

  ParentalRules rules = ParentalRules();

  /// Users the control does not apply to.
  final Set<String> freeUsers = {};
  ParentalPin? _pin;
  PinAttempts _attempts = PinAttempts();
  final _grants = <String, ParentalGrant>{};
  Timer? _timer;
  Future<void> _last = Future.value();
  ChannelLibrary? _viewOf;
  ParentalView? _view;

  bool get enabled => _pin != null;

  Duration? get wait => _attempts.wait(_now());

  /// The rules on the channels of [library] (`null`: still loading).
  ParentalView on(ChannelLibrary? library) {
    if (library == null) return ParentalView.empty(rules);
    if (!identical(library, _viewOf) || _view == null) {
      _viewOf = library;
      _view = rules.on(library);
    }
    return _view!;
  }

  /// Also an expired one: whoever used it goes back to being a normal viewer.
  ParentalGrant? grant(String? token) => token == null ? null : _grants[token];

  bool open(ParentalGrant? g) =>
      g != null && identical(_grants[g.token], g) && _now().isBefore(g.until);

  /// Checks [pin], one at a time and counting the wrong ones.
  Future<void> check(String pin) {
    final work = _last.then((_) async {
      final right = _pin;
      if (right == null) return;
      if (wait case final left?) throw PinRefused(wait: left);
      if (ParentalPin.valid(pin)) {
        _attempts.begin(_now());
        _save();
        if (await right.matches(pin)) {
          _attempts.succeeded();
          _save();
          return;
        }
      }
      throw PinRefused(wait: wait);
    });
    _last = work.then((_) {}, onError: (Object _) {});
    return work;
  }

  /// Unlocks for whoever showed [base], after [check].
  ParentalGrant unlock(String base, Duration length) {
    final now = _now();
    _grants.removeWhere(
      (_, g) => now.difference(g.until) > const Duration(days: 7),
    );
    // Each unlock needs the PIN: this many means something is wrong.
    while (_grants.length >= 500) {
      _grants.remove(_grants.keys.first);
    }
    final g = ParentalGrant._(
      newToken(),
      base,
      now.add(length < maxUnlock ? length : maxUnlock),
    );
    _grants[g.token] = g;
    _schedule();
    return g;
  }

  void lock(ParentalGrant g) {
    g.until = _now();
    _schedule();
    changed();
  }

  /// Right after an unlock expires, what it had opened is closed.
  void _schedule() {
    _timer?.cancel();
    final now = _now();
    final next = [
      for (final g in _grants.values)
        if (g.until.isAfter(now)) g.until,
    ].fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
    _timer = next == null
        ? null
        : Timer(next.difference(now) + const Duration(milliseconds: 20), () {
            _schedule();
            changed();
          });
  }

  /// Sets or changes the PIN: whoever had unlocked must type the new one.
  Future<void> setPin(String pin) async {
    _pin = await ParentalPin.create(pin);
    _attempts.succeeded();
    _lockAll();
    save();
  }

  /// Turns everything off: PIN and blocks.
  void turnOff() {
    _pin = null;
    rules = ParentalRules();
    freeUsers.clear();
    _lockAll();
    save();
  }

  void _lockAll() {
    for (final g in _grants.values) {
      if (open(g)) g.until = _now();
    }
  }

  /// To be called after changing [rules] or [freeUsers].
  void save() {
    _view = null;
    _save();
    changed();
  }

  void _save() => writeJsonFile(_file, {
    ...?_pin?.toJson(),
    ...rules.toJson(),
    'freeUsers': [...freeUsers],
    if (_attempts.failures > 0) 'attempts': _attempts.toJson(),
  }, private: true);

  void close() => _timer?.cancel();
}
