// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// While watching: picture format, sleep timer and technical information, with the app's names.
'use strict';
/* global $, T, player, probe, make, icon, button, hour, now, blocked, frame, stop, drawControls */
const watching = (() => {
  // ------------------------------------------------------------ picture format

  const FITS = { auto: T('Automatic', 'Automatico'), wide: '16:9', classic: '4:3', fill: T('Fill (crop)', 'Riempi (ritaglia)'), stretch: T('Stretch (distort)', 'Allarga (deforma)') };
  let fit = 'auto';
  function setFit(name) {
    fit = name;
    $('screen').dataset.fit = name;
    drawControls();
  }
  function nextFit() {
    const all = Object.keys(FITS);
    setFit(all[(all.indexOf(fit) + 1) % all.length]);
    note(T('Picture: ', 'Immagine: ') + FITS[fit]);
  }

  // --------------------------------------------------------------- sleep timer

  const MINUTES = [15, 30, 60, 90, 120], WARN = 60000, FADE = 30000, MORE = 15 * 60000;
  let ends = 0, programme = false, tick = null, faded = false;
  const left = () => Math.max(0, ends - Date.now());
  const remaining = (ms) => { const s = Math.floor(ms / 1000), m = Math.ceil(s / 60), h = Math.floor(m / 60); return s < 60 ? s + ' s' : m < 60 ? m + ' min' : h + ' h' + (m % 60 ? ' ' + m % 60 + ' min' : ''); };
  /// End of the programme on air, if the guide knows it.
  function programmeEnd() {
    const c = blocked || (player.item && player.item.channel), p = c && (now.get(c.id) || {}).now, end = p ? Date.parse(p.stop) : 0;
    return end > Date.now() ? end : 0;
  }
  function loud() {
    if (faded && player.video) player.video.volume = player.volume / 100;
    faded = false;
  }
  function arm(end, follows) {
    loud();
    if (warned) note('');
    ends = end;
    programme = !!follows;
    clearInterval(tick);
    tick = setInterval(onTick, 1000);
    onTick();
    drawControls();
  }
  function cancel() {
    loud();
    clearInterval(tick);
    ends = 0;
    note('');
    drawControls();
  }
  function onTick() {
    const ms = left();
    if (!ms) {
      cancel();
      if (player.item || frame) stop();
      return;
    }
    if (ms <= FADE && player.video) { faded = true; player.video.volume = player.volume / 100 * ms / FADE; }
    if (ms > WARN) { $('sleep-left').textContent = remaining(ms); return; }
    $('sleep-left').textContent = remaining(ms);
    const text = (programme ? T('At the end of the programme playback stops (in ', 'A fine programma la riproduzione si ferma (tra ') + remaining(ms) + ')' : T('In ', 'Tra ') + remaining(ms) + T(' playback stops', ' la riproduzione si ferma'));
    // The buttons are not redrawn every second: whoever is on one would lose it.
    if (ends === warned) { $('watch-note').querySelector('span').textContent = text; return; }
    note(text, [button(T('Postpone 15 min', 'Rimanda di 15 min'), () => arm(ends + MORE), 'x'), button(T('Cancel', 'Annulla'), cancel, 'x')]);
    warned = ends;
  }
  let warned = 0;
  function pickSleep(value) {
    if (value === 'cancel') cancel();
    else if (value === 'end') { const end = programmeEnd(); if (end) arm(end, true); } else if (value) arm(Date.now() + value * 60000);
  }

  // Inside the screen, so it can be seen in full screen too.
  let noteTimer;
  function note(text, actions) {
    clearTimeout(noteTimer);
    warned = 0;
    $('watch-note').replaceChildren(...(text ? [make('span', null, text), ...(actions || [])] : []));
    $('watch-note').hidden = !text;
    if (text && !actions) noteTimer = setTimeout(note, 1500, '');
  }

  /// The two menus of the bar: an icon with the system's own list above it.
  function draw(official) {
    $('c-fit').hidden = !player.item || official;
    fill($('fit'), Object.entries(FITS), fit);
    const end = programmeEnd();
    $('c-sleep').hidden = !player.item && !official;
    $('c-sleep').classList.toggle('on', !!ends);
    $('sleep-left').textContent = ends ? remaining(left()) : '';
    fill($('sleep'), [['', ends ? T('Stops at ', 'Si ferma alle ') + hour(ends) : T('No timer', 'Nessun timer')],
      ...MINUTES.map((m) => [String(m), T('In ' + m + ' minutes', 'Tra ' + m + ' minuti')]),
      ...(end ? [['end', T('At the end of the programme (', 'A fine programma (') + hour(end) + ')']] : []),
      ...(ends ? [['cancel', T('Cancel the timer', 'Annulla il timer')]] : [])], '');
  }
  function fill(select, entries, value) {
    const key = JSON.stringify([entries, value]);
    // An open list would close if it were redrawn.
    if (select.dataset.key !== key) { select.dataset.key = key; select.replaceChildren(...entries.map(([id, name]) => new Option(name, id, false, id === value))); }
    select.value = value;
  }

  // ------------------------------------------------------ technical information

  const NA = T('not available', 'non disponibile'), comma = (n, digits) => n.toFixed(digits).replace('.', T('.', ','));
  const speakers = (n) => ({ 1: 'mono', 2: 'stereo', 6: '5.1', 8: '7.1' }[n] || n + T(' channels', ' canali'));
  const rate = (bps) => (bps >= 1e6 ? comma(bps / 1e6, 1) + ' Mbit/s' : Math.round(bps / 1000) + ' kbit/s');
  const size = (w, h) => (w >= 3200 || h >= 2000 ? '4K' : w >= 1800 || h >= 1000 ? 'Full HD' : w >= 1200 || h >= 700 ? 'HD' : 'SD');
  let before = null;
  function frames(v) {
    const q = v && v.getVideoPlaybackQuality ? v.getVideoPlaybackQuality() : null;
    if (!q || !q.totalVideoFrames) return {};
    const at = performance.now(), n = q.totalVideoFrames, last = before && before.of === v ? before : null, long = last && at - last.at > 1500;
    if (!last || long) before = { of: v, at, n };
    return { fps: long && !v.paused ? (n - last.n) * 1000 / (at - last.at) : last && last.fps, dropped: q.droppedVideoFrames, total: n };
  }

  /// What the player in use knows of the stream.
  function known() {
    const { state, engine } = player, f = {};
    if (typeof probe !== 'undefined') Object.assign(f, probe.named([state.video, state.sound].filter(Boolean).join()));
    f.video ||= state.video;
    f.audio ||= state.sound;
    f.channels = state.channels;
    f.bitrate = state.bitrate;
    if (!engine) return f;
    if (engine.levels) {
      const l = engine.levels[engine.currentLevel];
      f.choices = engine.levels.length;
      if (l) Object.assign(f, { declared: l.averageBitrate || l.bitrate, fps: l.frameRate, hdr: { PQ: 'HDR10 (PQ)', HLG: 'HLG', SDR: 'no (SDR)' }[l.attrs && l.attrs['VIDEO-RANGE']] });
      const a = engine.audioTracks[engine.audioTrack];
      if (a) f.language = a.lang;
    } else if (engine.getVariantTracks) {
      const t = engine.getVariantTracks().find((x) => x.active);
      if (t) Object.assign(f, { fps: t.frameRate, channels: t.channelsCount, language: t.language, declared: t.bandwidth, choices: engine.getVideoTracks().length, hdr: { PQ: 'HDR10 (PQ)', HLG: 'HLG', SDR: 'no (SDR)' }[t.hdr] });
    } else if (engine.mediaInfo) {
      const m = engine.mediaInfo, s = engine.statisticsInfo || {};
      Object.assign(f, { fps: m.fps, channels: m.audioChannelCount, bitrate: s.speed ? s.speed * 8000 : undefined });
    }
    return f;
  }
  const language = (code) => { try { return code && code !== 'und' ? new Intl.DisplayNames([T('en', 'it')], { type: 'language' }).of(code) : ''; } catch { return code; } };

  function rows() {
    const { video: v, state, item } = player, c = item.channel, f = known(), counted = frames(v), w = v && v.videoWidth, h = v && v.videoHeight;
    let ahead = null;
    if (v) for (let i = 0; i < v.buffered.length; i++) if (v.buffered.start(i) <= v.currentTime + 0.5 && v.buffered.end(i) > v.currentTime) ahead = v.buffered.end(i) - v.currentTime;
    const at = c && c.variants ? c.variants.findIndex((x) => x.id === item.stream) : -1;
    const spoken = language(f.language) || (state.tracks && language((state.tracks.find((t) => t.index === state.track) || {}).language));
    return [
      [T('How it arrives', 'Come arriva'), state.mode === 'convert' ? (state.heavy ? T('video converted by the server to H.264', 'video convertito dal server in H.264') : state.copyAudio === false ? T('original video, audio converted to AAC', 'video originale, audio convertito in AAC') : T('original, in a format for the browser', 'originale, in un formato per il browser')) : T('original, without conversions', 'originale, senza conversioni')],
      ...(state.mode === 'convert' && state.source ? [[T('At the source', 'Alla sorgente'), state.source]] : []),
      [T('Resolution', 'Risoluzione'), w ? w + '×' + h + ' (' + size(w, h) + ')' : NA],
      [T('Frame rate', 'Fotogrammi'), f.fps ? comma(f.fps, 2) + ' fps' : counted.fps ? T('about ', 'circa ') + Math.round(counted.fps) + ' fps' : NA],
      ['Video', f.video || NA],
      [T('Profile', 'Profilo'), f.profile || NA],
      ['HDR', f.hdr || (f.video ? T('not declared', 'non dichiarato') : NA)],
      ['Audio', f.audio ? f.audio + (f.channels ? ', ' + speakers(f.channels) : '') : NA],
      [T('Audio language', 'Lingua audio'), spoken || NA],
      ['Bitrate', f.bitrate ? rate(f.bitrate) : f.declared ? rate(f.declared) + T(' (declared)', ' (dichiarato)') : NA],
      ['Buffer', ahead === null ? NA : comma(ahead, 1) + ' s'],
      [T('Dropped frames', 'Fotogrammi persi'), counted.total ? counted.dropped + T(' of ', ' su ') + counted.total : NA],
      [T('Stream', 'Flusso'), (!player.engine ? 'file' : player.engine.levels ? 'HLS' : player.engine.getVariantTracks ? 'DASH' : T('continuous MPEG-TS', 'MPEG-TS continuo')) + (f.choices > 1 ? ', ' + f.choices + T(' qualities', ' qualità') : '')],
      ...(c ? [['VPN', c.vpn || T('none', 'nessuna')]] : []),
      ...(at >= 0 ? [[T('Version', 'Versione'), (at + 1) + T(' of ', ' di ') + c.variants.length + ': ' + c.variants[at].name]] : []),
    ];
  }
  function drawFacts() {
    const box = $('facts');
    box.hidden = !player.item;
    if (box.hidden || !box.open) return;
    if (typeof probe === 'undefined') player.script('tv/probe.js').then(drawFacts, () => {});
    box.querySelector('dl').replaceChildren(...rows().flatMap(([k, v]) => [make('dt', null, k), make('dd', null, v)]));
  }
  function toggleFacts() {
    $('facts').open = !$('facts').open;
    if ($('facts').open && !document.fullscreenElement) $('facts').scrollIntoView({ block: 'nearest' });
  }

  return {
    draw, drawFacts, toggleFacts, nextFit,
    begin() {
      for (const [id, symbol, name] of [['c-fit', 'fit', T('Picture format', 'Formato immagine')], ['c-sleep', 'moon', T('Sleep timer', 'Timer di spegnimento')]]) { $(id).title = name; $(id).prepend(icon(symbol)); }
      $('fit').onchange = (e) => setFit(e.target.value);
      $('sleep').onchange = (e) => { pickSleep(e.target.value); drawControls(); };
      $('facts').ontoggle = drawFacts;
      setInterval(drawFacts, 2000);
    },
  };
})();
