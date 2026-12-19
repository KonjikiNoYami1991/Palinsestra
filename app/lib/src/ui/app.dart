// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import '../playback.dart';
import '../window.dart';
import 'focus_ring.dart';
import 'home_page.dart';
import 'theme.dart';

/// Radice dell'app: tema (scuro come predefinito) e pagina principale.
class PalinsestraApp extends StatelessWidget {
  const PalinsestraApp({
    super.key,
    required this.library,
    required this.playback,
    required this.video,
    this.window = const NoWindow(),
    this.themeMode = ThemeMode.dark,
  });

  final LibraryController library;
  final PlaybackController playback;

  /// Superficie video (libmpv nell'app, un segnaposto nei test).
  final WidgetBuilder video;

  /// Finestra del sistema (schermo intero).
  final WindowControl window;

  /// Tema chiaro, scuro (predefinito) o quello del sistema.
  final ThemeMode themeMode;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Palinsestra',
    debugShowCheckedModeBanner: false,
    themeMode: themeMode,
    theme: palinsestraTheme(Brightness.light),
    darkTheme: palinsestraTheme(Brightness.dark),
    builder: (context, child) => FocusRing(child: child!),
    home: HomePage(
      library: library,
      playback: playback,
      video: video,
      window: window,
    ),
  );
}
