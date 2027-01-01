// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The player in the page. It always tries the stream as it is first; only if the browser cannot
// read it (or the picture, or the sound, is missing) does it ask the server to prepare it, and the
// server re-encodes only the track that needs it.
'use strict';
// Every text in English and Italian: the page follows the browser's language.
window.T = (en, it) => (/^it\b/i.test(navigator.language || '') ? it : en);
// The fixed texts of the page, which is written in Italian.
if (T(true, false)) {
  const texts = {
    'Cerca canali, programmi, film e serie': 'Search channels, programmes, films and series',
    'Cerca canali, programmi, film…': 'Search channels, programmes, films…', 'Esci': 'Sign out', 'Sezioni': 'Sections',
    'I canali, la guida e i film di casa, in questo browser.': 'The channels, the guide and the films of your home, in this browser.',
    'Entra con un codice': 'Sign in with a code',
    'Chi amministra lo scrive in Amministrazione › Collega una TV. Questa pagina si apre da sola.': 'Whoever manages the server types it in Administration › Link a TV. This page opens by itself.',
    'Oppure con un token': 'Or with a token', 'Quello di amministrazione, o il tuo': 'The administration one, or your own',
    'Resta collegato all\'amministrazione su questo browser': 'Stay signed in to the administration on this browser',
    'Entra': 'Sign in', 'Quello di amministrazione è nel file': 'The administration one is in the file',
    'della cartella dei dati.': 'of the data folder.',
    'Vai all\'amministrazione del server': 'Go to the administration of the server', 'Canali': 'Channels', 'Gruppi': 'Groups',
    'Gruppo': 'Group', 'Filtra i canali di questo gruppo': 'Filter the channels of this group',
    'Filtra questo gruppo': 'Filter this group', 'Torna al video': 'Back to the video', 'Chiudi il video': 'Close the video',
    'Posizione': 'Position', 'Lingua dell\'audio': 'Audio language', 'Versione del canale': 'Version of the channel',
    'Formato immagine': 'Picture format', 'Timer di spegnimento': 'Sleep timer',
    'Informazioni tecniche': 'Technical information', 'Guida TV': 'TV guide', 'Giorno': 'Day',
    'Griglia dei programmi': 'Grid of the programmes', 'Chiudi': 'Close',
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
const $ = (id) => document.getElementById(id);
const store = {
  get(k) { try { return localStorage.getItem(k); } catch { return null; } },
  set(k, v) { try { if (v === null) localStorage.removeItem(k); else localStorage.setItem(k, v); } catch { /* never mind */ } },
};
const wait = (ms) => new Promise((done) => setTimeout(done, ms));

/// Why a protected channel does not play here: browsers unlock them only on secure pages.
const LOCKED = T('Protected by DRM: ', 'Protetto da DRM: ') + (window.isSecureContext
  ? T('the server does not pass its licences to the browser. ', 'il server non passa le sue licenze al browser. ')
  : T('browsers unlock protected channels only on HTTPS pages, and this one is HTTP. ', 'i browser sbloccano i canali protetti solo nelle pagine HTTPS, e questa è HTTP. '))
  + T('Watch it with the Palinsestra app or the channel\'s own.', 'Guardalo con l\'app di Palinsestra o con quella del canale.');

const player = (() => {
  const mse = window.MediaSource || window.ManagedMediaSource;
  const canPlay = (type) => (mse ? mse.isTypeSupported(type) : !!document.createElement('video').canPlayType(type));
  /// What this browser reads besides H.264 and AAC, which everyone reads.
  const caps = Object.entries({
    hevc: 'video/mp4; codecs="hvc1.1.6.L120.90"', av1: 'video/mp4; codecs="av01.0.08M.08"', vp9: 'video/mp4; codecs="vp09.00.40.08"',
    ac3: 'audio/mp4; codecs="ac-3"', eac3: 'audio/mp4; codecs="ec-3"', mp3: 'audio/mpeg',
  }).filter(([, type]) => canPlay(type)).map(([name]) => name);

  // Streams we already know must be converted: next time it starts from there right away. "direct"
  // = a track is missing, but it is made that way (a radio).
  const MEMORY = 'palinsestra-web-convert';
  let memory = {};
  try { memory = JSON.parse(store.get(MEMORY)) || {}; } catch { /* start afresh */ }
  const recall = (id) => memory[id];
  function note(id, value) {
    delete memory[id];
    if (value) memory[id] = value;
    memory = Object.fromEntries(Object.entries(memory).slice(-500));
    store.set(MEMORY, JSON.stringify(memory));
  }

  const keyOf = (x) => x.stream || x.id;

  let turn = 0;            // changes at every opening: old responses are ignored
  let video = null, engine = null, session = null, probe = null, timers = [];
  let item = null;         // what is being watched
  let state = {};          // how: { mode, reason, offset, duration, tracks, … }
  let on = {};             // who is listening: change, notice, ended, progress
  let volume = Number(store.get('palinsestra-web-volume') ?? 100), muted = false;

  const later = (ms, work) => { const t = setTimeout(work, ms); timers.push(t); return t; };
  const drop = (s) => { if (s) fetch('web/play/' + s, { method: 'DELETE', keepalive: true }).catch(() => {}); };

  function close() {
    turn++;
    timers.forEach(clearTimeout);
    timers = [];
    if (probe) { probe.abort(); probe = null; }
    if (engine) { try { engine.destroy(); } catch { /* already closed */ } engine = null; }
    if (video) {
      video.pause();
      video.removeAttribute('src');
      video.load();
      video.remove();
      video = null;
    }
    drop(session);
    session = null;
  }

  const scripts = {};
  const script = (name) => scripts[name] ||= new Promise((done, failed) => {
    const s = document.createElement('script');
    s.src = name;
    s.onload = done;
    s.onerror = () => { delete scripts[name]; failed(new Error(T('The server does not answer.', 'Il server non risponde.'))); };
    document.head.append(s);
  });

  const position = () => (video ? (state.offset || 0) + video.currentTime : 0);
  const length = () => state.duration || (video && isFinite(video.duration) && !item.live ? (state.offset || 0) + video.duration : 0) || (item && item.total) || 0;

  /// Watch [next]. { id, live, kind, url(from seconds), request, total, at }
  function open(next) {
    item = next;
    item.tries = 0;
    start(recall(keyOf(item)) === 'convert' ? 'convert' : 'direct', item.at || 0);
  }

  function start(mode, at) {
    close();
    const mine = turn, alive = () => mine === turn;
    state = { mode, offset: 0, started: false };
    video = document.createElement('video');
    video.playsInline = true;
    video.autoplay = true;
    video.volume = volume / 100;
    video.muted = muted;
    $('video-box').replaceChildren(video);
    on.notice(null, mode === 'convert' ? T('Preparing the video for the browser…', 'Preparo il video per il browser…') : T('One moment…', 'Un momento…'));
    const failed = (why) => { if (alive()) trouble(why); };
    video.onerror = () => failed(video && video.error && video.error.message);
    video.onended = () => {
      if (!alive()) return;
      if (item.live) failed(T('The stream was interrupted.', 'Il flusso si è interrotto.'));
      else on.ended();
    };
    video.onplaying = () => {
      if (!alive()) return;
      on.notice(null, '');
      if (!state.started) {
        state.started = true;
        if (probe) { probe.abort(); probe = null; }
        later(20000, () => { item.tries = 0; });
        if (mode === 'direct' && recall(keyOf(item)) !== 'direct') later(2500, () => { if (alive()) missing(alive); });
      }
      on.change();
    };
    for (const e of ['pause', 'play', 'volumechange', 'loadedmetadata', 'resize']) video.addEventListener(e, () => { if (alive()) on.change(); });
    video.onwaiting = () => { if (alive() && state.started && !video.paused) on.notice(null, T('One moment…', 'Un momento…')); };
    video.ontimeupdate = () => { if (alive()) { on.progress(); if (!video.paused && !video.seeking) on.notice(null, ''); } };
    watch(alive, failed);
    (mode === 'convert' ? converted(at, alive) : direct(at, alive))
      .then(() => (alive() ? video.play() : null))
      .catch((e) => {
        if (!alive() || e.name === 'AbortError') return;
        if (e.name === 'NotAllowedError') { on.notice(T('The browser is waiting for a click from you.', 'Il browser aspetta un tuo clic.'), '', [[T('Watch', 'Guarda'), () => { on.notice(null, ''); video.play(); }]]); return; }
        if (e.official) { close(); on.official(e.official); return; }
        if (e.locked) { close(); on.locked(e.message, () => open(item)); return; }
        if (e.final) give(e.message); else failed(e.message);
      });
  }

  /// Format of a channel the address does not tell: the server says so by opening it. The request
  /// stays open until the video starts, so the server reuses the same connection.
  async function sniff(url, alive) {
    probe = new AbortController();
    const r = await fetch(url, { signal: probe.signal });
    if (!alive()) return null;
    if (!r.ok) {
      const data = await r.json().catch(() => ({}));
      if (data.error === 'locked') throw Object.assign(new Error(data.message + '.'), { locked: true });
      if (data.protected) throw Object.assign(new Error(LOCKED), { final: true });
      throw Object.assign(new Error((data.message || T('The channel does not answer.', 'Il canale non risponde.')) + (/codice (403|451)/.test(data.message) ? T(': it often happens when a channel can be watched only from its own country.', ': spesso succede quando un canale si vede solo dal suo Paese.') : '')), { official: data.official, final: true });
    }
    const type = (r.headers.get('content-type') || '').toLowerCase();
    if (type.includes('mpegurl')) return 'hls';
    if (type.includes('dash+xml')) return 'dash';
    if (r.headers.get('content-length')) return 'file';
    return type.startsWith('audio/') && !type.includes('mp2t') ? 'native' : 'ts';
  }

  async function direct(at, alive) {
    const url = item.url(at);
    let kind = item.kind;
    if (!kind) kind = await sniff(url, alive);
    if (!alive()) return;
    if (kind === 'hls') return hls(url, alive, at);
    if (kind === 'dash') return dash(url, alive, at);
    if (kind === 'ts' && item.live) return ts(url, alive);
    // A file: the browser reads MP4 and WebM; not the other containers.
    if (kind === 'file' && item.format && !['mp4', 'm4v', 'mov', 'webm', 'mp3', 'm4a'].includes(item.format)) throw new Error('contenitore');
    if (kind === 'ts') throw new Error('contenitore');
    if (at > 0 && item.shift) state.offset = at;
    else if (at > 0) video.addEventListener('loadedmetadata', () => { if (alive()) video.currentTime = at; }, { once: true });
    video.src = url;
  }

  async function hls(url, alive, at) {
    await script('web/hls.js');
    if (!alive()) return;
    if (!Hls.isSupported()) {
      // Old iPhones and iPads read it by themselves.
      if (!video.canPlayType('application/vnd.apple.mpegurl')) throw Object.assign(new Error(T('This browser is too old to watch the channels.', 'Questo browser è troppo vecchio per guardare i canali.')), { final: true });
      video.src = url;
      return;
    }
    if (item.shift) state.offset = at;
    engine = new Hls({ startPosition: item.live ? -1 : state.mode === 'convert' || item.shift ? 0 : at, backBufferLength: 60, maxBufferLength: 30, enableWorker: false, manifestLoadingMaxRetry: 2, renderTextTracksNatively: true });
    const mine = engine;
    let healed = false;
    engine.on(Hls.Events.BUFFER_CODECS, (_, d) => { state.video = (d.video && d.video.codec) || state.video; state.sound = (d.audio && d.audio.codec) || state.sound; state.channels = (d.audio && d.audio.metadata && d.audio.metadata.channelCount) || state.channels; state.known = true; });
    // What really arrives: picture and sound can be in separate pieces.
    const arrived = {};
    engine.on(Hls.Events.FRAG_LOADED, (_, d) => { if (d.frag.duration && typeof d.frag.sn === 'number') { arrived[d.frag.type] = d.frag.stats.total * 8 / d.frag.duration; state.bitrate = (arrived.main || 0) + (arrived.audio || 0); } });
    engine.on(Hls.Events.AUDIO_TRACKS_UPDATED, () => { if (alive()) on.change(); });
    engine.on(Hls.Events.ERROR, (_, d) => {
      if (!alive() || !d.fatal) return;
      if (d.type === Hls.ErrorTypes.MEDIA_ERROR && state.started && !healed) { healed = true; mine.recoverMediaError(); return; }
      // Outside its event: it cannot be closed in there.
      setTimeout(() => { if (alive()) trouble(d.details); });
    });
    engine.loadSource(url);
    engine.attachMedia(video);
  }

  async function dash(url, alive, at) {
    await script('tv/shaka.js');
    if (!alive()) return;
    shaka.polyfill.installAll();
    if (!mse || !shaka.Player.isBrowserSupported()) throw new Error('mse');
    const mine = engine = new shaka.Player();
    const broken = (e) => { if (e && e.code !== shaka.util.Error.Code.LOAD_INTERRUPTED && alive()) trouble('dash ' + (e.category === shaka.util.Error.Category.MEDIA ? 'media ' : '') + e.code); };
    mine.addEventListener('error', (e) => { if (e.detail.severity === shaka.util.Error.Severity.CRITICAL) setTimeout(broken, 0, e.detail); });
    const facts = () => {
      if (!alive()) return;
      const now = mine.getVariantTracks().find((t) => t.active);
      if (now) { state.video = now.videoCodec; state.sound = now.audioCodec; state.known = true; }
      on.change();
    };
    for (const e of ['trackschanged', 'adaptation', 'variantchanged']) mine.addEventListener(e, facts);
    mine.configure({ preferredAudio: [{ language: T('en', 'it') }], streaming: { bufferBehind: 60, bufferingGoal: 20 } });
    await mine.attach(video);
    if (!alive()) return;
    if (item.shift) state.offset = at;
    try { await mine.load(new URL(url, location.href).href, item.live || item.shift || !at ? null : at, 'application/dash+xml'); } catch (e) { broken(e); return; }
    facts();
  }

  async function ts(url, alive) {
    await script('tv/mpegts.js');
    if (!alive()) return;
    if (!window.mpegts || !mpegts.isSupported()) throw new Error('mse');
    engine = mpegts.createPlayer({ type: 'mpegts', isLive: true, url: new URL(url, location.href).href }, { enableWorker: false, lazyLoad: false, autoCleanupSourceBuffer: true, liveBufferLatencyChasing: false });
    engine.on(mpegts.Events.ERROR, (type, detail) => setTimeout(() => { if (alive()) trouble(String(detail)); }));
    engine.on(mpegts.Events.MEDIA_INFO, (i) => { state.video = i.videoCodec; state.sound = i.audioCodec; state.known = true; });
    engine.attachMediaElement(video);
    engine.load();
  }

  async function ask(at, plain) {
    const r = await fetch('web/play', {
      method: 'POST', headers: { Authorization: 'Bearer ' + player.token },
      body: JSON.stringify({ ...item.request(at), caps: plain ? [] : caps, ...(item.track === undefined ? {} : { audio: item.track }) }),
    });
    const d = await r.json().catch(() => ({}));
    if (d.error === 'locked') throw Object.assign(new Error(d.message + '.'), { locked: true });
    if (!r.ok) throw Object.assign(new Error(d.error === 'drm' ? LOCKED : d.message || T('The server does not answer.', 'Il server non risponde.')), { official: d.official, code: d.error, final: d.error !== 'failed' && d.error !== 'slow' });
    return d;
  }

  async function converted(at, alive) {
    const d = await ask(at, item.plain);
    if (!alive()) { drop(d.key); return; }
    await take(d, at, alive);
  }

  async function take(d, at, alive) {
    session = d.key;
    // A catch-up already begins from the right point: the duration is not the piece's.
    Object.assign(state, { offset: at, duration: item.shift ? item.total : d.duration, tracks: d.tracks, track: d.audio, heavy: !d.copyVideo, sound: d.audioCodec, video: d.video, copyAudio: d.copyAudio, source: [d.video, d.audioCodec].filter(Boolean).join(', ').toUpperCase() });
    if (!d.copyVideo || !d.copyAudio) note(keyOf(item), 'convert');
    on.notice(null, T('One moment…', 'Un momento…'));
    await hls(d.url, alive, at);
    // For `hls` a catch-up has already moved the beginning: the same point applies here.
    state.offset = at;
    on.change();
  }

  /// It works, but perhaps the picture or the sound is missing: formats the browser skips without
  /// saying so. The server decides, by looking at what is really there.
  async function missing(alive) {
    const noPicture = !video.videoWidth;
    const noSound = (state.known && !state.sound) || (video.webkitAudioDecodedByteCount === 0) || video.mozHasAudio === false;
    if (!noPicture && !noSound) return;
    const at = item.live ? 0 : position();
    let d;
    try { d = await ask(at); } catch { return; }
    // There was nothing to convert: it is a radio, or a silent video.
    if (!alive() || (d.copyVideo && d.copyAudio && (noPicture ? !d.video : d.audio === null))) { drop(d.key); if (alive()) note(keyOf(item), 'direct'); return; }
    if (engine) { try { engine.destroy(); } catch { /* already closed */ } engine = null; }
    state.mode = 'convert';
    state.started = false;
    state.known = false;
    await take(d, at, alive).then(() => { if (alive()) return video.play(); }).catch(() => { if (alive()) trouble(); });
  }

  /// Something is wrong: first try converting, then converting everything, then retry calmly. In
  /// the end say so.
  function trouble(why) {
    const at = item.live ? 0 : position() || item.at || 0, { mode, started } = state;
    const ran = started && recall(keyOf(item)) !== undefined;
    close();
    if (mode === 'direct' && !(started && item.live && item.tries === 0 && !/decod|codec|append|media/i.test(why || ''))) { state.mode = 'convert'; start('convert', at); return; }
    if (mode === 'convert' && !started && !item.plain && caps.length) { item.plain = true; start('convert', at); return; }
    if (++item.tries > 3) { give(why && /[a-z] /i.test(why) && !/[{}_]/.test(why) ? why : T('The stream keeps breaking off.', 'Il flusso si interrompe di continuo.')); return; }
    on.notice(null, ran ? T('The signal was interrupted. Trying again…', 'Il segnale si è interrotto. Riprovo…') : T('Trying again…', 'Riprovo…'));
    later(1500 * item.tries, () => start(mode, at));
  }

  function give(message) {
    const at = item.live ? 0 : position() || item.at || 0;
    close();
    note(keyOf(item), null);
    on.notice(message, '', [[T('Try again', 'Riprova'), () => { item.tries = 0; item.plain = false; start('direct', at); }], ...(on.other ? on.other(item) : [])]);
    on.change();
  }

  /// A video can stop without giving an error.
  function watch(alive, failed) {
    let last = -1, still = 0;
    const look = () => {
      if (!alive()) return;
      if (video.paused && state.started) still = 0;
      else if (video.currentTime !== last) { still = 0; last = video.currentTime; } else still++;
      // A conversion may take longer to start.
      if (still >= (state.started ? 6 : state.mode === 'convert' ? 16 : 7)) { failed(T('The channel no longer sends anything.', 'Il canale non manda più niente.')); return; }
      later(3000, look);
    };
    later(3000, look);
  }

  function seek(to) {
    if (!video || !item || item.live) return;
    to = Math.max(0, Math.min(to, (length() || Infinity) - 2));
    const inside = to - (state.offset || 0);
    let ready = state.mode === 'direct' && !item.shift;
    for (let i = 0; i < video.buffered.length; i++) if (inside >= video.buffered.start(i) && inside < video.buffered.end(i)) ready = true;
    if (ready) { video.currentTime = inside; return; }
    // Further than what is ready: start again from that point.
    start(state.mode, to);
  }

  addEventListener('pagehide', () => { drop(session); session = null; });

  return {
    token: null, caps, script, open, close, seek, position, length,
    listen(to) { on = to; },
    get item() { return item; },
    get video() { return video; },
    get state() { return state; },
    get engine() { return engine; },
    get volume() { return volume; },
    get muted() { return muted; },
    stop() { close(); item = null; },
    toggle() { if (video) { if (video.paused) video.play().catch(() => {}); else video.pause(); } },
    setVolume(v) { volume = Math.max(0, Math.min(100, v)); muted = false; store.set('palinsestra-web-volume', volume); if (video) { video.volume = volume / 100; video.muted = false; } on.change(); },
    mute() { muted = !muted; if (video) video.muted = muted; on.change(); },
    /// The audio languages: { list: [{ id, name }], now }.
    audio() {
      const name = (code, i) => { try { return code ? new Intl.DisplayNames(T('en', 'it'), { type: 'language' }).of(code) : 'Audio ' + (i + 1); } catch { return code; } };
      if (state.mode === 'convert' && state.tracks) return { list: state.tracks.map((t, i) => ({ id: t.index, name: name(t.language, i) })), now: state.track };
      if (engine && engine.getAudioTracks) {
        const list = engine.getAudioTracks();
        return { list: list.map((t, i) => ({ id: i, name: (t.label && t.label !== 'und' ? t.label : name(t.language === 'und' ? '' : t.language, i)) + (t.roles && t.roles.includes('description') ? T(' (audio description)', ' (audiodescrizione)') : '') })), now: list.findIndex((t) => t.active) };
      }
      if (engine && engine.audioTracks) return { list: engine.audioTracks.map((t, i) => ({ id: i, name: t.name || name(t.lang, i) })), now: engine.audioTrack };
      return { list: [], now: 0 };
    },
    setAudio(id) {
      if (state.mode === 'convert') { item.track = id; start('convert', item.live ? 0 : position()); } else if (engine && engine.getAudioTracks) {
        const track = engine.getAudioTracks()[id];
        if (track) engine.selectAudioTrack(track);
      } else if (engine) engine.audioTrack = id;
    },
  };
})();
