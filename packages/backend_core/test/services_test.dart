// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

/// The damages a power cut or a bad disk leaves in a file.
final damages = <String, void Function(File)>{
  'beginning overwritten': (f) => f.writeAsBytesSync([
    ...List.filled(200, 7),
    ...f.readAsBytesSync().skip(200),
  ]),
  'pages overwritten': (f) {
    final bytes = f.readAsBytesSync();
    for (var at = 8192; at < bytes.length; at += 12288) {
      bytes.fillRange(at, at + 300, 7);
    }
    f.writeAsBytesSync(bytes);
  },
  'cut short': (f) => f.writeAsBytesSync(
    f.readAsBytesSync().sublist(0, f.lengthSync() ~/ 8192 * 4096 + 100),
  ),
};

void main() {
  late Directory tmp;
  late DataDir data;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('palinsestra-test');
    data = DataDir.resolve(root: tmp.path)..ensure();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  const guide = EpgFeed(
    name: 'mine',
    kind: EpgFeedKind.url,
    location: 'http://127.0.0.1:9/g.xml',
  );
  PlaylistSource source(int i) => PlaylistSource(
    id: 's$i',
    name: 'List $i',
    kind: SourceKind.file,
    location: '/lists/$i.m3u',
  );
  File db(String name) => File(data.databasePath(name));

  test('files chosen on a phone are found again if the data moved', () async {
    const before = '/var/mobile/Containers/Data/Application/1111/Library/file';
    Directory('${data.root}/file').createSync();
    for (final name in ['mine.m3u', 'mine.xml', '7.m3u']) {
      File('${data.root}/file/$name').writeAsStringSync('x');
    }
    final first = AppServices.open(MemoryCredentialVault(), dir: data);
    first.library
      ..saveSource(
        const PlaylistSource(
          id: 'a',
          name: 'A',
          kind: SourceKind.file,
          location: '$before/mine.m3u',
        ),
      )
      ..saveSource(
        const PlaylistSource(
          id: 'b',
          name: 'B',
          kind: SourceKind.file,
          location: '$before/gone.m3u',
        ),
      )
      ..saveSource(source(7)); // a file of the user with the same name
    first.epg
      ..saveFeed(guide)
      ..saveFeed(
        const EpgFeed(
          name: 'chosen',
          kind: EpgFeedKind.file,
          location: '$before/mine.xml',
        ),
      );
    await first.close();

    final again = AppServices.open(MemoryCredentialVault(), dir: data);
    expect(
      [for (final s in again.library.sources()) s.location],
      ['${data.root}/file/mine.m3u', '$before/gone.m3u', '/lists/7.m3u'],
    );
    expect(
      {for (final f in again.epg.feeds()) f.name: f.location},
      {'mine': guide.location, 'chosen': '${data.root}/file/mine.xml'},
    );
    expect(again.library.guides, contains('${data.root}/file/mine.xml'));
    await again.close();
  });

  for (final MapEntry(key: what, value: damage) in damages.entries) {
    test('library $what: it starts again from the last copy', () async {
      final first = AppServices.open(MemoryCredentialVault(), dir: data);
      for (var i = 0; i < 40; i++) {
        first.library.saveSource(source(i));
      }
      first.library.keepSafeCopy('${db('library.db').path}.safe');
      await first.close();
      damage(db('library.db'));
      suspect(db('library.db').path);

      final again = AppServices.open(MemoryCredentialVault(), dir: data);
      expect(again.library.sources(), hasLength(40));
      expect(again.notices.single, contains('library.db'));
      expect(File('${db('library.db').path}.rotto').existsSync(), isTrue);
      await again.close();
      final last = AppServices.open(MemoryCredentialVault(), dir: data);
      expect(last.notices, isEmpty);
      await last.close();
    });

    test('guide $what: emptied, and the guides of the user stay', () async {
      final first = AppServices.open(MemoryCredentialVault(), dir: data);
      first.epg.saveFeed(guide);
      for (var i = 0; i < 200; i++) {
        first.epg.markChecked('mine');
        first.epg.saveFeed(
          EpgFeed(
            name: 'playlist:$i',
            kind: EpgFeedKind.url,
            location: 'http://127.0.0.1:9/$i.xml',
          ),
        );
      }
      first.rememberGuides();
      await first.close();
      damage(db('epg.db'));

      final again = AppServices.open(MemoryCredentialVault(), dir: data);
      try {
        again.epg.sourceInfos();
        again.epg.channels();
        if (!again.epg.sound) {
          again.heal(
            SqliteException(extendedResultCode: 11, message: 'damaged'),
          );
        }
      } on SqliteException catch (e) {
        again.heal(e);
      }
      expect(again.epg.sound, isTrue);
      expect(again.epg.feeds(), contains(guide));
      await again.close();
    });
  }

  test('a silent playlist: the guide arrives and closing is quick', () async {
    final mute = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((_) {});
    final web = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(mute.close);
    addTearDown(() => web.close(force: true));
    web.listen((req) {
      req.response.write(
        '<tv><programme start="20261217200000" channel="c">'
        '<title>T</title></programme></tv>',
      );
      req.response.close().ignore();
    });
    final first = AppServices.open(MemoryCredentialVault(), dir: data);
    first.library.saveSource(
      PlaylistSource(
        id: 'mute',
        name: 'Mute',
        kind: SourceKind.url,
        location: 'http://127.0.0.1:${mute.port}/a.m3u',
      ),
    );
    first.epg.saveFeed(
      EpgFeed(
        name: 'mine',
        kind: EpgFeedKind.url,
        location: 'http://127.0.0.1:${web.port}/g.xml',
      ),
    );
    await first.close();

    final backend = await Backend.spawn(
      _opener(tmp.path),
      credentials: MemoryCredentialVault(),
    );
    final updated = backend.epgEvents.firstWhere(
      (e) => e.updated.contains('mine'),
    );
    unawaited(backend.start().then((_) {}, onError: (_) {}));
    await updated.timeout(const Duration(seconds: 5));
    final time = Stopwatch()..start();
    await backend.close();
    expect(time.elapsed, lessThan(const Duration(seconds: 3)));
  });

  test('guides of a playlist: no old login elsewhere, no leftovers', () async {
    var header = '';
    final asked = <String, String?>{};
    final web = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => web.close(force: true));
    web.listen((req) {
      if (req.uri.path == '/a.m3u') {
        req.response.write(
          '#EXTM3U url-tvg="$header"\n#EXTINF:-1,A\nhttp://x/1\n',
        );
      } else {
        asked[req.uri.path] = req.headers.value('authorization');
        req.response.write('<tv><channel id="c"/></tv>');
      }
      req.response.close().ignore();
    });
    final at = '127.0.0.1:${web.port}';
    header = 'http://mario:segreta@$at/1.xml,http://$at/2.xml,http://$at/3.xml';
    final first = AppServices.open(MemoryCredentialVault(), dir: data);
    first.library.saveSource(
      PlaylistSource(
        id: 'p',
        name: 'P',
        kind: SourceKind.url,
        location: 'http://$at/a.m3u',
      ),
    );
    await first.close();
    final vault = MemoryCredentialVault();
    final backend = await Backend.spawn(_opener(tmp.path), credentials: vault);
    addTearDown(backend.close);
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(done(), isTrue);
    }

    await backend.start();
    await until(() => asked.length == 3);
    expect(asked['/1.xml'], startsWith('Basic '));
    expect(await vault.read('epg:playlist:p'), isNotNull);

    header = 'http://$at/other.xml';
    await backend.refreshNow();
    await until(() => asked.containsKey('/other.xml'));
    expect(asked['/other.xml'], isNull);
    expect(await vault.read('epg:playlist:p'), isNull);
    await backend.close();
    final last = AppServices.open(MemoryCredentialVault(), dir: data);
    expect([for (final f in last.epg.feeds()) f.name], ['playlist:p']);
    await last.close();
  });

  test('after an abrupt stop the library is checked, the guide is not', () async {
    await AppServices.open(MemoryCredentialVault(), dir: data).close();
    for (final name in ['library.db', 'epg.db']) {
      // Marked: whoever checks the content removes the mark.
      final raw = sqlite3.open(db(name).path)
        ..execute('CREATE TABLE filler(x)')
        ..execute(
          'WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n '
          'WHERE i < 200) INSERT INTO filler SELECT randomblob(3000) FROM n',
        );
      final page =
          raw
                  .select(
                    "SELECT rootpage FROM sqlite_schema WHERE name = 'filler'",
                  )
                  .first
                  .columnAt(0)
              as int;
      raw.close();
      // A page nobody needs for starting.
      final bytes = db(name).readAsBytesSync()
        ..fillRange((page - 1) * 4096, (page - 1) * 4096 + 300, 7);
      db(name).writeAsBytesSync(bytes);
      File('${db(name).path}-journal').writeAsBytesSync([0]);
    }
    final s = AppServices.open(MemoryCredentialVault(), dir: data);
    expect(s.notices.single, contains('library.db'));
    expect(s.epg.sound, isFalse, reason: 'left as it was, healed when read');
    await s.close();
  });

  test('without a good copy it starts empty, never fails', () async {
    final backups = Directory('${tmp.path}/backups')..createSync();
    File('${backups.path}/library-1.db').writeAsStringSync('not a database');
    db('library.db').writeAsStringSync('not a database either' * 300);
    final s = AppServices.open(
      MemoryCredentialVault(),
      dir: data,
      copies: [backups.path],
    );
    expect(s.library.sources(), isEmpty);
    expect(s.notices, hasLength(1));
    await s.close();
  });

  test('an archive of a newer version is not touched', () async {
    await AppServices.open(MemoryCredentialVault(), dir: data).close();
    final raw = sqlite3.open(db('library.db').path)
      ..execute('PRAGMA user_version = 999');
    raw.close();
    expect(
      () => AppServices.open(MemoryCredentialVault(), dir: data),
      throwsStateError,
    );
    expect(File('${db('library.db').path}.rotto').existsSync(), isFalse);
  });

  // In the Docker image the system is read-only: only the data folder can be
  // written, and with the system's temporary folder no guide ever arrived.
  test('guides are downloaded inside the data folder', () async {
    final root = Directory.systemTemp.createTempSync('palinsestra-test');
    addTearDown(() => root.deleteSync(recursive: true));
    final web = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => web.close(force: true));
    final dir = DataDir.resolve(root: root.path)..ensure();
    web.listen((r) {
      r.response
        ..write('<tv><channel id="a"><display-name>A</display-name></channel>')
        ..write('<programme channel="a" start="20270101000000 +0000" ')
        ..write('stop="20270101010000 +0000"><title>T</title></programme></tv>')
        ..close();
    });
    final left = Directory('${dir.cache}/guides/epgOld')
      ..createSync(recursive: true);
    await Process.run('touch', ['-d', '2020-01-01', left.path]);
    final services = AppServices.open(MemoryCredentialVault(), dir: dir);
    addTearDown(services.close);

    expect(left.existsSync(), isFalse, reason: 'left by an abrupt stop');
    final folder = services.epgUpdater.tempDir!;
    expect(folder.path, startsWith(dir.cache));
    await services.epgUpdater.update(
      'g',
      Uri.parse('http://127.0.0.1:${web.port}/g.xml'),
    );
    expect(services.epg.sourceInfo('g')?.importedAt, isNotNull);
    expect(folder.listSync(), isEmpty);
  }, testOn: '!windows');
}

/// On its own: it goes to another isolate, and must not take anything along.
ServicesFactory _opener(String root) =>
    (vault) => AppServices.open(vault, dir: DataDir.resolve(root: root));
