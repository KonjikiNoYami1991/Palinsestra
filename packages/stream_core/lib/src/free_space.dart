// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Byte liberi per l'utente nel disco che contiene [directory]; `null` se
/// non si riesce a saperlo. Usa `df` (Linux, macOS, Android, immagine Docker)
/// o la funzione di sistema di Windows.
Future<int?> freeSpace(String directory) async {
  try {
    if (Platform.isWindows) return _windowsFreeSpace(directory);
    // Un NAS spento può bloccare df: meglio non aspettarlo per sempre.
    final r = await Process.run(
      'df',
      ['-Pk', directory],
      environment: const {'LC_ALL': 'C'},
    ).timeout(const Duration(seconds: 5));
    if (r.exitCode != 0) return null;
    final row = const LineSplitter().convert('${r.stdout}'.trim()).last;
    // …  usati  liberi  percentuale%  punto di montaggio
    final m = RegExp(r'\s(\d+)\s+\d+%\s').firstMatch(row);
    return m == null ? null : int.parse(m[1]!) * 1024;
  } on Object {
    return null;
  }
}

/// `GetDiskFreeSpaceExW`: vale anche per le cartelle di rete e tiene conto
/// delle quote dell'utente.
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
