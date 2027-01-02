// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:backend_core/backend_core.dart';
import 'package:flutter/services.dart' show ServicesBinding;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:library_core/library_core.dart'
    show
        CredentialVault,
        PluginResolver,
        ProtectionMemory,
        WltvAddon,
        WltvCatalog,
        WltvSidecar,
        WltvSidecarConfig,
        wltvLinks;
import 'package:storage_core/storage_core.dart' show DataDir;
import 'package:storage_core/language.dart';

import 'src/android_wltv.dart';
import 'src/app_tools.dart';
import 'src/audio_focus.dart';
import 'src/backup.dart';
import 'src/closing.dart';
import 'src/detached.dart';
import 'src/device_sync.dart';
import 'src/drm_engine.dart';
import 'src/engine_slot.dart';
import 'src/folders.dart';
import 'src/hybrid_engine.dart';
import 'src/keychain_vault.dart';
import 'src/library_controller.dart';
import 'src/local_recorder.dart';
import 'src/media_library.dart';
import 'src/logo_cache.dart';
import 'src/media_kit_engine.dart';
import 'src/device_manager.dart';
import 'src/multiview.dart';
import 'src/out_of_view.dart';
import 'src/parental.dart';
import 'src/pip.dart';
import 'src/playback.dart';
import 'src/list_sync.dart';
import 'src/remote_lists.dart';
import 'src/reminders.dart';
import 'src/settings.dart';
import 'src/single_instance.dart';
import 'src/tracks.dart';
import 'src/tv_install.dart';
import 'src/ui/app.dart';
import 'src/ui/detached_page.dart';
import 'src/ui/drm_surface.dart';
import 'src/ui/start_problem.dart';
import 'src/updater.dart';
import 'src/vpn.dart';
import 'src/window.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await _start(args);
  } on Object catch (e, stack) {
    // Without a page the window would stay empty, or never open.
    stderr.writeln('$e\n$stack');
    await _instance?.close();
    runApp(
      StartProblem(
        error: e,
        folder: _folder,
        onRetry: AppFolders.mobile
            ? null
            : () async {
                await Process.start(
                  Platform.resolvedExecutable,
                  args,
                  mode: ProcessStartMode.detached,
                );
                exit(0);
              },
        onClose: AppFolders.mobile ? null : () => exit(1),
      ),
    );
  }
}

/// For whoever has to say that the start failed.
String? _folder;
SingleInstance? _instance;

