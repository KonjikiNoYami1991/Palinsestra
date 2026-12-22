// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/parental.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

String _hex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

ChannelLibrary _library() => LibraryBuilder().build([
  LoadedPlaylist(
    const PlaylistSource(
      id: 'a',
      name: 'A',
      kind: SourceKind.url,
      location: 'http://a',
    ),
    M3uDocument.parseString(
      '#EXTINF:-1 group-title="Notizie",TG\nhttp://s/1\n'
      '#EXTINF:-1 group-title="Film | Adulti",Notte\nhttp://s/2\n'
      '#EXTINF:-1 group-title="Hotel Sussex",Viaggi\nhttp://s/3\n'
      '#EXTINF:-1 group-title="Cartoni",Bimbi\nhttp://s/4\n',
    ),
  ),
]);

ChannelNode _named(ChannelLibrary lib, String name) =>
    lib.root.allChannels.firstWhere((c) => c.name == name);

void main() {
  test('PBKDF2-HMAC-SHA256: vettori noti', () {
    final p = utf8.encode('password'), s = utf8.encode('salt');
    expect(
      _hex(pbkdf2(p, s, 1, 32)),
      '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
    );
    expect(
      _hex(pbkdf2(p, s, 2, 32)),
      'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
    );
  });

  test('PIN, blocchi, gruppi per adulti, sblocco a tempo e file', () async {
    final dir = Directory.systemTemp.createTempSync('parental');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/parental.json');
    var now = DateTime(2026, 12, 19, 20);
    final p = ParentalControl(file: file, now: () => now);
    final lib = _library();

    // Senza PIN non blocca nulla.
    expect(p.enabled, isFalse);
    expect(p.requiresPin(_named(lib, 'Notte'), lib), isFalse);

    expect(await p.setPin('12'), isFalse, reason: 'troppo corto');
    expect(await p.setPin('1234'), isTrue);
    expect(await p.checkPin('1234'), isTrue);
    expect(await p.checkPin('0000'), isFalse);
    expect(await p.setPin('5678', current: '0000'), isFalse);

    // Gruppi per adulti riconosciuti a parola intera, nascosti di base.
    expect(p.requiresPin(_named(lib, 'Notte'), lib), isTrue);
    expect(p.hides(_named(lib, 'Notte'), lib), isTrue);
    expect(p.requiresPin(_named(lib, 'Viaggi'), lib), isFalse);
    p.hideAdult = false;
    expect(p.hides(_named(lib, 'Notte'), lib), isFalse);
    expect(p.requiresPin(_named(lib, 'Notte'), lib), isTrue);

    // Blocco per gruppo e per canale.
    final cartoni = lib.root.groups.firstWhere((g) => g.name == 'Cartoni');
    p.setGroupLocked(cartoni, true);
    p.setChannelLocked(_named(lib, 'TG'), true);
    expect(p.requiresPin(_named(lib, 'Bimbi'), lib), isTrue);
    expect(p.requiresPin(_named(lib, 'TG'), lib), isTrue);

    // Parole aggiunte e playlist intera.
    expect(p.requiresPin(_named(lib, 'Viaggi'), lib), isFalse);
    p.extraKeywords = [' Hotel ', '', 'xxx'];
    expect(p.extraKeywords, ['hotel'], reason: 'pulite, senza doppioni');
    expect(p.requiresPin(_named(lib, 'Viaggi'), lib), isTrue);
    p.extraKeywords = const [];
    expect(p.requiresPin(_named(lib, 'Viaggi'), lib), isFalse);
    p.setSourceLocked('a', true);
    expect(p.requiresPin(_named(lib, 'Viaggi'), lib), isTrue);

    // Sblocco per un'ora, poi di nuovo bloccato.
    expect(await p.unlock('0000'), isFalse);
    expect(await p.unlock('1234', duration: const Duration(hours: 1)), isTrue);
    expect(p.requiresPin(_named(lib, 'TG'), lib), isFalse);
    now = now.add(const Duration(hours: 1, seconds: 1));
    expect(p.requiresPin(_named(lib, 'TG'), lib), isTrue);

    // Su file: impronta e sale, mai il PIN in chiaro.
    await p.flush();
    final saved = file.readAsStringSync();
    expect(saved, isNot(contains('1234')));
    final again = await ParentalControl.load(file);
    expect(again.enabled, isTrue);
    expect(await again.checkPin('1234'), isTrue);
    expect(again.hideAdult, isFalse);
    expect(again.lockedGroups, {cartoni.pathKey});
    expect(again.lockedSources, {'a'});

    // Togliere il PIN spegne tutto.
    expect(await again.removePin('1234'), isTrue);
    expect(again.enabled, isFalse);
    expect(again.lockedChannels, isEmpty);
    p.dispose();
    again.dispose();
  });

  testWidgets('canale bloccato: niente video senza PIN', (tester) async {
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
    final parental = ParentalControl();
    await tester.runAsync(() => parental.setPin('2468'));
    parental.setChannelLocked(
      lib.visibleChannels.firstWhere((c) => c.name == 'Due'),
      true,
    );
    final engine = FakeEngine();
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: PlaybackController(engine),
        video: (_) => const SizedBox(),
        parental: parental,
      ),
    );
    await tester.pump();
    expect(find.byIcon(Icons.lock), findsOneWidget);

    // Impostazioni e playlist chiedono il PIN.
    for (final tip in ['Impostazioni', 'Playlist']) {
      await tester.tap(find.byTooltip(tip));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Controllo parentale'), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Controllo parentale'), findsNothing);
    }

    await tester.tap(find.text('Due'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Controllo parentale'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.opened, isEmpty);

    await tester.tap(find.text('Due'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(const Key('parental-pin')), '2468');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('parental-unlock')));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.opened.last, 'http://flussi.example/due');
    expect(parental.unlocked, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(tester.takeException(), isNull);
  });
}
