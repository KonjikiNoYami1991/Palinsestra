// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:palinsestra/src/device_class.dart';
import 'package:palinsestra/src/settings.dart';

void main() {
  test('la versione per i dispositivi vecchi prova prima la via diretta', () {
    expect(hardwareDecoder(legacy: true), 'mediacodec,mediacodec-copy');
    expect(hardwareDecoder(legacy: false), 'auto-safe');
  });

  test('la memoria predefinita è tra quelle che si possono scegliere', () {
    expect(AppSettings.timeshiftChoices, contains(defaultTimeshiftMb));
    // The tests pass both without a version and with `--flavor legacy`.
    expect(defaultTimeshiftMb, legacyAndroid ? 128 : 512);
  });
}
