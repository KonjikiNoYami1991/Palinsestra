// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
//
// Tests the pages of site/. The main one: it fills in the fields in a browser and passes every command to the
// real script, with --dry-run and a fake Proxmox. Page and scripts must accept and refuse the same things.
// Usage: node tools/test_site.js [server|tv] (with nothing, everything; it needs Playwright, bash and
// ssh-keygen).
'use strict';
const { chromium } = require('playwright');
const { spawnSync, execFileSync } = require('child_process');
const fs = require('fs'), os = require('os'), path = require('path');

const half = process.argv[2];
const root = path.resolve(__dirname, '..');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'site-'));
const fake = {
  pct: 'exit 0', pvesh: 'echo 126', pveversion: 'echo pve-manager/9.3.1/x', id: 'echo 0', docker: 'exit 0',
  // A fake USB disk, called "film".
  lsblk: `case "$*" in *NAME,TYPE*) echo '/dev/sdz1 part' ;; *FSTYPE*) echo ext4 ;; *UUID*) echo 1234-abcd ;; *LABEL*) echo film ;; *-bdno*) echo 2000000000 ;; *NAME*) echo sdz1 ;; esac`,
  findmnt: 'exit 1',
  pveam: 'if [ "$1" = available ]; then echo "system debian-13-standard_13.6-1_$(dpkg --print-architecture).tar.zst"; fi',
  pvesm: `echo "Name Type Status Total Used Available %"
case "$*" in *rootdir*) echo "local-lvm lvmthin active 9 9 2147483648 1"; echo "disco2 dir active 9 9 2147483648 1" ;; *) echo "local dir active 9 9 9 1"; echo "disco2 dir active 9 9 9 1" ;; esac`,
};
for (const [name, body] of Object.entries(fake)) fs.writeFileSync(path.join(tmp, name), `#!/bin/bash\n${body}\n`, { mode: 0o755 });
execFileSync('ssh-keygen', ['-q', '-t', 'ed25519', '-N', '', '-C', 'prova', '-f', path.join(tmp, 'key')]);
const key = fs.readFileSync(path.join(tmp, 'key.pub'), 'utf8').trim();

// Runs what the page has written, with this copy's scripts in place of those to download.
function run(target, text) {
  const script = `${root}/install/${{ proxmox: 'proxmox-lxc', linux: 'server-linux', docker: 'server-docker' }[target]}.sh`;
  let line = text.split('\n').pop();
  line = target === 'proxmox' ? line.replace(/^bash <\(.*?\)/, `bash ${script}`) : line.replace(/^.*install\/\S+\.sh --update/, `bash ${script}`);
  if (target === 'proxmox' && !/--bridge/.test(line)) line += ' --bridge lo'; // vmbr0 may not exist here
  const r = spawnSync('bash', ['-c', line + ' --dry-run'], { env: { ...process.env, PATH: `${tmp}:${process.env.PATH}`, LC_ALL: 'C.UTF-8' }, input: '', encoding: 'utf8' });
  return { ok: r.status === 0, out: r.stdout + r.stderr };
}