Future<void> _start(List<String> args) async {
  MediaKit.ensureInitialized();
  if (Platform.isLinux) unawaited(NativeWindow.watchSystemDark());
  // A detached window opens no databases: the main one is enough for it.
  if (Platform.environment[DetachedWindows.variable] case final address?) {
    return _detached(address);
  }
  final folders = await AppFolders.find();
  final data = folders.data;
  _folder = data.root;
  // One copy only: if it is already open, it is handed the playlist and that is
  // it.
  final toOpen = ValueNotifier<String?>(SingleInstance.playlistIn(args));
  SingleInstance? instance;
  if (!AppFolders.mobile) {
    try {
      instance = await SingleInstance.claim(data.root, playlist: toOpen.value);
      if (instance == null) exit(0);
      _instance = instance;
      instance.onOpen = (playlist) {
        unawaited(const NativeWindow().present());
        if (playlist != null) toOpen.value = playlist;
      };
    } on IOException catch (e) {
      debugPrint(
        tr(
          'Checking for open copies failed: $e',
          'Controllo delle copie aperte non riuscito: $e',
        ),
      );
    }
  }
  // A restore chosen last time must happen while the databases are closed.
  final restored = AppBackup.restoreAtStart(data);
  // Databases and schedulers in their own isolate; the keychain stays here.
  final SecretStore secrets = Platform.isMacOS
      ? SingleEntryStore(SystemSecretStore())
      : Platform.isLinux
      ? AskOnceStore(SystemSecretStore())
      : SystemSecretStore();
  final backend = await Backend.spawn(
    _openServices(data.root, data.databases, data.cache),
    credentials: KeychainVault(secrets),
  );
  final logos = LogoCache(
    Directory('${data.cache}${Platform.pathSeparator}loghi'),
    // Film and series posters live here too.
    maxTotal: 300 * 1000 * 1000,
  );
  LogoCache.instance = logos;
  unawaited(logos.trim());
  final clear = EngineSlot(MediaKitEngine());
  final drm = DrmEngine(
    host: DrmHost(
      windowProfile: '${data.cache}${Platform.pathSeparator}player-window',
      notes: '${data.cache}${Platform.pathSeparator}protected.log',
    ),
  );
  final engine = HybridEngine(clear, drm);
  ProtectionMemory.current = ProtectionMemory(
    File('${data.root}${Platform.pathSeparator}protection.json'),
  );
  final library = LibraryController(backend);
  final dataRoot = data.root;
  // WorldLiveTV sidecar: it only starts at the first plugin:// channel (needs
  // Python 3).
  final wltvConfig = WltvSidecarConfig.discover(
    environment: {'PALINSESTRA_DATA_DIR': dataRoot},
  );
  final sidecar = wltvConfig == null ? null : WltvSidecar(wltvConfig);
  // On Android the component runs inside the app, in the embedded Python.
  final PluginResolver? wltv = Platform.isAndroid
      ? AndroidWltv(dataDir: dataRoot, cacheDir: data.cache)
      : sidecar;
  final worldLive = wltv as WltvCatalog?;
  library.worldLive = worldLive;
  final playback = PlaybackController(engine, pluginResolver: wltv);
  playback.ownLink = (v) => switch (library.library) {
    final lib? => wltvLinks(lib)[v.nameKey],
    _ => null,
  };
  playback.aspect.addListener(() => drm.setAspect(playback.aspect.value));
  // Interface preferences in the data folder (the same as the backend's).
  final root = '$dataRoot${Platform.pathSeparator}';
  // Files found damaged, to tell the user.
  final notices = <String>[];
  final settings = await AppSettings.load(
    File('${root}settings.json'),
    log: notices.add,
  );
  drm.preferOutside = () => settings.onTv;
  library.worldLiveFile = File('${root}worldlive.json');
  // Before the first download, and on every change.
  // On Android the system says which networks are metered: data saving may
  // depend on it.
  if (Platform.isAndroid) {
    await NativeWindow.watchMetered((on) => settings.metered = on);
  }
  Object connection() => (
    settings.proxy,
    settings.networkTimeout,
    settings.userAgent,
    settings.saving != null,
  );
  var network = connection();
  await backend.setNetwork(settings.network);
  settings.addListener(() {
    final now = connection();
    if (now == network) return;
    network = now;
    unawaited(backend.setNetwork(settings.network));
  });
  // VPNs too before the first download: from here on what goes through them is
  // closed, until they are ready.
  final vpn = AppFolders.mobile && folders.vpnHelper == null
      ? null
      : await VpnController.load(
          File('${root}vpn.json'),
          secrets: secrets,
          apply: backend.setRoutes,
          helper: folders.vpnHelper,
        );
  if (vpn != null) {
    playback.rescue = CountryRescue(vpn, resolver: wltv).call;
  }
  Widget plainVideo(BuildContext _, PlaybackEngine engine) => Video(
    controller: (engine as MediaKitEngine).controller,
    // [OutOfView] takes care of it: a pause of its own would stay on return.
    pauseUponEnteringBackgroundMode: false,
    controls: null,
    wakelock: false,
  );
  final pip = PipSession(
    main: playback,
    mainSlot: clear,
    createEngine: MediaKitEngine.new,
    video: plainVideo,
    settings: settings,
  );
  final parental = await ParentalControl.load(
    File('${root}parental.json'),
    log: notices.add,
  );
  final reminders = await Reminders.load(
    File('${root}reminders.json'),
    log: notices.add,
  );
  final sync = DeviceSync(
    library: library,
    reminders: reminders,
    file: File('${root}sync.json'),
    repaired: (await backend.notices()).isNotEmpty,
  );
  // Playlists can also be managed from another device, or from the server. The
  // port only opens if a code is requested or someone is linked.
  final remote = await RemoteLists.load(
    File('${root}remote.json'),
    library: library,
    vpn: vpn,
    user: () => settings.user.id,
    settings: settings,
    log: notices.add,
  );
  // Who makes the changes, for the version history.
  void author() => backend.author = settings.users.length > 1
      ? '${settings.user.name}, ${RemoteLists.deviceName}'
      : RemoteLists.deviceName;
  author();
  settings.addListener(author);
  final devices = await DeviceManager.load(
    File('${root}devices.json'),
    vault: backend.credentials,
    isMe: (address) =>
        remote.urls.contains('http://${address.host}:${address.port}'),
  );
  final installer = InstallController(
    folder: Directory('${root}installers'),
    helper: folders.vpnHelper,
    ownPackage: folders.package,
  );
  if (installer.available) devices.installer = installer;
  devices.sync = await ListSync.load(
    File('${root}lists_sync.json'),
    manager: devices,
    records: remote.records,
  );
  final media = await MediaLibrary.load(
    File('${root}viewing.json'),
    library: library,
    playback: playback,
    settings: settings,
    shared: () => sync.enabled,
    log: notices.add,
  );
  // If the local network does not allow it, watching still works, without
  // recording.
  LocalRecorder? recorder;
  try {
    recorder = await LocalRecorder.start(
      library: library,
      settings: settings,
      root: dataRoot,
      directory: folders.videos,
      resolver: wltv,
    );
  } on Object catch (e) {
    debugPrint(
      tr('Recordings not available: $e', 'Registrazioni non disponibili: $e'),
    );
  }
  final windows = AppFolders.mobile
      ? null
      : DetachedWindows(
          library: library,
          settings: settings,
          parental: parental,
          resolver: wltv,
        );
  Future<void> quit() async {
    await ServicesBinding.instance.exitApplication(AppExitType.cancelable);
  }

  final origin = AppFolders.mobile ? null : InstallOrigin.find();
  final updater = origin == null
      ? null
      : (AppUpdater(
          origin: origin,
          settings: settings,
          folder: Directory('${data.cache}${Platform.pathSeparator}update'),
          quit: quit,
        )..begin());
  // On closing: databases closed in order (clean journal and WAL).
  const brief = Duration(seconds: 2), patient = Duration(seconds: 10);
  final closing = AppClosing(
    allowed: () async {
      if (recorder case final r? when r.active) {
        if (!(await r.confirmExit?.call() ?? true)) {
          updater?.stay();
          return false;
        }
      }
      return true;
    },
    steps: [
      // First what the user would lose.
      ('settings', brief, settings.flush),
      ('parental', brief, parental.flush),
      ('reminders', brief, reminders.flush),
      ('films', brief, media.flush),
      if (recorder case final r?) ('recordings', patient, r.close),
      if (updater case final u?) ('updater', brief, u.dispose),
      // Whoever reopens the app from here on waits for this one to end.
      if (instance case final i?)
        ('instance', brief, () => i.close(keepLock: true)),
      ('media', brief, media.dispose),
      ('sync', brief, sync.dispose),
      if (devices.sync case final s?) ('list sync', brief, s.dispose),
      ('remote', brief, remote.dispose),
      ('devices', brief, devices.dispose),
      if (windows case final w?) ('windows', brief, w.close),
      ('pip', brief, pip.dispose),
      ('engine', brief, engine.dispose),
      if (sidecar case final s?) ('sidecar', brief, s.dispose),
      if (vpn case final v?) ('vpn', brief, v.close),
      ('library', brief, library.dispose),
      ('archives', patient, backend.close),
    ],
  );

  // Android knows nothing of `exitApplication`: the activity closes itself. An
  // iPhone app cannot.
  Future<void> leave() async {
    if (Platform.isIOS) return;
    if (!Platform.isAndroid) return quit();
    if (await closing()) await NativeWindow.exit();
  }

  // The timer's "Close the app": same orderly exit as the window's.
  playback.sleepTimer.onCloseApp = () async {
    // A recording in progress outranks the timer: the app stays open.
    if (recorder?.active ?? false) return;
    await leave();
  };
  runApp(
    PalinsestraApp(
      library: library,
      playback: playback,
      video: (_) => _surface(playback, clear, drm),
      window: const NativeWindow(),
      notices: notices,
      multiview: MultiviewSupport(
        createEngine: MediaKitEngine.new,
        pluginResolver: wltv,
        rescue: playback.rescue,
        video: plainVideo,
      ),
      pip: pip,
      recorder: recorder,
      media: media,
      sync: sync,
      remote: remote,
      devices: devices,
      windows: windows,
      toOpen: toOpen,
      restored: restored,
      // On phones and TVs the chosen folders are not writable as files.
      tools: AppFolders.mobile
          ? (vpn == null && wltv == null
                ? null
                : AppTools.mobile(
                    vpn: vpn,
                    quit: leave,
                    addon: wltv as WltvAddon?,
                  ))
          : AppTools(
              backup: (folder) async {
                await settings.flush();
                await parental.flush();
                await reminders.flush();
                await media.flush();
                final dir = await AppBackup.save(
                  backend,
                  root: dataRoot,
                  folder: folder,
                );
                return dir.path;
              },
              restore: (folder) async => AppBackup.stage(folder, data),
              quit: quit,
              checkWorldLive: () async => worldLive == null
                  ? tr(
                      'The WorldLiveTV component is not in the app folder',
                      'Il componente WorldLiveTV non è nella cartella dell\'app',
                    )
                  : await worldLive.check(),
              vpn: vpn,
              updater: updater,
              addon: sidecar,
            ),
      settings: settings,
      parental: parental,
      reminders: reminders,
    ),
  );
  // The window first: on Linux the keychain stops the whole app until the user
  // answers. Then the VPNs, and only then the downloads.
  final shown = WidgetsBinding.instance.waitUntilFirstFrameRasterized.timeout(
    const Duration(seconds: 3),
    onTimeout: () {},
  );
  unawaited(library.start(network: shown.then((_) => vpn?.ready)));
  if (AppFolders.mobile) {
    AudioFocus? sound;
    if (Platform.isAndroid) {
      sound = AudioFocus(
        playback,
        webView: drm.place,
        take: NativeWindow.setAudio,
      );
      NativeWindow.onAudio(sound.told);
    }
    OutOfView(
      () => [playback],
      pip: pip,
      before: media.flush,
      elsewhere: () => drm.place.value == DrmPlace.outside,
      interrupted: () => sound?.lent ?? false,
    );
  }
  AppLifecycleListener(
    onExitRequested: () async =>
        await closing() ? AppExitResponse.exit : AppExitResponse.cancel,
  );
}

