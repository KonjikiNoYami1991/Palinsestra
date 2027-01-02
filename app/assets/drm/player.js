// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
'use strict';
// Every text in English and Italian: the page follows the browser's language.
window.T = (en, it) => (/^it\b/i.test(navigator.language || '') ? it : en);
// The fixed texts of the page, which is written in Italian.
if (T(true, false)) {
  const texts = {
    'In attesa di Palinsestra…': 'Waiting for Palinsestra…', 'Avvia il video': 'Start the video',
  };
  const inEnglish = (t) => { const k = t.replace(/\s+/g, ' ').trim(); return texts[k] ? t.replace(/\S[^]*\S|\S/, () => texts[k]) : t; };
  document.documentElement.lang = 'en';
  const walk = (n) => {
    if (n.nodeType === 3) { const t = inEnglish(n.data); if (t !== n.data) n.data = t; return; }
    if (n.nodeName === 'SCRIPT' || n.nodeName === 'STYLE') return;
    if (n.getAttribute) for (const a of ['aria-label', 'placeholder', 'title', 'alt']) if (n.hasAttribute(a)) n.setAttribute(a, inEnglish(n.getAttribute(a)));
    for (const c of [...n.childNodes]) walk(c);
  };
  walk(document.documentElement);
}

// Player for protected channels. Decryption belongs entirely to the browser's official DRM module
// (EME); the app sends commands over a local WebSocket and acts as a go-between towards the source
// (drm_gateway.dart).

const video = document.getElementById('video');
const note = document.getElementById('note');
const text = document.getElementById('text');
const start = document.getElementById('start');
// "?browser": page opened in the browser, which needs its own controls.
const standalone = location.search === '?browser';
const base = new URL('.', location.href).href;

let socket = null;
let current = null; // last "open" command
let player = null;
let turn = Promise.resolve(); // opens and closes one stream at a time

function say(message, withButton = false) {
  text.textContent = message || '';
  start.hidden = !withButton;
  note.hidden = !message;
}

function send(ev, data = {}) {
  if (socket && socket.readyState === WebSocket.OPEN && current) {
    socket.send(JSON.stringify({ ev, id: current.id, ...data }));
  }
}

const base64 = (bytes) => {
  let s = '';
  const view = shaka.util.BufferUtils.toUint8(bytes);
  for (const b of view) s += String.fromCharCode(b);
  return btoa(s);
};

/** Every request goes through the app, which adds the source's headers. */
function route(open, type, request) {
  const RequestType = shaka.net.NetworkingEngine.RequestType;
  request.uris = request.uris.map((uri) => {
    if (!/^https?:/i.test(uri) || uri.startsWith(base)) return uri;
    const q = new URLSearchParams({ id: open.id, u: uri });
    if (type === RequestType.LICENSE) {
      q.set('system', request.drmInfo ? request.drmInfo.keySystem : '');
      return `${base}license?${q}`;
    }
    q.set('t', type === RequestType.MANIFEST ? 'manifest' : 'media');
    return `${base}get?${q}`;
  });
  if (type === RequestType.LICENSE) {
    const kids = request.drmInfo && request.drmInfo.keyIds ? [...request.drmInfo.keyIds] : [];
    request.headers = {
      'X-Drm': encodeURIComponent(JSON.stringify({
        session: request.sessionId || '',
        kid: kids[0] || '',
        init: request.initData ? base64(request.initData) : '',
        headers: request.headers,
      })),
    };
  }
}

/** Apple's player fetches the playlist by itself: the app writes its own addresses in it. */
const native = (open) => open.type === 'hls' && open.systems[0] === 'com.apple.fps';

function nativeAddress(open) {
  const q = new URLSearchParams({ id: open.id, u: open.url, t: 'hls' });
  if (open.limit != null) q.set('h', open.limit);
  return `${base}get?${q}`;
}

/** The manifest's relative addresses start from the real one, not from the local one. */
function restore(type, response) {
  const real = response.headers['x-final-url'];
  if (real) {
    response.uri = decodeURIComponent(real);
  }
}

function config(open) {
  const certificates = {};
  for (const [system, cert] of Object.entries(open.certificates)) {
    certificates[system] = {
      serverCertificate: Uint8Array.from(atob(cert), (c) => c.charCodeAt(0)),
    };
  }
  const languages = (list) => (list || []).map((language) => ({ language }));
  return {
    preferredAudio: languages(open.audio),
    preferredText: languages(open.subtitle),
    drm: {
      servers: open.servers,
      clearKeys: open.keys,
      preferredKeySystems: open.systems,
      advanced: certificates,
      // FairPlay: some services want their own name for the content in the request.
      ...(open.contentId && {
        initDataTransform: (data, type, info) => (type === 'skd'
          ? shaka.drm.FairPlay.initDataTransform(data, open.contentId, info.serverCertificate) : data),
      }),
    },
    streaming: { bufferingGoal: Math.max(10, open.buffer || 0), preferNativeHls: native(open) },
    // None within the limit: Shaka takes the lightest, which is also how 0 is asked for.
    abr: { restrictions: open.limit == null ? {} : { maxHeight: open.limit || 1 } },
  };
}

