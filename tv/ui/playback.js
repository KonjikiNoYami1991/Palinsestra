// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Audio track, subtitles and sleep timer, for channels and films. Tracks are only those the player
// really lists: the TV's own (`audioTracks`, the way LG documents, and `textTracks`) or the page's
// for DASH and protected channels. The picture's format is not here: LG gives apps no way to
// change it, only the TV's own settings can.
'use strict';
{
  const KEPT = 'palinsestra-tv-tracks', MINUTE = 60000;

  // -------------------------------------------------------------- tracks

  const video = () => $('stage').querySelector('video');
  /// What tells a track apart: two without language and label differ only by their position.
  const identity = (t, list) => {
    const say = (x) => (x.language || '') + '|' + (x.label || ''), alike = list.filter((x) => say(x) === say(t)).indexOf(t);
    return say(t) + (alike ? '|' + alike : '');
  };
  // The TV often does not say a track's language: the HLS playlist does.
  let declared = { of: -1, sounds: [] };
  /// { audio, text }: lists of { id, name, active, select }.
  function tracks() {
    const v = video(), own = engine && engine.tracks ? engine.tracks() : null;
    if (!v || (engine && !own)) return { audio: [], text: [] };
    const audio = own ? own.audio : [...(v.audioTracks || [])], text = own ? own.text : [...(v.textTracks || [])].filter((t) => ['subtitles', 'captions', 'forced'].includes(t.kind));
    const sounds = declared.of === attempt && !own ? probe.matched(audio, declared.sounds) : [];
    return {
      audio: named(audio, T('Track ', 'Traccia '), (t) => (t.channelsCount > 2 ? info.speakers(t.channelsCount) : ''), sounds).map(({ t, name }) => ({
        id: identity(t, audio), name, language: t.language, active: own ? t.active : t.enabled, select: () => (own ? own.selectAudio(t) : audio.forEach((x) => { x.enabled = x === t; })),
      })),
      text: named(text, T('Subtitles ', 'Sottotitoli '), (t) => (/caption/.test(t.kind) ? T('for the hard of hearing', 'per non udenti') : ''), []).map(({ t, name }) => ({
        id: identity(t, text), name, language: t.language, active: own ? t.active : t.mode === 'showing', select: () => (own ? own.selectText(t) : text.forEach((x) => { x.mode = x === t ? 'showing' : 'disabled'; })),
      })),
      noText: () => (own ? own.selectText(null) : text.forEach((x) => { x.mode = 'disabled'; })),
    };
  }
  /// Names that can be told apart: language, the stream's label and, if they are still the same, a number.
  function named(list, generic, more, sounds) {
    const names = list.map((t, i) => {
      const s = sounds[i] || {}, code = info.language(t.language) ? t.language : s.LANGUAGE, language = /^qaa/i.test(code) && s.NAME ? '' : info.language(code);
      let label = (s.NAME || t.label || '').trim();
      if (/describes-video/.test(s.CHARACTERISTICS || '') && !/descri/i.test(label)) label = [label, T('audio description', 'audiodescrizione')].filter(Boolean).join(' · ');
      return capital([language || (label ? '' : generic + (i + 1)), label && label.toLowerCase() !== language.toLowerCase() && label !== t.language ? label : '', more(t)].filter(Boolean).join(' · '));
    });
    return list.map((t, i) => ({ t, name: names.indexOf(names[i]) === names.lastIndexOf(names[i]) ? names[i] : names[i] + ' (' + (names.slice(0, i).filter((n) => n === names[i]).length + 1) + ')' }));
  }

  /// The names the playlist gives, when the TV does not say which track is which: whoever listens can tell.
  function unsure() {
    const v = video(), list = declared.of === attempt && v && !engine ? [...(v.audioTracks || [])] : [];
    if (!list.length || !declared.sounds.length) return '';
    const sure = probe.matched(list, declared.sounds);
    if (list.every((t, i) => sure[i] || info.language(t.language))) return '';
    return T('the channel has: ', 'il canale ha: ') + [...new Set(declared.sounds.map((x) => x.NAME || info.language(x.LANGUAGE)).filter(Boolean))].join(', ');
  }

  // The choice holds for that channel, and comes back when it is reopened.
  const kept = () => { try { return JSON.parse(store.get(KEPT)) || {}; } catch (e) { return {}; } };
  function remember(what, id) {
    if (playing.item) { playing.tracks = Object.assign({}, playing.tracks, { [what]: id }); return; }
    const all = kept(), mine = Object.assign({}, all[playing.id], { [what]: id });
    delete all[playing.id];
    store.set(KEPT, JSON.stringify(Object.fromEntries(Object.entries(all).slice(-199).concat([[playing.id, mine]]))));
  }
  let restored = -1;
  /// The video has started: back to the tracks chosen last time, if they are still there.
  function restore() {
    if (restored === attempt || !playing) return;
    restored = attempt;
    const want = playing.item ? playing.tracks : kept()[playing.id];
    if (!want) return;
    const now = tracks();
    for (const what of ['audio', 'text']) {
      if (want[what] === undefined) continue;
      if (want[what] === null) { if (now.text.some((t) => t.active)) now.noText(); continue; }
      const found = now[what].find((t) => t.id === want[what]) || now[what].find((t) => t.language && t.language === want[what].split('|')[0]);
      if (found && !found.active) found.select();
    }
  }

  /// Reads the playlist again, only when a name is missing.
  async function ask(shown) {
    if (declared.of === attempt || engine || !source || source.kind !== 'hls' || [...(video().audioTracks || [])].every((t) => info.language(t.language))) return;
    const mine = attempt;
    declared = { of: mine, sounds: [] };
    const list = await info.playlist(new URL(source.relay, location.href).href).catch(() => null);
    if (mine === attempt && list) { declared.sounds = list.sounds; redraw(shown); }
  }

  function pick() {
    if (!playing) return;
    if (onService.active()) { say(T('Audio and subtitles here are those of the official player.', 'Qui audio e sottotitoli sono quelli del lettore ufficiale.')); return; }
    const mine = attempt, now = tracks();
    if (now.audio.length < 2 && !now.text.length) {
      say(video() && !video().videoWidth ? T('The video has not started yet.', 'Il video non è ancora partito.') : T('The TV finds no other audio tracks or subtitles in this channel.', 'In questo canale la TV non trova altre tracce audio né sottotitoli.'));
      return;
    }
    const rows = () => {
      const t = tracks();
      return [
        ...t.audio.map((x) => ({ x, what: 'audio', name: '♪\u00a0' + x.name })),
        ...(t.text.length ? [{ x: { id: null, active: !t.text.some((y) => y.active), select: t.noText }, what: 'text', name: T('Subtitles off', 'Sottotitoli spenti') }] : []),
        ...t.text.map((x) => ({ x, what: 'text', name: T('Subtitles: ', 'Sottotitoli: ') + x.name })),
      ];
    };
    const p = {
      over: true,
      title: T('Audio and subtitles', 'Audio e sottotitoli'),
      get note() { return [playing && playing.name, mine === attempt && unsure()].filter(Boolean).join(' · '); },
      empty: T('The channel has stopped: go back to the video.', 'Il canale si è fermato: torna al video.'),
      count: () => (mine === attempt ? rows().length : 0),
      row: (i) => { const r = rows()[i]; return r && { key: r.what + i, name: r.name, right: r.x.active ? '✓' : '' }; },
      open(i) {
        const r = rows()[i];
        if (r.x.active) return;
        r.x.select();
        remember(r.what, r.x.id);
        redraw(p);
        // Some TVs accept the request and change nothing: better to say so.
        setTimeout(() => {
          if (mine !== attempt) return;
          redraw(p);
          const after = rows()[i];
          if (after && after.x.id === r.x.id && !after.x.active) say(T('The TV did not change the track.', 'La TV non ha cambiato traccia.'), true);
        }, 1500);
      },
      hints: () => T('OK choose · Back to the video', 'OK scegli · Indietro al video'),
    };
    openPanel(p);
    ask(p);
  }

  // --------------------------------------------------------- sleep timer

  let end = 0, warned = false, asking = null;
  const minutes = () => (end ? Math.max(1, Math.ceil((end - Date.now()) / MINUTE)) : 0);
  function set(n) {
    end = n ? Date.now() + n * MINUTE : 0;
    warned = false;
    say(n ? T('The video stops at ', 'Il video si ferma alle ') + hour(end) + '.' : T('Timer cancelled.', 'Timer annullato.'));
    drawBar();
  }
  function timer() {
    const now = playing && !playing.item && (programmes.get(playing.id) || {}).now, left = now ? (Date.parse(now.stop) - Date.now()) / MINUTE : 0;
    choose(T('Sleep timer', 'Timer di spegnimento'),
      (end ? T('The video stops at ', 'Il video si ferma alle ') + hour(end) + '.\n' : '') + T('At the end the video stops and the screen goes black. The TV stays on: apps cannot turn it off. To turn it off too, use the timer in the TV\'s settings.', 'Alla fine il video si ferma e lo schermo diventa nero. La TV resta accesa: le app non possono spegnerla. Per spegnere anche lei c\'è il timer nelle impostazioni della TV.'), [
        ...(end ? [[T('Cancel the timer', 'Annulla il timer'), () => set(0)]] : []),
        ...(left > 1 ? [[T('At the end of the programme (', 'A fine programma (') + hour(now.stop) + ')', () => set(left)]] : []),
        ...[15, 30, 60, 90, 120].map((n) => [T('In ', 'Tra ') + n + T(' minutes', ' minuti'), () => set(n)]),
      ], 0);
  }
  /// Over: nothing plays any more, and nothing is lit.
  function sleep() {
    end = 0;
    if (asking && asking === choice) closeChoice();
    asking = null;
    if (!playing || document.hidden) return;
    stop();
    say('');
    while (view === 'panel') closePanel();
    show('browse');
    $('asleep').hidden = false;
  }
  function wake() {
    if ($('asleep').hidden) return false;
    $('asleep').hidden = true;
    render();
    return true;
  }
  setInterval(() => {
    if (!end) return;
    const left = end - Date.now();
    if (left <= 0) { sleep(); return; }
    if (left > MINUTE || warned || document.hidden || !playing) return;
    warned = true;
    // Not on top of another question, nor of who is typing.
    if (extra.occupied()) { say(T('In a minute the video stops.', 'Tra un minuto il video si ferma.'), false); return; }
    choose(T('In a minute the video stops', 'Tra un minuto il video si ferma'), T('It is the sleep timer.', 'È il timer di spegnimento.'), [[T('Snooze 15 min', 'Rimanda di 15 min'), () => set(15)], [T('Cancel the timer', 'Annulla il timer'), () => set(0)], [T('All right', 'Va bene'), null]], 2);
    asking = choice;
  }, 1000);
  $('asleep').addEventListener('click', wake);

  playback = { pick, restore, timer, minutes, wake };
}
