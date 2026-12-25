// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'playback.dart';
import 'window.dart';

/// Tiene acceso lo schermo (niente salvaschermo né standby) mentre si
/// guarda qualcosa: canale in apertura o in riproduzione, oppure il
/// multiview aperto, o mentre si registra. Fermo, in errore o senza canale: il sistema torna a
/// decidere da solo.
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

  /// `true` se in questo momento lo schermo è tenuto acceso.
  bool get active => _on;

  /// Il multiview ferma il lettore principale ma si sta guardando lo stesso.
  set multiview(bool v) {
    _multiview = v;
    _update();
  }

  /// Ci sono riquadri aperti, anche col lettore principale fermo.
  set pip(bool v) {
    if (v == _pip) return;
    _pip = v;
    _update();
  }

  /// Se il computer dorme la registrazione si interrompe.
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
        playback.state == PlaybackState.playing;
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
