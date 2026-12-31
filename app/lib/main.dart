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
        ChannelNode,
        CredentialVault,
        PluginResolver,
        WltvCatalog,
        WltvSidecar,
        WltvSidecarConfig;
import 'package:storage_core/storage_core.dart' show DataDir;

import 'src/android_wltv.dart';
import 'src/app_tools.dart';
import 'src/backup.dart';
import 'src/detached.dart';
import 'src/device_class.dart';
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
import 'src/updater.dart';
import 'src/vpn.dart';
import 'src/window.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (Platform.isLinux) unawaited(NativeWindow.watchSystemDark());
  // Una finestra staccata non apre archivi: le basta quella principale.
  if (Platform.environment[DetachedWindows.variable] case final address?) {
    return _detached(address);
  }
  final folders = await AppFolders.find();
  final data = folders.data;
  // Una copia sola: se è già aperta, le si passa la playlist e basta.
  final toOpen = ValueNotifier<String?>(SingleInstance.playlistIn(args));
  SingleInstance? instance;
  if (!AppFolders.mobile) {
    try {
      instance = await SingleInstance.claim(data.root, playlist: toOpen.value);
      if (instance == null) exit(0);
      instance.onOpen = (playlist) {
        unawaited(const NativeWindow().present());
        if (playlist != null) toOpen.value = playlist;
      };
    } on IOException catch (e) {
      debugPrint('Controllo delle copie aperte non riuscito: $e');
    }
  }
  // Un ripristino scelto l'altra volta va fatto ad archivi chiusi.
  try {
    AppBackup.applyPending(data);
  } on Object catch (e) {
    debugPrint('Ripristino non riuscito: $e');
  }
  // Archivi e pianificatori nel loro isolate; il portachiavi resta qui.
  final secrets = SystemSecretStore();
  final backend = await Backend.spawn(
    _openServices(data.root, data.databases, data.cache),
    credentials: KeychainVault(secrets),
  );
  final logos = LogoCache(
    Directory('${data.cache}${Platform.pathSeparator}loghi'),
    // Ci stanno anche le locandine di film e serie.
    maxTotal: 300 * 1000 * 1000,
  );
  LogoCache.instance = logos;
  unawaited(logos.trim());
  final clear = EngineSlot(MediaKitEngine());
  final drm = DrmEngine(
    host: DrmHost(
      windowProfile: '${data.cache}${Platform.pathSeparator}player-window',
    ),
  );
  final engine = HybridEngine(clear, drm);
  final library = LibraryController(backend);
  final dataRoot = data.root;
  // Sidecar WorldLiveTV: parte solo al primo canale plugin:// (serve Python 3).
  final wltvConfig = WltvSidecarConfig.discover(
    environment: {'PALINSESTRA_DATA_DIR': dataRoot},
  );
  final sidecar = wltvConfig == null ? null : WltvSidecar(wltvConfig);
  // Su Android il componente gira dentro l'app, nel Python incorporato.
  final PluginResolver? wltv = Platform.isAndroid
      ? AndroidWltv(dataDir: dataRoot, cacheDir: data.cache)
      : sidecar;
  final worldLive = wltv as WltvCatalog?;
  library.worldLive = worldLive;
  final playback = PlaybackController(engine, pluginResolver: wltv);
  playback.aspect.addListener(() => drm.setAspect(playback.aspect.value));
  // Preferenze dell'interfaccia nella cartella dei dati (stessa del backend).
  final root = '$dataRoot${Platform.pathSeparator}';
  final settings = await AppSettings.load(File('${root}settings.json'));
  drm.preferOutside = () =>
      settings.tvUi == TvUi.always || settings.tvUi == TvUi.auto && isTvDevice;
  library.worldLiveFile = File('${root}worldlive.json');
  // Prima del primo download, e a ogni cambio.
  var network = (settings.proxy, settings.networkTimeout, settings.userAgent);
  await backend.setNetwork(settings.network);
  settings.addListener(() {
    final now = (settings.proxy, settings.networkTimeout, settings.userAgent);
    if (now == network) return;
    network = now;
    unawaited(backend.setNetwork(settings.network));
  });
  // Anche le VPN prima del primo download: ognuno deve già sapere da dove
  // passare.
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
    controls: null,
    wakelock: _videoWakelock,
  );
  final pip = PipSession(
    main: playback,
    mainSlot: clear,
    createEngine: MediaKitEngine.new,
    video: plainVideo,
    settings: settings,
  );
  final parental = await ParentalControl.load(File('${root}parental.json'));
  final reminders = await Reminders.load(File('${root}reminders.json'));
  final sync = DeviceSync(
    library: library,
    reminders: reminders,
    file: File('${root}sync.json'),
  );
  // Le playlist si gestiscono anche da un altro dispositivo, o dal server. La
  // porta si apre solo se si chiede un codice o se c'è chi è collegato.
  final remote = await RemoteLists.load(
    File('${root}remote.json'),
    library: library,
    vpn: vpn,
    user: () => settings.user.id,
  );
  // Chi fa le modifiche, per la cronologia delle versioni.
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
  );
  // Se la rete locale non lo permette si guarda lo stesso, senza registrare.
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
    debugPrint('Registrazioni non disponibili: $e');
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
  // "Chiudi l'app" del timer: stessa uscita ordinata della finestra.
  playback.sleepTimer.onCloseApp = () async {
    // Una registrazione in corso vale più del timer: l'app resta aperta.
    if (recorder?.active ?? false) return;
    await quit();
  };
  runApp(
    PalinsestraApp(
      library: library,
      playback: playback,
      video: (_) => _surface(playback, clear, drm),
      window: const NativeWindow(),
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
      // Su telefoni e TV le cartelle scelte non sono scrivibili come file.
      tools: AppFolders.mobile
          ? (vpn == null ? null : AppTools.mobile(vpn: vpn))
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
                  ? 'Il componente WorldLiveTV non è nella cartella dell\'app'
                  : await worldLive.check(),
              vpn: vpn,
              updater: updater,
            ),
      settings: settings,
      parental: parental,
      reminders: reminders,
    ),
  );
  unawaited(library.start());
  if (AppFolders.mobile) {
    // App non più in vista: si lascia il collegamento alla sorgente, e al
    // ritorno si riprende da lì. Una registrazione in corso invece continua.
    ChannelNode? left;
    AppLifecycleListener(
      onHide: () {
        if (recorder?.active ?? false) return;
        unawaited(media.flush());
        left = playback.channel;
        unawaited(playback.stopAll());
      },
      onShow: () {
        if (left case final c?) unawaited(playback.play(c));
        left = null;
      },
    );
  }
  // Alla chiusura: archivi chiusi in ordine (journal e WAL puliti).
  AppLifecycleListener(
    onExitRequested: () async {
      if (recorder case final r?) {
        if (r.active && !(await r.confirmExit?.call() ?? true)) {
          return AppExitResponse.cancel;
        }
        await r.close();
      }
      updater?.dispose();
      // Da qui chi riapre l'app parte davvero.
      await instance?.close();
      await settings.flush();
      await parental.flush();
      await reminders.flush();
      await media.flush();
      media.dispose();
      sync.dispose();
      devices.sync?.dispose();
      remote.dispose();
      devices.dispose();
      await windows?.close();
      pip.dispose();
      await engine.dispose();
      await sidecar?.dispose();
      await vpn?.close();
      library.dispose();
      await backend.close();
      return AppExitResponse.exit;
    },
  );
}