function report(error) {
  const e = error && error.detail ? error.detail : error;
  if (!e || e.code === shaka.util.Error.Code.LOAD_INTERRUPTED) return;
  // Never addresses: they may contain credentials.
  const status = e.category === shaka.util.Error.Category.NETWORK || e.code === 6007
    ? httpStatus(e) : null;
  // Of a live stream Shaka goes on asking without end: the app decides how long is too long.
  if (e.severity === shaka.util.Error.Severity.RECOVERABLE) {
    send('hitch', { code: e.code || 0, status, live: Boolean(player && player.isLive()) });
    return;
  }
  send('error', { code: e.code || 0, status });
  say(standalone ? T('The channel does not open: the reason is written in the app.', 'Il canale non si apre: il motivo è scritto nell\'app.') : '');
}

function httpStatus(e) {
  if (e.code === shaka.util.Error.Code.BAD_HTTP_STATUS) return e.data[1];
  const inner = e.data && e.data[0];
  return inner && inner.code === shaka.util.Error.Code.BAD_HTTP_STATUS ? inner.data[1] : null;
}

async function unload() {
  if (player) {
    const old = player;
    player = null;
    // A close that never finishes must not block the next channel.
    await Promise.race([old.destroy(), new Promise((r) => setTimeout(r, 2000))]);
  }
}

async function load(open) {
  begun = null;
  document.title = open.title ? `${open.title} · Palinsestra` : 'Palinsestra';
  say(T('Opening the channel…', 'Apro il canale…'));
  video.controls = standalone;
  setVolume(open.volume);
  setAspect(open.aspect);
  const p = player = new shaka.Player();
  try {
    await p.attach(video);
    p.configure(config(open));
    const net = p.getNetworkingEngine();
    net.registerRequestFilter((type, request) => route(open, type, request));
    net.registerResponseFilter(restore);
    p.addEventListener('error', report);
    p.addEventListener('buffering', (e) => send('buffering', { on: e.buffering }));
    p.addEventListener('trackschanged', sendTracks);
    p.addEventListener('adaptation', sendTracks);
    p.addEventListener('variantchanged', sendTracks);
    p.addEventListener('textchanged', sendTracks);
    const types = { dash: 'application/dash+xml', hls: 'application/x-mpegurl' };
    await p.load(native(open) ? nativeAddress(open) : open.url, null, types[open.type]);
    if (player !== p) return;
    if (!native(open)) say('');
    trace('loaded');
    sendTracks();
    if (!open.paused) await play();
  } catch (e) {
    if (player === p) report(e);
  }
}

async function play() {
  try {
    await video.play();
    if (!waitsForPictures()) say('');
  } catch (e) {
    trace(`play refused: ${e.name}`);
    if (e.name !== 'NotAllowedError') return;
    // The browser wants a click before it plays audio.
    say(T('The browser is waiting for a click from you to start the video.', 'Il browser aspetta un tuo clic per far partire il video.'), true);
    send('blocked');
  }
}

function setVolume(percent) {
  if (typeof percent !== 'number') return;
  video.volume = Math.min(1, Math.max(0, percent / 100));
}

function setAspect(name) {
  const ratio = { wide: '16 / 9', classic: '4 / 3' }[name];
  video.style.objectFit = { fill: 'cover' }[name] || (ratio || name === 'stretch' ? 'fill' : 'contain');
  video.style.aspectRatio = ratio || '';
  // With a fixed ratio the frame adapts to the window, without overflowing.
  const [w, h] = ratio ? ratio.split(' / ') : [];
  video.style.width = ratio ? `min(100vw, calc(100vh * ${w} / ${h}))` : '100%';
  video.style.height = ratio ? 'auto' : '100%';
}

const trackId = (t) => [t.language, t.label, (t.roles || []).join('+'), t.channelsCount || ''].join('|');

function sendTracks() {
  if (!player) return;
  send('tracks', {
    video: player.getVideoTracks().map((t, i) => ({
      id: String(i), height: t.height, bitrate: t.bandwidth, codec: t.codecs,
      on: t.active && !player.getConfiguration().abr.enabled,
    })),
    audio: player.getAudioTracks().map((t) => ({
      id: trackId(t), language: t.language, title: t.label, codec: t.codecs, on: t.active,
    })),
    text: player.getTextTracks().map((t) => ({
      id: String(t.id), language: t.language, title: t.label, on: t.active,
    })),
  });
}

function select({ kind, track }) {
  if (!player) return;
  if (kind === 'video') {
    const t = player.getVideoTracks()[Number(track)];
    player.configure('abr.enabled', !t);
    if (t) player.selectVideoTrack(t, true);
  } else if (kind === 'audio') {
    const t = player.getAudioTracks().find((a) => trackId(a) === track);
    if (t) player.selectAudioTrack(t);
  } else {
    player.selectTextTrack(player.getTextTracks().find((s) => String(s.id) === track) || null);
  }
  sendTracks();
}

function goLive() {
  if (player && player.isLive()) player.goToLive();
}

