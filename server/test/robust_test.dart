// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2027 Palinsestra contributors

/// The server when something goes wrong or two people act together: every test
/// here comes from a defect that was reproduced before being corrected.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra_server/palinsestra_server.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

import 'server_test.dart' show FakeDevice, servicesIn;

const admin = 'token-di-prova-abbastanza-lungo';

/// A server with its own folder, and a provider with the playlists of [files].
class Home {
  Home._(this.dir, this._http);

  static Future<Home> start({
    Map<String, String> files = const {},
    StreamHub? hub,
    String? vpnHelper,
  }) async {
    final home = Home._(
      Directory.systemTemp.createTempSync('palinsestra-robust'),
      await HttpServer.bind('127.0.0.1', 0),
    );
    home.files.addAll(files);
    home._http.listen((req) async {
      final text = home.files[req.uri.path];
      if (text == null) req.response.statusCode = 404;
      req.response.write(text ?? '');
      await req.response.close();
    });
    File('${home.dir.path}/settings.json')
        .writeAsStringSync('{"marginBefore": 0, "marginAfter": 0}');
    addTearDown(home.close);
    home.server = await PalinsestraServer.start(
      ServerConfig(
        dataDir: DataDir.resolve(root: home.dir.path, environment: const {}),
        playlistDir: '${home.dir.path}/playlists',
        backupDir: '${home.dir.path}/backups',
        recordingsDir: '${home.dir.path}/rec',
        host: '127.0.0.1',
        port: 0,
        backupEvery: Duration.zero,
        backupKeep: 2,
      ),
      backend: await Backend.spawn(
        servicesIn(home.dir.path),
        credentials: ServerVault('${home.dir.path}/secrets.json'),
      ),
      tokens: AccessTokens(admin),
      hub: hub,
      vpnKeys: FileSecretStore(File('${home.dir.path}/vpn-keys.json')),
      vpnHelper: vpnHelper,
      syncEvery: const Duration(milliseconds: 200),
      log: home.logs.add,
      free: (_) async => 100 * 1000 * 1000 * 1000,
    );
    await home.server.ready;
    return home;
  }

  final Directory dir;
  final HttpServer _http;
  final files = <String, String>{};
  final logs = <String>[];
  final client = HttpClient();
  late final PalinsestraServer server;

  String get provider => 'http://127.0.0.1:${_http.port}';

  Future<(int, String)> ask(
    String method,
    String path, {
    Object? body,
    String? token,
  }) async {
    final req = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${server.port}').resolve(path),
    );
    if (token != null) req.headers.set('authorization', 'Bearer $token');
    req.headers.set('accept-language', 'en');
    if (body != null) req.write(jsonEncode(body));
    final res = await req.close();
    return (res.statusCode, await utf8.decodeStream(res));
  }

  /// Of the administration; anything but a success is an error.
  Future<Object?> api(String method, String path, {Object? body}) async {
    final (status, text) = await ask(
      method,
      '/v1/$path',
      body: body,
      token: admin,
    );
    if (status >= 300) fail('$method $path: $status $text');
    return text.isEmpty ? null : jsonDecode(text);
  }

  /// Adds the playlist [id], served as `/id.m3u`.
  Future<void> add(String id, String channels) async {
    files['/$id.m3u'] = '#EXTM3U\n$channels';
    await api(
      'POST',
      'sources',
      body: {'id': id, 'name': id, 'location': '$provider/$id.m3u'},
    );
  }

  Future<void> close() async {
    client.close(force: true);
    await server.close();
    await _http.close(force: true);
    dir.deleteSync(recursive: true);
  }
}

String channel(String name, {String group = 'G', String? url}) =>
    '#EXTINF:-1 group-title="$group",$name\n${url ?? 'http://x/$name'}\n';

