// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:palinsestra/src/ui/pick_file.dart';
import 'package:storage_core/storage_core.dart';

void main() {
  late Directory dir;
  late DataDir data;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('palinsestra_pick');
    data = DataDir(
      root: '${dir.path}/data',
      databases: '${dir.path}/data',
      cache: '${dir.path}/cache',
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('Android: the copy made by the system does not stay', () async {
    final picked = File('${data.cache}/1f2e/casa.conf')
      ..createSync(recursive: true)
      ..writeAsStringSync('PrivateKey = x');
    final other = File('${data.cache}/logos/a.png')
      ..createSync(recursive: true);
    final kept = File(await keepPicked(picked, 'casa.conf', data));
    expect(kept.path, startsWith(data.root));
    expect(kept.readAsStringSync(), 'PrivateKey = x');
    expect(picked.parent.existsSync(), isFalse);
    expect(other.existsSync(), isTrue);
  });

  test('iOS: only the copy goes away, not its folder', () async {
    final picked = File('${dir.path}/tmp/Inbox/lista.m3u')
      ..createSync(recursive: true);
    final next = File('${dir.path}/tmp/Inbox/altra.m3u')..createSync();
    await keepPicked(picked, 'lista.m3u', data);
    expect((picked.existsSync(), next.existsSync()), (false, true));
  });
}
