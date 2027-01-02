// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'playback.dart';
import 'window.dart';

/// Keeps the screen on (no screen saver or standby) while something is being watched: a
/// channel opening or playing, or multiview open, or while recording. Stopped, in error or
/// without a channel: the system is back in charge.
class KeepAwake {
  KeepAwake(this.window, this.playback) {
    playback.addListener(_update);
    _update();
  }

  final WindowControl window;
  final PlaybackController playback;
  bool _multiview = false;
  bool _pip = false;
  bool _recording = false;
  bool _on = false;
  bool _disposed = false;

  /// `true` if the screen is being kept on right now.
  bool get active => _on;

  /// Multiview stops the main player but someone is still watching.
  set multiview(bool v) {
    _multiview = v;
    _update();
  }

  /// There are open tiles, even with the main player stopped.
  set pip(bool v) {
    if (v == _pip) return;
    _pip = v;
    _update();
  }

  /// If the computer sleeps the recording is interrupted.
  set recording(bool v) {
    _recording = v;
    _update();
  }

  void _update() {
    if (_disposed) return;
    final want =
        _multiview ||
        _pip ||
        _recording ||
        playback.state == PlaybackState.opening ||
        playback.state == PlaybackState.playing && !playback.ended;
    if (want == _on) return;
    _on = want;
    unawaited(window.setKeepAwake(want));
  }

  void dispose() {
    _disposed = true;
    playback.removeListener(_update);
    if (_on) unawaited(window.setKeepAwake(false));
    _on = false;
  }
}