Future<void> until(FutureOr<bool> Function() ok, String what) async {
  for (var i = 0; i < 100; i++) {
    if (await ok()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail('it did not happen: $what');
}

void main() {
  test('a change refused at once leaves the page free for the next', () async {
    final home = await Home.start();
    await home.add('a', channel('Uno'));
    await home.add('b', channel('Due'));
    final token = ((await home.api('POST', 'lists'))! as Map)['token'];
    Future<(int, String)> change(String what, Object body) =>
        home.ask('POST', '/lists/api/$what', body: body, token: '$token');
    // Two open pages: the second one presses Remove on a row already gone.
    expect((await change('remove', {'id': 'a', 'op': '1'})).$1, 200);
    expect(
      (await change('remove', {'id': 'a', 'op': '2'})).$2,
      contains('no longer there'),
    );
    final after = await change('edit', {'id': 'b', 'name': 'Nuovo'});
    expect(after.$1, 200, reason: after.$2);
    expect(home.server.lists.sources.single.name, 'Nuovo');
  });

  group('linked devices', () {
    late Home home;
    late FakeDevice tv;
    setUp(() async {
      home = await Home.start();
      await home.add('a', channel('Uno'));
      await home.add('b', channel('Due'));
      tv = FakeDevice();
      await tv.start();
      addTearDown(tv.stop);
      await home.api(
        'POST',
        'devices',
        body: {'address': tv.address, 'code': '123456', 'sync': true},
      );
      await until(() => tv.lists.length == 2, 'playlists on the TV');
    });

    Future<Map<String, Object?>> device() async =>
        (((await home.api('GET', 'devices'))! as Map)['devices']! as List)
                .single
            as Map<String, Object?>;
    Map<String, Object?> there(String name) =>
        tv.lists.firstWhere((l) => l['name'] == name);

    test('a failed write does not stop the synchronisation', () async {
      await until(() async => (await device())['busy'] == false, 'at rest');
      tv.lists.remove(there('a'));
      await until(
        () async => ((await device())['missing']! as List).isNotEmpty,
        'asks about the removed playlist',
      );
      void run(String sql) {
        final db = sqlite3.open('${home.dir.path}/db/library.db');
        db.execute('PRAGMA busy_timeout = 5000');
        db.execute(sql);
        db.close();
      }

      run(
        'CREATE TRIGGER hunt BEFORE DELETE ON source '
        'BEGIN SELECT raise(abort, \'disk I/O error\'); END',
      );
      final answer = {'list': 'a', 'choice': 'removeToo'};
      final id = (await device())['id'];
      await home.api('POST', 'devices/$id/missing', body: answer);
      expect((await device())['error'], isNotNull);
      expect((await device())['missing'], hasLength(1));

      // The disk is fine again: everything starts again by itself.
      run('DROP TRIGGER hunt');
      await home.add('c', channel('Tre'));
      await until(
        () => tv.lists.any((l) => l['name'] == 'c'),
        'the new playlist reaches the TV',
      );
      await home.api('POST', 'devices/$id/missing', body: answer);
      await until(() => home.server.lists.sources.length == 2, 'removed');
    });

    test('one playlist refused does not keep back the others', () async {
      tv.refuses = '/c.m3u';
      await home.add('c', channel('Tre'));
      await until(
        () async => (await device())['error'] == 'Memoria piena',
        'the refusal is told',
      );
      Future<Object?> hidden() async => (await home.server.lists.records.read())
          .firstWhere((r) => r['id'] == 'a')['hidden'];
      // Hidden and shown again from the TV: the last choice counts.
      for (final choice in [
        ['G'],
        <String>[],
        ['G'],
      ]) {
        there('a')['hidden'] = choice;
        await home.api('POST', 'devices/sync');
        await until(() async => '${await hidden()}' == '$choice', '$choice');
        expect(there('a')['hidden'], choice);
      }
      // As soon as the TV accepts it, it arrives.
      tv.refuses = null;
      await home.api('POST', 'devices/sync');
      await until(() => tv.lists.length == 3, 'the refused playlist');
    });
  });

  group('from one playlist to several, and back', () {
    late Home home;

    setUp(() async {
      home = await Home.start();
      await home.add(
        'a',
        channel('Uno', group: 'News') +
            channel('Due', group: 'Cinema') +
            channel('Notte', group: 'Adulti') +
            channel('Gol', group: 'Sport'),
      );
    });

    Future<void> second() => home.add(
      'b',
      channel('Altro', group: 'Cinema') + channel('Vario', group: 'Vari'),
    );
    Future<void> change(String id, Object fields) =>
        home.api('PATCH', 'sources/$id', body: fields);

    /// Channels in the order of the server: group and name.
    Future<List<String>> channels() async => [
      for (final c
          in ((await home.api('GET', 'channels'))! as List)
              .cast<Map<String, Object?>>())
        '${(c['group']! as List).join(' › ')}: ${c['name']}',
    ];

    test('the groups hidden from a user stay hidden', () async {
      await home.api('POST', 'users', body: {'name': 'Anna'});
      Future<Map<String, Object?>> user() async =>
          ((await home.api('GET', 'users'))! as List).single
              as Map<String, Object?>;
      Future<void> hide(List<String> groups) => home.api(
        'PATCH',
        'users/${home.server.users.all.single.id}',
        body: {'hiddenGroups': groups},
      );
      Future<Set<String>> seen() async {
        final url = Uri.parse('${(await user())['playlistUrl']}');
        final (status, text) = await home.ask(
          'GET',
          '${url.path}?${url.query}',
        );
        expect(status, 200);
        return {
          for (final name in ['Uno', 'Due', 'Notte', 'Gol', 'Altro', 'Vario'])
            if (text.contains(',$name\n')) name,
        };
      }

      await hide(['Adulti', 'Cinema']);
      expect(await seen(), {'Uno', 'Gol'});
      await second();
      expect(await seen(), {'Uno', 'Gol', 'Altro', 'Vario'});
      expect((await user())['hiddenGroups'], ['a | Adulti', 'a | Cinema']);
      // Another name for the playlist, and for the other one the old name.
      await change('a', {'name': 'Casa'});
      await change('b', {'name': 'a'});
      expect(await seen(), {'Uno', 'Gol', 'Altro', 'Vario'});
      // By itself again, and then the other one only.
      await change('b', {'enabled': false});
      expect(await seen(), {'Uno', 'Gol'});
      await change('b', {'enabled': true});
      await change('a', {'enabled': false});
      expect(await seen(), {'Altro', 'Vario'});
      await change('a', {'enabled': true});
      expect(await seen(), {'Uno', 'Gol', 'Altro', 'Vario'});
      // Shown again from the page, which knows the names of today.
      await hide(['Casa | Adulti']);
      expect(await seen(), {'Uno', 'Due', 'Gol', 'Altro', 'Vario'});
    });

    test('hidden groups saved by an older version', () async {
      await home.api('POST', 'users', body: {'name': 'Anna'});
      final file = File('${home.dir.path}/users.json');
      final data = jsonDecode(file.readAsStringSync()) as List;
      (data.single as Map)
        ..['hiddenGroups'] = ['Adulti', 'Film | Cinema', 'a | Sport']
        ..remove('hiddenKeys');
      file.writeAsStringSync(jsonEncode(data));
      final users = ServerUsers.load(file, (_) {})
        ..follow(GroupDirectory(home.server.lists.library!));
      // In doubt it is hidden; films and series have names of their own.
      expect(users.all.single.hiddenGroups, {
        'Adulti',
        'Film | Cinema',
        'Sport',
      });
    });

    test('the order of the groups stays', () async {
      final view = home.server.lists.view;
      const own = ['Sport: Gol', 'News: Uno', 'Cinema: Due', 'Adulti: Notte'];
      await view.place('a', {'key': 'sport', 'to': 0});
      expect(await channels(), own);
      await second();
      expect(await channels(), [
        for (final c in own) 'a › $c',
        'b › Cinema: Altro',
        'b › Vari: Vario',
      ]);
      expect((await view.choices('a'))['groups'], ['Sport']);
      await view.place('b', {'key': 'vari', 'to': 0});
      await change('b', {'enabled': false});
      expect(await channels(), own);
      await change('b', {'enabled': true});
      expect(await channels(), [
        for (final c in own) 'a › $c',
        'b › Vari: Vario',
        'b › Cinema: Altro',
      ]);
      await view.place('a', {'reset': true});
      expect((await channels()).first, 'a › News: Uno');
    });

    test('a manual order of the channels can be put back', () async {
      final lists = home.server.lists;
      await home.add('c', channel('Uno') + channel('Due') + channel('Tre'));
      await change('a', {'enabled': false});
      expect(await channels(), ['G: Uno', 'G: Due', 'G: Tre']);
      final key = lists.library!.allChannels.last.key.value;
      await lists.view.place('c', {'group': 'g', 'key': key, 'to': 0});
      expect(await channels(), ['G: Tre', 'G: Uno', 'G: Due']);
      await change('a', {'enabled': true});
      const moved = ['c › G: Tre', 'c › G: Uno', 'c › G: Due'];
      expect((await channels()).skip(4), moved);
      await lists.view.place('c', {'group': 'g', 'reset': true});
      expect((await channels()).skip(4), [
        'c › G: Uno',
        'c › G: Due',
        'c › G: Tre',
      ]);
    });

    test('a recording rule on a group still finds it', () async {
      await home.api(
        'POST',
        'rules',
        body: {
          'text': 'Telegiornale',
          'groups': [
            ['News'],
          ],
        },
      );
      Future<Object?> groups() async =>
          ((await home.api('GET', 'rules'))! as List)
              .cast<Map<String, Object?>>()
              .single['groups'];
      await second();
      expect(await groups(), [
        ['a', 'News'],
      ]);
      await change('a', {'name': 'Casa'});
      expect(await groups(), [
        ['Casa', 'News'],
      ]);
      await change('b', {'enabled': false});
      expect(await groups(), [
        ['News'],
      ]);
    });
  });

  test('full disk: the credentials file stays whole', () async {
    final dir = Directory.systemTemp.createTempSync('palinsestra-full');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/credentials.json');
    final vault = ServerVault(file.path);
    for (var i = 0; i < 24; i++) {
      await vault.write(
        's$i',
        SourceCredentials(username: 'user$i', password: 'password$i'),
      );
    }
    final before = file.readAsStringSync();
    final script = File('${dir.path}/full.dart')
      ..writeAsStringSync('''
import 'package:library_core/library_core.dart';
import 'package:palinsestra_server/palinsestra_server.dart';
Future<void> main() async {
  try {
    await ServerVault('${file.path}').write(
      'nuova', SourceCredentials(token: 't' * 9000));
    print('saved');
  } on Object catch (e) {
    print('\${e.runtimeType}');
  }
}
''');
    // /dev/full cannot stand in for a folder: a limit on the size of the files
    // of the process (EFBIG) stops the writing half-way in the same manner.
    final config = File('.dart_tool/package_config.json').existsSync()
        ? '.dart_tool/package_config.json'
        : '../.dart_tool/package_config.json';
    final result = await Process.run('bash', [
      '-c',
      'trap "" XFSZ; ulimit -f 4; exec "\$0" --packages="\$1" "\$2"',
      Platform.resolvedExecutable,
      File(config).absolute.path,
      script.path,
    ]);
    expect('${result.stdout}', 'FileSystemException\n');
    expect(file.readAsStringSync(), before);
  }, testOn: 'linux');
}
