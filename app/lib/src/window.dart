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

  /// Finestra sempre sopra le altre, della dimensione che ha.
  Future<void> setAlwaysOnTop(bool on);

  /// Niente salvaschermo né standby finché è `true`.
  Future<void> setKeepAwake(bool on);

  /// Avvisa quando è il sistema ad aprire o chiudere il mini lettore
  /// (picture-in-picture di Android).
  void onMiniPlayer(void Function(bool on)? listener);

  /// Porta la finestra davanti alle altre.
  Future<void> present();

  /// Luminosità dello schermo, da 0 a 1; `null` dove non si può regolare.
  Future<double?> brightness();
  Future<void> setBrightness(double value);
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
  Future<void> setAlwaysOnTop(bool on) async {
    try {
      await _channel.invokeMethod<bool>('setAlwaysOnTop', on);
    } on MissingPluginException {
      // Piattaforma senza finestre.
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

  @override
  void onMiniPlayer(void Function(bool on)? listener) =>
      _channel.setMethodCallHandler(
        listener == null
            ? null
            : (call) async {
                if (call.method == 'miniPlayer') {
                  listener(call.arguments == true);
                }
              },
      );

  @override
  Future<void> present() async {
    try {
      await _channel.invokeMethod<bool>('present', true);
    } on MissingPluginException {
      // Resta dov'è.
    }
  }

  @override
  Future<double?> brightness() async {
    try {
      return await _channel.invokeMethod<double>('getBrightness');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> setBrightness(double value) async {
    try {
      await _channel.invokeMethod<bool>('setBrightness', value);
    } on MissingPluginException {
      // Come sopra: resta la luminosità del sistema.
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
  Future<void> setAlwaysOnTop(bool on) async {}

  @override
  Future<void> setKeepAwake(bool on) async {}

  @override
  void onMiniPlayer(void Function(bool on)? listener) {}

  @override
  Future<void> present() async {}

  @override
  Future<double?> brightness() async => null;

  @override
  Future<void> setBrightness(double value) async {}
}
