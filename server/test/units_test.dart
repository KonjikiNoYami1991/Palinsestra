// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:palinsestra_server/src/youtube.dart';
import 'package:palinsestra_server/palinsestra_server.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('palinsestra-srv'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('updates', () {
    const sha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    ServerUpdates updates(
      Future<Object?> Function(Uri) fetch, {
      String kind = 'linux',
      bool prepared = true,
      bool build = false,
    }) {
      File('${tmp.path}/install.json').writeAsStringSync(
        jsonEncode({
          'commit': sha,
          'date': '2026-12-30T10:00:00+01:00',
          'kind': kind,
          'command': 'sudo /root/Palinsestra/install/server-linux.sh --update',
          if (build) 'source': 'build' else 'version': '0.10.1',
        }),
      );
      final job = Directory('${tmp.path}/job');
      if (prepared) job.createSync();
      return ServerUpdates(
        install: ServerInstall.read(File('${tmp.path}/install.json')),
        request: File('${tmp.path}/update-request'),
        jobDir: job,
        hours: () => 6,
        log: (_) {},
        fetch: fetch,
      );
    }

    Map<String, Object?> commit(String id, String title, String date) => {
      'sha': id,
      'commit': {
        'message': '$title\n\nDettagli',
        'committer': {'date': date},
      },
    };

    test('install.json missing or damaged: unknown version', () {
      final file = File('${tmp.path}/x.json');
      expect(ServerInstall.read(file), isNull);
      file.writeAsStringSync('{"commit": "--x", "date": "ieri", "kind": "x"}');
      expect(ServerInstall.read(file), isNull);
    });

    test(
      'whoever builds follows main, only for what concerns the server',
      () async {
        final asked = <Uri>[];
        var news = false;
        final u = updates((uri) async {
          asked.add(uri);
          final part = uri.queryParameters['path'];
          return [
            // The installed version may go back: it does not count.
            if (part == 'server')
              commit(sha, 'Installata', '2026-12-30T09:00:00Z'),
            if (news && part == 'server')
              commit('b' * 40, 'Pagina nuova', '2026-12-31T08:00:00Z'),
            // The same commit touches two parts: it is counted once.
            if (news && (part == 'packages' || part == 'vpn'))
              commit('c' * 40, 'Correzione', '2026-12-31T09:00:00Z'),
          ];
        }, build: true);
        await u.check();
        expect(u.stage, 'current');
        expect(
          asked.map((a) => a.queryParameters['path']),
          ServerUpdates.parts,
        );
        expect(
          asked.first.queryParameters['since'],
          '2026-12-30T09:00:01.000Z',
        );
        news = true;
        await u.check();
        expect(u.stage, 'available');
        expect(u.changes, ['Correzione', 'Pagina nuova']);
        expect(u.toJson()['commit'], 'aaaaaaa');
      },
    );

    test('otherwise only a newer release with a server counts', () async {
      var date = '2026-12-30T09:00:00Z';
      var assets = <Object?>[
        {'name': ServerUpdates.package},
      ];
      final asked = <Uri>[];
      final u = updates((uri) async {
        asked.add(uri);
        if (uri.path.endsWith('/releases/latest')) {
          return {'tag_name': 'v0.11.0', 'created_at': date, 'assets': assets};
        }
        return [
          if (uri.queryParameters['path'] == 'server')
            commit('b' * 40, 'Pagina nuova', '2026-12-31T08:00:00Z'),
        ];
      });
      // The release installed here.
      await u.check();
      expect(u.stage, 'current');
      expect(asked, hasLength(1));
      date = '2026-12-31T10:00:00Z';
      await u.check();
      expect(u.stage, 'available');
      expect(u.newVersion, '0.11.0');
      expect(u.changes, ['Pagina nuova']);
      expect(asked.last.queryParameters['sha'], 'v0.11.0');
      expect(u.toJson()['version'], '0.10.1');
      // A release with only the apps.
      assets = [
        {'name': 'palinsestra-macos.zip'},
      ];
      await u.check();
      expect(u.stage, 'current');
      expect(u.newVersion, isNull);
    });

    test(
      'without network: silent on its own, a message if asked for',
      () async {
        final u = updates((_) async => throw const SocketException('giù'));
        await u.check(quiet: true);
        expect(u.stage, 'unknown');
        await u.check();
        expect(u.stage, 'failed');
        expect(u.problem, contains('internet'));
      },
    );

    test('the button is there only where systemd has been prepared', () {
      expect(updates((_) async => []).canRun, isTrue);
      expect(updates((_) async => [], kind: 'docker').canRun, isFalse);
      Directory('${tmp.path}/job').deleteSync();
      expect(updates((_) async => [], prepared: false).canRun, isFalse);
    });

    test('the request is an empty file; the script reports the steps', () {
      final u = updates((_) async => []);
      expect(u.job, isNull);
      u.ask();
      expect(File('${tmp.path}/update-request').readAsStringSync(), isEmpty);
      expect(u.job, {'step': 'asked'});
      expect(u.running, isTrue);
      // systemd picks up the request and the script begins.
      File('${tmp.path}/update-request').deleteSync();
      File('${tmp.path}/job/state').writeAsStringSync('build');
      expect(u.job!['step'], 'build');
      File('${tmp.path}/job/state').writeAsStringSync('failed');
      File('${tmp.path}/job/log.txt')
          .writeAsStringSync('  Compilo…\n\n✗ Spazio finito\n');
      expect(u.job!['error'], 'Spazio finito');
      expect(u.running, isFalse);
    });

    test('a request nobody picks up does not stay there', () {
      final u = updates((_) async => []);
      final request = File('${tmp.path}/update-request')
        ..writeAsStringSync('')
        ..setLastModifiedSync(
          DateTime.now().subtract(const Duration(minutes: 2)),
        );
      expect(u.job, {'step': 'ignored'});
      expect(request.existsSync(), isFalse);
    });
  });

  test('YouTube: from the user name to the channel, asked once', () async {
    final http = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => http.close(force: true));
    var asked = 0;
    http.listen((r) {
      asked++;
      if (r.uri.queryParameters['user'] == 'Prova') {
        r.response.write(
          '<feed><yt:channelId>abcdefghijklmnopqrstuv</yt:channelId>'
          '<title>La Prova / The Test</title></feed>',
        );
      } else {
        r.response.statusCode = 404;
      }
      r.response.close();
    });
    final users = YoutubeUsers(
      feed: Uri.parse('http://127.0.0.1:${http.port}'),
    );
    for (var i = 0; i < 2; i++) {
      expect(await users.channelOf('Prova'), 'UCabcdefghijklmnopqrstuv');
    }
    expect(asked, 1);
    expect(await users.channelOf('altro'), isNull);
    // `@name` and `/c/<name>`: only if the channel found is called like that.
    expect(await users.channelNamed('Prova', 'Uno'), isNull);
    expect(await users.channelNamed('Prova', 'La prova'), startsWith('UC'));
    expect(
      YoutubeChannel.sameChannel('FRANCE 24 English', ['france24']),
      false,
    );
    expect(YoutubeChannel.sameChannel('FRANCE 24', ['france24']), true);
    expect(YoutubeUsers.name.hasMatch('a/b?c'), isFalse);
  });

  group('conversion for browsers', () {
    String probe(List<Map<String, Object?>> streams) => jsonEncode({
      'streams': [
        for (final (i, s) in streams.indexed) {'index': i, ...s},
      ],
      'format': {'duration': '60.5'},
    });
    ConversionPlan plan(
      String video,
      String audio, [
      Set<String> caps = const {},
      String pixels = 'yuv420p',
    ]) => ConversionPlan.of(
      Converter.readFacts(
        probe([
          {'codec_type': 'video', 'codec_name': video, 'pix_fmt': pixels},
          {'codec_type': 'audio', 'codec_name': audio},
        ]),
        live: false,
      )!,
      caps,
    );

    test('only what the browser cannot read is converted', () {
      (bool, bool) copies(ConversionPlan p) => (p.copyVideo, p.copyAudio);
      expect(copies(plan('h264', 'aac')), (true, true));
      expect(copies(plan('h264', 'ac3')), (true, false));
      expect(copies(plan('mpeg2video', 'mp2')), (false, false));
      expect(copies(plan('hevc', 'aac')), (false, true));
      expect(copies(plan('hevc', 'eac3', {'hevc', 'eac3'})), (true, true));
      expect(copies(plan('h264', 'aac', {}, 'yuv420p10le')), (false, true));
      // The copied video never goes through the encoder.
      final args = plan(
        'h264',
        'ac3',
      ).arguments(input: 'http://x/', folder: '/tmp/x', live: false, at: 30);
      expect(args, isNot(contains('libx264')));
      expect(args.indexOf('-ss'), lessThan(args.indexOf('-i')));
    });

    test('the same picture in several sizes: the best one up to Full HD', () {
      final facts = Converter.readFacts(
        probe([
          for (final h in [360, 1080, 2160, 720])
            {'codec_type': 'video', 'codec_name': 'h264', 'height': h},
        ]),
        live: true,
      )!;
      expect(ConversionPlan.of(facts, {}).video!.height, 360);
      expect(ConversionPlan.of(facts, {}, best: true).video!.height, 1080);
    });

    test('ffprobe: covers ignored, broken responses refused', () {
      final f = Converter.readFacts(
        probe([
          {
            'codec_type': 'video',
            'codec_name': 'mjpeg',
            'disposition': {'attached_pic': 1},
          },
          {
            'codec_type': 'audio',
            'codec_name': 'mp3',
            'tags': {'language': 'ita'},
          },
        ]),
        live: false,
      )!;
      expect(f.tracks.single.language, 'ita');
      expect(f.seconds, 60.5);
      expect(Converter.readFacts('', live: true), isNull);
      expect(Converter.readFacts(probe([]), live: true), isNull);
    });

    test('without ffmpeg, the source that is down is the reason', () async {
      final http = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => http.close(force: true));
      http.listen((r) {
        if (r.uri.path == '/giu') {
          r.response
            ..statusCode = 502
            ..write(jsonEncode({'error': 'stream', 'message': 'Spento'}));
        }
        r.response.close();
      });
      final converter = Converter(
        folder: Directory('${tmp.path}/web'),
        local: (path) => Uri.parse('http://127.0.0.1:${http.port}$path'),
        maxVideo: () => 1,
        log: (_) {},
        ffprobe: '${tmp.path}/none',
        ffmpeg: '${tmp.path}/none',
      );
      addTearDown(converter.close);
      Future<String> why(String path) async {
        try {
          await converter.open(path, live: true);
        } on ConversionException catch (e) {
          return e.code;
        }
        return '';
      }

      expect(await why('/giu'), 'stream');
      expect(await why('/su'), 'missing');
    });

    test('a single conversion per channel, with its limit', () async {
      final http = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => http.close(force: true));
      http.listen((r) async {
        r.response.headers.contentType = ContentType('video', 'mp2t');
        r.response.add(List.filled(188, 0));
        await r.response.flush();
      });
      String script(String name, String body) {
        final f = File('${tmp.path}/$name')
          ..writeAsStringSync('#!/bin/sh\n$body\n');
        Process.runSync('chmod', ['+x', f.path]);
        return f.path;
      }

      final answer = probe([
        {'codec_type': 'video', 'codec_name': 'mpeg2video'},
        {'codec_type': 'audio', 'codec_name': 'mp2'},
      ]);
      final folder = Directory('${tmp.path}/web');
      final converter = Converter(
        folder: folder,
        local: (path) => Uri.parse('http://127.0.0.1:${http.port}/$path'),
        maxVideo: () => 1,
        log: (_) {},
        ffprobe: script('ffprobe', "echo '$answer'"),
        // The last argument is the index to write.
        ffmpeg: script(
          'ffmpeg',
          r'for a; do f=$a; done; case $f in */index.m3u8) '
              r'echo "#EXTM3U" > "$f"; exec sleep 30;; esac',
        ),
      );
      addTearDown(converter.close);
      final a = await converter.open('stream/uno', live: true);
      final b = await converter.open('stream/uno', live: true);
      expect(b['key'], a['key']);
      expect((converter.active, converter.heavy), (1, 1));
      final key = a['key']! as String;
      final index = await converter.read(key, 'index.m3u8');
      expect(utf8.decode(index!.bytes), contains('#EXTM3U'));
      expect(await converter.read(key, '../ffmpeg'), isNull);
      expect(await converter.read('boh', 'index.m3u8'), isNull);
      await expectLater(
        converter.open('stream/due', live: true),
        throwsA(
          isA<ConversionException>().having((e) => e.code, 'code', 'busy'),
        ),
      );
      converter
        ..leave(key)
        ..leave(key);
      for (var i = 0; i < 100 && converter.active > 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(converter.active, 0);
    }, skip: Platform.isWindows ? 'script di shell' : false);
  });

  group('access', () {
    test('token: created once, private, with two levels', () {
      final file = File('${tmp.path}/server-token');
      final a = AccessTokens.load(null, file);
      final b = AccessTokens.load(null, file);
      expect(b.admin, a.admin);
      expect(b.player, a.player);
      expect(a.levelOf(a.admin), AccessLevel.admin);
      expect(a.levelOf(a.player), AccessLevel.player);
      expect(a.levelOf('${a.admin}x'), AccessLevel.none);
      expect(a.levelOf(null), AccessLevel.none);
      if (!Platform.isWindows) {
        expect(file.statSync().mode & 0x1ff, 0x180); // rw-------
      }
      expect(() => AccessTokens('corto'), throwsFormatException);
    });

    test('local network', () {
      bool local(String a) => isLocalNetwork(InternetAddress(a));
      for (final a in [
        '127.0.0.1',
        '10.1.2.3',
        '172.17.0.1',
        '192.168.1.20',
        '100.100.1.1',
        '::1',
        'fd00::1',
        'fe80::1',
        '::ffff:192.168.1.2',
      ]) {
        expect(local(a), isTrue, reason: a);
      }
      for (final a in [
        '8.8.8.8',
        '172.32.0.1',
        '100.128.0.1',
        '2001:4860:4860::8888',
        '::ffff:8.8.8.8',
      ]) {
        expect(local(a), isFalse, reason: a);
      }
    });
  });

  test('configuration: defaults and clear errors', () {
    final c = ServerConfig.fromEnvironment({
      'PALINSESTRA_DATA_DIR': '/data',
      'PALINSESTRA_PUBLIC_URL': 'https://tv.example/',
      'PALINSESTRA_BACKUP_HOURS': '0',
    });
    expect(c.port, ServerConfig.defaultPort);
    expect(c.publicUrl, 'https://tv.example');
    expect(c.playlistDir, '/data/playlists');
    expect(c.backupEvery, Duration.zero);
    expect(c.allowRemote, isFalse);
    expect(
      () => ServerConfig.fromEnvironment({'PALINSESTRA_PORT': 'x'}),
      throwsFormatException,
    );
    expect(
      () => ServerConfig.fromEnvironment({'PALINSESTRA_PUBLIC_URL': 'tv'}),
      throwsFormatException,
    );
  });

  test('TV: a code is valid only once and expires', () async {
    final p = TvPairing(lifetime: const Duration(milliseconds: 50));
    final a = p.begin();
    expect(p.collect(a.key), (token: null, control: null));
    expect(p.approve(a.code, 't'), isTrue);
    expect(p.approve(a.code, 'altro'), isFalse);
    expect(p.collect(a.key), (token: 't', control: null));
    expect(p.collect(a.key), isNull);
    final b = p.begin();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(p.approve(b.code, 't'), isFalse);
    for (var i = 0; i < 50; i++) {
      p.begin();
    }
  });

  group('credentials', () {
    const secret = SourceCredentials(username: 'u', password: 'p');

    test(
      'they are written to the file, private, without losing the others',
      () async {
        final path = '${tmp.path}/secrets/c.json';
        File(path)
          ..createSync(recursive: true)
          ..writeAsStringSync('{"altra":{"token":"t"}}');
        final v = ServerVault(path);
        await Future.wait([v.write('a', secret), v.write('b', secret)]);
        expect((await v.read('a'))!.password, 'p');
        expect((await v.read('altra'))!.token, 't');
        await v.delete('a');
        final saved = jsonDecode(File(path).readAsStringSync()) as Map;
        expect(saved.keys, unorderedEquals(['altra', 'b']));
        if (!Platform.isWindows) {
          expect(File(path).statSync().mode & 0x1ff, 0x180);
        }
      },
    );

    test('without a file: guides in memory, playlists refused', () async {
      final v = ServerVault(null);
      await v.write('epg:playlist:a', secret);
      expect((await v.read('epg:playlist:a'))!.username, 'u');
      await expectLater(
        v.write('a', secret),
        throwsA(isA<VaultReadOnlyException>()),
      );
      await v.delete('a'); // it must not fail
    });
  });
}
