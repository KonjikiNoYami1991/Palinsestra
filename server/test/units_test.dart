// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:palinsestra_server/palinsestra_server.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('palinsestra-srv'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('accesso', () {
    test('token: creato una volta, privato, con due livelli', () {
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

    test('rete locale', () {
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

  test('configurazione: predefiniti ed errori chiari', () {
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

  group('credenziali', () {
    const secret = SourceCredentials(username: 'u', password: 'p');

    test('si scrivono nel file, private, senza perdere le altre', () async {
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
    });

    test('senza file: guide in memoria, playlist rifiutate', () async {
      final v = ServerVault(null);
      await v.write('epg:playlist:a', secret);
      expect((await v.read('epg:playlist:a'))!.username, 'u');
      await expectLater(
        v.write('a', secret),
        throwsA(isA<VaultReadOnlyException>()),
      );
      await v.delete('a'); // non deve fallire
    });
  });

  group('HLS', () {
    final base = Uri.parse('http://h/live/index.m3u8');
    String link(Uri u) => 'X<$u>';

    test('riscrive righe e URI, il resto resta identico', () {
      const text =
          '#EXTM3U\r\n#EXT-X-NUOVO:a=1\r\n'
          '#EXT-X-KEY:METHOD=AES-128,URI="k.bin",IV=0x1\r\n'
          '#EXTINF:4,\r\nseg 1.ts\r\n# commento URI="x"\r\n/abs.ts?a=1\r\n';
      expect(
        rewriteHls(text, base, link),
        '#EXTM3U\r\n#EXT-X-NUOVO:a=1\r\n'
        '#EXT-X-KEY:METHOD=AES-128,URI="X<http://h/live/k.bin>",IV=0x1\r\n'
        '#EXTINF:4,\r\nX<http://h/live/seg%201.ts>\r\n'
        '# commento URI="x"\r\nX<http://h/abs.ts?a=1>\r\n',
      );
    });

    test('non tocca chiavi non http', () {
      const text = '#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://k"\n';
      expect(rewriteHls(text, base, link), text);
    });

    test('riconosce le playlist', () {
      expect(looksLikePlaylist(utf8.encode('\ufeff#extm3u\n')), isTrue);
      expect(looksLikePlaylist([0x47, 0x40, 0]), isFalse);
    });
  });

  test('registrazioni HLS: variante migliore con audio, formati rifiutati', () {
    expect(
      bestVariant(
        '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",URI="a.m3u8"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=900,AUDIO="a"\nsenza.m3u8\n'
        '#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=999,BANDWIDTH=100\nbassa.m3u8\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=500\nalta.m3u8\n',
      ),
      'alta.m3u8',
    );
    final p = MediaPlaylist.parse(
      '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-MEDIA-SEQUENCE:7\n'
      '#EXT-X-MAP:URI="i.mp4"\n#EXTINF:4,\na.m4s\n#EXT-X-ENDLIST\n',
    );
    expect((p.first, p.target, p.ended, p.unsupported), (7, 4, true, null));
    expect(p.segments.single, (uri: 'a.m4s', map: 'i.mp4'));
    expect(
      MediaPlaylist.parse('#EXT-X-KEY:METHOD=AES-128,URI="k"\n').unsupported,
      contains('cifrato'),
    );
  });

  test('nomi dei file: data, ora con millesimi, canale e trasmissione', () {
    expect(
      recordingBaseName(
        DateTime(2026, 12, 2, 20, 30, 5, 7),
        'Rai 1',
        'Telegiornale',
      ),
      '2026.12.02-20.30.05.007-Rai 1-Telegiornale',
    );
  });

  test('nomi dei file validi ovunque', () {
    expect(safeFileName('C\'è: "Posta" per te?'), "C'è 'Posta' per te");
    expect(safeFileName('Sport 24/7 | <HD>...'), 'Sport 24 7 HD');
    expect(safeFileName(' ?*. '), Recorder.untitled);
    final long = safeFileName('è' * 100, maxBytes: 75);
    expect(utf8.encode(long).length, 74);
  });

  test('spazio libero letto dal sistema', () async {
    expect(await freeSpace(tmp.path), greaterThan(0));
    expect(await freeSpace('${tmp.path}/manca'), isNull);
  }, testOn: '!windows');

  test('XML: caratteri speciali e vietati, orari in UTC', () {
    expect(xmlEscape('a<b & "c"\u0001'), 'a&lt;b &amp; &quot;c&quot;');
    expect(
      xmltvTime(DateTime.utc(2026, 12, 22, 18, 5)),
      '20261222180500 +0000',
    );
  });
}
