// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
//
// Tests the TV interface (tv/ui/, tv/webos/app/) in a browser: what only shows with keys, time and a slow
// network. The page runs as on a server, with a fake one behind it, or as in the LG app, with the real
// internal service. The video is a stand-in: it starts, stops and seeks when the test says so.
// Usage: node tools/test_tv.js [part of a name] (it needs Playwright). tools/check.sh tv runs it if there
// is Playwright.
'use strict';
process.env.PALINSESTRA_LANG = 'it';
process.env.PALINSESTRA_LOGOS = 'no';
const { chromium } = require('playwright');
const assert = require('assert'), fs = require('fs'), http = require('http'), path = require('path');
const { LocalServer } = require('../tv/webos/service/server');

const root = path.resolve(__dirname, '..'), only = process.argv[2] || '';
const tests = [], test = (name, body) => tests.push([name, body]);
const wait = (ms) => new Promise((done) => setTimeout(done, ms));

/** A server on this computer, closed at the end: `{ url, close }`. */
async function serve(handler) {
  const s = http.createServer(handler);
  await new Promise((done) => s.listen(0, '127.0.0.1', done));
  return { url: 'http://127.0.0.1:' + s.address().port + '/', close() { s.close(); if (s.closeAllConnections) s.closeAllConnections(); } };
}
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css' };
function file(res, name) {
  const from = [path.join(root, 'tv', 'ui', name), path.join(root, 'tv', 'webos', 'app', name)].find(fs.existsSync);
  if (!from) { res.statusCode = 404; res.end(); return; }
  res.setHeader('Content-Type', TYPES[path.extname(name)]);
  res.end(fs.readFileSync(from));
}

/** What the page thinks is the video. `window.video` decides how it behaves. */
function standIn() {
  window.video = { starts: true, duration: Infinity, opened: [] };
  const M = HTMLMediaElement.prototype, of = (e) => (e.fake = e.fake || { paused: true, at: 0, from: 0 });
  const now = (f) => f.at + (f.paused ? 0 : (Date.now() - f.from) / 1000);
  Object.defineProperty(M, 'currentTime', { get() { return now(of(this)); }, set(v) { Object.assign(of(this), { at: v, from: Date.now() }); } });
  Object.defineProperty(M, 'duration', { get() { return window.video.duration; } });
  Object.defineProperty(M, 'paused', { get() { return of(this).paused; } });
  Object.defineProperty(M, 'seekable', { get() { return { length: isFinite(window.video.duration) ? 1 : 0 }; } });
  Object.defineProperty(M, 'videoWidth', { get() { return 1920; } });
  Object.defineProperty(M, 'src', { get() { return of(this).src || ''; }, set(v) { of(this).src = v; } });
  M.load = () => {};
  M.append = function append(source) { of(this).src = source.getAttribute('src'); };
  M.pause = function pause() { const f = of(this); f.at = now(f); f.paused = true; };
  M.play = function play() {
    const f = of(this);
    window.video.opened.push(f.src || '');
    if (!window.video.starts) { setTimeout(() => this.dispatchEvent(new Event('error'))); return Promise.resolve(); }
    Object.assign(f, { paused: false, from: Date.now() });
    setTimeout(() => { this.dispatchEvent(new Event('loadedmetadata')); this.dispatchEvent(new Event('playing')); });
    return Promise.resolve();
  };
}

let browser;
/** A page of a TV: `{ page, key, text, js, close }`. */
async function tv(url, before) {
  const context = await browser.newContext({ viewport: { width: 1920, height: 1080 }, locale: 'it-IT' });
  await context.clock.install();
  await context.addInitScript(standIn);
  if (before) await context.addInitScript(before.script, before.data);
  const page = await context.newPage(), errors = [];
  page.on('pageerror', (e) => errors.push(String(e)));
  // The real players are not asked for anything.
  await context.route(/^https:/, (r) => r.abort());
  await page.goto(url);
  const out = {
    page, errors,
    js: (code) => page.evaluate(code),
    key: async (...names) => { for (const n of names) { await page.keyboard.press(n); await wait(30); } },
    message: () => page.evaluate('$("message").hidden ? "" : $("message").textContent'),
    until: (code, ms) => page.waitForFunction(code, null, { timeout: ms || 5000, polling: 50 }),
    close: () => context.close(),
  };
  return out;
}

