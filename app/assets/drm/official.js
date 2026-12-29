// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
'use strict';

// Canali di YouTube e Twitch: qui c'è solo il lettore ufficiale del servizio, intero, con la sua
// pubblicità e i suoi comandi, senza niente sopra. L'app comanda pausa e volume con le API
// pubbliche dei due lettori (drm_gateway.dart); il flusso non si tocca mai.

const stage = document.getElementById('stage');
const note = document.getElementById('note');
// "?browser": pagina aperta nel browser, dove vale anche lo schermo intero del lettore.
const standalone = location.search === '?browser';
const base = new URL('.', location.href).href;
// Come si chiama l'app per YouTube (identificativo dell'app Android).
const APP = 'https://org.palinsestra.palinsestra';

let socket = null;
let current = null; // ultimo comando "open"
let player = null; // { pause(bool), volume(percento) }

function say(message) {
  note.textContent = message || '';
  note.hidden = !message;
}

function send(ev, data = {}) {
  if (socket && socket.readyState === WebSocket.OPEN && current) {
    socket.send(JSON.stringify({ ev, id: current.id, ...data }));
  }
}

const scripts = {};
/** Carica una volta sola lo script ufficiale; [ready] dice quando si può usare. */
function script(src, ready) {
  scripts[src] = scripts[src] || new Promise((done, failed) => {
    const s = document.createElement('script');
    s.src = src;
    s.onerror = () => { delete scripts[src]; s.remove(); failed(new Error('rete')); };
    ready(s, done);
    document.head.append(s);
  });
  return scripts[src];
}

const volumeOf = (percent) => Math.min(100, Math.max(0, percent));

async function youtube(open, alive) {
  await script('https://www.youtube.com/iframe_api', (s, done) => {
    window.onYouTubeIframeAPIReady = done;
  });
  if (!alive()) return;
  const query = new URLSearchParams({
    autoplay: '1', enablejsapi: '1', playsinline: '1', fs: standalone ? '1' : '0',
    origin: location.origin, widget_referrer: APP,
  });
  if (open.kind === 'live') query.set('channel', open.video);
  const frame = document.createElement('iframe');
  frame.title = 'YouTube';
  frame.referrerPolicy = 'strict-origin-when-cross-origin';
  frame.allow = 'autoplay; encrypted-media; fullscreen; picture-in-picture';
  frame.src = `https://www.youtube.com/embed/${
    open.kind === 'live' ? 'live_stream' : encodeURIComponent(open.video)}?${query}`;
  stage.append(frame);
  const p = new YT.Player(frame, {
    events: {
      onReady: () => {
        if (!alive()) return;
        player = {
          pause: (on) => (on ? p.pauseVideo() : p.playVideo()),
          volume: (percent) => { if (percent > 0) p.unMute(); p.setVolume(volumeOf(percent)); },
        };
        player.volume(open.volume);
        if (open.paused) player.pause(true);
        send('ready');
      },
      onStateChange: (e) => {
        if (!alive()) return;
        if (e.data === YT.PlayerState.PLAYING) send('playing');
        else if (e.data === YT.PlayerState.ENDED) send('failed', { why: 'ended' });
      },
      onError: (e) => {
        if (!alive()) return;
        send('failed', {
          why: { 100: 'missing', 101: 'embedding', 150: 'embedding', 153: 'identity' }[e.data] || 'player',
        });
      },
    },
  });
}

async function twitch(open, alive) {
  await script('https://player.twitch.tv/js/embed/v1.js', (s, done) => { s.onload = done; });
  if (!alive()) return;
  const box = document.createElement('div');
  box.id = `twitch-${open.id}`;
  stage.append(box);
  const p = new Twitch.Player(box.id, {
    width: '100%', height: '100%', parent: [location.hostname], allowfullscreen: standalone,
    [open.kind === 'live' ? 'channel' : 'video']: open.video,
  });
  const on = (event, run) => p.addEventListener(event, () => { if (alive()) run(); });
  on(Twitch.Player.READY, () => {
    player = {
      pause: (stop) => (stop ? p.pause() : p.play()),
      volume: (percent) => { p.setMuted(percent <= 0); p.setVolume(volumeOf(percent) / 100); },
    };
    player.volume(open.volume);
    if (open.paused) player.pause(true);
    send('ready');
  });
  on(Twitch.Player.PLAYING, () => send('playing'));
  on(Twitch.Player.OFFLINE, () => send('failed', { why: 'offline' }));
  on(Twitch.Player.ENDED, () => send('failed', { why: 'ended' }));
}

function clear() {
  player = null;
  stage.replaceChildren();
}

const commands = {
  open(open) {
    current = open;
    clear();
    document.title = open.title ? `${open.title} · Palinsestra` : 'Palinsestra';
    say('Apro il lettore ufficiale…');
    const alive = () => current === open;
    (open.service === 'youtube' ? youtube : twitch)(open, alive).then(
      () => { if (alive()) say(''); },
      () => {
        if (!alive()) return;
        say('Il servizio non risponde.');
        send('failed', { why: 'network' });
      },
    );
  },
  stop() {
    current = null;
    clear();
    say(standalone ? 'Riproduzione fermata dall\'app. Puoi chiudere questa pagina.' : '');
  },
  // Prima che il lettore sia pronto si ricorda, e vale appena lo è.
  pause: ({ value }) => { if (player) player.pause(value); else if (current) current.paused = value; },
  volume: ({ value }) => { if (current) current.volume = value; if (player) player.volume(value); },
};

function connect() {
  socket = new WebSocket(`${base.replace(/^http/, 'ws')}official-ws`);
  socket.onmessage = (m) => {
    const message = JSON.parse(m.data);
    const run = commands[message.cmd];
    if (run) run(message);
  };
  socket.onclose = () => {
    current = null;
    clear();
    say('Palinsestra non è più collegata. Puoi chiudere questa pagina.');
    window.close();
  };
}

connect();
