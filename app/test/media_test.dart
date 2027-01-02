// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/media_library.dart';
import 'package:palinsestra/src/parental.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/media_page.dart';
import 'package:storage_core/language.dart';

import 'helpers.dart';

/// If present, the list of the episodes waits for it.
Completer<void>? episodes;

/// A fake Xtream Codes server: one channel, 200 films, one series.
Future<HttpServer> fakeXtream() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final q = req.uri.queryParameters;
    if (q['action'] == 'get_series_info') await episodes?.future;
    Object? answer = switch (q['action']) {
      null => {
        'user_info': {'auth': 1, 'status': 'Active'},
      },
      'get_live_streams' => [
        {'stream_id': 1, 'name': 'Canale'},
      ],
      'get_vod_categories' => [
        {'category_id': '1', 'category_name': 'Commedie'},
        {'category_id': '2', 'category_name': 'XXX'},
      ],
      'get_vod_streams' => [
        for (var i = 1; i <= 200; i++)
          {
            'stream_id': i,
            'name': i == 2
                ? 'Un film dal titolo tanto lungo da non stare su due righe'
                : 'Film $i',
            'category_id': i == 200 ? '2' : '1',
            'rating': '7',
            'container_extension': 'mkv',
          },
      ],
      'get_series_categories' => [
        {'category_id': '9', 'category_name': 'Gialli'},
      ],
      'get_series' => [
        {'series_id': 50, 'name': 'Il faro', 'category_id': '9'},
      ],
      'get_vod_info' => {
        'info': {'plot': 'Una trama.', 'duration_secs': 6000},
      },
      'get_series_info' => {
        'episodes': {
          '1': [
            for (var i = 1; i <= 3; i++)
              {'id': '${500 + i}', 'episode_num': i, 'title': 'Parte $i'},
          ],
        },
      },
      _ => <Object?>[],
    };
    req.response.write(jsonEncode(answer));
    await req.response.close();
  });
  return server;
}

typedef Setup = ({
  Backend backend,
  LibraryController library,
  FakeEngine engine,
  PlaybackController playback,
  AppSettings settings,
  MediaLibrary media,
  Directory dir,
  Future<void> Function() close,
});

Future<Setup> setup() async {
  HttpOverrides.global = null;
  final server = await fakeXtream();
  final t = await testBackend();
  final library = LibraryController(t.backend);
  await library.addXtream(
    name: 'Casa',
    login: XtreamLogin(
      Uri.parse('http://127.0.0.1:${server.port}/'),
      'io',
      'segreta',
    ),
  );
  final engine = FakeEngine();
  final playback = PlaybackController(engine);
  final settings = AppSettings();
  final media = MediaLibrary(
    library: library,
    playback: playback,
    settings: settings,
    file: File('${t.dir.path}/viewing.json'),
    tick: const Duration(milliseconds: 20),
    seekRetry: const Duration(milliseconds: 5),
  );
  await media.update(media.sources.single);
  return (
    backend: t.backend,
    library: library,
    engine: engine,
    playback: playback,
    settings: settings,
    media: media,
    dir: t.dir,
    close: () async {
      media.dispose();
      playback.dispose();
      library.dispose();
      await t.backend.close();
      await server.close(force: true);
      t.dir.deleteSync(recursive: true);
    },
  );
}

Timeline at(int seconds, [int end = 6000]) => Timeline(
  position: Duration(seconds: seconds),
  start: Duration.zero,
  end: Duration(seconds: end),
  live: false,
);

