// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

void main() {
  final cases = jsonDecode(
    File('test/hls_limits.json').readAsStringSync(),
  ) as Map<String, Object?>;
  for (final MapEntry(key: name, :value) in cases.entries) {
    final one = value! as Map<String, Object?>;
    test('data saving, $name', () {
      for (final max in [0, 480, 720]) {
        final left = limitHls(one['text']! as String, max)
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty && !l.startsWith('#'));
        expect(left, one['$max'], reason: 'up to $max');
      }
    });
  }
}
