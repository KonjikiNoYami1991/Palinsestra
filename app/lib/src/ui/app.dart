// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import '../playback.dart';
import '../window.dart';
import 'home_page.dart';

/// Radice dell'app: tema (scuro come predefinito) e pagina principale.
class PalinsestraApp extends StatelessWidget {
  const PalinsestraApp({
    super.key,
    required this.library,
    required this.playback,
    required this.video,
    this.window = const NoWindow(),
  });

  final LibraryController library;
  final PlaybackController playback;

  /// Superficie video (libmpv nell'app, un segnaposto nei test).
  final WidgetBuilder video;

  /// Finestra del sistema (schermo intero).
  final WindowControl window;

  static const _seed = Color(0xFF2E7D6B);

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Palinsestra',
    debugShowCheckedModeBanner: false,
    themeMode: ThemeMode.dark,
    theme: ThemeData(colorSchemeSeed: _seed, brightness: Brightness.light),
    darkTheme: ThemeData(colorSchemeSeed: _seed, brightness: Brightness.dark),
    home: HomePage(
      library: library,
      playback: playback,
      video: video,
      window: window,
    ),
  );
}
