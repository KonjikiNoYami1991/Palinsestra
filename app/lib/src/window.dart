// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:media_kit_video/media_kit_video.dart'
    show defaultEnterNativeFullscreen, defaultExitNativeFullscreen;
import 'package:storage_core/language.dart';

/// What to say when the desktop does not let the app stay on top: on Linux with
/// Wayland, and with tiling window managers.
String get onTopHelp => tr(
  'Here the desktop decides which windows stay on top. Usually: '
      'right click on the title bar, then “Always on top”. With Sway, '
      'Hyprland or i3: make the window floating.',
  'Qui è il desktop a decidere quali finestre stanno sopra. Di solito: tasto '
      'destro sulla barra del titolo, poi "Sempre in primo piano". Con Sway, '
      'Hyprland o i3: rendi la finestra flottante.',
);

/// Look of the title bar, which remains the system's.
@immutable
final class WindowTitleBar {
  const WindowTitleBar({
    this.title,
    this.subtitle,
    required this.background,
    required this.foreground,
    required this.dark,
  });

  /// Channel being watched (`null` = only the app's name).
  final String? title;

  /// Programme on air.
  final String? subtitle;
  final Color background;
  final Color foreground;

  /// Window buttons for a dark background.
  final bool dark;

  static const app = 'Palinsestra';

  /// Title on a single line. On macOS the app's name is already in the menu
  /// bar; elsewhere it goes at the end, as in the taskbar.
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

/// Control of the system window: title bar, full screen, mini player and screen
/// on while watching.
abstract interface class WindowControl {
  Future<void> setFullscreen(bool on);

  /// Small window (16:9) always on top, and back to the previous size.
  ///
  /// False if the window cannot stay on top by itself: see [onTopHelp].
  Future<bool> setMiniPlayer(bool on);

  /// Window always above the others, at its current size. False if the desktop
  /// does not allow apps to do it: see [onTopHelp].
  Future<bool> setAlwaysOnTop(bool on);

  /// Title and colours of the title bar.
  Future<void> setTitleBar(WindowTitleBar bar);

  /// No screen saver or standby as long as it is `true`.
  Future<void> setKeepAwake(bool on);

  /// Notifies when it is the system that opens or closes the mini player
  /// (Android picture-in-picture).
  void onMiniPlayer(void Function(bool on)? listener);

  /// Notifies when it is the system that leaves full screen (macOS green
  /// button).
  void onLeftFullscreen(VoidCallback? listener);

  /// Brings the window in front of the others.
  Future<void> present();

  /// Screen brightness, from 0 to 1; `null` where it cannot be adjusted.
  Future<double?> brightness();
  Future<void> setBrightness(double value);
}

/// Real window: it uses the native full screen already included in
/// `media_kit_video` (GTK on Linux, Win32 on Windows, AppKit on macOS;
/// immersive mode on Android/iOS). No extra dependency.
final class NativeWindow implements WindowControl {
  const NativeWindow();

  @override
  Future<void> setFullscreen(bool on) =>
      on ? defaultEnterNativeFullscreen() : defaultExitNativeFullscreen();

  /// Channel written in the desktop runners (`linux/`, `windows/`, `macos/`):
  /// no extra plugins. Where it is missing (phones, TVs) it does nothing.
  static const _channel = MethodChannel('palinsestra/window');

  @override
  Future<bool> setMiniPlayer(bool on) async {
    try {
      return await _channel.invokeMethod<bool>('setMiniPlayer', on) ?? true;
    } on MissingPluginException {
      // Platform without windows: only the full-page video remains.
      return true;
    }
  }

  @override
  Future<bool> setAlwaysOnTop(bool on) async {
    try {
      return await _channel.invokeMethod<bool>('setAlwaysOnTop', on) ?? true;
    } on MissingPluginException {
      // Platform without windows.
      return true;
    }
  }

  @override
  Future<void> setTitleBar(WindowTitleBar bar) async {
    try {
      await _channel.invokeMethod<bool>('setTitleBar', bar.toMap());
    } on MissingPluginException {
      // Platform without a title bar.
    } on PlatformException {
      // The previous title stays.
    }
  }

  @override
  Future<void> setKeepAwake(bool on) async {
    try {
      await _channel.invokeMethod<bool>('setKeepAwake', on);
    } on MissingPluginException {
      // Platform without the channel: the system decides.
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

  /// Asks Android whether the network in use is metered (mobile data, a phone's
  /// hotspot), and tells [listener] when that changes. Elsewhere it stays
  /// silent: no other system says so here.
  static Future<void> watchMetered(void Function(bool on) listener) async {
    _metered = listener;
    _listen();
    try {
      final now = await _channel.invokeMethod<bool>('getMetered');
      if (now != null) listener(now);
    } on MissingPluginException {
      // It stays unknown.
    } on PlatformException {
      // As above.
    }
  }

  static void Function(bool on)? _metered;

  /// Android: takes the sound from the other apps, or gives it back.
  static Future<void> setAudio(bool on) => _ask('setAudio', on);

  /// What happens to the sound taken with [setAudio]: `lost`, `lent`, `back`.
  static void onAudio(void Function(String what)? listener) {
    _audio = listener;
    _listen();
  }

  static void Function(String what)? _audio;

  /// [player] has opened [url] (`null` = it has stopped). On Wi-Fi many Android
  /// devices only receive the home network's udp:// and rtp:// channels while
  /// an app asks for them.
  static void opened(Object player, String? url) {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final asked = _multicast.isNotEmpty;
    if (const {'udp', 'rtp'}.contains(Uri.tryParse(url ?? '')?.scheme)) {
      _multicast.add(player);
    } else {
      _multicast.remove(player);
    }
    if (_multicast.isNotEmpty != asked) {
      unawaited(_ask('setMulticast', !asked));
    }
  }

  static final _multicast = Set<Object>.identity();

  /// Android: closes the app, after everything has been closed in order here.
  static Future<void> exit() => _ask('exit', null);

  static Future<void> _ask(String method, Object? value) async {
    try {
      await _channel.invokeMethod<bool>(method, value);
    } on MissingPluginException {
      // Android only.
    }
  }

  // There is only one channel, and it has only one listener.
  static void Function(bool on)? _miniPlayer;
  static VoidCallback? _leftFullscreen;

  static void _listen() => _channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'miniPlayer':
        _miniPlayer?.call(call.arguments == true);
      case 'leftFullscreen':
        _leftFullscreen?.call();
      case 'metered':
        _metered?.call(call.arguments == true);
      case 'audio':
        _audio?.call('${call.arguments}');
      case 'systemDark':
        systemDark.value = call.arguments == true;
    }
  });

  /// Dark theme of the desktop, where Flutter does not know it (on Linux Xfce,
  /// MATE, LXQt…). False also when unknown.
  static final systemDark = ValueNotifier<bool>(false);

  /// Reads [systemDark] and follows its changes. Linux only.
  static Future<void> watchSystemDark() async {
    _listen();
    try {
      systemDark.value =
          await _channel.invokeMethod<bool>('getSystemDark') ?? false;
    } on MissingPluginException {
      // What Flutter says stands.
    }
  }

  /// [mode], taking [systemDark] into account.
  static ThemeMode themeFor(ThemeMode mode) =>
      mode == ThemeMode.system && systemDark.value ? ThemeMode.dark : mode;

  @override
  Future<void> present() async {
    try {
      await _channel.invokeMethod<bool>('present', true);
    } on MissingPluginException {
      // It stays where it is.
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
      // As above: the system's brightness stays.
    }
  }
}

/// No window to control (tests, previews).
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