// [road, fields, what the script must write]
const good = [
  ['proxmox', {}, '--cores 2 --memory 2048 --swap 512 --rootfs local-lvm:32'],
  ['proxmox', { cores: '6', memory: '4096', disk: '64', swap: '0' }, '--cores 6 --memory 4096 --swap 0 --rootfs local-lvm:64'],
  ['proxmox', { recordings: '/srv/tv' }, 'mp0 /srv/tv,mp=/mnt/recordings'], // previous link
  ['proxmox', { mounts: '/srv/tv|/mnt/recordings||recordings' }, 'local-lvm:12'],
  ['proxmox', { mounts: '/srv/tv/|/mnt/recordings||recordings', disk: '32' }, 'local-lvm:32'],
  ['proxmox', { mounts: '/srv/tv|/mnt/rec||recordings\n/srv/film|/media/film|ro|\n/srv/liste|/mnt/liste|ro|playlists' }, 'mp0 /srv/tv,mp=/mnt/rec --mp1 /srv/film,mp=/media/film,ro=1 --mp2 /srv/liste,mp=/mnt/liste,ro=1'],
  ['proxmox', { mounts: '/srv/tv|/mnt/rec||recordings\n/srv/bk|/mnt/bk||backups' }, '--recordings /mnt/rec --backups /mnt/bk'],
  ['proxmox', { mounts: 'UUID=1234-ABCD|/mnt/usb||recordings' }, 'mp0 /mnt/drives/film,mp=/mnt/usb'],
  ['proxmox', { mounts: 'UUID=1234-ABCD|/mnt/usb||recordings' }, '--recordings /mnt/usb/palinsestra/recordings'],
  ['proxmox', { mounts: 'LABEL=film|/mnt/usb|ro|' }, 'mp0 /mnt/drives/film,mp=/mnt/usb,ro=1'],
  ['proxmox', { mounts: '/tank|/mnt/tank||\n/mnt/pve/nas|/mnt/nas|ro|' }, 0], // the NAS is not here: it is enough that the page writes it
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
  ['linux', { backups: '/srv/bk', playlists: '/srv/liste' }, '10-playlists.conf'],
  ['docker', {}, 'docker compose build'],
  ['docker', { port: '9000', recordings: '/srv/tv', backups: '/srv/bk', playlists: '/srv/liste', timezone: 'Europe/London', worldlivetv: true }, 'PALINSESTRA_PORT'],
];
const wrong = [
  ['proxmox', 'cores', ['0', 'due', '513', '']], ['proxmox', 'memory', ['512', '2 GB']], ['proxmox', 'disk', ['7', '-1']],
  ['proxmox', 'mounts', ['video|/mnt/v||', '/|/mnt/v||', '/etc/x|/mnt/v||', '/var|/mnt/v||', '/libx|/mnt/v||', '/srv/con spazio|/mnt/v||', '/srv/a;id|/mnt/v||', '/srv/../etc/x|/mnt/v||', '|/mnt/v||',
    '/mnt/pve/nas|/mnt/v||', '/mnt/pve/nas|/mnt/v||recordings', 'UUID=|/mnt/v||', 'UUID=a b|/mnt/v||', 'UUID=$(id)|/mnt/v||', '/dev/sdb1|/mnt/v||',
    '/srv/a|||', '/srv/a|v||', '/srv/a|/v||', '/srv/a|/etc/x||', '/srv/a|/var/lib/palinsestra||', '/srv/a|/opt/palinsestra||', '/srv/a|/mnt/../etc/x||', '/srv/a|/mnt/a b||', '/srv/a|/root/x||',
    '/srv/a|/mnt/v||\n/srv/b|/mnt/v||', '/srv/a|/mnt/v||\n/srv/b|/mnt/v/b||', '/srv/a|/mnt/a||recordings\n/srv/b|/mnt/b||recordings']],
  ['proxmox', 'hostname', ['a b', '-tv', 'tv_', '$(id)']], ['proxmox', 'id', ['99', 'x']], ['proxmox', 'storage', ['a b', 'non-esiste!']],
  ['proxmox', 'tags', ['a b', '-a', 'a,,b']], ['proxmox', 'timezone', ['Roma', '/etc/passwd']], ['proxmox', 'vlan', ['0', '4095']],
  ['proxmox', 'mtu', ['100', 'x']], ['proxmox', 'mac', ['BC:24:11:0A:0B', 'BD:24:11:0A:0B:0C']], ['proxmox', 'dns', ['router.lan', '1.1.1.1;id']],
  ['proxmox', 'search', ['a b', 'x;id']], ['proxmox', 'sshkey', ['ssh-rsa AAAA', "ssh-rsa pippo'; id '"]], ['proxmox', 'port', ['80', '70000']],
  ['linux', 'port', ['80', 'x']], ['linux', 'recordings', ['video', '/video', '/srv/a b/c']], ['linux', 'backups', ['/video']], ['linux', 'playlists', ['liste']],
  ['docker', 'port', ['0', '70000']], ['docker', 'recordings', ['video', '/srv/$x/y']], ['docker', 'backups', ['x']], ['docker', 'playlists', ['/x']], ['docker', 'timezone', ['Roma']],
];

