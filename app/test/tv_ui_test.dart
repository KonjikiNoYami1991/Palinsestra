// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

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

import 'helpers.dart';

const _up = LogicalKeyboardKey.arrowUp;
const _down = LogicalKeyboardKey.arrowDown;
const _left = LogicalKeyboardKey.arrowLeft;
const _right = LogicalKeyboardKey.arrowRight;
const _ok = LogicalKeyboardKey.select;

/// Tutto col solo telecomando di una Fire TV: frecce, OK, Indietro, ☰.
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

  /// Senza ripetizioni, come fanno alcuni telecomandi.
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

  testWidgets('elenco, visione, zapping e ritorno', (tester) async {
    await start(tester);
    // Niente in visione: si parte dall'elenco, sul primo canale.
    expect(selected('Uno HD'), findsOneWidget);
    await press(tester, _down);
    expect(selected('Due'), findsOneWidget);
    await press(tester, _ok);
    expect(engine.opened.last, 'http://flussi.example/due');
    expect(browser, findsNothing);

    // Sul video: su è il canale dopo, giù quello prima, come sulla TV LG.
    await tester.pump(const Duration(seconds: 1));
    await press(tester, _up);
    expect(engine.opened.last, 'http://flussi.example/tre');

    // OK apre l'elenco sul canale in visione, Indietro torna al video.
    await press(tester, _ok);
    expect(selected('Radio Tre'), findsOneWidget);
    await back(tester);
    expect(browser, findsNothing);
    expect(playback.channel!.name, 'Radio Tre');

    // ← apre l'elenco, ancora ← passa ai gruppi; il gruppo si apre da solo.
    await press(tester, _left);
    await press(tester, _left);
    expect(selected('Tutti i canali'), findsOneWidget);
    await press(tester, _down);
    expect(lib.groupPath, isNotEmpty);
    // Solo uno sguardo: uscendo si torna al gruppo di prima.
    await back(tester);
    expect(lib.groupPath, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('più playlist: «Tutti» sotto ognuna, e si torna lì', (
    tester,
  ) async {
    await start(tester, managed: true);
    await tester.runAsync(
      () =>
          lib.addSource(name: 'Seconda', location: lib.sources.first.location),
    );
    await settle(tester);
    await press(tester, _left);
    await press(tester, _down); // la prima playlist
    await press(tester, _down);
    expect(selected('Tutti'), findsOneWidget);
    expect(lib.isEverythingOf(lib.topGroups.first), isTrue);
    expect(find.textContaining('(LCN)'), findsOneWidget);

    // Si guarda da lì; riaprendo l'elenco e uscendo, resta «Tutti».
    await press(tester, _right);
    await press(tester, _ok);
    await press(tester, _ok);
    await press(tester, _left);
    await press(tester, _down);
    expect(lib.isEverythingOf(lib.topGroups.first), isFalse);
    await back(tester);
    expect(lib.isEverythingOf(lib.topGroups.first), isTrue);
    await tester.pump(const Duration(seconds: 3)); // la cronologia
    expect(tester.takeException(), isNull);
  });

  testWidgets('OK tenuto premuto e ☰ aprono le opzioni', (tester) async {
    await start(tester);
    await hold(tester, _ok);
    expect(engine.opened, isEmpty, reason: 'non deve anche guardare');
    expect(find.text('Informazioni sul canale'), findsOneWidget);
    await back(tester);
    await press(tester, LogicalKeyboardKey.contextMenu);
    expect(find.text('Informazioni sul canale'), findsOneWidget);
    // La prima voce si raggiunge anche solo con OK.
    await press(tester, _ok);
    await press(tester, _ok);
    expect(engine.opened.last, 'http://flussi.example/uno-hd');
    expect(browser, findsNothing);

    // La guida si trova senza sapere tasti: → e poi OK.
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(
      Focus.of(tester.element(find.text('Guida TV'))).hasPrimaryFocus,
      isTrue,
    );
    await press(tester, _ok);
    expect(find.byKey(const Key('tv-guide-title')), findsOneWidget);
    await back(tester);
    await back(tester);

    // Sul video: il menù rapido, da tutti e due i tasti.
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
    // Una voce con la spunta si cambia senza uscire.
    for (var i = 0; i < 3; i++) {
      await press(tester, _down);
    }
    await tester.runAsync(() async {
      await tester.sendKeyEvent(_ok);
      // Lo scrive nell'archivio, nell'altro isolate.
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
  });

  testWidgets('dal menù si arriva a tutto, e si torna indietro per gradi', (
    tester,
  ) async {
    await start(tester);
    // Senza ☰: la voce Menù in cima ai gruppi.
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

  testWidgets('Gestisci: liste, gruppi e ordine col solo telecomando', (
    tester,
  ) async {
    await start(tester, managed: true);

    /// Lascia lavorare gli archivi finché [done].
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

    // → dice che cosa si può fare con la riga.
    await press(tester, _right);
    expect(menu, findsOneWidget);
    expect(find.text('Spegni'), findsOneWidget);
    await back(tester);
    await press(tester, _ok);
    await until(() => shown('Italia'));

    // Con le frecce si porta una riga più in basso; Indietro la rimette.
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

    // Nascondere, e poi rimostrare: la riga spenta si raggiunge ancora.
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

    // Le altre impostazioni della playlist, dal menù della sua riga.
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

    // Dalla cronologia si torna a com'era, sempre con le frecce.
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

  testWidgets('comandi del lettore con →, e Indietro due volte per uscire', (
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
    expect(engine.opened.length, opened, reason: 'nella barra non si zappa');

    // La barra sparisce da sola: i tasti tornano al video.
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

  testWidgets('info tecniche e link dalla barra; Indietro chiude', (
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
    await back(tester); // prima le info, poi la barra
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

  testWidgets('tenendo premuto si apre solo l\'ultimo canale', (tester) async {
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
    expect(engine.opened.length, before + 1, reason: 'il primo parte subito');
    await tester.pump(const Duration(milliseconds: 600));
    expect(playback.channel!.name, 'Plugin', reason: 'Tre è stato saltato');
    expect(engine.opened, isNot(contains('http://flussi.example/tre')));
  });

  testWidgets('numeri, 0 per il canale di prima e tasti senza nome', (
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

    // Due tasti che Android chiama entrambi "sconosciuto".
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

  testWidgets('guida: frecce, OK, opzioni e scheda', (tester) async {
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
    expect(title(), 'Poi Due', reason: 'stessa ora, canale sotto');
    await press(tester, _left);
    expect(title(), 'Adesso Due');
    await press(tester, _right);
    // Non è ancora in onda: OK apre la scheda, già su "Guarda".
    await press(tester, _ok);
    expect(find.byKey(const Key('guide-reminder')), findsOneWidget);
    await back(tester);
    // OK tenuto premuto: opzioni.
    await hold(tester, _ok);
    expect(find.text('La sera, alle 21'), findsOneWidget);
    await back(tester);
    await press(tester, _left);
    // In onda: OK guarda subito e chiude la guida.
    await press(tester, _ok);
    expect(engine.opened.last, 'http://flussi.example/due');
    await settle(tester);
    expect(find.byKey(const Key('tv-guide')), findsNothing);
    await press(tester, _up);
    expect(engine.opened.last, 'http://flussi.example/tre');
    expect(tester.takeException(), isNull);
  });

  testWidgets('guida sul telefono: colonna stretta e pulsanti nel menù', (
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

  testWidgets('campo di testo: le frecce ne escono; schermo da scrivania', (
    tester,
  ) async {
    // Un box che dichiara 1920 punti: si disegna come una TV, tutto doppio.
    await start(tester, size: const Size(1920, 1080));
    expect(MediaQuery.sizeOf(tester.element(browser)), const Size(960, 540));
    expect(
      tester.getSize(find.byKey(const Key('tv-selected'))).height,
      50,
      reason: 'misura logica; sullo schermo è il doppio',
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
