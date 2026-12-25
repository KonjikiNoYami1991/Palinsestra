// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
'use strict';
// Senza librerie di prova: gira anche col Node 12 delle TV del 2022.
const assert = require('assert');
const http = require('http');
const zlib = require('zlib');
const { M3uReader } = require('../service/m3u');
const { GuideReader, nowNext, time } = require('../service/guide');
const xtream = require('../service/xtream');
const { LocalServer } = require('../service/server');

const tests = [];
const test = (name, body) => tests.push([name, body]);
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
const stamp = (h) => new Date(Date.now() + h * 3600000).toISOString().replace(/[-:T]/g, '').slice(0, 14) + ' +0000';

function ask(url, options) {
  const o = options || {};
  return new Promise((done, failed) => {
    const req = http.request(url, { method: o.method || 'GET', headers: o.headers || {} }, (res) => {
      const parts = [];
      res.on('data', (c) => parts.push(c));
      res.on('end', () => { const text = Buffer.concat(parts).toString(); let json; try { json = JSON.parse(text); } catch (e) { /* testo */ } done({ status: res.statusCode, headers: res.headers, text, json }); });
    });
    req.on('error', failed);
    req.end(o.body);
  });
}

test('M3U: spezzata in qualunque punto dà lo stesso risultato', () => {
  const text = '\ufeff#EXTM3U url-tvg="http://g/a.xml,http://g/b.xml"\r\n'
    + '#EXTINF:-1 tvg-id="Uno.it" tvg-chno="5" tvg-logo="http://l/1.png" group-title="Italia, news",Perché no, dai\r\n'
    + '#EXTVLCOPT:http-user-agent=Speciale\r\nhttp://s/uno.m3u8|Referer=http%3A%2F%2Fr%2F\r\n'
    + '#EXTINF:-1,Senza gruppo\n#EXTGRP:Altro\nhttp://s/due\n'
    + '#EXTINF:-1,Protetto\n#KODIPROP:inputstream.adaptive.license_type=com.widevine.alpha\nhttp://s/tre.m3u8\n'
    + '#EXTINF:-1,Udp\nudp://@239.0.0.1:1\n#EXTINF:3600,Film\nhttp://s/film.mp4';
  const bytes = Buffer.from(text);
  const whole = new M3uReader();
  whole.write(bytes);
  const expected = whole.end();
  assert.deepStrictEqual(expected.guides, ['http://g/a.xml', 'http://g/b.xml']);
  assert.strictEqual(expected.skipped, 2);
  assert.deepStrictEqual(expected.entries.map((e) => [e.name, e.group, e.number, e.kind]), [['Perché no, dai', 'Italia, news', 5, 'hls'], ['Senza gruppo', 'Altro', null, null], ['Film', '', null, 'file']]);
  assert.deepStrictEqual(expected.entries[0].headers, { 'User-Agent': 'Speciale', Referer: 'http://r/' });
  assert.strictEqual(expected.entries[1].headers, null);
  for (let i = 1; i < bytes.length; i++) {
    const r = new M3uReader();
    r.write(bytes.slice(0, i));
    r.write(bytes.slice(i));
    assert.deepStrictEqual(r.end(), expected);
  }
});

test('guida: fusi, entità, pezzi e fine mancante', () => {
  assert.strictEqual(time('20261225203000 +0100'), Date.UTC(2026, 11, 25, 19, 30));
  assert.strictEqual(time('202612252030'), Date.UTC(2026, 11, 25, 20, 30));
  const xml = Buffer.from('<tv><programme start="' + stamp(-1) + '" stop="' + stamp(1) + '" channel="Uno.it"><title lang="it">Tizio &amp; Caio &#232;</title></programme>'
    + '<programme channel=\'Uno.it\' start=\'' + stamp(1) + '\'><title><![CDATA[Dopo <b>]]></title></programme><programme start="' + stamp(-1) + '" stop="' + stamp(1) + '" channel="Altro"><title>No</title></programme></tv>');
  for (let i = 1; i < xml.length; i += 7) {
    const g = new GuideReader(new Set(['uno.it']), Date.now());
    g.write(xml.slice(0, i));
    g.write(xml.slice(i));
    const found = g.end();
    assert.strictEqual(found.size, 1);
    const p = nowNext(found.get('uno.it'), 0, Date.now());
    assert.strictEqual(p.now.title, 'Tizio & Caio è');
    assert.strictEqual(p.next.title, 'Dopo <b>');
    assert.strictEqual(nowNext(found.get('uno.it'), 1.5, Date.now()).now, null);
  }
  assert.deepStrictEqual(nowNext(undefined, 0, Date.now()), { now: null, next: null });
});

