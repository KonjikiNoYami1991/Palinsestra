// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra/src/library_controller.dart';

import 'helpers.dart';

/// One playlist's server accepts the connection and never answers: everything
/// else goes on working.
void main() {
  String m3u(List<String> names) => [
    '#EXTM3U',
    for (final n in names) '#EXTINF:-1 group-title="G",$n\nhttp://f.example/$n',
    '',
  ].join('\n');

  Future<({LibraryController lib, String child, String file, Directory dir})>
  open() async {
    final t = await testBackend();
    final lib = LibraryController(t.backend);
    final a = File('${t.dir.path}/a.m3u')
      ..writeAsStringSync(m3u(['A1', 'A2', 'A3', 'A4']));
    final file = await lib.addSource(name: 'Alfa', location: a.path);
    await lib.createDerived(name: 'Mia', parents: [ParentLink(file)]);
    // A server that accepts and stays silent.
    final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final arrived = Completer<void>();
    final open = <Socket>[];
    silent.listen((s) {
      open.add(s);
      s.listen((_) {
        if (!arrived.isCompleted) arrived.complete();
      }, onError: (Object _) {});
    });
    addTearDown(() async {
      for (final s in open) {
        s.destroy();
      }
      await silent.close();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    unawaited(
      lib
          .addSource(
            name: 'Muta',
            location: 'http://127.0.0.1:${silent.port}/lista.m3u',
          )
          .catchError((Object _) => ''),
    );
    await arrived.future;
    return (lib: lib, child: lib.family.keys.single, file: file, dir: t.dir);
  }

  const patience = Duration(seconds: 5);

  test('an edit in the editor comes back at once', () async {
    final s = await open();
    await s.lib.editDerived(s.child, 'x', _removeFirst()).timeout(patience);
  });

  test('another playlist can be added', () async {
    final s = await open();
    final b = File('${s.dir.path}/b.m3u')..writeAsStringSync(m3u(['B1']));
    await s.lib.addSource(name: 'Beta', location: b.path).timeout(patience);
  });

  test('a playlist can be deleted', () async {
    final s = await open();
    await s.lib.removeSource(s.file).timeout(patience);
  });

  test('a playlist can be turned off', () async {
    final s = await open();
    final a = s.lib.sources.firstWhere((x) => x.id == s.file);
    await s.lib.editSource(a.copyWith(enabled: false)).timeout(patience);
  });
}

void Function(DerivedState) _removeFirst() =>
    (s) => s.removeEntries({0});
