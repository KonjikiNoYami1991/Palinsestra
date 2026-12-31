// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

/// File [path]; if it only exists under its previous name, [oldPath], it
/// renames it. It is needed for the files that had Italian names until
/// 30/12/2026.
///
/// It also follows SQLite's working files (`-wal`, `-shm`), moved first:
/// an interruption halfway is picked up the next time. If the name cannot be
/// changed the previous file is used: the data matter more than the name.
File renamedFile(String path, String oldPath) {
  final file = File(path), old = File(oldPath);
  try {
    if (file.existsSync() || !old.existsSync()) return file;
    for (final suffix in const ['-wal', '-shm', '']) {
      final part = File('$oldPath$suffix');
      if (part.existsSync()) part.renameSync('$path$suffix');
    }
    return file;
  } on FileSystemException {
    return old.existsSync() ? old : file;
  }
}
