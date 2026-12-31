// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/single_instance.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

void main() {
  test('a single copy: the second hands the playlist to the first', () async {
    final dir = await Directory.systemTemp.createTemp('istanza');
    addTearDown(() => dir.delete(recursive: true));
    final list = File('${dir.path}/Casa mia.M3U')..writeAsStringSync('#EXTM3U');
    expect(SingleInstance.playlistIn(['--x', list.path]), list.path);
    expect(SingleInstance.playlistIn(['${list.uri}']), list.path);
    expect(SingleInstance.playlistIn(['/manca.m3u', 'foto.png']), isNull);
    final xspf = File(
      '${Directory.systemTemp.createTempSync('xspf').path}/a.XSPF',
    )..writeAsStringSync('');
    addTearDown(() => xspf.parent.deleteSync(recursive: true));
    expect(SingleInstance.playlistIn([xspf.path]), xspf.absolute.path);

    final first = (await SingleInstance.claim(dir.path))!;
    final opened = <String?>[];
    first.onOpen = opened.add;
    expect(await SingleInstance.claim(dir.path, playlist: list.path), isNull);
    expect(await SingleInstance.claim(dir.path), isNull);
    expect(opened, [list.path, null]);

    // Closed abruptly: the file stays, but does not block startup.
    final file = File('${dir.path}/${SingleInstance.fileName}');
    final left = file.readAsStringSync();
    await first.close();
    file.writeAsStringSync(left);
    final again = await SingleInstance.claim(dir.path);
    expect(again, isNotNull);
    await again!.close();
    expect(file.existsSync(), isFalse);
  });

  testWidgets('playlist opened from outside: window already filled in', (
    tester,
  ) async {
    final t = (await tester.runAsync(testBackend))!;
    final open = ValueNotifier<String?>(t.playlistFile.path);
    addTearDown(open.dispose);
    await tester.pumpWidget(
      PalinsestraApp(
        library: LibraryController(t.backend),
        playback: PlaybackController(FakeEngine()),
        video: (_) => const SizedBox(),
        toOpen: open,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('File sul dispositivo'), findsOneWidget);
    expect(find.text(t.playlistFile.path), findsOneWidget);
    expect(open.value, isNull, reason: 'only once');
  });
}
