// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

/// Kinds of filesystem on which SQLite's WAL journal is not reliable:
/// network filesystems and shares between host and VM (WAL uses shared memory,
/// which requires a single kernel). Sources:
/// https://www.sqlite.org/wal.html and https://www.sqlite.org/useovernet.html
const unsafeForWalFilesystems = <String>{
  'nfs', 'nfs4', 'cifs', 'smb', 'smb2', 'smb3', 'smbfs', 'afs', 'ceph', //
  'glusterfs', 'lustre', 'gpfs', 'davfs', '9p', 'virtiofs', 'vboxsf',
  'prl_fs', 'vmhgfs', 'drvfs',
};

/// True if [fsType] is a network filesystem or shared with another kernel.
/// FUSE filesystems are considered at risk (sshfs, gcsfuse, Docker Desktop's
/// grpcfuse…), except those that work on local disks (`fuseblk`, that is local
/// NTFS/exFAT, and `fuse.mergerfs`).
bool isUnsafeForWal(String fsType) {
  final t = fsType.toLowerCase();
  if (unsafeForWalFilesystems.contains(t)) return true;
  if (t == 'fuseblk' || t == 'fuse.mergerfs') return false;
  return t == 'fuse' || t.startsWith('fuse.');
}

/// Kind of filesystem that contains [path], read from `/proc/self/mounts`
/// (Linux only, hence inside Docker too). `null` if it cannot be determined.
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
    // For the same mount point the last one applies (mounted on top).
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
  // Normalises `.`/`..` and double slashes without touching the disk.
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

/// `/proc/mounts` encodes spaces, tabs, line breaks and `\` in octal (`\040`…).
String _unescape(String s) => s.replaceAllMapped(
  RegExp(r'\\([0-7]{3})'),
  (m) => String.fromCharCode(int.parse(m[1]!, radix: 8)),
);
