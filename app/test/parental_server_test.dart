// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Parental control together with the linked server: its PIN asked for in the
// app, and the app's blocks taken to the server.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/parental.dart';
import 'package:palinsestra/src/parental_share.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/parental_share_dialog.dart';

import 'helpers.dart';

String _id(int n) => '$n'.padLeft(20, '0');

/// The part of Palinsestra Server that parental control needs.
class _Server {
  late final HttpServer http;
  String? pin;
  final tried = <String>[], changes = <Map<String, Object?>>[];

  Uri get base => Uri.parse('http://127.0.0.1:${http.port}/');

  String get playlist {
    String one(int n, String name, String group, {bool locked = false}) =>
        '#EXTINF:-1 group-title="$group"'
        '${locked ? ' x-palinsestra-pin="1"' : ''},$name\n'
        '${base}stream/${_id(n)}?token=guarda\n';
    return '#EXTM3U\n${one(1, 'Uno', 'Italia | News')}'
        '${one(2, 'Due', 'Italia | News', locked: true)}'
        '${one(3, 'Tre', 'Bambini')}${one(4, 'Quattro', 'Bambini')}';
  }

  Future<void> start() async {
    http = await HttpServer.bind('127.0.0.1', 0);
    http.listen((r) async {
      final body = await utf8.decodeStream(r);
      final token =
          r.headers.value('authorization')?.replaceFirst('Bearer ', '') ??
          r.uri.queryParameters['token'];
      final data = body.isEmpty
          ? const <String, Object?>{}
          : jsonDecode(body) as Map<String, Object?>;
      var (code, Object? out) = (200, null);
      final open = pin == null || token == 'aperto';
      switch (r.uri.path) {
        case '/health':
          out = {'status': 'ok', 'ready': true};
        case '/playlist.m3u':
          r.response.write(playlist);
          return r.response.close();
        case '/parental':
          out = {
            'state': pin == null ? null : {'locked': !open},
          };
        case '/parental/unlock':
          tried.add('$token ${data['pin']}');
          (code, out) = data['pin'] == pin
              ? (
                  200,
                  {
                    'token': 'aperto',
                    'until': DateTime.now()
                        .add(const Duration(hours: 1))
                        .toUtc()
                        .toIso8601String(),
                  },
                )
              : (403, {'error': 'pin', 'message': 'no'});
        case '/parental/lock':
          out = const <String, Object?>{};
        case '/v1/parental' when token != 'admin' && token != 'aperto':
          (code, out) = (401, const {'message': 'no'});
        case '/v1/parental' when !open:
          (code, out) = (423, const {'error': 'locked', 'message': 'PIN'});
        case '/v1/parental':
          if (r.method == 'PATCH') changes.add(data);
          out = {
            'enabled': pin != null,
            'extraKeywords': ['notte'],
            // Here the group has another name.
            'groups': [
              {'id': 'x', 'name': 'Altro', 'locked': true},
            ],
            'channels': const <Object?>[],
          };
        case final p when p.startsWith('/stream/'):
          (code, out) = open
              ? (200, const <String, Object?>{})
              : (423, const {'error': 'locked', 'message': 'Serve il PIN'});
        default:
          code = 404;
      }
      r.response.statusCode = code;
      r.response.write(jsonEncode(out));
      await r.response.close();
    });
  }
}

