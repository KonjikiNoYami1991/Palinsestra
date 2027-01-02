// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:storage_core/language.dart';

/// Something to do when the app closes, and how long to wait for it at most.
typedef ClosingStep = (String name, Duration limit, FutureOr<void> Function());

/// The closing of the app: once, even if it is asked for again meanwhile (the
/// window stays there until the end), and never without an end. A step that
/// fails or does not answer is left behind: the next ones are done anyway.
class AppClosing {
  AppClosing({required this.allowed, required this.steps});

  /// Last word of the user: `false` = the app stays open.
  final Future<bool> Function() allowed;
  final List<ClosingStep> steps;

  Future<bool>? _running;

  /// `false` if the user changed their mind.
  Future<bool> call() => _running ??= _run();

  Future<bool> _run() async {
    var yes = false;
    try {
      yes = await allowed();
    } finally {
      if (!yes) _running = null;
    }
    if (!yes) return false;
    for (final (name, limit, step) in steps) {
      try {
        await Future.sync(step).timeout(limit);
      } on Object catch (e) {
        debugPrint(tr('Closing, $name: $e', 'Chiusura, $name: $e'));
      }
    }
    return true;
  }
}
