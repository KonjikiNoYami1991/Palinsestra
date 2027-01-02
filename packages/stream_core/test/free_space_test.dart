// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

@TestOn('!windows')
library;

import 'dart:io';

import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

void main() {
  test('a `df` that hangs is stopped', () async {
    final tmp = Directory.systemTemp.createTempSync('pal-df-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final df = File('${tmp.path}/df')
      ..writeAsStringSync(
        '#!/bin/sh\necho \$\$ >> ${tmp.path}/pids\nexec sleep 60\n',
      );
    Process.runSync('chmod', ['+x', df.path]);
    expect(
      await freeSpace(
        tmp.path,
        df: df.path,
        limit: const Duration(milliseconds: 500),
      ),
      isNull,
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final pid = File('${tmp.path}/pids').readAsLinesSync().single;
    expect(Process.runSync('kill', ['-0', pid]).exitCode, isNot(0));
    expect(await freeSpace(tmp.path), greaterThan(0));
  });
}
