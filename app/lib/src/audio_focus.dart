// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;

import 'playback.dart';

/// On Android one app at a time should be heard. The sound is taken when a
/// channel starts to play, so music elsewhere stops, and given back when it
/// stops. If another app takes it, or the headphones are unplugged, playback
/// pauses; after a call it goes on by itself. Recording alone asks for nothing.
class AudioFocus {
  AudioFocus(this.playback, {required this.webView, required this.take}) {
    playback.addListener(_update);
    webView.addListener(_update);
  }

  final PlaybackController playback;

  /// Not `null` while a protected or official channel is shown by the system's
  /// web view: it takes the sound by itself, and asking here too would pause it.
  final ValueListenable<Object?> webView;

  /// Takes the sound (`true`) or gives it back.
  final Future<void> Function(bool on) take;

  bool _held = false;
  bool _lent = false;

  /// Paused only until the other app (a call, the assistant) has finished.
  bool get lent => _lent;

  void _update() {
    final resumed = _lent && !playback.paused;
    if (resumed) _lent = false;
    final want =
        webView.value == null &&
        (_lent ||
            !playback.paused &&
                (playback.state == PlaybackState.playing ||
                    _held && playback.state == PlaybackState.opening));
    if (want == _held && !(want && resumed)) return;
    _held = want;
    unawaited(take(want));
  }

  /// What the system says: `lost` for good (the headphones too), `lent` for a
  /// moment, `back`.
  void told(String what) {
    if (!_held) return;
    if (what == 'back') {
      if (_lent) unawaited(playback.setPaused(false));
    } else if (playback.state == PlaybackState.playing) {
      _lent = what == 'lent';
      unawaited(playback.setPaused(true));
      _update();
    } else {
      // Changing channel: it is asked for again when the new one starts.
      _held = false;
      unawaited(take(false));
    }
  }
}
