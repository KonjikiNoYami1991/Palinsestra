// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

import '../app_tools.dart';
import '../detached.dart';
import '../device_sync.dart';
import '../library_controller.dart';
import '../local_recorder.dart';
import '../media_library.dart';
import '../device_manager.dart';
import '../multiview.dart';
import '../parental.dart';
import '../pip.dart';
import '../playback.dart';
import '../remote_lists.dart';
import '../reminders.dart';
import '../settings.dart';
import '../window.dart';
import 'focus_ring.dart';
import 'home_page.dart';
import 'theme.dart';
import 'touch_scope.dart';
import 'tv_scope.dart';

/// Radice dell'app: tema (scuro come predefinito) e pagina principale.
class PalinsestraApp extends StatelessWidget {
  PalinsestraApp({
    super.key,
    required this.library,
    required this.playback,
    required this.video,
    this.window = const NoWindow(),
    this.pip,
    this.multiview,
    this.recorder,
    this.media,
    this.tools,
    this.sync,
    this.remote,
    this.devices,
    this.windows,
    this.toOpen,
    AppSettings? settings,
    ParentalControl? parental,
    Reminders? reminders,
    ThemeMode themeMode = ThemeMode.dark,
  }) : settings = settings ?? AppSettings(themeMode: themeMode),
       parental = parental ?? ParentalControl(),
       reminders = reminders ?? Reminders();

  final LibraryController library;
  final PlaybackController playback;

  /// Superficie video (libmpv nell'app, un segnaposto nei test).
  final WidgetBuilder video;

  /// Finestra del sistema (schermo intero).
  final WindowControl window;

  /// Player in più per il multiview (senza: niente multiview).
  final PipSession? pip;
  final MultiviewSupport? multiview;

  /// Registrazione su questo computer (senza: solo dai server).
  final LocalRecorder? recorder;

  /// Film e serie degli accessi Xtream Codes (senza: niente catalogo).
  final MediaLibrary? media;

  /// Backup e controlli (senza: niente voci nelle impostazioni).
  final AppTools? tools;

  /// Preferiti e promemoria in comune con gli altri dispositivi.
  final DeviceSync? sync;

  /// Playlist gestite da un altro dispositivo (senza: niente voci).
  final RemoteLists? remote;

  /// TV e altri dispositivi gestiti da qui (senza: niente voci).
  final DeviceManager? devices;

  /// Finestre staccate (senza: niente pulsante).
  final DetachedWindows? windows;

  /// Playlist da aggiungere, chiesta da fuori (file aperto con l'app).
  final ValueNotifier<String?>? toOpen;

  /// Preferenze (tema chiaro, scuro come predefinito o del sistema…). Senza,
  /// solo in memoria con il tema [themeMode].
  final AppSettings settings;

  /// Controllo parentale (senza: in memoria e spento).
  final ParentalControl parental;

  /// Promemoria dei programmi (senza: in memoria).
  final Reminders reminders;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([settings, NativeWindow.systemDark]),
    builder: (context, _) => _app(),
  );

  Widget _app() => MaterialApp(
    title: 'Palinsestra',
    debugShowCheckedModeBanner: false,
    themeMode: NativeWindow.themeFor(settings.themeMode),
    theme: palinsestraTheme(Brightness.light),
    darkTheme: palinsestraTheme(Brightness.dark),
    builder: (context, child) => TouchScope(
      mode: settings.touchUi,
      child: TvScope(
        mode: settings.tvUi,
        child: FocusRing(child: child!),
      ),
    ),
    home: HomePage(
      library: library,
      playback: playback,
      video: video,
      window: window,
      multiview: multiview,
      pip: pip,
      recorder: recorder,
      media: media,
      tools: tools,
      sync: sync,
      remote: remote,
      devices: devices,
      windows: windows,
      toOpen: toOpen,
      settings: settings,
      parental: parental,
      reminders: reminders,
    ),
  );
}
