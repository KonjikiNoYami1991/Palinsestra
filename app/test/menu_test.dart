// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/key_bindings.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/app_menu.dart';

import 'helpers.dart';

void main() {
  late LibraryController lib;
  late AppSettings settings;
  late PlaybackController playback;
  late FakeWindow window;

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    lib = LibraryController(t.backend);
    settings = AppSettings();
    playback = PlaybackController(FakeEngine());
    window = FakeWindow();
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
        video: (_) => const ColoredBox(color: Color(0xFF000000)),
        window: window,
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
  }

  List<MenuCommand> commands(WidgetTester tester) => [
    for (final m in tester.widget<AppMenuBar>(find.byType(AppMenuBar)).menus)
      ...m.commands,
  ];

  const desktop = TargetPlatformVariant({
    TargetPlatform.linux,
    TargetPlatform.windows,
    TargetPlatform.macOS,
  });
  const inWindow = TargetPlatformVariant({
    TargetPlatform.linux,
    TargetPlatform.windows,
  });

  testWidgets('nei menù ci sono tutte le azioni della tastiera', (
    tester,
  ) async {
    await start(tester);
    final all = commands(tester);
    expect({for (final c in all) ?c.action}, AppAction.values.toSet());
    final keys = [for (final c in all) ?c.shortcut];
    expect(keys.toSet(), hasLength(keys.length), reason: 'tasti doppi');
    expect(tester.takeException(), isNull);
  }, variant: desktop);

  testWidgets('dal menù Vista i gruppi spariscono e tornano', (tester) async {
    await start(tester);
    Future<void> pick() async {
      await tester.tap(find.text('Vista'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Colonna dei gruppi'));
      await tester.pumpAndSettle();
    }

    final page = tester.element(find.byType(Scaffold));
    await pick();
    expect(settings.showGroups, isFalse);
    await pick();
    expect(settings.showGroups, isTrue);

    // Solo il video: niente barra, e la pagina resta quella.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(find.byKey(const Key('menu-bar')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('menu-bar')), findsOneWidget);
    expect(page.mounted, isTrue);
    expect(tester.takeException(), isNull);
  }, variant: inWindow);

  testWidgets('usciti dallo schermo intero dal sistema tornano le colonne', (
    tester,
  ) async {
    await start(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(find.text('Tutti i canali'), findsNothing);
    window.leftFullscreen!();
    await tester.pump();
    expect(find.text('Tutti i canali'), findsOneWidget);
  });

  testWidgets('F10 e i tasti con Ctrl', (tester) async {
    await start(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.pumpAndSettle();
    expect(find.text('Aggiungi playlist…'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Aggiungi playlist…'), findsNothing);

    Future<void> ctrl(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    settings.showChannels = false;
    await tester.pump();
    await ctrl(LogicalKeyboardKey.keyF);
    expect(settings.showChannels, isTrue);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Cerca canale');
    await ctrl(LogicalKeyboardKey.comma);
    expect(find.text('Impostazioni'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: inWindow);

  testWidgets('macOS: menù di sistema, spenti dietro una finestra', (
    tester,
  ) async {
    final sent = <Map<Object?, Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.menu,
      (call) async {
        if (call.method == 'Menu.setMenus') {
          sent.add(call.arguments as Map<Object?, Object?>);
        }
        return null;
      },
    );
    await start(tester);
    expect(find.byKey(const Key('menu-bar')), findsNothing);
    Iterable<Map<Object?, Object?>> flat(Object? items) sync* {
      for (final i in (items! as List).cast<Map<Object?, Object?>>()) {
        yield i;
        if (i['children'] case final c?) yield* flat(c);
      }
    }

    Map<Object?, Object?> item(String label) =>
        flat(sent.last['0']).firstWhere((i) => i['label'] == label);
    expect(item('✓ Colonna dei gruppi (B)')['enabled'], isTrue);
    final before = sent.length;
    playback.showInfo();
    await playback.setVolume(40);
    await tester.pump();
    expect(sent, hasLength(before), reason: 'niente di nuovo da mostrare');

    // Scelta dalla barra di macOS, poi una finestra davanti.
    Future<void> choose(String label) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.menu.name,
        SystemChannels.menu.codec.encodeMethodCall(
          MethodCall('Menu.selectedCallback', item(label)['id']),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    await choose('✓ Colonna dei gruppi (B)');
    expect(settings.showGroups, isFalse);
    await choose('Aggiungi playlist…');
    expect(item('Colonna dei gruppi (B)')['enabled'], isFalse);
    expect(item('Muto (M)')['enabled'], isTrue);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('la barra del titolo segue canale, tema e solo video', (
    tester,
  ) async {
    await start(tester);
    expect(window.titleBars.last.line, 'Palinsestra');
    expect(window.titleBars.last.dark, isTrue);
    final c = lib.visibleChannels.first;
    await playback.play(c);
    await tester.pump();
    expect(window.titleBars.last.title, c.name);
    expect(
      window.titleBars.last.line,
      defaultTargetPlatform == TargetPlatform.macOS
          ? startsWith(c.name)
          : endsWith('– Palinsestra'),
    );
    settings.themeMode = ThemeMode.light;
    await tester.pump();
    // Il canale che si apre fa girare una rotella: niente pumpAndSettle.
    await tester.pump(const Duration(seconds: 1));
    expect(window.titleBars.last.dark, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pump();
    expect(window.titleBars.last.background, Colors.black);
    await playback.stop();
    await tester.pump();
    expect(window.titleBars.last.title, isNull);
  }, variant: desktop);
}
