// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart';

import 'logo_collection.dart';

/// Everything the app uses outside the interface: databases, playlist loading,
/// EPG guide and schedulers. A single object, created at startup **in the
/// databases' isolate** (see `Backend`) and closed on exit.
final class AppServices {
  AppServices({
    required this.library,
    required this.epg,
    required this.loader,
    required this.refresh,
    required this.epgUpdater,
    required this.epgScheduler,
    required this.credentials,
    required this.media,
    this.dataDir,
  }) : logos =
           dataDir == null || Platform.environment['PALINSESTRA_LOGOS'] == 'no'
           ? null
           : LogoCollection(dataDir.cache);

  /// `null` in the tests (`PALINSESTRA_LOGOS=no`): nothing is downloaded.
  final LogoCollection? logos;

  /// Opens (or creates) the data folder and the databases. [credentials] is the
  /// system keychain, reached through the main isolate. On phones and TVs [dir]
  /// is mandatory: the system decides the folder.
  factory AppServices.open(CredentialVault credentials, {DataDir? dir}) {
    dir = (dir ?? DataDir.resolve())..ensure();
    return AppServices.create(
      library: LibraryStore.openIn(dir),
      epg: EpgStore.openIn(dir),
      cacheDir: '${dir.cache}/playlists',
      catalogPath: '${dir.cache}/${XtreamCatalog.fileName}',
      credentials: credentials,
      dataDir: dir,
    );
  }

  /// Connects the services to the given databases (in-memory ones too, for the
  /// tests). Without [catalogPath] the film and series catalogue is in memory
  /// too.
  factory AppServices.create({
    required LibraryStore library,
    required EpgStore epg,
    required String cacheDir,
    String? catalogPath,
    CredentialVault? credentials,
    DataDir? dataDir,
    Duration tick = const Duration(minutes: 1),
  }) {
    // Without a keychain (tests): in memory only, never on disk.
    final vault = credentials ?? MemoryCredentialVault();
    final loader = PlaylistLoader(
      store: library,
      cacheDir: cacheDir,
      credentials: vault,
    );
    final downloads = dataDir == null
        ? null
        : Directory('${dataDir.cache}/guides');
    if (downloads != null) _removeLeftovers(downloads);
    final updater = EpgUpdater(epg, tempDir: downloads);
    return AppServices(
      library: library,
      epg: epg,
      loader: loader,
      refresh: RefreshScheduler(store: library, loader: loader, tick: tick),
      epgUpdater: updater,
      epgScheduler: EpgScheduler(
        store: epg,
        updater: updater,
        tick: tick,
        resolve: (feed) => resolveEpgRequest(vault, feed),
        route: guideRoute,
      ),
      credentials: vault,
      media: XtreamMedia(vault, path: catalogPath),
      dataDir: dataDir,
    );
  }

  /// Guides left halfway by an abrupt stop. Those of today stay: another copy of
  /// the app may be downloading them.
  static void _removeLeftovers(Directory folder) {
    try {
      final old = DateTime.now().subtract(const Duration(days: 1));
      for (final x in folder.listSync()) {
        if (x.statSync().modified.isBefore(old)) x.deleteSync(recursive: true);
      }
    } on FileSystemException {
      // It does not exist yet, or it will be tried again next time.
    }
  }

  final LibraryStore library;
  final EpgStore epg;
  final PlaylistLoader loader;
  final RefreshScheduler refresh;
  final EpgUpdater epgUpdater;
  final EpgScheduler epgScheduler;
  final CredentialVault credentials;

  /// Films and series of the Xtream Codes accounts.
  final XtreamMedia media;
  final DataDir? dataDir;

  /// Key of an EPG source's credentials in the keychain.
  static String epgCredentialKey(String feedName) => 'epg:$feedName';

  /// Key of the administration token of the server a playlist comes from (only
  /// needed to record).
  static String serverCredentialKey(String sourceId) => 'server:$sourceId';

  /// The guides declared by a playlist are managed with it.
  static bool isPlaylistGuide(String feedName) =>
      feedName.startsWith('playlist:');

  /// A guide declared by a playlist goes through the playlist's VPN.
  static List<String> guideRoute(String feedName) => [
    if (_ofPlaylist.firstMatch(feedName) case final m?)
      RouteTarget.source(m[1]!),
  ];
  static final _ofPlaylist = RegExp(r'^playlist:(.+?)(?::\d+)?$');

  Future<void> close() async {
    await refresh.dispose();
    await epgScheduler.dispose();
    loader.close();
    media.close();
    epgUpdater.close();
    library.close();
    epg.close();
  }
}

/// Real request for an EPG source: placeholders replaced with the keychain's
/// credentials, secret values to mask in errors.
Future<EpgRequest> resolveEpgRequest(
  CredentialVault vault,
  EpgFeed feed,
) async {
  final creds =
      await vault.read(AppServices.epgCredentialKey(feed.name)) ??
      const SourceCredentials();
  return EpgRequest(
    Uri.parse(creds.expand(feed.location)),
    headers: creds.headersFor(feed.location),
    secrets: creds.secrets,
  );
}
