// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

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

/// Root of the app: theme (dark by default) and main page.
class PalinsestraApp extends StatelessWidget {
  PalinsestraApp({
    super.key,
    required this.library,
    required this.playback,
    required this.video,
    this.window = const NoWindow(),
    this.notices = const [],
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
    this.restored,
    AppSettings? settings,
    ParentalControl? parental,
    Reminders? reminders,
    ThemeMode themeMode = ThemeMode.dark,
  }) : settings = settings ?? AppSettings(themeMode: themeMode),
       parental = parental ?? ParentalControl(),
       reminders = reminders ?? Reminders();

  final LibraryController library;
  final PlaybackController playback;

  /// Video surface (libmpv in the app, a placeholder in the tests).
  final WidgetBuilder video;

  /// System window (full screen).
  final WindowControl window;

  /// Files found damaged at the start, to tell the user.
  final List<String> notices;

  /// Extra players for multiview (without them: no multiview).
  final PipSession? pip;
  final MultiviewSupport? multiview;

  /// Recording on this computer (without it: only from servers).
  final LocalRecorder? recorder;

  /// Films and series of the Xtream Codes accounts (without it: no catalogue).
  final MediaLibrary? media;

  /// Backups and checks (without them: no entries in the settings).
  final AppTools? tools;

  /// Favourites and reminders shared with the other devices.
  final DeviceSync? sync;

  /// Playlists managed from another device (without it: no entries).
  final RemoteLists? remote;

  /// TVs and other devices managed from here (without it: no entries).
  final DeviceManager? devices;

  /// Detached windows (without them: no button).
  final DetachedWindows? windows;

  /// Playlist to add, requested from outside (file opened with the app).
  final ValueNotifier<String?>? toOpen;

  /// How the restore done at this start went, to tell the user.
  final String? restored;

  /// Preferences (light theme, dark by default or the system's…). Without them,
  /// in memory only with the [themeMode] theme.
  final AppSettings settings;

  /// Parental control (without it: in memory and off).
  final ParentalControl parental;

  /// Programme reminders (without them: in memory).
  final Reminders reminders;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([settings, NativeWindow.systemDark]),
    builder: (context, _) => _app(),
  );

  Widget _app() => MaterialApp(
    locale: Locale(language),
    supportedLocales: const [Locale('it'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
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
      notices: notices,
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
      restored: restored,
      settings: settings,
      parental: parental,
      reminders: reminders,
    ),
  );
}
