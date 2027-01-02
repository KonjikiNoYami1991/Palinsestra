// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/parental.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

String _hex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

ChannelLibrary _library() => const LibraryBuilder().build([
  LoadedPlaylist(
    const PlaylistSource(
      id: 'a',
      name: 'A',
      kind: SourceKind.url,
      location: 'http://a',
    ),
    M3uDocument.parseString(
      '#EXTINF:-1 group-title="Notizie",TG\nhttp://s/1\n'
      '#EXTINF:-1 group-title="Film | Adulti",Notte\nhttp://s/2\n'
      '#EXTINF:-1 group-title="Hotel Sussex",Viaggi\nhttp://s/3\n'
      '#EXTINF:-1 group-title="Cartoni",Bimbi\nhttp://s/4\n',
    ),
  ),
]);

ChannelNode _named(ChannelLibrary lib, String name) =>
    lib.root.allChannels.firstWhere((c) => c.name == name);

void main() {
  test('PBKDF2-HMAC-SHA256: known vectors', () {
    final p = utf8.encode('password'), s = utf8.encode('salt');
    expect(
      _hex(pbkdf2(p, s, 1, 32)),
      '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
    );
    expect(
      _hex(pbkdf2(p, s, 2, 32)),
      'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
    );
  });

  test('PIN, blocks, adult groups, timed unlock and file', () async {
    final dir = Directory.systemTemp.createTempSync('parental');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/parental.json');
    var now = DateTime(2026, 12, 19, 20);
    final p = ParentalControl(file: file, now: () => now);
    final lib = _library();

    // Without a PIN it blocks nothing.
    expect(p.enabled, isFalse);
    expect(p.requiresPin(_named(lib, 'Notte'), lib), isFalse);

    expect(await p.setPin('12'), isFalse, reason: 'too short');
    expect(await p.setPin('1234'), isTrue);
    expect(await p.checkPin('1234'), isTrue);
    expect(await p.checkPin('0000'), isFalse);
    expect(await p.setPin('5678', current: '0000'), isFalse);

    // Adult groups recognised by whole word, hidden by default.
    expect(p.requiresPin(_named(lib, 'Notte'), lib), isTrue);
    expect(p.hides(_named(lib, 'Notte'), lib), isTrue);
    expect(p.requiresPin(_named(lib, 'Viaggi'), lib), isFalse);
    p.hideAdult = false;
    expect(p.hides(_named(lib, 'Notte'), lib), isFalse);
    expect(p.requiresPin(_named(lib, 'Notte'), lib), isTrue);

    // Block by group and by channel.
    final cartoni = lib.root.groups.firstWhere((g) => g.name == 'Cartoni');
    p.setGroupLocked(cartoni, true);
    p.setChannelLocked(_named(lib, 'TG'), true);
    expect(p.requiresPin(_named(lib, 'Bimbi'), lib), isTrue);
    expect(p.requiresPin(_named(lib, 'TG'), lib), isTrue);

    // Added words and whole playlist.
    expect(p.requiresPin(_named(lib, 'Viaggi'), lib), isFalse);
    p.extraKeywords = [' Hotel ', '', 'xxx'];
    expect(p.extraKeywords, ['hotel'], reason: 'clean, without duplicates');
    expect(p.requiresPin(_named(lib, 'Viaggi'), lib), isTrue);
    p.extraKeywords = const [];
    expect(p.requiresPin(_named(lib, 'Viaggi'), lib), isFalse);
    p.setSourceLocked('a', true);
    expect(p.requiresPin(_named(lib, 'Viaggi'), lib), isTrue);

    // Unlocked for an hour, then locked again.
    expect(await p.unlock('0000'), isFalse);
    expect(await p.unlock('1234', duration: const Duration(hours: 1)), isTrue);
    expect(p.requiresPin(_named(lib, 'TG'), lib), isFalse);
    now = now.add(const Duration(hours: 1, seconds: 1));
    expect(p.requiresPin(_named(lib, 'TG'), lib), isTrue);

    // On file: hash and salt, never the PIN in clear.
    await p.flush();
    final saved = file.readAsStringSync();
    expect(saved, isNot(contains('1234')));
    final again = await ParentalControl.load(file);
    expect(again.enabled, isTrue);
    expect(await again.checkPin('1234'), isTrue);
    expect(again.hideAdult, isFalse);
    expect(again.lockedGroups, {cartoni.pathKey});
    expect(again.lockedSources, {'a'});

    // Removing the PIN turns everything off.
    expect(await again.removePin('1234'), isTrue);
    expect(again.enabled, isFalse);
    expect(again.lockedChannels, isEmpty);
    p.dispose();
    again.dispose();
  });

  test('damaged file: off, but it is said and the file is kept', () async {
    final dir = await Directory.systemTemp.createTemp('parental');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/parental.json');
    final p = await ParentalControl.load(file);
    await p.setPin('1234');
    p.setSourceLocked('adulti', true);
    await p.flush();
    p.dispose();
    final text = file.readAsStringSync();
    file.writeAsStringSync(text.substring(0, text.length - 3));

    final told = <String>[];
    final again = await ParentalControl.load(file, log: told.add);
    addTearDown(again.dispose);
    expect(again.enabled, isFalse);
    expect(told.single, startsWith('Il controllo parentale è SPENTO'));
    expect(File('${file.path}.rotto').readAsStringSync(), contains('adulti'));
  });

  // The clock goes on while the device sleeps, the timers do not.
  test(
    'an unlock that expired during a sleep is announced on waking',
    () async {
      var now = DateTime(2026, 12, 19, 22);
      final p = ParentalControl(now: () => now);
      await p.setPin('1234');
      final timers = <(Duration, void Function())>[];
      await runZoned(
        () => p.unlock('1234', duration: const Duration(hours: 1)),
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, wait, run) {
            timers.add((wait, run));
            return parent.createTimer(zone, const Duration(days: 1), run);
          },
        ),
      );
      var told = 0;
      p.addListener(() => told++);
      final (wait, check) = timers.last;
      expect(wait, lessThan(const Duration(minutes: 1)));
      now = now.add(wait);
      check();
      expect(told, 0, reason: 'still unlocked');

      now = now.add(const Duration(hours: 9)); // opened the next morning
      timers.last.$2();
      expect(p.active, isTrue);
      expect(told, 1, reason: 'who listens stops the blocked channel');
      p.dispose();
    },
  );

  testWidgets('blocked channel: no video without the PIN', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    addTearDown(() async {
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
    final lib = LibraryController(t.backend);
    await tester.runAsync(
      () => lib.addSource(name: 'P', location: t.playlistFile.path),
    );
    final parental = ParentalControl();
    await tester.runAsync(() => parental.setPin('2468'));
    parental.setChannelLocked(
      lib.visibleChannels.firstWhere((c) => c.name == 'Due'),
      true,
    );
    final engine = FakeEngine();
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: PlaybackController(engine),
        video: (_) => const SizedBox(),
        parental: parental,
      ),
    );
    await tester.pump();
    expect(find.byIcon(Icons.lock), findsOneWidget);

    // Settings and playlists ask for the PIN.
    for (final tip in ['Impostazioni', 'Playlist']) {
      await tester.tap(find.byTooltip(tip));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Controllo parentale'), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Controllo parentale'), findsNothing);
    }

    await tester.tap(find.text('Due'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Controllo parentale'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.opened, isEmpty);

    await tester.tap(find.text('Due'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(const Key('parental-pin')), '2468');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('parental-unlock')));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.opened.last, 'http://flussi.example/due');
    expect(parental.unlocked, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(tester.takeException(), isNull);
  });
}
