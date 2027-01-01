// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// YouTube and Twitch channels inside the page, only with their official player: whole, with its ads
// and its controls, and nothing in front. So it takes the largest free part of the screen: when the
// bar, the list or a message appear it makes room for them, and where there is no room it stops.
// The keys stay here: from inside the player the remote control could not come back.
'use strict';
{
  const AGREED = 'palinsestra-tv-official', YOUTUBE = 'https://www.youtube.com';
  const POLICIES = { YouTube: 'www.youtube.com/t/terms, policies.google.com/privacy', Twitch: 'www.twitch.tv/p/legal' };
  const agreed = (o) => (store.get(AGREED) || '').split(',').includes(o.service);
  const agree = (o) => { if (!agreed(o)) store.set(AGREED, [store.get(AGREED), o.service].filter(Boolean).join()); };
  // Twitch wants to be in a secure page with a name or on this device, and every page around it too.
  // From a server, the app passes through this TV's address; its own pages are files instead, and
  // they give way to one of the service (see `leave`).
  const hostable = () => !!host || (['127.0.0.1', 'localhost'].includes(location.hostname) || (location.protocol === 'https:' && !/^[\d.]+$|:/.test(location.hostname)));
  const inside = (o) => !!(o.embed || o.user || o.name) && (o.service === 'YouTube' || hostable());

  // How long a player may take to start, and then to obey OK.
  const LATE = 15000, LAST_TRY = 10000;
  let warned = false;

  /// { frame, service, channel, stream, o, video, state, duration, held, timers }
  let now = null;

  /// To be opened now, or with OK: the first time on each service, and when the channel should go
  /// through a VPN, which does not apply to somebody else's player.
  function offer(channel, o, stream) {
    const name = T('“', '«') + channel.name + T('”', '»');
    if (!inside(o)) {
      outside(channel, o, o.service === 'Twitch' && o.embed
        ? T('Twitch lets its player be shown only in HTTPS pages: here it opens from the Palinsestra app for LG TVs.', 'Twitch lascia mostrare il suo lettore solo nelle pagine HTTPS: qui si apre dall\'app Palinsestra per TV LG.')
        : T('Its link leads only to a page.', 'Il suo link porta solo a una pagina.'));
      return;
    }
    if (agreed(o) && !channel.vpn) { open(channel, o, stream); return; }
    official = () => { agree(o); open(channel, o, stream); };
    say(name + T(' plays here with the official player of ', ' si guarda qui col lettore ufficiale di ') + o.service + T(', with its ads and its rules (', ', con la sua pubblicità e le sue regole (') + POLICIES[o.service] + T('). Palinsestra\'s VPN does not apply there. Press OK to watch.', '). Lì la VPN di Palinsestra non vale. Premi OK per guardare.'), false, true);
  }

  async function open(channel, o, stream) {
    const mine = attempt, alive = () => mine === attempt && !!playing && playing.id === channel.id;
    official = null;
    let { embed } = o;
    if (!embed) {
      say(T('Opening the official player…', 'Apro il lettore ufficiale…'), false, true);
      const q = new URLSearchParams(o.user ? { user: o.user } : { name: o.name, title: channel.name });
      const found = await get('youtube?' + q).catch(() => null);
      if (!alive()) return;
      if (!found) { outside(channel, o, T('YouTube does not say for certain which channel this link leads to. With the channel\'s code in the list (youtube.com/channel/UC…) it opens here.', 'YouTube non dice con certezza a quale canale porta questo link. Col codice del canale nella lista (youtube.com/channel/UC…) si apre qui.'), stream); return; }
      embed = { kind: 'live', id: found.id };
    }
    if (host && o.service === 'Twitch') { leave(channel, o, embed, stream); return; }
    close();
    say('');
    const live = embed.kind === 'live', frame = element('iframe');
    frame.title = o.service;
    frame.tabIndex = -1;
    frame.allow = 'autoplay; encrypted-media';
    frame.referrerPolicy = 'strict-origin-when-cross-origin';
    now = { frame, service: o.service, channel, stream, o, live, embed, video: o.video || '', state: null, duration: 0, held: false, ready: false, timers: [] };
    const here = now;
    document.body.classList.add('official');
    $('stage').append(frame);
    watching.observe();
    arrange();
    if (o.service === 'YouTube') {
      frame.onload = hello;
      const q = new URLSearchParams({ autoplay: '1', playsinline: '1', enablejsapi: '1', origin: location.origin });
      if (live) q.set('channel', embed.id);
      // The app's page is a file, and YouTube wants to know who hosts its player: see service/youtube.js.
      here.src = host ? at('youtube?' + new URLSearchParams({ kind: embed.kind, id: embed.id, token }))
        : YOUTUBE + '/embed/' + (live ? 'live_stream' : encodeURIComponent(embed.id)) + '?' + q;
      here.timers.push(setTimeout(() => { if (now === here && !here.ready) failed(T('The player of YouTube does not answer.', 'Il lettore di YouTube non risponde.')); }, 30000));
    } else {
      here.src = twitch(embed, location.hostname);
      // A plain frame does not say whether it plays: the way out is told once.
      if (!warned) here.timers.push(setTimeout(() => { if (now === here) { warned = true; say(T('If Twitch stands still, start it with the pointer, or press → and choose “⇄ Twitch”.', 'Se Twitch resta fermo, avvialo col puntatore, oppure premi → e scegli «⇄ Twitch».')); } }, LATE));
    }
    // A click of the pointer inside the player takes the keys along: they come back at once.
    here.timers.push(setInterval(keepKeys, 1000));
    if (!here.held) load(here);
  }
  const twitch = (embed, parent) => (embed.kind === 'clip' ? 'https://clips.twitch.tv/embed?' + new URLSearchParams({ clip: embed.id, parent, autoplay: 'true' })
    : 'https://player.twitch.tv/?' + new URLSearchParams({ [embed.kind === 'live' ? 'channel' : 'video']: embed.id, parent, autoplay: 'true' }));

  // The page of the service with Twitch's player (service/twitch.js) takes the place of this one. It
  // comes back here with the history, which already has what to do written in: open Twitch's
  // own app, the channel before, the one after, or just the list.
  const BACK = /^#back=(open|prev|next|list):(.+)$/;
  async function leave(channel, o, embed, stream) {
    const mine = attempt;
    const ends = [playback.minutes() * 60000, channel.pin === undefined ? 0 : parental.left()].filter((ms) => ms > 0);
    const to = await get('twitch?' + new URLSearchParams(Object.assign({ kind: embed.kind, id: embed.id, name: channel.name }, ends.length ? { end: String(Math.min(...ends)) } : {}))).catch(() => null);
    if (mine !== attempt || !playing || playing.id !== channel.id) return;
    if (!to) { outside(channel, o, T('The player of Twitch does not open.', 'Il lettore di Twitch non si apre.'), stream); return; }
    for (const [i, way] of ['open', 'prev', 'next', 'list'].entries()) history[i ? 'pushState' : 'replaceState'](null, '', '#back=' + way + ':' + encodeURIComponent(channel.id));
    location.href = at(to.page);
  }
  /// Coming back from there, once the channels are ready.
  function resume() {
    const m = BACK.exec(location.hash);
    if (!m || !channels.length) return;
    history.replaceState(null, '', location.pathname + location.search);
    const id = decodeURIComponent(m[2]), c = channels.find((x) => x.id === id);
    if (!c) return;
    openGroup(group, id);
    if (shown[selected].id !== id) openGroup(groups.findIndex((g) => g.key === ALL), id);
    stop();
    if (m[1] === 'list' || m[1] === 'open') {
      show('browse');
      const o = c.official || ((c.variants || []).find((v) => v.official) || {}).official;
      if (m[1] === 'open' && o) launch(o);
      return;
    }
    playing = c;
    zap(m[1] === 'next' ? 1 : -1);
  }
  // The page may have been kept as it was.
  window.addEventListener('popstate', resume);
  window.addEventListener('pageshow', (e) => { if (e.persisted) resume(); });
  const load = (x) => { if (!x.frame.src) x.frame.src = x.src; };

  function close() {
    if (!now) return;
    const { frame, timers } = now;
    for (const t of timers) { clearTimeout(t); clearInterval(t); }
    now = null;
    watching.disconnect();
    frame.remove();
    document.body.classList.remove('official');
    keepKeys();
  }

  function keepKeys() {
    if (document.activeElement && document.activeElement.nodeName === 'IFRAME') document.activeElement.blur();
    window.focus();
  }
  window.addEventListener('blur', () => { if (now) setTimeout(() => { if (now) keepKeys(); }, 0); });

  // ------------------------------------------------------------- commands

  const post = (message) => { if (now && now.frame.contentWindow && now.frame.src) now.frame.contentWindow.postMessage(JSON.stringify(Object.assign({ id: 1, channel: 'widget' }, message)), host ? '*' : YOUTUBE); };
  const command = (func, ...args) => post({ event: 'command', func, args });
  const hello = () => post({ event: 'listening' });

  addEventListener('message', (e) => {
    if (!now || now.service !== 'YouTube' || e.source !== now.frame.contentWindow || (!host && e.origin !== YOUTUBE)) return;
    if (e.data === 'loaded') { hello(); return; }
    let d;
    try { d = JSON.parse(e.data); } catch (x) { return; }
    if (d.event === 'onError') { failed(reason(d.info)); return; }
    if (d.event === 'onReady' || d.event === 'initialDelivery') {
      if (!now.ready) {
        now.ready = true;
        expect(now, LATE, stuck);
      }
    }
    const i = d.info && typeof d.info === 'object' ? d.info : {};
    if (i.duration) now.duration = i.duration;
    if (i.videoData && /^[\w-]{6,20}$/.test(i.videoData.video_id || '')) now.video = i.videoData.video_id;
    // YouTube wants whoever watches to sign in, for example to show they are not a bot: that cannot be
    // done in here, and must not be got round. It says so only in this field, which is not documented:
    // if it changes, the wait above still applies.
    if (i.videoData && i.videoData.errorCode === 'auth' && !now.begun) { failed(T('YouTube asks to sign in before showing it, and in here that is not possible.', 'YouTube chiede di accedere prima di mostrarlo, e qui dentro non si può.')); return; }
    if (typeof i.playerState === 'number' && i.playerState !== now.state) changed(i.playerState);
  });

  /// Calls [late] if the video has not started after [ms] in which it could be seen.
  function expect(here, ms, late) {
    here.timers.push(setTimeout(() => {
      if (now !== here || here.begun) return;
      if (here.held || (here.state === 3 && !here.slow)) { here.slow = !here.held; expect(here, ms, late); } else late(here);
    }, ms));
  }
  /// Some TVs do not let a video start by itself: OK starts it, and if that is not enough leads outside.
  function stuck(here) {
    official = () => {
      official = null;
      paused = false;
      command('playVideo');
      say(T('Starting the video…', 'Avvio il video…'), false, true);
      expect(here, LAST_TRY, () => failed(T('The YouTube player does not start.', 'Il lettore di YouTube non parte.')));
    };
    say(T('The video has not started. OK starts it, ↑ ↓ change channel, Back returns to the list.', 'Il video non è partito. OK lo avvia, ↑ ↓ cambiano canale, Indietro torna all\'elenco.'), false, true);
  }

  function changed(state) {
    now.state = state;
    if (state === 1) {
      // The message about the start is no longer true.
      if (!now.begun) { official = null; say(''); }
      now.begun = true;
      failures = 0;
      // Something covers the place meanwhile.
      if (now.held) command('pauseVideo');
      else if (paused) { paused = false; say(''); }
    } else if (state === 2 && !now.held) { paused = true; } else if (state === 0) {
      if (now.live) failed(T('The live stream is over.', 'La diretta è finita.'));
      else { stop(); show('browse'); }
    }
  }

  const reason = (code) => (code === 101 || code === 150 ? T('Whoever broadcasts does not let it be watched outside YouTube, or is not live right now.', 'Chi trasmette non lo lascia vedere fuori da YouTube, oppure adesso non è in diretta.')
    : code === 100 ? T('The video is no longer on YouTube.', 'Il video non c\'è più su YouTube.') : T('The YouTube player cannot open it here (code ', 'Il lettore di YouTube non riesce ad aprirlo qui (codice ') + Number(code) + ').');

  function failed(why) {
    const { channel, o, stream, video } = now;
    close();
    outside(channel, Object.assign({}, o, video ? { video } : {}), why, stream);
  }

  /// It cannot play here: another version of the channel, or else its app, only with OK.
  function outside(channel, o, why, stream) {
    if (stream) {
      tried.add(stream.id);
      const spare = (channel.variants || []).find((v) => v.safe && stream.safe && !v.official && !tried.has(v.id));
      if (spare) { useVersion(channel, spare.id); return; }
    }
    official = () => launch(o);
    say(T('“', '«') + channel.name + T('”: ', '»: ') + why + T(' OK opens it on ', ' OK lo apre su ') + o.service + T('; to come back here, reopen Palinsestra.', '; per tornare qui, riapri Palinsestra.'), false, true);
  }

  /// The service's own app, or the TV's browser.
  function launch(o) {
    if (!window.PalmServiceBridge) { window.open(o.url, '_blank', 'noopener'); return; }
    const start = (id, params, otherwise) => {
      const bridge = new PalmServiceBridge(), silent = setTimeout(() => { if (!document.hidden) otherwise(); }, 8000);
      bridge.onservicecallback = (text) => {
        clearTimeout(silent);
        let done = false;
        try { done = JSON.parse(text).returnValue; } catch (e) { /* not open */ }
        if (!done) otherwise();
      };
      bridge.call('luna://com.webos.applicationManager/launch', JSON.stringify({ id, params }));
    };
    const browser = () => start('com.webos.app.browser', { target: o.url }, () => say(T('Cannot open ', 'Non riesco ad aprire ') + o.service + T(' on this TV.', ' su questa TV.'), true, true));
    // The YouTube app is on almost every TV, Twitch's on some; without it, or for the rest, the browser.
    if (o.video) start('youtube.leanback.v4', { contentTarget: 'https://www.youtube.com/tv?v=' + o.video }, browser);
    else if (o.service === 'Twitch') start('tv.twitch.tv.starshot.lg', {}, browser);
    else browser();
  }

  function pause(want) {
    if (now.service !== 'YouTube') { say(T('Twitch is paused with its own button, using the pointer.', 'Twitch si mette in pausa col suo pulsante, usando il puntatore.')); return; }
    paused = want === undefined ? !paused : want;
    if (paused) { command('pauseVideo'); say(T('Paused', 'In pausa')); } else { say(''); command('playVideo'); }
  }

  // ------------------------------------------------------- its own place

  const OVER = ['bar', 'message', 'digits', 'info', 'browse', 'panel', 'guide', 'ask', 'pin', 'type', 'pair', 'asleep'];
  const SMALLEST = 400;   // wide, in 16:9: Twitch's least; YouTube's is 200
  const watching = {
    sizes: new ResizeObserver(() => arrange()),
    states: new MutationObserver(() => { watching.observe(); arrange(); }),
    observe() {
      for (const id of OVER) { const e = $(id); if (e) { watching.sizes.observe(e); watching.states.observe(e, { attributes: true, attributeFilter: ['hidden', 'class'] }); } }
      // Some of them are there only when needed.
      watching.states.observe(document.body, { childList: true });
    },
    disconnect() { watching.sizes.disconnect(); watching.states.disconnect(); },
  };

  /// What is on the screen now: { x, y, right, bottom }.
  function taken() {
    const out = [], box = (e) => { const r = e.getBoundingClientRect(); return { x: r.left, y: r.top, right: r.right, bottom: r.bottom }; };
    for (const id of OVER) {
      const e = $(id);
      if (!e || e.hidden || !e.getClientRects().length) continue;
      if (id === 'browse' && e.classList.contains('over')) {
        out.push({ x: 0, y: 0, right: Math.max(box($('channels')).right, box($('hints')).right) + 8, bottom: innerHeight });
        if (!$('about').hidden) out.push(box($('about')));
      } else out.push(box(e));
    }
    return out;
  }
  /// The largest 16:9 rectangle with nothing in it.
  function free() {
    const all = taken(), W = innerWidth, H = innerHeight, inside = (v, max) => Math.max(0, Math.min(max, v));
    const xs = [...new Set([0, W].concat(...all.map((r) => [inside(r.x, W), inside(r.right, W)])))].sort((a, b) => a - b);
    const ys = [...new Set([0, H].concat(...all.map((r) => [inside(r.y, H), inside(r.bottom, H)])))].sort((a, b) => a - b);
    let best = { size: 0 };
    for (const x of xs) for (const right of xs) for (const y of ys) for (const bottom of ys) {
      const size = Math.min(right - x, (bottom - y) * 16 / 9);
      if (right <= x || bottom <= y || size <= best.size || all.some((r) => r.x < right && r.right > x && r.y < bottom && r.bottom > y)) continue;
      best = { x, y, right, bottom, size };
    }
    return best;
  }
  function arrange() {
    if (!now) return;
    const r = free(), held = r.size < SMALLEST, { style } = now.frame;
    if (!held) {
      style.left = Math.ceil(r.x) + 'px';
      style.top = Math.ceil(r.y) + 'px';
      style.width = Math.floor(r.right - Math.ceil(r.x)) + 'px';
      style.height = Math.floor(r.bottom - Math.ceil(r.y)) + 'px';
    }
    style.visibility = held ? 'hidden' : '';
    if (held === now.held) return;
    now.held = held;
    if (held) {
      if (now.service === 'YouTube') command('pauseVideo');
      // Twitch takes no orders from a plain frame: it is closed, and opened again afterwards.
      else now.frame.removeAttribute('src');
    } else if (!now.frame.src) load(now);
    else if (!paused) {
      // A live channel goes on from now, not from where it was covered.
      if (now.live && now.duration) command('seekTo', now.duration, true);
      command('playVideo');
    }
  }
  window.addEventListener('resize', arrange);

  onService = { offer, close, launch, pause, resume, active: () => now, can: inside };
}
