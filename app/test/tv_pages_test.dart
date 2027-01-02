// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/app_tools.dart';
import 'package:palinsestra/src/device_manager.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/local_recorder.dart';
import 'package:palinsestra/src/media_library.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/remote_lists.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/tv_install.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/app_menu.dart';
import 'package:palinsestra/src/ui/tv_scope.dart';
import 'package:palinsestra/src/vpn.dart';

import 'helpers.dart';

class _Secrets implements SecretStore {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String value) async {}
  @override
  Future<void> delete(String key) async {}
  @override
  Future<Map<String, String>> readAll() async => {};
}

const _all = 'Tutte le funzioni';

/// Entries of the TV menu that open a page or a window.
const _pages = [
  ['Guida TV'],
  ['Cerca un canale…'],
  ['Registrazioni'],
  ['Film e serie'],
  ['Audio, sottotitoli e immagine…'],
  ['Mostra link'],
  ['Gestisci playlist e canali'],
  ['Impostazioni'],
  [_all, 'File', 'Aggiungi playlist…'],
  [_all, 'File', 'Collega un server Palinsestra…'],
  [_all, 'File', 'Esporta una playlist…'],
  [_all, 'File', 'Gestore playlist…'],
  [_all, 'File', 'Gestisci da un altro dispositivo…'],
  [_all, 'File', 'TV e altri dispositivi…'],
  [_all, 'File', 'Installa su una TV o un telefono…'],
  [_all, 'File', 'Pulizia doppioni…'],
  [
    _all,
    'File',
    'Profili di playlist',
    'Salva le playlist attive come profilo…',
  ],
  [_all, 'File', 'Guide TV (XMLTV)…'],
  [_all, 'Canali', 'Vai al numero…'],
  [_all, 'Canali', 'Mostra', 'Nuova lista di preferiti…'],
  [_all, 'Canali', 'Ordina', 'Numera i canali in elenco…'],
  [_all, 'Canali', 'Ordina', 'Cronologia dell\'ordine…'],
  [_all, 'Canali', 'Numero del canale in visione…'],
  [_all, 'Canali', 'Informazioni sul canale in visione'],
  [_all, 'Programmi', 'Registra il canale…'],
  [_all, 'Programmi', 'Nuova registrazione automatica…'],
  [_all, 'Riproduzione', 'Timer di spegnimento', 'Scegli tu…'],
  [_all, 'Strumenti', 'VPN…'],
  [_all, 'Strumenti', 'Controllo parentale…'],
  [_all, 'Aiuto', 'Aggiornamenti…'],
  [_all, 'Aiuto', 'Informazioni su Palinsestra'],
  [_all, 'Tasti del telecomando'],
];