const commands = {
  open(open) {
    current = open;
    // Only the previous close is awaited, never a slow channel opening.
    turn = turn.then(unload).then(() => { if (current === open) load(open); });
  },
  stop() {
    current = null;
    turn = turn.then(unload);
    say(standalone ? T('Playback stopped by the app. You can close this page.', 'Riproduzione fermata dall\'app. Puoi chiudere questa pagina.') : '');
  },
  pause: ({ value }) => (value ? video.pause() : play()),
  volume: ({ value }) => setVolume(value),
  aspect: ({ value }) => setAspect(value),
  seek: ({ value }) => {
    if (!player) return;
    const range = player.seekRange();
    if (player.isLive() && value >= range.end - 4) goLive();
    else video.currentTime = Math.min(range.end, Math.max(range.start, value));
  },
  track: ({ value }) => select(value),
  limit: ({ value }) => {
    if (current && current.systems && native(current)) return commands.open({ ...current, limit: value });
    return player && player.configure('abr.restrictions.maxHeight', value == null ? Infinity : value || 1);
  },
  languages: ({ value }) => player && player.configure({
    preferredAudio: value.audio.map((language) => ({ language })),
    preferredText: value.subtitle.map((language) => ({ language })),
  }),
};

function connect() {
  socket = new WebSocket(`${base.replace(/^http/, 'ws')}ws`);
  socket.onmessage = (m) => {
    const message = JSON.parse(m.data);
    const run = commands[message.cmd];
    if (run) run(message);
  };
  socket.onclose = () => {
    // App closed, or channel opened in another page: this one stops.
    current = null;
    turn = turn.then(unload);
    say(T('Palinsestra is no longer connected. You can close this page.', 'Palinsestra non è più collegata. Puoi chiudere questa pagina.'));
    // Where the browser allows it the page closes itself, so they do not pile up.
    window.close();
  };
}

// Apple's player says "playing" even while it waits for the licence, with a black frame: there only
// time that moves, with pictures, counts. Otherwise the app would never try the other way.
let shown = 0; // id of the last channel really seen
let begun = null;
function playing() {
  if (current) shown = current.id;
  begun = null;
  say('');
  send('playing');
}
const waitsForPictures = () => current && current.systems && native(current) && shown !== current.id;
video.addEventListener('playing', () => {
  if (waitsForPictures()) begun = video.currentTime; else playing();
});
video.addEventListener('timeupdate', () => {
  if (begun == null || !waitsForPictures() || video.currentTime < begun + 0.2) return;
  const quality = video.getVideoPlaybackQuality ? video.getVideoPlaybackQuality() : null;
  if (video.videoWidth && quality && !quality.totalVideoFrames) return;
  playing();
});
// What happens on the way, for the app's own notes: never addresses nor keys.
const trace = (what) => { if (current && current.systems && native(current)) send('trace', { what }); };
for (const name of ['loadstart', 'loadedmetadata', 'encrypted', 'waitingforkey', 'canplay', 'playing',
  'waiting', 'stalled', 'error']) {
  video.addEventListener(name, () => {
    const q = video.getVideoPlaybackQuality ? video.getVideoPlaybackQuality() : {};
    trace(`${name} t=${video.currentTime.toFixed(1)} ready=${video.readyState} net=${video.networkState} `
      + `${video.videoWidth}x${video.videoHeight} frames=${q.totalVideoFrames}`
      + `${video.error ? ` error=${video.error.code} ${String(video.error.message).replace(/https?:\S+/g, '')}` : ''}`);
  });
}
// Not the pause of a channel that is over, or of the one just left.
video.addEventListener('pause', () => {
  if (current && shown === current.id && !video.ended) send('paused', { on: true });
});
video.addEventListener('play', () => send('paused', { on: false }));
video.addEventListener('ended', () => send('ended'));
start.addEventListener('click', play);

setInterval(() => {
  if (!player || !current || !video.readyState) return;
  const range = player.seekRange();
  const stats = player.getStats();
  let ahead = 0;
  for (let i = 0; i < video.buffered.length; i++) {
    if (video.buffered.start(i) <= video.currentTime + 0.1) {
      ahead = Math.max(0, video.buffered.end(i) - video.currentTime);
    }
  }
  const track = player.getVariantTracks().find((t) => t.active) || {};
  send('status', {
    position: video.currentTime,
    start: range.start,
    end: range.end,
    live: player.isLive(),
    width: video.videoWidth,
    height: video.videoHeight,
    fps: track.frameRate || null,
    videoCodec: track.videoCodec || null,
    audioCodec: track.audioCodec || null,
    channels: track.channelsCount || null,
    videoBitrate: track.videoBandwidth || stats.streamBandwidth || null,
    audioBitrate: track.audioBandwidth || null,
    buffer: ahead,
    system: player.drmInfo() ? player.drmInfo().keySystem : null,
  });
}, 1000);

shaka.polyfill.installAll();
if (shaka.Player.isBrowserSupported()) connect();
else say(T('This browser is too old for the protected channels. Use an up-to-date Chrome, Edge or Firefox.', 'Questo browser è troppo vecchio per i canali protetti. Usa Chrome, Edge o Firefox aggiornati.'));