/// Schermo acceso chiesto anche dal lettore. Su Linux no: ripete la richiesta e
/// ne annulla solo l'ultima, così lo schermo resterebbe acceso anche a video
/// fermo. Ci pensa già `KeepAwake`.
final _videoWakelock = !Platform.isLinux;

/// Video del player, con l'adattamento scelto. I controlli sono nostri.
///
/// Il video in chiaro si toglie mentre se ne guarda uno protetto.
Widget _surface(PlaybackController playback, EngineSlot slot, DrmEngine drm) =>
    ValueListenableBuilder(
      valueListenable: drm.place,
      builder: (_, place, _) => place != null
          ? DrmSurface(engine: drm)
          : ListenableBuilder(
              listenable: Listenable.merge([slot.engine, playback.aspect]),
              builder: (_, _) {
                final engine = slot.engine.value as MediaKitEngine;
                final aspect = playback.aspect.value;
                return Video(
                  // Un riquadro diventato grande porta con sé il suo video.
                  key: ObjectKey(engine),
                  controller: engine.controller,
                  controls: null,
                  wakelock: _videoWakelock,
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

/// Finestra staccata: vive finché c'è quella principale.
Future<void> _detached(String address) async {
  final DetachedLink link;
  try {
    link = await DetachedLink.connect(address);
  } on Object catch (e) {
    debugPrint('Finestra principale non raggiungibile: $e');
    exit(1);
  }
  final clear = EngineSlot(MediaKitEngine());
  final drm = DrmEngine();
  final engine = HybridEngine(clear, drm);
  // Senza aspettare: il motore è pronto solo quando la finestra c'è.
  unawaited(link.settings.applyTo(engine));
  // L'uscita audio si cambia anche dal menù di questa finestra.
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

/// Fuori da [main], così la funzione mandata all'isolate porta con sé solo i
/// percorsi.
AppServices Function(CredentialVault) _openServices(
  String root,
  String databases,
  String cache,
) =>
    (vault) => AppServices.open(
      vault,
      dir: DataDir.resolve(root: root, databases: databases, cache: cache),
    );