void main() {
  setUp(() => HttpOverrides.global = null);

  Future<void> settle(WidgetTester tester, [int rounds = 1]) async {
    for (var i = 0; i < rounds; i++) {
      if (rounds > 1) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k);
    await settle(tester);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await settle(tester);
  }

  FocusNode focus() => FocusManager.instance.primaryFocus!;

  /// Is [text] inside what is highlighted?
  bool on(String text) => find
      .descendant(
        of: find.byElementPredicate((e) => e == focus().context),
        matching: find.text(text),
      )
      .evaluate()
      .isNotEmpty;

  /// The whole app on a TV, watching the first channel, with a film and a
  /// finished recording.
  Future<LibraryController> start(
    WidgetTester tester, {
    TvUi tvUi = TvUi.always,
    Size size = const Size(960, 540),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final settings = AppSettings(tvUi: tvUi);
    final engine = FakeEngine();
    final playback = PlaybackController(engine);
    final now = DateTime.now().toUtc();
    File('${t.dir.path}/prova.ts').writeAsStringSync('x' * 2000);
    File('${t.dir.path}/recordings.json').writeAsStringSync(
      jsonEncode([
        {
          'id': '2',
          'channelId': 'x',
          'channel': 'Due',
          'title': 'Trasmissione',
          'autoTitle': false,
          'start': now.subtract(const Duration(hours: 2)).toIso8601String(),
          'stop': now.subtract(const Duration(hours: 1)).toIso8601String(),
          'state': 'done',
          'file': 'prova.ts',
          'error': null,
        },
      ]),
    );
    final (server, recorder, vpn, media, remote, devices) = (await tester
        .runAsync(() async {
          final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
          server.listen((r) {
            r.response.write(
              jsonEncode(switch (r.uri.queryParameters['action']) {
                null => {
                  'user_info': {'auth': 1, 'status': 'Active'},
                },
                'get_vod_categories' => [
                  {'category_id': '1', 'category_name': 'Commedie'},
                ],
                'get_vod_streams' => [
                  {
                    'stream_id': 1,
                    'name': 'Un film',
                    'category_id': '1',
                    'container_extension': 'mkv',
                  },
                ],
                _ => <Object?>[],
              }),
            );
            unawaited(r.response.close());
          });
          await lib.addSource(name: 'Prova', location: t.playlistFile.path);
          await lib.addXtream(
            name: 'Casa',
            login: XtreamLogin(
              Uri.parse('http://127.0.0.1:${server.port}/'),
              'io',
              'segreta',
            ),
          );
          final media = MediaLibrary(
            library: lib,
            playback: playback,
            settings: settings,
            file: File('${t.dir.path}/viewing.json'),
          );
          await media.update(media.sources.single);
          return (
            server,
            await LocalRecorder.start(
              library: lib,
              settings: settings,
              root: t.dir.path,
              directory: t.dir.path,
              free: (_) async => 100 * 1000 * 1000 * 1000,
            ),
            await VpnController.load(
              File('${t.dir.path}/vpn.json'),
              secrets: _Secrets(),
              apply: (_) async {},
              helper: '/bin/true',
            ),
            media,
            RemoteLists(library: lib),
            DeviceManager(vault: MemoryCredentialVault())
              ..installer = InstallController(
                folder: Directory('${t.dir.path}/installers')..createSync(),
                helper: '/bin/true',
              ),
          );
        }))!;
    addTearDown(
      () => tester.runAsync(() async {
        await recorder.close();
        await vpn.close();
        media.dispose();
        remote.dispose();
        devices.dispose();
        lib.dispose();
        await server.close(force: true);
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        settings: settings,
        video: (_) => const ColoredBox(color: Color(0xFF203040)),
        window: FakeWindow(),
        recorder: recorder,
        media: media,
        remote: remote,
        devices: devices,
        tools: AppTools.mobile(vpn: vpn, quit: () async {}),
      ),
    );
    await settle(tester, 4);
    if (tvUi == TvUi.never) return lib;
    await press(tester, LogicalKeyboardKey.select); // watches the first one
    engine.ready(); // no wait for the source left behind
    await tester.pump(const Duration(seconds: 1));
    return lib;
  }

  /// Opens the entry of the TV menu that [path] leads to.
  Future<void> open(WidgetTester tester, List<String> path) async {
    await press(tester, LogicalKeyboardKey.contextMenu);
    for (final label in path) {
      for (var i = 0; i < 40 && !on(label); i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(on(label), isTrue, reason: '$path');
      await press(tester, LogicalKeyboardKey.select);
    }
    await settle(tester, 4);
    expect(find.byKey(const Key('tv-menu')), findsNothing, reason: '$path');
  }

  NavigatorState navigator(WidgetTester tester) =>
      tester.state<NavigatorState>(find.byType(Navigator).first);

  testWidgets('every page of the menu: the arrows highlight, Back goes back', (
    tester,
  ) async {
    await start(tester);
    final dead = <String>[], stuck = <String>[];
    for (final path in _pages) {
      await open(tester, path);
      expect(navigator(tester).canPop(), isTrue, reason: '$path: page open');
      var lit = false;
      for (final k in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowUp,
      ]) {
        await press(tester, k);
        // The page as a whole does not count; the guide moves by itself.
        lit |=
            focus().rect.height < 400 ||
            focus().context!.findAncestorWidgetOfExactType<RemoteTarget>() !=
                null;
      }
      if (!lit) dead.add('$path');
      await back(tester);
      if (navigator(tester).canPop()) {
        stuck.add('$path');
        navigator(tester).popUntil((r) => r.isFirst);
      }
      await settle(tester);
    }
    expect(dead, isEmpty, reason: 'nothing highlighted');
    expect(stuck, isEmpty, reason: 'Back does not leave');
    expect(tester.takeException(), isNull);
  });

  // Android 15 and later and every iPhone draw the pages under the status bar,
  // the navigation bar and the notch: what is there cannot be tapped.
  testWidgets('the pages on a phone: nothing under the system bars', (
    tester,
  ) async {
    const window = Size(1280, 800);
    await start(tester, tvUi: TvUi.never, size: window);
    const others = ['Guida TV', 'Film e serie', 'Registrazioni'];
    // The menu of computers gives all the entries at once.
    List<MenuCommand> commands() => [
      for (final g in tester.widget<AppMenuBar>(find.byType(AppMenuBar)).menus)
        ...g.commands,
    ];
    final entries = [
      for (final c in commands())
        if (c.onSelected != null &&
            (c.label.endsWith('…') || others.contains(c.label)))
          c.label,
    ];
    final pages = <String>[], covered = <String>[];
    final hour = RegExp(r'^\d\d:\d\d$');
    for (final label in entries) {
      commands().firstWhere((c) => c.label == label).onSelected!();
      await settle(tester, 4);
      final page = find
          .bySubtype<Scaffold>()
          .hitTestable()
          .evaluate()
          .lastOrNull;
      // The system bars are already left out of the dialogs.
      if (page != null &&
          ModalRoute.of(page) is PageRoute &&
          !ModalRoute.of(page)!.isFirst) {
        pages.add(label);
        for (final (size, bars) in const [
          (Size(400, 860), FakeViewPadding(top: 48, bottom: 48)),
          (
            Size(860, 400),
            FakeViewPadding(left: 48, right: 48, top: 24, bottom: 21),
          ),
        ]) {
          tester.view
            ..physicalSize = size
            ..padding = bars
            ..viewPadding = bars;
          await settle(tester);
          // Every list scrolled to its end.
          for (final e in find.byType(Scrollable).hitTestable().evaluate()) {
            final at =
                ((e as StatefulElement).state as ScrollableState).position;
            if (at.axis == Axis.vertical) at.jumpTo(at.maxScrollExtent);
          }
          await settle(tester, 2);
          for (final f in [
            find.byType(IconButton),
            find.bySubtype<ButtonStyleButton>(),
            find.byType(EditableText),
            // The hours of the guide go beyond its sides.
            find.byWidgetPredicate(
              (w) => w is Text && !hour.hasMatch(w.data ?? ''),
            ),
          ]) {
            for (final e in f.hitTestable().evaluate()) {
              final r = tester.getRect(find.byElementPredicate((x) => x == e));
              if (r.left < bars.left ||
                  r.right > size.width - bars.right ||
                  r.bottom > size.height - bars.bottom) {
                covered.add('$label: ${e.widget} $r');
              }
            }
          }
        }
        tester.view
          ..physicalSize = window
          ..padding = FakeViewPadding.zero
          ..viewPadding = FakeViewPadding.zero;
      }
      navigator(tester).popUntil((r) => r.isFirst);
      await settle(tester);
    }
    expect(pages, containsAll(['Impostazioni…', ...others]));
    expect(covered, isEmpty);
    // The home page behind, with the menu bar, is not made for a phone.
    tester.takeException();
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('Recordings: from the list to the buttons of a row', (
    tester,
  ) async {
    await start(tester);
    await open(tester, ['Registrazioni']);
    String? tip() =>
        focus().context?.findAncestorWidgetOfExactType<IconButton>()?.tooltip;
    // OK without anything highlighted: it shows where to start.
    await press(tester, LogicalKeyboardKey.select);
    expect(on('Trasmissione'), isTrue);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(tip(), 'Guarda Trasmissione');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(tip(), 'Elimina Trasmissione');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(tip(), isNot(contains('Trasmissione')), reason: 'bar at the top');
    expect(tip(), isNotNull);
  });

  testWidgets('a drop-down list opens with OK and never traps the arrows', (
    tester,
  ) async {
    await start(tester);
    await open(tester, [_all, 'File', 'Esporta una playlist…']);
    await settle(tester);
    // Which of the two playlists.
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    final list = find.byKey(const Key('export-format'));
    bool inside() => find
        .descendant(
          of: list,
          matching: find.byElementPredicate((e) => e == focus().context),
        )
        .evaluate()
        .isNotEmpty;
    for (var i = 0; i < 12 && !inside(); i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(inside(), isTrue);
    String shown() => tester
        .widget<EditableText>(
          find.descendant(of: list, matching: find.byType(EditableText)),
        )
        .controller
        .text;
    final before = shown();

    await press(tester, LogicalKeyboardKey.select);
    expect(find.byKey(const Key('tv-menu')), findsOneWidget);
    expect(on(before), isTrue, reason: 'it starts from the present choice');
    await back(tester);
    expect(shown(), before);
    expect(inside(), isTrue, reason: 'Back only closes the choices');

    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(shown(), isNot(before));
    expect(inside(), isTrue);

    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(inside(), isFalse);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(inside(), isTrue);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(inside(), isFalse);
  });

  testWidgets('first start: from the empty page a playlist can be added', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    addTearDown(
      () => tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    final lib = LibraryController(t.backend);
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: PlaybackController(FakeEngine()),
        settings: AppSettings(tvUi: TvUi.always),
        video: (_) => const ColoredBox(color: Color(0xFF203040)),
        window: FakeWindow(),
        remote: RemoteLists(library: lib),
      ),
    );
    await settle(tester, 3);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(on('Aggiungi playlist'), isTrue);
    await press(tester, LogicalKeyboardKey.select);
    expect(navigator(tester).canPop(), isTrue);
  });
}
