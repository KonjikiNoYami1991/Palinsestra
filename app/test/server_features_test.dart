// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// With a Palinsestra server linked the app offers everything the server
// provides: films and series, shared watched state, recordings and rules.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/local_recorder.dart';
import 'package:palinsestra/src/media_library.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/server_recorder.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/record_now.dart';
import 'package:palinsestra/src/ui/server_recordings.dart';

import 'helpers.dart';

final _channel = '1'.padLeft(20, '0');

class _Server {
  _Server({this.films = true});

  final bool films;
  late final HttpServer http;
  final viewing = {
    'entries': <String, Map<String, Object?>>{},
    'list': <String, Map<String, Object?>>{},
  };
  var recordings = <Map<String, Object?>>[];
  var rules = <Map<String, Object?>>[];
  final asked = <String>[];

  /// `false`: a recording in progress cannot be stopped.
  var stops = true;

  String get base => 'http://127.0.0.1:${http.port}';

  List<Map<String, Object?>> alerts = [];

  Future<void> start() async {
    http = await HttpServer.bind('127.0.0.1', 0);
    http.listen((r) async {
      final body = await utf8.decodeStream(r);
      final auth = r.headers.value('authorization');
      final path = r.uri.path;
      if (path.startsWith('/v1/') && path != '/v1/control') {
        asked.add('${r.method} $path $auth');
      }
      Object? out;
      if (path == '/health') {
        out = {'status': 'ok', 'ready': true};
      } else if (path == '/playlist.m3u') {
        r.response.write(
          '#EXTM3U\n#EXTINF:-1 tvg-id="uno",Uno\n'
          '$base/stream/$_channel?token=guarda\n',
        );
        return r.response.close();
      } else if (path == '/player_api.php') {
        out = _xtream(r.uri.queryParameters['action']);
      } else if (path == '/viewing' && auth == 'Bearer guarda') {
        if (r.method == 'POST') {
          final sent = jsonDecode(body) as Map<String, Object?>;
          for (final MapEntry(key: part, value: state) in viewing.entries) {
            for (final v
                in (sent[part]! as List).cast<Map<String, Object?>>()) {
              final key = '${v['kind']}/${v['id']}';
              final old = state[key];
              if (old == null ||
                  DateTime.parse('${v['at']}')
                      .isAfter(DateTime.parse('${old['at']}'))) {
                state[key] = v;
              }
            }
          }
        }
        out = {
          for (final MapEntry(:key, :value) in viewing.entries)
            key: value.values.toList(),
        };
      } else if (path == '/v1/control' && auth == 'Bearer admin') {
        out = {'control': 'registra'};
      } else if (path.startsWith('/v1/recordings') &&
          (auth == 'Bearer registra' || auth == 'Bearer admin')) {
        if (path.endsWith('/stop') && !stops) {
          r.response.statusCode = 500;
          out = {'message': 'no'};
        } else if (r.method == 'DELETE') {
          recordings = [
            for (final x in recordings)
              if (!path.endsWith('/${x['id']}')) x,
          ];
        }
        out ??= recordings;
      } else if (path.startsWith('/v1/alerts') && auth == 'Bearer registra') {
        if (r.method == 'POST') {
          final ids = (jsonDecode(body) as Map)['ids'] as List;
          alerts = [
            for (final a in alerts)
              if (!ids.contains(a['id'])) a,
          ];
        }
        out = alerts;
      } else if (path == '/tv/channels' && auth == 'Bearer registra') {
        out = {
          'channels': [
            {
              'id': _channel,
              'name': 'Uno',
              'group': ['Italia'],
            },
          ],
        };
      } else if (path == '/v1/rules/preview' && auth == 'Bearer registra') {
        out = [
          {
            'title': 'Telefilm 7',
            'channel': 'Uno',
            'start': '2027-01-02T20:00:00Z',
            'stop': '2027-01-02T21:00:00Z',
          },
        ];
      } else if (path.startsWith('/v1/rules') && auth == 'Bearer registra') {
        if (r.method == 'PUT') {
          rules = [jsonDecode(body) as Map<String, Object?>..['id'] = 'r'];
        }
        if (r.method == 'DELETE') rules = [];
        out = rules;
      } else {
        r.response.statusCode = 401;
        out = {'error': 'unauthorized', 'message': 'no'};
      }
      r.response.write(jsonEncode(out));
      await r.response.close();
    });
  }

