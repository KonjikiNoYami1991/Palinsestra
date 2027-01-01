// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Technical information about the stream, with the app's entries. A TV's player says little: the
// rest is read only once from the HLS playlist and from the beginning of a segment (probe.js), and
// what is not known is written as "not available". Never addresses: they can contain passwords.
'use strict';
{
  const NA = T('not available', 'non disponibile'), ENOUGH = 700000;
  let open = false, timer = null, seen = -1, facts = {}, vpn = null, before = null;

  const video = () => $('stage').querySelector('video');
  const speakers = (n) => ({ 1: 'mono', 2: 'stereo', 6: '5.1', 8: '7.1' }[n] || n + T(' channels', ' canali'));
  const rate = (bps) => (bps >= 1e6 ? (bps / 1e6).toFixed(1).replace('.', T('.', ',')) + ' Mbit/s' : Math.round(bps / 1000) + ' kbit/s');
  // "und", "root" and the like mean that the stream does not say it.
  const known = (code) => /^[a-z]{2,3}(-|$)/i.test(code || '') && !/^(und|mis|mul|zxx|q(?!aa)[a-t][a-z])(-|$)/i.test(code);
  // `qaa` is the original audio in DVB broadcasts (ETSI EN 300 468).
  const language = (code) => { if (/^qaa(-|$)/i.test(code)) return T('original language', 'lingua originale'); try { return new Intl.DisplayNames([T('en', 'it')], { type: 'language' }).of(code) || code; } catch (e) { return code; } };

  /// The first bytes of [url]; then it closes, without downloading the rest.
  async function start(url, enough) {
    const stopper = new AbortController(), limit = setTimeout(() => stopper.abort(), 10000);
    try {
      const r = await fetch(url, { signal: stopper.signal });
      if (!r.ok || !r.body) return null;
      const reader = r.body.getReader(), parts = [];
      let size = 0;
      while (size < enough) {
        const { done, value } = await reader.read().catch((e) => { if (size) return { done: true }; throw e; });
        if (done) break;
        parts.push(value);
        size += value.length;
      }
      const all = new Uint8Array(size);
      let n = 0;
      for (const p of parts) { all.set(p, n); n += p.length; }
      return all;
    } finally { clearTimeout(limit); stopper.abort(); }
  }

  async function playlist(url) {
    const data = await start(url, 4000000);
    return data ? probe.playlist(new TextDecoder().decode(data)) : null;
  }

  /// What the stream says. A second request is made only if it does not take up another of the
  /// provider's connections: an HLS segment, or what the server is already receiving.
  async function read(where, kind, item, keep) {
    // The whole choice, without the limit of the data saving.
    const base = new URL(where.all || where.relay, location.href).href;
    if (kind === 'hls') {
      let url = base, list = await playlist(url);
      if (list && list.segments.length) keep({ choices: 1 });
      if (list && list.variants.length) {
        const v = video(), h = v && v.videoHeight, same = list.variants.filter((x) => x.height === h);
        // Which quality the TV has chosen can only be told from the picture.
        const one = list.variants.length === 1 ? list.variants[0] : same.length === 1 ? same[0] : null;
        if (!one) { keep({ choices: list.variants.length }); return; }
        const { uri, ...known } = one;
        keep(Object.assign({ choices: list.variants.length }, known));
        url = new URL(uri, url).href;
        list = await playlist(url);
      }
      if (!list || !list.segments.length || list.encrypted) return;
      if (list.map) keep(probe.bytes(await start(new URL(list.map, url).href, 100000) || new Uint8Array(0)) || {});
      else keep(probe.bytes(await start(new URL(list.segments[list.segments.length - 1].uri, url).href, ENOUGH) || new Uint8Array(0)) || {});
    } else if (!host && !item && kind !== 'file' && kind !== 'dash') keep(probe.bytes(await start(base, ENOUGH) || new Uint8Array(0)) || {});
  }

  function look() {
    const v = video();
    if (!playing || !source || seen === attempt || !v || !v.videoWidth) return;
    const mine = seen = attempt, c = playing;
    facts = {};
    vpn = null;
    before = null;
    const keep = (more) => { if (mine !== attempt) return; for (const k of Object.keys(more)) if (more[k] !== undefined && more[k] !== '') facts[k] = more[k]; draw(); };
    read(source, source.kind, c.item, keep).catch(() => {});
    if (!c.item) {
      get('vpn?channel=' + encodeURIComponent(c.id)).then((x) => {
        const id = !x.enabled ? null : host ? source.via : x.own ? x.vpn : x.inherited, p = x.profiles.find((y) => y.id === id);
        if (mine === attempt) { vpn = id ? p ? T('yes, “', 'sì, «') + p.name + T('”', '»') : T('yes', 'sì') : T('no, normal network', 'no, rete normale'); draw(); }
      }).catch(() => {});
    }
  }

  /// Frames shown and lost, if the TV really counts them.
  function frames(v) {
    const q = v && v.getVideoPlaybackQuality && v.getVideoPlaybackQuality();
    if (!q || !q.totalVideoFrames) return {};
    const now = { at: performance.now(), n: q.totalVideoFrames }, last = before;
    if (!last || now.at - last.at > 1500) before = now;
    const fps = last && now.at - last.at > 1500 && !v.paused ? (now.n - last.n) * 1000 / (now.at - last.at) : null;
    return { fps, dropped: q.droppedVideoFrames, total: q.totalVideoFrames };
  }

  function rows() {
    const v = video(), c = playing, f = Object.assign({}, facts), counted = frames(v);
    if (engine && engine.mediaInfo) {
      const m = engine.mediaInfo, s = engine.statisticsInfo || {}, more = probe.named([m.videoCodec, m.audioCodec].filter(Boolean).join());
      Object.assign(f, Object.fromEntries(Object.entries(more).filter(([k]) => !f[k])));
      f.fps = f.fps || m.fps;
      f.channels = f.channels || m.audioChannelCount;
      f.speed = s.speed ? s.speed * 8000 : undefined;
    }
    if (engine && engine.getVariantTracks) {
      const t = engine.getVariantTracks().find((x) => x.active);
      if (t) Object.assign(f, probe.named([t.videoCodec, t.audioCodec].filter(Boolean).join()), { fps: t.frameRate, channels: t.channelsCount, languages: [t.language], declared: t.bandwidth, choices: engine.getVideoTracks().length });
    }
    const w = v && v.videoWidth, h = v && v.videoHeight;
    let ahead = null;
    if (v) for (let i = 0; i < v.buffered.length; i++) if (v.buffered.start(i) <= v.currentTime + 0.5 && v.buffered.end(i) > v.currentTime) ahead = v.buffered.end(i) - v.currentTime;
    const track = v && v.audioTracks && [...v.audioTracks].find((t) => t.enabled && known(t.language));
    const languages = track ? [track.language] : (f.languages || []).filter(known);
    const kinds = { hls: 'HLS', dash: 'DASH', ts: T('continuous MPEG-TS', 'MPEG-TS continuo'), file: 'file' };
    const all = c.variants, theirs = onService.active();
    if (theirs) {
      return [
        [T('Player', 'Lettore'), T('official player of ', 'lettore ufficiale di ') + theirs.service],
        [T('Quality', 'Qualità'), T('chosen by ', 'la sceglie ') + theirs.service],
        ['VPN', T('no, normal network', 'no, rete normale')],
        ...(all ? [[T('Version', 'Versione'), (versionOf(c) + 1) + T(' of ', ' di ') + all.length + ': ' + all[versionOf(c)].name]] : []),
      ];
    }
    return [
      [T('Resolution', 'Risoluzione'), w ? w + '×' + h + (quality(v) ? ' (' + quality(v) + ')' : '') + (f.interlaced ? T(', interlaced', ', interlacciato') : '') : NA],
      [T('Frame rate', 'Fotogrammi'), f.fps ? f.fps.toFixed(2).replace('.', T('.', ',')) + ' fps' : counted.fps ? T('about ', 'circa ') + Math.round(counted.fps) + ' fps' : NA],
      ['Video', f.video || NA],
      [T('Profile', 'Profilo'), f.profile || NA],
      ['HDR', f.hdr || (f.video ? T('not declared', 'non dichiarato') : NA)],
      ['Audio', f.audio ? f.audio + (f.channels ? ', ' + speakers(f.channels) : '') : f.channels ? speakers(f.channels) : NA],
      [T('Audio language', 'Lingua audio'), languages.length ? [...new Set(languages)].map(language).join(', ') : NA],
      ['Bitrate', f.bitrate ? rate(f.bitrate) : f.speed ? rate(f.speed) : f.declared ? rate(f.declared) + T(' (declared)', ' (dichiarato)') : NA],
      ['Buffer', ahead === null ? NA : ahead.toFixed(1).replace('.', T('.', ',')) + ' s'],
      [T('Dropped frames', 'Fotogrammi persi'), counted.total ? counted.dropped + T(' of ', ' su ') + counted.total : NA],
      [T('Stream', 'Flusso'), (kinds[source && source.kind] || NA) + (f.container === 'MP4' ? T(', MP4 segments', ', segmenti MP4') : '') + (f.choices > 1 ? ', ' + f.choices + T(' qualities', ' qualità') : '')],
      [T('Decoding', 'Decodifica'), engine ? T('web player of the TV', 'lettore web della TV') : T('player of the TV (it does not say if hardware)', 'lettore della TV (non dice se hardware)')],
      ...(saver.limit() === null || c.item ? [] : [[T('Data saving', 'Risparmio dati'), saver.name() + (f.choices > 1 ? '' : f.choices === 1 || ['ts', 'flv'].includes(source && source.kind) ? T(': this channel has only one quality', ': questo canale ha una sola qualità') : '')]]),
      ['VPN', vpn || NA],
      ...(all ? [[T('Version', 'Versione'), (versionOf(c) + 1) + T(' of ', ' di ') + all.length + ': ' + all[versionOf(c)].name]] : []),
    ];
  }

  function draw() {
    $('info').hidden = !open || view !== 'watch' || !playing;
    if ($('info').hidden) return;
    look();
    $('info-name').textContent = playing.name;
    const list = rows(), box = $('info-rows');
    while (box.children.length > list.length * 2) box.lastChild.remove();
    while (box.children.length < list.length * 2) box.append(element('dt'), element('dd'));
    // Only what changes is touched: on slow TVs every redraw counts.
    list.forEach(([name, value], i) => {
      const [a, b] = [box.children[i * 2], box.children[i * 2 + 1]];
      if (a.textContent !== name) a.textContent = name;
      if (b.textContent !== value) { b.textContent = value; b.className = value === NA ? 'none' : ''; }
    });
  }

  info = {
    toggle(want) {
      open = want === undefined ? !open : want;
      clearInterval(timer);
      if (open) timer = setInterval(draw, 2000);
      draw();
    },
    isOpen: () => open,
    playlist,
    speakers,
    /// Name of a language, '' if the stream does not say it.
    language: (code) => (known(code) ? language(code) : ''),
    draw,
  };
  $('info').addEventListener('click', () => info.toggle(false));
}
