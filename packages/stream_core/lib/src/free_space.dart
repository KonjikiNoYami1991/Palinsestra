// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Bytes free for the user on the disk that contains [directory]; `null` if
/// there is no way to know. It uses `df` (Linux, macOS, Android, Docker image)
/// or the Windows system function.
Future<int?> freeSpace(String directory) async {
  try {
    if (Platform.isWindows) return _windowsFreeSpace(directory);
    // A NAS that is off can block df: better not to wait for it forever.
    final r = await Process.run(
      'df',
      ['-Pk', directory],
      environment: const {'LC_ALL': 'C'},
    ).timeout(const Duration(seconds: 5));
    if (r.exitCode != 0) return null;
    final row = const LineSplitter().convert('${r.stdout}'.trim()).last;
    // …  used  free  percentage%  mount point
    final m = RegExp(r'\s(\d+)\s+\d+%\s').firstMatch(row);
    return m == null ? null : int.parse(m[1]!) * 1024;
  } on Object {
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
