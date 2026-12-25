// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart';

/// Tutto ciò che l'app usa fuori dall'interfaccia: archivi, caricamento
/// delle playlist, guida EPG e pianificatori. Un solo oggetto, creato
/// all'avvio **nell'isolate degli archivi** (vedi `Backend`) e chiuso
/// all'uscita.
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
  });

  /// Apre (o crea) la cartella dei dati e gli archivi. [credentials] è il
  /// portachiavi del sistema, raggiunto dall'isolate principale.
  /// Su telefoni e TV [dir] è obbligatoria: la cartella la decide il sistema.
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

  /// Collega i servizi agli archivi dati (anche in memoria, per i test).
  /// Senza [catalogPath] anche il catalogo di film e serie sta in memoria.
  factory AppServices.create({
    required LibraryStore library,
    required EpgStore epg,
    required String cacheDir,
    String? catalogPath,
    CredentialVault? credentials,
    DataDir? dataDir,
    Duration tick = const Duration(minutes: 1),
  }) {
    // Senza portachiavi (test): solo in memoria, mai su disco.
    final vault = credentials ?? MemoryCredentialVault();
    final loader = PlaylistLoader(
      store: library,
      cacheDir: cacheDir,
      credentials: vault,
    );
    final updater = EpgUpdater(epg);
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

  final LibraryStore library;
  final EpgStore epg;
  final PlaylistLoader loader;
  final RefreshScheduler refresh;
  final EpgUpdater epgUpdater;
  final EpgScheduler epgScheduler;
  final CredentialVault credentials;

  /// Film e serie degli accessi Xtream Codes.
  final XtreamMedia media;
  final DataDir? dataDir;

  /// Chiave delle credenziali di una sorgente EPG nel portachiavi.
  static String epgCredentialKey(String feedName) => 'epg:$feedName';

  /// Chiave del token di amministrazione del server da cui arriva una
  /// playlist (serve solo per registrare).
  static String serverCredentialKey(String sourceId) => 'server:$sourceId';

  /// Le guide dichiarate da una playlist si gestiscono con lei.
  static bool isPlaylistGuide(String feedName) =>
      feedName.startsWith('playlist:');

  /// Una guida dichiarata da una playlist passa dalla VPN della playlist.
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

/// Richiesta vera per una sorgente EPG: segnaposto sostituiti con le
/// credenziali del portachiavi, valori segreti da mascherare negli errori.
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
