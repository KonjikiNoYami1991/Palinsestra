// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Prepara l'app per webOS e, se ci sono gli strumenti di LG, crea l'ipk:
//   npm install -g @webos-tools/cli
//   node tv/webos/build.js
// Con Go c'è anche la VPN (vpn/). Per quella serve Linux o macOS: Windows non
// conserva il permesso di esecuzione, e la TV non lo lascia cambiare.
'use strict';
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

const here = __dirname, root = path.join(here, '..', '..'), out = path.join(here, 'build');
const app = path.join(out, 'app'), service = path.join(out, 'service');

fs.rmSync(out, { recursive: true, force: true });
const copy = (from, to) => { fs.mkdirSync(path.dirname(to), { recursive: true }); fs.copyFileSync(from, to); };
for (const [from, to] of [[path.join(here, 'app'), app], [path.join(here, 'service'), service]]) for (const f of fs.readdirSync(from)) copy(path.join(from, f), path.join(to, f));
for (const f of ['tv.css', 'tv.js', 'extra.js', 'guide.js', 'probe.js', 'info.js', 'qr.js']) copy(path.join(root, 'tv', 'ui', f), path.join(app, 'tv', f));
for (const f of ['index.html', 'remote.css', 'remote.js']) copy(path.join(root, 'tv', 'remote', f), path.join(service, 'page', f));
for (const f of fs.readdirSync(path.join(root, 'data', 'lcn'))) if (f.endsWith('.json')) copy(path.join(root, 'data', 'lcn', f), path.join(service, 'page', 'lcn', f));
copy(path.join(root, 'third_party', 'mpegts', 'mpegts.js'), path.join(app, 'tv', 'mpegts.js'));
copy(path.join(root, 'third_party', 'mpegts', 'LICENSE'), path.join(app, 'tv', 'mpegts.LICENSE'));
copy(path.join(root, 'LICENSE'), path.join(app, 'LICENSE'));
// La stessa interfaccia del server, con il servizio interno al suo posto.
const page = fs.readFileSync(path.join(root, 'tv', 'ui', 'index.html'), 'utf8');
const script = '<script src="tv/tv.js"></script>';
if (!page.includes(script)) throw new Error('tv/ui/index.html è cambiato: aggiorna build.js');
fs.writeFileSync(path.join(app, 'tv.html'), page.replace(script, '<script src="host.js"></script>\n' + script).replace('</body>', '<script src="manage.js"></script>\n</body>'));

// Il componente della VPN: un programma nostro, statico, che il servizio avvia.
const helper = path.join(service, 'palinsestra-vpn');
const go = process.platform === 'win32' ? { status: 1 } : spawnSync('go', ['build', '-tags', 'noinstaller', '-trimpath', '-ldflags', '-s -w', '-o', helper, '.'], {
  cwd: path.join(root, 'vpn'), stdio: 'inherit', env: Object.assign({}, process.env, { GOOS: 'linux', GOARCH: 'arm', GOARM: '7', CGO_ENABLED: '0' }),
});
if (go.status === 0) {
  fs.chmodSync(helper, 0o755);
  // Le licenze di ciò che contiene: le stesse elencate nell'app.
  const licenses = path.join(root, 'app', 'assets', 'licenses');
  for (const f of ['wireguard-go.LICENSE', 'Apache-2.0', 'sing.LICENSE', 'go-krypto.LICENSE', 'go-lzo.LICENSE', 'go-camellia.LICENSE', 'lz4-go.LICENSE', 'go.LICENSE']) copy(path.join(licenses, f + '.txt'), path.join(service, 'licenses', f + '.txt'));
} else console.log('ATTENZIONE: senza il componente della VPN (serve Go, su Linux o macOS). Tutto il resto c\'è.');

const r = spawnSync('ares-package', ['--no-minify', app, service, '-o', out], { stdio: 'inherit', shell: process.platform === 'win32' });
if (r.error) console.log('App pronta in ' + out + '. Per creare l\'ipk servono gli strumenti di LG: npm install -g @webos-tools/cli');
process.exitCode = r.error ? 0 : r.status;
