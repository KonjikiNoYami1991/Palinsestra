// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:media_kit_video/media_kit_video.dart'
    show defaultEnterNativeFullscreen, defaultExitNativeFullscreen;

/// Che cosa dire quando il desktop non lascia all'app il primo piano: su Linux
/// con Wayland, e con i gestori a riquadri.
const onTopHelp =
    'Qui è il desktop a decidere quali finestre stanno sopra. Di solito: tasto '
    'destro sulla barra del titolo, poi "Sempre in primo piano". Con Sway, '
    'Hyprland o i3: rendi la finestra flottante.';

/// Aspetto della barra del titolo, che resta quella del sistema.
@immutable
final class WindowTitleBar {
  const WindowTitleBar({
    this.title,
    this.subtitle,
    required this.background,
    required this.foreground,
    required this.dark,
  });

  /// Canale in visione (`null` = solo il nome dell'app).
  final String? title;

  /// Programma in onda.
  final String? subtitle;
  final Color background;
  final Color foreground;

  /// Pulsanti della finestra per uno sfondo scuro.
  final bool dark;

  static const app = 'Palinsestra';

  /// Titolo su una riga sola. Su macOS il nome dell'app è già nella barra dei
  /// menù; altrove sta in fondo, come nella barra delle applicazioni.
  String get line {
    final what = [
      for (final t in [title, subtitle])
        if (t != null && t.trim().isNotEmpty) t.trim(),
    ].join(' · ');
    if (what.isEmpty) return app;
    return defaultTargetPlatform == TargetPlatform.macOS
        ? what
        : '$what – $app';
  }

  Map<String, Object> toMap() => {
    'line': line,
    'title': title ?? app,
    'subtitle': subtitle ?? '',
    'background': background.toARGB32() & 0xFFFFFF,
    'foreground': foreground.toARGB32() & 0xFFFFFF,
    'dark': dark,
  };

  @override
  bool operator ==(Object other) =>
      other is WindowTitleBar && mapEquals(other.toMap(), toMap());

  @override
  int get hashCode =>
      Object.hash(title, subtitle, background, foreground, dark);
}

/// Controllo della finestra del sistema: barra del titolo, schermo intero,
/// mini lettore e schermo acceso durante la visione.
abstract interface class WindowControl {
  Future<void> setFullscreen(bool on);

  /// Finestra piccola (16:9) sempre in primo piano, e ritorno alla
  /// dimensione di prima.
  ///
  /// Falso se la finestra non può stare in primo piano da sola: vedi
  /// [onTopHelp].
  Future<bool> setMiniPlayer(bool on);

  /// Finestra sempre sopra le altre, della dimensione che ha.
  /// Falso se il desktop non lo permette alle app: vedi [onTopHelp].
  Future<bool> setAlwaysOnTop(bool on);

  /// Titolo e colori della barra del titolo.
  Future<void> setTitleBar(WindowTitleBar bar);

  /// Niente salvaschermo né standby finché è `true`.
  Future<void> setKeepAwake(bool on);

  /// Avvisa quando è il sistema ad aprire o chiudere il mini lettore
  /// (picture-in-picture di Android).
  void onMiniPlayer(void Function(bool on)? listener);

  /// Avvisa quando è il sistema a togliere lo schermo intero (pulsante verde
  /// di macOS).
  void onLeftFullscreen(VoidCallback? listener);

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
  Future<bool> setMiniPlayer(bool on) async {
    try {
      return await _channel.invokeMethod<bool>('setMiniPlayer', on) ?? true;
    } on MissingPluginException {
      // Piattaforma senza finestre: resta solo il video a tutta pagina.
      return true;
    }
  }

  @override
  Future<bool> setAlwaysOnTop(bool on) async {
    try {
      return await _channel.invokeMethod<bool>('setAlwaysOnTop', on) ?? true;
    } on MissingPluginException {
      // Piattaforma senza finestre.
      return true;
    }
  }

  @override
  Future<void> setTitleBar(WindowTitleBar bar) async {
    try {
      await _channel.invokeMethod<bool>('setTitleBar', bar.toMap());
    } on MissingPluginException {
      // Piattaforma senza barra del titolo.
    } on PlatformException {
      // Resta il titolo di prima.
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
  void onMiniPlayer(void Function(bool on)? listener) {
    _miniPlayer = listener;
    _listen();
  }

  @override
  void onLeftFullscreen(VoidCallback? listener) {
    _leftFullscreen = listener;
    _listen();
  }

  // Il canale è uno solo, e ha un solo ascoltatore.
  static void Function(bool on)? _miniPlayer;
  static VoidCallback? _leftFullscreen;

  static void _listen() => _channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'miniPlayer':
        _miniPlayer?.call(call.arguments == true);
      case 'leftFullscreen':
        _leftFullscreen?.call();
      case 'systemDark':
        systemDark.value = call.arguments == true;
    }
  });

  /// Tema scuro del desktop, dove Flutter non lo sa (su Linux Xfce, MATE,
  /// LXQt…). Falso anche se non si sa.
  static final systemDark = ValueNotifier<bool>(false);

  /// Legge [systemDark] e ne segue i cambi. Solo Linux.
  static Future<void> watchSystemDark() async {
    _listen();
    try {
      systemDark.value =
          await _channel.invokeMethod<bool>('getSystemDark') ?? false;
    } on MissingPluginException {
      // Resta quello che dice Flutter.
    }
  }

  /// [mode], tenendo conto di [systemDark].
  static ThemeMode themeFor(ThemeMode mode) =>
      mode == ThemeMode.system && systemDark.value ? ThemeMode.dark : mode;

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
  Future<bool> setMiniPlayer(bool on) async => true;

  @override
  Future<bool> setAlwaysOnTop(bool on) async => true;

  @override
  Future<void> setTitleBar(WindowTitleBar bar) async {}

  @override
  Future<void> setKeepAwake(bool on) async {}

  @override
  void onMiniPlayer(void Function(bool on)? listener) {}

  @override
  void onLeftFullscreen(VoidCallback? listener) {}

  @override
  Future<void> present() async {}

  @override
  Future<double?> brightness() async => null;

  @override
  Future<void> setBrightness(double value) async {}
}
