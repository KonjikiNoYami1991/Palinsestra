// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2027 Palinsestra contributors

/// The server when something goes wrong or two people act together: every test
/// here comes from a defect that was reproduced before being corrected.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart' show M3uDocument;
import 'package:palinsestra_server/palinsestra_server.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

import 'server_test.dart' show FakeDevice, Upstream, servicesIn;

const admin = 'token-di-prova-abbastanza-lungo';

/// A server with its own folder, and a provider with the playlists of [files].
class Home {
  Home._(this.dir, this._http);

  static Future<Home> start({
    Map<String, String> files = const {},
    StreamHub? hub,
    String? vpnHelper,
    void Function(Directory dir)? before,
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
    before?.call(home.dir);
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

  group('recordings and rules', () {
    test('a channel that is gone does not lock its rule', () async {
      final home = await Home.start();
      await home.add('a', channel('Uno') + channel('Due'));
      final index = ChannelIndex.of(home.server.lists.library!);
      final ids = [for (final c in index.channels) c.id];
      await home.api(
        'POST',
        'rules',
        body: {'text': 'News', 'channelIds': ids},
      );
      final exported = await home.api('GET', 'rules/export');
      await home.api('DELETE', 'sources/a');
      await home.add('a', channel('Uno'));
      final rule = ((await home.api('GET', 'rules'))! as List).single as Map;
      await home.api(
        'PUT',
        'rules/${rule['id']}',
        body: {...rule, 'enabled': false},
      );
      final now = home.server.auto.rules.single;
      expect(now.enabled, isFalse);
      // It may come back.
      expect(now.channelIds, ids);
      expect(now.channelNames, ['Uno', 'Due']);

      // The server reads back what it wrote.
      await home.api('POST', 'rules/import', body: exported);
      expect(home.server.auto.rules.single.channelNames, ['Uno']);
      final (status, text) = await home.ask(
        'POST',
        '/v1/rules/import',
        token: admin,
        body: {
          'rules': [
            {
              'text': 'Sport',
              'channelIds': ['none'],
            },
          ],
        },
      );
      expect(status, 400);
      expect(text, contains('Sport'));
    });

    test('a recording whose file cannot be deleted says why', () async {
      final at = DateTime.now().subtract(const Duration(days: 1));
      final home = await Home.start(
        before: (dir) => File('${dir.path}/recordings.json').writeAsStringSync(
          jsonEncode([
            {
              'id': '1',
              'channelId': 'c',
              'channel': 'Uno',
              'title': 'Film',
              'start': at.toUtc().toIso8601String(),
              'stop': at
                  .add(const Duration(hours: 1))
                  .toUtc()
                  .toIso8601String(),
              'state': 'done',
              // A file that not even root can delete.
              'directory': '/proc/self',
              'file': 'comm',
            },
          ]),
        ),
      );
      final (status, text) = await home.ask(
        'DELETE',
        '/v1/recordings/1',
        token: admin,
      );
      expect(status, 503);
      expect(text, contains('cannot be touched'));
      expect(home.server.recorder.all, hasLength(1));
    }, testOn: 'linux');
  });

  group('the addresses of the source stay on the server', () {
    test('hidden names: folders keep their depth', () {
      final names = HiddenAddresses('k');
      final real = Uri.parse(
        'http://tv.example:81/live/mario/segreta/a.mpd?t=1',
      );
      final shown = names.hide(real);
      expect('$shown', isNot(matches('mario|segreta|tv.example|t=1')));
      expect(shown.path, endsWith('.mpd'));
      expect(names.reveal(shown), real);
      expect(names.hide(real), shown);
      for (final next in [
        'v/1.m4s?x=2',
        '../b.m4s',
        '/root.m4s',
        './$real',
        'http://other.example/c.m4s',
      ]) {
        final link = next.replaceFirst('./http', 'http');
        expect(names.reveal(shown.resolve(link)), real.resolve(link));
      }
      expect(
        '${names.reveal(shown.replace(query: '_HLS_msn=3'))}',
        '$real&_HLS_msn=3',
      );
      expect(
        names.reveal(Uri.parse('https://h9.k.invalid/x')).host,
        'h9.k.invalid',
      );
    });

    test(
      'protected channels do not tell them, the others do not open',
      () async {
        final seen = <String, String?>{};
        final provider = await HttpServer.bind('127.0.0.1', 0);
        final other = await HttpServer.bind('127.0.0.1', 0);
        addTearDown(() => provider.close(force: true));
        addTearDown(() => other.close(force: true));
        final cdn = 'http://127.0.0.1:${other.port}';
        other.listen((req) async {
          seen['cdn${req.uri.path}'] = req.headers.value('authorization');
          req.response.write('PEZZO');
          await req.response.close();
        });
        provider.listen((req) async {
          seen[req.uri.path] = req.headers.value('authorization');
          switch (req.uri.pathSegments.last) {
            case 'drm.mpd':
              req.response.write(
                '<MPD><Period><AdaptationSet><ContentProtection/>'
                '</AdaptationSet></Period></MPD>',
              );
            case 'cdn.mpd':
              req.response.write(
                '<MPD><BaseURL>$cdn/</BaseURL><Period><AdaptationSet>'
                '<ContentProtection/></AdaptationSet></Period></MPD>',
              );
            case 'open.mpd':
              req.response.write('<MPD><Period/></MPD>');
            case 'tv.ts':
              // It never ends, like every live channel.
              req.response.bufferOutput = false;
              while (true) {
                req.response.add(List.filled(188, 0x47));
                try {
                  await req.response.flush();
                } on Object {
                  return;
                }
                await Future<void>.delayed(const Duration(milliseconds: 5));
              }
            default:
              req.response.write('SEGMENTO');
          }
          await req.response.close();
        });
        final base = 'http://127.0.0.1:${provider.port}/live/mario/segreta';
        final home = await Home.start();
        String login(String name) => channel(
          name,
          url: '$base/$name|Authorization=Basic%20c2VncmV0bw==',
        );
        await home.add(
          'a',
          ['tv.ts', 'open.mpd', 'drm.mpd', 'cdn.mpd'].map(login).join(),
        );
        final guest = home.server.tokens.player;
        final ids = {
          for (final c in home.server.lists.library!.allChannels)
            c.name: ChannelIndex.of(home.server.lists.library!).channels
                .firstWhere((x) => x.node == c)
                .id,
        };
        Future<(int, String)> open(String name) =>
            home.ask('GET', '/tv/protected/${ids[name]}', token: guest);

        for (final name in ['tv.ts', 'open.mpd']) {
          final (status, text) = await open(name);
          expect(status, 502, reason: name);
          expect(text, isNot(contains('segreta')));
        }

        final (status, text) = await open('drm.mpd');
        expect(status, 200, reason: text);
        expect(text, isNot(matches('mario|segreta|${provider.port}')));
        final found = jsonDecode(text) as Map;
        Future<(int, String, String?)> piece(
          Uri url, {
          String type = 'media',
        }) async {
          final req = await home.client.openUrl(
            'GET',
            Uri.parse(
              'http://127.0.0.1:${home.server.port}/${found['fetch']}&t=$type'
              '&u=${Uri.encodeQueryComponent('$url')}',
            ),
          );
          final res = await req.close();
          return (
            res.statusCode,
            await utf8.decodeStream(res),
            res.headers.value('x-final-url'),
          );
        }

        final manifest = Uri.parse('${found['url']}');
        final first = await piece(manifest, type: 'manifest');
        expect(first.$1, 200);
        expect(first.$2, contains('<MPD>'));
        final from = Uri.parse(Uri.decodeComponent(first.$3!));
        expect('$from', isNot(matches('mario|segreta')));
        expect((await piece(from.resolve('v/1.m4s'))).$2, 'SEGMENTO');
        expect(seen['/live/mario/segreta/v/1.m4s'], isNotNull);

        // Not a way into another program of the same computer, nor a way to get
        // the login: the manifest does not lead there.
        expect((await piece(Uri.parse('$cdn/admin'))).$1, 502);
        expect(seen, isNot(contains('cdn/admin')));
      },
    );
  });

  group('each one only what is theirs', () {
    late Upstream up;
    late Home home;
    setUp(() async {
      up = Upstream();
      await up.start();
      addTearDown(() => up.http.close(force: true));
      home = await Home.start();
      await home.add(
        'a',
        channel('Uno', group: 'News', url: '${up.base}/live/a') +
            channel('Due', group: 'Cinema', url: '${up.base}/live/b'),
      );
    });

    String idOf(String name) =>
        ChannelIndex.of(home.server.lists.library!).channels
            .firstWhere((c) => c.node.name == name)
            .id;
    Future<ServerUser> anna() async {
      await home.api('POST', 'users', body: {'name': 'Anna'});
      return home.server.users.all.single;
    }

    test('a user removed or limited stops watching', () async {
      for (final change in <Future<Object?> Function(String id)>[
        (id) => home.api('POST', 'users/$id/token'),
        (id) => home.api(
          'PATCH',
          'users/$id',
          body: {
            'hiddenGroups': ['News'],
          },
        ),
        (id) => home.api('DELETE', 'users/$id'),
      ]) {
        final user = await anna();
        final req = await home.client.getUrl(
          Uri.parse(
            'http://127.0.0.1:${home.server.port}/stream/${idOf('Uno')}'
            '?token=${user.token}',
          ),
        );
        final res = await req.close();
        expect(res.statusCode, 200);
        expect(
          res.headers.value('content-security-policy'),
          contains("default-src 'none'"),
        );
        final done = Completer<void>();
        void end(Object? _) => done.isCompleted ? null : done.complete();
        res.listen((_) {}, onDone: () => end(null), onError: end);
        await change(user.id);
        await done.future.timeout(const Duration(seconds: 5));
        if (home.server.users[user.id] != null) {
          await home.api('DELETE', 'users/${user.id}');
        }
      }
    });

    test('importing rules does not touch those of others', () async {
      await home.api(
        'POST',
        'rules',
        body: {
          'text': 'Montalbano',
          'groups': [
            ['Cinema'],
          ],
        },
      );
      final rule = home.server.auto.rules.single;
      final user = await anna();
      final (status, text) = await home.ask(
        'POST',
        '/v1/rules/import',
        token: home.server.tokens.controlOf(user.token),
        body: {
          'rules': [
            {
              'id': rule.id,
              'text': 'Altro',
              'channelIds': [idOf('Uno')],
            },
          ],
        },
      );
      expect(status, 200, reason: text);
      final all = home.server.auto.rules;
      expect([for (final r in all) r.text], ['Montalbano', 'Altro']);
      expect(all.first.id, rule.id);
    });

    test('a new address does not get the login of the old one', () async {
      await home.api(
        'POST',
        'sources',
        body: {
          'id': 'b',
          'name': 'B',
          'location': '${home.provider}/a.m3u?username=mario&password=segreta',
        },
      );
      Future<SourceCredentials?> login() =>
          ServerVault('${home.dir.path}/secrets.json').read('b');
      expect((await login())?.username, 'mario');
      await home.api(
        'PATCH',
        'sources/b',
        body: {'location': 'http://localhost:${home._http.port}/a.m3u'},
      );
      expect(await login(), isNull);
    });

    test(
      'what is blocked has no address, and no rule without the PIN',
      () async {
        await home.add(
          'b',
          channel('Radio', group: 'Casa', url: 'udp://@239.0.0.7:1234') +
              channel(
                'Video',
                group: 'Casa',
                url: 'https://youtu.be/dQw4w9WgXcQ',
              ),
        );
        await home.api(
          'PATCH',
          'parental',
          body: {
            'pin': '2468',
            'items': [
              for (final g in home.server.lists.library!.root.allGroups)
                if (g.name == 'Casa' || g.name == 'Cinema')
                  {'kind': 'group', 'id': g.pathKey, 'on': true},
            ],
          },
        );
        final player = home.server.tokens.player;
        final (_, list) = await home.ask('GET', '/playlist.m3u?token=$player');
        expect(list, contains(',Radio'));
        expect(list, isNot(contains('239.0.0.7')));
        final (_, tv) = await home.ask('GET', '/tv/channels', token: player);
        expect(tv, contains('"Video"'));
        expect(tv, isNot(contains('dQw4w9WgXcQ')));

        await home.ask(
          'POST',
          '/v1/rules',
          token: home.server.tokens.control,
          body: {'text': 'Montalbano'},
        );
        final rule = home.server.auto.rules.single;
        expect(rule.withoutPin, isTrue);
        final due = ChannelIndex.of(home.server.lists.library!)[idOf('Due')]!;
        expect(home.server.auto.problemOf!(due, rule), contains('PIN'));
        final uno = ChannelIndex.of(home.server.lists.library!)[idOf('Uno')]!;
        expect(home.server.auto.problemOf!(uno, rule), isNull);
      },
    );

    test('logins in the addresses, and titles on several lines', () {
      final library = const LibraryBuilder().build([
        LoadedPlaylist(
          const PlaylistSource(
            id: 'a',
            name: 'A',
            kind: SourceKind.url,
            location: '',
          ),
          M3uDocument.parseString(
            '#EXTM3U\n#EXTINF:-1,Chiuso\n'
            '#KODIPROP:inputstream.adaptive.license_type=com.widevine.alpha\n'
            'http://tv.example/live/mario/segreta/1.mpd\n',
          ),
        ),
      ]);
      String list({required bool links}) => buildPlaylist(
        ChannelIndex.of(library),
        base: 'http://server',
        token: 't',
        providerLinks: links,
      );
      expect(list(links: false), isNot(contains('segreta')));
      expect(list(links: true), contains('segreta'));
      final entry = playlistEntry(
        title: 'Film\n#EXTINF:-1,Falso\nhttp://altrove.example/x.ts\n#',
        group: 'Registrazioni',
        url: 'http://server/r',
        seconds: 0,
      );
      expect('\n'.allMatches(entry), hasLength(2));
    });

    test('the folders with the playlists are only for their owner', () {
      for (final name in ['db', 'cache']) {
        final mode = Directory('${home.dir.path}/$name').statSync().mode;
        expect(mode & 0x3f, 0, reason: name);
      }
    }, testOn: 'linux');
  });

  test('a very long list does not stop who is watching', () async {
    const n = 40000;
    final home = await Home.start();
    await home.add(
      'big',
      [
        for (var i = 0; i < n; i++)
          channel('Channel $i', group: 'Group ${i % 400}'),
      ].join(),
    );
    await until(() async {
      final groups = await home.api('GET', 'groups') as List;
      return groups.length == 400;
    }, 'library ready');

    /// The time [path] takes and the longest one in which the server did nothing
    /// else: a channel being watched stays still for just as long.
    Future<(Duration, Duration, List<int>)> during(String path) async {
      final all = Stopwatch()..start(), last = Stopwatch()..start();
      var longest = Duration.zero;
      final timer = Timer.periodic(const Duration(milliseconds: 5), (_) {
        if (last.elapsed > longest) longest = last.elapsed;
        last.reset();
      });
      final req = await home.client.getUrl(
        Uri.parse('http://127.0.0.1:${home.server.port}$path'),
      );
      req.headers.set('authorization', 'Bearer $admin');
      final res = await req.close();
      final out = BytesBuilder(copy: false);
      await res.forEach(out.add);
      expect(res.statusCode, 200);
      timer.cancel();
      return (all.elapsed, longest, out.takeBytes());
    }

    for (final (path, count) in [
      ('/tv/channels', '"kind"'),
      ('/v1/channels?guide=0', '"relayed"'),
      ('/playlist.m3u', '#EXTINF'),
    ]) {
      await during(path); // the first time the code is not compiled yet
      final (time, still, bytes) = await during(path);
      expect(count.allMatches(utf8.decode(bytes)), hasLength(n), reason: path);
      expect(still, lessThan(time ~/ 3), reason: '$path: $still of $time');
    }
    // Several devices together share the work.
    final (alone, _, _) = await during('/tv/channels');
    final w = Stopwatch()..start();
    final five = await Future.wait([
      for (var i = 0; i < 5; i++) during('/tv/channels'),
    ]);
    expect(w.elapsed, lessThan(alone * 3));
    expect({for (final (_, _, b) in five) b.length}, hasLength(1));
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
