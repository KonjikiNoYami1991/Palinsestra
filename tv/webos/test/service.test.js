// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
'use strict';
process.env.PALINSESTRA_LOGOS = 'no'; // nothing is downloaded from the real site
// The texts are checked in Italian, except where a test asks for the other language.
process.env.PALINSESTRA_LANG = 'it';
global.T = (en, it) => it;
// Without test libraries: it also runs with the Node 12 of 2022 TVs.
const assert = require('assert');
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const zlib = require('zlib');
const { M3uReader } = require('../service/m3u');
const { ListReader, toM3u } = require('../service/foreign');
const { GuideIds, GuideReader, nowNext, placeholder, time } = require('../service/guide');
const xtream = require('../service/xtream');
const { GuideSources, guidesOf, guidesText, parse, merged: mergedGuides } = require('../service/guide_sources');
const { LocalServer, bestGuides, cleanList } = require('../service/server');
const { History } = require('../service/history');
const { Lcn, nameKey, identityKey } = require('../service/lcn');
const { channelId, records, patched } = require('../service/sync');
const { clean, geoBlocked } = require('../service/marks');
const { merged } = require('../service/variants');
const { channelsOf, groupsOf, placed, shortest } = require('../service/view');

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
      res.on('end', () => { const text = Buffer.concat(parts).toString(); let json; try { json = JSON.parse(text); } catch (e) { /* text */ } done({ status: res.statusCode, headers: res.headers, text, json }); });
    });
    req.on('error', failed);
    req.end(o.body);
  });
}

test('M3U: split at any point gives the same result', () => {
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
  assert.strictEqual(expected.skipped, 0);
  assert.deepStrictEqual(expected.entries.map((e) => [e.name, e.group, e.number, e.kind]), [['Perché no, dai', 'Italia, news', 5, 'hls'], ['Senza gruppo', 'Altro', null, null], ['Protetto', '', null, 'hls'], ['Udp', '', null, 'ts'], ['Film', '', null, 'file']]);
  assert.strictEqual(expected.entries[2].drm, 'yes');
  assert.deepStrictEqual(expected.entries[0].headers, { 'User-Agent': 'Speciale', Referer: 'http://r/' });
  assert.strictEqual(expected.entries[1].headers, null);
  for (let i = 1; i < bytes.length; i++) {
    const r = new M3uReader();
    r.write(bytes.slice(0, i));
    r.write(bytes.slice(i));
    assert.deepStrictEqual(r.end(), expected);
  }
});

test('A list whose site says nothing does not hold up the others, and joins them when it answers', async () => {
  const row = (n) => '#EXTM3U\n#EXTINF:-1,' + n + '\nhttp://s/' + n + '.m3u8', held = [];
  const web = http.createServer((req, res) => { if (req.url.split('?')[0] === '/silent') held.push(res); else res.end(row(req.url.slice(1))); }), server = new LocalServer();
  await new Promise((done) => web.listen(0, '127.0.0.1', done));
  const site = 'http://127.0.0.1:' + web.address().port, { port, token } = await server.listen();
  const ask1 = async (method, path, data) => ask('http://127.0.0.1:' + port + '/' + path, { method, headers: { Authorization: 'Bearer ' + token }, body: data ? JSON.stringify(data) : undefined });
  const names = async (until) => { let r; for (let i = 0; i < 150; i++) { r = await ask1('GET', 'tv/channels'); if (r.status === 200 && until(r.json)) break; await wait(20); } return r.status === 200 ? [r.json.channels.map((c) => c.name).sort(), r.json.waiting, r.json.errors] : r.status; };
  server.patience = 150;
  const mute = { id: 'a'.repeat(16), type: 'm3u', name: 'Mute', url: site + '/silent' }, good = { id: 'b'.repeat(16), type: 'm3u', name: 'Good', url: site + '/one' };
  try {
    await ask1('POST', 'lists', { rev: 0, lists: [mute, good], load: true });
    assert.deepStrictEqual(await names(() => true), [['one'], ['Mute'], []]);
    // Whoever already has these channels is not sent them again, until others arrive.
    const { made } = (await ask1('GET', 'tv/channels')).json;
    assert.deepStrictEqual((await ask1('GET', 'tv/channels?have=' + made)).json, { same: true });
    held.pop().end(row('two'));
    assert.deepStrictEqual(await names((j) => j.channels.length > 1), [['one', 'two'], [], []]);
    assert.strictEqual((await ask1('GET', 'tv/channels?have=' + made)).json.channels.length, 2);
    // The link is corrected while the old one is still silent: what happens to the old one no longer matters.
    await ask1('POST', 'lists', { rev: server.rev, lists: [Object.assign({}, mute, { url: site + '/silent?2' }), good], load: true });
    await wait(100);
    for (let i = 0; i < 100 && !held.length; i++) await wait(20);
    await ask1('POST', 'lists', { rev: server.rev, lists: [Object.assign({}, mute, { url: site + '/three' }), good], load: true });
    assert.deepStrictEqual(await names((j) => j.channels.some((c) => c.name === 'three')), [['one', 'three'], [], []]);
    held.pop().destroy();
    await wait(200);
    assert.strictEqual(server.isOld(server.lists[0]), false);
    assert.deepStrictEqual(await names(() => true), [['one', 'three'], [], []]);
  } finally { for (const r of held) r.destroy(); server.close(); web.close(); }
});

test('"All" of every list: by number, one channel once, without a number at the end', () => {
  const server = new LocalServer(), row = (name, group, id, number) => ({ id: name + '/' + group, name, group, tvgId: id || '', number: number || null, kind: 'hls' });
  const put = (id, view, entries) => {
    const list = { id, name: id, url: 'http://x/' + id, type: 'm3u', view };
    server.lists.push(list);
    const all = merged(entries);
    server.data.set(id, { key: JSON.stringify([list.type, list.url, list.server, list.username, list.password]), at: 1, raw: null, entries: all, rules: undefined, guides: [], skipped: 0, error: null });
    return list;
  };
  server.lists = [];
  put('A', { sort: 'lcn:it', hidden: ['Via'] }, [
    row('Solo web', 'Tutti', '', 3), row('Canale 5', 'Tutti', 'Canale5.it'), row('Rai 1', 'Tutti', 'Rai1.it'),
    row('Rai 1 HD', 'HD', 'Rai1.it'), row('Solo web', 'HD'), row('La7', 'Via', 'La7.it')]);
  put('B', {}, [row('Zeta', 'Vari', '', 9), row('Alfa', 'Vari'), row('Beta', 'Vari', '', 2)]);
  server.compose();
  const { channels, playlists } = JSON.parse(server.answer);
  const names = (p) => p.channels.map((x) => channels[typeof x === 'number' ? x : x.at].name);
  assert.deepStrictEqual(playlists.map((p) => [p.name, p.order, names(p)]), [
    ['A', 'lcn', ['Rai 1', 'Canale 5', 'Solo web']], ['B', 'number', ['Beta', 'Zeta', 'Alfa']]]);
  // The versions of all the groups; they are swapped automatically only with the same tvg-id.
  assert.deepStrictEqual(playlists[0].channels[0].variants.map((v) => [v.name, v.safe]), [['Rai 1', true], ['Rai 1 HD', true]]);
  assert.deepStrictEqual(playlists[0].channels[2].variants.map((v) => v.safe), [true, false]);
});

test('YouTube and Twitch: recognised, never opened as streams', () => {
  const { officialOf } = require('../service/official');
  const uc = 'UCabcdefghijklmnopqrstuv';
  for (const [url, page, video] of [
    ['https://youtu.be/M7lc1UVf-VE?si=x', 'https://www.youtube.com/watch?v=M7lc1UVf-VE', 'M7lc1UVf-VE'],
    ['plugin://plugin.video.youtube/play/?video_id=M7lc1UVf-VE', 'https://www.youtube.com/watch?v=M7lc1UVf-VE', 'M7lc1UVf-VE'],
    ['https://www.youtube.com/embed/live_stream?channel=' + uc, 'https://www.youtube.com/channel/' + uc + '/live', undefined],
    ['https://www.youtube.com/@Qualcuno/live', 'https://www.youtube.com/@Qualcuno/live', undefined],
    ['https://www.twitch.tv/BobRoss', 'https://www.twitch.tv/bobross', undefined],
    ['https://player.twitch.tv/?video=v123', 'https://www.twitch.tv/videos/123', undefined],
    ['plugin://plugin.video.twitch/?mode=play&channel_name=bobross', 'https://www.twitch.tv/bobross', undefined],
  ]) { const o = officialOf(url); assert.deepStrictEqual([o && o.url, o && o.video], [page, video], url); }
  for (const url of ['https://www.youtube.com/api/manifest/hls/x.m3u8', 'https://www.youtube.com.esempio.it/watch?v=M7lc1UVf-VE', 'https://www.twitch.tv/directory', 'plugin://plugin.video.wltvhelper/?play/yt/x', 'http://s/1.ts', 'udp://@1']) assert.strictEqual(officialOf(url), null, url);
  const r = new M3uReader();
  r.write(Buffer.from('#EXTM3U\n#EXTINF:-1,Tubo\nplugin://plugin.video.youtube/play/?video_id=M7lc1UVf-VE\n#EXTINF:-1,Altro\nplugin://plugin.video.altro/x\n'));
  const found = r.end();
  assert.strictEqual(found.skipped, 1);
  assert.strictEqual(found.entries[0].official.service, 'YouTube');
});

test('official players: what they open, and names that are checked', async () => {
  const { officialOf } = require('../service/official'), { Youtube, sameChannel, playable } = require('../service/youtube'), twitch = require('../service/twitch');
  const what = (url) => { const o = officialOf(url); return [o.embed && o.embed.kind + ' ' + o.embed.id, o.user, o.name]; };
  assert.deepStrictEqual([
    'https://youtu.be/M7lc1UVf-VE', 'https://www.youtube.com/c/FRANCE24/live', 'https://www.youtube.com/france24english/live', 'https://www.youtube.com/@Qualcuno', 'https://www.youtube.com/user/prova',
    'https://www.twitch.tv/BobRoss', 'https://clips.twitch.tv/Un-Clip',
  ].map(what), [
    ['video M7lc1UVf-VE', undefined, undefined], [undefined, undefined, 'FRANCE24'], [undefined, undefined, 'france24english'], [undefined, undefined, 'Qualcuno'], [undefined, 'prova', undefined],
    ['live bobross', undefined, undefined], ['clip Un-Clip', undefined, undefined],
  ]);
  assert.strictEqual(officialOf('https://www.youtube.com/feed/live'), null);
  assert.deepStrictEqual([['FRANCE 24', 'FRANCE24'], ['فرانس 24 / FRANCE 24 Arabic', 'FRANCE24Arabic'], ['FRANCE 24 English', 'FRANCE24'], ['MUQDISHO TV', 'HornCableTV1']].map(([title, name]) => sameChannel(title, [name])), [true, true, false, false]);
  let asked = 0;
  const feed = http.createServer((req, res) => {
    asked++;
    if (!req.url.endsWith('user=prova')) { res.statusCode = 404; res.end(); return; }
    res.end('<feed><yt:channelId>abcdefghijklmnopqrstuv</yt:channelId><title>La Prova</title></feed>');
  });
  await new Promise((done) => feed.listen(0, '127.0.0.1', done));
  try {
    const y = new Youtube('http://127.0.0.1:' + feed.address().port + '/'), uc = 'UCabcdefghijklmnopqrstuv';
    assert.deepStrictEqual([await y.channelOf({ user: 'prova' }, ''), await y.channelOf({ name: 'prova' }, 'Altro'), await y.channelOf({ name: 'prova' }, 'La prova'), asked], [uc, null, uc, 1]);
    assert.strictEqual(await y.channelOf({ name: 'altro' }, 'altro'), null);
    assert.deepStrictEqual([playable('live', uc), playable('live', '"><x'), playable('clip', 'a'), twitch.playable('live', 'bobross'), twitch.playable('live', 'a/b')], [true, false, false, true, false]);
  } finally { feed.close(); }
});

test('a YouTube channel as a list: live stream and latest videos', async () => {
  const youtube = require('../service/youtube'), id = 'UCabcdefghijklmnopqrstuv', xml = fs.readFileSync(path.join(__dirname, '../../../packages/library_core/test/youtube_feed.xml'));
  const web = http.createServer((req, res) => { if (!/channel_id=UCabc|user=laprovac$/i.test(req.url)) res.statusCode = 404; res.end(res.statusCode === 404 ? '' : xml); });
  await new Promise((done) => web.listen(0, '127.0.0.1', done));
  const feed = 'http://127.0.0.1:' + web.address().port + '/', read = (link, name) => youtube.load(link, name, {}, feed);
  try {
    assert.deepStrictEqual(['https://youtube.com/@a', 'https://youtube.com.example.org/a', 'x'].map(youtube.isLink), [true, false, false]);
    const list = await read('https://www.youtube.com/channel/' + id);
    assert.deepStrictEqual([list.title, list.url], ['La "Prova" & C', 'https://www.youtube.com/channel/' + id]);
    assert.deepStrictEqual(list.entries.map((e) => [e.name, e.official.embed.kind, e.logo || '']), [['La "Prova" & C · LIVE', 'live', ''], ['Uno, "due" <tre>', 'video', 'https://i1.ytimg.com/vi/a/hq.jpg'], ['Secondo', 'video', '']]);
    assert.strictEqual((await read('https://www.youtube.com/@LaProvaC')).url, list.url);
    for (const link of ['https://www.youtube.com/@other', 'https://youtu.be/M7lc1UVf-VE', 'https://www.youtube.com/channel/UCzzzzzzzzzzzzzzzzzzzzzz']) await assert.rejects(read(link), /YouTube|youtube/);
  } finally { web.close(); }
});

test('YouTube: the open stream of the same channel comes first, in another group too', async () => {
  const list = '#EXTM3U\n#EXTINF:-1 tvg-id="f.fr" group-title="A",France 24\nhttps://www.youtube.com/c/FRANCE24/live\n#EXTINF:-1 tvg-id="f.en" group-title="A",France 24\nhttps://www.youtube.com/c/france24english/live\n'
    + '#EXTINF:-1 tvg-id="f.fr" group-title="B",France 24\nhttp://s/1.m3u8\n#EXTINF:-1 tvg-id="g.it" group-title="C",Gi\nhttps://youtu.be/M7lc1UVf-VE\n#EXTINF:-1 tvg-id="g.it" group-title="C",Gi\nhttp://s/2.m3u8\n';
  const web = http.createServer((req, res) => res.end(list)), server = new LocalServer();
  await new Promise((done) => web.listen(0, '127.0.0.1', done));
  try {
    const { port, token } = await server.listen(), headers = { Authorization: 'Bearer ' + token }, base = 'http://127.0.0.1:' + port + '/';
    await ask(base + 'lists', { method: 'POST', headers, body: JSON.stringify({ rev: 0, lists: [{ id: '0123456789abcdef', url: 'http://127.0.0.1:' + web.address().port + '/' }], devices: [], load: true }) });
    for (let i = 0; i < 100 && !(server.answer && JSON.parse(server.answer).channels.length); i++) await wait(50);
    const { channels, playlists } = JSON.parse(server.answer);
    assert.deepStrictEqual(channels.map((c) => c.twin), [channels[2].id, undefined, undefined, undefined]);
    assert.deepStrictEqual(channels[3].variants.map((v) => !!v.official), [false, true]);
    assert.deepStrictEqual(playlists[0].channels[0].variants.map((v) => !!v.official), [false, true]);
    const page = await ask(base + 'youtube?kind=live&id=UCabcdefghijklmnopqrstuv&token=' + token), no = await ask(base + 'youtube?kind=live&id=x&token=' + token);
    assert.deepStrictEqual([page.status, page.text.includes('live_stream?autoplay=1'), no.status], [200, true, 404]);
    assert.ok(page.text.includes('widget_referrer=https%3A%2F%2Forg.palinsestra.tv'));
    // Twitch's page has an address of its own, which does not say the token, and keeps the service open.
    assert.strictEqual(server.awaited, false);
    assert.strictEqual((await ask(base + 'tv/twitch?kind=live&id=a%2Fb', { headers })).status, 404);
    const given = JSON.parse((await ask(base + 'tv/twitch?kind=live&id=bobross&name=%3Cb%3E', { headers })).text).page, tw = await ask(base + given);
    assert.ok(server.awaited && tw.text.includes('parent=127.0.0.1') && !tw.text.includes('<b><b>') && !tw.text.includes(token));
    server.away.at -= 100000;
    assert.strictEqual(server.awaited, false);
    assert.deepStrictEqual([(await ask(base + given + '/here', { method: 'POST' })).status, server.awaited, (await ask(base + given + '/x')).status, (await ask(base + 'twitch/x')).status], [204, true, 404, 401]);
  } finally { server.close(); web.close(); }
});

test('the service stays as it is while Twitch has the place of the app', async () => {
  const Module = require('module'), load = Module._load, file = require.resolve('../service/service.js');
  let begin, cancel, held = 0;
  class Service {
    constructor() { this.activityManager = { create: (name, done) => { held++; done({ name }); }, complete: (a, o, done) => { held--; done(); } }; }
    register(name, on, off) { if (name === 'start') { begin = on; cancel = off; } }
  }
  Module._load = function (name, ...rest) { return name === 'webos-service' ? Service : load.call(this, name, ...rest); };
  try { require(file); } finally { Module._load = load; delete require.cache[file]; }
  const start = (uniqueToken) => new Promise((respond) => begin({ isSubscription: true, uniqueToken, respond }));
  const first = await start('a'), base = (r) => 'http://127.0.0.1:' + r.port + '/', every = global.setInterval;
  let look;
  await ask(base(first) + 'tv/twitch?kind=live&id=bobross', { headers: { Authorization: 'Bearer ' + first.token } });
  global.setInterval = (run) => { look = run; };
  try { cancel({ uniqueToken: 'a' }); } finally { global.setInterval = every; }
  assert.strictEqual(held, 1);
  const second = await start('b');
  assert.deepStrictEqual([second.port, second.token], [first.port, first.token]);
  look();
  assert.strictEqual(held, 0);
  // A while after that page has closed, as always: everything stops.
  const now = Date.now;
  Date.now = () => now() + 100000;
  try { cancel({ uniqueToken: 'b' }); } finally { Date.now = now; }
  const third = await start('c');
  assert.notStrictEqual(third.token, first.token);
  cancel({ uniqueToken: 'c' });
});

test('DRM mark from the playlist of the Palinsestra server', () => {
  const r = new M3uReader();
  r.write(Buffer.from('#EXTM3U\n#EXTINF:-1 x-palinsestra-drm="yes",Uno\nhttp://s/1\n#EXTINF:-1 x-palinsestra-drm="maybe",Due\nhttp://s/2\n#EXTINF:-1,Tre\nhttp://s/3\n'));
  assert.deepStrictEqual(r.end().entries.map((e) => e.drm), ['yes', 'maybe', undefined]);
});

