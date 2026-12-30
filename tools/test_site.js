// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
//
// Prova la pagina site/index.html: compila i campi in un browser e passa ogni comando allo script
// vero, con --dry-run e un Proxmox finto. Pagina e script devono accettare e rifiutare le stesse
// cose. Uso: node tools/test_site.js (servono Playwright, bash e ssh-keygen).
'use strict';
const { chromium } = require('playwright');
const { spawnSync, execFileSync } = require('child_process');
const fs = require('fs'), os = require('os'), path = require('path');

const root = path.resolve(__dirname, '..');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'site-'));
const fake = {
  pct: 'exit 0', pvesh: 'echo 126', pveversion: 'echo pve-manager/9.3.1/x', id: 'echo 0', docker: 'exit 0',
  pveam: 'if [ "$1" = available ]; then echo "system debian-13-standard_13.6-1_$(dpkg --print-architecture).tar.zst"; fi',
  pvesm: `echo "Name Type Status Total Used Available %"
case "$*" in *rootdir*) echo "local-lvm lvmthin active 9 9 2147483648 1"; echo "disco2 dir active 9 9 2147483648 1" ;; *) echo "local dir active 9 9 9 1"; echo "disco2 dir active 9 9 9 1" ;; esac`,
};
for (const [name, body] of Object.entries(fake)) fs.writeFileSync(path.join(tmp, name), `#!/bin/bash\n${body}\n`, { mode: 0o755 });
execFileSync('ssh-keygen', ['-q', '-t', 'ed25519', '-N', '', '-C', 'prova', '-f', path.join(tmp, 'key')]);
const key = fs.readFileSync(path.join(tmp, 'key.pub'), 'utf8').trim();

// Lancia ciò che la pagina ha scritto, con gli script di questa copia al posto di quelli da scaricare.
function run(target, text) {
  const script = `${root}/install/${{ proxmox: 'proxmox-lxc', linux: 'server-linux', docker: 'server-docker' }[target]}.sh`;
  let line = text.split('\n').pop();
  line = target === 'proxmox' ? line.replace(/^bash <\(.*?\)/, `bash ${script}`) : line.replace(/^.*install\/\S+\.sh --update/, `bash ${script}`);
  if (target === 'proxmox' && !/--bridge/.test(line)) line += ' --bridge lo'; // qui può non esserci vmbr0
  const r = spawnSync('bash', ['-c', line + ' --dry-run'], { env: { ...process.env, PATH: `${tmp}:${process.env.PATH}`, LC_ALL: 'C.UTF-8' }, input: '', encoding: 'utf8' });
  return { ok: r.status === 0, out: r.stdout + r.stderr };
}

