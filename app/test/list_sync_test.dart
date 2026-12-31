// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:palinsestra/src/device_manager.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/list_sync.dart';
import 'package:palinsestra/src/remote_lists.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';

import 'helpers.dart';

typedef _App = ({
  LibraryController lib,
  RemoteLists remote,
  Directory dir,
  File list,
  Future<void> Function() close,
});

/// An app with its library, which also lets itself be managed.
Future<_App> _start() async {
  final t = await testBackend();
  final lib = LibraryController(t.backend);
  final remote = RemoteLists(library: lib, port: 0);
  await lib.start();
  return (
    lib: lib,
    remote: remote,
    dir: t.dir,
    list: t.playlistFile,
    close: () async {
      remote.dispose();
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    },
  );
}

void main() {
  setUp(() => HttpOverrides.global = null);

  test('le playlist restano uguali nei due sensi', () async {
    final web = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    web.listen((r) {
      r.response
        ..write(
          '#EXTM3U\n'
          '#EXTINF:-1 group-title="Film | Azione",Zeta\nhttp://s/z\n'
          '#EXTINF:-1 group-title="Italia",La7\nhttp://s/7\n'
          '#EXTINF:-1 group-title="Italia",La7 HD\nhttp://s/7h\n'
          '#EXTINF:-1 group-title="Italia",Rai 1\nhttp://s/1\n'
          '#EXTINF:-1 group-title="Italia",Rai 2\nhttp://s/2\n',
        )
        ..close();
    });
    String url(String name) =>
        'http://127.0.0.1:${web.port}/$name.m3u?password=segreta';
    final here = await _start(), tv = await _start();
    final manager = DeviceManager(vault: MemoryCredentialVault());
    final file = File('${here.dir.path}/sync.json');
    final sync = ListSync(
      manager: manager,
      records: here.remote.records,
      file: file,
      every: const Duration(hours: 1),
    );
    addTearDown(() async {
      sync.dispose();
      manager.dispose();
      await here.close();
      await tv.close();
      await web.close(force: true);
    });
    List<String> names(LibraryController lib) => [
      for (final s in lib.sources) s.name,
    ];
    List<String> channels(LibraryController lib, String list) => [
      for (final c in lib.library!.allChannels)
        if (c.variants.first case final v
            when v.source.name == list && v.entry.group == 'Italia')
          c.name,
    ];

    await here.lib.addSource(name: 'Comune', location: url('a'));
    await here.lib.addSource(name: 'Solo qui', location: url('b'));
    await tv.lib.addSource(name: 'Solo TV', location: url('c'));
    await tv.lib.addSource(name: 'Comune sulla TV', location: url('a'));
    // A file cannot reach the TV, and stays where it is.
    await here.lib.addSource(name: 'File', location: here.list.path);

    await tv.remote.startPairing();
    final device = await manager.pair(
      manager.parse('127.0.0.1:${Uri.parse(tv.remote.urls.first).port}')!,
      tv.remote.code!,
    );
    await sync.setOn(device, true);
    expect(sync.errorOf(device), isNull);
    expect(names(here.lib).toSet(), {'Comune', 'Solo qui', 'File', 'Solo TV'});
    expect(names(tv.lib).toSet(), {'Comune', 'Solo qui', 'Solo TV'});
    expect(file.readAsStringSync(), isNot(contains('segreta')));

    // At rest: another round changes nothing.
    final still = jsonEncode(await tv.remote.records.read());
    await sync.syncNow();
    expect(jsonEncode(await tv.remote.records.read()), still);

    // From here to the TV: hidden group and channel order.
    final comune = here.lib.sources.firstWhere((s) => s.name == 'Comune').id;
    await here.remote.records.patch(comune, {
      'hidden': ['Film | Azione'],
      'channels': {
        'Italia': ['Rai 2\n0'],
      },
    });
    expect(channels(here.lib, 'Comune'), ['Rai 2', 'La7', 'Rai 1']);
    await sync.syncNow();
    expect(sync.errorOf(device), isNull);
    expect(channels(tv.lib, 'Comune'), ['Rai 2', 'La7', 'Rai 1']);
    final there = (await tv.remote.records.read()).firstWhere(
      (r) => r['name'] == 'Comune',
    );
    expect(there['hidden'], ['Film | Azione']);

    // From the TV to here: name, LCN order and playlist order.
    await tv.remote.records.patch('${there['id']}', {
      'name': 'Nuovo nome',
      'sort': 'lcn:it',
      'channels': <String, Object?>{},
    });
    await tv.remote.records.order([
      for (final s in tv.lib.sources.reversed) s.id,
    ]);
    await sync.syncNow();
    expect(sync.errorOf(device), isNull);
    expect(channels(here.lib, 'Nuovo nome'), ['Rai 1', 'Rai 2', 'La7']);
    expect(names(here.lib).where((n) => n != 'File'), names(tv.lib));

    // A removed playlist is asked about.
    final gone = tv.lib.sources.firstWhere((s) => s.name == 'Solo qui');
    await tv.lib.removeSource(gone.id);
    await sync.syncNow();
    expect(names(here.lib), contains('Solo qui'));
    final ask = sync.missingOf(device).single;
    expect((ask.name, ask.goneHere), ('Solo qui', false));
    await sync.answer(device, ask, MissingChoice.restore);
    expect(names(tv.lib), contains('Solo qui'));
    expect(sync.missingOf(device), isEmpty);
    await here.lib.removeSource(
      here.lib.sources.firstWhere((s) => s.name == 'Solo TV').id,
    );
    await sync.syncNow();
    await sync.answer(
      device,
      sync.missingOf(device).single,
      MissingChoice.removeToo,
    );
    expect(names(tv.lib), isNot(contains('Solo TV')));
    expect(sync.missingOf(device), isEmpty);
  });
}
