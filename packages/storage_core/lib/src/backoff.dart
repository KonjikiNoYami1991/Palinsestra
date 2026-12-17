// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';

/// Attesa crescente tra i tentativi falliti: [base], 2×, 4×… fino a [max].
final class RetryBackoff {
  const RetryBackoff({
    this.base = const Duration(minutes: 1),
    this.max = const Duration(hours: 1),
  });

  final Duration base;
  final Duration max;

  /// Attesa dopo [failures] fallimenti consecutivi (≥ 1).
  Duration after(int failures) {
    final factor = pow(2, min(failures - 1, 30)).toInt();
    final ms = base.inMilliseconds * factor;
    return ms >= max.inMilliseconds || ms <= 0
        ? max
        : Duration(milliseconds: ms);
  }
}
