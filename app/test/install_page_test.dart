// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/tv_install.dart';
import 'package:palinsestra/src/ui/install_page.dart';

/// The fake component: a TV with wireless debugging and an LG one.
const _helper = r'''#!/bin/sh
read first
while read line; do
  case "$line" in
    *'"do":"inspect"'*)
      for f in $(echo "$line" | grep -o '/[^"]*'); do
        case "$f" in
          *.ipk) echo '{"event":"package","file":"'$f'","kind":"lg","version":"0.8.2"}';;
          *) echo '{"event":"package","file":"'$f'","kind":"android","version":"0.1.0","code":4,"minSdk":29}';;
        esac
      done
      echo '{"event":"inspected"}';;
    *'"do":"scan"'*)
      echo '{"event":"found","kind":"android","address":"192.168.1.50","port":37001,"pair":37002,"wireless":true}'
      echo '{"event":"found","kind":"lg","address":"192.168.1.60","keys":true}'
      echo '{"event":"scanned"}';;
    *'"code":"000000"'*) echo '{"event":"error","code":"code","message":"Il codice non va"}';;
    *'"code":"999999"'*) ;;
    *'"do":"pair"'*) echo '{"event":"paired"}';;
    *'"off":false'*) echo '{"event":"done","name":"Finta","version":"0.1.0","opened":true}';;
    *'"do":"install"'*) echo '{"event":"done","name":"Finta","version":"0.1.0","opened":true,"off":true}';;
  esac
done
''';

void main() {
  late Directory tmp;
  late InstallController installer;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('palinsestra-inst');
    final helper = File('${tmp.path}/helper')..writeAsStringSync(_helper);
    Process.runSync('chmod', ['+x', helper.path]);
    installer = InstallController(
      folder: Directory('${tmp.path}/installers')..createSync(),
      helper: helper.path,
    );
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  void file(String name) =>
      File('${tmp.path}/installers/$name').writeAsStringSync('x');

  Future<void> until(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finder, findsWidgets);
  }

  Future<void> choose(WidgetTester tester, String where) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The component starts outside the tests' fake time.
    await tester.runAsync(installer.open);
    await tester.pumpWidget(
      MaterialApp(home: InstallPage(installer: installer)),
    );
    await tester.tap(find.byKey(Key('install-$where')));
    await tester.pump();
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(installer.close);
  }

  testWidgets('pairs an Android TV, installs and turns debugging off', (
    tester,
  ) async {
    file('a.apk');
    await choose(tester, 'androidTv');
    await until(tester, find.byKey(const Key('install-code')));
    await tester.enterText(find.byKey(const Key('install-code')), '000000');
    await tester.tap(find.byKey(const Key('install-go')));
    await until(tester, find.text('Il codice non va'));
    await tester.enterText(find.byKey(const Key('install-code')), '123456');
    await tester.tap(find.byKey(const Key('install-go')));
    await until(tester, find.byKey(const Key('install-done')));
    expect(find.textContaining('Il debug sulla TV è spento'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('if debugging stays on it says so', (tester) async {
    file('a.apk');
    await choose(tester, 'fireTv');
    await until(tester, find.byKey(const Key('install-off')));
    await tester.tap(find.byKey(const Key('install-off')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('install-code')), '123456');
    await tester.tap(find.byKey(const Key('install-go')));
    await until(tester, find.byKey(const Key('install-turn-off')));
    await leave(tester);
  });

  testWidgets('on LG it reminds you to leave developer mode on', (
    tester,
  ) async {
    file('a.ipk');
    await choose(tester, 'lg');
    await until(tester, find.byKey(const Key('install-code')));
    await tester.enterText(find.byKey(const Key('install-code')), 'A1b2C3');
    await tester.tap(find.byKey(const Key('install-go')));
    await until(tester, find.byKey(const Key('install-done')));
    expect(find.textContaining('1000 ore'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a TV that does not answer: Cancel, or Back, which asks', (
    tester,
  ) async {
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final busy = find.byKey(const Key('install-progress'));
    final question = find.text('Interrompere l\'installazione?');
    file('a.apk');
    await choose(tester, 'androidTv');
    await until(tester, find.byKey(const Key('install-code')));
    await tester.enterText(find.byKey(const Key('install-code')), '999999');
    await tester.tap(find.byKey(const Key('install-go')));
    await until(tester, busy);
    await tester.tap(find.byKey(const Key('install-cancel')));
    await settle();
    expect(busy, findsNothing);

    // It can be tried again straight away.
    await until(tester, find.byKey(const Key('install-go')));
    await tester.tap(find.byKey(const Key('install-go')));
    await until(tester, busy);
    await tester.binding.handlePopRoute();
    await settle();
    expect(question, findsOneWidget);
    await tester.tap(find.text('Continua'));
    await settle();
    expect(question, findsNothing);
    expect(busy, findsOneWidget);

    await tester.binding.handlePopRoute();
    await settle();
    await tester.tap(find.text('Interrompi'));
    await settle();
    expect(busy, findsNothing);
    expect(find.byKey(const Key('install-androidTv')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await leave(tester);
  });

  testWidgets('without the file it asks for it', (tester) async {
    await choose(tester, 'lg');
    await until(tester, find.byKey(const Key('install-file')));
    expect(find.textContaining('.ipk'), findsOneWidget);
    await leave(tester);
  });
}
