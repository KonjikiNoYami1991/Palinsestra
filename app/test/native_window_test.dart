// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palinsestra/src/window.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Android: multicast is asked for only while it is needed', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final asked = <Object?>[];
    const channel = MethodChannel('palinsestra/window');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'setMulticast') asked.add(call.arguments);
            return true;
          });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    final a = Object(), b = Object();
    NativeWindow.opened(a, 'http://s/uno');
    expect(asked, isEmpty);
    NativeWindow.opened(a, 'udp://@239.0.0.1:1234');
    NativeWindow.opened(b, 'rtp://239.0.0.2:1234');
    expect(asked, [true]);
    NativeWindow.opened(a, 'http://s/uno');
    expect(asked, [true], reason: 'the other one still needs it');
    NativeWindow.opened(b, null);
    expect(asked, [true, false]);
  });
}