  Object? _xtream(String? action) => switch (action) {
    null => {
      'user_info': {'auth': 1, 'status': 'Active'},
    },
    'get_vod_categories' when films => [
      {'category_id': '1', 'category_name': 'Commedie'},
    ],
    'get_vod_streams' when films => [
      for (var i = 1; i <= 3; i++)
        {
          'stream_id': i,
          'name': 'Film $i',
          'category_id': '1',
          'container_extension': 'mkv',
        },
    ],
    _ => <Object?>[],
  };
}

typedef _Device = ({
  LibraryController lib,
  FakeEngine engine,
  PlaybackController playback,
  MediaLibrary media,
  AppSettings settings,
  String source,
});

void main() {
  setUp(() => HttpOverrides.global = null);

  Future<void> pause([int ms = 80]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await pause(30);
    }
    expect(done(), isTrue);
  }

  Future<_Device> device(_Server server) async {
    final t = await testBackend();
    final lib = LibraryController(t.backend);
    final playback = PlaybackController(FakeEngine());
    final settings = AppSettings();
    final media = MediaLibrary(
      library: lib,
      playback: playback,
      settings: settings,
      tick: const Duration(milliseconds: 20),
      settle: const Duration(milliseconds: 20),
    );
    final source = await lib.addSource(
      name: 'Casa',
      location: '${server.base}/playlist.m3u?token=guarda',
    );
    addTearDown(() async {
      media.dispose();
      playback.dispose();
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    return (
      lib: lib,
      engine: playback.engine as FakeEngine,
      playback: playback,
      media: media,
      settings: settings,
      source: source,
    );
  }

  test(
    'films from the server: they play and the watched ones follow',
    () async {
      final server = _Server();
      await server.start();
      addTearDown(() => server.http.close(force: true));
      final a = await device(server), b = await device(server);
      await until(
        () => a.media.sources.isNotEmpty && b.media.sources.isNotEmpty,
      );
      Future<MediaTitle> first(_Device d) async => (await d.media.titles(
        CatalogQuery(sourceId: d.source, kind: MediaKind.movie),
        offset: 0,
        limit: 1,
      )).single;
      final film = await first(a), same = await first(b);
      await a.media.playMovie(film);
      expect(a.engine.opened.last, startsWith('${server.base}/movie/'));
      expect(a.engine.opened.last, endsWith('/guarda/1.mkv'));
      a.engine.line = const Timeline(
        position: Duration(seconds: 1500),
        start: Duration.zero,
        end: Duration(seconds: 6000),
        live: false,
      );
      a.engine.ready();
      await pause();
      await a.playback.stop();
      a.media.toggleMyList(film);
      await until(() => server.viewing['list']!.isNotEmpty);

      await b.media.syncViewing(b.source);
      expect(b.media.continueWatching.single.position.inSeconds, 1500);
      expect(b.media.inMyList(same), isTrue);

      // Removed on one, it disappears from the other too.
      b.media.forget(b.media.continueWatching.single);
      await until(
        () =>
            server.viewing['entries']!.values.any((v) => v['removed'] == true),
      );
      await a.media.syncViewing(a.source);
      expect(a.media.continueWatching, isEmpty);
      // Another user of the app has their own.
      b.settings.addUser('Altro');
      expect(b.media.inMyList(same), isFalse);
    },
  );

  test('removed, and the app closed before telling the server: it stays '
      'removed', () async {
    final server = _Server();
    await server.start();
    addTearDown(() => server.http.close(force: true));
    Map<String, Object?> film(int id) => {
      'kind': 'movie',
      'id': id,
      'title': 'Film $id',
      'position': 1500,
      'duration': 6000,
      'at': '2026-12-01T20:00:00.000Z',
    };
    server.viewing['entries']!['movie/1'] = film(1);
    server.viewing['list']!['movie/2'] = film(2);
    final d = await device(server);
    final dir = Directory.systemTemp.createTempSync('viewing');
    addTearDown(() => dir.deleteSync(recursive: true));
    Future<MediaLibrary> open() => MediaLibrary.load(
      File('${dir.path}/viewing.json'),
      library: d.lib,
      playback: d.playback,
      settings: d.settings,
    );

    final first = await open();
    await until(
      () =>
          first.continueWatching.isNotEmpty &&
          first.myList(MediaKind.movie).isNotEmpty,
    );
    first
      ..forget(first.continueWatching.single)
      ..toggleMyList(first.myList(MediaKind.movie).single);
    // As on exit: the server would have been told three seconds later.
    await first.flush();
    first.dispose();
    bool told(String part) =>
        server.viewing[part]!.values.every((v) => v['removed'] == true);
    expect(told('entries') || told('list'), isFalse);

    final second = await open();
    addTearDown(second.dispose);
    await until(() => told('entries') && told('list'));
    await pause();
    expect(second.continueWatching, isEmpty);
    expect(second.myList(MediaKind.movie), isEmpty);
    // Told: there is nothing left to remember.
    await second.flush();
    expect(
      File('${dir.path}/viewing.json').readAsStringSync(),
      isNot(contains('Film')),
    );
  });

  test('server without films: no empty page', () async {
    final server = _Server(films: false);
    await server.start();
    addTearDown(() => server.http.close(force: true));
    final d = await device(server);
    await d.media.checkServers();
    expect(d.media.sources, isEmpty);
    expect(await ServerRecorder(d.lib.backend).servers(), hasLength(1));
  });

  testWidgets('recordings of the server: permission, list, rules', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> settle(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(() => pause(20));
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(done(), isTrue);
    }

    bool shown(String text) => find.text(text).evaluate().isNotEmpty;
    final server = _Server(films: false);
    await tester.runAsync(server.start);
    final now = DateTime.now().toUtc();
    server
      ..recordings = [
        for (final (id, state) in [
          ('1', 'done'),
          ('2', 'recording'),
          ('3', 'done'),
          ('4', 'failed'),
        ])
          {
            'id': id,
            'channelId': _channel,
            'channel': 'Uno',
            'title': 'Trasmissione $id',
            'start': now.subtract(const Duration(hours: 1)).toIso8601String(),
            'stop': now.toIso8601String(),
            'state': state,
            'bytes': 5000000,
            if (state == 'done')
              'url': '${server.base}/recordings/$id?token=guarda',
          },
      ]
      ..rules = [
        {'id': 'r', 'text': 'Telefilm', 'enabled': true, 'planned': 2},
      ]
      ..alerts = [
        {
          'id': 'recording-4',
          'kind': 'recording',
          'title': 'Persa',
          'text': 'Uno: spento',
          'urgent': true,
          'dismissible': true,
        },
      ];
    final d = (await tester.runAsync(() => device(server)))!;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ServerRecordings(library: d.lib, playback: d.playback),
          ),
        ),
      ),
    );
    final connect = find.byKey(const Key('server-recordings-connect'));
    await settle(() => connect.evaluate().isNotEmpty);
    await tester.tap(connect);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'admin');
    await tester.tap(find.text('Continua'));
    await settle(() => shown('Trasmissione 1') && shown('Telefilm'));

    await settle(() => shown('Persa'));
    await tester.tap(find.byTooltip('Ho visto: Persa'));
    await settle(() => !shown('Persa'));
    expect(server.alerts, isEmpty);

    // Only the permission to record stays in the keychain.
    final target = ServerRecorder.channelOf(d.lib.library!.allChannels.first)!;
    final saved = await tester.runAsync(
      () => ServerRecorder(d.lib.backend).accessTo(target),
    );
    expect(saved!.token, 'registra');

    for (final g in [androidTapTargetGuideline, labeledTapTargetGuideline]) {
      await expectLater(tester, meetsGuideline(g));
    }
    await tester.tap(find.byType(Switch));
    await settle(() => server.rules.single['enabled'] == false);
    await settle(() => !tester.widget<Switch>(find.byType(Switch)).value);

    // The advanced options too, in the same window as the device's rules.
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Modifica Telefilm'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rule-places')));
    await settle(() => shown('Gruppo: Italia'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gruppo: Italia'));
    await tester.tap(find.byKey(const Key('places-done')));
    await tester.pumpAndSettle();
    Future<void> tap(String key) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
    }

    await tap('rule-preview');
    await settle(() => find.textContaining('Telefilm 7').evaluate().isNotEmpty);
    await tap('rule-advanced');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('rule-folder')), 'Serie');
    await tester.tap(find.byKey(const Key('rule-save')));
    await settle(() => server.rules.single['folder'] == 'Serie');
    expect(server.rules.single, containsPair('text', 'Telefilm'));
    expect(server.rules.single['groups'], [
      ['Italia'],
    ]);
    // It was off and stays off.
    expect(server.rules.single['enabled'], false);
    await settle(
      () =>
          find.byKey(const Key('rule-save')).evaluate().isEmpty &&
          tester.widget<Switch>(find.byType(Switch)).onChanged != null,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Elimina Trasmissione 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('server-recording-delete-confirm')));
    await settle(() => !shown('Trasmissione 1'));
    expect(server.asked.last, endsWith('Bearer registra'));

    // Several together: the one in progress is left out of "Select all".
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('server-recordings-several')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seleziona tutto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elimina (2)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Spazio liberato: 10 MB'), findsOneWidget);
    await tester.tap(find.byKey(const Key('several-confirm')));
    await settle(() => !shown('Trasmissione 3') && !shown('Trasmissione 4'));
    expect(shown('Trasmissione 2'), isTrue);
    // The alerts are read by themselves, after the list.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => pause(20));
      await tester.pump();
    }

    // "Record" in the player: the question comes even if the button has gone
    // while the server was answering (the bar hides by itself).
    final root = Directory.systemTemp.createTempSync('palinsestra');
    final recorder = (await tester.runAsync(
      () => LocalRecorder.start(
        library: d.lib,
        settings: d.settings,
        root: root.path,
        directory: root.path,
      ),
    ))!;
    Future<void> press() async {
      final bar = ValueNotifier(true);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: bar,
              builder: (_, visible, _) => !visible
                  ? const SizedBox()
                  : Builder(
                      builder: (context) => TextButton(
                        onPressed: () {
                          toggleRecording(
                            context,
                            recorder,
                            d.lib.library!.allChannels.first,
                          );
                          bar.value = false;
                        },
                        child: const Text('rec'),
                      ),
                    ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('rec'));
    }

    // Started elsewhere: it asks before stopping it.
    await press();
    await settle(() => shown('Il server sta già registrando'));
    await tester.tap(find.text('Lascia registrare'));
    await tester.pumpAndSettle();
    expect(server.asked.last, startsWith('GET /v1/recordings'));
    await tester.pumpWidget(const SizedBox());

    // It cannot stop it: that is said, without asking anything else.
    server.stops = false;
    await press();
    await settle(() => shown('Il server sta già registrando'));
    await tester.tap(find.byKey(const Key('record-stop-server')));
    await settle(() => find.byType(SnackBar).evaluate().isNotEmpty);
    expect(server.asked.last, contains('/stop'));
    expect(shown('Un\'ora'), isFalse);
    await tester.pumpWidget(const SizedBox());
    server.recordings = [];
    await press();
    await settle(() => shown('Un\'ora'));
    expect(find.textContaining('Lo registra il server'), findsOneWidget);
    await tester.runAsync(recorder.close);
    root.deleteSync(recursive: true);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => server.http.close(force: true));
  });
}