/// The player's video, with the chosen fit. The controls are ours, and only
/// `KeepAwake` keeps the screen on: when the video stops, the player's own
/// wakelock would cancel its request too, even while recording.
///
/// The clear video is removed while a protected one is being watched.
Widget _surface(PlaybackController playback, EngineSlot slot, DrmEngine drm) =>
    ValueListenableBuilder(
      valueListenable: drm.place,
      builder: (_, place, _) => place != null
          ? DrmSurface(engine: drm, playback: playback)
          : ListenableBuilder(
              listenable: Listenable.merge([slot.engine, playback.aspect]),
              builder: (_, _) {
                final engine = slot.engine.value as MediaKitEngine;
                final aspect = playback.aspect.value;
                return Video(
                  // A tile that becomes the main one brings its video along.
                  key: ObjectKey(engine),
                  controller: engine.controller,
                  pauseUponEnteringBackgroundMode: false, // see `plainVideo`
                  controls: null,
                  wakelock: false,
                  fit: switch (aspect) {
                    VideoAspect.fill => BoxFit.cover,
                    VideoAspect.stretch => BoxFit.fill,
                    _ => BoxFit.contain,
                  },
                  aspectRatio: switch (aspect) {
                    VideoAspect.wide => 16 / 9,
                    VideoAspect.classic => 4 / 3,
                    _ => null,
                  },
                );
              },
            ),
    );

