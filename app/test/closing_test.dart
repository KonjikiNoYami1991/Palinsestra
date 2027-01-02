// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:palinsestra/src/closing.dart';

void main() {
  const limit = Duration(milliseconds: 50);

  test('closing: done once, and no step can stop the others', () async {
    final done = <String>[];
    final closing = AppClosing(
      allowed: () async => true,
      steps: [
        ('broken', limit, () => throw StateError('x')),
        ('broken later', limit, () async => throw StateError('x')),
        ('stuck', limit, () => Completer<void>().future),
        ('archives', limit, () async => done.add('archives')),
      ],
    );
    // A second click on the window's button.
    expect(await Future.wait([closing(), closing()]), [true, true]);
    expect(done, ['archives']);
  });

  test('closing: whoever changes their mind can ask again', () async {
    final answers = [false, true];
    var closed = 0;
    final closing = AppClosing(
      allowed: () async => answers.removeAt(0),
      steps: [('archives', limit, () => closed++)],
    );
    expect(await closing(), isFalse);
    expect(closed, 0);
    expect(await closing(), isTrue);
    expect(closed, 1);
  });
}