const channel = (id, more) => Object.assign({ id, name: 'Canale ' + id, group: ['Prova'], number: null, logo: null, kind: 'hls' }, more);
const YOUTUBE = { service: 'YouTube', url: 'https://www.youtube.com/watch?v=M7lc1UVf-VE', video: 'M7lc1UVf-VE', embed: { kind: 'video', id: 'M7lc1UVf-VE' } };

/** The page as a Palinsestra server gives it. `state`: what the fake server says, to be changed at will. */
async function onServer(given) {
  const state = Object.assign({ channels: [channel('uno'), channel('due')], errors: [], logos: 1, down: false, features: {}, answers: {} }, given);
  const s = await serve((req, res) => {
    const u = new URL(req.url, 'http://tv'), name = u.pathname.slice(1);
    const json = (data, status) => { res.statusCode = status || 200; res.setHeader('Content-Type', 'application/json'); res.end(JSON.stringify(data)); };
    if (name === 'tv') { file(res, 'index.html'); return; }
    if (/^tv\/[\w-]+\.(js|css)$/.test(name)) { file(res, name.slice(3)); return; }
    if (state.down) { req.socket.destroy(); return; }
    const own = Object.keys(state.answers).find((k) => name.startsWith(k));
    if (own) { const a = state.answers[own](u, req); json(a.data, a.status); return; }
    if (name === 'tv/channels' && state.made && u.searchParams.get('have') === String(state.made)) json({ same: true });
    else if (name === 'tv/channels') json({ made: state.made, channels: state.channels, playlists: [], errors: state.errors, waiting: state.waiting, features: state.features });
    else if (name === 'tv/guide-state') json({ loading: false, logos: state.logos });
    else if (name === 'tv/now' || name === 'tv/guide') json({});
    else if (name === 'sync') json({ rev: 1, state: { favorites: {}, reminders: {}, series: {} } });
    else if (name === 'viewing') json({ entries: [], list: [] });
    else json({}, 404);
  });
  const t = await tv(s.url + 'tv', { script: () => localStorage.setItem('palinsestra-tv-token', 'x') });
  await t.until('channels.length > 0');
  return Object.assign(t, { state, server: s, close: async () => { await t.page.context().close(); s.close(); } });
}

