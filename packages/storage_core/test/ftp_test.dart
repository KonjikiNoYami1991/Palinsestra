// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

/// Minimal FTP server: a single file, commands noted down.
class _Server {
  _Server(this.control);
  final ServerSocket control;
  final commands = <String>[];
  bool half = false;
  bool old = false;

  static const content = '#EXTM3U\n#EXTINF:-1,Uno\nhttp://x/1\n';

  static Future<_Server> start() async {
    final s = _Server(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0));
    s.control.listen(s._serve);
    return s;
  }

  Uri url(String path) => Uri.parse('ftp://127.0.0.1:${control.port}$path');

  void _serve(Socket c) {
    void say(String line) => c.add(utf8.encode('$line\r\n'));
    late ServerSocket data;
    Future<int> listen() async {
      data = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      return data.port;
    }

    say('220-Benvenuto\r\n220 davvero');
    c
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) async {
          commands.add(line);
          final [verb, ...rest] = line.split(' ');
          final arg = rest.join(' ');
          switch (verb) {
            case 'USER':
              say('331 password');
            case 'PASS':
              say(arg == 'p:w' ? '230 ok' : '530 no');
            case 'TYPE':
              say('200 ok');
            case 'MDTM':
              say('213 20260101120000');
            case 'SIZE':
              say('213 ${content.length}');
            case 'EPSV':
              say(old ? '500 mai sentito' : '229 ok (|||${await listen()}|)');
            case 'PASV':
              // Internal address, to be ignored.
              final p = await listen();
              say('227 ok (10,9,8,7,${p ~/ 256},${p % 256})');
            case 'RETR' when arg != 'liste/casa mia.m3u':
              say('550 non c\'è');
            case 'RETR':
              say('150 arriva');
              final d = await data.first;
              d.add(utf8.encode(half ? content.substring(5) : content));
              await d.close();
              say('226 fatto');
            case 'QUIT':
              await c.close();
          }
        }, onError: (_) {});
  }

  Future<void> close() async {
    await control.close();
  }
}

void main() {
  late _Server server;
  setUp(() async => server = await _Server.start());
  tearDown(() => server.close());

  final login = {
    'authorization': 'Basic ${base64.encode(utf8.encode('tizio:p:w'))}',
  };
  const path = '/liste/casa%20mia.m3u';

  test('downloads, then does not download again if unchanged', () async {
    final first = await ftpGet(server.url(path), headers: login);
    expect(await utf8.decodeStream(first.body!), _Server.content);
    expect(server.commands.take(2), ['USER tizio', 'PASS p:w']);
    final again = await ftpGet(
      server.url(path),
      headers: login,
      knownTag: first.tag,
    );
    expect(again.body, isNull);
    expect(server.commands.where((c) => c.startsWith('RETR')), hasLength(1));
  });

  test('old server: PASV, without trusting its address', () async {
    server.old = true;
    final f = await ftpGet(server.url(path), headers: login);
    expect(await utf8.decodeStream(f.body!), _Server.content);
  });

  test('errors explained, without credentials; half a file refused', () async {
    Matcher says(String text) => throwsA(
      isA<FtpException>().having((e) => '$e', 'testo', contains(text)),
    );
    await expectLater(ftpGet(server.url(path)), says('non accettati'));
    await expectLater(
      ftpGet(server.url('/altro.m3u'), headers: login),
      says('non trovato'),
    );
    await expectLater(ftpGet(server.url('/liste/')), says('nome del file'));
    // A line break in the name would be a second command.
    await expectLater(
      ftpGet(server.url('/a%0D%0ADELE%20b'), headers: login),
      says('non ammessi'),
    );
    expect(server.commands.where((c) => c.startsWith('DELE')), isEmpty);
    await expectLater(
      ftpGet(
        server.url(path).replace(scheme: 'ftps'),
        headers: login,
        timeout: const Duration(seconds: 1),
      ),
      throwsA(anything),
    );
    server.half = true;
    final f = await ftpGet(server.url(path), headers: login);
    await expectLater(f.body!.drain<void>(), says('a metà'));
  });
}