void main() {
  Future<void> pause([int ms = 80]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  test(
    'film: resumes where it was, and near the end it counts as watched',
    () async {
      final s = await setup();
      addTearDown(s.close);
      final m = s.media;
      final id = m.sources.single.id;
      final film = (await m.titles(
        CatalogQuery(sourceId: id, kind: MediaKind.movie),
        offset: 0,
        limit: 1,
      )).single;
      await m.playMovie(film);
      expect(s.engine.opened.last, endsWith('/movie/io/segreta/1.mkv'));
      s.engine.line = at(5);
      s.engine.ready();
      await pause();
      expect(s.engine.seeks, isEmpty);
      expect(m.continueWatching, isEmpty, reason: 'just begun');
      s.engine.line = at(1500);
      await pause();
      await s.playback.stop();
      expect(m.continueWatching.single.position.inSeconds, 1500);

      // Reopens: waits to know how long it is, then jumps.
      s.engine.line = null;
      await m.resume(m.continueWatching.single);
      s.engine.ready();
      await pause(30);
      expect(s.engine.seeks, isEmpty);
      s.engine.line = at(0);
      await pause(40);
      expect(s.engine.seeks.single.inSeconds, 1497);

      // The connection drops halfway: it reopens and resumes.
      s.engine.line = at(2000);
      await pause();
      final opened = s.engine.opened.length;
      s.engine.end();
      await pause(20);
      expect(s.engine.opened.length, opened + 1);
      s.engine.ready();
      await pause();
      expect(s.engine.seeks.last.inSeconds, 1997);

      s.engine.line = at(5990);
      await pause();
      expect(m.entry(id, MediaKind.movie, 1)!.watched, isTrue);
      expect(m.continueWatching, isEmpty);

      // No password in the file.
      await m.flush();
      final text = File('${s.dir.path}/viewing.json').readAsStringSync();
      expect(text, isNot(contains('segreta')));
      final again = await MediaLibrary.load(
        File('${s.dir.path}/viewing.json'),
        library: s.library,
        playback: s.playback,
        settings: s.settings,
      );
      expect(again.entry(id, MediaKind.movie, 1)!.watched, isTrue);
      again.dispose();
      // A film is not "the last channel".
      expect(s.settings.lastChannel, isNull);
    },
  );

  test('film that drops twice at the same point: it says so', () async {
    final s = await setup();
    addTearDown(s.close);
    final m = s.media;
    final film = (await m.titles(
      CatalogQuery(sourceId: m.sources.single.id, kind: MediaKind.movie),
      offset: 0,
      limit: 1,
    )).single;
    await m.playMovie(film);
    s.engine.line = at(2000);
    s.engine.ready();
    await pause();
    s.engine.end();
    await pause(20);
    s.engine.ready();
    await pause();
    final opened = s.engine.opened.length;
    s.engine.end();
    await pause(20);
    expect(s.engine.opened, hasLength(opened));
    expect(s.playback.state, PlaybackState.failed);
    expect(s.playback.message, contains('La connessione è caduta'));
    // "Try again", from there.
    await s.playback.retryNow();
    s.engine
      ..seeks.clear()
      ..ready();
    await pause();
    expect(s.engine.seeks.single.inSeconds, 1997);
  });

  /// A film left at 3000 seconds of 6000, and opened again.
  Future<(Setup, WatchEntry Function())> resumed({
    required Timeline? line,
  }) async {
    final s = await setup();
    addTearDown(s.close);
    final m = s.media;
    final id = m.sources.single.id;
    final film = (await m.titles(
      CatalogQuery(sourceId: id, kind: MediaKind.movie),
      offset: 0,
      limit: 1,
    )).single;
    await m.playMovie(film);
    s.engine.line = at(3000);
    s.engine.ready();
    await pause();
    await s.playback.stop();
    expect(m.continueWatching.single.position.inSeconds, 3000);
    s.engine.line = line;
    await m.resume(m.continueWatching.single);
    s.engine.ready();
    return (s, () => m.entry(id, MediaKind.movie, 1)!);
  }

  test('rating with the decimal sign of the language', () {
    expect(withLanguage('it', () => formatRating(7.5)), '7,5');
    expect(withLanguage('en', () => formatRating(7.5)), '7.5');
  });

  test('film resumed and closed at once by the source: point kept', () async {
    final (s, entry) = await resumed(line: null);
    s.engine.end();
    await pause();
    expect(entry().watched, isFalse, reason: 'nobody saw the end');
    expect(entry().position.inSeconds, 3000);
    expect(s.media.continueWatching, hasLength(1));
  });

  test('film resumed, a short clip in its place: point kept', () async {
    // "Too many connections": ten seconds.
    final (s, entry) = await resumed(line: at(0, 10));
    await pause(300);
    s.engine.line = at(10, 10);
    await pause();
    s.engine.end();
    await pause();
    expect(entry().watched, isFalse);
    expect(entry().position.inSeconds, 3000);
  });

  test('film resumed, its length arrives late: it still goes there', () async {
    final (s, entry) = await resumed(line: null);
    // 40 attempts of [seekRetry]: 10 seconds in the app.
    await pause(600);
    s.engine.line = at(20);
    await pause();
    expect(s.engine.seeks.single.inSeconds, 2997);
    expect(entry().position.inSeconds, 3000);
    // The jump did not work: the beginning is not written over the point.
    s.engine.end();
    await pause();
    expect(entry().position.inSeconds, 3000);
    expect(entry().watched, isFalse);
    // Moved by hand: from here on that is the point.
    s.engine.line = at(700);
    await pause();
    expect(entry().position.inSeconds, 700);
  });

  test('film resumed, then moved back by hand: the new point counts', () async {
    final (s, entry) = await resumed(line: at(0));
    await pause();
    s.engine.line = at(2998);
    await pause();
    s.engine.line = at(700);
    await pause();
    expect(s.engine.seeks, hasLength(1), reason: 'it does not insist');
    expect(entry().position.inSeconds, 700);
  });

  test(
    'an episode starts without waiting for the list of the others',
    () async {
      final s = await setup();
      addTearDown(s.close);
      final m = s.media;
      episodes = Completer();
      addTearDown(() => episodes = null);
      await m.resume(
        WatchEntry(
          sourceId: m.sources.single.id,
          kind: MediaKind.series,
          id: 501,
          title: 'Parte 1',
          seriesId: 50,
          seriesName: 'Il faro',
          season: 1,
          number: 1,
          format: 'mp4',
          at: DateTime.now(),
        ),
      );
      expect(s.engine.opened.last, endsWith('/501.mp4'));
      expect(m.neighbour(1), isNull);
      episodes!.complete();
      await untilNotified(m);
      expect(m.neighbour(1)!.id, 502);
    },
  );

  test('a film marked as not watched is not half watched', () async {
    final (s, entry) = await resumed(line: null);
    s.media.setWatched(entry(), true);
    expect(s.media.continueWatching, isEmpty);
    s.media.setWatched(entry(), false);
    expect(s.media.continueWatching, isEmpty, reason: 'nothing to resume');
  });

  test('series: next episode, "Continue watching", another user', () async {
    final s = await setup();
    addTearDown(s.close);
    final m = s.media;
    final id = m.sources.single.id;
    final serie = (await m.titles(
      CatalogQuery(sourceId: id, kind: MediaKind.series),
      offset: 0,
      limit: 1,
    )).single;
    final d = await m.details(serie);
    await m.playEpisode(serie, d, d.seasons.single.episodes.first);
    expect(s.engine.opened.last, endsWith('/series/io/segreta/501.mp4'));
    expect(s.playback.channel!.name, 'Il faro · S1 E1 · Parte 1');
    expect(m.neighbour(-1), isNull);
    expect(m.neighbour(1)!.id, 502);
    s.engine.line = at(100, 100);
    s.engine.ready();
    await pause();
    final next = m.continueWatching.single;
    expect((next.id, next.position), (502, Duration.zero));
    await m.playNeighbour(1);
    expect(s.engine.opened.last, endsWith('/502.mp4'));
    // The "Continue" row also brings back the episode list.
    await m.resume(next);
    await pause();
    expect(m.neighbour(1)!.id, 503);
    s.settings.addUser('Altro');
    expect(m.continueWatching, isEmpty);
  });

  test('a user keeps what they have until they are removed', () async {
    final s = await setup();
    addTearDown(s.close);
    final file = File('${s.dir.path}/other.json')
      ..writeAsStringSync(
        '{"users": {"u1": {"entries": [], "list": [{"source": "s", '
        '"kind": "movie", "id": 7, "name": "Il film di Anna"}]}}}',
      );
    // The settings were lost: they no longer know Anna.
    final settings = AppSettings();
    final media = await MediaLibrary.load(
      file,
      library: s.library,
      playback: s.playback,
      settings: settings,
    );
    addTearDown(media.dispose);
    await media.flush();
    expect(file.readAsStringSync(), contains('Il film di Anna'));

    final bea = settings.addUser('Bea')!;
    media.toggleMyList(
      MediaTitle(
        sourceId: 's',
        kind: MediaKind.movie,
        id: 8,
        name: 'Il film di Bea',
      ),
    );
    await media.flush();
    expect(file.readAsStringSync(), contains('Il film di Bea'));
    settings.removeUser(bea.id);
    await media.flush();
    expect(
      file.readAsStringSync(),
      allOf(contains('Il film di Anna'), isNot(contains('Il film di Bea'))),
    );
  });

  test('parental control: adult categories and PIN', () async {
    final s = await setup();
    addTearDown(s.close);
    final p = ParentalControl();
    addTearDown(p.dispose);
    expect(p.hidesName('XXX'), isFalse);
    await p.setPin('1234');
    expect(p.hidesName('XXX'), isTrue);
    expect(p.hidesName('Commedie'), isFalse);
    final id = s.media.sources.single.id;
    final last = (await s.media.titles(
      CatalogQuery(sourceId: id, kind: MediaKind.movie, categoryId: '2'),
      offset: 0,
      limit: 1,
    )).single;
    await s.media.playMovie(last);
    expect(p.requiresPin(s.playback.channel!, s.library.library!), isTrue);
  });

  for (final (name, size, scale) in [
    ('desktop', const Size(1280, 800), 1.0),
    ('telefono, testo doppio', const Size(420, 900), 2.0),
  ]) {
    testWidgets('catalogue and pages: $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final semantics = tester.ensureSemantics();
      final s = (await tester.runAsync(setup))!;
      Future<void> settle([int times = 6]) async {
        for (var i = 0; i < times; i++) {
          await tester.runAsync(() => pause(20));
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> accessible() async {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      }

      await tester.pumpWidget(
        PalinsestraApp(
          library: s.library,
          playback: s.playback,
          media: s.media,
          settings: s.settings,
          video: (_) => const SizedBox(),
        ),
      );
      await settle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await settle(10);
      expect(find.text('Film e serie'), findsOneWidget);
      expect(find.text('Film 1'), findsOneWidget);
      expect(find.text('Film 190'), findsNothing, reason: 'a single page');
      await accessible();

      await tester.enterText(find.byKey(const Key('media-search')), 'film 19');
      await tester.pump(const Duration(milliseconds: 300));
      await settle();
      expect(find.text('12 risultati'), findsOneWidget);
      await tester.tap(find.text('Film 19'));
      await settle(10);
      expect(find.text('Una trama.'), findsOneWidget);
      await accessible();
      await tester.tap(find.byKey(const Key('media-my-list')));
      await settle();
      expect(find.text('Nella mia lista'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle();
      await tester.tap(find.text('Film 19'));
      await settle();
      // Without touching anything else: Enter (or the remote control's OK)
      // starts the film.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle();
      expect(s.engine.opened.last, endsWith('/19.mkv'));
      expect(find.byKey(const Key('media-play')), findsNothing);

      // Next channel: you do not leave the film by mistake.
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await settle();
      expect(s.playback.channel!.name, 'Film 19');

      // The catalogue is found as it was; then the series.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await settle();
      expect(find.text('12 risultati'), findsOneWidget);
      await tester.tap(find.byTooltip('Cancella la ricerca'));
      await tester.tap(find.text('Serie'));
      await settle();
      await tester.tap(find.text('Il faro'));
      await settle(10);
      expect(find.text('Guarda S1 E1'), findsOneWidget);
      await accessible();
      await tester.scrollUntilVisible(
        find.text('Parte 2'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Parte 2'));
      await settle();
      expect(s.engine.opened.last, endsWith('/502.mp4'));
      s.engine.line = at(100);
      s.engine.ready();
      await settle();
      expect(find.byKey(const Key('player-episode-after')), findsOneWidget);
      await tester.tap(find.byKey(const Key('player-episode-after')));
      await settle();
      expect(s.engine.opened.last, endsWith('/503.mp4'));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(s.close);
      semantics.dispose();
    });
  }
}
