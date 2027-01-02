// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import '../language.dart';

/// A disk that does not answer: a NAS that is off, a network share that dropped.
/// It is an error like any other of the files, but without waiting for ever.
final class DiskSilent extends FileSystemException {
  DiskSilent([String? path])
    : super(tr('The disk does not answer', 'Il disco non risponde'), path);
}

/// Operations that have not come back yet, by folder.
final _silent = <String, int>{};

/// Runs [work] on the files of [folder], which may be on another machine: after
/// [limit] it throws [DiskSilent].
///
/// A call to a disk that is off cannot be interrupted, and each one keeps a
/// thread busy: until the one left behind comes back, on that folder nothing else
/// is tried. Never use the `…Sync` functions there: they would stop everybody.
Future<T> onDisk<T>(
  String folder,
  Future<T> Function() work, {
  Duration limit = const Duration(seconds: 15),
}) {
  if (isSilent(folder)) return Future.error(DiskSilent(folder));
  final running = work();
  return running.timeout(
    limit,
    onTimeout: () {
      _silent.update(folder, (n) => n + 1, ifAbsent: () => 1);
      running.then<void>((_) {}, onError: (_) {}).whenComplete(() {
        final left = _silent[folder]! - 1;
        left == 0 ? _silent.remove(folder) : _silent[folder] = left;
      });
      throw DiskSilent(folder);
    },
  );
}

/// The last call to [folder], or to one inside or around it, never came back.
bool isSilent(String folder) => _silent.keys.any(
  (s) => s == folder || _inside(s, folder) || _inside(folder, s),
);

bool _inside(String child, String parent) =>
    child.startsWith(parent) &&
    (parent.endsWith('/') ||
        parent.endsWith(r'\') ||
        child.startsWith('/', parent.length) ||
        child.startsWith(r'\', parent.length));
