// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:test/test.dart';

void main() {
  test('where to look: first the home network, then the Docker one', () {
    expect(
      DeviceService.homeNets([
        for (final a in const [
          '172.17.0.2',
          '127.0.0.1',
          '8.8.8.8',
          '192.168.1.20',
          '169.254.3.4',
          '192.168.1.77',
          '10.0.4.9',
        ])
          InternetAddress(a),
      ]),
      ['192.168.1.', '10.0.4.', '172.17.0.'],
    );
  });
}
