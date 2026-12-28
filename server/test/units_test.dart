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

  test('TV: un codice vale una volta sola e scade', () async {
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
}
