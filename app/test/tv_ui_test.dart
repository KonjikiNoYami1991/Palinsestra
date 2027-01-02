// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/key_bindings.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/reminders.dart';
import 'package:palinsestra/src/remote_lists.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/home_page.dart';
import 'package:palinsestra/src/ui/tv_browser.dart';
import 'package:palinsestra/src/ui/tv_scope.dart';
import 'package:storage_core/language.dart';

import 'helpers.dart';

const _up = LogicalKeyboardKey.arrowUp;
const _down = LogicalKeyboardKey.arrowDown;
const _left = LogicalKeyboardKey.arrowLeft;
const _right = LogicalKeyboardKey.arrowRight;
const _ok = LogicalKeyboardKey.select;

/// Everything with just the remote control of a Fire TV: arrows, OK, Back, ☰.
void main() {
  late LibraryController lib;
  late AppSettings settings;
  late PlaybackController playback;
  late FakeEngine engine;

  Future<void> start(
    WidgetTester tester, {
    Size size = const Size(960, 540),
    String? epg,
    bool managed = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    lib = LibraryController(t.backend);
    settings = AppSettings(tvUi: TvUi.always);
    playback = PlaybackController(engine = FakeEngine());
    addTearDown(() async {
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        settings: settings,
        reminders: Reminders(),
        video: (_) => const ColoredBox(color: Color(0xFF203040)),
        window: FakeWindow(),
        remote: managed ? RemoteLists(library: lib) : null,
      ),
    );
    await tester.runAsync(() async {
      if (epg != null) await t.backend.run(importXmltv(epg));
      await lib.addSource(name: 'Prova', location: t.playlistFile.path);
    });
    await tester.pump();
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k, physicalKey: _physical(k));
    await settle(tester);
  }

  /// Without repeats, as some remote controls do.
  Future<void> hold(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyDownEvent(k, physicalKey: _physical(k));
    await tester.pump(TvScope.hold + const Duration(milliseconds: 50));
    await tester.sendKeyUpEvent(k, physicalKey: _physical(k));
    await settle(tester);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await settle(tester);
  }

  final browser = find.byType(TvBrowser);
  final menu = find.byKey(const Key('tv-menu'));
  Finder selected(String text) => find.descendant(
    of: find.byKey(const Key('tv-selected')),
    matching: find.text(text),
  );

  testWidgets('list, watching, zapping and return', (tester) async {
    await start(tester);
    // Nothing being watched: it starts from the list, on the first channel.
    expect(selected('Uno HD'), findsOneWidget);
    await press(tester, _down);
    expect(selected('Due'), findsOneWidget);
    await press(tester, _ok);
    expect(engine.opened.last, 'http://flussi.example/due');
    expect(browser, findsNothing);

    // On the video: up is the next channel, down the previous one, as on the LG
    // TV.
    await tester.pump(const Duration(seconds: 1));
    await press(tester, _up);
    expect(engine.opened.last, 'http://flussi.example/tre');

    // OK opens the list on the channel being watched, Back returns to the
    // video.
    await press(tester, _ok);
    expect(selected('Radio Tre'), findsOneWidget);
    await back(tester);
    expect(browser, findsNothing);
    expect(playback.channel!.name, 'Radio Tre');

    // ← opens the list, ← again moves to the groups; the group opens by itself.
    await press(tester, _left);
    await press(tester, _left);
    expect(selected('Tutti i canali'), findsOneWidget);
    await press(tester, _down);
    expect(lib.groupPath, isNotEmpty);
    // Just a look: on leaving it goes back to the previous group.
    await back(tester);
    expect(lib.groupPath, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the list opens on the channel being watched, in its group', (
    tester,
  ) async {
    await start(tester);
    await press(tester, _down);
    await press(tester, _ok);
    final watched = playback.channel!;
    // A group without that channel stays open beside (another page, the digits).
    final other = lib.topGroups.firstWhere(
      (g) => !g.allChannels.any((c) => c.key == watched.key),
    );
    lib.selectGroup(other.path);
    await settle(tester);
    await press(tester, _ok);
    expect(selected(watched.name), findsOneWidget);
    expect(playback.channel, watched);

    // Held down it stops at the end, one press at a time it goes round.
    await tester.sendKeyDownEvent(_down, physicalKey: _physical(_down));
    for (var i = 0; i < 60; i++) {
      await tester.sendKeyRepeatEvent(_down, physicalKey: _physical(_down));
    }
    await tester.sendKeyUpEvent(_down, physicalKey: _physical(_down));
    await settle(tester);
    expect(selected(lib.visibleChannels.last.name), findsOneWidget);
    await press(tester, _down);
    expect(selected(lib.visibleChannels.first.name), findsOneWidget);
    await back(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('in English the hints of the list are all in English', (
    tester,
  ) async {
    systemLanguage = 'en';
    addTearDown(() => systemLanguage = 'it');
    await start(tester);
    await press(tester, _ok);
    await press(tester, _ok);
    await press(tester, _left);
    expect(find.text('OK or →  channels  ·  Back  video'), findsOneWidget);
    engine.ready(); // no wait for the source left behind
    await tester.pump();
  });

  testWidgets('several playlists: "All" under each one, and you go back there', (
    tester,
  ) async {
    await start(tester, managed: true);
    await tester.runAsync(
      () =>
          lib.addSource(name: 'Seconda', location: lib.sources.first.location),
    );
    await settle(tester);
    await press(tester, _left);
    await press(tester, _down); // the first playlist
    await press(tester, _down);
    expect(selected('Tutti'), findsOneWidget);
    expect(lib.isEverythingOf(lib.topGroups.first), isTrue);
    expect(find.textContaining('(LCN)'), findsOneWidget);

    // Watching starts from there; reopening the list and leaving, "All" stays.
    await press(tester, _right);
    await press(tester, _ok);
    await press(tester, _ok);
    await press(tester, _left);
    await press(tester, _down);
    expect(lib.isEverythingOf(lib.topGroups.first), isFalse);
    await back(tester);
    expect(lib.isEverythingOf(lib.topGroups.first), isTrue);
    await tester.pump(const Duration(seconds: 3)); // the history
    expect(tester.takeException(), isNull);
    engine.ready(); // no wait for the source left behind
    await tester.pump();
  });

  testWidgets('OK held down and ☰ open the options', (tester) async {
    await start(tester);
    await hold(tester, _ok);
    expect(engine.opened, isEmpty, reason: 'it must not start watching too');
    expect(find.text('Informazioni sul canale'), findsOneWidget);
    await back(tester);
    await press(tester, LogicalKeyboardKey.contextMenu);
    expect(find.text('Informazioni sul canale'), findsOneWidget);
    // The first entry can also be reached with OK alone.
    await press(tester, _ok);
    await press(tester, _ok);
    expect(engine.opened.last, 'http://flussi.example/uno-hd');
    expect(browser, findsNothing);

    // The guide can be found without knowing any keys: → and then OK.
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(
      Focus.of(tester.element(find.text('Guida TV'))).hasPrimaryFocus,
      isTrue,
    );
    await press(tester, _ok);
    expect(find.byKey(const Key('tv-guide-title')), findsOneWidget);
    await back(tester);
    await back(tester);

    // On the video: the quick menu, from both keys.
    await hold(tester, _ok);
    expect(menu, findsOneWidget);
    expect(
      find.descendant(of: menu, matching: find.text('Guida TV')),
      findsOneWidget,
    );
    await back(tester);
    expect(menu, findsNothing);
    await press(tester, LogicalKeyboardKey.contextMenu);
    expect(menu, findsOneWidget);
    // An entry with a check mark changes without leaving.
    for (var i = 0; i < 3; i++) {
      await press(tester, _down);
    }
    await tester.runAsync(() async {
      await tester.sendKeyEvent(_ok);
      // It writes it to the database, in the other isolate.
      for (var i = 0; i < 50; i++) {
        if (lib.isFavorite(playback.channel!.key)) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await settle(tester);
    expect(lib.isFavorite(playback.channel!.key), isTrue);
    expect(menu, findsOneWidget);
    await back(tester);
    expect(tester.takeException(), isNull);
    engine.ready(); // no wait for the source left behind
    await tester.pump();
  });

  testWidgets('the menu leads to everything, and you go back step by step', (
    tester,
  ) async {
    await start(tester);
    // Without ☰: the Menu entry at the top of the groups.
    await press(tester, _left);
    for (var i = 0; i < 4; i++) {
      await press(tester, _up);
    }
    expect(selected('Menù'), findsOneWidget);
    await press(tester, _ok);
    expect(menu, findsOneWidget);
    while (find.text('Tutte le funzioni').evaluate().isEmpty) {
      await press(tester, _down);
    }
    for (var i = 0; i < 12; i++) {
      final here = FocusManager.instance.primaryFocus!.context!;
      if (find
          .descendant(
            of: find.byElementPredicate((e) => e == here),
            matching: find.text('Tutte le funzioni'),
          )
          .evaluate()
          .isNotEmpty) {
        break;
      }
      await press(tester, _down);
    }
    await press(tester, _ok);
    expect(find.text('Strumenti'), findsOneWidget);
    expect(find.text('Schermo intero'), findsNothing);
    await back(tester);
    expect(find.text('Esci da Palinsestra'), findsOneWidget);
    await back(tester);
    expect(menu, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Manage: lists, groups and order with the remote control alone', (
    tester,
  ) async {
    await start(tester, managed: true);

    /// Lets the databases work until [done].
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 80 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(done(), isTrue);
      await settle(tester);
    }

    bool shown(String text) => find.text(text).evaluate().isNotEmpty;
    bool focused(String text) =>
        FocusManager.instance.primaryFocus?.context != null &&
        find
            .descendant(
              of: find.byElementPredicate(
                (e) => e == FocusManager.instance.primaryFocus!.context,
              ),
              matching: find.text(text),
            )
            .evaluate()
            .isNotEmpty;

    await press(tester, _left);
    for (var i = 0; i < 9 && selected('Gestisci').evaluate().isEmpty; i++) {
      await press(tester, _up);
    }
    expect(selected('Gestisci'), findsOneWidget);
    await press(tester, _ok);
    await until(() => shown('Prova') && shown('Aggiungi una playlist'));
    expect(focused('Prova'), isTrue);

    // → says what can be done with the row.
    await press(tester, _right);
    expect(menu, findsOneWidget);
    expect(find.text('Spegni'), findsOneWidget);
    await back(tester);
    await press(tester, _ok);
    await until(() => shown('Italia'));

    // The arrows take a row further down; Back puts it back.
    final before = [for (final g in lib.topGroups) g.name];
    expect(before.length, greaterThan(1));
    await until(() => focused(before.first));
    Future<void> grab() async {
      await press(tester, _right);
      for (var i = 0; i < 9 && !focused('Sposta con le frecce'); i++) {
        await press(tester, _down);
      }
      await press(tester, _ok);
      expect(find.textContaining('OK lascia qui'), findsOneWidget);
    }

    await grab();
    await press(tester, _down);
    await back(tester);
    await until(() => find.textContaining('OK apre').evaluate().isNotEmpty);
    expect([for (final g in lib.topGroups) g.name], before);
    await until(() => focused(before.first));
    await grab();
    await press(tester, _down);
    await press(tester, _ok);
    await until(() => lib.topGroups.first.name == before[1]);
    expect(focused(before.first), isTrue);

    // Hiding, and then showing again: the disabled row can still be reached.
    await press(tester, _right);
    for (var i = 0; i < 9 && !focused('Nascondi'); i++) {
      await press(tester, _down);
    }
    await press(tester, _ok);
    await until(() => !lib.topGroups.any((g) => g.name == before.first));
    await until(() => shown('Nascosto'));
    await press(tester, _ok);
    expect(find.text('Mostra'), findsOneWidget);
    await back(tester);

    // The playlist's other settings, from its row's menu.
    await back(tester);
    await until(() => focused('Prova'));
    await press(tester, _right);
    for (var i = 0; i < 12 && !focused('Altre impostazioni…'); i++) {
      await press(tester, _down);
    }
    await press(tester, _ok);
    await until(() => focused('Aggiornamento automatico'));
    for (var i = 0; i < 12 && !focused('Regole'); i++) {
      await press(tester, _down);
    }
    await press(tester, _ok);
    await until(() => focused('Aggiungi una regola'));
    await back(tester);

    // The history brings back how things were, always with the arrows.
    await back(tester);
    await until(() => focused('Prova'));
    await press(tester, _right);
    for (var i = 0; i < 12 && !focused('Cronologia…'); i++) {
      await press(tester, _down);
    }
    await press(tester, _ok);
    await until(() => shown('Attuale'));
    final versions = find.byIcon(Icons.history).evaluate().length;
    for (var i = 1; i < versions; i++) {
      await press(tester, _down);
    }
    await press(tester, _ok);
    await until(() => focused('Che cosa è cambiato da allora'));
    await press(tester, _down);
    await press(tester, _ok);
    await settle(tester);
    expect(focused('Ripristina'), isTrue);
    await press(tester, _ok);
    await until(() => lib.topGroups.any((g) => g.name == before.first));
  });

  testWidgets('what to import, with the remote control alone', (tester) async {
    await start(tester, managed: true);
    final remote = RemoteLists(library: lib);
    addTearDown(remote.dispose);
    // Another playlist, still waiting for the choice.
    final file = File('${Directory.systemTemp.createTempSync().path}/due.m3u')
      ..writeAsStringSync(
        '#EXTM3U\n${[
          for (final (c, g) in [('Alfa', 'A'), ('Beta', 'A'), ('Gamma', 'B'), ('Delta', 'C')]) '#EXTINF:-1 group-title="$g",$c\nhttp://x/$c\n',
        ].join()}',
      );
    addTearDown(() => file.parent.deleteSync(recursive: true));
    await tester.runAsync(
      () => lib.addSource(name: 'Nuova', location: file.path, choose: true),
    );

    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 80 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(done(), isTrue);
      await settle(tester);
    }

    bool shown(String text) => find.text(text).evaluate().isNotEmpty;
    bool focused(String text) => find
        .descendant(
          of: find.byElementPredicate(
            (e) => e == FocusManager.instance.primaryFocus?.context,
          ),
          matching: find.text(text),
        )
        .evaluate()
        .isNotEmpty;
    Future<void> reach(String text) async {
      for (var i = 0; i < 15 && !focused(text); i++) {
        await press(tester, _down);
      }
      expect(focused(text), isTrue, reason: text);
    }

    await press(tester, _left);
    for (var i = 0; i < 9 && selected('Gestisci').evaluate().isEmpty; i++) {
      await press(tester, _up);
    }
    await press(tester, _ok);
    await until(() => shown('In attesa: scegli che cosa importare'));
    await reach('Nuova');
    await press(tester, _ok);
    await until(() => shown('Importa 4 su 4'));
    expect(focused('Importa 4 su 4'), isTrue);

    await reach('A');
    await press(tester, _ok);
    await until(() => shown('Importa 2 su 4'));
    expect(focused('A'), isTrue);
    // → opens the group; its channels are ticked one by one.
    await press(tester, _right);
    expect(menu, findsOneWidget);
    await press(tester, _ok);
    await until(() => shown('Beta'));
    await reach('Beta');
    await press(tester, _ok);
    await until(() => shown('1 su 2'));

    // Back asks, and starts on "Import".
    await back(tester);
    expect(focused('Importa 3 su 4'), isTrue);
    await press(tester, _ok);
    await until(() => shown('Fatto, canali importati: 3'));
    final id = lib.sources.last.id;
    expect(lib.isPending(id), isFalse);
    final names = {for (final c in lib.library!.allChannels) c.name};
    expect(names, containsAll(['Beta', 'Gamma', 'Delta']));
    expect(names, isNot(contains('Alfa')));
  });

  testWidgets('player controls with →, and Back twice to leave', (
    tester,
  ) async {
    await start(tester);
    await press(tester, _ok);
    engine.ready();
    await settle(tester);
    await press(tester, _right);
    final focus = FocusManager.instance.primaryFocus!;
    expect(focus.context!.widget, isNot(isA<RemoteTarget>()));
    expect(
      find.ancestor(
        of: find.byElementPredicate((e) => e == focus.context),
        matching: find.byKey(const Key('tv-video')),
      ),
      findsOneWidget,
    );
    final opened = engine.opened.length;
    await press(tester, _right);
    await press(tester, _up);
    expect(engine.opened.length, opened, reason: 'no zapping in the bar');

    // The bar disappears by itself: the keys go back to the video.
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    await press(tester, _up);
    expect(engine.opened.length, opened + 1);

    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call.method);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await back(tester);
    expect(find.text('Premi ancora Indietro per uscire'), findsOneWidget);
    expect(calls, isNot(contains('SystemNavigator.pop')));
    await back(tester);
    expect(calls, contains('SystemNavigator.pop'));
  });

  testWidgets('technical info and link from the bar; Back closes', (
    tester,
  ) async {
    await start(tester);
    await press(tester, _ok);
    engine.ready();
    await settle(tester);
    Future<void> choose(String key) async {
      await press(tester, _right);
      Focus.of(
        tester.element(
          find.descendant(
            of: find.byKey(Key(key)),
            matching: find.byType(Text),
          ),
        ),
      ).requestFocus();
      await tester.pump();
      await press(tester, _ok);
    }

    await choose('osd-stats');
    expect(find.byKey(const Key('stream-info')), findsOneWidget);
    expect(find.text('Fotogrammi persi'), findsOneWidget);
    expect(find.text('non disponibile'), findsWidgets);
    expect(find.byKey(const Key('stream-info-copy')), findsNothing);
    await back(tester); // first the info, then the bar
    expect(find.byKey(const Key('stream-info')), findsNothing);
    await back(tester);
    expect(find.text('Premi ancora Indietro per uscire'), findsNothing);

    await choose('osd-link');
    expect(find.text(playback.variant!.entry.streamUrl), findsOneWidget);
    expect(find.bySemanticsLabel('Codice QR del link'), findsOneWidget);
    expect(find.text('Copia'), findsNothing);
    await back(tester);
    expect(find.text('Chiudi'), findsNothing);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('holding it down opens only the last channel', (tester) async {
    await start(tester);
    await press(tester, _ok);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 700)),
    );
    final before = engine.opened.length;
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(_up);
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      engine.opened.length,
      before + 1,
      reason: 'the first starts right away',
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(playback.channel!.name, 'Plugin', reason: 'Tre was skipped');
    expect(engine.opened, isNot(contains('http://flussi.example/tre')));
  });

  testWidgets('numbers, 0 for the previous channel and unnamed keys', (
    tester,
  ) async {
    await start(tester);
    await press(tester, LogicalKeyboardKey.digit2);
    await tester.pump(HomePageNumbers.delay);
    await settle(tester);
    expect(playback.channel!.name, 'Due');
    expect(browser, findsNothing);
    await press(tester, LogicalKeyboardKey.digit3);
    await tester.pump(HomePageNumbers.delay);
    expect(playback.channel!.name, 'Radio Tre');
    await press(tester, LogicalKeyboardKey.digit0);
    expect(playback.channel!.name, 'Due');

    // Two keys that Android both calls "unknown".
    KeyDownEvent odd(int scan) => KeyDownEvent(
      physicalKey: PhysicalKeyboardKey(LogicalKeyboardKey.androidPlane + scan),
      logicalKey: const LogicalKeyboardKey(LogicalKeyboardKey.androidPlane),
      timeStamp: Duration.zero,
    );
    final a = remoteKey(odd(300)), b = remoteKey(odd(301));
    expect(a, isNot(b));
    expect(keyName(a), 'Tasto 300');
    settings.bindKey(AppAction.quickMenu, a);
    expect(settings.actionOf(a), AppAction.quickMenu);
    expect(settings.actionOf(b), isNull);
    HardwareKeyboard.instance.handleKeyEvent(odd(300));
    await settle(tester);
    expect(menu, findsOneWidget);
  });

  testWidgets('guide: arrows, OK, options and programme card', (tester) async {
    final now = DateTime.now();
    final hour = DateTime(now.year, now.month, now.day, now.hour);
    DateTime at(int h) => hour.add(Duration(hours: h));
    await start(
      tester,
      epg: xmltv([
        ('uno.it', at(-1), 'Mattino Uno'),
        ('uno.it', at(0), 'Adesso Uno'),
        ('uno.it', at(1), 'Poi Uno'),
        ('uno.it', at(2), 'Ancora Uno'),
        ('due.it', at(0), 'Adesso Due'),
        ('due.it', at(1), 'Poi Due'),
      ]),
    );
    await press(tester, _ok);
    await press(tester, LogicalKeyboardKey.guide);
    Future<void> arrive() async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
      }
    }

    await arrive();
    String title() =>
        tester.widget<Text>(find.byKey(const Key('tv-guide-title'))).data!;
    expect(title(), 'Adesso Uno');
    await press(tester, _right);
    expect(title(), 'Poi Uno');
    await press(tester, _down);
    expect(title(), 'Poi Due', reason: 'same time, channel below');
    await press(tester, _left);
    expect(title(), 'Adesso Due');
    await press(tester, _right);
    // Not on air yet: OK opens the card, already on "Watch".
    await press(tester, _ok);
    expect(find.byKey(const Key('guide-reminder')), findsOneWidget);
    await back(tester);
    // OK held down: options.
    await hold(tester, _ok);
    expect(find.text('La sera, alle 21'), findsOneWidget);
    await back(tester);
    await press(tester, _left);
    // On air: OK watches at once and closes the guide.
    await press(tester, _ok);
    expect(engine.opened.last, 'http://flussi.example/due');
    await settle(tester);
    expect(find.byKey(const Key('tv-guide')), findsNothing);
    await press(tester, _up);
    expect(engine.opened.last, 'http://flussi.example/tre');
    expect(tester.takeException(), isNull);
  });

  testWidgets('guide on the phone: narrow column and buttons in the menu', (
    tester,
  ) async {
    await start(tester, size: const Size(360, 740));
    settings.tvUi = TvUi.never;
    await settle(tester);
    await tester.tap(find.byTooltip('Guida (G)'));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('guide-more')), findsOneWidget);
    await tester.tap(find.byKey(const Key('guide-more')));
    await settle(tester);
    await tester.tap(find.text('Giorno dopo'));
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('text field: the arrows leave it; desktop screen', (
    tester,
  ) async {
    // A box declaring 1920 points: it is drawn like a TV, everything doubled.
    await start(tester, size: const Size(1920, 1080));
    expect(MediaQuery.sizeOf(tester.element(browser)), const Size(960, 540));
    expect(
      tester.getSize(find.byKey(const Key('tv-selected'))).height,
      50,
      reason: 'logical size; on the screen it is double',
    );
    await press(tester, _left);
    for (var i = 0; i < 3; i++) {
      await press(tester, _up);
    }
    await press(tester, _down);
    expect(selected('Cerca un canale'), findsOneWidget);
    await press(tester, _ok);
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'due');
    await press(tester, _down);
    await press(tester, _ok);
    if (find.byType(TextField).evaluate().isNotEmpty) {
      await press(tester, _right);
      await press(tester, _ok);
    }
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

PhysicalKeyboardKey _physical(LogicalKeyboardKey k) => switch (k) {
  _ok => PhysicalKeyboardKey.select,
  LogicalKeyboardKey.guide => PhysicalKeyboardKey.f13,
  LogicalKeyboardKey.contextMenu => PhysicalKeyboardKey.contextMenu,
  LogicalKeyboardKey.digit0 => PhysicalKeyboardKey.digit0,
  LogicalKeyboardKey.digit2 => PhysicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3 => PhysicalKeyboardKey.digit3,
  _up => PhysicalKeyboardKey.arrowUp,
  _down => PhysicalKeyboardKey.arrowDown,
  _left => PhysicalKeyboardKey.arrowLeft,
  _ => PhysicalKeyboardKey.arrowRight,
};
