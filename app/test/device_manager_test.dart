// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/device_manager.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/remote_lists.dart';
import 'package:palinsestra/src/ui/devices_page.dart';

import 'helpers.dart';

void main() {
  setUp(() => HttpOverrides.global = null);

  test('collega un dispositivo e lo ritrova da solo', () async {
    final t = await testBackend();
    final lib = LibraryController(t.backend);
    final tv = RemoteLists(library: lib, port: 0);
    final file = File('${t.dir.path}/devices.json');
    final vault = MemoryCredentialVault();
    var manager = DeviceManager(vault: vault, file: file);
    addTearDown(() async {
      manager.dispose();
      tv.dispose();
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    await tv.startPairing();
    final address = manager.parse(
      '127.0.0.1:${Uri.parse(tv.urls.first).port}',
    )!;
    final code = tv.code!;
    await expectLater(
      manager.pair(address, code == '000000' ? '111111' : '000000'),
      throwsA(
        isA<DeviceException>().having(
          (e) => e.message,
          'testo',
          contains('Codice'),
        ),
      ),
    );
    final device = await manager.pair(address, code);
    expect(device.name, RemoteLists.deviceName);
    expect(tv.devices.single.name, startsWith('Palinsestra ('));
    // La chiave sta nel portachiavi, non nel file.
    final token = (await vault.read('device:${device.id}'))!.token!;
    expect(file.readAsStringSync(), isNot(contains(token)));

    manager.dispose();
    manager = await DeviceManager.load(file, vault: vault);
    final again = manager.devices.single;
    expect((await manager.call(again, 'api/state'))['lists'], isEmpty);
    await expectLater(
      manager.call(again, 'api/add', {'type': 'm3u', 'url': 'boh'}),
      throwsA(isA<DeviceException>()),
    );
    await manager.forget(again);
    expect(manager.devices, isEmpty);
    expect(vault.read('device:${again.id}'), completion(isNull));
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(tv.devices, isEmpty);
    // Senza nessuno collegato la porta si chiude.
    await expectLater(
      manager.pair(address, '123456'),
      throwsA(
        isA<DeviceException>().having((e) => e.unreachable, 'muto', isTrue),
      ),
    );
  });

  test('indirizzi scritti a mano', () {
    final manager = DeviceManager(vault: MemoryCredentialVault());
    addTearDown(manager.dispose);
    expect('${manager.parse(' 192.168.1.50 ')}', 'http://192.168.1.50:8755/');
    expect('${manager.parse('192.168.1.50:99')}', 'http://192.168.1.50:99/');
    expect('${manager.parse('http://tv.lan:8755/x')}', 'http://tv.lan:8755/');
    expect(manager.parse(''), isNull);
    expect(manager.parse('ftp://x'), isNull);
  });

  testWidgets('dall\'app si gestiscono le playlist della TV', (tester) async {
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final tv = RemoteLists(library: lib, port: 0);
    final manager = DeviceManager(vault: MemoryCredentialVault());
    addTearDown(
      () => tester.runAsync(() async {
        manager.dispose();
        tv.dispose();
        lib.dispose();
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );

    /// Lascia lavorare la rete finché compare [finder].
    Future<void> until(Finder finder) async {
      for (var i = 0; i < 60 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(finder, findsWidgets);
    }

    Future<void> calm() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// Attende [work], che passa da rete e processi, lasciando correre l'app.
    Future<void> settled(Future<void> work) async {
      var done = false;
      unawaited(work.whenComplete(() => done = true));
      for (var i = 0; i < 100 && !done; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(done, isTrue);
    }

    final list = File('${t.dir.path}/lista.m3u')
      ..writeAsStringSync(
        '#EXTM3U\n'
        '#EXTINF:-1 group-title="Film",Zeta\nhttp://s/z\n'
        '#EXTINF:-1 group-title="Italia",La7\nhttp://s/7\n'
        '#EXTINF:-1 group-title="Italia",Rai 1\nhttp://s/1\n',
      );
    await settled(lib.addSource(name: 'Mia', location: list.path));
    await settled(tv.startPairing());
    await tester.pumpWidget(MaterialApp(home: DevicesPage(manager: manager)));
    await tester.enterText(
      find.byKey(const Key('device-address')),
      '127.0.0.1:${Uri.parse(tv.urls.first).port}',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await until(find.byKey(const Key('device-code')));
    await tester.enterText(find.byKey(const Key('device-code')), tv.code!);
    await tester.tap(find.widgetWithText(FilledButton, 'Collega').last);
    await until(find.text('Mia'));
    await calm();
    await tester.tap(find.text('Mia'));
    await until(find.text('Italia'));
    await calm();
    await tester.tap(find.byType(Switch).first);
    await until(find.byType(LinearProgressIndicator));
    for (var i = 0; i < 60 && lib.topGroups.length != 1; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect([for (final g in lib.topGroups) g.name], ['Italia']);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await calm();
    // Un paese senza numerazione dice solo perché.
    await tester.scrollUntilVisible(
      find.text('Svizzera (senza numerazione)'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await calm();
    await tester.tap(find.text('Svizzera (senza numerazione)').last);
    await calm();
    expect(find.textContaining('spento nel 2019'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await calm();
    // Il menù si apre sulla voce scelta: l'Italia è più su.
    await tester.scrollUntilVisible(
      find.text('Numeri LCN: Italia'),
      -200,
      scrollable: find.byType(Scrollable).last,
    );
    await calm();
    // Prima il paese, poi «Nazionale» o una regione.
    await tester.tap(find.text('Numeri LCN: Italia').last);
    await until(find.text('Ordine cambiato'));
    await until(find.text('Nazionale'));
    await tester.tap(find.text('Italia'));
    await until(find.text('1  Rai 1'));
    expect(find.text('7  La7'), findsOneWidget);
    await calm();

    // Dalla cronologia si torna a com'era, con chi aveva cambiato che cosa.
    await tester.pageBack();
    await calm();
    await tester.tap(find.byKey(const ValueKey('device-history')));
    await until(find.text('Attuale'));
    expect(find.textContaining('Palinsestra ('), findsWidgets);
    await tester.tap(find.byIcon(Icons.history).last);
    await until(find.byKey(const ValueKey('version-diff')));
    await calm();
    await tester.tap(find.byKey(const ValueKey('version-diff')));
    await until(find.text('gruppo nascosto'));
    await calm();
    await tester.tap(find.text('Ripristina…'));
    await calm();
    await tester.tap(find.widgetWithText(FilledButton, 'Ripristina'));
    await until(find.textContaining('Ripristinata la versione'));
    for (var i = 0; i < 60 && lib.topGroups.length != 2; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(lib.topGroups, hasLength(2));
    await calm();

    // Dove la rete non risponde la ricerca dura di più della prova.
    manager.close();
    for (var i = 0; i < 100 && manager.searching; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  });
}
