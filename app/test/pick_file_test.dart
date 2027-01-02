// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

// ignore: depend_on_referenced_packages
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/tv_install.dart';
import 'package:palinsestra/src/ui/install_page.dart';
import 'package:palinsestra/src/ui/pick_file.dart';
import 'package:storage_core/storage_core.dart';

/// As on many TVs: the system has nothing to choose a file with.
class _NoApp extends FileSelectorPlatform {
  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => throw PlatformException(
    code: 'ActivityNotFoundException',
    message: 'android.content.ActivityNotFoundException: No Activity found',
  );
}

void main() {
  late Directory dir;
  late DataDir data;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('palinsestra_pick');
    data = DataDir(
      root: '${dir.path}/data',
      databases: '${dir.path}/data',
      cache: '${dir.path}/cache',
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('Android: the copy made by the system does not stay', () async {
    final picked = File('${data.cache}/1f2e/casa.conf')
      ..createSync(recursive: true)
      ..writeAsStringSync('PrivateKey = x');
    final other = File('${data.cache}/logos/a.png')
      ..createSync(recursive: true);
    final kept = File(await keepPicked(picked, 'casa.conf', data));
    expect(kept.path, startsWith(data.root));
    expect(kept.readAsStringSync(), 'PrivateKey = x');
    expect(picked.parent.existsSync(), isFalse);
    expect(other.existsSync(), isTrue);
  });

  test('iOS: only the copy goes away, not its folder', () async {
    final picked = File('${dir.path}/tmp/Inbox/lista.m3u')
      ..createSync(recursive: true);
    final next = File('${dir.path}/tmp/Inbox/altra.m3u')..createSync();
    await keepPicked(picked, 'lista.m3u', data);
    expect((picked.existsSync(), next.existsSync()), (false, true));
  });

  group('without an app to choose files', () {
    setUp(() {
      final was = FileSelectorPlatform.instance;
      addTearDown(() => FileSelectorPlatform.instance = was);
      FileSelectorPlatform.instance = _NoApp();
    });
    final said = find.textContaining('un\'app per scegliere i file');

    testWidgets('the button next to a field says so', (tester) async {
      final picked = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrowseButton(
              label: 'Playlist',
              extensions: const ['m3u'],
              onPicked: picked.add,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(BrowseButton));
      await tester.pumpAndSettle();
      expect(said, findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(said, findsNothing);
      expect(picked, isEmpty);
    });

    testWidgets('the page that installs on a TV too', (tester) async {
      final installer = InstallController(folder: dir, helper: '/bin/cat');
      await tester.runAsync(installer.open);
      await tester.pumpWidget(
        MaterialApp(home: InstallPage(installer: installer)),
      );
      await tester.tap(find.byKey(const Key('install-lg')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('install-file')));
      await tester.pump();
      expect(said, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(installer.close);
    });
  });
}
