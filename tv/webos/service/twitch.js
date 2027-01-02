// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The page with Twitch's official player. Twitch wants an address it knows in every page around its
// player, and the app's own are files: this one, at 127.0.0.1, takes their place. Nothing is in
// front of the player: what the keys do, and what is wrong if it does not start, is written
// below. Going back is explained in tv/ui/official.js (`leave`).
'use strict';
const { T } = require('./lang');

const playable = (kind, id) => (kind === 'live' && /^\w{2,25}$/.test(id || '')) || (kind === 'video' && /^\d+$/.test(id || '')) || (kind === 'clip' && /^[\w-]{3,120}$/.test(id || ''));
const escaped = (text) => text.replace(/[&<>"]/g, (c) => '&#' + c.charCodeAt(0) + ';');

/** What runs in the page: written as a function, sent as text. No syntax newer than the oldest TV's. */
/* global Twitch, PalmSystem */
function run(o) {
  var gone = false, playing = false, opens = false, player = null, timer = null, hint = document.querySelector('span'), stage = document.querySelector('main');
  function write(text) { if (!gone) hint.textContent = text; }
  // If the history does not lead back, leaving the app is better than staying shut in here.
  function back(n) {
    if (gone) return;
    write(o.texts.back);
    gone = true;
    history.go(n);
    setTimeout(function () { if (window.PalmSystem && PalmSystem.platformBack) PalmSystem.platformBack(); else window.close(); gone = false; }, 10000);
  }
  function late(ms, then) { clearTimeout(timer); timer = setTimeout(then, ms); }
  // From here on OK leads to Twitch's own app.
  function give(text) { clearTimeout(timer); playing = false; opens = true; write(text + ' ' + o.texts.open); }
  function still() { playing = false; opens = false; write(o.texts.still); }
  // On its own the frame says nothing about what it is doing: OK goes back to the list.
  function plain() {
    if (player) return;
    player = {};
    playing = true;
    var f = document.createElement('iframe');
    f.title = 'Twitch';
    f.tabIndex = -1;
    f.allow = 'autoplay; encrypted-media';
    f.referrerPolicy = 'strict-origin-when-cross-origin';
    f.src = o.url;
    stage.appendChild(f);
    write(o.texts.plain);
  }
  function start() {
    if (player) return;
    var P = Twitch.Player;
    player = new P('player', Object.assign({ width: '100%', height: '100%', parent: ['127.0.0.1'], autoplay: true }, o.what));
    player.addEventListener(P.PLAYING, function () { clearTimeout(timer); playing = true; opens = false; write(o.texts.playing); });
    player.addEventListener(P.PAUSE, function () { if (playing) still(); });
    player.addEventListener(P.PLAYBACK_BLOCKED, function () { clearTimeout(timer); still(); });
    player.addEventListener(P.OFFLINE, function () { give(o.texts.offline); });
    player.addEventListener(P.ENDED, function () { give(o.texts.ended); });
    player.addEventListener(P.ONLINE, function () { if (opens) { still(); ok(); } });
    write(o.texts.loading);
    // A TV takes up to 40 seconds, adverts included.
    late(60000, still);
  }
  function ok() {
    if (playing) back(-1);
    else if (opens) back(-4);
    else if (player) {
      try { player.play(); } catch (e) { /* not ready: below */ }
      write(o.texts.starting);
      late(40000, function () { give(o.texts.stuck); });
    }
  }
  var ways = { 38: -2, 33: -2, 427: -2, 40: -3, 34: -3, 428: -3 }, list = [37, 461, 27, 8, 413];
  addEventListener('keydown', function (e) {
    var n = ways[e.keyCode] || (list.indexOf(e.keyCode) >= 0 ? -1 : 0);
    if (!n && e.keyCode !== 13) return;
    e.preventDefault();
    if (!e.repeat) { if (n) back(n); else ok(); }
  });
  // A click of the pointer inside the player takes the keys along: they come back at once.
  function keep() { if (document.activeElement && document.activeElement.nodeName === 'IFRAME') document.activeElement.blur(); window.focus(); }
  addEventListener('blur', function () { setTimeout(keep, 0); });
  setInterval(keep, 1000);
  keep();
  if (o.end) setTimeout(function () { back(-1); }, o.end);
  // The service keeps the channels ready as long as this page is open.
  setInterval(function () { fetch(location.pathname + '/here', { method: 'POST' }).catch(function () {}); }, 20000);
  if (!o.what) { plain(); return; }
  var script = document.createElement('script');
  script.src = 'https://player.twitch.tv/js/embed/v1.js';
  script.onload = function () { try { start(); } catch (e) { stage.textContent = ''; player = null; plain(); } };
  script.onerror = plain;
  document.head.appendChild(script);
  setTimeout(plain, 10000);
}

/** With Twitch's public API the page knows whether the video plays; clips do not have it. */
function twitchPage(kind, id, name, end, nonce) {
  const url = (kind === 'clip' ? 'https://clips.twitch.tv/embed?' : 'https://player.twitch.tv/?')
    + new URLSearchParams({ [kind === 'clip' ? 'clip' : kind === 'live' ? 'channel' : 'video']: id, parent: '127.0.0.1', autoplay: 'true' });
  const around = T('↑ ↓ channel · Back to the list', '↑ ↓ canale · Indietro all\'elenco');
  const texts = {
    playing: T('↑ ↓ channel · OK or Back to the list', '↑ ↓ canale · OK o Indietro all\'elenco'),
    plain: T('If it stands still, start it with the pointer · OK or Back to the list', 'Se resta fermo, avvialo col puntatore · OK o Indietro all\'elenco'),
    still: T('OK starts the video · ', 'OK avvia il video · ') + around,
    loading: T('Twitch is starting, it can take up to a minute · ', 'Twitch si avvia, può volerci fino a un minuto · ') + around,
    starting: T('Starting the video…', 'Avvio il video…'),
    back: T('Back to Palinsestra…', 'Torno a Palinsestra…'),
    offline: T('Not live right now.', 'Adesso non è in diretta.'),
    ended: T('It is over.', 'È finito.'),
    stuck: T('The Twitch player does not start.', 'Il lettore di Twitch non parte.'),
    open: T('OK opens Twitch · ', 'OK apre Twitch · ') + around,
  };
  const what = kind === 'clip' ? null : { [kind === 'live' ? 'channel' : 'video']: id };
  return '<!DOCTYPE html><html><head><meta charset="utf-8"><title>Twitch</title><style nonce="' + nonce + '">'
    + 'html{font-size:calc(100vw / 120)}body{margin:0;height:100vh;overflow:hidden;background:#0f1613;color:#f2f6f4;font:1.75rem/1.3 system-ui,sans-serif;display:flex;flex-direction:column}'
    + 'main{flex:1;min-height:0;background:#000}main iframe{display:block;border:0;width:100%;height:100%}p{margin:0;padding:1rem 4.8rem 1.6rem;display:flex;gap:2rem}b{flex:1;overflow:hidden;white-space:nowrap;text-overflow:ellipsis}span{color:#b9c8c1}</style></head><body>'
    + '<main id="player"></main><p><b>' + escaped(name) + ' · Twitch</b><span role="status">' + escaped(around) + '</span></p>'
    + '<script nonce="' + nonce + '">(' + run + ')(' + JSON.stringify({ url, what, texts, end }).replace(/</g, '\\u003c') + ');</script></body></html>';
}

module.exports = { twitchPage, playable };
