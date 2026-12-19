// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:media_kit_video/media_kit_video.dart'
    show defaultEnterNativeFullscreen, defaultExitNativeFullscreen;

/// Controllo della finestra del sistema (oggi: solo lo schermo intero).
abstract interface class WindowControl {
  Future<void> setFullscreen(bool on);
}

/// Finestra vera: usa lo schermo intero nativo già incluso in
/// `media_kit_video` (GTK su Linux, Win32 su Windows, AppKit su macOS;
/// modalità immersiva su Android/iOS). Nessuna dipendenza in più.
final class NativeWindow implements WindowControl {
  const NativeWindow();

  @override
  Future<void> setFullscreen(bool on) =>
      on ? defaultEnterNativeFullscreen() : defaultExitNativeFullscreen();
}

/// Nessuna finestra da controllare (test, anteprime).
final class NoWindow implements WindowControl {
  const NoWindow();

  @override
  Future<void> setFullscreen(bool on) async {}
}
