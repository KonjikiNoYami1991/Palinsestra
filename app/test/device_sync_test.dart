// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:palinsestra/src/device_sync.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/reminders.dart';

import 'helpers.dart';

String _id(int n) => '$n'.padLeft(20, '0');

/// Fake server with only the shared state.
class _Server {
  late final HttpServer http;
  int rev = 0;
  Object? state;

  Future<void> start() async {
    http = await HttpServer.bind('127.0.0.1', 0);
    http.listen((r) async {
      Object? out = {'status': 'ok', 'ready': true};
      if (r.uri.path == '/sync') {
        if (r.method == 'PUT') {
          final body = jsonDecode(await utf8.decodeStream(r)) as Map;
          if (body['rev'] == rev) {
            rev++;
            state = body['state'];
          } else {
            r.response.statusCode = 409;
          }
        }
        out = {'rev': rev, 'state': state};
      }
      r.response.write(jsonEncode(out));
      await r.response.close();
    });
  }
}

void main() {
  test('favourites and reminders go from one device to the other', () async {
    HttpOverrides.global = null;
    final server = _Server();
    await server.start();
    addTearDown(() => server.http.close(force: true));

    // Two devices with the same server channels, plus one of their own.
    Future<(LibraryController, Reminders, DeviceSync)> device(
      String own,
    ) async {
      final t = await testBackend();
      t.playlistFile.writeAsStringSync(
        '#EXTM3U\n'
        '${[
          for (final n in [1, 2, 3]) '#EXTINF:-1 tvg-id="c$n",Canale $n\n'
                'http://127.0.0.1:${server.http.port}/stream/${_id(n)}?token=t\n',
        ].join()}'
        '#EXTINF:-1 tvg-id="$own",$own\nhttp://altrove.example/$own\n',
      );
      final lib = LibraryController(t.backend);
      await lib.addSource(name: 'Casa', location: t.playlistFile.path);
      final reminders = Reminders();
      final sync = DeviceSync(library: lib, reminders: reminders);
      addTearDown(() {
        sync.dispose();
        reminders.dispose();
        lib.dispose();
      });
      return (lib, reminders, sync);
    }

    final (libA, remA, syncA) = await device('soloa');
    final (libB, remB, syncB) = await device('solob');
    Future<void> both() async {
      for (final s in [syncA, syncB, syncA]) {
        await s.syncNow();
        expect(s.status, startsWith('Ultimo allineamento'));
      }
    }

    List<String> names(LibraryController l) => [
      for (final list in l.favoriteLists)
        '${list.name}: ${l.favoritesOf(list.id).map((c) => c.name).join(', ')}',
    ];
    Future<void> toggle(LibraryController l, String name) => l.toggleFavorite(
      l.library!.allChannels.firstWhere((c) => c.name == name),
    );

    expect(syncA.available, isTrue);
    // On by itself, until it is switched off.
    expect(syncA.enabled, isTrue);
    syncA.enabled = false;
    syncB.enabled = false;
    await toggle(libA, 'Canale 1');
    await toggle(libA, 'soloa');
    await toggle(libA, 'Canale 2');
    await toggle(libB, 'Canale 3');
    // When off, it sends nothing.
    await syncA.syncNow();
    expect(server.rev, 0);
    syncA.enabled = true;
    syncB.enabled = true;
    await syncA.syncNow();
    await syncB.syncNow();
    await both();
    expect(names(libA), ['Preferiti: Canale 1, soloa, Canale 2, Canale 3']);
    expect(names(libB), ['Preferiti: Canale 1, Canale 2, Canale 3']);
    expect(jsonEncode(server.state), isNot(contains('altrove')));
    expect(jsonEncode(server.state), isNot(contains('soloa')));

    // Removed on one side, reminder set on the other.
    await toggle(libB, 'Canale 1');
    final start = DateTime.now().toUtc().add(const Duration(hours: 3));
    remA.add(
      Reminder(
        channelKey: libA.library!.allChannels.first.key.value,
        channelName: 'Canale 1',
        title: 'Film',
        start: start,
      ),
    );
    await both();
    expect(names(libA), ['Preferiti: soloa, Canale 2, Canale 3']);
    expect(remB.upcoming.single.title, 'Film');
    remB.remove(remB.upcoming.single);
    await syncB.syncNow();
    await both();
    expect(remA.upcoming, isEmpty);

    // List deleted: where there is a channel from another source, that one
    // stays.
    await libB.deleteFavoriteList(libB.favoriteLists.single.id);
    await syncB.syncNow();
    await both();
    expect(names(libA), ['Preferiti: soloa']);
    expect(names(libB), isEmpty);
  });

  /// An app with three channels of [server]: the first is a favourite and has a
  /// reminder, unless [empty].
  Future<(LibraryController, Reminders)> app(
    _Server server, {
    bool empty = false,
    Reminders? reminders,
  }) async {
    HttpOverrides.global = null;
    final t = await testBackend();
    t.playlistFile.writeAsStringSync(
      '#EXTM3U\n${[
        for (final n in [1, 2, 3]) '#EXTINF:-1 tvg-id="c$n",Canale $n\n'
              'http://127.0.0.1:${server.http.port}/stream/${_id(n)}?token=t\n',
      ].join()}',
    );
    final lib = LibraryController(t.backend);
    final own = reminders ?? Reminders();
    addTearDown(() async {
      own.dispose();
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    await lib.addSource(name: 'Casa', location: t.playlistFile.path);
    if (!empty) {
      final first = lib.library!.allChannels.first;
      await lib.toggleFavorite(first);
      own.add(
        Reminder(
          channelKey: first.key.value,
          channelName: 'Canale 1',
          title: 'Film',
          start: DateTime.now().toUtc().add(const Duration(hours: 3)),
        ),
      );
    }
    return (lib, own);
  }

  test('a server that lost its state does not empty the app', () async {
    final server = _Server();
    await server.start();
    addTearDown(() => server.http.close(force: true));
    final dir = Directory.systemTemp.createTempSync('sync');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/sync.json');
    final (lib, reminders) = await app(server);
    Future<void> sync() async {
      final s = DeviceSync(library: lib, reminders: reminders, file: file);
      await s.syncNow();
      s.dispose();
    }

    await sync();
    await lib.toggleFavorite(lib.library!.allChannels.elementAt(1));
    await sync();
    await sync();
    expect(server.rev, 2);

    // Same address and token, data folder made again; then the same with a file
    // from before the revision was kept.
    for (final old in [false, true]) {
      server
        ..rev = 0
        ..state = null;
      if (old) {
        final data = jsonDecode(file.readAsStringSync()) as Map;
        file.writeAsStringSync(jsonEncode(data..remove('rev')));
      }
      await sync();
      expect(lib.favoriteKeys(lib.favoriteLists.single.id), hasLength(2));
      expect(reminders.upcoming, hasLength(1));
      expect(jsonEncode(server.state), contains(_id(1)));
    }

    // With a server that is always the same, deleted elsewhere is deleted here.
    server
      ..rev += 1
      ..state = {'favorites': <String, Object?>{}};
    await sync();
    expect(lib.favoriteLists, isEmpty);
    expect(reminders.upcoming, isEmpty);
  });

  test('what was lost here stays on the other devices', () async {
    final server = _Server();
    await server.start();
    addTearDown(() => server.http.close(force: true));
    final dir = Directory.systemTemp.createTempSync('sync');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/sync.json');
    final (lib, reminders) = await app(server);
    final sync = DeviceSync(library: lib, reminders: reminders, file: file);
    await sync.syncNow();
    sync.dispose();
    final base = file.readAsStringSync();

    // The library repaired from a copy (or empty), then the reminders' file
    // damaged, then the same file held by another program.
    final gone = File('${dir.path}/reminders.json');
    for (final (repaired, lost, saved) in [
      (true, false, true),
      (false, true, true),
      (false, true, false),
    ]) {
      file.writeAsStringSync(base);
      final (again, own) = await app(
        server,
        empty: true,
        reminders: Reminders(lost: lost, file: saved ? gone : null),
      );
      final after = DeviceSync(
        library: again,
        reminders: own,
        file: file,
        repaired: repaired,
      );
      await after.syncNow();
      after.dispose();
      expect(jsonEncode(server.state), contains('"title":"Film"'));
      expect(again.favoriteLists, hasLength(1));
      expect(own.upcoming, hasLength(1));
      // Next time the old reminders are back, without those of this session.
      expect(
        (jsonDecode(file.readAsStringSync()) as Map).containsKey('base'),
        saved,
      );
    }
  });
}
