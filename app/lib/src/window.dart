// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart'
    show defaultEnterNativeFullscreen, defaultExitNativeFullscreen;

/// Controllo della finestra del sistema: schermo intero, mini lettore e
/// schermo acceso durante la visione.
abstract interface class WindowControl {
  Future<void> setFullscreen(bool on);

  /// Finestra piccola (16:9) sempre in primo piano, e ritorno alla
  /// dimensione di prima.
  Future<void> setMiniPlayer(bool on);

  /// Niente salvaschermo né standby finché è `true`.
  Future<void> setKeepAwake(bool on);
}

/// Finestra vera: usa lo schermo intero nativo già incluso in
/// `media_kit_video` (GTK su Linux, Win32 su Windows, AppKit su macOS;
/// modalità immersiva su Android/iOS). Nessuna dipendenza in più.
final class NativeWindow implements WindowControl {
  const NativeWindow();

  @override
  Future<void> setFullscreen(bool on) =>
      on ? defaultEnterNativeFullscreen() : defaultExitNativeFullscreen();

  /// Canale scritto nei runner desktop (`linux/`, `windows/`, `macos/`):
  /// niente plugin in più. Dove manca (telefoni, TV) non fa nulla.
  static const _channel = MethodChannel('palinsestra/window');

  @override
  Future<void> setMiniPlayer(bool on) async {
    try {
      await _channel.invokeMethod<bool>('setMiniPlayer', on);
    } on MissingPluginException {
      // Piattaforma senza finestre: resta solo il video a tutta pagina.
    }
  }

  @override
  Future<void> setKeepAwake(bool on) async {
    try {
      await _channel.invokeMethod<bool>('setKeepAwake', on);
    } on MissingPluginException {
      // Piattaforma senza il canale: decide il sistema.
    }
  }
}

/// Nessuna finestra da controllare (test, anteprime).
final class NoWindow implements WindowControl {
  const NoWindow();

  @override
  Future<void> setFullscreen(bool on) async {}

  @override
  Future<void> setMiniPlayer(bool on) async {}

  @override
  Future<void> setKeepAwake(bool on) async {}
}
