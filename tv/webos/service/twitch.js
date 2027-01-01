// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The page with Twitch's official player. Twitch wants an address it knows in every page around its
// player, and the app's own are files: this one, at 127.0.0.1, takes their place. Nothing is in
// front of the player: what the keys do is written below. Going back is explained in
// tv/ui/official.js (`leave`).
'use strict';
const { T } = require('./lang');

const playable = (kind, id) => (kind === 'live' && /^\w{2,25}$/.test(id || '')) || (kind === 'video' && /^\d+$/.test(id || '')) || (kind === 'clip' && /^[\w-]{3,120}$/.test(id || ''));
const escaped = (text) => text.replace(/[&<>"]/g, (c) => '&#' + c.charCodeAt(0) + ';');

function twitchPage(kind, id, name, end, nonce) {
  const q = new URLSearchParams({ [kind === 'clip' ? 'clip' : kind === 'live' ? 'channel' : 'video']: id, parent: '127.0.0.1', autoplay: 'true' });
  const url = (kind === 'clip' ? 'https://clips.twitch.tv/embed?' : 'https://player.twitch.tv/?') + q;
  return '<!DOCTYPE html><html><head><meta charset="utf-8"><title>Twitch</title><style nonce="' + nonce + '">'
    + 'html{font-size:calc(100vw / 120)}body{margin:0;height:100vh;overflow:hidden;background:#0f1613;color:#f2f6f4;font:1.75rem/1.3 system-ui,sans-serif;display:flex;flex-direction:column}'
    + 'iframe{flex:1;border:0;background:#000}p{margin:0;padding:1rem 4.8rem 1.6rem;display:flex;gap:2rem}b{flex:1;overflow:hidden;white-space:nowrap;text-overflow:ellipsis}span{color:#b9c8c1}</style></head><body>'
    + '<iframe title="Twitch" tabindex="-1" allow="autoplay; encrypted-media" referrerpolicy="strict-origin-when-cross-origin" src="' + escaped(url) + '"></iframe>'
    + '<p><b>' + escaped(name) + ' · Twitch</b><span>' + T('↑ ↓ channel · OK or Back to the list', '↑ ↓ canale · OK o Indietro all\'elenco') + '</span></p>'
    + '<script nonce="' + nonce + '">(function () {'
    + 'var gone = false;'
    // If the history does not lead back, leaving the app is better than staying shut in here.
    + 'function back(n) { if (gone) return; gone = true; history.go(n); setTimeout(function () { if (window.PalmSystem && PalmSystem.platformBack) PalmSystem.platformBack(); else window.close(); gone = false; }, 4000); }'
    + 'var ways = { 38: -2, 33: -2, 427: -2, 40: -3, 34: -3, 428: -3 }, list = [13, 37, 461, 27, 8, 413];'
    + 'addEventListener("keydown", function (e) { var n = ways[e.keyCode] || (list.indexOf(e.keyCode) >= 0 ? -1 : 0); if (n) { e.preventDefault(); if (!e.repeat) back(n); } });'
    // A click of the pointer inside the player takes the keys along: they come back at once.
    + 'function keep() { if (document.activeElement && document.activeElement.nodeName === "IFRAME") document.activeElement.blur(); window.focus(); }'
    + 'addEventListener("blur", function () { setTimeout(keep, 0); }); setInterval(keep, 1000); keep();'
    + (end ? 'setTimeout(function () { back(-1); }, ' + end + ');' : '')
    + '})();</script></body></html>';
}

module.exports = { twitchPage, playable };