/// Detached window: it lives as long as the main one does.
Future<void> _detached(String address) async {
  final DetachedLink link;
  try {
    link = await DetachedLink.connect(address);
  } on Object catch (e) {
    debugPrint(
      tr(
        'Main window not reachable: $e',
        'Finestra principale non raggiungibile: $e',
      ),
    );
    exit(1);
  }
  final clear = EngineSlot(MediaKitEngine());
  final drm = DrmEngine();
  final engine = HybridEngine(clear, drm);
  // Without waiting: the engine is only ready once the window exists.
  unawaited(link.settings.applyTo(engine));
  // The audio output can also be changed from this window's menu.
  link.settings.addListener(() => link.settings.applySound(engine));
  final playback = PlaybackController(engine, pluginResolver: link);
  playback.aspect.addListener(() => drm.setAspect(playback.aspect.value));
  Future<void> close() async {
    await engine.dispose();
    link.close();
    exit(0);
  }

  unawaited(link.closed.then((_) => close()));
  runApp(
    DetachedApp(
      link: link,
      playback: playback,
      video: (_) => _surface(playback, clear, drm),
      window: const NativeWindow(),
      onClose: close,
    ),
  );
}

/// Outside [main], so the function sent to the isolate only carries the paths
/// with it.
AppServices Function(CredentialVault) _openServices(
  String root,
  String databases,
  String cache,
) =>
    (vault) => AppServices.open(
      vault,
      dir: DataDir.resolve(root: root, databases: databases, cache: cache),
    );