void main() {
  late _Server server;
  setUp(() {
    HttpOverrides.global = null;
    server = _Server();
  });
  tearDown(() => ServerLocks.shared.lock());

  Future<LibraryController> open(String playlist) async {
    final t = await testBackend();
    addTearDown(() async {
      await t.backend.close();
      await server.http.close(force: true);
      t.dir.deleteSync(recursive: true);
    });
    t.playlistFile.writeAsStringSync(playlist);
    final lib = LibraryController(t.backend);
    await lib.addSource(name: 'Casa', location: t.playlistFile.path);
    return lib;
  }

  testWidgets('channel blocked by the server: its PIN, then the temporary '
      'address', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> tap(Finder what) async {
      await tester.runAsync(() => tester.tap(what));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    HttpOverrides.global = null;
    final lib = (await tester.runAsync(() async {
      await server.start();
      return open(server.playlist);
    }))!;
    server.pin = '2468';
    final engine = FakeEngine();
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: PlaybackController(engine),
        video: (_) => const SizedBox(),
      ),
    );
    await tester.pump();
    expect(find.byIcon(Icons.lock), findsOneWidget);

    await tap(find.text('Due'));
    expect(find.textContaining('blocca "Due"'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('parental-pin')), '1111');
    await tap(find.byKey(const Key('parental-unlock')));
    expect(find.text('PIN sbagliato'), findsOneWidget);
    expect(engine.opened, isEmpty);

    await tester.enterText(find.byKey(const Key('parental-pin')), '2468');
    await tap(find.byKey(const Key('parental-unlock')));
    expect(engine.opened.last, '${server.base}stream/${_id(2)}?token=aperto');
    expect(find.byIcon(Icons.lock), findsNothing);
    expect(server.tried, ['guarda 1111', 'guarda 2468']);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(ServerLocks.shared.lock);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('sending the blocks from the settings: PIN, token, result', (
    tester,
  ) async {
    HttpOverrides.global = null;
    final parental = ParentalControl();
    final lib = (await tester.runAsync(() async {
      await server.start();
      final lib = await open('#EXTM3U\n');
      await lib.addSource(
        name: 'Salotto',
        location: '${server.base}playlist.m3u?token=guarda',
      );
      await parental.setPin('1357');
      return lib;
    }))!;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showParentalShare(context, parental: parental, library: lib),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    Future<void> tap(Finder what) async {
      await tester.runAsync(() => tester.tap(what));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final send = find.byKey(const Key('parental-share-send'));
    final pin = find.byKey(const Key('parental-share-pin'));
    await tap(find.text('apri'));
    expect(find.text('Salotto'), findsWidgets);
    await tester.enterText(pin, '9999');
    await tap(send);
    expect(find.text('PIN sbagliato'), findsOneWidget);

    await tester.enterText(pin, '1357');
    await tap(send);
    expect(server.changes, isEmpty);
    await tester.enterText(
      find.byKey(const Key('parental-share-token')),
      'admin',
    );
    await tap(send);
    expect(find.textContaining('Fatto.'), findsOneWidget);
    expect(server.changes.single['pin'], '1357');
    expect(tester.takeException(), isNull);
  });

  test(
    'blocked after the playlist arrived: the refusal asks for the PIN',
    () async {
      await server.start();
      final lib = await open(server.playlist);
      server.pin = '2468';
      final engine = FakeEngine();
      final player = PlaybackController(engine);
      addTearDown(player.dispose);
      final asked = <String>[];
      var answer = false;
      player.askServerPin = (channel, url) async {
        asked.add(channel.name);
        if (answer) {
          await ServerLocks.shared.unlock(server.base, 'guarda', '2468');
        }
        return answer;
      };
      final uno = lib.library!.allChannels.firstWhere((c) => c.name == 'Uno');
      Future<void> fail() async {
        engine.fail();
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }

      await player.play(uno);
      await fail();
      expect(asked, ['Uno']);
      expect(player.state, PlaybackState.failed);
      expect(player.message, contains('Serve il PIN'));
      expect(player.retryAt, isNull, reason: 'it would ask again by itself');

      answer = true;
      await player.retryNow();
      await fail();
      expect(asked, ['Uno', 'Uno']);
      expect(engine.opened.last, '${server.base}stream/${_id(1)}?token=aperto');
    },
  );

  test('the app takes its blocks to the server', () async {
    await server.start();
    final lib = await open(server.playlist);
    final p = ParentalControl();
    await p.setPin('1357');
    final all = lib.library!.root;
    GroupNode group(GroupNode g, String name) => g.name == name
        ? g
        : g.groups
              .map((s) => group(s, name))
              .firstWhere((s) => s.name == name, orElse: () => g);
    p.setGroupLocked(group(all, 'Bambini'), true);
    p.setChannelLocked(
      all.allChannels.firstWhere((c) => c.name == 'Uno'),
      true,
    );
    p.extraKeywords = ['vietato'];
    final share = ParentalShare(p, lib.library);
    await share.toServer(ServerAdmin(server.base, 'admin'), '1357');
    Map<String, Object?> on(String kind, String id) => {
      'kind': kind,
      'id': id,
      'on': true,
    };
    expect(server.changes.first['pin'], '1357');
    expect(server.changes.first['extraKeywords'], ['notte', 'vietato']);
    expect(server.changes.first['items'], [
      on('title', 'Bambini'),
      on('channel', _id(1)),
    ]);
    // It has no group of that name: its channels.
    expect(server.changes.last, {
      'items': [on('channel', _id(3)), on('channel', _id(4))],
    });

    // A different PIN there is neither changed nor guessed.
    server
      ..pin = '2468'
      ..changes.clear();
    await expectLater(
      share.toServer(ServerAdmin(server.base, 'admin'), '1357'),
      throwsA(isA<OtherPin>()),
    );
    expect(server.changes, isEmpty);
  });
}
