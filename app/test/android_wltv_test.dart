// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palinsestra/src/android_wltv.dart';

/// On Android the embedded Python belongs to the process, the Dart side to the
/// activity: closing the app ends the second and may keep the first. The app
/// opened again must still reach the WorldLiveTV component.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the WorldLiveTV component answers after closing and opening', () async {
    final dir = Directory.systemTemp.createTempSync('palinsestra_wltv');
    final process = await Process.start(
      'python3',
      [
        '-c',
        '''
import sys
from wltv_resolver.android import start
for line in sys.stdin:
    data, cache, token = line.rstrip("\\n").split("\\t")
    print(start(data, cache, token, 0), flush=True)
''',
      ],
      environment: {
        'PYTHONPATH': '${Directory.current.parent.path}/sidecar/wltv_resolver',
      },
    );
    final ports = StreamIterator(
      process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    // What MainActivity.kt does: the token is the one of the first start.
    String? first;
    const channel = MethodChannel('palinsestra/wltv');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(channel, (call) async {
            final a = call.arguments as Map;
            final token = first ??= a['token'] as String;
            process.stdin.writeln('${a['data']}\t${a['cache']}\t$token');
            await ports.moveNext();
            return {'port': int.parse(ports.current), 'token': token};
          });
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null; // real requests, to the component
    addTearDown(() {
      HttpOverrides.global = overrides;
      messenger.setMockMethodCallHandler(channel, null);
      process.kill();
      dir.deleteSync(recursive: true);
    });

    AndroidWltv launch() =>
        AndroidWltv(dataDir: dir.path, cacheDir: '${dir.path}/cache');
    await launch().addonStatus();
    await launch().addonStatus();
  });
}