test('guide: time zones, entities, pieces and missing end', () => {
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

test('guide: notices are not programmes', () => {
  const cases = require('../../../packages/epg_core/test/placeholders.json');
  for (const t of cases.notices) assert.ok(placeholder(t), t);
  for (const t of cases.programmes) assert.ok(!placeholder(t), t);
  const g = new GuideReader(new Set(['uno']), Date.now()), at = (h) => new Date(Date.now() + h * 3600000).toISOString().replace(/\D/g, '').slice(0, 14) + ' +0000';
  const one = (id, title) => '<programme channel="' + id + '" start="' + at(-1) + '" stop="' + at(1) + '"><title>' + title + '</title></programme>';
  g.write(Buffer.from('<tv>' + one('Uno.it', 'EPG non disponibile') + one('UNO.it', 'Film') + '</tv>'));
  assert.equal(g.end().get('uno')[0].title, 'Film');
});

test('guide: ids spelled in another way, repeated channels and logos', () => {
  const find = (guide, id) => { const ids = new GuideIds(); guide.forEach((g) => ids.add(g)); return ids.find(id); };
  // The same cases as packages/epg_core/test/guide_id_test.dart.
  assert.strictEqual(find(['Rai 1', 'RAI1'], 'rai1'), 'rai1');
  assert.strictEqual(find(['Mediaset.20.it'], 'mediaset20'), 'mediaset.20.it');
  assert.strictEqual(find(['PlutoAnime.it'], 'PlutoTvAnime.it'), 'plutoanime.it');
  assert.strictEqual(find(['SamsungPlutoTvFilm.it'], 'PlutoTvFilm.it'), null);
  assert.strictEqual(find(['RTL 102.5 TV'], 'rtl102.5tv'), 'rtl 102.5 tv');
  for (const id of ['rai1', 'rai3', 'rete44k', 'rtl102.5', 'ae']) assert.strictEqual(find(['Rai 1 +1', 'Rai 1 HD', 'Rai 3 TGR Lazio', 'Rai 2', 'Rete 4 4K', 'RTL 1025', 'A&E'], id), null);
  assert.strictEqual(find(['Rai1.fr'], 'rai1.it'), null);
  assert.strictEqual(find(['One.it', 'One.de'], 'one'), null);
  assert.strictEqual(find(['20.it'], '20'), null);
  assert.strictEqual(find(['20Mediaset.it'], 'mediaset20'), '20mediaset.it');
  const news = new GuideReader(new Set(['rainews24', 'same']), Date.now());
  news.write(Buffer.from('<tv><channel id="RaiNews.it"><display-name lang="it">Rai News 24</display-name></channel><channel id="a1"><display-name>Same</display-name></channel><channel id="a2"><display-name>Same</display-name></channel>'
    + ['RaiNews.it', 'a1', 'a2'].map((id) => '<programme channel="' + id + '" start="' + stamp(-1) + '" stop="' + stamp(1) + '"><title>Ora</title></programme>').join('') + '</tv>'));
  assert.deepStrictEqual([...news.end().keys()], ['rainews24']);

  const programme = (id, a, b, title) => '<programme channel="' + id + '" start="' + stamp(a) + '" stop="' + stamp(b) + '"><title>' + title + '</title></programme>';
  const xml = '<tv><channel id="Rai 1"><display-name>Rai 1</display-name><icon src="https://logo.example/1.png?a=1&amp;b=2"/></channel><channel id="RAI 1"/><channel id="Rai 1 +1"><icon src="https://logo.example/no.png"/></channel>'
    + programme('Rai 1', -1, 1, 'Ora') + programme('RAI 1', -1.01, 1, 'Ora') + programme('Rai 1 +1', 0, 2, 'No') + '</tv>';
  for (let i = 0; i < xml.length; i += 5) {
    const g = new GuideReader(new Set(['rai1', 'rai2']), Date.now());
    g.write(Buffer.from(xml.slice(0, i)));
    g.write(Buffer.from(xml.slice(i)));
    const found = g.end();
    assert.deepStrictEqual([...found.keys()], ['rai1']);
    assert.strictEqual(found.get('rai1').length, 1);
    assert.deepStrictEqual([...g.icons()], [['rai1', 'https://logo.example/1.png?a=1&b=2']]);
  }
});

test('guides by country: lists, check, choice and spare servers', async () => {
  const source = (name, urls) => '<source type="gen_xmltv"><description>' + name + '</description>' + urls.map((u) => '<url>' + u + '</url>').join('') + '</source>';
  const some = mergedGuides(parse('<!-- ' + source('Finta', ['http://a.example/f']) + ' --><sourcecat sourcecatname="Prova Ellada XMLTV">' + source('Italia - Base (xz)', ['http://a.example/it.xz', 'http://b.example/it.xz']) + source('Genikos', ['&quot;&gt;http://a.example/gr.xz']) + source('Casa', ['http://192.168.1.1/x', 'http://io:pw@a.example/x']) + source('Due', ['http://a.example/1.gz', 'http://a.example/2.gz']) + '</sourcecat>', 'x.sources.xml'));
  assert.deepStrictEqual(some.map((c) => [c.name, c.countries.join(), c.addresses.length]), [['Italia - Base', 'it', 2], ['Genikos', 'gr', 1], ['1.gz', 'gr', 1], ['2.gz', 'gr', 1]]);
  // More than one guide in a list's text, and a link with a space of its own.
  const text = 'http://a/1.xz | http://b/1.xz http://a/2 mia.xz';
  assert.deepStrictEqual(guidesOf(text), [['http://a/1.xz', 'http://b/1.xz'], ['http://a/2 mia.xz']]);
  assert.strictEqual(guidesText(guidesOf(text)), text);

  let base;
  const up = http.createServer((req, res) => {
    if (req.url === '/listing') res.end('[{"name":"x.md"},{"name":"nuova.sources.xml"}]');
    else if (req.url === '/nuova.sources.xml') res.end(source('Italia - Uno', [base + '/morto/uno.xml', base + '/uno.xml']) + source('Italia - Due', [base + '/morto/due.gz']));
    else if (req.url === '/uno.xml') res.end('<?xml version="1.0"?><tv><programme channel="uno.it" start="' + stamp(-1) + '" stop="' + stamp(1) + '"><title>Ora</title></programme></tv>');
    else if (req.url === '/lista') res.end('#EXTM3U\n#EXTINF:-1 tvg-id="uno.it",Uno\nhttp://s/1.ts\n');
    else { res.statusCode = 404; res.end(); }
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  base = 'http://127.0.0.1:' + up.address().port;
  const s = new LocalServer(), { port, token } = await s.listen(), list = cleanList({ type: 'm3u', url: base + '/lista', name: 'Mia' });
  s.changed = async () => {};
  s.guideList = new GuideSources(async () => null, { listing: base + '/listing', files: base + '/', local: true });
  const post = async (action, data) => { const r = await ask('http://127.0.0.1:' + port + '/manage/' + action, { method: 'POST', headers: { Authorization: 'Bearer ' + token }, body: JSON.stringify(Object.assign({ id: list.id }, data)) }); return r.status === 200 ? r.json : r.json.message; };
  try {
    s.lists = [list];
    s.refresh();
    await s.loading;
    const { countries } = await post('guideSources', {}), ids = countries[0].choices.map((c) => c.id);
    assert.deepStrictEqual([countries.length, countries[0].name, ids.length], [1, 'Italia', 2]);
    const { states } = await post('guideCheck', { ids });
    assert.deepStrictEqual(ids.map((id) => states[id].ok), [true, false]);
    assert.match(states[ids[1]].why, /404/);
    await post('guides', { pick: [ids[0]] });
    assert.strictEqual(s.lists[0].guide, base + '/uno.xml | ' + base + '/morto/uno.xml');
    await s.loading;
    assert.strictEqual(s.programmes.size, 1);
    assert.ok((await post('guideSources', {})).countries[0].choices[0].added);
    // The first server dies: the other is enough.
    await post('guides', { remove: (await post('settings', {})).guides[0].name });
    assert.strictEqual(s.lists[0].guide, undefined);
    // Several removed together: nothing of them is left.
    await post('guides', { url: base + '/uno.xml' });
    await post('guides', { url: base + '/altra.xml.gz' });
    await s.loading;
    assert.strictEqual(s.programmes.size, 1);
    await post('guides', { remove: (await post('settings', {})).guides.map((g) => g.name) });
    await s.loading;
    assert.deepStrictEqual([s.lists[0].guide, s.programmes.size], [undefined, 0]);
    s.guideList.alive.clear();
    await post('guides', { pick: [ids[0]] });
    await s.loading;
    assert.ok(s.lists[0].guide.startsWith(base + '/morto/'));
    assert.strictEqual(s.programmes.size, 1);
    assert.match(await post('guides', { pick: ['http://altro/'] }), /riapri/);
  } finally { up.close(); s.close && s.close(); }
});

test('guides compressed with xz', async () => {
  const { XzReader } = require('../service/xz');
  const { read } = require('../service/http');
  const files = path.join(__dirname, '../../../packages/epg_core/test/fixtures');
  const two = fs.readFileSync(path.join(files, 'two-streams.xz'));
  let once = '';
  for (let i = 0; i < 3000; i++) once += '<p n="' + i + '" k="' + (i * 7919) % 1000 + '"/>\n';
  const unpack = (bytes, step) => {
    const out = [], x = new XzReader((c) => out.push(c));
    for (let i = 0; i < bytes.length; i += step) x.write(bytes.slice(i, i + step));
    x.end();
    return Buffer.concat(out).toString();
  };
  for (const step of [1, 7, 1000, two.length]) assert.ok(unpack(two, step) === once + once);
  for (const cut of [5, 100, two.length - 20, two.length - 1]) assert.throws(() => unpack(two.slice(0, cut), 50), /troncato/);
  const damaged = Buffer.from(two);
  damaged[two.length - 400] ^= 4;
  assert.throws(() => unpack(damaged, 1000), /danneggiato/);
  const large = fs.readFileSync(path.join(files, 'large-dictionary.xz'));
  assert.throws(() => unpack(large, 1000), /memoria/);

  // From the network: the first pieces may be tiny, and it must not fill the memory.
  const up = http.createServer((req, res) => { res.write(two.slice(0, 3)); setTimeout(() => res.end(two.slice(3)), 30); });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  try {
    const url = 'http://127.0.0.1:' + up.address().port + '/g.xz', out = [];
    await read(url, {}, (c) => out.push(c));
    assert.ok(Buffer.concat(out).toString() === once + once);
    await assert.rejects(read(url, { max: 1000 }, () => {}), /troppo grande/);
  } finally { up.close(); }
});

test('Xtream Codes: accepted addresses', () => {
  assert.deepStrictEqual(xtream.login('tv.esempio.it:8080', 'u', 'p'), { base: 'http://tv.esempio.it:8080/', username: 'u', password: 'p' });
  assert.deepStrictEqual(xtream.fromLink('https://h/x/get.php?username=a&password=b&type=m3u_plus'), { base: 'https://h/x/', username: 'a', password: 'b' });
  assert.strictEqual(xtream.fromLink('https://h/lista.m3u'), null);
  assert.strictEqual(xtream.login('  ', 'u', 'p'), null);
});

test('from the list to the stream', async () => {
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
      case '/due': res.write(Buffer.alloc(376, 0x47)); return; // it stays open, like a live stream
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

    const lists = [{ type: 'm3u', name: 'Mia', url: site + '/vai' }, { type: 'xtream', name: 'X', server: site, username: 'u', password: 'p' }, { type: 'm3u', name: 'Rotta', url: site + '/niente' }];
    await post('lists', { rev: 0, lists, load: true });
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
    assert.strictEqual((await get('tv/guide-state')).json.sources, 2); // the list and Xtream
    const range = (a, b) => '&from=' + new Date(Date.now() + a * 3600000).toISOString() + '&to=' + new Date(Date.now() + b * 3600000).toISOString();
    const grid = (await get('tv/guide?ids=' + uno + ',' + due + range(0, 2))).json;
    assert.deepStrictEqual([grid[uno].map((p) => p.title), grid[due]], [['In onda'], []]);
    assert.deepStrictEqual((await get('tv/guide?ids=' + uno + range(2, 4))).json[uno], []);

    // With headers of its own it goes through here, segments included.
    const a = (await get('tv/source?id=' + uno)).json;
    assert.ok(a.url.startsWith(base));
    const m3u8 = await ask(a.url);
    assert.strictEqual(agents['/hls/a.m3u8'], 'Speciale');
    assert.ok(/URI="relay\?/.test(m3u8.text));
    const segment = m3u8.text.split('\n').find((l) => l.startsWith('relay?'));
    assert.strictEqual((await ask(new URL(segment, a.url).href)).text, 'SEGMENTO');
    assert.strictEqual(agents['/hls/seg%201.ts'], 'Speciale');
    assert.strictEqual((await ask(a.url.replace(token, 'x'))).status, 401);
    // The others go direct; the format is found out by opening.
    assert.deepStrictEqual((({ kind, url }) => ({ kind, url }))((await get('tv/source?id=' + due)).json), { kind: 'ts', url: site + '/due' });
    assert.strictEqual((await get('tv/source?id=' + xt)).json.url, site + '/live/u/p/42.ts');
    assert.strictEqual((await get('relay?id=' + spento)).status, 502);
    denied = true;
    assert.ok((await post('check', lists[1])).json.message.includes('utente o password'));
  } finally { s.close(); up.close(); }
});

test('LCN: names, prefixes and tvg-id', () => {
  const lcn = new Lcn('http://127.0.0.1:1/');
  const of = (n, id, sort) => lcn.table(sort || 'lcn:it').of(n, id);
  for (const [name, n] of [['Rai 1', 1], ['RAI1 ᴴᴰ', 1], ['IT: Rai 1 FHD', 1], ['IT | Canale 5 (HD)', 5], ['Rai 3 TGR Lazio', 3], ['LA7', 7], ['La7 Cinema HD', 29], ['HGTV - Home & Garden TV HD', 56], ['20 Mediaset', 20],
    ['Rai 1 +1', null], ['Rai 10', null], ['Canale 50', null], ['', null], ['Telelombardia', null]]) assert.strictEqual(of(name), n, name);
  assert.strictEqual(of('Primo canale', 'Rai1.it'), 1);
  assert.strictEqual(of('Primo canale', 'Rai1.it@HD'), 1);
  // The region wins over the national numbers, which stay.
  for (const [sort, name, n] of [['lcn:it/lombardia', 'Telelombardia HD', 10], ['lcn:it/lombardia', 'Rai 1', 1], ['lcn:it/lazio', 'Teleuniverso', 12], ['lcn:it/boh', 'Rai 1', 1],
    ['lcn:fr', 'FR | L\'Équipe', 21]]) assert.strictEqual(of(name, '', sort), n, sort + ' ' + name);
  assert.strictEqual(lcn.table('list'), null);
  assert.strictEqual(lcn.table('lcn:zz'), null);
  assert.strictEqual(lcn.options()[0].items.length, 20);
  // Overseas: a numbering all of its own, without the mainland's.
  for (const [sort, name, n] of [['lcn:fr/martinique', 'Martinique La Première', 1], ['lcn:fr/martinique', 'France 2', 4], ['lcn:fr/martinique', 'TF1', null], ['lcn:fr', 'BFM Lyon Métropole', 30]]) assert.strictEqual(of(name, '', sort), n, sort + ' ' + name);
  // Whoever only has a similar name stays without a number: another country, or a (perhaps web-only) version of
  // the channel.
  for (const [sort, name, id, n] of [['lcn:it', 'Boing', 'Boing.es', null], ['lcn:it', 'Boing', 'Boing.it', 40], ['lcn:it', 'Sportitalia Plus', 'Sportitalia.it', null], ['lcn:it', 'Sportitalia', 'Sportitalia.it', 60],
    ['lcn:it', 'Rai 1 +1', 'Rai1.it', null], ['lcn:fr', 'ARTE', 'ARTE.de', null]]) assert.strictEqual(of(name, id, sort), n, sort + ' ' + name + ' ' + id);
  // Where regions do not exist it says so, and likewise for countries without numbers.
  const hongKong = lcn.options().find((c) => c.name === 'Hong Kong');
  assert.strictEqual(hongKong.items.length, 1);
  assert.ok(hongKong.note.includes('una sola numerazione'));
  for (const name of ['Svizzera', 'Regno Unito']) assert.ok(lcn.none().some((c) => c.name === name), name);
  assert.strictEqual(lcn.table('lcn:gb'), null);
});

test('LCN: only more recent countries are downloaded, and wrong data are ignored', async () => {
  const asked = [], line = (name) => ({ name, updated: '2999-01-01', prefixes: ['xx'], regions: {}, channels: { 7: ['Prova'] } });
  const files = { index: { countries: [{ code: 'it', updated: '2000-01-01' }, { code: 'xx', updated: '2999-01-01' }, { code: 'fr', updated: '2999-01-01' }] }, xx: line('Nuovo'), fr: Object.assign(line('Rotto'), { channels: { 0: ['a'] } }) };
  const up = http.createServer((req, res) => { const f = req.url.slice(1, -5); asked.push(f); res.end(JSON.stringify(files[f])); });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  try {
    const lcn = new Lcn('http://127.0.0.1:' + up.address().port + '/');
    await lcn.update();
    await lcn.update();
    assert.deepStrictEqual(asked, ['index', 'xx', 'fr']);
    assert.strictEqual(lcn.table('lcn:xx').of('Prova'), 7);
    assert.strictEqual(lcn.table('lcn:fr').of('TF1'), 1);
  } finally { up.close(); }
});

test('equal and different names: the same cases as library_core', () => {
  const cases = JSON.parse(fs.readFileSync(path.join(__dirname, '../../../packages/library_core/test/names.json'), 'utf8'));
  for (const [name, plain, geo] of cases.marks) assert.deepStrictEqual([clean(name), geoBlocked(name)], [plain, geo], name);
  delete cases.marks;
  for (const kind of Object.keys(cases)) for (const [a, b] of cases[kind]) {
    assert.strictEqual(nameKey(a) === nameKey(b), kind === 'same', a + ' / ' + b);
    assert.strictEqual(identityKey(a) === identityKey(b), kind !== 'different', a + ' / ' + b);
  }
});

test('JSON and XML lists: the same cases as library_core', () => {
  const cases = JSON.parse(fs.readFileSync(path.join(__dirname, '../../../packages/library_core/test/foreign_lists.json'), 'utf8'));
  for (const c of cases) {
    const read = () => toM3u(c.text, c.base || 'http://x.it/');
    if (c.error) assert.throws(read, (e) => e.message === c.error, c.name);
    else assert.strictEqual(read(), c.m3u, c.name);
  }
  const deep = (a, b) => () => toM3u(a.repeat(5000) + b.repeat(5000));
  assert.throws(deep('[', ']'), /livelli/);
  assert.throws(deep('<a>', '</a>'), /livelli/);
  // In pieces, with the beginning split too.
  const reader = new ListReader('http://x.it/');
  for (const b of Buffer.from('\ufeff\n[{"name":"Città","url":"http://x.it/1.m3u8"}]')) reader.write(Buffer.from([b]));
  assert.deepStrictEqual(reader.end().entries.map((e) => [e.name, e.url, e.kind]), [['Città', 'http://x.it/1.m3u8', 'hls']]);
  const plain = new ListReader();
  plain.write(Buffer.from('#EXTM3U\n#EXTINF:-1,Uno\nhttp://x.it/1\n'));
  assert.strictEqual(plain.end().entries.length, 1);
});

test('double channels: only once, with the variants', () => {
  const make = (list) => merged(list.map(([name, tvgId, group], i) => ({ id: String(i), name, tvgId: tvgId || '', group: group || 'G' })));
  const names = (list) => make(list).map((e) => (e.variants || [e]).map((v) => v.name).join('+'));
  assert.deepStrictEqual(names([['Rai 1', 'Rai1.it'], ['Rai 2'], ['Rai 1 HD'], ['Rai Uno', 'rai1.it'], ['Rai 1', '', 'Altro']]), ['Rai 1+Rai 1 HD+Rai Uno', 'Rai 2', 'Rai 1']);
  assert.deepStrictEqual(names([['Rai 3', 'a'], ['Rai 3', 'b'], ['Canale 5', 'c'], ['Canale 5 +1', 'c']]), ['Rai 3', 'Rai 3', 'Canale 5', 'Canale 5 +1']);
  // An order saved on what is now a variant applies to the channel.
  const all = make([['Uno'], ['Due'], ['Due HD']]);
  assert.deepStrictEqual(channelsOf({ name: 'G', entries: all }, { channels: { $G: ['2'] } }, null).map((e) => e.name), ['Due', 'Uno']);
});

test('sync: ordered channels are recognised by name', () => {
  const put = patched({ id: 'aaaaaaaaaaaaaaaa', type: 'm3u', url: 'http://x/l' }, { sort: 'lcn:it', channels: { G: ['Due\n0', 'Uno\n1'] } });
  const entries = [['Uno', 0], ['Uno', 1], ['Due', 0]].map(([name, copy]) => ({ id: channelId(put.id, 'G', name, copy), name, copy }));
  assert.deepStrictEqual(put.view.channels.$G, [entries[2].id, entries[1].id]);
  assert.deepStrictEqual(records([put], () => entries)[0].channels, { G: ['Due\n0', 'Uno\n1'] });
  assert.strictEqual(records([put], () => null)[0].channels, undefined);
});

test('order: only what is needed is saved and new entries go to the end', () => {
  const keys = ['a', 'b', 'c', 'd', 'e'];
  let now = keys, first = [];
  for (const [key, to] of [['e', 0], ['a', -1], ['c', 1], ['c', 3], ['b', 2], ['d', 0], ['e', 4]]) {
    first = shortest(keys, placed(keys, first, key, to));
    now = now.filter((k) => k !== key);
    now.splice(to < 0 ? now.length : to, 0, key);
    assert.deepStrictEqual(groupsOf(keys.map((k) => ({ group: k })), { groups: first }).map((g) => g.name), now);
  }
  assert.deepStrictEqual(shortest(keys, placed(keys, [], 'd', 0)), ['d']);
  assert.deepStrictEqual(shortest(keys, placed(keys, ['d'], 'd', 3)), []);
});

test('of many guides those of the visible countries are kept', () => {
  const urls = 'AL1 AR1 DE1 ES1 FR1 HU1 IT1 PT1 US1'.split(' ').map((c) => 'https://epg.example.com/files/epg_ripper_' + c + '.xml.gz');
  const best = bestGuides(urls, [[{ tvgId: 'Rai1.it' }, { tvgId: 'Rai2.it@HD' }, { tvgId: 'TF1.fr' }, { tvgId: '' }]]);
  assert.strictEqual(best.length, 6);
  assert.deepStrictEqual(best.slice(0, 2), [urls[6], urls[4]]);
  assert.deepStrictEqual(bestGuides(urls.slice(0, 3), []), urls.slice(0, 3));
});

test('groups and order from the phone, kept when the list changes', async () => {
  let extra = '', reads = 0;
  const up = http.createServer((req, res) => {
    reads++;
    const line = (g, n) => '#EXTINF:-1 group-title="' + g + '",' + n + '\nhttp://s/' + encodeURIComponent(n) + '.ts\n';
    res.end('#EXTM3U\n' + line('Film', 'Zeta') + line('Italia', 'Telelocale') + line('Italia', 'Canale 5 HD') + line('Italia', 'Rai 1') + line('Sport', 'Gol') + extra);
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const s = new LocalServer();
  s.lcn = new Lcn('http://127.0.0.1:1/');
  s.changed = async () => { s.rev++; };
  await s.listen();
  const seen = () => JSON.parse(s.answer).channels.map((c) => c.name);
  try {
    await s.add({ type: 'm3u', url: 'http://127.0.0.1:' + up.address().port + '/' });
    assert.strictEqual(reads, 1, 'letta una volta sola');
    const id = s.lists[0].id;
    assert.deepStrictEqual(seen(), ['Zeta', 'Telelocale', 'Canale 5 HD', 'Rai 1', 'Gol']);
    await s.place({ id, key: 'Sport', to: 0 });
    await s.show({ id, key: 'Film', shown: false });
    await s.sort({ id, sort: 'lcn:it' });
    assert.deepStrictEqual(seen(), ['Gol', 'Rai 1', 'Canale 5 HD', 'Telelocale']);
    assert.deepStrictEqual(JSON.parse(s.answer).channels.map((c) => c.number), [null, 1, 5, null]);
    const italia = (await s.channels({ id, group: 'Italia' })).items;
    await s.place({ id, group: 'Italia', key: italia[2].key, to: 0 });
    assert.deepStrictEqual(seen(), ['Gol', 'Telelocale', 'Rai 1', 'Canale 5 HD']);
    assert.strictEqual(reads, 1, 'le scelte non riscaricano niente');
    assert.deepStrictEqual((await s.groups({ id, q: 'ital' })).items, [{ key: 'Italia', name: 'Italia', count: 3, shown: true }]);

    extra = '#EXTINF:-1 group-title="Italia",Nuovo\nhttp://s/n.ts\n#EXTINF:-1 group-title="Extra",Altro\nhttp://s/x.ts\n';
    s.refresh(true);
    await s.loading;
    assert.deepStrictEqual(seen(), ['Gol', 'Telelocale', 'Rai 1', 'Canale 5 HD', 'Nuovo', 'Altro']);
    // What is saved comes back the same after a restart.
    assert.deepStrictEqual(cleanList(JSON.parse(JSON.stringify(s.lists[0]))), s.lists[0]);
    await s.show({ id, q: '', shown: false });
    assert.deepStrictEqual(seen(), []);
    await s.show({ id, keys: ['Sport', 'Extra', 'mai visto'], shown: true });
    assert.deepStrictEqual(seen(), ['Gol', 'Altro']);
    await s.show({ id, keys: ['Sport'], shown: false });
    await s.show({ id, q: 'extra', shown: true });
    await s.place({ id, reset: true });
    await s.sort({ id, sort: 'list' });
    await s.show({ id, shown: true });
    assert.strictEqual(s.lists[0].view, undefined);
  } finally { s.close(); up.close(); }
});

test('WorldLiveTV has its guide by itself, downloaded once', async () => {
  // With the component: the module looks for it only once, so a fresh copy of the service.
  const drop = () => { for (const k of Object.keys(require.cache)) if (k.includes(path.join('webos', 'service'))) delete require.cache[k]; };
  process.env.PALINSESTRA_WLTV_PYTHON = process.execPath;
  drop();
  const { LocalServer } = require('../service/server'), { GUIDES } = require('../service/wltv'), { GuideCache } = require('../service/guide_cache');
  delete process.env.PALINSESTRA_WLTV_PYTHON;
  drop();
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'guide-')), asked = [];
  let broken = false;
  const at = (h) => new Date(Date.now() + h * 3600000).toISOString().replace(/[-:T]/g, '').slice(0, 14) + ' +0000';
  const show = (id, title) => `<programme channel="${id}" start="${at(-1)}" stop="${at(1)}"><title>${title}</title></programme>`;
  const up = http.createServer((req, res) => {
    asked.push(req.url);
    if (req.url === '/l') { res.end('#EXTM3U\n' + ['rai1', 'k2', 'PlutoTvAnime.it'].map((id) => `#EXTINF:-1 tvg-id="${id}",${id}\nplugin://plugin.video.wltvhelper/?play/x/${id}\n`).join('')); return; }
    if (broken || req.url === '/off') { res.statusCode = 429; res.end(); return; }
    res.end('<tv>' + (req.url === '/wltv' ? show('rai1', 'Tg1') + show('PlutoAnime.it', 'Naruto') : show('Rai1.it', 'Altro') + show('K2.it', 'Cartoni')) + '</tv>');
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const base = 'http://127.0.0.1:' + up.address().port;
  GUIDES.splice(0, 2, [base + '/wltv'], [base + '/off', base + '/rytec']);
  const start = async (list) => {
    const s = new LocalServer();
    s.changed = async () => { s.rev++; };
    s.wltv = { start: () => Promise.resolve(), learn() {}, mark: () => undefined, close() {}, version: 0 };
    s.guideCache = new GuideCache([dir]);
    await s.listen();
    if (list) { s.lists = [list]; await s.refresh(); } else await s.add({ type: 'm3u', url: base + '/l' });
    await s.loading;
    return s;
  };
  const titles = (s) => ['rai1', 'k2', 'plutotvanime.it'].map((id) => ((s.programmes.get(id) || [])[0] || {}).title);
  let s = await start();
  try {
    assert.deepStrictEqual(titles(s), ['Tg1', 'Cartoni', 'Naruto']);
    assert.deepStrictEqual(asked.filter((u) => u !== '/l'), ['/wltv', '/off', '/rytec']);
    const list = s.lists[0];
    assert.ok((await s.settings({ id: list.id })).guides[0].name.startsWith('WorldLiveTV: '));
    // Switched on again: the list is read, the guides are those kept.
    s.close();
    asked.length = 0;
    s = await start(list);
    assert.deepStrictEqual(titles(s), ['Tg1', 'Cartoni', 'Naruto']);
    assert.deepStrictEqual(asked, ['/l']);
    // Updated by hand with the sites down: nothing is lost.
    broken = true;
    await s.refresh({});
    await s.loading;
    assert.deepStrictEqual(titles(s), ['Tg1', 'Cartoni', 'Naruto']);
    // A guide chosen by the user takes their place.
    broken = false;
    s.lists[0] = Object.assign({}, list, { guide: base + '/rytec' });
    await s.refresh();
    await s.loading;
    assert.deepStrictEqual(titles(s), ['Altro', 'Cartoni', undefined]);
  } finally { s.close(); up.close(); fs.rmSync ? fs.rmSync(dir, { recursive: true, force: true }) : 0; }
});

test('management from the phone', async () => {
  let refuse = false;
  const up = http.createServer((req, res) => {
    const u = new URL(req.url, 'http://x');
    if (u.pathname === '/player_api.php') {
      const action = u.searchParams.get('action');
      res.end(refuse ? '{"user_info":{"auth":0}}' : action === 'get_live_categories' ? '[]' : action === 'get_live_streams' ? '[{"name":"Xt","stream_id":1}]' : '{"user_info":{"auth":1}}');
    } else if (u.pathname === '/segreto/lista.m3u') res.end('#EXTM3U\n#EXTINF:-1,Uno\nhttp://s/1.ts\n#EXTINF:-1,Due\nhttp://s/2.ts\n');
    else { res.statusCode = 404; res.end(); }
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const site = 'http://127.0.0.1:' + up.address().port;
  const s = new LocalServer();
  const { port, token } = await s.listen();
  const tv = (method, p, data) => ask('http://127.0.0.1:' + port + '/' + p, { method, headers: { Authorization: 'Bearer ' + token }, body: data && JSON.stringify(data) });
  // The TV's page: it saves what arrives and confirms it.
  const saved = { rev: 0, lists: [], devices: [] };
  let following = true;
  const follow = (async () => { while (following) { const r = (await tv('GET', 'remote?rev=' + saved.rev)).json; if (following) Object.assign(saved, { rev: r.rev, lists: r.lists, devices: r.devices }); } })().catch(() => {});
  try {
    const pair = await tv('POST', 'pair');
    if (pair.status !== 200) return; // machine without a network
    const { code, urls } = pair.json;
    assert.ok(/^\d{6}$/.test(code));
    const home = 'http://127.0.0.1:' + new URL(urls[0]).port + '/';
    // All in one response, and the browser runs only the page's code.
    const page = await ask(home);
    assert.ok(page.status === 200 && !/<script src|<link/.test(page.text));
    const code1 = page.text.match(/<script>([\s\S]*)<\/script>/)[1];
    assert.ok(page.headers['content-security-policy'].includes('sha256-' + require('crypto').createHash('sha256').update(code1).digest('base64')));
    let key = '';
    const phone = (p, data) => ask(home + p, { method: data ? 'POST' : 'GET', headers: { Authorization: 'Bearer ' + key, 'User-Agent': 'Mozilla (iPhone)' }, body: data && JSON.stringify(data) });

    // Without the right code nothing can be seen or touched.
    assert.strictEqual((await phone('api/state')).status, 401);
    assert.strictEqual((await phone('api/add', { type: 'm3u', url: site })).status, 401);
    assert.strictEqual((await phone('api/state?token=' + token)).status, 401);
    const wrong = code === '000000' ? '111111' : '000000';
    assert.strictEqual((await phone('login', { code: wrong })).status, 400);
    key = (await phone('login', { code })).json.token;
    assert.deepStrictEqual(saved.devices.map((d) => d.name), ['iPhone']);
    assert.ok(!JSON.stringify(saved).includes(key));
    assert.strictEqual((await phone('login', { code })).status, 400, 'il codice vale una volta');
    assert.strictEqual((await phone('api/constructor', {})).status, 404);

    let r = await phone('api/add', { type: 'm3u', name: 'Mia', url: site + '/segreto/lista.m3u?token=xyz' });
    assert.strictEqual(r.status, 200, r.text);
    assert.strictEqual(saved.lists[0].name, 'Mia');
    r = await phone('api/add', { type: 'xtream', name: 'X', server: site, username: 'utente', password: 'parola' });
    assert.strictEqual(r.json.lists.length, 2);
    assert.ok(!/segreto|xyz|utente|parola/.test(r.text), 'mai credenziali');
    assert.strictEqual((await phone('api/add', { type: 'm3u', url: site + '/no' })).status, 400);
    const [mia, x] = saved.lists.map((l) => l.id);
    for (let i = 0; i < 100 && (await phone('api/state')).json.loading; i++) await wait(20);
    assert.deepStrictEqual((await phone('api/state')).json.lists.map((l) => l.count), [2, 1]);

    // Name and order change without asking for the credentials again.
    r = await phone('api/edit', { id: x, name: 'Nuova' });
    assert.strictEqual(saved.lists[1].password, 'parola');
    assert.strictEqual(r.json.lists[1].name, 'Nuova');
    assert.ok((await phone('api/edit', { id: x, server: 'altro.it' })).json.message.includes('password'));
    refuse = true;
    assert.strictEqual((await phone('api/edit', { id: x, password: 'sbagliata' })).status, 400);
    assert.strictEqual(saved.lists[1].password, 'parola');
    await phone('api/move', { id: x, to: 0 });
    assert.deepStrictEqual(saved.lists.map((l) => l.id), [x, mia]);
    r = await phone('api/edit', { id: x, enabled: false });
    assert.strictEqual(r.json.lists[0].enabled, false);
    for (let i = 0; i < 100 && (await tv('GET', 'tv/channels')).status !== 200; i++) await wait(20);
    assert.deepStrictEqual((await tv('GET', 'tv/channels')).json.channels.map((c) => c.name), ['Uno', 'Due']);
    await phone('api/remove', { id: x });
    assert.deepStrictEqual(saved.lists.map((l) => l.id), [mia]);

    // A browser cannot sync: it would read the passwords.
    assert.strictEqual((await phone('api/pull', {})).status, 400);
    const door2 = (await tv('POST', 'pair')).json;
    const app = (await phone('login', { code: door2.code, name: 'App', app: true })).json.token;
    const sync = (p, data) => ask(home + p, { method: 'POST', headers: { Authorization: 'Bearer ' + app }, body: JSON.stringify(data) });
    assert.strictEqual(saved.devices[1].app, true);
    await tv('POST', 'lists', { rev: saved.rev, lists: saved.lists, devices: saved.devices, load: true });
    for (let i = 0; i < 100 && (await phone('api/state')).json.loading; i++) await wait(20);
    r = (await sync('api/pull', {})).json;
    assert.strictEqual(r.lists[0].link.url, saved.lists[0].url);
    assert.deepStrictEqual((await sync('api/pull', { known: r.stamp })).json, { same: true });
    await sync('api/put', { op: 'p1', list: { id: mia, name: 'Dall\'app' } });
    assert.strictEqual(saved.lists[0].name, 'Dall\'app');
    assert.strictEqual(saved.lists[0].url, r.lists[0].link.url);
    await sync('api/put', { op: 'p2', list: { id: 'abababababababab', name: 'Altra', enabled: false, link: { type: 'm3u', url: 'http://x.it/l' }, hidden: ['Film'] } });
    await sync('api/order', { op: 'p3', ids: ['abababababababab', mia] });
    assert.deepStrictEqual(saved.lists.map((l) => l.name), ['Altra', 'Dall\'app']);
    assert.deepStrictEqual((await sync('api/pull', {})).json.lists[0].hidden, ['Film']);
    await phone('api/remove', { id: 'abababababababab' });

    // A TV page left behind does not erase the edits.
    await tv('POST', 'lists', { rev: 0, lists: [], devices: [] });
    assert.strictEqual((await phone('api/state')).json.lists.length, 1);
    // With the devices removed from the TV, the port closes.
    await tv('POST', 'lists', { rev: saved.rev, lists: saved.lists, devices: [] });
    const after = await phone('api/state').catch(() => ({ status: 401 }));
    assert.strictEqual(after.status, 401);

    // Too many wrong codes: then not even the right one is valid.
    const again = (await tv('POST', 'pair')).json;
    const door = 'http://127.0.0.1:' + new URL(again.urls[0]).port + '/login';
    const attempt = (c) => ask(door, { method: 'POST', body: JSON.stringify({ code: c }) });
    for (let i = 0; i < 5; i++) await attempt(again.code === '000000' ? '111111' : '000000');
    assert.ok((await attempt(again.code)).json.message.startsWith('Troppi'));
    await tv('DELETE', 'pair');
    await assert.rejects(attempt(again.code));

    // The only device unlinks itself: it receives the confirmation, then the port closes and its
    // token is no longer valid even if the TV is late in saving.
    const last = (await tv('POST', 'pair')).json;
    const at = 'http://127.0.0.1:' + new URL(last.urls[0]).port;
    const pass = (await ask(at + '/login', { method: 'POST', body: JSON.stringify({ code: last.code }) })).json.token;
    await tv('DELETE', 'pair');
    const left = await ask(at + '/api/leave', { method: 'POST', headers: { Authorization: 'Bearer ' + pass }, body: '{}' });
    assert.strictEqual(left.status, 200);
    assert.deepStrictEqual(saved.devices, []);
    await wait(100);
    await assert.rejects(ask(at + '/hello'));
  } finally { following = false; s.close(); up.close(); await follow; }
});

test('parental control: PIN, blocks, phone and attempt limit', async () => {
  let cut = false;
  const up = http.createServer((req, res) => {
    const at = 'http://' + req.headers.host;
    if (req.url === '/l.m3u') res.end(['Uno|News', 'Due|News', 'Tre|Bambini', 'Notte|Adulti', 'Uno|Altri'].map((x, i) => '#EXTINF:-1 tvg-id="' + (x.startsWith('Uno') ? 'uno.it' : '') + '" group-title="' + x.split('|')[1] + '",' + x.split('|')[0] + '\n' + at + '/' + i + '.ts\n').join('').replace(/^/, '#EXTM3U\n'));
    else { res.setHeader('Content-Type', 'video/mp2t'); res.write(Buffer.alloc(376, 0x47)); res.on('close', () => { cut = true; }); }
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const s = new LocalServer(), { port, token } = await s.listen(), base = 'http://127.0.0.1:' + port + '/';
  const tv = (method, p, data) => ask(base + p, { method, headers: { Authorization: 'Bearer ' + token }, body: data && JSON.stringify(data) });
  const saved = { rev: 0, lists: [], devices: [] };
  let following = true;
  const follow = (async () => { while (following) { const r = (await tv('GET', 'remote?rev=' + saved.rev)).json; if (following) Object.assign(saved, r); } })().catch(() => {});
  const list = { id: 'abababababababab', type: 'm3u', name: 'Mia', url: 'http://127.0.0.1:' + up.address().port + '/l.m3u' };
  const channels = async () => { for (let i = 0; i < 100; i++) { const r = await tv('GET', 'tv/channels'); if (r.status === 200) return r.json; await wait(20); } throw new Error('no channels'); };
  const names = (found) => found.channels.map((c) => c.name + (c.pin === undefined ? '' : c.pin ? ' chiuso' : ' aperto'));
  try {
    saved.lists = [list];
    await tv('POST', 'lists', { rev: 0, lists: [list], devices: [], load: true });
    // Without a PIN nothing changes.
    const before = await channels(), [uno, due, tre, notte] = before.channels;
    assert.deepStrictEqual(names(before), ['Uno', 'Due', 'Tre', 'Notte', 'Uno']);
    assert.strictEqual(before.parental, undefined);
    assert.strictEqual((await tv('GET', 'parental')).json.state, null);
    assert.strictEqual((await tv('PATCH', 'v1/parental', { hideAdult: true })).status, 502, 'prima il PIN');

    let r = await tv('PATCH', 'v1/parental', { pin: '2468', items: [{ kind: 'channel', id: uno.id, on: true }, { kind: 'group', id: 'Bambini', on: true }] });
    assert.strictEqual(r.status, 200, r.text);
    assert.deepStrictEqual(r.json.groups.map((g) => [g.name, g.locked, g.adult]), [['News', false, false], ['Bambini', true, false], ['Adulti', false, true], ['Altri', false, false]]);
    assert.deepStrictEqual(r.json.channels.map((c) => [c.name, c.ids.length]), [['Uno', 2]]);
    assert.ok(Date.parse(r.json.until) > Date.now());
    assert.ok(saved.parental.pinHash && !/2468/.test(JSON.stringify(Object.assign({}, saved.parental, { pinHash: '', pinSalt: '' }))));
    assert.deepStrictEqual(names(await channels()), ['Uno aperto', 'Due', 'Tre aperto', 'Notte aperto', 'Uno aperto']);

    // A stream under way stops as soon as it is locked.
    const req = http.get(base + 'relay?id=' + uno.id + '&token=' + token);
    req.on('error', () => {});
    await new Promise((done) => req.on('response', (res) => { res.on('error', () => {}); res.once('data', done); }));
    await tv('POST', 'parental/lock', {});
    for (let i = 0; i < 100 && !cut; i++) await wait(20);
    assert.ok(cut);
    assert.deepStrictEqual(names(await channels()), ['Uno chiuso', 'Due', 'Tre chiuso', 'Uno chiuso']);
    // No address gets around it.
    for (const p of ['tv/source?id=', 'tv/link?channel=', 'relay?id=', 'fetch?u=x&id=']) for (const c of [uno, tre]) assert.strictEqual((await tv('GET', p + c.id)).status, 423, p + c.name);
    assert.strictEqual((await tv('GET', 'tv/link?channel=' + due.id + '&follow=' + uno.id)).status, 423);
    assert.strictEqual((await tv('GET', 'tv/source?id=' + notte.id)).status, 502, 'non c\'è');
    assert.strictEqual((await tv('GET', 'tv/source?id=' + due.id)).status, 200);
    for (const [m, p, d] of [['GET', 'v1/parental'], ['PATCH', 'v1/parental', { items: [] }], ['POST', 'manage/groups', { id: list.id }], ['POST', 'manage/export', { id: list.id }], ['POST', 'manage/add', list]]) assert.strictEqual((await tv(m, p, d)).status, 423, p);
    assert.strictEqual((await tv('GET', 'manage/state')).json.parental.locked, true);

    r = await tv('POST', 'parental/unlock', { pin: '2468', minutes: 60 });
    assert.strictEqual(r.status, 200, r.text);
    assert.strictEqual((await tv('GET', 'tv/source?id=' + uno.id)).status, 200);
    assert.strictEqual((await tv('POST', 'parental/unlock', { pin: '1111', check: true })).status, 403);
    assert.strictEqual((await tv('PATCH', 'v1/parental', { pin: '1357' })).status, 403, 'serve il PIN di adesso');
    // The app opened again: locked again, and the blocks are those saved by the TV.
    await tv('POST', 'lists', Object.assign({}, saved, { load: true, fresh: true }));
    assert.strictEqual((await tv('GET', 'tv/source?id=' + uno.id)).status, 423);

    // The phone has its own unlock, and manages the blocks.
    const pair = await tv('POST', 'pair');
    let app = null;
    if (pair.status === 200) {
      const home = 'http://127.0.0.1:' + new URL(pair.json.urls[0]).port + '/', key = (await ask(home + 'login', { method: 'POST', body: JSON.stringify({ code: pair.json.code }) })).json.token;
      const phone = (p, data) => ask(home + 'api/' + p, { method: data ? 'POST' : 'GET', headers: { Authorization: 'Bearer ' + key }, body: data && JSON.stringify(data) });
      app = phone;
      assert.strictEqual((await phone('channels', { id: list.id, group: 'News' })).status, 423);
      assert.strictEqual((await phone('parental', {})).status, 423);
      assert.strictEqual((await phone('unlock', { pin: '2468' })).status, 200);
      assert.strictEqual((await phone('channels', { id: list.id, group: 'News' })).status, 200);
      assert.strictEqual((await phone('state')).json.parental.locked, false);
      assert.strictEqual((await tv('GET', 'manage/state')).json.parental.locked, true, 'la TV resta bloccata');
      r = await phone('parental', { hideAdult: false, items: [{ kind: 'title', id: 'Bambini', on: false }, { kind: 'url', id: 'http://altrove/x', on: true }] });
      assert.strictEqual(r.status, 200, r.text);
      assert.deepStrictEqual(names(await channels()), ['Uno chiuso', 'Due', 'Tre', 'Notte chiuso', 'Uno chiuso']);
    }

    // Wrong PINs: after five one waits, even with the right one and after a restart.
    for (let i = 0; i < 5; i++) r = await tv('POST', 'parental/unlock', { pin: '0000' });
    assert.strictEqual(r.status, 429, r.text);
    assert.ok(r.json.wait > 50 && r.json.wait <= 60);
    assert.strictEqual((await tv('POST', 'parental/unlock', { pin: '2468' })).status, 429);
    for (let i = 0; i < 100 && !(saved.parental.attempts && saved.parental.attempts.failures >= 5); i++) await wait(20);
    const other = new LocalServer(), again = await other.listen();
    try {
      await ask('http://127.0.0.1:' + again.port + '/lists', { method: 'POST', headers: { Authorization: 'Bearer ' + again.token }, body: JSON.stringify(Object.assign({}, saved, { rev: 0 })) });
      assert.strictEqual((await ask('http://127.0.0.1:' + again.port + '/parental/unlock', { method: 'POST', headers: { Authorization: 'Bearer ' + again.token }, body: '{"pin":"2468"}' })).status, 429);
    } finally { other.close(); }

    // Turned off with the PIN: as if it had never been there.
    s.parental.data.attempts.until = 0;
    await tv('POST', 'parental/unlock', { pin: '2468' });
    assert.strictEqual((await tv('PATCH', 'v1/parental', { off: true, current: '2468' })).status, 200);
    assert.strictEqual(saved.parental, null);
    assert.deepStrictEqual(names(await channels()), ['Uno', 'Due', 'Tre', 'Notte', 'Uno']);
    // The apps number their requests: asking without changing anything stays only a question.
    if (app) assert.strictEqual((await app('parental', { op: '1' })).json.enabled, false);
  } finally { following = false; s.close(); up.close(); up.closeAllConnections && up.closeAllConnections(); await follow; }
});

test('parental control: the PIN saved by the app and the server is the same record', async () => {
  const { Parental, cleanParental } = require('../service/parental');
  // PBKDF2-HMAC-SHA256 of "2468" with the salt 00…0f, as ParentalPin writes it.
  const salt = Buffer.from([...Array(16).keys()]), hash = require('crypto').pbkdf2Sync('2468', salt, 120000, 32, 'sha256');
  const p = new Parental(() => Promise.resolve(), () => {});
  p.set(cleanParental({ pinHash: hash.toString('base64'), pinSalt: salt.toString('base64'), kdf: 'pbkdf2-hmac-sha256:120000', extraKeywords: ['Notturni'] }));
  await p.check('2468');
  await assert.rejects(p.check('8642'));
  for (const [name, adult] of [['XXX', true], ['Film +18', false], ['18+ VOD', true], ['Sussex', false], ['Per Adulti', true], ['canali notturni', true], ['Hotel', false]]) assert.strictEqual(p.isAdult(name), adult, name);
});

// A fake VPN component, but with a real proxy: it adds a header from which the site can tell that
// the traffic goes through there.
const FAKE_VPN = `#!${process.execPath}
const http = require('http');
const os = require('os');
const say = (m) => console.log(JSON.stringify(m));
require('readline').createInterface({ input: process.stdin }).on('line', (l) => {
  const m = JSON.parse(l);
  if (m.check) {
    if (!m.config.includes('BUONA')) { say({ event: 'error', message: 'manca PrivateKey' }); return; }
    say({ event: 'checked', kind: 'openvpn', login: m.config.includes('CHIUSA') && !m.username, endpoint: 'ch1.example:1194', full: true });
  } else if (m.config) {
    if (m.config.includes('ROTTA')) { say({ event: 'error', message: 'rotta' }); return; }
    const p = http.createServer((req, res) => {
      const u = new URL(req.url);
      http.get({ host: '127.0.0.1', port: PORT_HERE, path: u.pathname, headers: Object.assign({}, req.headers, { 'x-vpn': 'si' }) }, (up) => { res.writeHead(up.statusCode, up.headers); up.pipe(res); });
    });
    p.listen(0, '127.0.0.1', () => { say({ event: 'ready', port: p.address().port, private: ['127.0.0.0/8'] });
      // Refused, as by a server that still counts the previous session: asked again, it takes a moment and goes.
      if (m.config.includes('RIFIUTATA')) { say({ event: 'status', state: 'failed', problem: 'rifiutata' }); global.slow = true; }
      if (m.config.includes('FERMA')) say({ event: 'status', state: 'down', problem: 'ferma' }); });
  } else if (m.connect) setTimeout(() => say({ event: 'status', state: 'up' }), global.slow ? 200 : 0);
}).on('close', () => process.exit());
`;

test('VPN: choices, blocking, file from the phone and channels blocked by country', async () => {
  const seen = [];
  const up = http.createServer((req, res) => {
    const vpn = req.headers['x-vpn'] === 'si';
    seen.push(req.url + (vpn ? ' vpn' : ''));
    if (req.url === '/lista.m3u') res.end('#EXTM3U\n#EXTINF:-1 group-title="G",Uno\nhttp://' + req.headers.host + '/uno.m3u8\n#EXTINF:-1 group-title="G" tvg-id="rsi.ch",RSI\nhttp://' + req.headers.host + '/chiuso\n#EXTINF:-1 group-title="Svizzera",Muto Ⓖ\nhttp://' + req.headers.host + '/muto\n');
    else if (req.url === '/uno.m3u8') res.end('#EXTM3U\n#EXTINF:4,\npezzo.ts\n');
    else if (req.url === '/muto' && !vpn) { res.statusCode = 404; res.end(); } else if (req.url === '/chiuso' && !vpn) { res.statusCode = 451; res.end(); } else { res.setHeader('Content-Type', 'video/mp2t'); res.write(Buffer.alloc(188, 0x47)); res.end(); }
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const dir = fs.mkdtempSync(path.join(require('os').tmpdir(), 'vpn'));
  const helper = path.join(dir, 'vpn.js');
  fs.writeFileSync(helper, FAKE_VPN.replace('PORT_HERE', up.address().port), { mode: 0o755 });
  const s = new LocalServer();
  s.vpn.helper = helper;
  const { port, token } = await s.listen();
  const tv = async (method, p, data) => { const r = await ask('http://127.0.0.1:' + port + '/' + p, { method, headers: { Authorization: 'Bearer ' + token }, body: data && JSON.stringify(data) }); return r.json || r; };
  let saved = { rev: 0 }, following = true;
  const follow = (async () => { while (following) saved = await tv('GET', 'remote?rev=' + saved.rev); })().catch(() => {});
  const id = '0123456789abcdef';
  try {
    await tv('POST', 'lists', { rev: 0, load: true, lists: [{ id, url: 'http://127.0.0.1:' + up.address().port + '/lista.m3u' }] });
    while (!s.answer) await wait(20);
    assert.strictEqual((await tv('GET', 'tv/channels')).vpn, false);
    const [uno, rsi, muto] = (await tv('GET', 'tv/channels')).channels;
    const refused = (data, part) => assert.rejects(s.changeVpn(data), (e) => e.message.includes(part));
    await refused({ do: 'add', config: 'boh' }, 'PrivateKey');
    await refused({ do: 'add', config: 'BUONA CHIUSA' }, 'nome utente');
    await s.changeVpn({ do: 'add', name: 'Casa', config: 'BUONA CHIUSA', username: 'io', password: 'segreta' });
    const vpn = s.vpn.data.profiles[0].id, about = JSON.stringify(s.state());
    assert.ok(about.includes('Casa') && !/CHIUSA|segreta|example/.test(about));
    assert.strictEqual(saved.vpn.profiles[0].password, 'segreta'); // the TV keeps it
    assert.strictEqual(s.vpn.data.profiles[0].country, 'ch');
    assert.strictEqual((await tv('GET', 'tv/channels')).vpn, true);
    await s.changeVpn({ do: 'test', vpn });

    // Without choices: normal network, and the player goes straight to the source.
    const base = 'tv/source?id=' + uno.id;
    let at = await tv('GET', base);
    assert.deepStrictEqual([at.kind, at.vpn, at.url.endsWith('/uno.m3u8')], ['hls', null, true]);
    // For the group: everything goes through the service, the pieces of the video too.
    await s.changeVpn({ do: 'rule', of: 'group', id, key: 'G', vpn });
    assert.strictEqual((await s.groups({ id })).items[0].vpn, vpn);
    at = await tv('GET', base);
    assert.strictEqual(at.vpn, vpn);
    const list = await ask(at.url);
    assert.ok(/relay\?/.test(list.text));
    await ask('http://127.0.0.1:' + port + '/' + list.text.split('\n').find((l) => l.startsWith('relay')));
    assert.deepStrictEqual(seen.slice(-2), ['/uno.m3u8 vpn', '/pezzo.ts vpn']);
    // The channel wins over the group, also to say "normal network".
    let choice = await tv('PUT', 'tv/vpn?channel=' + uno.id, { vpn: null });
    assert.deepStrictEqual([choice.own, choice.vpn, choice.inherited, choice.levels], [true, null, vpn, ['channel', 'group', 'playlist']]);
    assert.deepStrictEqual(choice.scopes.map((x) => [x.of, x.own, x.vpn]), [['channel', true, null], ['group', true, vpn], ['playlist', false, null]]);
    // The marks on the list follow the choices, without loading it again.
    const marked = async () => (await tv('GET', 'tv/channels')).channels.map((c) => [c.name, c.vpn]);
    assert.strictEqual(new Map(await marked()).get('Uno'), undefined);
    // "Only this one": the group no longer goes through it.
    choice = await tv('PUT', 'tv/vpn?channel=' + uno.id, { vpn, only: true });
    assert.deepStrictEqual([choice.scopes.map((x) => x.vpn), choice.why.channel], [[vpn, null, null], true]);
    assert.deepStrictEqual((await marked()).filter(([, v]) => v).length, 1);
    // Out of the VPN: nothing is left behind if no wider choice wants it.
    choice = await tv('PUT', 'tv/vpn?channel=' + uno.id, { vpn: null, only: true });
    assert.deepStrictEqual([choice.own, choice.vpn, s.vpn.data.rules], [false, null, []]);
    await s.changeVpn({ do: 'rule', of: 'group', id, key: 'G', vpn });
    choice = await tv('PUT', 'tv/vpn?channel=' + uno.id, { vpn: null, only: true });
    assert.deepStrictEqual([choice.own, choice.vpn, choice.inherited], [true, null, vpn]);
    assert.strictEqual((await tv('GET', base)).vpn, null);
    choice = await tv('PUT', 'tv/vpn?channel=' + uno.id, { inherit: true });
    assert.deepStrictEqual([choice.own, choice.vpn], [false, vpn]);
    await tv('PUT', 'tv/vpn?of=group&channel=' + uno.id, { inherit: true });
    assert.deepStrictEqual(s.vpn.data.rules, []);

    // Not available from here: off by default, it tries nothing by itself.
    assert.ok(!(await tv('GET', 'tv/source?id=' + rsi.id)).vpn);
    assert.deepStrictEqual(s.vpn.data.rules, []);
    await s.changeVpn({ do: 'general', auto: true });
    // On: it tries the VPN over there, remembers it and says so.
    at = await tv('GET', 'tv/source?id=' + rsi.id);
    assert.deepStrictEqual([at.kind, at.vpn], ['ts', vpn]);
    assert.ok(at.note.includes('Casa'));
    assert.ok(s.vpn.data.rules[0].auto);
    // One marked in the list is tried even if it answers something else.
    assert.strictEqual((await tv('GET', 'tv/source?id=' + muto.id)).vpn, vpn);
    await s.changeVpn({ do: 'drop', target: 'c:' + muto.id });
    // A manual choice for the whole group cancels the one found automatically.
    await s.changeVpn({ do: 'rule', of: 'group', id, key: 'G', vpn: null });
    assert.strictEqual(s.vpn.data.rules.length, 1);

    // VPN that does not start: normal network, or nothing if it must block.
    await s.changeVpn({ do: 'add', name: 'Rotta', config: 'BUONA ROTTA' });
    const broken = s.vpn.data.profiles[1].id;
    await s.changeVpn({ do: 'rule', of: 'channel', id, group: 'G', key: uno.id, vpn: broken });
    assert.strictEqual((await tv('GET', base)).vpn, null);
    await s.changeVpn({ do: 'set', vpn: broken, block: true });
    assert.ok((await tv('GET', base)).message.includes('Rotta'));
    await refused({ do: 'test', vpn: broken }, 'rotta');
    // One refused before is really tried again: the answer is not the one of before.
    await s.changeVpn({ do: 'add', name: 'Seconda', config: 'BUONA RIFIUTATA' });
    const second = s.vpn.data.profiles[2].id;
    await s.changeVpn({ do: 'rule', of: 'channel', id, group: 'G', key: rsi.id, vpn: second });
    while ((s.vpn.runners.get(second) || {}).state !== 'failed') await wait(20);
    await s.changeVpn({ do: 'test', vpn: second });
    await s.changeVpn({ do: 'remove', vpn: second });
    // With the VPN removed its choices disappear.
    await s.changeVpn({ do: 'remove', vpn: broken });
    assert.strictEqual(s.vpn.data.rules.length, 1);
    // It started but does not connect: the page says why the channel stays black, only if it must
    // go through there and only after it did not start.
    await s.changeVpn({ do: 'add', name: 'Ferma', config: 'BUONA FERMA' });
    const stuck = s.vpn.data.profiles[1].id;
    await s.changeVpn({ do: 'rule', of: 'channel', id, group: 'G', key: uno.id, vpn: stuck });
    while ((s.vpn.runners.get(stuck) || {}).state !== 'down') await wait(20);
    assert.strictEqual((await tv('GET', base + '&failed=1')).note, null);
    await s.changeVpn({ do: 'set', vpn: stuck, block: true });
    while ((s.vpn.runners.get(stuck) || {}).state !== 'down') await wait(20);
    assert.strictEqual((await tv('GET', base)).note, null);
    assert.ok((await tv('GET', base + '&failed=1')).note.includes('Ferma'));
    await s.changeVpn({ do: 'remove', vpn: stuck });
  } finally { following = false; s.close(); up.close(); await follow; fs.unlinkSync(helper); fs.rmdirSync(dir); }
});

test('VPN: https goes through its proxy too, and what is badly saved is ignored', async () => {
  const asked = [];
  const proxy = http.createServer();
  proxy.on('connect', (req, socket) => { asked.push(req.url); socket.end('HTTP/1.1 502 Bad Gateway\r\n\r\n'); });
  await new Promise((done) => proxy.listen(0, '127.0.0.1', done));
  const { open } = require('../service/http');
  await assert.rejects(open('https://tv.example/x', { via: { port: proxy.address().port, private: [] } }), /La VPN non raggiunge/);
  assert.deepStrictEqual(asked, ['tv.example:443']);
  // Once the road is open, the encrypted conversation passes through it.
  proxy.removeAllListeners('connect');
  const first = new Promise((done) => proxy.on('connect', (req, socket) => { socket.write('HTTP/1.1 200 OK\r\n\r\n'); socket.once('data', (d) => { done(d[0]); socket.destroy(); }); }));
  await assert.rejects(open('https://tv.example/x', { via: { port: proxy.address().port, private: [] } }));
  assert.strictEqual(await Promise.race([first, wait(3000)]), 0x16);
  // The home network stays out of the VPN.
  await assert.rejects(open('https://127.0.0.1:1/x', { via: { port: proxy.address().port, private: [] } }), /Sito non raggiungibile/);
  assert.strictEqual(asked.length, 1);
  proxy.close();
  const { cleanVpn } = require('../service/vpn');
  assert.deepStrictEqual(cleanVpn({ profiles: [{ id: 'x' }, null], rules: [{ target: 's:a', vpn: 'x' }, { target: 's:b', vpn: null }], everything: 'x' }), { on: true, auto: false, everything: null, profiles: [], rules: [{ target: 's:b', label: '', vpn: null }] });
});

test('logos: from the collection, where the list and the guide have none', async () => {
  const { LogoCollection } = require('../service/logo_collection'), { Logos } = require('../service/logos');
  const cases = require('../../../packages/backend_core/test/logos.json'), dir = fs.mkdtempSync(path.join(os.tmpdir(), 'loghi-'));
  let asked = 0, off = false;
  const site = http.createServer((req, res) => {
    if (off) { res.statusCode = 500; res.end(); return; }
    if (req.url.endsWith('.json')) { asked++; res.end(JSON.stringify(cases[req.url.slice(1, -5)])); return; }
    if (req.url === '/good.png') { res.end(Buffer.concat([Buffer.from('\x89PNG\r\n\x1a\n', 'latin1'), Buffer.alloc(20)])); return; }
    res.statusCode = 404;
    res.end();
  });
  await new Promise((done) => site.listen(0, '127.0.0.1', done));
  const base = 'http://127.0.0.1:' + site.address().port + '/', { read } = require('../service/http');
  const collection = () => new LogoCollection(dir, (url, each) => read(url, { gzip: true }, (c) => { for (const b of String(c).match(/[^]{1,50}/g)) each(b); }), base);
  const s = new LocalServer();
  try {
    const all = cases.asked.map((a, i) => Object.assign({ key: i, list: 'l' }, a)), found = await collection().find(all);
    all.forEach((a) => assert.deepStrictEqual(found.get(a.key) || null, a.logos, a.id + ' ' + a.name));
    // Kept: another start asks the site for nothing.
    await collection().find(all);
    assert.equal(asked, 2);
    // An old copy is better than nothing.
    fs.utimesSync(path.join(dir, 'loghi-2.jsonl'), 1, 1);
    off = true;
    assert.equal((await collection().find(all)).size, found.size);
    off = false;
    // The service tries the next address when one is gone.
    s.logos = new Logos([dir]);
    const { logos, token } = await s.listen(), e = { id: 'x', list: 'l', group: '', name: 'Uno', tvgId: 'Uno', logo: base + 'gone.png' };
    s.byId.set('x', e);
    const get = () => ask('http://127.0.0.1:' + logos + '/logo?id=x&token=' + token);
    assert.equal((await get()).status, 502);
    s.spares.set('uno\nUno', [base + 'good.png']);
    assert.equal((await get()).status, 200);
  } finally { s.close(); site.close(); fs.rmSync ? fs.rmSync(dir, { recursive: true, force: true }) : 0; }
});

test('logos: from the service, only once, with a pause if the site refuses', async () => {
  const os = require('os'), png = Buffer.concat([Buffer.from('\x89PNG\r\n\x1a\n', 'latin1'), Buffer.alloc(40)]), asked = [];
  const up = http.createServer((req, res) => {
    asked.push([req.url, req.headers['user-agent']]);
    if (req.url === '/a.png') res.end(png);
    else if (req.url === '/b.svg') res.end('<?xml version="1.0"?>\n<!-- x --><svg xmlns="http://www.w3.org/2000/svg"></svg>');
    else if (req.url === '/no.png') res.end('<html><svg></svg></html>');
    else { res.statusCode = 429; res.end(); }
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const site = 'http://127.0.0.1:' + up.address().port, dir = fs.mkdtempSync(path.join(os.tmpdir(), 'loghi-'));
  const { Logos } = require('../service/logos'), s = new LocalServer();
  s.logos = new Logos([dir]);
  const { logos, token } = await s.listen();
  for (const [id, f] of [['a', 'a.png'], ['b', 'b.svg'], ['n', 'no.png'], ['t', 'troppi.png'], ['z', 'dopo.png']]) s.byId.set(id, { id, list: 'l', group: '', name: id, logo: site + '/' + f });
  const get = (id, key) => ask('http://127.0.0.1:' + logos + '/logo?id=' + id + '&token=' + (key || token));
  try {
    assert.strictEqual((await get('a', 'x')).status, 401);
    assert.strictEqual((await get('ignoto')).status, 404);
    const [one, two] = await Promise.all([get('a'), get('a')]);
    assert.strictEqual(one.headers['content-type'], 'image/png');
    assert.strictEqual(two.status, 200);
    assert.deepStrictEqual(asked, [['/a.png', 'Palinsestra']]);
    assert.strictEqual((await get('b')).headers['content-type'], 'image/svg+xml');
    // After a restart, from the disk.
    await wait(100);
    s.logos = new Logos([dir]);
    assert.strictEqual((await get('a')).status, 200);
    assert.strictEqual(asked.length, 2);
    // A page is not a logo; and with a site that says enough there is no insisting.
    for (const id of ['n', 'n', 't', 'z']) assert.strictEqual((await get(id)).status, 502);
    assert.deepStrictEqual(asked.slice(2).map((a) => a[0]), ['/no.png', '/troppi.png']);
    assert.strictEqual((await get('a')).status, 200);
  } finally { s.close(); up.close(); fs.rmSync ? fs.rmSync(dir, { recursive: true }) : (fs.rmSync || fs.rmdirSync)(dir, { recursive: true }); }
});

test('management from the remote control: the page operations, without linked devices', async () => {
  const up = http.createServer((req, res) => {
    if (req.url === '/html') res.end('<html></html>');
    else if (req.url === '/l.m3u') res.end('#EXTM3U\n' + ['A', 'B', 'C'].map((g) => '#EXTINF:-1 group-title="' + g + '",' + g + '1\nhttp://x/' + g + '.ts\n').join(''));
    else { res.statusCode = 404; res.end(); }
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const site = 'http://127.0.0.1:' + up.address().port, s = new LocalServer();
  const { port, token } = await s.listen();
  const tv = (method, p, data, key) => ask('http://127.0.0.1:' + port + '/' + p, { method, headers: { Authorization: 'Bearer ' + (key || token) }, body: data && JSON.stringify(data) });
  const saved = { rev: 0, lists: [] };
  let following = true;
  const follow = (async () => { while (following) { const r = (await tv('GET', 'remote?rev=' + saved.rev)).json; if (following) Object.assign(saved, { rev: r.rev, lists: r.lists }); } })().catch(() => {});
  const manage = (action, data) => tv(data ? 'POST' : 'GET', 'manage/' + action, data);
  try {
    assert.strictEqual((await tv('GET', 'manage/state', null, 'x')).status, 401);
    assert.strictEqual((await manage('add', { type: 'm3u', url: site + '/niente' })).status, 502);
    const { lists: [list], devices } = (await manage('add', { type: 'm3u', url: site + '/l.m3u', name: 'Mia' })).json;
    assert.deepStrictEqual([list.name, list.count, devices.length, saved.lists.length], ['Mia', 3, 0, 1]);
    assert.ok(!JSON.stringify((await manage('state')).json).includes('l.m3u'));
    await manage('show', { id: list.id, key: 'B', shown: false });
    await manage('place', { id: list.id, key: 'C', to: 0 });
    assert.deepStrictEqual((await manage('groups', { id: list.id })).json.items.map((g) => [g.key, g.shown]), [['C', true], ['A', true], ['B', false]]);
    // The same `op` twice counts only once.
    for (let i = 0; i < 2; i++) await manage('place', { id: list.id, key: 'C', to: -1, op: 'x' });
    assert.strictEqual((await manage('channels', { id: list.id, group: 'A' })).json.items[0].name, 'A1');
    for (const no of ['pull', 'put', 'leave', 'constructor']) assert.strictEqual((await manage(no, {})).status, 404);
    assert.ok((await manage('vpn', { do: 'add', url: site + '/html' })).json.message.includes('una pagina'));
    s.remote.devices = [{ hash: 'a'.repeat(64), name: 'Uno' }, { hash: 'b'.repeat(64), name: 'Due', app: true }];
    const left = (await manage('unpair', { id: 'a'.repeat(16) })).json.devices;
    assert.deepStrictEqual(left, [{ id: 'b'.repeat(16), name: 'Due', app: true }]);
    assert.deepStrictEqual((await manage('unpair', {})).json.devices, []);
    assert.deepStrictEqual((await manage('remove', { id: list.id })).json.lists, []);
    assert.deepStrictEqual(saved.lists, []);
  } finally { following = false; s.close(); up.close(); await follow; }
});

test('what to import: chosen after adding and later, without changing anything before', async () => {
  const list = (names) => '#EXTM3U\n' + names.map(([name, group]) => '#EXTINF:-1 group-title="' + group + '",' + name + '\nhttp://s/' + encodeURIComponent(name) + '\n').join('');
  const site = http.createServer((req, res) => {
    res.end(req.url === '/due' ? list([['Uno', 'Altro'], ['Nuovo', 'Altro']]) : list([['Uno', 'A'], ['Due', 'A'], ['Tre', 'B'], ['Quattro', 'B'], ['Cinque', 'C']]));
  });
  await new Promise((done) => site.listen(0, '127.0.0.1', done));
  const from = 'http://127.0.0.1:' + site.address().port;
  const service = new LocalServer(), { port, token } = await service.listen();
  const auth = { Authorization: 'Bearer ' + token };
  const manage = async (action, data) => (await ask('http://127.0.0.1:' + port + '/manage/' + action, { method: data ? 'POST' : 'GET', headers: auth, body: data && JSON.stringify(data) }));
  const follow = { on: true };
  (async () => { let rev = 0; while (follow.on) { const r = (await ask('http://127.0.0.1:' + port + '/remote?rev=' + rev, { headers: auth }).catch(() => ({}))).json; if (r) rev = r.rev; else await wait(20); } })();
  const seen = async (id) => {
    const out = [];
    for (const g of (await manage('groups', { id })).json.items) if (g.shown) out.push(...(await manage('channels', { id, group: g.key })).json.items.filter((c) => c.shown !== false).map((c) => c.name));
    return out.sort();
  };
  try {
    const added = (await manage('add', { type: 'm3u', url: from + '/uno', name: 'Uno', choose: true })).json, id = added.lists[0].id;
    assert.strictEqual(added.import, true);
    assert.strictEqual(added.lists[0].pending, true);
    assert.deepStrictEqual(await seen(id), []);

    let now = (await manage('import', { id })).json;
    const draft = now.draft, step = async (data) => { const r = await manage('import', Object.assign({ id, draft }, data)); now = r.json; return r; };
    assert.deepStrictEqual([now.selected, now.all, now.total, now.fresh, now.new], [5, 5, 3, 5, true]);
    assert.deepStrictEqual(now.items.map((r) => [r.name, r.on, r.picked, r.count]), [['A', true, 2, 2], ['B', true, 2, 2], ['C', true, 1, 1]]);
    // The same request sent again counts once.
    for (let i = 0; i < 2; i++) await step({ do: 'invert', op: 'x' });
    assert.strictEqual(now.selected, 0);
    await step({ do: 'pick', row: now.items[1].row, on: true });
    await step({ do: 'open', row: now.items[1].row, on: true });
    assert.deepStrictEqual(now.items.map((r) => r.name), ['A', 'B', 'Tre', 'Quattro', 'C']);
    await step({ do: 'pick', row: now.items[2].row, on: false });
    assert.deepStrictEqual([now.items[1].on, now.items[1].picked], [null, 1]);
    await step({ do: 'invert' });
    assert.deepStrictEqual(now.items.map((r) => r.on), [true, null, true, false, true], 'an open group too counts once');
    await step({ do: 'invert' });
    await step({ q: 'due', channels: true, do: 'pick', on: true });
    assert.deepStrictEqual(now.items.map((r) => [r.name, r.note, r.on]), [['Due', 'A', true]]);
    await step({ q: 'due', channels: true, do: 'invert' });
    assert.strictEqual(now.selected, 1);
    await step({ q: 'due', channels: true, do: 'invert' });
    await step({ do: 'new', on: false });
    assert.deepStrictEqual([now.selected, now.new], [2, false]);
    // Nothing has changed yet, and a wrong draft is refused.
    assert.deepStrictEqual(await seen(id), []);
    assert.notStrictEqual((await manage('choose', { id, draft: 'boh' })).status, 200);
    assert.notStrictEqual((await step({ do: 'pick', row: 'c99', on: true })).status, 200);
    const done = (await manage('choose', { id, draft })).json;
    assert.ok(!done.lists[0].pending);
    assert.deepStrictEqual(await seen(id), ['Due', 'Quattro']);

    // Opened again it starts from the saved choice.
    now = (await manage('import', { id })).json;
    assert.deepStrictEqual([now.selected, now.new, now.items.map((r) => r.on)], [2, false, [null, null, false]]);
    await manage('import', { id, draft: now.draft, do: 'range', from: 'g0', row: 'g2', on: true });
    await manage('choose', { id, draft: now.draft });
    assert.strictEqual((await seen(id)).length, 5);

    // A second list: what is already there is recognised and can be skipped.
    const two = (await manage('add', { type: 'm3u', url: from + '/due', name: 'Due', choose: true })).json.lists[1].id;
    now = (await manage('import', { id: two })).json;
    assert.deepStrictEqual([now.fresh, now.present, now.skip], [1, 1, false]);
    now = (await manage('import', { id: two, draft: now.draft, do: 'skip', on: true })).json;
    assert.deepStrictEqual([now.selected, now.skip], [1, true]);
    await manage('import', { id: two, draft: now.draft, do: 'only', row: 'g0' });
    // Showing a group by hand is a choice too.
    await manage('show', { id: two, key: 'Altro', shown: true });
    assert.ok(!(await manage('state')).json.lists[1].pending);
    assert.deepStrictEqual(await seen(two), ['Nuovo', 'Uno']);
  } finally { follow.on = false; service.close(); site.close(); }
});

test('symbols: those the TV fonts may lack are all drawn', () => {
  const folder = path.join(__dirname, '..', '..', 'ui'), read = (f) => fs.readFileSync(f, 'utf8');
  const source = read(path.join(folder, 'tv.js')), icons = source.slice(source.indexOf('const ICONS = {'), source.indexOf('const SVG ='));
  const drawn = new Set([...icons.matchAll(/^  '(.)': /gmu)].map((m) => m[1]));
  const files = [...fs.readdirSync(folder).map((f) => path.join(folder, f)), path.join(__dirname, '..', 'app', 'manage.js')].filter((f) => f.endsWith('.js'));
  for (const f of files) {
    const code = read(f).split('\n').filter((l) => !/^\s*(\/\/|\*|\/\*)/.test(l)).join('\n');
    // Arrows, mathematics, shapes, pictures and wide signs; the minus sign is in every font.
    const missing = [...new Set(code.match(/[\u2190-\u2bff\uff00-\uffef]|[\u{1f000}-\u{1faff}]/gu) || [])].filter((c) => c !== '\u2212' && !drawn.has(c));
    assert.deepStrictEqual(missing, [], path.basename(f));
  }
});

test('settings of a list: update, User-Agent, login, rules, numbers and hidden channels', async () => {
  const asked = [];
  let text = '#EXTM3U url-tvg="http://guida.example/tutto.xml"\n';
  for (const [g, n] of [['ITA | SPORT', 'Sport Uno'], ['ITA | SPORT', 'Sport Due'], ['Italia', 'Rai 1'], ['Italia', 'La7'], ['Shop', 'Vendo Tutto']]) text += '#EXTINF:-1 group-title="' + g + '",' + n + '\nhttp://s/' + encodeURIComponent(n) + '.ts\n';
  const up = http.createServer((req, res) => { asked.push([req.url, req.headers['user-agent']]); res.end(text); });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const s = new LocalServer(), { port, token } = await s.listen(), h = { Authorization: 'Bearer ' + token };
  s.changed = async () => {};
  const url = 'http://127.0.0.1:' + up.address().port + '/lista?username=io&password=vecchia';
  const list = cleanList({ type: 'm3u', url, name: 'Mia' });
  const post = async (action, data) => { const r = await ask('http://127.0.0.1:' + port + '/manage/' + action, { method: 'POST', headers: h, body: JSON.stringify(Object.assign({ id: list.id }, data)) }); return r.status === 200 ? r.json : r.json.message; };
  const tv = () => JSON.parse(s.answer).channels.map((c) => [c.group[0] || '', c.name, c.number]);
  try {
    s.lists = [list];
    s.refresh();
    await s.loading;
    let now = await post('settings', {});
    assert.deepStrictEqual([now.every, now.agent, now.login, now.fresh, now.rules, now.guides], [720, '', true, true, [], [{ name: 'Dalla lista: guida.example', mine: false }]]);
    // New app name and login: it is read again, and at the right place in the link.
    await post('edit', { agent: 'Mio/1', password: 'nuova&', every: 60 });
    await s.loading;
    assert.deepStrictEqual(asked[asked.length - 1].slice(0, 2), ['/lista?username=io&password=nuova%26', 'Mio/1']);
    assert.match(await post('edit', { token: 'x' }), /non c'è un token/);
    assert.strictEqual([...s.byId.values()][0].headers['User-Agent'], 'Mio/1');
    now = await post('settings', {});
    assert.deepStrictEqual([now.every, now.agent], [60, 'Mio/1']);
    assert.ok(!JSON.stringify([now, s.state()]).includes('nuova'));
    // It expires only according to the chosen interval; by hand, never.
    s.data.get(list.id).at -= 61 * 60000;
    assert.ok(s.isOld(s.lists[0]));
    await post('edit', { every: 0 });
    await s.loading;
    s.data.get(list.id).at = 1;
    assert.ok(!s.isOld(s.lists[0]));
    // Rules, without downloading again; wrong ones are refused.
    const before = asked.length;
    assert.match(await post('rules', { rules: [{ action: 'hideGroup', mode: 'regex', pattern: '(' }] }), /non è valido/);
    await post('rules', { rules: [{ action: 'renameGroup', pattern: 'ita |', target: 'Sport' }, { action: 'hideChannel', mode: 'regex', pattern: '^vendo' }, { action: 'moveChannel', mode: 'equals', pattern: 'la7', target: 'Sport' }] });
    assert.deepStrictEqual(tv().map((c) => c[0] + '/' + c[1]), ['Sport/Sport Uno', 'Sport/Sport Due', 'Sport/La7', 'Italia/Rai 1']);
    // A hidden group stays hidden under its new name too.
    await post('show', { key: 'Sport', shown: false });
    await post('rules', { rules: [{ action: 'renameGroup', pattern: 'ita |', target: 'Altro' }] });
    assert.deepStrictEqual(tv().map((c) => c[0] + '/' + c[1]), ['Italia/Rai 1', 'Italia/La7', 'Shop/Vendo Tutto']);
    await post('show', { key: 'Altro', shown: true });
    await post('rules', { rules: [] });
    assert.strictEqual(tv().length, 5);
    assert.strictEqual(asked.length, before);
    // A number is on a single channel only; `null` gives back the list's.
    const sport = (await post('channels', { group: 'ITA | SPORT' })).items.map((c) => c.key), italia = (await post('channels', { group: 'Italia' })).items.map((c) => c.key);
    await post('number', { group: 'ITA | SPORT', key: sport[0], number: 7 });
    await post('number', { group: 'Italia', key: italia[1], number: 7 });
    assert.deepStrictEqual(tv().map((c) => c[2]), [null, null, null, 7, null]);
    assert.match(await post('number', { group: 'Italia', key: italia[1], number: 0 }), /da 1 a/);
    await post('sort', { sort: 'lcn:it' });
    await post('number', { group: 'Italia', key: italia[1], number: 1 });
    assert.deepStrictEqual(tv().filter((c) => c[0] === 'Italia').map((c) => c[1] + c[2]).sort(), ['La71', 'Rai 1null']);
    await post('number', { group: 'Italia', key: italia[1], number: null });
    assert.ok(tv().some((c) => c[1] === 'La7' && c[2] === 7));
    // A single hidden channel, which can be shown again.
    await post('show', { group: 'Italia', key: italia[0], shown: false });
    assert.ok(!tv().some((c) => c[1] === 'Rai 1'));
    assert.deepStrictEqual((await post('channels', { group: 'Italia' })).items.map((c) => c.shown).sort(), [false, true]);
    await post('show', { group: 'Italia', key: italia[0], shown: true });
    assert.ok(tv().some((c) => c[1] === 'Rai 1'));
    // The groups yet to come: first hidden, then not.
    await post('edit', { fresh: false });
    text += '#EXTINF:-1 group-title="Nuovo",Novità\nhttp://s/n.ts\n';
    await post('refresh', {});
    await s.loading;
    assert.ok(!tv().some((c) => c[0] === 'Nuovo'));
    await post('show', { key: 'Nuovo', shown: true });
    assert.ok(tv().some((c) => c[0] === 'Nuovo'));
    // Guide chosen in place of the list's, and back.
    await post('guides', { url: 'https://altra.example/g.xml' });
    assert.deepStrictEqual((await post('settings', {})).guides, [{ name: 'altra.example', mine: true }]);
    await post('guides', { remove: 'altra.example' });
    assert.strictEqual((await post('settings', {})).guides[0].mine, false);
    // The exported file: what is visible, in the chosen order, with the numbers given.
    await post('rules', { rules: [{ action: 'renameGroup', pattern: 'ita |', target: 'Gare' }] });
    await post('show', { key: 'Shop', shown: false });
    await post('place', { key: 'Italia', to: 0 });
    const file = await post('export', {});
    assert.deepStrictEqual([file.name, file.secrets, file.full], ['Mia', 0, true]);
    const seen = tv(), out = file.text.split('\n');
    assert.strictEqual(file.count, seen.length);
    assert.strictEqual(out[0], '#EXTM3U url-tvg="http://guida.example/tutto.xml"');
    assert.deepStrictEqual(out.filter((l) => l.startsWith('#EXTINF')).map((l) => l.slice(l.lastIndexOf(',') + 1)), seen.map((c) => c[1]));
    assert.ok(file.text.includes('tvg-chno="7" group-title="Italia",La7\n#EXTVLCOPT:http-user-agent=Mio/1\nhttp://s/La7.ts\n'));
    assert.ok(!file.text.includes('Vendo') && file.text.includes('group-title="Gare",Sport Uno'));
    // Read again, it gives the same channels.
    const again = new M3uReader();
    again.write(Buffer.from(file.text));
    assert.deepStrictEqual(again.end().entries.map((e) => [e.group, e.name, e.number]), seen);
    // The login in the addresses is removed, unless it is asked for.
    text = '#EXTM3U\n#EXTINF:-1,Uno\nhttp://s/live/io/pw/1.ts\n';
    await post('refresh', {});
    await s.loading;
    assert.match(await post('export', {}), /nessun canale visibile/);
    await post('show', { key: '', shown: true });
    const clean = await post('export', {}), full = await post('export', { credentials: true });
    assert.deepStrictEqual([clean.secrets, clean.text.includes('/live/xxx/xxx/1.ts'), clean.text.includes('pw')], [1, true, false]);
    assert.ok(full.text.includes('/live/io/pw/1.ts'));
    // What is saved reads back the same.
    assert.deepStrictEqual(cleanList(JSON.parse(JSON.stringify(s.lists[0]))), s.lists[0]);
  } finally { s.close(); up.close(); }
});

test('history: who changed it, comparison, names and restore', async () => {
  const up = http.createServer((req, res) => res.end('#EXTM3U\n' + ['A', 'B', 'C'].map((g) => '#EXTINF:-1 group-title="' + g + '",' + g + '1\nhttp://x/' + g + '.ts\n').join('')));
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const site = 'http://127.0.0.1:' + up.address().port, s = new LocalServer();
  let clock = Date.now() - 3600000;
  s.past.now = () => clock;
  const { port, token } = await s.listen();
  const tv = (method, p, data) => ask('http://127.0.0.1:' + port + '/' + p, { method, headers: { Authorization: 'Bearer ' + token }, body: data && JSON.stringify(data) });
  // A list that was already there before the history.
  const saved = { rev: 0, lists: [cleanList({ type: 'm3u', url: site + '/segreto', name: 'Mia' })], history: undefined };
  const id = saved.lists[0].id;
  let following = true;
  const follow = (async () => { while (following) { const r = (await tv('GET', 'remote?rev=' + saved.rev)).json; if (following) Object.assign(saved, { rev: r.rev, lists: r.lists, history: r.history }); } })().catch(() => {});
  const manage = async (action, data) => { const r = await tv('POST', 'manage/' + action, data); assert.strictEqual(r.status, 200, r.json.message); return r.json; };
  const past = async (of) => (await manage('history', of ? { id: of } : {})).items;
  try {
    await tv('POST', 'lists', { rev: 0, lists: saved.lists, devices: [], load: true });
    assert.deepStrictEqual(await past(id), []);
    await manage('show', { id, key: 'B', shown: false });
    clock += 1000;
    await manage('place', { id, key: 'C', to: 0 });
    const two = await past(id);
    assert.deepStrictEqual(two.map((v) => [v.title, v.edits, v.author, v.auto, v.current]), [['Ordine dei gruppi', 2, 'TV LG', false, true], ['Com\'era prima', 1, null, true, false]]);
    assert.deepStrictEqual(two[0].labels, ['Ordine dei gruppi', 'Nascosto «B»']);

    // Another device begins a version of its own.
    await s.remote.run('edit', { id, name: 'Nuova' }, 'iPhone');
    assert.deepStrictEqual((await past(id)).map((v) => v.author), ['iPhone', 'TV LG', null]);
    const { total, items } = await manage('compare', { id, version: two[1].id });
    assert.deepStrictEqual([total, items], [3, [{ kind: 'changed', title: 'Nome', detail: '«Mia» → «Nuova»' }, { kind: 'added', title: 'B', detail: 'gruppo nascosto' }, { kind: 'changed', title: 'Ordine dei gruppi', detail: null }]]);
    // A new link cannot be read anywhere, and it is possible to go back to the old one.
    clock += 700000;
    await manage('edit', { id, url: site + '/altro' });
    const seen = JSON.stringify([await past(id), await manage('compare', { id, version: two[1].id })]);
    assert.ok(seen.includes('Link') && !seen.includes('segreto') && !seen.includes('altro'));
    await manage('keep', { id, version: two[1].id, name: 'Quella buona' });
    await manage('restore', { id, version: two[1].id });
    assert.deepStrictEqual([saved.lists[0].name, saved.lists[0].url, saved.lists[0].view], ['Mia', site + '/segreto', undefined]);
    const all = await past(id);
    assert.ok(all[0].title.startsWith('Ripristinata la versione del ') && all.length === 5 && all[4].name === 'Quella buona');
    assert.strictEqual((await tv('POST', 'manage/restore', { id, version: 99 })).status, 502);

    // Saved by the page and picked up by a new service.
    const again = new LocalServer();
    again.past.set(saved.history);
    assert.deepStrictEqual(again.past.list(id), s.past.list(id));

    // The order of the playlists; with a list removed, its history disappears.
    const other = (await manage('add', { type: 'm3u', url: site + '/due', name: 'Due' })).lists[1].id;
    await manage('move', { id: other, to: 0 });
    const order = await past();
    assert.deepStrictEqual(order.map((v) => v.title), ['Ordine delle playlist', 'Com\'era prima']);
    await manage('restore', { version: order[1].id });
    assert.deepStrictEqual(saved.lists.map((l) => l.id), [id, other]);
    await manage('remove', { id });
    assert.ok(!saved.history.some((v) => v.of === id));
  } finally { following = false; s.close(); up.close(); await follow; }
});

test('history: old ones are thinned out, those with a name stay', () => {
  let clock = Date.parse('2026-01-01');
  const h = new History(() => clock), list = (n) => ({ id: 'a', name: 'n' + n, url: 'x' });
  h.saved([], [list(0)], 'io');
  h.name('a', 1, 'Prima di tutto');
  for (let i = 1; i <= 400; i++) { clock += 3 * 3600000; h.saved([list(i - 1)], [list(i)], 'io'); }
  const left = h.of('a');
  assert.ok(left.length > 20 && left.length < 70, String(left.length));
  assert.deepStrictEqual([left[0].name, h.content('a', left[left.length - 1].id).data.name], ['Prima di tutto', 'n400']);
  // An edit undone right away leaves no traces.
  const n = h.items.length;
  clock += 86400000;
  h.saved([list(400)], [list(1)], 'io');
  clock += 1000;
  h.saved([list(1)], [list(400)], 'io');
  assert.ok(h.items.length <= n);
  // Lists with a lot to remember: there is a limit to the space.
  const big = (k) => ({ id: 'a', name: 'g', url: 'x', view: { hidden: Array.from({ length: 4000 }, (x, j) => require('crypto').createHash('sha1').update(k + '/' + j).digest('hex')) } });
  let before = list(400);
  for (let k = 0; k < 6; k++) { clock += 3600000; const after = big(k); h.saved([before], [after], 'io'); before = after; }
  assert.ok(h.items.reduce((sum, v) => sum + v.data.length, 0) <= 600000);
  assert.strictEqual(h.of('a')[0].name, 'Prima di tutto');
});

test('data saving: the same cases as stream_core and library_core', () => {
  const { limited } = require('../service/limit'), from = (p) => JSON.parse(fs.readFileSync(path.join(__dirname, '../../../packages', p), 'utf8'));
  const limits = from('stream_core/test/hls_limits.json'), names = from('library_core/test/declared_heights.json');
  for (const name of Object.keys(limits)) for (const max of [0, 480, 720]) {
    const found = limited(limits[name].text, max);
    assert.deepStrictEqual(found.text.split('\n').map((l) => l.trim()).filter((l) => l && l[0] !== '#'), limits[name][max], name + ' ' + max);
    assert.strictEqual(found.choices, limits[name].choices, name);
  }
  const { declared, lightest } = new Function('T', 'let saver;' + fs.readFileSync(path.join(__dirname, '../../ui/saver.js'), 'utf8') + '; return saver;')((en) => en);
  for (const name of Object.keys(names.heights)) assert.strictEqual(declared(name), names.heights[name], name);
  for (const c of names.choices) {
    const all = c.names.map((name, i) => ({ name, safe: !(c.unsafe || []).includes(i), geo: (c.blocked || []).includes(i) }));
    for (const max of [0, 480, 720]) assert.strictEqual(lightest(all, max), c[max], c.names + ' ' + max);
  }
});

test('data saving: the TV only gets the qualities allowed, and the pieces come from the source', async () => {
  const main = '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="it",URI="a/it.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=6000000,RESOLUTION=1920x1080,AUDIO="a"\nv/fhd.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=1000000,RESOLUTION=854x480,AUDIO="a"\nv/sd.m3u8\n';
  const up = http.createServer((req, res) => {
    if (req.url === '/l.m3u') res.end('#EXTM3U\n#EXTINF:-1,Uno\nhttp://' + req.headers.host + '/uno.m3u8\n#EXTINF:-1,Due\nhttp://' + req.headers.host + '/due.m3u8\n#EXTINF:-1,Tre\n#EXTVLCOPT:http-user-agent=X\nhttp://' + req.headers.host + '/uno.m3u8\n');
    else if (req.url === '/due.m3u8') res.end('#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\n1.ts\n');
    else res.end(main);
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const site = 'http://127.0.0.1:' + up.address().port, s = new LocalServer(), { port, token } = await s.listen(), here = 'http://127.0.0.1:' + port + '/';
  const tv = (method, p, data) => ask(here + p, { method, headers: { Authorization: 'Bearer ' + token }, body: data && JSON.stringify(data) });
  const addresses = (text) => text.split('\n').filter((l) => l && l[0] !== '#');
  let saved = { rev: 0 }, following = true;
  const follow = (async () => { while (following) { const r = (await tv('GET', 'remote?rev=' + saved.rev)).json; if (following) saved = r; } })().catch(() => {});
  try {
    const list = cleanList({ type: 'm3u', url: site + '/l.m3u' });
    await tv('POST', 'lists', { rev: 0, lists: [list], devices: [], load: true });
    for (let i = 0; i < 100 && !s.answer; i++) await wait(20);
    const [uno, due, tre] = s.answer && JSON.parse(s.answer).channels, where = async (c) => (await tv('GET', 'tv/source?id=' + c.id)).json;
    assert.strictEqual((await where(uno)).url, site + '/uno.m3u8', 'off: straight from the source');
    assert.deepStrictEqual((await tv('POST', 'manage/saver', { max: 480 })).json.saver, { max: 480 });
    assert.strictEqual(saved.saver, 480, 'the page keeps it');
    const light = await where(uno), text = (await ask(light.url)).text;
    assert.deepStrictEqual(addresses(text), [site + '/v/sd.m3u8']);
    assert.ok(text.includes('URI="' + site + '/a/it.m3u8"'));
    assert.strictEqual(addresses((await ask(here + light.all)).text).length, 2, 'the whole choice stays known');
    // One quality only: nothing to do.
    assert.strictEqual((await where(due)).url, site + '/due.m3u8');
    // With headers of its own everything goes on passing through here.
    assert.ok(addresses((await ask((await where(tre)).url)).text)[0].startsWith('relay?id='));
    assert.deepStrictEqual((await tv('POST', 'manage/saver', { max: 'x' })).json.saver, { max: null });
  } finally { following = false; s.close(); up.close(); await follow; }
});

test('technical info: codec, HDR, audio and bitrate read from the stream', () => {
  const probe = require('../../ui/probe');
  const [one] = probe.playlist('#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",LANGUAGE="it",DEFAULT=YES,CHANNELS="6"\n'
    + '#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080,FRAME-RATE=50.000,CODECS="avc1.640028,mp4a.40.2",AUDIO="a",VIDEO-RANGE=SDR\nx/1.m3u8').variants;
  assert.deepStrictEqual([one.uri, one.video, one.profile, one.audio, one.channels, one.height, one.fps, one.hdr, one.languages], ['x/1.m3u8', 'H.264', 'High, livello 4.0', 'AAC LC', 6, 1080, 50, 'no (SDR)', ['it']]);
  // Names of the audio tracks: taken only when it is certain which is which.
  const sound = (group, language, name) => '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="' + group + '",LANGUAGE="' + language + '",NAME="' + name + '"\n', quality = (group) => '#EXT-X-STREAM-INF:BANDWIDTH=1,AUDIO="' + group + '"\n' + group + '.m3u8\n';
  const three = (g) => sound(g, 'ita', 'Italiano') + sound(g, 'qaa', 'Originale') + sound(g, 'qad', 'Audiodescrizione');
  const names = (tracks, text) => probe.matched(tracks.map((language) => ({ language })), probe.playlist('#EXTM3U\n' + text).sounds).map((s) => s && s.NAME);
  assert.deepStrictEqual(names(['it', '', ''], quality('a') + quality('b') + three('a') + three('b')), ['Italiano', 'Originale', 'Audiodescrizione']);
  assert.deepStrictEqual(names(['it', '', '', ''], quality('a') + three('a')), ['Italiano', null, null, null]);
  assert.deepStrictEqual(names(['', 'it', ''], quality('a') + three('a')), [null, 'Italiano', null]);
  assert.deepStrictEqual(names(['qad', 'qaa', 'ita', ''], quality('a') + three('a')), ['Audiodescrizione', 'Originale', 'Italiano', null]);
  assert.deepStrictEqual(names(['', '', ''], quality('a') + three('a')), [null, null, null]);
  assert.deepStrictEqual(names(['it', ''], quality('a') + quality('b') + three('a') + sound('b', 'ita', 'Italiano')), [null, null]);
  const media = probe.playlist('#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k"\n#EXTINF:6,\na.ts\n#EXTINF:6,\nb.ts');
  assert.deepStrictEqual([media.encrypted, media.segments.length], [true, 2]);
  assert.strictEqual(probe.bytes(new Uint8Array(1000)), null);
  // First packets of two streams made with ffmpeg: H.264 and HEVC 4K HLG.
  const packets = (name) => probe.bytes(new Uint8Array(zlib.gunzipSync(fs.readFileSync(path.join(__dirname, name)))));
  const hd = packets('h264.ts.gz'), uhd = packets('hevc-hlg.ts.gz');
  assert.deepStrictEqual([hd.video, hd.width, hd.height, hd.fps, hd.audio, hd.channels, hd.languages], ['H.264', 1920, 1080, 25, 'AAC LC', 2, ['ita']]);
  assert.deepStrictEqual([uhd.video, uhd.profile, uhd.width, uhd.height, uhd.fps, uhd.hdr, uhd.audio, uhd.channels], ['HEVC', 'Main 10, livello 5.1', 3840, 2160, 50, 'HLG', 'Dolby Digital', 6]);
});

test('link to show: user, password and token covered', () => {
  const { coverLink, stripCredentials } = require('../service/links');
  // The same examples as the app and the server.
  for (const [url, shown] of require('../../../packages/library_core/test/cover_links.json')) assert.strictEqual(coverLink(url), shown);
  for (const [url, clean] of require('../../../packages/library_core/test/strip_links.json')) assert.strictEqual(stripCredentials(url), clean);
});

test('link of a channel: the one in the list, and the one it leads to', async () => {
  const up = http.createServer((q, r) => {
    if (q.url === '/') r.end('#EXTM3U\n#EXTINF:-1 group-title="A",Rai 1\nhttp://' + q.headers.host + '/live/ugo/segreta/1.m3u8\n');
    else if (q.url.startsWith('/live/')) { r.statusCode = 302; r.setHeader('Location', '/cdn/x.m3u8?token=xyz'); r.end(); }
    else { r.setHeader('Content-Type', 'application/vnd.apple.mpegurl'); r.end('#EXTM3U\n#EXTINF:2,\nseg.ts\n'); }
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const s = new LocalServer();
  s.lcn = new Lcn('http://127.0.0.1:1/');
  s.changed = async () => { s.rev++; };
  const { port, token } = await s.listen(), site = 'http://127.0.0.1:' + up.address().port;
  const get = async (p) => (await ask('http://127.0.0.1:' + port + '/' + p, { headers: { Authorization: 'Bearer ' + token } })).json;
  try {
    await s.add({ type: 'm3u', url: site + '/' });
    const id = JSON.parse(s.answer).channels[0].id, link = async () => (await get('tv/link?channel=' + id)).versions[0];
    const before = await link();
    assert.strictEqual(before.url, site + '/live/ugo/segreta/1.m3u8');
    assert.strictEqual(before.hidden, site + '/live/***/***/1.m3u8');
    assert.strictEqual(before.final, undefined);
    const after = (await get('tv/link?channel=' + id + '&follow=' + id)).versions[0];
    assert.strictEqual(after.final, site + '/cdn/x.m3u8?token=xyz');
    assert.strictEqual(after.finalHidden, site + '/cdn/x.m3u8?token=***');
  } finally { s.close(); up.close(); }
});

test('QR code: structure and capacity', () => {
  const { make } = require('../../ui/qr');
  // Tested with an independent reader (zxing-cpp) from version 1 to 40.
  const m = make('http://h.it/rai1.m3u8');
  assert.strictEqual(m.length, 25);
  assert.strictEqual(m.slice(0, 7).map((r) => r.slice(0, 7).map(Number).join('')).join(), '1111111,1000001,1011101,1011101,1011101,1000001,1111111');
  assert.strictEqual(make('x'.repeat(2953)).length, 177);
  assert.strictEqual(make('x'.repeat(2954)), null);
});

test('WorldLiveTV: choice, channels resolved by the component, VPN, protected ones and restarts', async () => {
  const os = require('os'), dir = fs.mkdtempSync(path.join(os.tmpdir(), 'wltv-')), fake = path.join(dir, 'python');
  const seen = [], site = http.createServer((req, res) => {
    if (req.url.startsWith('/list.m3u')) { res.end('#EXTM3U\n' + [['Uno', 'rai/Uno'], ['Chiuso', 'la7/Chiuso'], ['Tubo', 'yt/Tubo'], ['Estero', 'rai/Estero'], ['Spento', 'rai/Spento'], ['Fermo', 'rai/Fermo'], ['Dash', 'rai/Dash']].map(([n, p]) => '#EXTINF:-1 group-title="Italia",' + n + '\nplugin://plugin.video.wltvhelper/play/' + p).join('\n')); return; }
    seen.push([req.url, req.headers.referer]);
    res.setHeader('Content-Type', 'application/vnd.apple.mpegurl');
    assert.strictEqual(req.headers['accept-encoding'], 'identity');
    // A site that compresses without being asked.
    if (req.url === '/uno') { res.setHeader('Content-Encoding', 'gzip'); res.end(zlib.gzipSync('#EXTM3U\npart.ts\n')); return; }
    res.end('#EXTM3U\npart.ts\n');
  });
  await new Promise((done) => site.listen(0, '127.0.0.1', done));
  const at = 'http://127.0.0.1:' + site.address().port;
  // A component that answers like the real one: the add-on arrives after the first question.
  fs.writeFileSync(fake, '#!' + process.execPath + `
    const http = require('http'), fs = require('fs'), log = (x) => fs.appendFileSync(${JSON.stringify(path.join(dir, 'log'))}, x + '\\n');
    if (process.argv.slice(2).join(' ') !== '-I -m wltv_resolver serve --until-eof') process.exit(3);
    log('start'); let asked = 0, addon = { installed: { version: '1.0', hotfix: 8, installed_at: 1 }, previous: { version: '1.0', hotfix: 0 }, skipped: null, checked_at: 1798000000.5, error: null, updating: false };
    process.stdin.resume(); process.stdin.on('end', () => process.exit(0));
    http.createServer((req, res) => {
      const u = new URL(req.url, 'http://x'), send = (s, d) => { res.statusCode = s; res.end(JSON.stringify(d)); };
      if (req.headers.authorization !== 'Bearer ' + process.env.PALINSESTRA_WLTV_TOKEN) return send(401, {});
      if (u.pathname === '/v1/addon') return send(200, addon);
      if (req.method === 'POST') {
        log('addon ' + u.pathname);
        if (u.pathname === '/v1/update') return send(502, { error: 'update_failed' });
        addon = { installed: addon.previous, previous: null, skipped: addon.installed, checked_at: 1798000100, error: null, updating: false };
        return send(200, addon);
      }
      if (u.pathname === '/v1/unprotected') return send(200, { broadcasters: ['rai'] });
      if (!asked++) return send(503, { error: 'not_installed' });
      if (u.pathname === '/v1/lists') return send(200, { lists: [{ id: 'dtt', name: 'DTT', groups: [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }] }] });
      if (u.pathname === '/v1/lists/url') { log('pick ' + u.searchParams.getAll('pick').join(';')); return send(200, { url: '${at}/list.m3u' }); }
      const name = u.searchParams.get('url').split('/').pop(); log(name + ' ' + u.searchParams.get('proxy'));
      if (name === 'Uno') return send(200, { url: '${at}/uno', headers: { Referer: 'http://r/', 'Accept-Encoding': 'gzip, deflate' }, manifest: 'hls', drm: null });
      if (name === 'Chiuso') return send(200, { url: '${at}/x.mpd', headers: {}, manifest: 'dash', drm: { system: 'widevine', license_key: 'https://lic.example/secret|A=1|R{SSM}|' } });
      if (name === 'Dash') return send(200, { url: '${at}/x.mpd', headers: {}, manifest: 'dash', drm: null });
      if (name === 'Tubo') return send(200, { url: 'plugin://plugin.video.youtube/play/?video_id=M7lc1UVf-VE', headers: {}, manifest: null, drm: null });
      if (name === 'Estero') return send(451, { error: 'wrong_country' });
      if (name === 'Fermo') process.exit(1);
      send(404, { error: 'not_found' });
    }).listen(0, '127.0.0.1', function () { console.log('a line of the add-on\\n' + JSON.stringify({ event: 'ready', port: this.address().port })); });
  `);
  fs.chmodSync(fake, 0o755);
  // The module reads the variables only once: a fresh copy of the service, with the component.
  const drop = () => { for (const k of Object.keys(require.cache)) if (k.includes(path.join('webos', 'service'))) delete require.cache[k]; };
  Object.assign(process.env, { PALINSESTRA_WLTV_PYTHON: fake, PALINSESTRA_WLTV_DATA: path.join(dir, 'data') });
  drop();
  const fresh = require('../service/server'), server = new fresh.LocalServer();
  require('../service/wltv').GUIDES.length = 0; // no guides from the real sites
  delete process.env.PALINSESTRA_WLTV_PYTHON;
  delete process.env.PALINSESTRA_WLTV_DATA;
  drop();
  try {
    const { port, token } = await server.listen(), base = 'http://127.0.0.1:' + port + '/', headers = { Authorization: 'Bearer ' + token };
    server.changed = async () => {};
    const post = (action, data) => ask(base + 'manage/' + action, { method: 'POST', headers, body: JSON.stringify(data) });
    assert.strictEqual((await ask(base + 'manage/state', { headers })).json.worldlive, true);
    assert.ok(!fs.existsSync(path.join(dir, 'log')), 'it does not start until somebody uses it');
    assert.deepStrictEqual((await post('worldlive', {})).json.lists.map((l) => [l.id, l.groups.length]), [['dtt', 2]]);
    assert.ok((await post('worldliveSet', { picks: {} })).status >= 400);
    let list = (await post('worldliveSet', { picks: { dtt: ['a'] } })).json.lists[0];
    assert.deepStrictEqual([list.name, list.count, list.worldlive], ['WorldLiveTV', 7, { dtt: ['a'] }]);
    list = (await post('worldliveSet', { id: list.id, picks: { dtt: [] } })).json.lists;
    assert.deepStrictEqual(list.map((l) => l.worldlive), [{ dtt: [] }]);
    for (let i = 0; i < 50 && !server.answer; i++) await wait(50);
    const channels = JSON.parse(server.answer).channels, id = (name) => channels.find((c) => c.name === name).id;
    const source = (name) => ask(base + 'tv/source?id=' + id(name), { headers });
    const uno = (await source('Uno')).json;
    assert.strictEqual(uno.kind, 'hls');
    // It has a header: it goes through here, and so do the parts.
    assert.ok(uno.url.startsWith(base + 'relay?'));
    assert.ok((await ask(uno.url)).text.includes('&u=' + encodeURIComponent(at + '/part.ts')));
    assert.deepStrictEqual(seen, [['/uno', 'http://r/']]);
    const closed = (await source('Chiuso')).json;
    assert.deepStrictEqual([closed.kind, closed.url, closed.drm.systems, closed.drm.servers], ['dash', at + '/x.mpd', ['com.widevine.alpha'], ['com.widevine.alpha']]);
    assert.ok(!JSON.stringify(closed).includes('secret'), 'the licence server stays in the service');
    const dash = (await source('Dash')).json;
    assert.deepStrictEqual([dash.kind, dash.drm], ['dash', undefined]);
    assert.ok(dash.fetch.startsWith('fetch?'));
    assert.strictEqual((await source('Tubo')).json.official.video, 'M7lc1UVf-VE');
    assert.ok(/suo Paese/.test((await source('Estero')).json.message));
    assert.ok(/non è disponibile/.test((await source('Spento')).json.message));
    for (let i = 0; i < 50 && !server.wltv.free.size; i++) await wait(20);
    assert.deepStrictEqual(JSON.parse(server.answer).channels.map((c) => c.drm), [undefined, 'yes', undefined, undefined, undefined, undefined, undefined]);
    // Remembered also after the service has been closed.
    const again = new server.wltv.constructor();
    assert.deepStrictEqual(['rai/Uno', 'la7/Chiuso', 'yt/Tubo', 'rai/Altro', 'la7/Altro'].map((p) => again.mark('plugin://plugin.video.wltvhelper/play/' + p)), [undefined, 'yes', undefined, undefined, 'maybe']);
    // Version of the add-on, updating it and going back.
    assert.deepStrictEqual((await post('addon', {})).json, { installed: '1.0, hotfix 8', previous: '1.0', skipped: null, checked: 1798000000500, error: null, updating: false });
    assert.ok(/non si è scaricato/.test((await post('addon', { do: 'update' })).json.message));
    for (let i = 0; i < 2; i++) { // the second time is a repetition: it changes nothing
      const back = (await post('addon', { do: 'rollback', from: '1.0, hotfix 8' })).json;
      assert.deepStrictEqual([back.installed, back.previous, back.skipped], ['1.0', null, '1.0, hotfix 8']);
    }
    // If it drops, the next channel starts it again.
    assert.ok(/non risponde/.test((await source('Fermo')).json.message));
    assert.strictEqual((await source('Uno')).json.kind, 'hls');
    // With a VPN the component goes through it too.
    server.vpn.via = async () => ({ id: 'x', port: 4321, private: [] });
    await source('Uno');
    const log = fs.readFileSync(path.join(dir, 'log'), 'utf8').trim().split('\n');
    assert.deepStrictEqual(log.filter((l) => /start|pick/.test(l)), ['start', 'pick dtt:a', 'pick dtt:', 'start']);
    assert.deepStrictEqual(log.filter((l) => l.startsWith('addon')), ['addon /v1/update', 'addon /v1/rollback']);
    assert.deepStrictEqual(log.filter((l) => l.startsWith('Uno')), ['Uno ', 'Uno ', 'Uno 127.0.0.1:4321']);
    // Another link typed by hand: the choices are no longer true.
    delete server.vpn.via;
    await server.edit({ id: list[0].id, url: at + '/list.m3u?2' });
    assert.strictEqual(server.lists[0].picks, undefined);
  } finally {
    server.close();
    site.close();
    fs.rmSync ? fs.rmSync(dir, { recursive: true, force: true }) : (fs.rmSync || fs.rmdirSync)(dir, { recursive: true });
  }
});

test('the service answers in the language of the request, together too', async () => {
  const s = new LocalServer(), at = await s.listen();
  const say = async (lang) => (await ask('http://127.0.0.1:' + at.port + '/tv/niente', { headers: { 'Accept-Language': lang } })).json.message;
  try {
    assert.deepStrictEqual(await Promise.all(['it-IT,it;q=0.9', 'en-GB', 'fr'].map(say)), ['Token non valido', 'Invalid token', 'Invalid token']);
    await say('it');
  } finally { s.close(); }
});

test('protected channels: the instructions of the source, like library_core', () => {
  const { propertiesOf, fromResolver, forPage, impossible } = require('../service/drm');
  const P = 'inputstream.adaptive.', of = (...lines) => propertiesOf(lines.map((l) => [P + l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1)]));
  for (const clear of [[], ['manifest_type=mpd'], ['license_type=none'], ['drm={"none":{}}'], ['drm_legacy=none']]) assert.strictEqual(of(...clear).drm, null);
  const one = of('license_type=com.widevine.alpha', 'license_key=https://lic.example/w?a=1|User-Agent=Uno%2F1.0&X-Token=a%3Db|{"c":"b{SSM}","s":"B{SID}","k":"R{KID}"}|JBlicense;hdcp', 'server_certificate=Q0VSVA==').drm.configs[0];
  assert.deepStrictEqual([one.system, one.url, one.headers, one.body, one.unwrap, one.path, one.certificate],
    ['com.widevine.alpha', 'https://lic.example/w?a=1', { 'User-Agent': 'Uno/1.0', 'X-Token': 'a=b' }, '{"c":"{CHA-B64}","s":"{SID-B64U}","k":"{KID-UUID}"}', ['json', 'base64'], 'license', 'Q0VSVA==']);
  for (const tail of ['', '||R{SSM}|', '||R{SSM}|R']) { const c = of('license_type=com.widevine.alpha', 'license_key=https://lic.example/w' + tail).drm.configs[0]; assert.deepStrictEqual([c.url, c.body, c.unwrap], ['https://lic.example/w', undefined, []]); }
  const two = of('drm=' + JSON.stringify({
    'com.widevine.alpha': { priority: 2, license: { server_url: 'https://lic.example/w', req_params: '?x=1', req_data: Buffer.from('{"c":"{CHA-B64}"}').toString('base64'), wrapper: 'base64', unwrapper: 'base64,json,base64', unwrapper_params: { path_data: 'a/b' } } },
    'com.microsoft.playready': { priority: 1 },
  }), 'manifest_type=mpd', 'common_headers=Referer=https%3A%2F%2Fa.example', 'stream_headers=X-S=1');
  assert.deepStrictEqual([two.manifest, two.manifestHeaders, two.streamHeaders], ['dash', { Referer: 'https://a.example' }, { Referer: 'https://a.example', 'X-S': '1' }]);
  assert.deepStrictEqual(forPage(two.drm), { systems: ['com.microsoft.playready', 'com.widevine.alpha'], servers: ['com.widevine.alpha'], keys: {}, certificates: {} });
  const w = two.drm.configs[1];
  assert.deepStrictEqual([w.url, w.body, w.wrap, w.unwrap, w.path], ['https://lic.example/w?x=1', '{"c":"{CHA-B64}"}', ['base64'], ['base64', 'json', 'base64'], 'a/b']);
  const kid = '000102030405060708090a0b0c0d0e0f', key = '00112233445566778899aabbccddeeff', b64 = (h) => Buffer.from(h, 'hex').toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '');
  const jwk = JSON.stringify({ keys: [{ kty: 'oct', kid: b64(kid), k: b64(key) }] });
  for (const keys of [kid + ':' + key, JSON.stringify({ [kid]: key }), jwk, 'data:application/json;base64,' + Buffer.from(jwk).toString('base64')]) assert.deepStrictEqual(of('license_type=clearkey', 'license_key=' + keys).drm.configs[0].keys, { [kid]: key }, keys);
  assert.strictEqual(impossible(one && of('license_type=com.widevine.alpha').drm), null);
  assert.ok(/wiseplay/.test(impossible(of('license_type=com.huawei.wiseplay', 'license_key=x').drm)));
  assert.ok(/Apple/.test(impossible(fromResolver({ system: 'fairplay', license_key: 'x' }))));
});

test('protected channels: licence request and answer, like stream_core', () => {
  const { licenseRequest, licenseFrom, keysNotPublished } = require('../service/drm');
  const c = { bytes: Buffer.from([1, 2, 255]), session: 's', kid: '000102030405060708090a0b0c0d0e0f', init: Buffer.from('I'), headers: { SOAPAction: 'x' } };
  const config = (more) => Object.assign({ system: 'com.widevine.alpha', url: 'https://l/', headers: {}, keys: {}, wrap: [], unwrap: [] }, more);
  const plain = licenseRequest(config(), c, '', { Referer: 'r' });
  assert.deepStrictEqual([plain.method, plain.url, plain.body, plain.headers], ['POST', 'https://l/', c.bytes, { Referer: 'r', 'Content-Type': 'application/octet-stream', SOAPAction: 'x' }]);
  assert.strictEqual(licenseRequest(config({ url: undefined }), c, 'https://in.the/manifest', null).url, 'https://in.the/manifest');
  const get = licenseRequest(config({ url: 'https://l/?c={CHA-B64U}&k={KID-UUID}' }), c);
  assert.deepStrictEqual([get.method, get.url, get.body], ['GET', 'https://l/?c=AQL%2F&k=00010203-0405-0607-0809-0a0b0c0d0e0f', null]);
  assert.deepStrictEqual(licenseRequest(config({ body: 'a={CHA-RAW}&d={CHA-DEC}&p={PSSH-B64}' }), c).body, Buffer.concat([Buffer.from('a='), c.bytes, Buffer.from('&d=1,2,255&p=SQ==')]));
  assert.strictEqual(licenseRequest(config({ body: '{"c":"{CHA-B64}"}', wrap: ['base64', 'urlenc'] }), c).body.toString(), encodeURIComponent(Buffer.from('{"c":"AQL/"}').toString('base64')));
  const answer = (unwrap, text, path) => licenseFrom(config({ unwrap, path }), Buffer.from(text)).toString();
  assert.strictEqual(answer(['json', 'base64'], '{"x":{"license":"T0s="}}', 'license'), 'OK');
  assert.strictEqual(answer(['json'], '{"a":[{"b":"OK"}]}', 'a/0/b'), 'OK');
  assert.strictEqual(answer(['xml', 'base64'], '<r><n:lic a="1">T0s=</n:lic></r>', 'lic'), 'OK');
  assert.strictEqual(answer(['http'], 'HTTP/1.1 200\r\nA: 1\r\n\r\nOK'), 'OK');
  assert.strictEqual(answer(['auto'], 'T0s='), 'OK');
  assert.throws(() => answer(['json'], '{}'), /Licenza non trovata/);
  const keys = { configs: [config({ system: 'org.w3.clearkey', keys: { a: 'b' } })] };
  assert.strictEqual(keysNotPublished(keys, 'urn:uuid:EDEF8BA9-79D6-4ACE-A3C8-27DCD51D21ED'), true);
  assert.strictEqual(keysNotPublished(keys, 'urn:uuid:edef8ba9-79d6-4ace-a3c8-27dcd51d21ed urn:uuid:e2719d58-a985-b3c9-781a-b030af78d30e'), false);
  assert.strictEqual(keysNotPublished({ configs: [config()] }, 'urn:uuid:edef8ba9-79d6-4ace-a3c8-27dcd51d21ed'), false);
});

// Parameter sets as a real 4K channel sends them: BT.2020 SDR in the description, HLG only in the SEI.
test('HLG declared only now and then: the stream goes through the service, which declares it always', async () => {
  const hlg = require('../service/hlg'), unit = (hex) => Buffer.from(hex, 'hex');
  const sps = '420101022000000300b00000030000030099a001e020021c4d9447b914af016a121c1228000003000800000301978297b9f80004c4b40002625b20';
  const fixed = sps.replace('6a121c12', '6a122412');
  const array = (type, hex) => Buffer.concat([Buffer.from([type, 0, 1, 0, hex.length / 2]), unit(hex)]);
  const box = (sei) => {
    const body = Buffer.concat([Buffer.alloc(22), Buffer.from([2]), array(0xa1, sps), array(0xa7, sei)]), size = Buffer.alloc(4);
    size.writeUInt32BE(body.length + 8);
    return Buffer.concat([unit('0000001066747970'), Buffer.alloc(8), size, Buffer.from('hvcC'), body]);
  };
  const init = box('4e0193011280'), plain = box('4e0193010e80');
  const pairs = hlg.learn(init);
  assert.deepStrictEqual(pairs.map((p) => p.map((b) => b.toString('hex'))), [[sps, fixed]]);
  assert.strictEqual(hlg.learn(plain), null); // really SDR
  assert.strictEqual(hlg.learn(plain, true).length, 1); // the playlist says HLG
  assert.strictEqual(hlg.learn(Buffer.from('ftyp')), null);
  assert.deepStrictEqual(['Rai 4K', 'RAI4K', 'Sky Uhd', 'Rai 1 HD', 'Mhlg'].map((n) => hlg.maybe(n, 'http://x/a')), [true, false, true, false, false]);

  const piece = Buffer.concat([Buffer.from('prima'), unit(sps), Buffer.alloc(70000, 7), unit(sps), Buffer.from('dopo')]);
  const wanted = piece.toString('hex').split(sps).join(fixed);
  for (const size of [1, 13, 58, 59, 60, 70001]) {
    const through = hlg.steady(pairs), out = [];
    through.on('data', (c) => out.push(c));
    for (let i = 0; i < piece.length; i += size) through.write(Buffer.from(piece.slice(i, i + size)));
    through.end();
    await new Promise((done) => through.on('end', done));
    assert.strictEqual(Buffer.concat(out).toString('hex'), wanted, 'split every ' + size);
  }

  const up = http.createServer((req, res) => {
    const base = 'http://127.0.0.1:' + up.address().port, whole = (b) => { res.setHeader('Content-Length', b.length); res.end(b); };
    switch (req.url) {
      case '/l.m3u': res.end('#EXTM3U\n#EXTINF:-1,Uno 4K\n' + base + '/a.m3u8\n#EXTINF:-1,Due UHD\n' + base + '/b.m3u8\n'); return;
      case '/a.m3u8': res.end('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,VIDEO-RANGE=HLG\nv.m3u8\n'); return;
      case '/b.m3u8': res.end('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nv.m3u8\n'); return;
      case '/v.m3u8': res.end('#EXTM3U\n#EXT-X-MAP:URI="i.mp4"\n#EXTINF:6,\ns.mp4\n'); return;
      case '/i.mp4': whole(init); return;
      case '/s.mp4': whole(piece); return;
      default: res.statusCode = 404; res.end();
    }
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const site = 'http://127.0.0.1:' + up.address().port, s = new LocalServer();
  const { port, token } = await s.listen(), base = 'http://127.0.0.1:' + port + '/', headers = { Authorization: 'Bearer ' + token };
  const bytes = (url) => new Promise((done, failed) => http.get(url, (r) => { const all = []; r.on('data', (c) => all.push(c)); r.on('end', () => done(Buffer.concat(all))); }).on('error', failed));
  try {
    await ask(base + 'lists', { method: 'POST', headers, body: JSON.stringify({ rev: 0, lists: [{ type: 'm3u', url: site + '/l.m3u' }], load: true }) });
    let all;
    for (let i = 0; i < 100; i++) { all = await ask(base + 'tv/channels', { headers }); if (all.status === 200) break; await wait(20); }
    const [uno, due] = await Promise.all(all.json.channels.map((c) => ask(base + 'tv/source?id=' + c.id, { headers })));
    assert.strictEqual(due.json.url, site + '/b.m3u8');
    assert.ok(uno.json.url.startsWith(base));
    const list = new URL((await ask(uno.json.url)).text.split('\n').find((l) => l.startsWith('relay?')), base).href;
    const text = (await ask(list)).text;
    assert.strictEqual((await bytes(new URL(/URI="([^"]+)"/.exec(text)[1], base).href)).toString('hex'), init.toString('hex').replace(sps, fixed));
    assert.strictEqual((await bytes(new URL(text.split('\n').find((l) => l.startsWith('relay?')), base).href)).toString('hex'), wanted);
  } finally { s.close(); up.close(); }
});

test('DASH and protected channels: pieces, licence, headers and cookies go through the service', async () => {
  const seen = [], site = http.createServer((req, res) => {
    const parts = [];
    req.on('data', (c) => parts.push(c));
    req.on('end', () => {
      seen.push([req.method, req.url, req.headers.referer, req.headers['x-t'], req.headers.cookie, req.headers.range, Buffer.concat(parts).toString()]);
      if (req.url === '/go.mpd') { res.writeHead(302, { Location: '/real/a.mpd', 'Set-Cookie': 'pass=1; Path=/' }); res.end(); return; }
      if (req.url === '/real/a.mpd') { res.setHeader('Content-Type', 'application/dash+xml'); res.end('<MPD>urn:uuid:edef8ba9-79d6-4ace-a3c8-27dcd51d21ed</MPD>'); return; }
      if (req.url === '/lic') { res.end('{"license":"T0s="}'); return; }
      if (req.url === '/real/1.m4s') { res.statusCode = 206; res.setHeader('Content-Range', 'bytes 0-1/9'); res.end('AB'); return; }
      if (req.url === '/hidden') { res.setHeader('Content-Type', 'text/plain'); res.end('<?xml version="1.0"?><MPD></MPD>'); return; }
      res.statusCode = req.url === '/no' ? 403 : 404;
      res.end();
    });
  });
  await new Promise((done) => site.listen(0, '127.0.0.1', done));
  const at = 'http://127.0.0.1:' + site.address().port, K = '#KODIPROP:inputstream.adaptive.', s = new LocalServer();
  const { port, token } = await s.listen(), base = 'http://127.0.0.1:' + port + '/', headers = { Authorization: 'Bearer ' + token };
  try {
    const r = new M3uReader();
    r.write(Buffer.from('#EXTM3U\n#EXTINF:-1,Uno\n' + K + 'license_type=widevine\n' + K + 'license_key=' + at + '/lic|X-T=7|{"c":"b{SSM}"}|JBlicense\n' + K + 'stream_headers=X-T=s\n' + at + '/go.mpd|Referer=http://r/\n'
      + '#EXTINF:-1,Chiavi\n' + K + 'license_type=clearkey\n' + K + 'license_key=' + '00'.repeat(16) + ':' + '11'.repeat(16) + '\n' + at + '/real/a.mpd\n'
      + '#EXTINF:-1,Nascosto\n' + at + '/hidden\n#EXTINF:-1,Rtsp\nrtsp://h/x\n#EXTINF:-1,Liscio\n' + K + 'license_type=playready\nhttp://h/x.ism/Manifest\n'));
    const found = r.end();
    found.entries.forEach((e, i) => { Object.assign(e, { id: 'c' + i, list: 'l' }); s.byId.set(e.id, e); });
    const get = (p, more) => ask(base + p, Object.assign({ headers }, more)), source = async (i) => (await get('tv/source?id=c' + i)).json;
    const uno = await source(0);
    assert.deepStrictEqual([uno.kind, uno.url, uno.drm], ['dash', at + '/go.mpd', { systems: ['com.widevine.alpha'], servers: ['com.widevine.alpha'], keys: {}, certificates: {} }]);
    const mpd = await ask(base + uno.fetch + '&t=manifest&u=' + encodeURIComponent(uno.url));
    assert.deepStrictEqual([mpd.status, decodeURIComponent(mpd.headers['x-final-url'])], [200, at + '/real/a.mpd']);
    const piece = await ask(base + uno.fetch + '&t=media&u=' + encodeURIComponent(at + '/real/1.m4s'), { headers: { Range: 'bytes=0-1' } });
    assert.deepStrictEqual([piece.status, piece.text, piece.headers['content-range']], [206, 'AB', 'bytes 0-1/9']);
    assert.deepStrictEqual(seen[seen.length - 1], ['GET', '/real/1.m4s', 'http://r/', 's', 'pass=1', 'bytes=0-1', '']);
    const ask1 = JSON.stringify({ system: 'com.widevine.alpha', url: 'https://licenza.invalid/', challenge: Buffer.from([1, 2, 255]).toString('base64'), headers: {} });
    assert.strictEqual((await ask(base + uno.license, { method: 'POST', body: ask1 })).text, 'OK');
    assert.deepStrictEqual(seen[seen.length - 1], ['POST', '/lic', 'http://r/', '7', 'pass=1', undefined, '{"c":"AQL/"}']);
    s.byId.get('c0').protection.configs[0].url = at + '/no';
    assert.strictEqual((await ask(base + uno.license, { method: 'POST', body: ask1 })).status, 403);
    assert.strictEqual((await ask(base + uno.fetch.replace(token, 'x') + '&u=' + at)).status, 401);
    // Keys the broadcaster did not publish are not used.
    const keys = await source(1);
    const no = await ask(base + keys.fetch + '&t=manifest&u=' + encodeURIComponent(keys.url));
    assert.deepStrictEqual([no.status, /non ha pubblicato/.test(no.json.refused)], [403, true]);
    assert.strictEqual((await source(2)).kind, 'dash');
    assert.ok(/RTSP/.test((await source(3)).refused));
    assert.ok(/Smooth/.test((await source(4)).refused));
  } finally { s.close(); site.close(); }
});

test('channels of the local network: RTP and plain UDP become a continuous stream', async () => {
  const dgram = require('dgram'), { addressOf, payload, relay } = require('../service/multicast');
  assert.deepStrictEqual(addressOf('udp://@239.0.0.1:1234'), { host: '239.0.0.1', port: 1234, rtp: false });
  assert.deepStrictEqual(addressOf('rtp://10.0.0.1@239.0.0.1:5?x'), { host: '239.0.0.1', port: 5, rtp: true });
  assert.strictEqual(addressOf('udp://nome:1'), null);
  const ts = Buffer.alloc(188, 0x47), rtp = Buffer.concat([Buffer.from([0x80, 33]), Buffer.alloc(10), ts]);
  assert.deepStrictEqual([payload(ts), payload(rtp)], [ts, ts]);
  const server = http.createServer((req, res) => relay('udp://@127.0.0.1:45671', res).catch(() => res.end()));
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  const from = dgram.createSocket('udp4'), timer = setInterval(() => from.send(rtp, 45671, '127.0.0.1'), 20);
  try {
    const first = await new Promise((done) => http.get({ port: server.address().port, host: '127.0.0.1' }, (res) => res.once('data', (d) => { done([res.headers['content-type'], d[0]]); res.destroy(); })));
    assert.deepStrictEqual(first, ['video/mp2t', 0x47]);
  } finally { clearInterval(timer); from.close(); server.close(); }
});

test('server page from the address of the TV: everything passes, only towards that server', async () => {
  const { Tunnel } = require('../service/tunnel'), seen = [];
  const site = http.createServer((req, res) => { const parts = []; req.on('data', (c) => parts.push(c)); req.on('end', () => { seen.push([req.method, req.url, req.headers.host, req.headers.origin, req.headers.authorization, Buffer.concat(parts).toString()]); res.writeHead(201, { 'X-A': '1' }); res.end('OK'); }); });
  await new Promise((done) => site.listen(0, '127.0.0.1', done));
  const host = '127.0.0.1:' + site.address().port, t = new Tunnel(null, 0);
  try {
    await assert.rejects(t.lead('file:///etc'));
    const near = await t.lead('http://' + host + '/casa/');
    const r = await ask(near + '/tv/pair?a=1', { method: 'POST', headers: { Origin: near, Authorization: 'Bearer x' }, body: 'dati' });
    assert.deepStrictEqual([r.status, r.text, r.headers['x-a']], [201, 'OK', '1']);
    assert.deepStrictEqual(seen, [['POST', '/casa/tv/pair?a=1', host, 'http://' + host, 'Bearer x', 'dati']]);
    assert.strictEqual((await ask(near + '/tv', { headers: { Host: 'altro.example' } })).status, 421);
    assert.strictEqual(seen.length, 1);
    site.close();
    site.closeAllConnections && site.closeAllConnections();
    assert.ok(/non risponde/.test((await ask(near + '/tv', { headers: { 'Accept-Language': 'it' } })).json.message));
  } finally { t.close(); site.close(); }
});

test('catch-up: the same addresses as library_core', () => {
  const { catchupOf, catchupUrl, canReplay } = require('../service/catchup');
  const x = JSON.parse(fs.readFileSync(path.join(__dirname, '../../../packages/library_core/test/catchup.json'), 'utf8'));
  for (const c of x.cases) {
    const info = catchupOf(c.attributes, c.header || {});
    if (c.days) assert.strictEqual(info.days, c.days);
    assert.strictEqual(info ? catchupUrl(c.live, info, x.start, x.end, x.now) : null, c.url, JSON.stringify(c));
  }
  const now = Date.now();
  assert.deepStrictEqual([-25, -1, 1].map((h) => canReplay({ mode: 'append', days: 1 }, now + h * 3600000, now)), [false, true, false]);
});

test('film catalogue: read in pieces split anywhere, refused if it is not whole', () => {
  const { Items } = require('../service/films'), read = (parts) => { const out = [], items = new Items((x) => out.push(x)); for (const p of parts) items.write(p); items.end(); return out; };
  const list = Buffer.from('[{"a":"è [ } \\" \\\\","b":{"c":[1,{"d":2}]}}, {"a":2}]'), map = Buffer.from('{"1":{"a":1},"2":{"a":2}}');
  for (const all of [list, map]) {
    const whole = JSON.parse(all.toString()), expected = Object.keys(whole).map((k) => whole[k]);
    for (let i = 0; i <= all.length; i++) assert.deepStrictEqual(read([all.slice(0, i), all.slice(i)]), expected);
    assert.deepStrictEqual(read(Array.from(all, (b) => Buffer.from([b]))), expected);
    assert.throws(() => read([all.slice(0, -1)]));
  }
  assert.deepStrictEqual([read([Buffer.from('[]')]), read([Buffer.from('{}')])], [[], []]);
  for (const bad of ['', '<html>', '{"error":"x"}', '{"user_info":{"auth":0}}']) assert.throws(() => read([Buffer.from(bad)]), undefined, bad);
});

test('guide: past programmes only for the channels with catch-up', () => {
  const now = Date.now(), at = (h) => new Date(now + h * 3600000).toISOString().replace(/\D/g, '').slice(0, 14) + ' +0000';
  const g = new GuideReader(new Set(['uno', 'due']), now, new Map([['uno', 2]]));
  const p = (id, h) => '<programme channel="' + id + '" start="' + at(h) + '" stop="' + at(h + 1) + '"><title>' + id + h + '</title><desc>x</desc></programme>';
  g.write('<tv>' + [-60, -30, -1.5, 0].map((h) => p('uno', h) + p('due', h)).join('') + '</tv>');
  g.end();
  assert.deepStrictEqual(g.found.get('uno').map((x) => x.title), ['uno-30', 'uno-1.5', 'uno0']);
  assert.ok(g.found.get('due').every((x) => x.stop > now - 5 * 3600000) && !g.found.get('due').some((x) => x.title === 'due-30'));
});

test('favourites, reminders, catch-up, films and series without a server', async () => {
  const seen = [], id = '0123456789abcdef', now = Math.floor(Date.now() / 1000), b64 = (t) => Buffer.from(t).toString('base64');
  const MANY = 3000, png = Buffer.from('89504e470d0a1a0a0000000d49484452', 'hex');
  const up = http.createServer((req, res) => {
    const u = new URL(req.url, 'http://x'), action = u.searchParams.get('action'), here = 'http://' + req.headers.host;
    seen.push(req.url + (req.headers.range ? ' ' + req.headers.range : ''));
    if (u.pathname === '/xmltv.php') { res.end('<tv><programme channel="rai1.it" start="' + stamp(-0.5) + '" stop="' + stamp(0.5) + '"><title>Adesso</title></programme><programme channel="rai1.it" start="' + stamp(1) + '" stop="' + stamp(2) + '"><title>La Piovra</title></programme></tv>'); return; }
    if (u.pathname === '/player_api.php') {
      const answers = {
        get_live_categories: [{ category_id: '1', category_name: 'Italia' }],
        get_live_streams: [{ name: 'Rai 1', stream_id: 7, category_id: '1', epg_channel_id: 'rai1.it', tv_archive: 1, tv_archive_duration: '3' }, { name: 'Rai 2', stream_id: 8, category_id: '1' }],
        get_simple_data_table: { epg_listings: [{ start_timestamp: now - 90000, stop_timestamp: now - 86400, title: b64('Ieri'), description: b64('') }] },
        get_vod_categories: [{ category_id: '5', category_name: 'Commedie' }, { category_id: '6', category_name: 'Vietati' }],
        get_vod_streams: Array.from({ length: MANY }, (x, i) => ({ stream_id: 100 + i, name: i === 9 ? 'Perché nò (1999)' : 'Film ' + i, category_id: i % 10 === 1 ? '6' : '5', added: String(1000 + i), stream_icon: here + '/p.png', container_extension: 'mkv' })),
        get_vod_info: { info: { plot: 'Trama', duration_secs: 5400 }, movie_data: { container_extension: 'mkv' } },
        get_series_categories: [{ category_id: '9', category_name: 'Gialli' }],
        get_series: { 1: { series_id: 3, name: 'Serie', category_id: '9' } },
        get_series_info: { info: [], episodes: { 1: [{ id: '55', episode_num: 1, title: 'Primo', container_extension: 'mp4' }, { id: '56', episode_num: 2, title: 'Secondo', container_extension: 'mp4' }] } },
      };
      res.end(JSON.stringify(action ? answers[action] : { user_info: { auth: 1, allowed_output_formats: ['m3u8', 'ts'] }, server_info: {} }));
    } else if (u.pathname === '/p.png') res.end(png);
    else if (/^\/(movie|series)\//.test(u.pathname)) { res.statusCode = req.headers.range ? 206 : 200; if (req.headers.range) res.setHeader('Content-Range', 'bytes 0-3/100'); res.setHeader('Content-Type', 'video/mp4'); res.end('film'); } else if (/timeshift/.test(u.pathname)) { res.setHeader('Content-Type', 'application/vnd.apple.mpegurl'); res.end('#EXTM3U\n'); } else { res.statusCode = 404; res.end(); }
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'film')), list = { id, type: 'xtream', name: 'Mia', server: 'http://127.0.0.1:' + up.address().port, username: 'io', password: 'segreta' };
  const open = async (personal) => {
    const s = new LocalServer();
    s.films.places = [dir];
    s.changed = async () => { s.rev++; };
    const { port, logos, token } = await s.listen();
    const tv = async (method, p, data) => { const r = await ask('http://127.0.0.1:' + port + '/' + p, { method, headers: { Authorization: 'Bearer ' + token }, body: data && JSON.stringify(data) }); return Object.assign({ status: r.status, text: r.text }, { data: r.json }); };
    await tv('POST', 'lists', { rev: 0, load: true, lists: [list], personal });
    await s.loading;
    while (!s.answer) await wait(20);
    return { s, tv, logos, token };
  };
  let { s, tv, logos, token } = await open();
  try {
    const { channels, features } = (await tv('GET', 'tv/channels')).data, [uno, due] = channels;
    assert.deepStrictEqual(features, { recordings: false, films: true, vpn: false });
    assert.deepStrictEqual([uno.replayDays, due.replayDays], [3, undefined]);

    // Favourites and reminders.
    const start = (await tv('GET', 'sync')).data;
    assert.deepStrictEqual(start, { rev: 0, state: { favorites: {}, reminders: {}, series: {} } });
    const wanted = { favorites: { Preferiti: [uno.id] }, reminders: { a: { channel: uno.id, title: 'La Piovra', start: new Date(Date.now() + 3600000).toISOString() }, b: { start: '2020-01-01T00:00:00Z' } } };
    let r = await tv('PUT', 'sync', { rev: 0, state: wanted });
    assert.deepStrictEqual([r.status, r.data.rev, Object.keys(r.data.state.reminders)], [200, 1, ['a']]);
    const kept = { sync: r.data.keep };
    r = await tv('PUT', 'sync', { rev: 0, state: { favorites: {} } });
    assert.deepStrictEqual([r.status, r.data.rev, r.data.state.favorites], [409, 1, { Preferiti: [uno.id] }]);
    const group = { id, group: 'Italia' };
    assert.deepStrictEqual((await s.channels(group)).items.map((x) => x.favorite), [true, undefined]);
    await s.favorite(Object.assign({ key: due.id, on: true }, group));
    assert.deepStrictEqual(s.remoteState().sync.state.favorites, { Preferiti: [uno.id, due.id] });
    await s.favorite(Object.assign({ key: due.id, on: false }, group));
    assert.ok(!s.personal.isFavorite(due.id));

    // Guide with the past, and catch-up.
    const guide = (await tv('GET', 'v1/channels/' + uno.id + '/guide?from=' + new Date(Date.now() - 3 * 86400000).toISOString() + '&to=' + new Date(Date.now() + 86400000).toISOString())).data;
    assert.deepStrictEqual(guide.map((p) => p.title), ['Ieri', 'Adesso', 'La Piovra']);
    r = (await tv('GET', 'tv/replay?channel=' + uno.id + '&start=' + (now - 90000) + '&end=' + (now - 86400))).data;
    assert.ok(/\/timeshift\/io\/segreta\/60\/[-\d:]+\/7\.(m3u8|ts)$/.test(r.url), r.url);
    assert.ok((await tv('GET', r.relay)).status === 200);
    for (const bad of [[due.id, now - 7200, now - 3600], [uno.id, now - 5 * 86400, now - 5 * 86400 + 60], [uno.id, now + 60, now + 120], ['boh', now - 60, now]]) assert.strictEqual((await tv('GET', 'tv/replay?channel=' + bad[0] + '&start=' + bad[1] + '&end=' + bad[2])).status, 502);

    // Search.
    assert.deepStrictEqual((await tv('GET', 'v1/search?q=piovra%20la')).data.map((x) => [x.channelId, x.channel, x.title]), [[uno.id, 'Rai 1', 'La Piovra']]);

    // Films: the catalogue once, then from the file.
    assert.deepStrictEqual((await tv('GET', 'tv/films/movie/categories')).data, [{ id: id + '.5', name: 'Commedie', count: 2700 }, { id: id + '.6', name: 'Vietati', count: 300 }]);
    r = (await tv('GET', 'tv/films/movie?offset=2990&limit=60')).data;
    assert.deepStrictEqual([r.total, r.titles.length, r.titles[0].id, r.titles[0].name, r.titles[0].category], [MANY, 10, id + '.3090', 'Film 2990', 'Commedie']);
    assert.strictEqual((await tv('GET', 'tv/films/movie?sort=added&limit=1')).data.titles[0].name, 'Film 2999');
    r = (await tv('GET', 'tv/films/movie?q=PERCHE')).data;
    assert.deepStrictEqual([r.total, r.titles[0].year, r.titles[0].poster], [1, 1999, list.server + '/p.png']);
    const film = (await tv('GET', 'tv/films/movie/' + id + '.109')).data;
    assert.deepStrictEqual([film.name, film.plot, film.duration, film.format, film.list], ['Perché nò (1999)', 'Trama', 5400, 'mkv', undefined]);
    r = (await tv('GET', 'tv/film?kind=movie&id=' + id + '.109&format=mkv')).data;
    assert.deepStrictEqual([r.kind, r.url], ['file', list.server + '/movie/io/segreta/109.mkv']);
    await ask('http://127.0.0.1:' + s.http.address().port + '/' + r.relay, { headers: { Range: 'bytes=0-3' } });
    assert.strictEqual(seen[seen.length - 1], '/movie/io/segreta/109.mkv bytes=0-3');
    assert.strictEqual(seen.filter((x) => x.includes('get_vod_streams')).length, 1);
    const poster = await ask('http://127.0.0.1:' + logos + '/poster?list=' + id + '&u=' + encodeURIComponent(list.server + '/p.png') + '&token=' + token);
    assert.strictEqual(poster.headers['content-type'], 'image/png');
    const serie = (await tv('GET', 'tv/films/series/' + id + '.3')).data, episode = serie.seasons[0].episodes[1];
    assert.deepStrictEqual([episode.id, episode.title], [id + '.56', 'Secondo']);
    assert.ok((await tv('GET', 'tv/film?kind=series&id=' + episode.id + '&format=mp4&series=' + serie.id)).data.url.endsWith('/series/io/segreta/56.mp4'));

    // Where one got to: the most recent wins, and it survives a restart.
    const at = (ms) => new Date(Date.now() + ms).toISOString(), entry = { kind: 'movie', id: film.id, title: film.name, category: 'Commedie', position: 900, duration: 5400, at: at(-1000) };
    r = (await tv('POST', 'viewing', { entries: [entry, { kind: 'boh' }], list: [{ kind: 'series', id: serie.id, title: 'Serie', at: at(0) }] })).data;
    assert.deepStrictEqual([r.entries.length, r.list.length], [1, 1]);
    kept.viewing = (await tv('POST', 'viewing', { entries: [Object.assign({}, entry, { position: 1, at: at(-5000) })] })).data.keep;
    s.close();
    ({ s, tv, logos, token } = await open(JSON.parse(JSON.stringify(kept))));
    assert.deepStrictEqual((await tv('GET', 'sync')).data.state.favorites, { Preferiti: [uno.id] });
    assert.strictEqual((await tv('GET', 'viewing')).data.entries[0].position, 900);
    assert.strictEqual((await tv('GET', 'tv/films/movie?limit=1')).data.total, MANY);
    assert.strictEqual(seen.filter((x) => x.includes('get_vod_streams')).length, 1, 'il catalogo resta sulla TV');

    // What parental control blocks can be reached from nowhere.
    const relay = (await tv('GET', 'tv/film?kind=movie&id=' + id + '.101&format=mkv')).data.relay;
    await s.parentalRules('tv', { pin: '1234', items: [{ kind: 'group', id: 'Italia', on: true }] });
    Object.assign(s.parental.data, { lockedGroups: ['Italia', 'Vietati', 'Gialli'] });
    s.parental.lock('tv');
    assert.strictEqual((await tv('GET', 'tv/films/movie')).data.total, 2700);
    assert.deepStrictEqual((await tv('GET', 'tv/films/series/categories')).data, []);
    assert.deepStrictEqual((await tv('GET', 'viewing')).data.list.length, 1); // no category: nothing says it is blocked
    for (const p of [relay, 'tv/films/movie/' + id + '.101', 'tv/film?kind=movie&id=' + id + '.101&format=mkv', 'tv/film?kind=series&id=' + episode.id + '&format=mp4&series=' + serie.id, 'tv/replay?channel=' + uno.id + '&start=' + (now - 90000) + '&end=' + (now - 86400), 'v1/channels/' + uno.id + '/guide?from=' + at(0) + '&to=' + at(3600000)]) assert.strictEqual((await tv('GET', p)).status, 423, p);
    assert.deepStrictEqual((await tv('GET', 'v1/search?q=piovra')).data, []);
    await s.unlock('tv', { pin: '1234' });
    assert.strictEqual((await tv('GET', 'tv/films/movie')).data.total, MANY);
    assert.strictEqual((await tv('GET', relay)).status, 200);
  } finally { s.close(); up.close(); (fs.rmSync || fs.rmdirSync)(dir, { recursive: true }); }
});

test('a favourite is found again if the list is added once more, and waits for one that is off', async () => {
  const up = http.createServer((req, res) => res.end('#EXTM3U\n#EXTINF:-1 tvg-id="uno.it" group-title="' + req.url + '",Uno\nhttp://s/1.ts\n#EXTINF:-1 group-title="G",Due\nhttp://s/2.ts\n'));
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const s = new LocalServer(), site = 'http://127.0.0.1:' + up.address().port + '/';
  s.changed = async () => { s.rev++; };
  await s.listen();
  const ids = () => JSON.parse(s.answer).channels.map((c) => c.id), stars = () => s.sharedState().state.favorites.Preferiti;
  try {
    await s.add({ type: 'm3u', url: site + 'a' });
    const before = ids();
    s.personal.save(0, { favorites: { Preferiti: before } }, (id) => s.whoIs(id));
    await s.edit({ id: s.lists[0].id, enabled: false });
    assert.deepStrictEqual(stars(), before);
    await s.remove({ id: s.lists[0].id });
    await s.add({ type: 'm3u', url: site + 'b' });
    assert.notDeepStrictEqual(ids(), before);
    assert.deepStrictEqual(stars(), ids());
  } finally { s.close(); up.close(); }
});

test('a player that leaves before the source answers leaves no connection behind', async () => {
  // Some logins allow one connection only: one left open would refuse the next channel.
  let open = 0, asked = 0;
  const up = http.createServer((req, res) => {
    asked++;
    setTimeout(() => { res.writeHead(200, { 'Content-Type': 'video/mp2t' }); const more = () => { if (!res.destroyed) { res.write(Buffer.alloc(188, 0x47)); setTimeout(more, 20); } }; more(); }, 400);
  });
  up.on('connection', (c) => { open++; c.on('close', () => open--); });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const s = new LocalServer(), site = 'http://127.0.0.1:' + up.address().port + '/';
  await s.listen();
  try {
    const e = s.item({ name: 'Lento', url: site + 'lento.ts', headers: { 'User-Agent': 'x' }, kind: 'ts', list: 'x' });
    s.byId.set('lento', Object.assign({ tvgId: '', group: '', own: '', name: 'Lento', url: site + 'lento.ts', headers: { 'User-Agent': 'x' }, kind: 'ts', list: 'x', id: 'lento', shift: 0 }));
    assert.ok(e);
    for (const where of ['relay?id=lento&token=' + s.token, 'fetch?t=media&id=lento&token=' + s.token + '&u=' + encodeURIComponent(site + 'pezzo.ts')]) {
      const before = asked;
      await new Promise((done) => {
        const req = http.get('http://127.0.0.1:' + s.http.address().port + '/' + where);
        req.on('error', () => {});
        setTimeout(() => { req.destroy(); done(); }, 150);
      });
      await wait(900);
      assert.deepStrictEqual([asked - before, open], [1, 0], where);
    }
  } finally { s.close(); up.close(); }
});

test('a site that has just closed a kept connection is asked again on a new one', async () => {
  const { readAll } = require('../service/http');
  const up = http.createServer((req, res) => {
    // What happens when a site closes a silent connection in the same moment the next piece is asked for.
    if (req.socket.used) { req.socket.destroy(); return; }
    req.socket.used = true;
    res.end(req.url);
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const site = 'http://127.0.0.1:' + up.address().port + '/';
  try {
    for (const piece of ['uno', 'due', 'tre']) { assert.strictEqual((await readAll(site + piece)).toString(), '/' + piece); await wait(20); }
  } finally { up.close(); }
});

test('a list without channels yet is tried again soon, one that has them without hurry', async () => {
  let down = true;
  const up = http.createServer((req, res) => { if (down) req.socket.destroy(); else res.end('#EXTM3U\n#EXTINF:-1,Uno\nhttp://s/1.ts\n'); });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const s = new LocalServer(), list = cleanList({ type: 'm3u', name: 'Mia', url: 'http://127.0.0.1:' + up.address().port + '/' });
  const after = (seconds) => { s.data.get(list.id).at = Date.now() - seconds * 1000; return s.isOld(list); };
  try {
    s.lists = [list];
    await s.refresh();
    await s.loading;
    assert.deepStrictEqual([after(4), after(6)], [false, true]);
    await s.refresh();
    await s.loading;
    assert.deepStrictEqual([after(6), after(11)], [false, true]);
    down = false;
    await s.refresh();
    await s.loading;
    assert.strictEqual(JSON.parse(s.answer).channels.length, 1);
    down = true;
    await s.refresh({});
    await s.loading;
    assert.strictEqual(JSON.parse(s.answer).channels.length, 1);
    assert.deepStrictEqual([after(30), after(61)], [false, true]);
  } finally { s.close(); up.close(); }
});

test('two reads of a list in the same moment are still two', async () => {
  let down = true;
  const up = http.createServer((req, res) => { if (down) req.socket.destroy(); else res.end('#EXTM3U\n#EXTINF:-1,Uno\nhttp://s/1.ts\n'); });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const s = new LocalServer(), now = Date.now, still = now();
  Date.now = () => still;
  try {
    s.lists = [cleanList({ type: 'm3u', name: 'Mia', url: 'http://127.0.0.1:' + up.address().port + '/' })];
    await s.refresh();
    await s.loading;
    assert.strictEqual(JSON.parse(s.answer).channels.length, 0);
    down = false;
    await s.refresh({});
    await s.loading;
    assert.strictEqual(JSON.parse(s.answer).channels.length, 1);
  } finally { Date.now = now; s.close(); up.close(); }
});

test('guides: one that did not answer is asked again, and a refresh never empties the ones on screen', async () => {
  const guide = (id) => '<tv><programme channel="' + id + '" start="' + stamp(-1) + '" stop="' + stamp(1) + '"><title>' + id + '</title></programme></tv>';
  let down = true, slow = null;
  const up = http.createServer((req, res) => {
    if (req.url === '/due.xml' && down) { res.statusCode = 503; res.end(); return; }
    if (req.url === '/due.xml' && slow) { slow(() => res.end(guide('due.it'))); return; }
    res.end(req.url === '/uno.xml' ? guide('uno.it') : req.url === '/due.xml' ? guide('due.it')
      : '#EXTM3U url-tvg="' + site + 'uno.xml,' + site + 'due.xml"\n#EXTINF:-1 tvg-id="uno.it",Uno\nhttp://s/1.ts\n#EXTINF:-1 tvg-id="due.it",Due\nhttp://s/2.ts\n');
  });
  await new Promise((done) => up.listen(0, '127.0.0.1', done));
  const site = 'http://127.0.0.1:' + up.address().port + '/', s = new LocalServer(), now = (id) => ((nowNext(s.programmes.get(id), 0, Date.now()).now) || {}).title;
  s.guideCache.dir = null; // nothing kept from before: as the first time
  s.changed = async () => { s.rev++; };
  await s.listen();
  try {
    await s.add({ type: 'm3u', url: site + 'lista' });
    await s.loading;
    assert.deepStrictEqual([now('uno.it'), now('due.it')], ['uno.it', undefined]);
    down = false;
    s.guidesRetry = Date.now() - 1; // the wait is over
    await s.refresh();
    await s.loading;
    assert.deepStrictEqual([now('uno.it'), now('due.it')], ['uno.it', 'due.it']);
    // Asked by hand: while the second arrives, its programmes stay.
    let answer;
    const waiting = new Promise((done) => { slow = (a) => { answer = a; done(); }; });
    await s.refresh({});
    const loading = s.loading;
    await waiting;
    assert.deepStrictEqual([now('uno.it'), now('due.it')], ['uno.it', 'due.it']);
    answer();
    await loading;
    assert.deepStrictEqual([now('uno.it'), now('due.it')], ['uno.it', 'due.it']);
  } finally { s.close(); up.close(); }
});

(async () => {
  for (const [name, body] of tests) {
    try { await body(); } catch (e) { console.log('✗ ' + name + '\n' + e.stack); process.exit(1); }
  }
  console.log('+' + tests.length + ': All tests passed!');
  process.exit(0);
})();
