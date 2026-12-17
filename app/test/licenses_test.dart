// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/licenses.dart';
import 'package:palinsestra/src/ui/about.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ogni testo citato esiste e ogni file in assets/licenses è usato', () {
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
    expect(present.difference(used), isEmpty, reason: 'testi non usati');
  });

  test('la versione mostrata è quella di pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version: ([^+\s]+)',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1);
    expect(appVersion, version);
  });

  test('i componenti nativi finiscono nel registro delle licenze', () async {
    registerNativeLicenses();
    registerNativeLicenses(); // la seconda chiamata non duplica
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

  testWidgets('Informazioni mostra licenza e sorgenti', (tester) async {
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
