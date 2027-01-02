// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';

/// Position [delta] steps away from [current] in a list of [length] (at least
/// 1), going round. [current] < 0 = not in the list: the first one going
/// forward, the last one going back.
int nextIndex(int current, int delta, int length) =>
    current < 0 ? (delta > 0 ? 0 : length - 1) : (current + delta) % length;

/// Changing channel one step at a time without bursts of connections to the
/// provider: the first step opens at once; with the key held down the others
/// only change [pending], the name to show, and the last one opens.
class ZapDelay extends ChangeNotifier {
  ZapDelay({
    required this.current,
    required this.open,
    this.fast = const Duration(milliseconds: 600),
    this.quiet = const Duration(milliseconds: 300),
  });

  /// The channel being watched.
  final ChannelNode? Function() current;
  final void Function(ChannelNode channel) open;

  /// A step within this time of the one before does not open at once.
  final Duration fast;

  /// How long after the last step its channel opens.
  final Duration quiet;

  /// Channel chosen by scrolling quickly, not opened yet.
  ChannelNode? get pending => _pending;
  ChannelNode? _pending;

  Timer? _recent;
  Timer? _wait;

  /// What was being watched at the last step, and what the first one opened.
  ChannelKey? _from, _opened;

  void step(int delta, List<ChannelNode> list) {
    if (list.isEmpty) return;
    final from = _pending ?? current();
    final i = from == null ? -1 : list.indexWhere((c) => c.key == from.key);
    final next = list[nextIndex(i, delta, list.length)];
    final soon = _pending != null || (_recent?.isActive ?? false);
    _recent?.cancel();
    _recent = Timer(fast, () {});
    if (!soon) {
      _opened = next.key;
      open(next);
      return;
    }
    _pending = next;
    _from = current()?.key;
    _wait?.cancel();
    _wait = Timer(quiet, openNow);
    notifyListeners();
  }

  /// Opens [pending] without waiting.
  void openNow() {
    final to = _pending, now = current()?.key;
    cancel();
    // Meanwhile the channel was stopped, or another one was chosen.
    if (now != _from && now != _opened) return;
    if (to != null && to.key != now) open(to);
  }

  /// Forgets [pending].
  void cancel() {
    _wait?.cancel();
    if (_pending == null) return;
    _pending = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _recent?.cancel();
    _wait?.cancel();
    super.dispose();
  }
}
