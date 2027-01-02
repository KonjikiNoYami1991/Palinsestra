// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/remote_lists.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/remote_section.dart';

import 'helpers.dart';

class _CountingLists extends RemoteLists {
  _CountingLists({required super.library, super.port});

  var refreshed = 0;

  @override
  Future<void> refresh() {
    refreshed++;
    return super.refresh();
  }
}

void main() {
  test('management from the browser of another device', () async {
    final t = await testBackend();
    final lib = LibraryController(t.backend);
    // The test window would block every real connection.
    HttpOverrides.global = null;
    var refuse = false;
    final asked = <String, String?>{};
    final up = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    up.listen((req) {
      asked[req.uri.path] = req.headers.value('authorization');
      final res = req.response;
      switch (req.uri.path) {
        case '/segreto/lista.m3u' || '/altra.m3u':
          res.write('#EXTM3U\n#EXTINF:-1,Uno\nhttp://s/1.ts\n');
        case '/player_api.php':
          res.write(switch (req.uri.queryParameters['action']) {
            _ when refuse => '{"user_info":{"auth":0}}',
            null => '{"user_info":{"auth":1,"status":"Active"}}',
            'get_live_streams' => '[{"name":"Xt","stream_id":1}]',
            _ => '[]',
          });
        default:
          res.statusCode = 404;
      }
      res.close();
    });
    final file = File('${t.dir.path}/remote.json');
    // Port 0: a free one, the tests can run together.
    final settings = AppSettings();
    var remote = RemoteLists(
      library: lib,
      file: file,
      port: 0,
      settings: settings,
    );
    final client = HttpClient();
    addTearDown(() async {
      client.close(force: true);
      remote.dispose();
      await up.close(force: true);
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });

    var token = '';
    var home = Uri();
    Future<(int, String)> ask(String path, [Object? data]) async {
      final req = await client.openUrl(
        data == null ? 'GET' : 'POST',
        home.resolve(path),
      );
      req.headers
        ..set('authorization', 'Bearer $token')
        ..set('user-agent', 'Mozilla (iPhone)');
      if (data != null) req.write(jsonEncode(data));
      final res = await req.close();
      return (res.statusCode, await utf8.decodeStream(res));
    }

    await remote.startPairing();
    if (remote.urls.isEmpty) return; // Machine without network.
    home = Uri.parse('${remote.urls.first}/');
    final code = remote.code!;
    expect(code, matches(r'^\d{6}$'));
    // Everything in a single answer.
    final page = await ask('');
    expect(page.$1, 200);
    expect(page.$2, isNot(contains('<script src')));
    expect(page.$2, isNot(contains('<link')));
    expect((await ask('api/state')).$1, 401);
    expect((await ask('api/remove', {'id': 'x'})).$1, 401);
    final wrong = code == '000000' ? '111111' : '000000';
    expect((await ask('login', {'code': wrong})).$1, 400);
    final login = await ask('login', {'code': code});
    token = (jsonDecode(login.$2) as Map)['token'] as String;
    expect(remote.devices.single.name, 'iPhone');
    expect(remote.code, isNull);
    expect((await ask('login', {'code': code})).$1, 400);
    expect(file.readAsStringSync(), isNot(contains(token)));
    expect((await ask('api/boh', {})).$1, 404);

    final site = 'http://127.0.0.1:${up.port}';
    var r = await ask('api/add', {
      'type': 'm3u',
      'name': 'Mia',
      'url': 'http://utente:parola@127.0.0.1:${up.port}/segreto/lista.m3u',
    });
    expect(r.$1, 200, reason: r.$2);
    r = await ask('api/add', {
      'type': 'xtream',
      'name': 'X',
      'server': site,
      'username': 'utente',
      'password': 'parola',
    });
    expect(r.$1, 200, reason: r.$2);
    expect(r.$2, isNot(matches('utente|parola|segreto')));
    final lists = (jsonDecode(r.$2) as Map)['lists'] as List;
    // A browser always receives the exported file without credentials; from
    // this device it can be complete too, if requested.
    final xtream = (lists.last as Map)['id'];
    final sent = await ask('api/export', {'id': xtream, 'credentials': true});
    expect(sent.$1, 200, reason: sent.$2);
    expect(sent.$2, isNot(matches('utente|parola')));
    final exported = jsonDecode(sent.$2) as Map;
    expect(exported['full'], isFalse);
    expect(exported['secrets'], 1);
    expect(exported['text'], contains('/live/xxx/xxx/1.'));
    final whole = await remote.call('export', {
      'id': xtream,
      'credentials': true,
    });
    expect(whole['text'], contains('/live/utente/parola/1.'));
    expect([for (final l in lists) (l as Map)['type']], ['m3u', 'xtream']);
    expect([for (final l in lists) (l as Map)['count']], [1, 1]);
    final [mia, x] = [for (final s in lib.sources) s.id];
    // Without the component the VPN is not offered.
    expect(jsonDecode(r.$2), containsPair('vpn', null));
    expect((await ask('api/vpn', {'do': 'add'})).$1, 404);
    expect((await ask('api/add', {'type': 'm3u', 'url': 'boh'})).$1, 400);

    // The new link does not receive the old one's credentials.
    expect(asked['/segreto/lista.m3u'], startsWith('Basic '));
    await ask('api/edit', {'id': mia, 'url': '$site/altra.m3u'});
    expect(asked.containsKey('/altra.m3u'), isTrue);
    expect(asked['/altra.m3u'], isNull);

    r = await ask('api/edit', {'id': x, 'server': 'altro.it'});
    expect(r.$2, contains('password'));
    refuse = true;
    expect((await ask('api/edit', {'id': x, 'password': 'sbagliata'})).$1, 400);
    expect((await t.backend.credentials.read(x))?.password, 'parola');
    refuse = false;
    await ask('api/edit', {'id': x, 'password': 'nuova', 'name': 'Nuova'});
    expect((await t.backend.credentials.read(x))?.password, 'nuova');
    expect((await t.backend.credentials.read(x))?.username, 'utente');
    await ask('api/move', {'id': x, 'to': 0});
    expect([for (final s in lib.sources) s.id], [x, mia]);
    await ask('api/edit', {'id': x, 'enabled': false});
    expect(lib.sources.first.enabled, isFalse);
    expect(lib.sources.first.name, 'Nuova');
    expect(XtreamLogin.isSource(lib.sources.first.location), isTrue);
    // Data saving from outside; the networks only where the system tells them.
    Object? saver(String answer) => (jsonDecode(answer) as Map)['saver'];
    expect(saver((await ask('api/state')).$2), {'max': null});
    expect(saver((await ask('api/saver', {'max': 480})).$2), {'max': 480});
    expect(settings.saving, 480);
    settings.metered = false;
    expect(saver((await ask('api/saver', {'max': 0, 'mobile': true})).$2), {
      'max': 0,
      'mobile': true,
    });
    expect((settings.qualityLimit, settings.saving), (0, null));
    expect((await ask('api/saver', {'max': 7})).$1, 400);

    expect((await ask('api/refresh', {})).$1, 200);
    await ask('api/remove', {'id': x});
    expect(lib.sources.single.id, mia);

    // When the app reopens the device is still linked.
    remote.dispose();
    remote = await RemoteLists.load(file, library: lib);
    while (remote.urls.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    home = Uri.parse('${remote.urls.first}/');
    expect((await ask('api/state')).$1, 200);
    await remote.unpairAll();
    expect(remote.urls, isEmpty);
    await expectLater(ask('api/state'), throwsA(isA<Exception>()));

    // Too many wrong codes: then not even the right one is valid.
    await remote.startPairing();
    home = Uri.parse('${remote.urls.first}/');
    final again = remote.code!;
    for (var i = 0; i < 5; i++) {
      await ask('login', {'code': again == '000000' ? '111111' : '000000'});
    }
    expect((await ask('login', {'code': again})).$2, contains('Troppi'));
  });

  test('settings of a playlist, rules, guides, numbers and channels', () async {
    final t = await testBackend();
    final lib = LibraryController(t.backend);
    final remote = RemoteLists(library: lib, port: 0);
    addTearDown(() async {
      remote.dispose();
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final file = File('${t.dir.path}/lista.m3u')
      ..writeAsStringSync(
        '#EXTM3U\n'
        '#EXTINF:-1 group-title="ITA SPORT",Sport Uno\nhttp://s/1\n'
        '#EXTINF:-1 group-title="ITA SPORT",Sport Due\nhttp://s/2\n'
        '#EXTINF:-1 group-title="Italia",Rai 1\nhttp://s/3\n',
      );
    await lib.addSource(name: 'Mia', location: file.path);
    final id = lib.sources.single.id;
    Future<Map<String, Object?>> call(String path, Map<String, Object?> data) =>
        remote.call(path, {'id': id, ...data});
    Future<List<Map<String, Object?>>> items(
      String path, [
      Map<String, Object?> data = const {},
    ]) async => ((await call(path, data))['items']! as List).cast();
    List<String> tv() => [
      for (final g in lib.topGroups)
        for (final c in g.channels) '${g.name}/${c.name} ${lib.numberOf(c)}',
    ];
    final refused = throwsA(isA<DeviceException>());

    expect((await remote.call('state'))['settings'], isTrue);
    await call('edit', {'every': 360, 'fresh': false});
    expect(
      await call('settings', {}),
      allOf(
        containsPair('every', 360),
        containsPair('fresh', false),
        containsPair('login', false),
      ),
    );
    await call('edit', {'every': 0});
    expect(lib.sources.single.refreshInterval, isNull);
    expect(lib.sources.single.name, 'Mia');

    // Renamed by a rule, the group can still be sorted and opened.
    await expectLater(
      call('rules', {
        'rules': [
          {'action': 'hideGroup', 'mode': 'regex', 'pattern': '('},
        ],
      }),
      refused,
    );
    await call('rules', {
      'rules': [
        {'action': 'renameGroup', 'pattern': 'sport', 'target': 'Sport'},
      ],
    });
    var groups = await items('groups');
    expect(groups.first['name'], 'Sport (ITA SPORT nella lista)');
    final sport = groups.first['key']!;
    await call('place', {'key': sport, 'to': 1});
    expect([for (final g in lib.topGroups) g.name], ['Italia', 'Sport']);
    expect((await items('groups')).last['key'], sport);

    var channels = await items('channels', {'group': sport});
    final uno = channels.first['key'], due = channels.last['key'];
    await call('number', {'group': sport, 'key': uno, 'number': 7});
    await call('number', {'group': sport, 'key': due, 'number': 7});
    expect(tv(), [
      'Italia/Rai 1 null',
      'Sport/Sport Uno null',
      'Sport/Sport Due 7',
    ]);
    await expectLater(
      call('number', {'group': sport, 'key': due, 'number': 0}),
      refused,
    );
    await call('number', {'group': sport, 'key': due, 'number': null});
    expect(tv().last, 'Sport/Sport Due null');

    // A single channel is hidden, stays at the end and can be shown again.
    await call('show', {'group': sport, 'key': uno, 'shown': false});
    expect(tv().where((c) => c.contains('Uno')), isEmpty);
    channels = await items('channels', {'group': sport});
    expect([for (final c in channels) c['shown']], [true, false]);
    await call('show', {
      'group': sport,
      'key': channels.last['key'],
      'shown': true,
    });
    expect(tv().where((c) => c.contains('Uno')), hasLength(1));

    await call('guides', {'url': 'http://127.0.0.1:9/g.xml', 'name': 'Prova'});
    Future<List<Object?>> guides() async =>
        (await call('settings', {}))['guides']! as List;
    expect((await guides()).single, containsPair('name', 'Prova'));
    await call('guides', {'remove': 'Prova'});
    expect(await guides(), isEmpty);
    groups = await items('groups');
    expect(groups, hasLength(2));
  });

  test('history: who changed it, comparison and restore', () async {
    final t = await testBackend();
    final lib = LibraryController(t.backend);
    final remote = RemoteLists(library: lib, port: 0, user: () => 'io');
    addTearDown(() async {
      remote.dispose();
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    t.backend.author = 'Mac';
    final id = await lib.addSource(name: 'A', location: t.playlistFile.path);
    await lib.history.flush();
    final manager = ListManager(
      lib,
      remote.view,
      device: 'Prova',
      save: () async {},
    );
    Future<Map<String, Object?>> read(String path, Map<String, Object?> d) =>
        manager.read(path, d)!.then((v) => v! as Map<String, Object?>);
    Future<Map<String, Object?>> run(String path, Map<String, Object?> d) =>
        Backend.as('iPhone', () => manager.run(manager.action(path)!, d));
    List<Map<String, Object?>> items(Map<String, Object?> r) =>
        (r['items']! as List).cast();
    List<String> groups() => [for (final g in lib.topGroups) g.name];

    expect(manager.state()['history'], isTrue);
    final before = groups();
    final keys = items(await read('/api/groups', {'id': id}));
    await run('/api/show', {
      'id': id,
      'key': keys.first['key'],
      'shown': false,
    });
    await run('/api/place', {'id': id, 'key': keys.last['key'], 'to': 0});
    expect(groups(), isNot(before));

    final list = items(await read('/api/history', {'id': id}));
    expect([for (final v in list) v['author']], ['iPhone', 'Mac']);
    expect(list.first['current'], isTrue);
    final diff = await read('/api/compare', {
      'id': id,
      'version': list.last['id'],
    });
    expect(diff['total'], 1);
    expect(items(diff).single['detail'], 'gruppo nascosto');
    await run('/api/keep', {
      'id': id,
      'version': list.last['id'],
      'name': 'Buona',
    });
    await run('/api/restore', {'id': id, 'version': list.last['id']});
    final after = items(await read('/api/history', {'id': id}));
    expect(after, hasLength(3));
    expect(after.last['name'], 'Buona');

    // Without playlists: the order of everything.
    final order = items(await read('/api/history', {}));
    expect([for (final v in order) v['author']], ['iPhone', null]);
    await run('/api/restore', {'version': order.last['id']});
    expect(groups(), before);
    expect(items(await read('/api/history', {})), hasLength(3));
    expect(lib.groupOrder, isEmpty);
    await expectLater(
      run('/api/restore', {'version': 9999}),
      throwsA(isA<RemoteRefused>()),
    );
  });

  test('LCN: national, regions and other countries', () {
    final lcn = Lcn();
    for (final (sort, name, n) in [
      ('lcn:it', 'RAI1 ᴴᴰ', 1),
      ('lcn:it', 'IT | Canale 5 (HD)', 5),
      ('lcn:it', 'Rai 3 TGR Lazio', 3),
      ('lcn:it', 'Rai 1 +1', null),
      ('lcn:it', 'Telelombardia', null),
      ('lcn:it/lombardia', 'Telelombardia HD', 10),
      ('lcn:it/boh', 'Rai 1', 1),
      ('lcn:fr', "FR | L'Équipe", 21),
    ]) {
      expect(lcn.table(sort)!.of(name), n, reason: '$sort $name');
    }
    expect(lcn.table('lcn:it')!.of('Primo canale', 'Rai1.it@HD'), 1);
    // Overseas: a numbering all of its own, without the mainland's.
    final martinique = lcn.table('lcn:fr/martinique')!;
    expect(martinique.of('Martinique La Première'), 1);
    expect(martinique.of('France 2'), 4);
    expect(martinique.of('TF1'), isNull);
    expect(lcn.table('lcn:fr')!.of('BFM Lyon Métropole'), 30);
    // Whoever only has a similar name stays without a number: another country,
    // or a (perhaps web-only) version of the channel.
    for (final (sort, name, id, n) in [
      ('lcn:it', 'Boing', 'Boing.es', null),
      ('lcn:it', 'Boing', 'Boing.it', 40),
      ('lcn:it', 'Sportitalia Plus', 'Sportitalia.it', null),
      ('lcn:it', 'Sportitalia', 'Sportitalia.it', 60),
      ('lcn:it', 'Rai 1 +1', 'Rai1.it', null),
      ('lcn:fr', 'ARTE', 'ARTE.de', null),
    ]) {
      expect(lcn.table(sort)!.of(name, id), n, reason: '$sort $name $id');
    }
    // Where regions do not exist it says so, and likewise for countries without
    // numbers.
    final hongKong = lcn.options().firstWhere((c) => c['name'] == 'Hong Kong');
    expect(hongKong['items'], hasLength(1));
    expect(hongKong['note'], contains('una sola numerazione'));
    expect(
      lcn.unnumbered.map((c) => c['name']),
      containsAll(['Svizzera', 'Regno Unito']),
    );
    expect(lcn.table('lcn:gb'), isNull);
    expect(lcn.table('list'), isNull);
    expect(lcn.table('lcn:zz'), isNull);
  });

  test('an order saves only what is needed', () {
    const keys = ['a', 'b', 'c', 'd', 'e'];
    var now = [...keys], first = <String>[];
    for (final (key, to) in [
      ('e', 0),
      ('a', -1),
      ('c', 1),
      ('c', 3),
      ('b', 2),
      ('d', 0),
      ('e', 4),
    ]) {
      first = placed(keys, first, key, to);
      now.remove(key);
      now.insert(to < 0 ? now.length : to, key);
      expect(ordered(keys, first), now);
    }
    expect(placed(keys, const [], 'd', 0), ['d']);
    expect(placed(keys, const ['d'], 'd', 3), isEmpty);
  });

  test('the start does not wait for a busy port; saves do not mix', () async {
    final t = await testBackend();
    final lib = LibraryController(t.backend);
    final id = await lib.addSource(name: 'Casa', location: t.playlistFile.path);
    final busy = await HttpServer.bind(
      InternetAddress.anyIPv4,
      RemoteLists.defaultPort,
    );
    final file = File('${t.dir.path}/remote.json')
      ..writeAsStringSync(
        '{"devices": [{"name": "Telefono", "hash": "${'a' * 64}"}]}',
      );
    final clock = Stopwatch()..start();
    final remote = await RemoteLists.load(file, library: lib);
    addTearDown(() async {
      remote.dispose();
      await busy.close(force: true);
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    expect(clock.elapsed, lessThan(const Duration(seconds: 1)));
    expect(remote.devices.single.name, 'Telefono');

    for (var i = 0; i < 20; i++) {
      await Future.wait([
        for (final many in [400, 3, 200, 1])
          () {
            remote.view.lists[id] = (
              sort: 'lcn:it',
              manual: {for (var n = 0; n < many; n++) 'Gruppo $n'},
            );
            return remote.view.history!.save();
          }(),
      ]);
      final saved = jsonDecode(file.readAsStringSync()) as Map;
      expect(((saved['lists'] as Map)[id] as Map)['manual'], ['Gruppo 0']);
    }
  });

  test('groups, order and LCN stay when the list changes', () async {
    final t = await testBackend();
    final lib = LibraryController(t.backend);
    final remote = RemoteLists(library: lib, port: 0);
    addTearDown(() async {
      remote.dispose();
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    String line(String g, String n) =>
        '#EXTINF:-1 group-title="$g",$n\nhttp://s/${Uri.encodeComponent(n)}\n';
    final base = [
      line('Film', 'Zeta'),
      line('Italia', 'Telelocale'),
      line('Italia', 'Canale 5 HD'),
      line('Italia', 'Rai 1'),
      line('Sport|Calcio', 'Gol'),
      line('Sport', 'Tennis'),
      '#EXTINF:-1,Sciolto\nhttp://s/x\n',
    ].join();
    final file = File('${t.dir.path}/lista.m3u')
      ..writeAsStringSync('#EXTM3U\n$base');
    final id = await lib.addSource(name: 'Mia', location: file.path);
    final view = remote.view;
    Future<List<Object?>> items(
      Future<Map<String, Object?>> answer,
      String key,
    ) async => [
      for (final i in (await answer)['items']! as List) (i as Map)[key],
    ];
    Future<List<Object?>> channels(String group, [String key = 'name']) =>
        items(view.channels(id, {'group': group}), key);

    var all = await items(view.groups(id, {}), 'name');
    expect(all, ['Film', 'Italia', 'Sport', 'Senza gruppo']);
    await view.place(id, {'key': 'sport', 'to': 0});
    await view.show(id, {'key': 'film', 'shown': false});
    all = await items(view.groups(id, {}), 'shown');
    expect(all, [true, false, true, true]);
    expect([for (final g in lib.topGroups) g.name], ['Sport', 'Italia']);
    expect(await items(view.groups(id, {'q': 'ital'}), 'key'), ['italia']);
    expect(await items(view.groups(id, {'in': 'sport'}), 'name'), [
      'Calcio',
      'Sport, canali sciolti',
    ]);
    expect(await channels('sport\u001f'), ['Tennis']);
    expect(await channels('\u001f'), ['Sciolto']);
    expect(await channels('film'), ['Zeta']);

    await view.sort(id, 'lcn:it');
    expect(await channels('italia'), ['Rai 1', 'Canale 5 HD', 'Telelocale']);
    expect(await channels('italia', 'number'), [1, 5, null]);
    final keys = await channels('italia', 'key');
    await view.place(id, {'group': 'italia', 'key': keys[2], 'to': 0});
    expect(await channels('italia'), ['Telelocale', 'Rai 1', 'Canale 5 HD']);

    file.writeAsStringSync(
      '#EXTM3U\n$base${line('Italia', 'Rai 2')}${line('Extra', 'La7')}',
    );
    await lib.refreshNow();
    for (var i = 0; i < 50 && !lib.numbers.containsValue(2); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(await channels('italia'), [
      'Telelocale',
      'Rai 1',
      'Rai 2',
      'Canale 5 HD',
    ]);
    expect(lib.numbers.values, unorderedEquals([1, 2, 5, 7]));

    await view.show(id, {'q': '', 'shown': true});
    await view.sort(id, 'list');
    await view.place(id, {'reset': true});
    expect(lib.numbers, isEmpty);
    expect(lib.groupOrder, isEmpty);
    expect(await channels('italia'), [
      'Telelocale',
      'Canale 5 HD',
      'Rai 1',
      'Rai 2',
    ]);
    expect(
      (await items(view.groups(id, {}), 'shown')).contains(false),
      isFalse,
    );

    // With another playlist the groups are in separate folders.
    final other = File('${t.dir.path}/altra.m3u')
      ..writeAsStringSync('#EXTM3U\n${line('Italia', 'Rai 3')}');
    final id2 = await lib.addSource(name: 'Altra', location: other.path);
    expect(await items(view.channels(id2, {'group': 'italia'}), 'name'), [
      'Rai 3',
    ]);
    await view.sort(id2, 'lcn:it');
    expect(lib.numbers.values, [3]);
    expect((await channels('italia')).length, 4);
  });

  testWidgets('the code is valid only while it is showing', (tester) async {
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final remote = RemoteLists(library: lib, port: 0);
    addTearDown(() async {
      await tester.runAsync(() async {
        remote.dispose();
        lib.dispose();
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
    Future<void> wait() => tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RemoteSection(remote: remote)),
      ),
    );
    await tester.tap(find.byKey(const Key('remote-pair')));
    for (var i = 0; i < 20 && remote.urls.isEmpty; i++) {
      await wait();
      await tester.pump();
    }
    await tester.pump();
    if (remote.problem == null) {
      expect(find.byKey(const Key('remote-code')), findsOneWidget);
    }
    expect(remote.code, isNotNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
    await wait();
    expect(remote.code, isNull);
  });

  testWidgets('the address is looked up again when the page opens, and when '
      'the app comes back', (tester) async {
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final remote = _CountingLists(library: lib, port: 0);
    addTearDown(
      () => tester.runAsync(() async {
        remote.dispose();
        lib.dispose();
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RemoteSection(remote: remote)),
      ),
    );
    await tester.pump();
    expect(remote.refreshed, 1);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(remote.refreshed, 2);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });
}
