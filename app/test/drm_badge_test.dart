// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/drm_badge.dart';

import 'helpers.dart';

void main() {
  testWidgets('il segno DRM segue ciò che si scopre aprendo il canale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const la7 = 'plugin://plugin.video.wltvhelper/play/la7/La7';
    ProtectionMemory.current = ProtectionMemory();
    final t = (await tester.runAsync(testBackend))!;
    t.playlistFile.writeAsStringSync(
      '#EXTM3U\n#EXTINF:-1 group-title="G",La7\n$la7\n'
      '#EXTINF:-1 group-title="G",Libero\nhttp://a/1.m3u8\n',
    );
    final lib = LibraryController(t.backend);
    addTearDown(
      () => tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: PlaybackController(FakeEngine()),
        video: (_) => const ColoredBox(color: Color(0xFF000000)),
        window: FakeWindow(),
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
    Finder mark(String channel, String text) => find.descendant(
      of: find.widgetWithText(ListTile, channel),
      matching: find.text(text),
    );
    expect(mark('La7', 'DRM?'), findsOneWidget);
    expect(find.byIcon(Icons.lock), findsNothing);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Libero'),
        matching: find.textContaining('DRM'),
      ),
      findsNothing,
    );

    ProtectionMemory.current.learn(la7, protected: true);
    await tester.pump();
    expect(mark('La7', 'DRM'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('non si registra')), findsWidgets);

    ProtectionMemory.current.learn(la7, protected: false);
    await tester.pump();
    expect(find.textContaining('DRM'), findsNothing);
    expect(find.byType(DrmBadge), findsWidgets);
  });
}