// [strada, campi, ciò che lo script deve scrivere]
const good = [
  ['proxmox', {}, '--cores 2 --memory 2048 --swap 512 --rootfs local-lvm:32'],
  ['proxmox', { cores: '6', memory: '4096', disk: '64', swap: '0' }, '--cores 6 --memory 4096 --swap 0 --rootfs local-lvm:64'],
  ['proxmox', { recordings: '/srv/tv' }, 'mp0 /srv/tv,mp=/mnt/recordings'],
  ['proxmox', { recordings: '/srv/tv' }, 'local-lvm:12'],
  ['proxmox', { recordings: '/srv/tv', disk: '32' }, 'local-lvm:32'],
  ['proxmox', { ipmode: 'static', ip: '192.168.7.10/24', gateway: '192.168.7.1' }, 'ip=192.168.7.10/24,gw=192.168.7.1'],
  ['proxmox', { new: true, id: '150', hostname: 'tv-2', worldlivetv: true }, 'pct create 150'],
  ['proxmox', { storage: 'disco2', template: 'disco2', port: '9000' }, 'disco2:vztmpl/debian-13'],
  ['proxmox', { timezone: 'Europe/London', tags: 'tv,media' }, '--timezone Europe/London --tags palinsestra;tv;media'],
  ['proxmox', { onboot: false, protection: true, password: true, keep: true }, '--protection 1'],
  ['proxmox', { onboot: false }, '--onboot 0'],
  ['proxmox', { bridge: 'lo', vlan: '20', mtu: '1400', mac: 'BC:24:11:0A:0B:0C' }, 'bridge=lo,ip=dhcp,tag=20,mtu=1400,hwaddr=BC:24:11:0A:0B:0C'],
  ['proxmox', { dns: '1.1.1.1,9.9.9.9', search: 'casa.lan,lab.lan' }, '--nameserver 1.1.1.1 9.9.9.9 --searchdomain casa.lan lab.lan'],
  ['proxmox', { ipv6mode: 'auto' }, 'ip6=auto'],
  ['proxmox', { ipv6mode: 'static', ipv6: 'fd00::10/64', gateway6: 'fd00::1' }, 'ip6=fd00::10/64,gw6=fd00::1'],
  ['proxmox', { sshkey: key }, 'pct create'],
  ['linux', {}, '/opt/palinsestra'],
  ['linux', { port: '9000', recordings: '/srv/tv', worldlivetv: true }, '10-recordings.conf'],
  ['docker', {}, 'docker compose build'],
  ['docker', { port: '9000', recordings: '/srv/tv', timezone: 'Europe/London', worldlivetv: true }, 'PALINSESTRA_PORT'],
];
const wrong = [
  ['proxmox', 'cores', ['0', 'due', '513', '']], ['proxmox', 'memory', ['512', '2 GB']], ['proxmox', 'disk', ['7', '-1']],
  ['proxmox', 'recordings', ['video', '/video', '/mnt/pve/nas', '/etc/x', '/srv/con spazio/x', '/srv/a;id', '/srv/../etc/x']],
  ['proxmox', 'hostname', ['a b', '-tv', 'tv_', '$(id)']], ['proxmox', 'id', ['99', 'x']], ['proxmox', 'storage', ['a b', 'non-esiste!']],
  ['proxmox', 'tags', ['a b', '-a', 'a,,b']], ['proxmox', 'timezone', ['Roma', '/etc/passwd']], ['proxmox', 'vlan', ['0', '4095']],
  ['proxmox', 'mtu', ['100', 'x']], ['proxmox', 'mac', ['BC:24:11:0A:0B', 'BD:24:11:0A:0B:0C']], ['proxmox', 'dns', ['router.lan', '1.1.1.1;id']],
  ['proxmox', 'search', ['a b', 'x;id']], ['proxmox', 'sshkey', ['ssh-rsa AAAA', "ssh-rsa pippo'; id '"]], ['proxmox', 'port', ['80', '70000']],
  ['linux', 'port', ['80', 'x']], ['linux', 'recordings', ['video', '/video', '/srv/a b/c']],
  ['docker', 'port', ['0', '70000']], ['docker', 'recordings', ['video', '/srv/$x/y']], ['docker', 'timezone', ['Roma']],
];

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ locale: 'it-IT' });
  let failed = 0, count = 0;
  const check = (what, ok, more = '') => { count++; if (!ok) { failed++; console.log(`✗ ${what}\n  ${String(more).trim().split('\n').slice(-4).join('\n  ')}`); } };
  page.on('pageerror', (e) => check('errore nella pagina', false, e));
  const open = async (target, values = {}, extra = {}) => {
    await page.goto('about:blank');
    await page.goto(`file://${root}/site/index.html#` + new URLSearchParams({ where: target, lang: 'it', ...extra, ...values }));
  };
  const text = () => page.textContent('#output');
  const blocked = () => page.isDisabled('#copy');

  for (const [target, values, want] of good) {
    await open(target, values);
    const cmd = await text(), r = run(target, cmd), name = `${target} ${JSON.stringify(values)}`;
    check(name, !(await blocked()), await page.textContent('#problems'));
    check(name, r.ok && r.out.includes(want), `manca «${want}» in:\n${r.out}`);
    // Il comando, ricaricato nella pagina, torna identico.
    const back = await page.evaluate((c) => window.palinsestraSite.load(c), cmd);
    check(name + ' ricaricato', back === null && (await text()) === cmd, back + await text());
  }
  for (const [target, field, values] of wrong) for (const v of values) {
    await open(target);
    await page.evaluate(([t, k, x]) => { window.palinsestraSite.state.values[t][k] = x; document.querySelector('#lang').click(); document.querySelector('#lang').click(); }, [target, field, v]);
    check(`${target} ${field}=«${v}» la pagina lo rifiuta`, await blocked());
    if (v === '') continue;
    const o = await page.evaluate(([t, k]) => window.palinsestraSite.FIELDS[t].find((f) => f.k === k).o, [target, field]);
    const r = run(target, target === 'proxmox' ? `bash <(x) --lang it ${o} '${v.replace(/'/g, "'\\''")}'` : `x/install/x.sh --update --lang it ${o} '${v}'`);
    check(`${target} ${field}=«${v}» lo script lo rifiuta`, !r.ok, r.out);
  }
  // Il file compose: valido per Docker, se c'è.
  const composes = [{}, { worldlivetv: true, recordings: '/mnt/nas/tv', backups: '/mnt/nas/bk', port: '9000', uid: '1026', gid: '100', minfree: '20', backuphours: '0', backupkeep: '3', publicurl: 'https://tv.casa.example', restart: 'no' }];
  for (const values of composes) {
    await open('docker', values, { how: 'compose' });
    const yaml = await text(), file = path.join(tmp, 'docker-compose.yml');
    check('compose senza problemi', !(await blocked()), await page.textContent('#problems'));
    check('compose senza volumi di Docker', !/^volumes:/m.test(yaml));
    fs.writeFileSync(file, yaml);
    const r = spawnSync('docker', ['compose', '-f', file, 'config', '-q'], { encoding: 'utf8' });
    if (r.error) console.log('  (Docker non c\'è: compose non convalidato)'); else check('docker compose config', r.status === 0, r.stderr);
  }
  // Niente scorre di lato, neanche su un telefono piccolo.
  for (const width of [340, 700, 1280]) for (const target of ['proxmox', 'linux', 'docker']) for (const how of ['auto', 'compose', 'wizard']) for (const lang of ['it', 'en']) {
    await page.setViewportSize({ width, height: 800 });
    await open(target, {}, { how, lang });
    await page.evaluate(() => document.querySelectorAll('details').forEach((d) => { d.open = true; }));
    check(`${target} ${how} ${lang} largo ${width}`, await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
  }
  await browser.close();
  fs.rmSync(tmp, { recursive: true, force: true });
  console.log(failed ? `✗ pagina: ${failed} di ${count} controlli non riusciti` : `✓ pagina: ${count} controlli`);
  process.exit(failed ? 1 : 0);
})();
