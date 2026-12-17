// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart';

import 'keychain_vault.dart';

/// Tutto ciò che l'app usa fuori dall'interfaccia: archivi, caricamento
/// delle playlist, guida EPG e pianificatori. Un solo oggetto, creato
/// all'avvio e chiuso all'uscita.
final class AppServices {
  AppServices({
    required this.library,
    required this.epg,
    required this.loader,
    required this.refresh,
    required this.epgUpdater,
    required this.epgScheduler,
    required this.credentials,
    this.dataDir,
  });

  /// Apre (o crea) la cartella dei dati e gli archivi.
  factory AppServices.open() {
    final dir = DataDir.resolve()..ensure();
    return AppServices.create(
      library: LibraryStore.openIn(dir),
      epg: EpgStore.openIn(dir),
      cacheDir: '${dir.cache}/playlists',
      credentials: KeychainVault(SystemSecretStore()),
      dataDir: dir,
    );
  }

  /// Collega i servizi agli archivi dati (anche in memoria, per i test).
  factory AppServices.create({
    required LibraryStore library,
    required EpgStore epg,
    required String cacheDir,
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
      ),
      credentials: vault,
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
  final DataDir? dataDir;

  /// Toglie dal portachiavi le credenziali di sorgenti che non esistono più.
  Future<void> pruneCredentials() async {
    final vault = credentials;
    if (vault is! KeychainVault) return;
    await vault.prune({
      for (final s in library.sources()) s.id,
      for (final f in epg.feeds()) epgCredentialKey(f.name),
    });
  }

  /// Chiave delle credenziali di una sorgente EPG nel portachiavi.
  static String epgCredentialKey(String feedName) => 'epg:$feedName';

  Future<void> close() async {
    await refresh.dispose();
    await epgScheduler.dispose();
    loader.close();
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
