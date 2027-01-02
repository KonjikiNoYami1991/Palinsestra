// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/licenses.dart';
import 'package:palinsestra/src/ui/about.dart';
import 'package:storage_core/language.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every text cited exists and every file in assets/licenses is used', () {
    final used = {for (final c in nativeComponents) ...c.files};
    for (final f in used) {
      expect(File(licenseAsset(f)).existsSync(), isTrue, reason: f);
    }
    final present = Directory('assets/licenses')
        .listSync()
        .map((e) => e.uri.pathSegments.last)
        .where((n) => n.endsWith('.txt'))
        .map((n) => n.substring(0, n.length - 4))
        .toSet();
    expect(present.difference(used), isEmpty, reason: 'unused texts');
  });

  test('notice files: each system has its own components', () {
    String notices(String platform, {String? dart}) => buildNotices(
      platform: platform,
      readText: (f) => File(licenseAsset(f)).readAsStringSync(),
      dartNotices: dart,
    );
    final linux = notices('Linux', dart: 'pacchetto_dart\n\nMIT');
    expect(linux, contains('GNU GENERAL PUBLIC LICENSE'));
    expect(linux, contains(sourceCodeUrl));
    expect(linux, contains('mimalloc (MIT)'));
    expect(linux, isNot(contains('FFmpeg (')));
    expect(linux, contains('pacchetto_dart'));
    final windows = notices('Windows');
    expect(windows, contains('FFmpeg (GPL-3.0-or-later (Windows, macOS)'));
    expect(windows, contains('ANGLE (BSD-3-Clause)'));
    expect(windows, isNot(contains('mimalloc')));
    expect(windows, isNot(contains('Librerie Dart e Flutter')));
    for (final p in ['Windows', 'macOS', 'iOS', 'Android', 'Linux']) {
      final n = notices(p);
      for (final c in nativeComponents) {
        expect(
          n.contains('\n${c.name}\nLicenza:'),
          includedIn(c, p),
          reason: '${c.name} su $p',
        );
      }
    }
  });

  test('in English no word of the notices is left in Italian', () {
    String notices() => buildNotices(platform: 'Windows', readText: (_) => '');
    final italian = RegExp(r'\b(e|su|per|altre|altrove|tutti)\b');
    expect(notices(), contains('Incluso in: tutti i sistemi.'));
    systemLanguage = 'en';
    addTearDown(() => systemLanguage = 'it');
    expect(notices(), contains('Included in: all systems.'));
    expect(notices(), isNot(matches(italian)));
  });

  test('the version shown is the one in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version: ([^+\s]+)',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1);
    expect(appVersion, version);
  });

  test('native components end up in the licence registry', () async {
    registerNativeLicenses();
    registerNativeLicenses(); // the second call does not duplicate
    final entries = await LicenseRegistry.licenses.toList();
    List<String> textOf(String name) => [
      for (final e in entries)
        if (e.packages.contains(name))
          e.paragraphs.map((p) => p.text).join('\n'),
    ];
    expect(textOf('FFmpeg'), hasLength(1));
    expect(textOf('FFmpeg').single, contains('LGPL-3.0-or-later'));
    expect(textOf('FFmpeg').single, contains('GNU LESSER GENERAL PUBLIC'));
    expect(textOf('FreeType').single, contains('The FreeType Project'));
    expect(textOf('Palinsestra').single, contains('GNU GENERAL PUBLIC'));
  });

  testWidgets('About shows licence and sources', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPalinsestraAbout(context),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    expect(find.textContaining('GNU General Public License'), findsOneWidget);
    expect(find.textContaining(sourceCodeUrl), findsOneWidget);
    expect(find.textContaining('libmpv-android-video-build'), findsOneWidget);
  });
}