const composeValues = { worldlivetv: true, recordings: '/mnt/nas/tv', backups: '/mnt/nas/bk', playlists: '/mnt/nas/liste/', port: '9000', uid: '1026', gid: '100', minfree: '20', backuphours: '0', backupkeep: '3', publicurl: 'https://tv.casa.example', restart: 'no' };

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ locale: 'it-IT' });
  let failed = 0, count = 0;
  const check = (what, ok, more = '') => { count++; if (!ok) { failed++; console.log(`✗ ${what}\n  ${String(more).trim().split('\n').slice(-4).join('\n  ')}`); } };
  page.on('pageerror', (e) => check('error in the page', false, e));
  const open = async (target, values = {}, extra = {}) => {
    await page.goto('about:blank');
    await page.goto(`file://${root}/site/index.html#` + new URLSearchParams({ where: target, lang: 'it', ...extra, ...values }));
  };
  const text = () => page.textContent('#output');
  const blocked = () => page.isDisabled('#copy');

  if (half !== 'tv') {
  for (const [target, values, want] of good) {
    await open(target, values);
    const cmd = await text(), r = run(target, cmd), name = `${target} ${JSON.stringify(values)}`;
    check(name, !(await blocked()), await page.textContent('#problems'));
    if (want) check(name, r.ok && r.out.includes(want), `manca «${want}» in:\n${r.out}`);
    // The command, loaded back into the page, comes out identical.
    const back = await page.evaluate((c) => window.palinsestraSite.load(c), cmd);
    check(name + ' reloaded', back === null && (await text()) === cmd, back + await text());
  }
  for (const [target, field, values] of wrong) for (const v of values) {
    await open(target);
    await page.evaluate(([t, k, x]) => { window.palinsestraSite.state.values[t][k] = x; document.querySelector('#lang').click(); document.querySelector('#lang').click(); }, [target, field, v]);
    check(`${target} ${field}=«${v}» the page refuses it`, await blocked());
    if (v === '') continue;
    const o = await page.evaluate(([t, k]) => window.palinsestraSite.FIELDS[t].find((f) => f.k === k).o, [target, field]);
    const mounts = () => v.split('\n').map((x) => { const [a, b, c, d] = x.split('|'); return ` --mount '${[a, b, c, d].filter((y, i) => i < 2 || y).join(':')}'`; }).join('');
    const r = field === 'mounts' ? run(target, `bash <(x) --lang it${mounts()}`) : run(target, target === 'proxmox' ? `bash <(x) --lang it ${o} '${v.replace(/'/g, "'\\''")}'` : `x/install/x.sh --update --lang it ${o} '${v}'`);
    check(`${target} ${field}=«${v}» the script refuses it`, !r.ok, r.out);
  }
  // Folders and disks with the buttons, as a person would do.
  await open('proxmox');
  await page.click('#f-add-disk');
  check('the first row is for the recordings', await page.inputValue('#f-m0-to') === '/mnt/recordings' && await blocked());
  await page.keyboard.type('UUID=1234-ABCD');
  check('pasted UUID', /--mount UUID=1234-ABCD:\/mnt\/recordings:recordings$/.test(await text()), await text());
  await page.fill('#f-m0-to', '/mnt/usb'); await page.click('#f-add-folder'); await page.keyboard.type('/srv/liste');
  await page.selectOption('#f-m1-use', 'playlists'); await page.check('#f-m1-ro');
  check('second row', /:\/mnt\/usb:recordings --mount \/srv\/liste:\/mnt\/playlists:ro:playlists$/.test(await text()) && !(await blocked()), await text());
  await page.selectOption('#f-m1-use', 'backups');
  check('the backups cannot be read-only', /:\/mnt\/backups:backups$/.test(await text()), await text());
  await page.goto('about:blank'); await page.goto(`file://${root}/site/index.html`);
  check('coming back to the page the rows stay', await page.locator('#f-m0-from').count() === 1 && await page.inputValue('#f-m0-from') === '1234-ABCD');
  await page.click('[data-drop="0"]');
  check('row removed', !/UUID/.test(await text()) && /--mount \/srv\/liste:/.test(await text()), await text());
  await page.click('#a-folders');
  check('adding to a container that exists', /--update --mount \/srv\/liste:/.test(await text()), await text());
  await page.fill('#f-unmounts', '/mnt/a, /mnt/b');
  check('spaces refused', await blocked());
  await page.fill('#f-unmounts', '/mnt/a,/mnt/b');
  const cmd = await text();
  check('removing', /--unmount \/mnt\/a --unmount \/mnt\/b$/.test(cmd) && !(await blocked()), cmd);
  check('reloaded', await page.evaluate((c) => window.palinsestraSite.load(c), cmd) === null && (await text()) === cmd, await text());
  await page.click('label:has(#t-docker)');
  check('Docker does not have that choice', await page.locator('#a-folders').count() === 0 && /server-docker/.test(await text()));
  // Export and import: the file leads back to the same choices, even after starting afresh.
  const saved = async () => { const [d] = await Promise.all([page.waitForEvent('download'), page.click('#export')]); return { name: d.suggestedFilename(), text: fs.readFileSync(await d.path(), 'utf8') }; };
  const imported = async (body, name = 'x.json') => {
    await page.click('#import');
    await page.setInputFiles('#paste-file', { name, mimeType: 'text/plain', buffer: Buffer.from(body) });
    await page.waitForFunction(() => !document.querySelector('#paste').open || document.querySelector('#paste-error').textContent);
    const e = await page.textContent('#paste-error');
    await page.evaluate(() => document.querySelector('#paste').close());
    return e;
  };
  const full = [...good.map(([t, v]) => [t, v, {}]), ['docker', composeValues, { how: 'compose' }], ['proxmox', { mounts: 'UUID=1234-ABCD|/mnt/usb||recordings', unmounts: '/mnt/a' }, { do: 'folders', ids: '125' }], ['linux', {}, { do: 'uninstall' }], ['app', { system: 'macos' }, { how: 'build' }], ['proxmox', {}, { how: 'wizard' }]];
  const noSecret = (x) => x.replace(/TOKEN: \w+/g, 'TOKEN'); // WorldLiveTV's is created every time the page opens
  for (const [target, values, extra] of full) {
    await open(target, values, extra);
    const before = noSecret(await text()), file = await saved(), name = `esportato ${target} ${JSON.stringify(values)}`;
    check(name, file.name === `palinsestra-${target}.json` && !/TOKEN|"tv"/.test(file.text), file.text);
    await open(target === 'linux' ? 'docker' : 'linux');
    const e = await imported(file.text);
    check(name + ' and imported', !e && noSecret(await text()) === before, e + '\n' + before + '\n' + await text());
  }
  // Wrong files: clear message and previous choices intact.
  const file = (o) => JSON.stringify({ kind: 'palinsestra-choices', version: 1, target: 'proxmox', options: {}, ...o });
  await open('proxmox', { hostname: 'mio' });
  const mine = await text();
  for (const bad of ['', '{', '{}', '[]', 'null', '{"kind":"altro","version":1}', file({ version: 2 }), file({ version: '1' }), file({ target: 'tv' }), file({ target: '__proto__' }), file({ options: [] }), file({ options: { cores: { a: 1 } } }), file({ options: { onboot: 'false' } }),
    file({ options: { sconosciuta: 'x' } }), '{"kind":"palinsestra-choices","version":1,"target":"proxmox","options":{"__proto__":"x"}}', file({ options: { ipmode: 'x' } }), file({ options: { mounts: 'x' } }), file({ options: { mounts: [{ from: '/a', to: '/b', use: 'x' }] } }), 'services:\n  x: 1', 'x'.repeat(200001)])
    check(`file refused: ${bad.slice(0, 90)}`, !!(await imported(bad)) && (await text()) === mine, await text());
  // Values that would try to slip commands in: they are loaded but the command is not copied, and no HTML becomes
  // real.
  for (const v of ['x; id', '$(id)', 'x\nid', '`id`', "'; id '", '<img src=x onerror=alert(1)>']) for (const options of [{ hostname: v }, { storage: v }, { sshkey: v }, { mounts: [{ from: v, to: '/mnt/v' }] }, { mounts: [{ from: '/srv/' + v, to: '/mnt/' + v, use: '' }] }, { cores: v }]) {
    const e = await imported(file({ options }));
    check(`file with ${JSON.stringify(options)}`, (e || await blocked()) && (e || await page.isDisabled('#download')) && !(await page.locator('img').count()), await text());
  }
  for (const v of ['a\n  x: 1', '/srv/a b/c', '/srv/"x/y']) { await imported(file({ target: 'docker', mode: 'compose', options: { base: v } })); check(`compose with «${v}»`, await blocked(), await text()); }
  check('numbers accepted', !(await imported(file({ options: { cores: 4 } }))) && /--cores 4$/.test(await text()), await text());
  check('the downloaded script too', !(await imported(`#!/usr/bin/env bash\n${mine}\n`, 'x.sh')) && (await text()) === mine, await text());

  // The compose file: valid for Docker, if it is there.
  const composes = [{}, composeValues];
  for (const values of composes) {
    await open('docker', values, { how: 'compose' });
    const yaml = await text(), file = path.join(tmp, 'docker-compose.yml');
    check('compose without problems', !(await blocked()), await page.textContent('#problems'));
    check('compose without Docker volumes', !/^volumes:/m.test(yaml));
    fs.writeFileSync(file, yaml);
    const r = spawnSync('docker', ['compose', '-f', file, 'config', '-q'], { encoding: 'utf8' });
    if (r.error) console.log('  (no Docker: compose not validated)'); else check('docker compose config', r.status === 0, r.stderr);
  }
  // The app on a computer: the same commands as the README, in every combination, and they can be loaded back.
  const readme = fs.readFileSync(path.join(root, 'README.md'), 'utf8'), guideText = fs.readFileSync(path.join(root, 'docs/guide/en/install-app.md'), 'utf8');
  for (const width of [340, 1280]) for (const system of ['windows', 'macos', 'linux']) for (const how of ['ready', 'build']) for (const action of ['install', 'update', 'uninstall']) {
    await page.setViewportSize({ width, height: 800 });
    const lang = width === 340 ? 'it' : 'en', name = `app ${system} ${how} ${action} ${lang}`;
    await open('app', { system }, { how, do: action, lang });
    const cmd = await text(), all = await page.innerText('#ask') + await page.innerText('#steps');
    check(name, !(await blocked()) && !/\b(undefined|null|NaN)\b/.test(all), all);
    if (action !== 'uninstall') check(name + ' as in the README', readme.includes(cmd), cmd);
    else if (how === 'ready') check(name + ' as in the guide', guideText.includes(cmd), cmd);
    if (how === 'ready') check(name + ' file', await page.locator(`#about a[href$="/releases/latest/download/palinsestra-${{ windows: 'windows-x64.zip', macos: 'macos.zip', linux: 'linux-x64.tar.gz' }[system]}"]`).count() === 1);
    check(name + ' width', await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    check(name + ' reloaded', await page.evaluate((c) => window.palinsestraSite.load(c), cmd) === null && (await text()) === cmd, await text());
  }
  // Nothing scrolls sideways, not even on a small phone.
  for (const width of [340, 700, 1280]) for (const target of ['proxmox', 'linux', 'docker']) for (const how of ['auto', 'compose', 'wizard']) for (const lang of ['it', 'en']) {
    await page.setViewportSize({ width, height: 800 });
    await open(target, target === 'proxmox' ? { mounts: 'UUID=1234-ABCD|/mnt/usb||recordings\n/srv/liste|/mnt/liste|ro|playlists' } : {}, { how, lang });
    await page.evaluate(() => document.querySelectorAll('details').forEach((d) => { d.open = true; }));
    check(`${target} ${how} ${lang} width ${width}`, await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
  }
  }
  if (half !== 'server') {
  // TVs and phones: fake GitHub, first without published files and then with them.
  const inside = (f) => fs.readFileSync(path.join(root, f), 'utf8');
  const qr = inside('tv/ui/qr.js');
  check('QR code same as tv/ui/qr.js', inside('site/index.html').includes(qr.slice(qr.indexOf('const qr'), qr.indexOf('if (typeof module')).trimEnd()));
  let names = null;
  const files = ['palinsestra-standard.apk', 'palinsestra-legacy.apk', 'palinsestra-tv-lg.ipk'];
  const github = (r) => names === 'giù' ? r.abort() : r.fulfill({ status: names ? 200 : 404, contentType: 'application/json', headers: { 'access-control-allow-origin': '*' }, body: JSON.stringify(names ? { assets: names.map((name) => ({ name })) } : {}) });
  await page.route('https://api.github.com/**', github);
  const devices = { fire: ['', 'fire8', 'fire7', 'fire6', 'vega'], android: ['', 'android10', 'android8', 'android7'], lg: ['', 'webos22', 'webos6'], phone: ['', 'android10', 'android7'], other: [''] };
  const wide = () => page.evaluate(() => document.documentElement.scrollWidth <= innerWidth);
  for (names of [null, files, 'giù']) for (const device in devices) for (const version of devices[device]) for (const via of ['web', 'server', 'app', 'browser']) {
    const lang = via === 'app' ? 'en' : 'it', name = `tv ${device} ${version} ${via} ${names === files}`;
    await page.setViewportSize({ width: version ? 340 : 1280, height: 800 });
    await open('tv', { device, version, via, address: '192.168.7.9' }, { lang });
    if (device !== 'other') await page.waitForTimeout(30);
    const html = await page.innerHTML('#tv-result'), links = html.match(/releases\/latest\/download\/[\w.-]+/g) || [];
    check(name + ' width', await wide());
    check(name + ' empty', (await page.innerText('#tv-result')).length > 80 && !/undefined|null|NaN/.test(html), html);
    if (names !== files) check(name + ' without files no links', !links.length && !html.includes('github.io/Palinsestra/tv'), links);
    const no = ['fire6', 'vega', 'android7', 'webos6'].includes(version);
    if (no) check(name + ' not installable', !links.length && !/Downloader/.test(html));
    if (names === files && !no && via === 'server') {
      const want = ['fire7', 'android8'].includes(version) ? [files[1]] : version === 'fire8' || version === 'android10' ? [files[0]] : device === 'lg' ? [files[2]] : device === 'other' ? [] : files.slice(0, 2);
      check(name + ' right files', links.map((l) => l.split('/').pop()).join() === want.join(), links);
    }
  }
  names = files;
  for (const [typed, want] of [['192.168.1.10', 'http://192.168.1.10:8750'], ['http://nas.lan:9000/x', 'http://nas.lan:9000'], ['https://tv.casa.example', 'https://tv.casa.example'], ['192.168.1.300', null], ['a b', null], ['"><img src=x>', null], ['1.2.3.4:99999', null], ['javascript:alert(1)', null]]) {
    await open('tv', { device: 'fire', via: 'server' });
    await page.fill('#tv-address', typed);
    const href = await page.locator('#tv-result a.main').count() ? await page.getAttribute('#tv-result a.main', 'href') : null;
    check(`address «${typed}»`, href === (want && want + '/admin#installa'), href);
    check(`address «${typed}» reported`, !!(await page.textContent('#tv-address-e')) === !want);
  }
  check('the section of the server page the link opens', /<section id="installa"/.test(inside('server/web/admin.html')));
  // The buttons named in the steps are called so in the server's pages and in the app, in both languages.
  const pages = inside('server/web/admin.js') + inside('server/web/app.js') + fs.readdirSync(path.join(root, 'app/lib/src/ui')).filter((f) => f.endsWith('.dart')).map((f) => inside('app/lib/src/ui/' + f)).join('\n');
  const labels = [['Collega una TV', 'Link a TV'], ['Amministrazione', 'Administration'], ['Installa su TV e telefoni', 'Install on TVs and phones'], ['Cerca le TV pronte', 'Search for ready TVs'], ['Installa', 'Install'],
    ['TV e altri dispositivi…', 'TVs and other devices…'], ['Installa su una TV o un telefono…', 'Install on a TV or a phone…'], ['Telefono o tablet Android', 'Android phone or tablet']];
  for (const [it, en] of labels) check(`«${it}» exists`, new RegExp(`'${it}': '${en}'|'${en}',\\s*'${it}'`).test(pages));
  const used = [new Set(), new Set()];
  for (const lang of ['it', 'en']) for (const device of ['fire', 'lg', 'phone', 'other']) for (const via of ['server', 'app', 'browser']) {
    await open('tv', { device, via, address: '192.168.7.9' }, { lang });
    const bold = await page.locator('#tv-result b').allInnerTexts();
    for (const [it, en] of labels) { if (bold.includes(lang === 'it' ? it : en)) used[lang === 'it' ? 0 : 1].add(it); }
    if (lang === 'en') check(`tv ${device} ${via}: no Italian names in English`, !bold.some((b) => labels.some(([it]) => it === b)), bold.join(' | '));
  }
  check('the same names in both languages', used.every((u) => u.size === labels.length), used.map((u) => [...u].join()).join(' / '));
  // The buttons really change the choices, and going back to the server the command is still there.
  await open('tv');
  await page.click('#tv-device-lg'); await page.click('#tv-version-webos22'); await page.click('#tv-via-app');
  check('choices with the buttons', /Passphrase/.test(await page.innerText('#tv-result')) && await page.getAttribute('#tv-via-app', 'aria-pressed') === 'true');
  await page.click('label:has(#t-linux)');
  check('from the TVs to the command', /server-linux/.test(await text()) && await page.isHidden('#tv'));
  // The little page to open on the TV.
  const agents = { 'Android 9; AFTMM': 'legacy', 'Android 11; AFTKA': 'standard', 'Android 14; AFTX': 'standard', 'Android 7.1.2; AFTN': 'vecchio', 'Android 10; K': 'scegli', 'X11; Linux x86_64': 'scegli' };
  for (names of [null, files, 'giù']) for (const [ua, want] of Object.entries(agents)) {
    const ctx = await browser.newContext({ userAgent: `Mozilla/5.0 (Linux; ${ua}) AppleWebKit/537.36 Chrome/120.0.0.0 Safari/537.36`, viewport: { width: 960, height: 540 }, locale: 'it-IT' }), tv = await ctx.newPage();
    await tv.addInitScript(() => { Object.defineProperty(navigator, 'userAgentData', { value: undefined }); });
    await tv.route('https://api.github.com/**', github);
    await tv.goto(`file://${root}/site/tv/index.html`); await tv.waitForTimeout(80);
    const main = await tv.locator('a.file:not(.other)').evaluateAll((l) => l.map((a) => a.href.split('/').pop())), all = await tv.locator('a.file').count(), body = await tv.innerText('body');
    if (names !== files) check(`TV page ${ua} ${names}`, !all, body);
    else check(`TV page ${ua}`, want === 'vecchio' ? !all && /troppo vecchio/.test(body) : want === 'scegli' ? all === 2 : main.join() === `palinsestra-${want}.apk` && await tv.evaluate(() => document.activeElement.classList.contains('file')), body + main);
    await ctx.close();
  }
  }
  await browser.close();
  fs.rmSync(tmp, { recursive: true, force: true });
  console.log(failed ? `✗ page: ${failed} of ${count} checks failed` : `✓ page${half ? ' ' + half : ''}: ${count} checks`);
  process.exit(failed ? 1 : 0);
})();
