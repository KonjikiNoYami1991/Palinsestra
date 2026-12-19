// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:flutter/services.dart' show ServicesBinding;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'src/backend.dart';
import 'src/keychain_vault.dart';
import 'src/library_controller.dart';
import 'src/media_kit_engine.dart';
import 'src/playback.dart';
import 'src/services.dart';
import 'src/ui/app.dart';
import 'src/window.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  // Archivi e pianificatori nel loro isolate; il portachiavi resta qui.
  final backend = await Backend.spawn(
    AppServices.open,
    credentials: KeychainVault(SystemSecretStore()),
  );
  final engine = MediaKitEngine();
  final library = LibraryController(backend);
  final playback = PlaybackController(engine);
  // "Chiudi l'app" del timer: stessa uscita ordinata della finestra.
  playback.sleepTimer.onCloseApp = () async {
    await ServicesBinding.instance.exitApplication(AppExitType.cancelable);
  };
  runApp(
    PalinsestraApp(
      library: library,
      playback: playback,
      video: (_) => Video(
        controller: engine.controller,
        controls: null, // controlli nostri (barra informazioni)
      ),
      window: const NativeWindow(),
    ),
  );
  unawaited(library.start());
  // Alla chiusura: archivi chiusi in ordine (journal e WAL puliti).
  AppLifecycleListener(
    onExitRequested: () async {
      await engine.dispose();
      library.dispose();
      await backend.close();
      return AppExitResponse.exit;
    },
  );
}
