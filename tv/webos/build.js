// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Prepares the webOS app and, if LG's tools are there, creates the ipk:
//   npm install -g @webos-tools/cli
//   node tv/webos/build.js
// With Go there is the VPN too (vpn/). That one needs Linux or macOS: Windows does not keep the
// execute permission, and the TV does not let it be changed. The same goes for the WorldLiveTV
// component (python.js), which also needs the network the first time, tar and unzip.
'use strict';
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');
const { prepare } = require('./python');

const here = __dirname, root = path.join(here, '..', '..'), out = path.join(here, 'build');
const app = path.join(out, 'app'), service = path.join(out, 'service');

fs.rmSync(out, { recursive: true, force: true });
const copy = (from, to) => { fs.mkdirSync(path.dirname(to), { recursive: true }); fs.copyFileSync(from, to); };
for (const [from, to] of [[path.join(here, 'app'), app], [path.join(here, 'service'), service]]) for (const f of fs.readdirSync(from)) copy(path.join(from, f), path.join(to, f));
for (const f of ['tv.css', 'tv.js', 'rules.js', 'extra.js', 'guide.js', 'probe.js', 'info.js', 'qr.js', 'saver.js', 'keys.js', 'parental.js', 'playback.js', 'official.js']) copy(path.join(root, 'tv', 'ui', f), path.join(app, 'tv', f));
for (const f of ['index.html', 'remote.css', 'several.js', 'remote.js']) copy(path.join(root, 'tv', 'remote', f), path.join(service, 'page', f));
for (const f of fs.readdirSync(path.join(root, 'data', 'lcn'))) if (f.endsWith('.json')) copy(path.join(root, 'data', 'lcn', f), path.join(service, 'page', 'lcn', f));
copy(path.join(root, 'third_party', 'mpegts', 'mpegts.js'), path.join(app, 'tv', 'mpegts.js'));
copy(path.join(root, 'third_party', 'mpegts', 'LICENSE'), path.join(app, 'tv', 'mpegts.LICENSE'));
// Reads DASH and the protected channels, which the TV decrypts with its own module.
copy(path.join(root, 'app', 'assets', 'drm', 'shaka-player.js'), path.join(app, 'tv', 'shaka.js'));
copy(path.join(root, 'app', 'assets', 'licenses', 'shaka-player.LICENSE.txt'), path.join(app, 'tv', 'shaka.LICENSE'));
copy(path.join(root, 'LICENSE'), path.join(app, 'LICENSE'));
// The same interface as the server, with the internal service in its place.
const page = fs.readFileSync(path.join(root, 'tv', 'ui', 'index.html'), 'utf8');
const script = '<script src="tv/tv.js"></script>';
if (!page.includes(script)) throw new Error('tv/ui/index.html has changed: update build.js');
fs.writeFileSync(path.join(app, 'tv.html'), page.replace(script, '<script src="host.js"></script>\n' + script).replace('</body>', '<script src="manage.js"></script>\n</body>'));

// The VPN component: a program of ours, static, which the service starts.
const helper = path.join(service, 'palinsestra-vpn');
const go = process.platform === 'win32' ? { status: 1 } : spawnSync('go', ['build', '-tags', 'noinstaller', '-trimpath', '-ldflags', '-s -w', '-o', helper, '.'], {
  cwd: path.join(root, 'vpn'), stdio: 'inherit', env: Object.assign({}, process.env, { GOOS: 'linux', GOARCH: 'arm', GOARM: '7', CGO_ENABLED: '0' }),
});
if (go.status === 0) {
  fs.chmodSync(helper, 0o755);
  // The licences of what it contains: the same ones listed in the app.
  const licenses = path.join(root, 'app', 'assets', 'licenses');
  for (const f of ['wireguard-go.LICENSE', 'Apache-2.0', 'sing.LICENSE', 'go-krypto.LICENSE', 'go-lzo.LICENSE', 'go-camellia.LICENSE', 'lz4-go.LICENSE', 'go.LICENSE']) copy(path.join(licenses, f + '.txt'), path.join(service, 'licenses', f + '.txt'));
} else console.log('WARNING: without the VPN component (it needs Go, on Linux or macOS). Everything else is there.');

// The WorldLiveTV component, with the Python that runs it.
fs.mkdirSync(path.join(service, 'licenses'), { recursive: true });
const work = path.join(out, 'work'), missing = prepare(root, service, work);
fs.rmSync(work, { recursive: true, force: true });
if (missing) {
  fs.rmSync(path.join(service, 'python'), { recursive: true, force: true });
  console.log('WARNING: without the WorldLiveTV component (' + missing + '). Everything else is there.');
}

const r = spawnSync('ares-package', ['--no-minify', app, service, '-o', out], { stdio: 'inherit', shell: process.platform === 'win32' });
if (r.error) console.log('App ready in ' + out + '. Creating the ipk needs the LG tools: npm install -g @webos-tools/cli');
process.exitCode = r.error ? 0 : r.status;