/** The page as in the LG app, with the real service and the given playlist. */
async function inApp(playlist, more) {
  const site = await serve((req, res) => res.end(playlist));
  const service = new LocalServer(), { port, logos, token } = await service.listen();
  const s = await serve((req, res) => {
    const name = decodeURIComponent(new URL(req.url, 'http://tv').pathname.slice(1));
    if (name !== 'tv.html') { file(res, name.replace(/^tv\//, '')); return; }
    const script = '<script src="tv/tv.js"></script>';
    res.setHeader('Content-Type', TYPES['.html']);
    res.end(fs.readFileSync(path.join(root, 'tv', 'ui', 'index.html'), 'utf8').replace(script, '<script src="host.js"></script>\n' + script).replace('</body>', '<script src="manage.js"></script>\n</body>'));
  });
  const t = await tv(s.url + 'tv.html', {
    script: (d) => {
      window.PalmServiceBridge = class { cancel() {} call() { setTimeout(() => this.onservicecallback(JSON.stringify(Object.assign({ returnValue: true }, d.service)))); } };
      if (!localStorage.getItem('palinsestra-lists')) localStorage.setItem('palinsestra-lists', JSON.stringify(d.lists));
    },
    data: { service: { port, logos, token }, lists: [Object.assign({ id: '0123456789abcdef', name: 'Prova', type: 'm3u', url: site.url + 'lista.m3u' }, more)] },
  });
  await t.until('channels.length > 0', 15000);
  return Object.assign(t, { service, close: async () => { await t.page.context().close(); service.close(); s.close(); site.close(); } });
}

const PLAYS = '$("stage").querySelector("video") && !$("stage").querySelector("video").paused';

// ------------------------------------------------------------------- messages

test('what a channel says stays while the playlists are read again', async () => {
  const t = await onServer({ channels: [channel('tubo', { official: YOUTUBE, kind: null }), channel('due')] });
  try {
    await t.js('play(channels[0])');
    await t.until('!$("message").hidden && official');
    const notice = await t.message();
    assert.match(notice, /Premi OK per guardare/);
    // The logos arrive in the first seconds, and the channels are read again.
    t.state.logos = 2;
    await t.js('awaitGuide()');
    await t.until('logosAt === 2');
    await wait(300);
    assert.strictEqual(await t.message(), notice);
    // A playlist that does not load meanwhile does not cover it either.
    t.state.errors = ['«Altra»: Sito non raggiungibile.'];
    await t.js('start()');
    await wait(300);
    assert.strictEqual(await t.message(), notice);
    // The same for a channel that does not start, and for the pause.
    await t.js('video.starts = false; stop(); failures = 3; playing = channels[1]; view = "watch"; open(channels[1])');
    await t.until('/non parte/.test($("message").textContent) && !$("message").hidden');
    const fails = await t.message();
    t.state.errors = [];
    await t.js('start()');
    assert.strictEqual(await t.message(), fails);
  } finally { await t.close(); }
});

// ------------------------------------------------------------------- watching

const film = (at) => `playItem({ id: 'replay', name: 'Replay', about: 'Ieri', kind: 'ts', total: 3600, at: ${at}, where: (skip) => ({ url: 'replay/x?skip=' + skip, skip }) })`;

test('with a list still awaited one can watch, and its channels arrive by themselves', async () => {
  const t = await onServer({ waiting: ['Lenta'], made: 1 });
  try {
    assert.match(await t.message(), /Aspetto ancora «Lenta»/);
    await t.key('Enter');
    await t.until('playing && playing.id === "uno"');
    // Meanwhile the same channels are not drawn again every time: with a huge list the keys would stop.
    await t.js('window.before = channels');
    for (let i = 0; i < 3; i++) { await t.page.clock.runFor(3500); await wait(100); }
    assert.strictEqual(await t.js('channels === window.before'), true);
    Object.assign(t.state, { made: 2, waiting: [], channels: [channel('zero'), channel('uno'), channel('due')] });
    await t.page.clock.runFor(4000);
    await t.until('channels.length === 3');
    assert.deepStrictEqual([await t.js('playing.id'), await t.js('video.opened.length')], ['uno', 1]);
  } finally { await t.close(); }
});
test('an archive that cannot seek is opened again further on', async () => {
  const t = await onServer();
  try {
    await t.js(film(0));
    await t.until('video.opened.length === 1');
    await t.js('$("stage").querySelector("video").currentTime = 100');
    await t.key('ArrowRight');
    await t.until('video.opened.length === 2');
    assert.match(await t.js('video.opened[1]'), /skip=130$/);
    // From there, without waiting: back by as much.
    await t.key('ArrowLeft');
    await t.until('video.opened.length === 3');
    assert.match(await t.js('video.opened[2]'), /skip=10\d$/);
  } finally { await t.close(); }
});

test('a video file among the channels can still be moved through after the channels are read again', async () => {
  const t = await onServer({ channels: [channel('uno', { kind: null })], answers: { 'stream/': () => ({ data: 'a file' }) } });
  try {
    await t.js('video.duration = 3600; play(channels[0])');
    await t.until(PLAYS);
    await t.js('start()');
    await t.js('$("stage").querySelector("video").currentTime = 100');
    await t.key('ArrowRight');
    assert.ok(await t.js('$("stage").querySelector("video").currentTime') > 120);
  } finally { await t.close(); }
});

test('after choosing audio or subtitles, the end of a film leads back to its page', async () => {
  const t = await onServer();
  try {
    await t.js('openPanel({ title: "Pagina del film", count: () => 2, row: (i) => ({ key: "r" + i, name: "Riga " + i }), open() {} })');
    await t.js('video.duration = 3600');
    await t.js(film(0));
    await t.until('view === "watch" && video.opened.length === 1');
    await t.js('openPanel({ over: true, title: "Audio e sottotitoli", count: () => 1, row: () => ({ key: "a", name: "Italiano" }), open() {} })');
    await t.key('Escape');
    assert.strictEqual(await t.js('view'), 'watch');
    await t.key('Escape');
    await wait(50);
    if (await t.js('view') === 'watch') await t.key('Escape'); // the bar first
    assert.deepStrictEqual(await t.js('[view, $("panel-title").textContent]'), ['panel', 'Pagina del film']);
    await t.key('Escape');
    assert.strictEqual(await t.js('view'), 'browse');
  } finally { await t.close(); }
});

test('a channel that was playing comes back by itself when the network does', async () => {
  const t = await onServer();
  try {
    await t.js('play(channels[0])');
    await t.until('video.opened.length === 1 && !$("stage").querySelector("video").paused');
    // The router restarts: the attempts close together are all in vain.
    await t.js('video.starts = false; failures = 3; $("stage").querySelector("video").dispatchEvent(new Event("error"))');
    await t.js('failures = 3');
    await t.until('/non parte/.test($("message").textContent) && !$("message").hidden', 9000);
    await t.js('video.starts = true; window.dispatchEvent(new Event("online"))');
    await t.until('$("message").hidden && !$("stage").querySelector("video").paused', 10000);
    // Not every TV says that the network is back.
    await t.js('video.starts = false; $("stage").querySelector("video").dispatchEvent(new Event("error"))');
    await t.js('failures = 3');
    await t.until('/non parte/.test($("message").textContent) && !$("message").hidden', 9000);
    await t.js('video.starts = true');
    await t.page.clock.fastForward(31000);
    await t.until('$("message").hidden && !$("stage").querySelector("video").paused', 10000);
  } finally { await t.close(); }
});

// ------------------------------------------------------------------- pages

test('a page whose request fails says so, and does not wait for ever', async () => {
  const wrong = { data: { message: 'Il server dei film non risponde.' }, status: 502 };
  const t = await onServer({ features: { films: true, recordings: true }, answers: { 'tv/films': () => wrong, 'v1/search': () => wrong, 'tv/recordings': () => wrong } });
  try {
    await t.until('features');
    const empty = () => t.js('($("panel-list").querySelector(".empty") || {}).textContent');
    await t.js('openTitles("movie", "Tutti", {})');
    await t.until('!$("message").hidden');
    await wait(50);
    assert.match(await empty(), /^Non riesco a leggere/);
    await t.js('openSearch()');
    await t.js('$("panel-input").value = "piovra"; find()');
    await wait(150);
    assert.match(await empty(), /^Non riesco a leggere/);
    await t.js('openRecordings()');
    await wait(150);
    assert.match(await empty(), /^Non riesco a leggere/);
  } finally { await t.close(); }
});

test('the guide opened from an entry that is not a group shows every channel', async () => {
  const t = await onServer({ features: { films: true } });
  try {
    await t.until('features && groups.some((g) => g.open)');
    await t.js('column = "groups"; openGroup(groups.findIndex((g) => /Cerca/.test(g.name)))');
    await t.js('browseKey("green")');
    await t.until('view === "guide"');
    assert.strictEqual(await t.js('$("guide-rows").children.length'), 2);
  } finally { await t.close(); }
});

test('a reminder waits while someone types a PIN or a text', async () => {
  const t = await onServer({ features: {} });
  try {
    await t.js('reminded.clear(); shared = { rev: 1, state: { favorites: {}, series: {}, reminders: { "due@x": { channel: "due", title: "Film", start: new Date().toISOString(), stop: new Date(Date.now() + 3600000).toISOString() } } } }');
    await t.js('openSearch(); $("panel-input").focus(); checkReminders()');
    assert.strictEqual(await t.js('$("ask").hidden'), true);
    await t.js('closePanel(); checkReminders()');
    assert.strictEqual(await t.js('$("ask").hidden'), false);
  } finally { await t.close(); }
});

test('the way to the server through the TV is asked for again when it has closed', async () => {
  const t = await onServer({});
  try {
    await t.page.exposeFunction('reopened', () => { t.state.down = false; });
    await t.js('window.asked = []; window.PalmServiceBridge = class { call(name, more) { asked.push([name, JSON.parse(more).server]); reopened().then(() => this.onservicecallback(JSON.stringify({ returnValue: true, address: location.origin }))); } }; 0');
    t.state.down = true;
    assert.deepStrictEqual((await t.js('get("channels")')).channels.length, 2);
    assert.deepStrictEqual(await t.js('asked'), [['luna://org.palinsestra.tv.service/tunnel', t.server.url.slice(0, -1)]]);
  } finally { await t.close(); }
});

test('after standby the channel waits for the network to come back', async () => {
  const t = await onServer();
  try {
    await t.js('play(channels[0])');
    await t.until(PLAYS);
    await t.js('window.away = true; Object.defineProperty(document, "hidden", { get: () => away }); document.dispatchEvent(new Event("visibilitychange"))');
    await t.js('video.starts = false; away = false; document.dispatchEvent(new Event("visibilitychange"))');
    for (let i = 0; i < 15 && await t.js('failures') < 4; i++) { await t.page.clock.runFor(2000); await wait(60); }
    assert.strictEqual(await t.js('failures'), 4);
    await t.js('video.starts = true');
    await t.page.clock.runFor(31000);
    await t.until(PLAYS + ' && failures === 0');
  } finally { await t.close(); }
});

test('the names of the audio tracks are told even when the TV does not say which is which', async () => {
  const t = await onServer();
  try {
    await t.js('play(channels[0])');
    await t.until(PLAYS);
    // As on the real TV with Rai 1: four tracks, only the first with its language.
    await t.js('$("stage").querySelector("video").audioTracks = ["it", "", "", ""].map((language, i) => ({ language, label: "", kind: "", enabled: !i }));'
      + 'info.playlist = async () => ({ sounds: [["ita", "Italiano"], ["qaa", "Lingua Originale"], ["qad", "Audiodescrizione"]].map(([LANGUAGE, NAME]) => ({ LANGUAGE, NAME })) }); playback.pick()');
    await t.until('/Audiodescrizione/.test($("panel-note").textContent)');
    assert.strictEqual(await t.js('$("panel-note").textContent'), 'Canale uno · il canale ha: Italiano, Lingua Originale, Audiodescrizione');
  } finally { await t.close(); }
});

test('the app keeps trying a server that is not ready when the TV is switched on', async () => {
  let ready = false;
  const home = await serve((req, res) => {
    if (!ready) { req.socket.destroy(); return; }
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.end(req.url === '/health' ? '{"status":"ready"}' : 'PALINSESTRA');
  });
  const app = await serve((req, res) => {
    const name = req.url.slice(1);
    if (name && name !== 'index.html') { file(res, name); return; }
    res.setHeader('Content-Type', TYPES['.html']);
    res.end(fs.readFileSync(path.join(root, 'tv', 'webos', 'app', 'index.html')));
  });
  const t = await tv(app.url, { script: (url) => localStorage.setItem('palinsestra-server', url), data: home.url.slice(0, -1) });
  try {
    await t.page.clock.runFor(3000);
    await t.until('!$("server").hidden');
    ready = true;
    await t.page.clock.runFor(6000);
    await t.page.waitForURL(home.url + 'tv', { timeout: 5000 });
  } finally { await t.close(); home.close(); app.close(); }
});

(async () => {
  browser = await chromium.launch();
  let bad = 0, done = 0;
  for (const [name, body] of tests) {
    if (!name.includes(only)) continue;
    try { await body(); done++; } catch (e) { bad++; console.log('✗ ' + name + '\n' + String(e.stack).split('\n').slice(0, 14).join('\n')); }
  }
  await browser.close();
  console.log(bad ? bad + ' failed' : '+' + done + ': All tests passed!');
  process.exit(bad ? 1 : 0);
})();
