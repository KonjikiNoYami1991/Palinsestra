// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('renamed'));
  tearDown(() => tmp.deleteSync(recursive: true));

  File at(String name) => File('${tmp.path}/$name');
  File open() => renamedFile(at('new.db').path, at('old.db').path);

  test('moves the previous file with the SQLite files', () {
    at('old.db').writeAsStringSync('dati');
    at('old.db-wal').writeAsStringSync('ultime');
    expect(open().path, at('new.db').path);
    expect(at('new.db').readAsStringSync(), 'dati');
    expect(at('new.db-wal').readAsStringSync(), 'ultime');
    expect(at('old.db').existsSync(), isFalse);
  });

  test('picks up a rename interrupted halfway', () {
    at('old.db').writeAsStringSync('dati');
    at('new.db-wal').writeAsStringSync('ultime');
    open();
    expect(at('new.db').readAsStringSync(), 'dati');
    expect(at('new.db-wal').readAsStringSync(), 'ultime');
  });

  test('touches nothing if the new file already exists', () {
    at('old.db').writeAsStringSync('vecchi');
    at('new.db').writeAsStringSync('nuovi');
    expect(open().readAsStringSync(), 'nuovi');
    expect(at('old.db').readAsStringSync(), 'vecchi');
  });
}
