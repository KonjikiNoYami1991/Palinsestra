// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/reminders.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/guide_page.dart';

import 'helpers.dart';

void main() {
  Reminder at(DateTime start, [String title = 'Film']) => Reminder(
    channelKey: 'id:uno.it',
    channelName: 'Uno',
    title: title,
    start: start,
    stop: start.add(const Duration(hours: 2)),
  );

  test('series: all episodes, skipped ones stay skipped, early notice', () {
    fakeAsync((async) {
      final clock = async.getClock(DateTime.utc(2026, 12, 19, 20));
      final r = Reminders(now: clock.now);
      const s = ReminderSeries(
        channelKey: 'id:uno.it',
        channelName: 'Uno',
        title: 'Il  Quiz',
      );
      ({String title, DateTime start, DateTime? stop}) p(int day, String t) =>
          (title: t, start: DateTime.utc(2026, 12, day, 21), stop: null);
      final guide = [
        p(18, 'Il Quiz'), // past
        p(19, 'il quiz'),
        p(20, 'Il Quiz'),
        p(20, 'Altro'),
        p(21, ' IL QUIZ '),
      ];
      r.fillSeries(s, guide);
      expect(r.upcoming, isEmpty, reason: 'series not added yet');
      r.addSeries(s);
      expect(r.hasSeries('id:uno.it', 'il quiz'), isTrue);
      r.fillSeries(s, guide);
      expect(r.upcoming.map((x) => x.start.day), [19, 20, 21]);

      // Removed by hand: the guide does not put it back.
      r.remove(r.upcoming[1]);
      r.fillSeries(s, guide);
      expect(r.upcoming.map((x) => x.start.day), [19, 21]);

      // Advance: 10 minutes.
      r.lead = const Duration(minutes: 10);
      async.elapse(const Duration(minutes: 49));
      expect(r.due, isEmpty);
      async.elapse(const Duration(minutes: 2));
      expect(r.due.single.start.day, 19);

      r.removeSeries(s);
      expect(r.series, isEmpty);
      expect(r.upcoming, isEmpty);
      r.dispose();
    });
  });

  test('removing a series keeps what was skipped of the others', () {
    fakeAsync((async) {
      final clock = async.getClock(DateTime.utc(2026, 12, 19, 20));
      final r = Reminders(now: clock.now);
      ReminderSeries of(String title) => ReminderSeries(
        channelKey: 'id:uno.it',
        channelName: 'Uno',
        title: title,
      );
      final quiz = of('Il quiz'), news = of('Notizie');
      final guide = [
        for (final day in [20, 21])
          for (final (title, hour) in [('Il quiz', 21), ('Notizie', 20)])
            (
              title: title,
              start: DateTime.utc(2026, 12, day, hour),
              stop: null,
            ),
      ];
      r
        ..addSeries(quiz)
        ..addSeries(news)
        ..fillSeries(quiz, guide)
        ..fillSeries(news, guide);
      expect(r.upcoming, hasLength(4));
      r.remove(r.upcoming.firstWhere((x) => x.title == 'Il quiz'));

      // No more news: the quiz does not change.
      r
        ..removeSeries(news)
        ..fillSeries(quiz, guide);
      expect(r.upcoming.single.title, 'Il quiz');
      expect(r.upcoming.single.start.day, 21);

      // No series left on the channel: started again, it has every episode.
      r
        ..removeSeries(quiz)
        ..addSeries(quiz)
        ..fillSeries(quiz, guide);
      expect(r.upcoming, hasLength(2));
      r.dispose();
    });
  });

  // While the device sleeps the clock goes on, the timers do not.
  test('notice and start on time after the computer slept', () {
    fakeAsync((async) {
      var slept = Duration.zero;
      final clock = async.getClock(DateTime.utc(2026, 12, 19, 18));
      final r = Reminders(now: () => clock.now().add(slept));
      final started = <String>[];
      r.onStart = (x) => started.add(x.title);
      r.add(at(DateTime.utc(2026, 12, 19, 21)));
      async.elapse(const Duration(minutes: 30)); // 18:30
      slept = const Duration(hours: 2); // lid closed until 20:30
      async.elapse(const Duration(minutes: 29)); // 20:59
      expect(r.due.map((x) => x.title), ['Film']);
      expect(started, isEmpty);
      async.elapse(const Duration(minutes: 2)); // 21:01
      expect(started, ['Film']);
      r.dispose();
    });
  });

  test('series saved to file and old format read', () async {
    final dir = await Directory.systemTemp.createTemp('rem');
    addTearDown(() => dir.delete(recursive: true));
    final f = File('${dir.path}/reminders.json');
    final start = DateTime.now().toUtc().add(const Duration(days: 1));
    await f.writeAsString(
      '[{"channelKey":"id:uno.it","title":"Vecchio",'
      '"start":"${start.toIso8601String()}"}]',
    );
    final r = await Reminders.load(f);
    expect(r.upcoming.single.title, 'Vecchio');
    r.addSeries(
      const ReminderSeries(channelKey: 'k', channelName: 'K', title: 'TG'),
    );
    await r.flush();
    r.dispose();
    final again = await Reminders.load(f);
    expect(again.upcoming.single.title, 'Vecchio');
    expect(again.series.single.title, 'TG');
    again.dispose();
  });

  test('damaged file: set aside, and the reminders count as lost', () async {
    final dir = await Directory.systemTemp.createTemp('rem');
    addTearDown(() => dir.delete(recursive: true));
    final f = File('${dir.path}/reminders.json')
      ..writeAsStringSync('{"reminders": [{"channelKey": "mio');
    final told = <String>[];
    final r = await Reminders.load(f, log: told.add);
    addTearDown(r.dispose);
    expect(r.lost, isTrue);
    r.addSeries(
      const ReminderSeries(channelKey: 'k', channelName: 'K', title: 'TG'),
    );
    await r.flush();
    expect(File('${f.path}.rotto').readAsStringSync(), contains('mio'));
    expect(told, hasLength(1));
  });

  test('overlaps between different channels', () {
    fakeAsync((async) {
      final clock = async.getClock(DateTime.utc(2026, 12, 19, 20));
      final r = Reminders(now: clock.now);
      final film = at(DateTime.utc(2026, 12, 19, 21)); // 21–23 on Uno
      final tg = Reminder(
        channelKey: 'id:due.it',
        channelName: 'Due',
        title: 'TG',
        start: DateTime.utc(2026, 12, 19, 22),
      ); // without an end: one hour
      final dopo = Reminder(
        channelKey: 'id:due.it',
        channelName: 'Due',
        title: 'Dopo',
        start: DateTime.utc(2026, 12, 19, 23),
      );
      final stesso = at(DateTime.utc(2026, 12, 19, 22), 'Replica');
      for (final x in [film, tg, dopo, stesso]) {
        r.add(x);
      }
      expect(r.conflictsWith(film).map((x) => x.title), ['TG']);
      expect(r.conflictsWith(tg).map((x) => x.title), ['Film', 'Replica']);
      expect(r.conflictsWith(dopo).map((x) => x.title), ['Replica']);
      r.dispose();
    });
  });

  test('notice two minutes before, then gone; past ones do not enter', () {
    fakeAsync((async) {
      final clock = async.getClock(DateTime.utc(2026, 12, 19, 20));
      final r = Reminders(now: clock.now);
      final start = DateTime.utc(2026, 12, 19, 21);
      expect(r.add(at(DateTime.utc(2026, 12, 19, 19))), isFalse);
      expect(r.add(at(start)), isTrue);
      expect(r.has('id:uno.it', start), isTrue);
      expect(r.due, isEmpty);

      async.elapse(const Duration(minutes: 57, seconds: 59));
      expect(r.due, isEmpty);
      async.elapse(const Duration(seconds: 2));
      expect(r.due.single.title, 'Film');

      r.dismiss(r.due.single);
      expect(r.due, isEmpty);
      expect(r.upcoming, isEmpty);
      r.dispose();
    });
  });

  test('start of the programme and time moved by the guide', () {
    fakeAsync((async) {
      final clock = async.getClock(DateTime.utc(2026, 12, 19, 20));
      final r = Reminders(now: clock.now);
      final started = <String>[];
      r.onStart = (x) => started.add(x.title);
      r.add(at(DateTime.utc(2026, 12, 19, 21)));

      // The guide moves the film to 21:30: notice and start follow.
      r.move(
        r.upcoming.single,
        DateTime.utc(2026, 12, 19, 21, 30),
        DateTime.utc(2026, 12, 19, 23, 30),
      );
      expect(r.upcoming.single.start, DateTime.utc(2026, 12, 19, 21, 30));
      async.elapse(const Duration(hours: 1, minutes: 1));
      expect(r.due, isEmpty);
      expect(started, isEmpty);
      async.elapse(const Duration(minutes: 28));
      expect(r.due, hasLength(1));
      async.elapse(const Duration(minutes: 1, seconds: 1));
      expect(started, ['Film']);
      r.dispose();
    });
  });

  test('saved to file and read back; old ones are removed', () async {
    final dir = Directory.systemTemp.createTempSync('reminders');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/reminders.json');
    final r = Reminders(file: file);
    final start = DateTime.now().toUtc().add(const Duration(days: 1));
    r.add(at(start, 'Domani'));
    await r.flush();
    expect(file.readAsStringSync(), isNot(contains('http')));
    final again = await Reminders.load(file);
    expect(again.upcoming.single.title, 'Domani');
    expect(again.upcoming.single.start, start);
    r.dispose();
    again.dispose();

    file.writeAsStringSync(
      '[{"channelKey":"k","start":"2020-01-01T00:00:00Z"}, 5, {"x":1}]',
    );
    final old = await Reminders.load(file);
    expect(old.upcoming, isEmpty);
    old.dispose();
  });

  /// The app with the channels "Uno" and "Due", and a reminder that is due.
  Future<(FakeEngine, Reminders)> open(
    WidgetTester tester, {
    String channel = 'id:due.it',
    AppSettings? settings,
  }) async {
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
    final reminders = Reminders();
    addTearDown(reminders.dispose);
    final engine = FakeEngine();
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: PlaybackController(engine),
        video: (_) => const SizedBox(),
        reminders: reminders,
        settings: settings,
      ),
    );
    expect(find.byKey(const Key('reminder-banner')), findsNothing);
    await tester.pump();
    reminders.add(
      Reminder(
        channelKey: channel,
        channelName: channel == 'id:due.it' ? 'Due' : 'Sparito',
        title: 'Notiziario',
        start: DateTime.now().toUtc().add(const Duration(minutes: 1)),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Notiziario'), findsOneWidget);
    return (engine, reminders);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  final watch = find.byKey(const Key('reminder-watch'));

  testWidgets('notice on screen: Watch leads to the channel', (tester) async {
    final (engine, reminders) = await open(tester);
    await tester.tap(watch);
    await tester.pump();
    expect(engine.opened.last, 'http://flussi.example/due');
    expect(find.byKey(const Key('reminder-banner')), findsNothing);
    expect(reminders.upcoming, isEmpty);
  });

  testWidgets('Watch on a channel that is not there now: said, and kept', (
    tester,
  ) async {
    final (engine, reminders) = await open(tester, channel: 'id:sparito.it');
    await tester.tap(watch);
    await settle(tester);
    expect(engine.opened, isEmpty);
    expect(find.textContaining('adesso non è nelle tue'), findsOneWidget);
    expect(reminders.upcoming, hasLength(1));
    expect(find.byKey(const Key('reminder-banner')), findsOneWidget);
  });

  testWidgets('with the guide open the notice is above it, and Watch returns '
      'to the main page', (tester) async {
    final (engine, _) = await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await settle(tester);
    expect(find.byType(GuidePage), findsOneWidget);
    expect(find.textContaining('Notiziario'), findsOneWidget);
    // And above a window opened later too.
    await tester.tap(find.byKey(const Key('open-guide-search')));
    await settle(tester);
    await tester.tap(watch);
    await settle(tester);
    expect(find.byType(GuidePage), findsNothing);
    expect(engine.opened, ['http://flussi.example/due']);
    expect(find.byKey(const Key('reminder-banner')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a page that asks before closing is not closed by Watch', (
    tester,
  ) async {
    final (engine, reminders) = await open(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (context) => PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) => showDialog<void>(
              context: context,
              builder: (_) => const AlertDialog(title: Text('Save?')),
            ),
            child: const Scaffold(body: Text('Page with changes')),
          ),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(watch);
    await settle(tester);
    expect(find.text('Save?'), findsOneWidget);
    expect(find.text('Page with changes'), findsOneWidget);
    expect(engine.opened, isEmpty);
    expect(reminders.upcoming, hasLength(1));
  });

  testWidgets('remote control: the notice over the list and the guide takes '
      'the highlight when the keys are still', (tester) async {
    final (engine, reminders) = await open(
      tester,
      settings: AppSettings(tvUi: TvUi.always),
    );
    bool highlighted() =>
        Focus.of(tester.element(find.text('Guarda'))).hasFocus;
    Future<void> press(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await settle(tester);
    }

    // The list is open over the video. A key in the meantime: it waits.
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(highlighted(), isFalse);
    await settle(tester);
    expect(highlighted(), isTrue);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(highlighted(), isFalse, reason: 'on Ignore');
    await press(LogicalKeyboardKey.arrowRight);
    expect(highlighted(), isTrue);

    // Up: set aside, and the list answers again.
    await press(LogicalKeyboardKey.arrowUp);
    expect(watch, findsNothing);
    expect(reminders.upcoming, hasLength(1));
    await press(LogicalKeyboardKey.select);
    expect(engine.opened, ['http://flussi.example/due']);
    // On the video it is there again.
    expect(watch, findsOneWidget);

    // Another one, with the guide open.
    await press(LogicalKeyboardKey.keyG);
    expect(find.byType(GuidePage), findsOneWidget);
    reminders.add(
      Reminder(
        channelKey: 'id:uno.it',
        channelName: 'Uno',
        title: 'Film',
        start: DateTime.now().toUtc().add(const Duration(minutes: 1)),
      ),
    );
    await settle(tester);
    await settle(tester);
    expect(highlighted(), isTrue);
    await press(LogicalKeyboardKey.select);
    expect(find.byType(GuidePage), findsNothing);
    expect(engine.opened.last, 'http://flussi.example/uno-hd');
    engine.ready();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
