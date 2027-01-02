// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';
import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

const mounts = '''
overlay / overlay rw,relatime 0 0
/dev/sda1 /data ext4 rw,relatime 0 0
nas:/export/tv /data/db nfs4 rw,relatime 0 0
//nas/share /mnt/smb\\040share cifs rw 0 0
grpcfuse /host fuse.grpcfuse rw 0 0
/dev/sdb1 /data/db/locale xfs rw 0 0
''';

/// A file that another program holds: for [times] it cannot be read.
class _Held implements File {
  _Held(this._file, this.times);
  final File _file;
  int times;

  @override
  String get path => _file.path;
  @override
  Future<bool> exists() => _file.exists();
  @override
  Future<Uint8List> readAsBytes() async => times-- > 0
      ? throw FileSystemException('sharing violation', path)
      : _file.readAsBytes();
  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('small JSON files', () {
    late Directory dir;
    late File file;
    final said = <String>[];
    setUp(() {
      dir = Directory.systemTemp.createTempSync('data-file');
      file = File('${dir.path}/x.json');
      said.clear();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Future<({Map<Object?, Object?>? data, File? file, bool lost})> read(
      File f,
    ) => readDataFile(
      f,
      (json) => json! as Map<Object?, Object?>,
      name: 'Prova',
      redo: 'Rifallo',
      log: said.add,
    );

    test('missing or good: nothing to say', () async {
      expect(await read(file), (data: null, file: file, lost: false));
      file.writeAsStringSync('{"a": 1}');
      expect((await read(file)).data, {'a': 1});
      expect(said, isEmpty);
    });

    test('damaged, or with something else inside: set aside', () async {
      for (final text in ['{"a": ', '[1]', '', '\u0000\u0000']) {
        file.writeAsStringSync(text);
        expect(await read(file), (data: null, file: file, lost: true));
        expect(File('${file.path}.rotto').readAsStringSync(), text);
        expect(file.existsSync(), isFalse);
      }
      expect(said, hasLength(4));
      expect(said.first, contains('${file.path}.rotto'));
    });

    test('held by another program: waited for, then never written', () async {
      file.writeAsStringSync('{"a": 1}');
      expect((await read(_Held(file, 2))).data, {'a': 1});
      expect(said, isEmpty);
      final held = await read(_Held(file, 99));
      expect(held, (data: null, file: null, lost: true));
      expect(said.single, startsWith('Prova'));
      expect(file.readAsStringSync(), '{"a": 1}');
    });
  });

  group('file names', () {
    test('forbidden characters replaced, never an error', () {
      expect(safeFileName('C\'è: "Posta" per te?'), "C'è 'Posta' per te");
      expect(safeFileName('Sport 24/7 | <HD>...'), 'Sport 24 7 HD');
      expect(safeFileName('a\u0000b\tc\u202e'), 'a b c');
      expect(safeFileName(' ?*. ', fallback: 'x'), 'x');
      expect(utf8.encode(safeFileName('è' * 100, maxBytes: 75)).length, 74);
      for (final bad in ['CON', 'nul.m3u', 'Com1', 'LPT².txt', 'aux .x']) {
        expect(safeFileName(bad), '_$bad');
      }
      expect(safeFileName('Console'), 'Console');
    });

    test('never over an existing file, case included', () {
      final dir = Directory.systemTemp.createTempSync('palinsestra-nomi');
      addTearDown(() => dir.deleteSync(recursive: true));
      String next(String base) =>
          createFreeFile('${dir.path}/x', base, 'ts').uri.pathSegments.last;
      expect(next('Rai 1'), 'Rai 1.ts');
      expect(next('RAI 1'), 'RAI 1 (2).ts');
      expect(next('Rai 1'), 'Rai 1 (3).ts');
    });
  });

  group('DataDir', () {
    test('environment variables (Docker bind mount)', () {
      final d = DataDir.resolve(
        environment: {'PALINSESTRA_DATA_DIR': '/data'},
        os: 'linux',
      );
      expect(d.root, '/data');
      expect(d.databases, '/data/db');
      expect(d.cache, '/data/cache');
      expect(d.databasePath('epg.db'), '/data/db/epg.db');
    });

    test('every folder moves on its own; explicit beats environment', () {
      final d = DataDir.resolve(
        root: '/opt/p',
        environment: {
          'PALINSESTRA_DATA_DIR': '/data',
          'PALINSESTRA_DB_DIR': '/fast/db ',
          'PALINSESTRA_CACHE_DIR': '',
        },
        os: 'linux',
      );
      expect(d.root, '/opt/p');
      expect(d.databases, '/fast/db');
      expect(d.cache, '/opt/p/cache');
    });

    test('defaults per system', () {
      expect(
        DataDir.platformDefault({'HOME': '/home/u'}, 'linux'),
        '/home/u/.local/share/palinsestra',
      );
      expect(
        DataDir.platformDefault({
          'HOME': '/home/u',
          'XDG_DATA_HOME': '/x',
        }, 'linux'),
        '/x/palinsestra',
      );
      expect(
        DataDir.platformDefault({'HOME': '/Users/u'}, 'macos'),
        '/Users/u/Library/Application Support/Palinsestra',
      );
      expect(
        DataDir.platformDefault({
          'APPDATA': r'C:\Users\u\AppData\Roaming',
        }, 'windows'),
        r'C:\Users\u\AppData\Roaming\Palinsestra',
      );
      expect(
        () => DataDir.platformDefault({}, 'android'),
        throwsUnsupportedError,
      );
    });

    test('ensure creates the folders', () {
      final tmp = Directory.systemTemp.createTempSync('datadir');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final d = DataDir.resolve(
        environment: {'PALINSESTRA_DATA_DIR': '${tmp.path}/dati'},
      )..ensure();
      expect(Directory(d.databases).existsSync(), isTrue);
      expect(Directory(d.cache).existsSync(), isTrue);
    });
  });

  group('filesystem', () {
    test('most specific mount point', () {
      String? fs(String p) => filesystemTypeOf(p, mountsTable: mounts);
      expect(fs('/data/epg.db'), 'ext4');
      expect(fs('/data/db/epg.db'), 'nfs4');
      expect(fs('/data/dbx/a.db'), 'ext4'); // it is not inside /data/db
      expect(fs('/data/db/locale/a.db'), 'xfs');
      expect(fs('/mnt/smb share/a.db'), 'cifs'); // \040 = space
      expect(fs('/data/../host/a.db'), 'fuse.grpcfuse');
      expect(fs('/tmp/a.db'), 'overlay');
    });

    test('which filesystems are at risk for WAL', () {
      for (final t in [
        'nfs4',
        'CIFS',
        'smb3',
        '9p',
        'virtiofs',
        'fuse.sshfs',
        'fuse.grpcfuse',
        'drvfs',
      ]) {
        expect(isUnsafeForWal(t), isTrue, reason: t);
      }
      for (final t in [
        'ext4',
        'xfs',
        'btrfs',
        'zfs',
        'overlay',
        'tmpfs',
        'fuseblk',
        'fuse.mergerfs',
      ]) {
        expect(isUnsafeForWal(t), isFalse, reason: t);
      }
    });
  });

  group('openDatabase', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('opendb'));
    tearDown(() => tmp.deleteSync(recursive: true));

    String table(String fsType) =>
        '/dev/x / ext4 rw 0 0\n'
        'srv:/e ${tmp.path} $fsType rw 0 0\n';

    test('auto: WAL on local disk, DELETE on network; creates the folder', () {
      final local = openDatabase(
        '${tmp.path}/a/l.db',
        mountsTable: table('ext4'),
      );
      final net = openDatabase(
        '${tmp.path}/b/n.db',
        mountsTable: table('nfs4'),
      );
      addTearDown(local.close);
      addTearDown(net.close);
      expect(journalModeOf(local), 'wal');
      expect(journalModeOf(net), 'delete');
    });

    test('explicit preference and environment variable', () {
      final opts = DatabaseOptions.fromEnvironment({
        'PALINSESTRA_DB_JOURNAL': ' DELETE ',
      });
      expect(opts.journal, JournalPreference.delete);
      final db = openDatabase(
        '${tmp.path}/d.db',
        options: opts,
        mountsTable: table('ext4'),
      );
      addTearDown(db.close);
      expect(journalModeOf(db), 'delete');
      expect(
        DatabaseOptions.fromEnvironment({}).journal,
        JournalPreference.auto,
      );
      expect(
        () => DatabaseOptions.fromEnvironment({'PALINSESTRA_DB_JOURNAL': 'x'}),
        throwsArgumentError,
      );
    });

    test('the journal does not stay large after a large write', () {
      final path = '${tmp.path}/journal.db',
          options = const DatabaseOptions(journal: JournalPreference.wal);
      final db = openDatabase(path, options: options);
      addTearDown(db.close);
      db
        ..execute('CREATE TABLE t(x)')
        ..execute('PRAGMA wal_autocheckpoint = 0')
        ..execute('INSERT INTO t VALUES (zeroblob(40000000))');
      final wal = File('$path-wal');
      expect(wal.lengthSync(), greaterThan(39000000));
      // Like the guide after an import: the pages are copied by somebody else.
      openDatabase(path, options: options)
        ..execute('PRAGMA wal_checkpoint(PASSIVE)')
        ..close();
      db.execute('INSERT INTO t VALUES (1)');
      expect(wal.lengthSync(), lessThan(20000000));
    });

    test('consistent hot backup', () {
      final db = openDatabase('${tmp.path}/src.db', mountsTable: table('ext4'))
        ..execute('CREATE TABLE t(v); INSERT INTO t VALUES (1), (2);');
      addTearDown(db.close);
      final dest = '${tmp.path}/backup/copia.db';
      backupDatabase(db, dest);
      final copy = sqlite3.open(dest);
      addTearDown(copy.close);
      expect(copy.select('SELECT count(*) FROM t').first.columnAt(0), 2);
      expect(
        () => backupDatabase(db, dest),
        throwsA(isA<FileSystemException>()),
      );
    });
  });
}
