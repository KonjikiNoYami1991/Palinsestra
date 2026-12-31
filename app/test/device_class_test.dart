// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:palinsestra/src/device_class.dart';
import 'package:palinsestra/src/settings.dart';

void main() {
  test('the version for old devices tries the direct way first', () {
    expect(hardwareDecoder(legacy: true), 'mediacodec,mediacodec-copy');
    expect(hardwareDecoder(legacy: false), 'auto-safe');
  });

  test('the default memory is among those that can be chosen', () {
    expect(AppSettings.timeshiftChoices, contains(defaultTimeshiftMb));
    // The tests pass both without a version and with `--flavor legacy`.
    expect(defaultTimeshiftMb, legacyAndroid ? 128 : 512);
  });
}
