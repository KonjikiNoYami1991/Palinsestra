// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/server_recorder.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/sleep_timer.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('settings'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('defaults, saving and reading back; damaged file ignored', () async {
    final file = File('${dir.path}/sub/settings.json');
    final s = await AppSettings.load(file);
    expect(s.themeMode, ThemeMode.dark);
    expect(s.channelSort, ChannelSort.playlist);
    expect(s.sleepAction, SleepAction.stopPlayback);

    s
      ..themeMode = ThemeMode.light
      ..channelSort = ChannelSort.number
      ..sleepAction = SleepAction.closeApp
      ..hardwareDecoding = false;
    await s.flush();
    expect(File('${file.path}.tmp').existsSync(), isFalse);
    final again = await AppSettings.load(file);
    expect(again.themeMode, ThemeMode.light);
    expect(again.channelSort, ChannelSort.number);
    expect(again.sleepAction, SleepAction.closeApp);
    expect(again.hardwareDecoding, isFalse);
    expect(again.deinterlace, isFalse);

    file.writeAsStringSync('{non è json');
    expect((await AppSettings.load(file)).themeMode, ThemeMode.dark);
    file.writeAsStringSync('{"themeMode": "viola", "channelSort": "name"}');
    final odd = await AppSettings.load(file);
    expect(odd.themeMode, ThemeMode.dark);
    expect(odd.channelSort, ChannelSort.name);
  });

  test('damaged file: set aside and told, not overwritten', () async {
    final file = File('${dir.path}/settings.json');
    final s = await AppSettings.load(file);
    s.addUser('Anna');
    await s.flush();
    final text = file.readAsStringSync();
    file.writeAsStringSync(text.substring(0, text.length - 3));

    final told = <String>[];
    final again = await AppSettings.load(file, log: told.add);
    expect(again.users, hasLength(1));
    again.lastChannel = 'rai1'; // watching a channel is enough to save
    await again.flush();
    expect(
      File('${file.path}.rotto').readAsStringSync(),
      allOf(startsWith('{'), contains('Anna')),
    );
    expect(told.single, contains('settings.json.rotto'));
  });

  test('a strange value does not stop the start nor the others', () async {
    final file = File('${dir.path}/settings.json')
      ..writeAsStringSync('{"officialPlayers": true, "themeMode": "light"}');
    expect((await AppSettings.load(file)).themeMode, ThemeMode.light);
  });

  test('users: separate preferences, general ones in common', () async {
    final file = File('${dir.path}/settings.json')
      // File from before users existed.
      ..writeAsStringSync('{"themeMode": "light", "bufferSeconds": 5}');
    final s = await AppSettings.load(file);
    expect(s.users.single.name, 'Principale');
    final u = s.addUser('Bimbi')!;
    expect(s.addUser('BIMBI'), isNull);
    expect(s.themeMode, ThemeMode.dark);
    expect(s.bufferSeconds, 5);
    s
      ..channelSort = ChannelSort.name
      ..bufferSeconds = 15;
    await s.flush();

    final again = await AppSettings.load(file);
    expect(again.user, u);
    expect(again.channelSort, ChannelSort.name);
    again.switchUser(AppSettings.mainUserId);
    expect(again.themeMode, ThemeMode.light);
    expect(again.channelSort, ChannelSort.playlist);
    expect(again.bufferSeconds, 15);
    expect(again.renameUser(u.id, 'principale'), isFalse);
    again
      ..switchUser(u.id)
      ..removeUser(u.id)
      ..removeUser(AppSettings.mainUserId);
    await again.flush();
    final last = await AppSettings.load(file);
    expect(last.users, hasLength(1));
    expect(last.themeMode, ThemeMode.light);
  });

  test('change of user: the list follows, without mixing the values', () async {
    final t = await testBackend();
    addTearDown(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final lib = LibraryController(t.backend);
    final s = AppSettings(
      channelSort: ChannelSort.name,
      groupOrder: const {
        '': ['B', 'A'],
      },
    );
    final unbind = s.bind(lib, PlaybackController(FakeEngine()));
    addTearDown(unbind);
    s.addUser('Altro');
    expect(s.groupOrder, isEmpty);
    expect(lib.groupOrder, isEmpty);
    expect(lib.channelSort, ChannelSort.playlist);
    s.switchUser(AppSettings.mainUserId);
    expect(lib.groupOrder, {
      '': ['B', 'A'],
    });
    expect(lib.channelSort, ChannelSort.name);
  });

  test('tied to the channel list and the timer, both ways', () async {
    final t = await testBackend();
    addTearDown(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final lib = LibraryController(t.backend);
    final engine = FakeEngine();
    final playback = PlaybackController(engine);
    final s = AppSettings(
      channelSort: ChannelSort.name,
      hardwareDecoding: false,
    );
    final unbind = s.bind(lib, playback);
    expect(lib.channelSort, ChannelSort.name);
    expect(engine.hardwareDecoding, isFalse);
    s.hardwareDecoding = true;
    expect(engine.hardwareDecoding, isTrue);
    expect(engine.languages, isNull);
    s
      ..deinterlace = true
      ..volumeNormalization = true;
    expect(engine.deinterlace, isTrue);
    expect(engine.volumeNormalization, isTrue);
    s.volumeNormalization = false;
    expect(engine.volumeNormalization, isFalse);
    s
      ..bufferSeconds = 15
      ..qualityLimit = 480;
    expect(engine.buffer, const Duration(seconds: 15));
    expect(engine.qualityLimit, 480);
    s.saverOnMetered = true;
    expect(engine.qualityLimit, isNull);
    s.metered = true;
    expect(engine.qualityLimit, 480);
    expect(s.network.saving, isTrue);
    s.metered = false;
    expect((engine.qualityLimit, s.network.saving), (null, false));
    // The old yes or no meant the lowest quality.
    expect(AppSettings.fromJson({'lowQuality': true}).saving, 0);
    expect(playback.infoBarTimeout, const Duration(seconds: 5));
    s.infoBarSeconds = 0;
    expect(playback.idleCheck.after, isNull);
    s.stillWatchingHours = 3;
    expect(playback.idleCheck.after, const Duration(hours: 3));
    expect(playback.infoBarTimeout, isNull);
    lib.search('Due');
    await lib.addSource(name: 'A', location: t.playlistFile.path);
    await playback.play(lib.visibleChannels.first);
    expect(s.recentSearches, ['Due']);
    s
      ..addRecentSearch('due')
      ..addRecentSearch('rai');
    expect(s.recentSearches, ['rai', 'due']);
    s.clearRecentSearches();
    expect(s.recentSearches, isEmpty);
    lib.search('');
    s.audioLanguage = 'deu';
    expect(engine.languages?.$1, ['deu', 'de', 'ger']);
    expect(engine.languages?.$2, isEmpty);

    lib.setChannelSort(ChannelSort.number);
    expect(s.channelSort, ChannelSort.number);
    playback.sleepTimer.action = SleepAction.closeApp;
    expect(s.sleepAction, SleepAction.closeApp);
    s.channelSort = ChannelSort.playlist;
    expect(lib.channelSort, ChannelSort.playlist);

    unbind();
    lib.setChannelSort(ChannelSort.name);
    expect(s.channelSort, ChannelSort.playlist);
    playback.dispose();
  });

  test('the volume comes back at the next start', () async {
    final t = await testBackend();
    addTearDown(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final file = File('${dir.path}/volume.json');
    final lib = LibraryController(t.backend);
    final engine = FakeEngine();
    Future<double> left(Future<void> Function(PlaybackController p) use) async {
      final s = await AppSettings.load(file);
      final p = PlaybackController(engine);
      final unbind = s.bind(lib, p);
      final found = engine.volume;
      await use(p);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await s.flush();
      unbind();
      p.dispose();
      engine.volume = 100;
      return found;
    }

    expect(await left((p) => p.setVolume(40)), 100);
    expect(await left((p) => p.toggleMute()), 40);
    expect(await left((p) => p.setVolume(0)), 40);
    expect(await left((_) async {}), 40);
  });

  test('resumes the last channel when the library arrives', () async {
    final t = await testBackend();
    addTearDown(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final engine = FakeEngine();
    final file = File('${dir.path}/s.json');

    // First session: "Due" is being watched, the preference remembers it.
    final first = await AppSettings.load(file);
    first.resumeLastChannel = true;
    final lib1 = LibraryController(t.backend);
    final p1 = PlaybackController(engine);
    final unbind1 = first.bind(lib1, p1);
    await lib1.addSource(name: 'L', location: t.playlistFile.path);
    await p1.play(lib1.visibleChannels.firstWhere((c) => c.name == 'Due'));
    expect(first.lastChannel, isNotNull);
    await first.flush();
    unbind1();
    p1.dispose();

    // Second: as soon as the library is ready it starts again from "Due".
    final second = await AppSettings.load(file);
    final lib2 = LibraryController(t.backend);
    final p2 = PlaybackController(engine);
    second.bind(lib2, p2);
    await lib2.start();
    for (var i = 0; i < 100 && p2.channel == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(p2.channel?.name, 'Due');
    expect(engine.opened.last, 'http://flussi.example/due');
    p2.dispose();
  });

  test('on a TV, YouTube is not opened again at every start', () async {
    final t = await testBackend();
    addTearDown(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    t.playlistFile.writeAsStringSync(
      '#EXTM3U\n#EXTINF:-1,Uno\nhttps://youtu.be/M7lc1UVf-VE\n',
    );
    final lib = LibraryController(t.backend);
    await lib.addSource(name: 'L', location: t.playlistFile.path);
    final last = lib.visibleChannels.single.key.value;
    for (final (tv, name) in [(TvUi.always, null), (TvUi.never, 'Uno')]) {
      final s = AppSettings(lastChannel: last)
        ..resumeLastChannel = true
        ..tvUi = tv;
      final p = PlaybackController(FakeEngine());
      final unbind = s.bind(lib, p);
      expect(p.channel?.name, name);
      unbind();
      p.dispose();
    }
  });

  test('a recording of the server is not "the last channel"', () async {
    final t = await testBackend();
    final lib = LibraryController(t.backend);
    await lib.addSource(name: 'P', location: t.playlistFile.path);
    final playback = PlaybackController(FakeEngine());
    final settings = AppSettings(resumeLastChannel: true);
    final unbind = settings.bind(lib, playback);
    addTearDown(() async {
      unbind();
      playback.dispose();
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    await playback.play(lib.visibleChannels.firstWhere((c) => c.name == 'Due'));
    expect(settings.lastChannel, 'id:due.it');
    await playback.play(
      ServerRecorder.asChannel(
        ServerRecording(
          id: '1',
          channelId: '0' * 20,
          title: 'Film di ieri',
          start: DateTime.utc(2026, 12, 19, 21),
          stop: DateTime.utc(2026, 12, 19, 23),
          state: 'done',
          url: 'http://192.168.1.5:8750/recordings/1?token=t',
        ),
      ),
    );
    expect(playback.channel!.name, 'Film di ieri');
    expect(settings.lastChannel, 'id:due.it');
  });

  testWidgets('Settings: the theme changes right away', (tester) async {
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
    final settings = AppSettings();
    final lib = LibraryController(t.backend);
    await tester.runAsync(
      () => lib.addSource(name: 'P', location: t.playlistFile.path),
    );
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: PlaybackController(FakeEngine()),
        video: (_) => const SizedBox(),
        settings: settings,
      ),
    );
    Future<void> section(String name) async {
      await tester.tap(find.byKey(Key('settings-section-$name')));
      await tester.pumpAndSettle();
    }

    BuildContext ctx() => tester.element(find.byType(Scaffold).first);
    expect(Theme.of(ctx()).brightness, Brightness.dark);
    await tester.tap(find.byTooltip('Impostazioni'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chiaro'));
    await tester.pumpAndSettle();
    expect(settings.themeMode, ThemeMode.light);
    expect(Theme.of(ctx()).brightness, Brightness.light);
    await section('video');
    await tester.tap(find.byKey(const Key('settings-hwdec')));
    await tester.pump();
    expect(settings.hardwareDecoding, isFalse);
    await section('audio');
    expect(find.byKey(const Key('settings-audio-language')), findsOneWidget);
    expect(find.byKey(const Key('settings-subtitle-language')), findsOneWidget);
    await section('timers');
    await tester.tap(find.byKey(const Key('settings-sleep-close')));
    await tester.pump();
    expect(settings.sleepAction, SleepAction.closeApp);
    // New user: starts from the defaults, the general settings stay.
    await section('people');
    await tester.tap(find.byKey(const Key('user-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('user-name')), 'Ospite');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await section('appearance');
    expect(find.text('Preferenze di Ospite'), findsOneWidget);
    expect(Theme.of(ctx()).brightness, Brightness.dark);
    expect(settings.hardwareDecoding, isFalse);
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('user-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Principale'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(Theme.of(ctx()).brightness, Brightness.light);
    await tester.tap(find.byTooltip('Impostazioni'));
    await tester.pumpAndSettle();
    expect(find.text('Preferenze di Principale'), findsOneWidget);
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
