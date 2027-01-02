// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

void main() {
  const limit = Duration(milliseconds: 50);

  test(
    'a disk that does not answer is not waited for, nor asked again',
    () async {
      final stuck = Completer<int>();
      await expectLater(
        onDisk('/mnt/nas/rec', () => stuck.future, limit: limit),
        throwsA(isA<DiskSilent>()),
      );
      // One thread is enough to find out that it is off.
      var asked = 0;
      Future<int> look() async => ++asked;
      for (final folder in ['/mnt/nas/rec', '/mnt/nas', '/mnt/nas/rec/Serie']) {
        await expectLater(onDisk(folder, look), throwsA(isA<DiskSilent>()));
      }
      expect(asked, 0);
      expect(await onDisk('/mnt/nas2', look), 1);
      // It came back.
      stuck.complete(0);
      await pumpEventQueue();
      expect(await onDisk('/mnt/nas/rec', look), 2);
    },
  );

  test('errors of the disk arrive as they are', () async {
    await expectLater(
      onDisk('/mnt/a', () => Future<int>.error(StateError('x'))),
      throwsStateError,
    );
    expect(isSilent('/mnt/a'), isFalse);
  });
}
