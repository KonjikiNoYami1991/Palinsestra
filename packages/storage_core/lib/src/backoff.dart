// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';

/// Growing wait between failed attempts: [base], 2×, 4×… up to [max].
final class RetryBackoff {
  const RetryBackoff({
    this.base = const Duration(minutes: 1),
    this.max = const Duration(hours: 1),
  });

  final Duration base;
  final Duration max;

  /// Wait after [failures] consecutive failures (≥ 1).
  Duration after(int failures) {
    final factor = pow(2, min(failures - 1, 30)).toInt();
    final ms = base.inMilliseconds * factor;
    return ms >= max.inMilliseconds || ms <= 0
        ? max
        : Duration(milliseconds: ms);
  }
}
