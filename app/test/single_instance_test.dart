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

  test('addresses that cannot be a path are skipped', () {
    final dir = Directory.systemTemp.createTempSync('istanza');
    addTearDown(() => dir.deleteSync(recursive: true));
    final list = File('${dir.path}/a.m3u')..writeAsStringSync('#EXTM3U');
    // A name in an old encoding: file managers give the raw bytes.
    for (final odd in [
      'file:///tmp/perch%E9.m3u',
      'file:///tmp/%ZZ.m3u',
      'file://altro-computer/a.m3u',
    ]) {
      expect(SingleInstance.playlistIn([odd]), isNull);
      expect(SingleInstance.playlistIn([odd, list.path]), list.path);
    }
    expect(
      SingleInstance.playlistIn(['file://localhost${list.uri.path}']),
      list.path,
    );
  }, skip: Platform.isWindows);

  test('a copy still starting or closing is waited for', () async {
    final dir = Directory.systemTemp.createTempSync('istanza');
    addTearDown(() => dir.deleteSync(recursive: true));
    const brief = Duration(milliseconds: 600);
    // Locks belong to the process: another one is needed.
    final script = File('${dir.path}/other.dart')
      ..writeAsStringSync('''
import 'dart:io';
void main(List<String> args) {
  final f = File(args[0]).openSync(mode: FileMode.append)..lockSync();
  print('locked');
  stdin.readByteSync();
  f.closeSync();
}
''');
    final dart = [
      Platform.environment['FLUTTER_ROOT'],
      'bin',
      'cache',
      'dart-sdk',
      'bin',
      Platform.isWindows ? 'dart.exe' : 'dart',
    ].join(Platform.pathSeparator);
    final stuck = await Process.start(dart, [
      script.path,
      '${dir.path}${Platform.pathSeparator}${SingleInstance.lockName}',
    ]);
    addTearDown(stuck.kill);
    await stuck.stdout.first;
    // It never answers: better to say so than to open the data twice.
    await expectLater(
      SingleInstance.claim(dir.path, patience: brief),
      throwsStateError,
    );
    // It ends, even badly: its place is free.
    final waiting = SingleInstance.claim(dir.path);
    await Future<void>.delayed(brief);
    stuck.kill(ProcessSignal.sigkill);
    final first = (await waiting)!;

    // Another copy has written its address meanwhile: it stays.
    final file = File('${dir.path}/${SingleInstance.fileName}')
      ..writeAsStringSync('{"port": 1, "key": "altra"}');
    await first.close();
    expect(file.readAsStringSync(), contains('altra'));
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