test('Xtream Codes: indirizzi accettati', () => {
  assert.deepStrictEqual(xtream.login('tv.esempio.it:8080', 'u', 'p'), { base: 'http://tv.esempio.it:8080/', username: 'u', password: 'p' });
  assert.deepStrictEqual(xtream.fromLink('https://h/x/get.php?username=a&password=b&type=m3u_plus'), { base: 'https://h/x/', username: 'a', password: 'b' });
  assert.strictEqual(xtream.fromLink('https://h/lista.m3u'), null);
  assert.strictEqual(xtream.login('  ', 'u', 'p'), null);
});

test('dalla lista al flusso, col telefono', async () => {
  let agents = {}, denied = false;
  const up = http.createServer((req, res) => {
    const u = new URL(req.url, 'http://x');
    agents[u.pathname] = req.headers['user-agent'];
    const base = 'http://127.0.0.1:' + up.address().port;
    switch (u.pathname) {
      case '/vai': res.writeHead(302, { Location: '/lista.m3u' }); res.end(); return;
      case '/lista.m3u': res.end('#EXTM3U url-tvg="' + base + '/epg.gz"\n#EXTINF:-1 tvg-id="Uno.it",Uno\n#EXTVLCOPT:http-user-agent=Speciale\n' + base + '/hls/a.m3u8\n#EXTINF:-1,Due\n' + base + '/due\n#EXTINF:-1,Spento\n' + base + '/spento.ts\n'); return;
      case '/epg.gz': res.end(zlib.gzipSync('<tv><programme start="' + stamp(-1) + '" stop="' + stamp(1) + '" channel="uno.IT"><title>In onda</title></programme></tv>')); return;
      case '/hls/a.m3u8': res.setHeader('Content-Type', 'application/vnd.apple.mpegurl'); res.end('#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k?x=1"\n#EXTINF:2,\nseg 1.ts\n'); return;
      case '/hls/seg%201.ts': res.end('SEGMENTO'); return;
      case '/due': res.write(Buffer.alloc(376, 0x47)); return; // resta aperto, come una diretta
      case '/player_api.php':
        if (denied) { res.end('{"user_info":{"auth":0}}'); return; }
        switch (u.searchParams.get('action')) {
          case 'get_live_categories': res.end('[{"category_id":"1","category_name":"Sport"}]'); return;
          case 'get_live_streams': res.end('[{"num":7,"name":"Xt","stream_id":42,"category_id":"1","epg_channel_id":"x"},{"name":"rotto"}]'); return;
          default: res.end('{"user_info":{"auth":1,"status":"Active","allowed_output_formats":["ts"]}}'); return;
        }
      default: res.statusCode = 404; res.end();
    }
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const site = 'http://127.0.0.1:' + up.address().port;
  const s = new LocalServer();
  const { port, token } = await s.listen();
  const base = 'http://127.0.0.1:' + port + '/', headers = { Authorization: 'Bearer ' + token };
  const get = (p) => ask(base + p, { headers });
  const post = (p, data) => ask(base + p, { method: 'POST', headers, body: data ? JSON.stringify(data) : undefined });
  try {
    assert.strictEqual((await ask(base + 'tv/channels')).status, 401);
    assert.strictEqual((await ask(base + 'lists', { method: 'OPTIONS' })).status, 204);
    const bad = await post('check', { type: 'm3u', url: site + '/niente' });
    assert.strictEqual(bad.status, 502);
    assert.ok(!bad.text.includes(site));

    // Dal telefono: codice sbagliato, poi giusto.
    const phone = (await post('phone')).json;
    if (phone.urls) {
      const u = phone.urls[0];
      assert.ok((await ask(u + '/')).text.includes('Manda alla TV'));
      const add = (data) => ask(u + '/add', { method: 'POST', body: JSON.stringify(data) });
      const wrong = phone.code === '0000' ? '1111' : '0000';
      assert.strictEqual((await add({ code: wrong, type: 'm3u', url: site + '/vai' })).status, 400);
      const ok = await add({ code: phone.code, type: 'm3u', url: site + '/vai', name: 'Mia' });
      assert.deepStrictEqual(ok.json, { count: 3 });
      assert.deepStrictEqual((await get('phone')).json.lists, [{ type: 'm3u', name: 'Mia', url: site + '/vai' }]);
      for (let i = 0; i < 5; i++) await add({ code: wrong, type: 'm3u', url: site + '/vai' });
      assert.ok((await add({ code: phone.code, type: 'm3u', url: site + '/vai' })).json.message.startsWith('Troppi'));
      await ask(base + 'phone', { method: 'DELETE', headers });
      await assert.rejects(ask(u + '/'));
    }

    const lists = [{ type: 'm3u', name: 'Mia', url: site + '/vai' }, { type: 'xtream', name: 'X', server: site, username: 'u', password: 'p' }, { type: 'm3u', name: 'Rotta', url: site + '/niente' }];
    await post('lists', { lists });
    let all;
    for (let i = 0; i < 100; i++) { all = await get('tv/channels'); if (all.status === 200) break; await wait(20); }
    assert.deepStrictEqual(all.json.channels.map((c) => [c.name, c.number, c.kind]), [['Uno', null, 'hls'], ['Due', null, null], ['Spento', null, 'ts'], ['Xt', 7, 'ts']]);
    assert.strictEqual(all.json.numbered, true);
    assert.strictEqual(all.json.errors.length, 1);
    const [uno, due, spento, xt] = all.json.channels.map((c) => c.id);
    let now;
    for (let i = 0; i < 100; i++) { now = (await get('tv/now?ids=' + uno + ',' + due)).json; if (now[uno].now) break; await wait(20); }
    assert.strictEqual(now[uno].now.title, 'In onda');
    assert.strictEqual(now[due].now, null);

    // Con intestazioni proprie passa da qui, segmenti compresi.
    const a = (await get('tv/source?id=' + uno)).json;
    assert.ok(a.url.startsWith(base));
    const m3u8 = await ask(a.url);
    assert.strictEqual(agents['/hls/a.m3u8'], 'Speciale');
    assert.ok(/URI="relay\?/.test(m3u8.text));
    const segment = m3u8.text.split('\n').find((l) => l.startsWith('relay?'));
    assert.strictEqual((await ask(new URL(segment, a.url).href)).text, 'SEGMENTO');
    assert.strictEqual(agents['/hls/seg%201.ts'], 'Speciale');
    assert.strictEqual((await ask(a.url.replace(token, 'x'))).status, 401);
    // Gli altri vanno diretti; il formato si scopre aprendo.
    assert.deepStrictEqual((({ kind, url }) => ({ kind, url }))((await get('tv/source?id=' + due)).json), { kind: 'ts', url: site + '/due' });
    assert.strictEqual((await get('tv/source?id=' + xt)).json.url, site + '/live/u/p/42.ts');
    assert.strictEqual((await get('relay?id=' + spento)).status, 502);
    denied = true;
    assert.ok((await post('check', lists[1])).json.message.includes('utente o password'));
  } finally { s.close(); up.close(); }
});

(async () => {
  for (const [name, body] of tests) {
    try { await body(); } catch (e) { console.log('✗ ' + name + '\n' + e.stack); process.exit(1); }
  }
  console.log('+' + tests.length + ': All tests passed!');
  process.exit(0);
})();
