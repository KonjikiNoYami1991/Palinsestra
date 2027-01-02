// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';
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
  ///
  /// A damaged archive does not keep the program from starting: the library
  /// starts again from its last copy (its own, one a day, or those in the
  /// folders [copies]), the guide is downloaded again. What happened is in
  /// [notices].
  factory AppServices.open(
    CredentialVault credentials, {
    DataDir? dir,
    List<String> copies = const [],
  }) {
    final data = dir = (dir ?? DataDir.resolve())..ensure();
    final notices = <String>[];
    final libraryPath = data.databasePath(LibraryStore.fileName);
    final safe = '$libraryPath.safe';
    final library = openOrRepair(
      libraryPath,
      () => LibraryStore.openIn(data),
      copies: () => [
        safe,
        for (final c in copies)
          if (Directory(c) case final d when d.existsSync())
            for (final f in d.listSync().whereType<File>())
              if (f.path.endsWith('.db')) f.path,
      ],
      log: notices.add,
    );
    final epg = openOrRepair(
      data.databasePath(EpgStore.fileName),
      () {
        final epg = EpgStore.openIn(data);
        try {
          // Needed right away: if not even these can be read it starts again.
          epg.sourceInfos();
          return epg;
        } on Object {
          epg.close();
          rethrow;
        }
        // Not checked: it can be very large, and everyone waits for the opening.
        // Damage deeper inside is found by whoever reads it: see [heal].
      },
      check: false,
      log: notices.add,
    );
    final services = AppServices.create(
      library: library,
      epg: epg,
      cacheDir: '${dir.cache}/playlists',
      catalogPath: '${dir.cache}/${XtreamCatalog.fileName}',
      credentials: credentials,
      dataDir: dir,
    );
    services.notices.addAll(notices);
    epg.feeds().any((f) => !isPlaylistGuide(f.name))
        ? services.rememberGuides()
        : services._restoreGuides();
    services._findPicked();
    services._copying = Timer(const Duration(seconds: 30), () {
      try {
        library.keepSafeCopy(safe);
      } on Exception catch (e) {
        stderr.writeln(tr('Copy failed: $e', 'Copia non riuscita: $e'));
      }
    });
    return services;
  }

  /// What the user should know about the opening (damaged archives).
  final notices = <String>[];
  Timer? _copying;

  /// Writes the guides chosen by the user in the library too, which has backups:
  /// the guide's database has none.
  void rememberGuides() {
    final now = jsonEncode([
      for (final f in epg.feeds())
        if (!isPlaylistGuide(f.name))
          {
            'name': f.name,
            'kind': f.kind.name,
            'location': f.location,
            'refresh': ?f.refreshInterval?.inSeconds,
            if (f.mirrors.isNotEmpty) 'mirrors': f.mirrors,
          },
    ]);
    if (library.guides != now) library.guides = now;
  }

  void _restoreGuides() {
    try {
      for (final g in jsonDecode(library.guides ?? '[]') as List<Object?>) {
        final j = g! as Map<String, Object?>;
        epg.saveFeed(
          EpgFeed(
            name: j['name']! as String,
            kind: EpgFeedKind.values.byName(j['kind']! as String),
            location: j['location']! as String,
            refreshInterval: switch (j['refresh']) {
              final int s => Duration(seconds: s),
              _ => null,
            },
            mirrors: [...?(j['mirrors'] as List<Object?>?)?.cast<String>()],
          ),
        );
      }
    } on Object catch (e) {
      stderr.writeln(
        tr('Guides not restored: $e', 'Guide non ripristinate: $e'),
      );
    }
  }

  /// Files chosen on a phone are copied to `<data>/file`, and iOS may move the
  /// data at an update of the app: they are looked for where they are now.
  void _findPicked() {
    final here = '${dataDir!.root}/file';
    if (!Directory(here).existsSync()) return;
    String? moved(String location) {
      if (!File(location).parent.path.endsWith('/file')) return null;
      if (File(location).existsSync()) return null;
      final now = '$here/${location.split('/').last}';
      return File(now).existsSync() ? now : null;
    }

    for (final s in library.sources()) {
      if (s.kind != SourceKind.file) continue;
      if (moved(s.location) case final now?) {
        library.saveSource(s.copyWith(location: now));
      }
    }
    for (final f in epg.feeds()) {
      if (f.kind != EpgFeedKind.file) continue;
      if (moved(f.location) case final now?) {
        epg.saveFeed(
          EpgFeed(
            name: f.name,
            kind: f.kind,
            location: now,
            refreshInterval: f.refreshInterval,
            mirrors: f.mirrors,
          ),
        );
        rememberGuides();
      }
    }
  }

  /// After error [e] of a query: a damaged guide is emptied and downloaded
  /// again right away, a damaged library is repaired at the next start.
  void heal(Object e) {
    if (!isDamaged(e)) return;
    if (!epg.sound) {
      epg.reset();
      _restoreGuides();
      unawaited(epgScheduler.refresh());
      stderr.writeln(
        tr(
          'The TV guide archive was damaged: it is downloaded again',
          'L\'archivio della guida TV era rovinato: si riscarica',
        ),
      );
    } else if (dataDir case final d?) {
      suspect(d.databasePath(LibraryStore.fileName));
    }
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
    late final AppServices services;
    return services = AppServices(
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
        onError: (e) => services.heal(e),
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
    _copying?.cancel();
    // Together: both give up what they are downloading.
    await Future.wait([refresh.dispose(), epgScheduler.dispose()]);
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
