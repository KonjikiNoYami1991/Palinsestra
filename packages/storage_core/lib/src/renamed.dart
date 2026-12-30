// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

/// Il file [path]; se c'è ancora solo col nome di prima, [oldPath], lo
/// rinomina. Serve per i file che fino al 30/12/2026 avevano nomi italiani.
///
/// Segue anche i file di lavoro di SQLite (`-wal`, `-shm`), spostati per primi:
/// un'interruzione a metà si riprende alla volta dopo. Se il nome non si può
/// cambiare vale il file di prima: i dati contano più del nome.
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
