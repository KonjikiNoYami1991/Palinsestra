// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

/// Tipi di filesystem su cui il journal WAL di SQLite non è affidabile:
/// filesystem di rete e condivisioni tra host e VM (WAL usa memoria
/// condivisa, che richiede un solo kernel). Fonti:
/// https://www.sqlite.org/wal.html e https://www.sqlite.org/useovernet.html
const unsafeForWalFilesystems = <String>{
  'nfs', 'nfs4', 'cifs', 'smb', 'smb2', 'smb3', 'smbfs', 'afs', 'ceph', //
  'glusterfs', 'lustre', 'gpfs', 'davfs', '9p', 'virtiofs', 'vboxsf',
  'prl_fs', 'vmhgfs', 'drvfs',
};

/// Vero se [fsType] è di rete o condiviso con un altro kernel.
/// I filesystem FUSE sono considerati a rischio (sshfs, gcsfuse, grpcfuse di
/// Docker Desktop…), salvo quelli che lavorano su dischi locali
/// (`fuseblk`, cioè NTFS/exFAT locali, e `fuse.mergerfs`).
bool isUnsafeForWal(String fsType) {
  final t = fsType.toLowerCase();
  if (unsafeForWalFilesystems.contains(t)) return true;
  if (t == 'fuseblk' || t == 'fuse.mergerfs') return false;
  return t == 'fuse' || t.startsWith('fuse.');
}

/// Tipo di filesystem che contiene [path], letto da `/proc/self/mounts`
/// (solo Linux, cioè anche dentro Docker). `null` se non determinabile.
String? filesystemTypeOf(String path, {String? mountsTable}) {
  String table;
  if (mountsTable != null) {
    table = mountsTable;
  } else {
    if (!Platform.isLinux) return null;
    try {
      table = File('/proc/self/mounts').readAsStringSync();
    } on FileSystemException {
      return null;
    }
  }
  final target = _absolute(path);
  String? best;
  var bestLen = -1;
  for (final line in table.split('\n')) {
    final f = line.split(' ');
    if (f.length < 3) continue;
    final mountPoint = _unescape(f[1]);
    final inside =
        mountPoint == '/' ||
        target == mountPoint ||
        target.startsWith('$mountPoint/');
    // A parità di punto di montaggio vale l'ultimo (montato sopra).
    if (inside && mountPoint.length >= bestLen) {
      bestLen = mountPoint.length;
      best = f[2];
    }
  }
  return best;
}

String _absolute(String path) {
  var p = path;
  if (!p.startsWith('/')) p = '${Directory.current.path}/$p';
  // Normalizza `.`/`..` e barre doppie senza toccare il disco.
  final out = <String>[];
  for (final seg in p.split('/')) {
    if (seg.isEmpty || seg == '.') continue;
    if (seg == '..') {
      if (out.isNotEmpty) out.removeLast();
    } else {
      out.add(seg);
    }
  }
  return '/${out.join('/')}';
}

/// `/proc/mounts` codifica spazi, tab, a capo e `\` in ottale (`\040`…).
String _unescape(String s) => s.replaceAllMapped(
  RegExp(r'\\([0-7]{3})'),
  (m) => String.fromCharCode(int.parse(m[1]!, radix: 8)),
);
