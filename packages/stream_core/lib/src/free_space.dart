// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:storage_core/storage_core.dart';

/// Bytes free for the user on the disk that contains [directory]; `null` if
/// there is no way to know. It uses `df` (Linux, macOS, Android, Docker image)
/// or the Windows system function.
///
/// A NAS that is off can block `df` for ever: after [limit] nothing is known, and
/// no other one is started on that folder until it comes back.
Future<int?> freeSpace(
  String directory, {
  String df = 'df',
  Duration limit = const Duration(seconds: 5),
}) async {
  Process? running;
  try {
    if (Platform.isWindows) {
      return await onDisk(
        directory,
        () => Isolate.run(() => _windowsFreeSpace(directory)),
        limit: limit,
      );
    }
    return await onDisk(directory, () async {
      final p = running = await Process.start(
        df,
        ['-Pk', directory],
        environment: const {'LC_ALL': 'C'},
      );
      unawaited(p.stderr.drain<void>().onError<Object>((_, _) {}));
      final text = await p.stdout.transform(utf8.decoder).join();
      if (await p.exitCode != 0) return null;
      final row = const LineSplitter().convert(text.trim()).last;
      // …  used  free  percentage%  mount point
      final m = RegExp(r'\s(\d+)\s+\d+%\s').firstMatch(row);
      return m == null ? null : int.parse(m[1]!) * 1024;
    }, limit: limit);
  } on Object {
    running?.kill(ProcessSignal.sigkill);
    return null;
  }
}

/// `GetDiskFreeSpaceExW`: it also works for network folders and takes the
/// user's quotas into account.
int? _windowsFreeSpace(String directory) {
  final query = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<
        Int32 Function(
          Pointer<Utf16>,
          Pointer<Uint64>,
          Pointer<Uint64>,
          Pointer<Uint64>,
        ),
        int Function(
          Pointer<Utf16>,
          Pointer<Uint64>,
          Pointer<Uint64>,
          Pointer<Uint64>,
        )
      >('GetDiskFreeSpaceExW');
  return using((arena) {
    final free = arena<Uint64>();
    final ok = query(
      directory.toNativeUtf16(allocator: arena),
      free,
      nullptr,
      nullptr,
    );
    return ok == 0 ? null : free.value;
  });
}
