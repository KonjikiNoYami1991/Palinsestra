// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The WorldLiveTV component for the TV: our sidecar (sidecar/wltv_resolver) with a Python for the
// TV's processor and the modules the add-on needs. The add-on is not in the ipk: the component
// downloads it from its authors when somebody uses it. The archives come from their original sites,
// with the hashes in third_party/deps.tsv.
'use strict';
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

// What a program without a screen or a terminal never uses: three quarters of the archive.
// Without _decimal and _uuid Python uses its own versions, and two libraries fewer are included.
const LEAVE = new RegExp('^(test|tkinter|idlelib|turtledemo|turtle\\.py|lib2to3|pydoc_data|ensurepip|site-packages|config-3.*|__pycache__'
  + '|lib-dynload/(_test.*|_xx.*|xx.*|_tkinter.*|_dbm.*|_gdbm.*|_curses.*|readline.*|_crypt.*|_decimal.*|_uuid.*|_lsprof.*|nis.*|ossaudiodev.*|spwd.*))$');
const LICENSES = ['Apache-2.0', 'bzip2.COPYING', 'certifi.LICENSE', 'charset-normalizer.LICENSE', 'idna.LICENSE', 'libffi.LICENSE', 'python.LICENSE', 'requests.NOTICE', 'sqlite.NOTICE', 'urllib3.LICENSE', 'xz.COPYING', 'xz.COPYING.0BSD', 'zlib.LICENSE'];

const run = (command, args) => { const r = spawnSync(command, args, { stdio: ['ignore', 'inherit', 'inherit'] }); return !r.error && r.status === 0; };

/** Copies a folder without links; `leave(path)` says what stays out. */
function tree(from, to, leave, at) {
  fs.mkdirSync(to, { recursive: true });
  for (const e of fs.readdirSync(from, { withFileTypes: true })) {
    const here = (at ? at + '/' : '') + e.name;
    if (leave(here)) continue;
    if (e.isDirectory()) tree(path.join(from, e.name), path.join(to, e.name), leave, here);
    else if (e.isFile()) fs.copyFileSync(path.join(from, e.name), path.join(to, e.name));
  }
}

/** Puts the component in `service`; `null` if it worked, otherwise what is missing. */
function prepare(root, service, work) {
  if (process.platform === 'win32') return 'it needs Linux or macOS';
  if (!run('bash', [path.join(root, 'tools', 'deps.sh'), 'fetch', 'webos'])) return 'its archives were not downloaded';
  const from = path.join(root, 'third_party', 'webos'), names = fs.readFileSync(path.join(root, 'third_party', 'deps.tsv'), 'utf8').split('\n').filter((l) => l.startsWith('webos\t')).map((l) => path.basename(l.split('\t')[1]));
  fs.mkdirSync(work, { recursive: true });
  const out = path.join(service, 'python'), lib = path.join(out, 'lib', 'python3.12'), modules = path.join(lib, 'site-packages');
  for (const name of names.filter((n) => n.endsWith('.tar.gz'))) if (!run('tar', ['-xzf', path.join(from, name), '-C', work])) return 'tar is missing';
  fs.mkdirSync(path.join(out, 'bin'), { recursive: true });
  fs.copyFileSync(path.join(work, 'python', 'bin', 'python3.12'), path.join(out, 'bin', 'python3.12'));
  fs.chmodSync(path.join(out, 'bin', 'python3.12'), 0o755);
  tree(path.join(work, 'python', 'lib', 'python3.12'), lib, (p) => LEAVE.test(p) || p.endsWith('/__pycache__'));
  fs.mkdirSync(modules, { recursive: true });
  for (const name of names.filter((n) => n.endsWith('.whl'))) if (!run('unzip', ['-q', '-o', path.join(from, name), '-d', modules])) return 'unzip is missing';
  tree(path.join(root, 'sidecar', 'wltv_resolver', 'wltv_resolver'), path.join(modules, 'wltv_resolver'), (p) => /(^|\/)(__pycache__|android\.py)$/.test(p));
  // Already compiled it starts in a third of the time. The same version is needed; without, the TV
  // does it by itself at the first start.
  const same = ['python3.12', 'python3'].find((p) => String(spawnSync(p, ['-I', '-c', 'import sys; print("%d.%d" % sys.version_info[:2])']).stdout).trim() === '3.12');
  if (!same || !run(same, ['-I', '-m', 'compileall', '-q', '-s', out, '--invalidation-mode', 'unchecked-hash', lib])) console.log('NOTE: without Python 3.12 on this computer the first WorldLiveTV channel takes longer on the TV.');
  for (const f of LICENSES) fs.copyFileSync(path.join(root, 'app', 'assets', 'licenses', f + '.txt'), path.join(service, 'licenses', f + '.txt'));
  fs.copyFileSync(path.join(__dirname, 'licenses', 'expat.COPYING.txt'), path.join(service, 'licenses', 'expat.COPYING.txt'));
  return null;
}

module.exports = { prepare };
