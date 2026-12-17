// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'src/library_controller.dart';
import 'src/media_kit_engine.dart';
import 'src/playback.dart';
import 'src/services.dart';
import 'src/ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final services = AppServices.open();
  final engine = MediaKitEngine();
  final library = LibraryController(services);
  final playback = PlaybackController(engine);
  runApp(
    PalinsestraApp(
      library: library,
      playback: playback,
      video: (_) => Video(
        controller: engine.controller,
        controls: null, // controlli nostri (barra informazioni)
      ),
    ),
  );
  unawaited(library.start());
  // Alla chiusura: archivi chiusi in ordine (journal e WAL puliti).
  AppLifecycleListener(
    onExitRequested: () async {
      await engine.dispose();
      library.dispose();
      await services.close();
      return AppExitResponse.exit;
    },
  );
}
