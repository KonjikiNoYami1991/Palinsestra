// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Data saving, for slow or metered lines: how good the picture may be at most. In the app the
// choice stays with the internal service, which the phone's page can reach too; with a server it
// belongs to this TV only.
'use strict';
{
  const KEPT = 'palinsestra-saver', CHOICES = [null, 720, 480, 0];
  const clean = (x) => (CHOICES.includes(x) ? x : null);
  const names = { 720: T('Up to 720p', 'Fino a 720p'), 480: T('Up to 480p', 'Fino a 480p'), 0: T('The lightest quality', 'La qualità più leggera') };

  /// Height promised by a name (“Uno 4K”, “Due FHD”), `null` if it says nothing. Same cases as
  /// `declaredHeight` in library_core: packages/library_core/test/declared_heights.json.
  const MARKS = { lq: 360, sd: 480, '480p': 480, '576p': 576, '576i': 576, hd: 720, '720p': 720, '720i': 720, fhd: 1080, '1080p': 1080, '1080i': 1080, '1080': 1080, '720': 720, qhd: 1440, '2k': 1440, '1440p': 1440, uhd: 2160, '4k': 2160, '2160p': 2160, '8k': 4320 };
  function declared(name) {
    const words = String(name).normalize('NFKD').toLowerCase().split(/[^a-z0-9]+/);
    let found = null;
    words.forEach((w, i) => {
      const own = w === 'hd' && words[i - 1] === 'full' ? 1080 : w === 'hd' && words[i - 1] === 'ultra' ? 2160 : Object.prototype.hasOwnProperty.call(MARKS, w) ? MARKS[w] : null;
      if (own) found = Math.max(found || 0, own);
    });
    return found;
  }

  /// Which version of a channel opens by itself: within the limit the best one, otherwise the
  /// lightest, never one heavier than the first. Without a mark in the name it is usually the SD one.
  function lightest(all, max) {
    const level = (v) => declared(v.name) || 600, top = level(all[0]);
    const able = all.map((v, i) => [i, level(v), v]).filter(([i, h, v]) => !i || (h < top && v.safe && all[0].safe && (!v.geo || all[0].geo) && (!v.drm || v.drm === all[0].drm || all[0].drm === 'yes')));
    const within = able.filter(([, h]) => max && h <= max);
    return (within.length ? within.reduce((a, b) => (b[1] > a[1] ? b : a)) : able.reduce((a, b) => (b[1] < a[1] ? b : a)))[0];
  }

  const limit = () => { if (host) return clean(host.saver()); try { return clean(JSON.parse(store.get(KEPT))); } catch (e) { return null; } };
  const name = () => { const max = limit(); return max === null ? T('Off', 'Spento') : names[max]; };

  /// The channel being watched starts again with the new quality.
  function restart() {
    if (!playing || playing.item) return;
    detour = null;
    tried = new Set();
    failures = 0;
    open(playing);
    drawBar();
  }

  /// [done] when the choice is made, or given up.
  function choice(done) {
    const now = limit();
    const pick = (max) => async () => {
      if (max === limit()) { if (done) done(); return; }
      if (host) {
        // The change comes back from the service, and the channel restarts there: see `onchange`.
        try { await host.manage('saver', { max }); } catch (e) { say(e.status ? e.message : T('Not changed: try again.', 'Non cambiato: riprova.'), true); return; }
      } else { store.set(KEPT, max === null ? null : JSON.stringify(max)); restart(); }
      say(T('Data saving: ', 'Risparmio dati: ') + name() + '.');
      if (done) done();
    };
    choose(T('Data saving', 'Risparmio dati'), T('For slow or metered lines: channels with several qualities stop at the one you choose, and among the versions of a channel the lighter one opens.\nA channel with only one quality cannot be made lighter. Recordings keep the best quality.', 'Per le linee lente o a consumo: i canali con più qualità si fermano a quella che scegli, e fra le versioni di un canale si apre la più leggera.\nUn canale con una sola qualità non si può alleggerire. Le registrazioni restano alla qualità migliore.')
      + (host ? T('\nLists and guides update by themselves once a day at most.', '\nListe e guide si aggiornano da sole una volta al giorno al massimo.') : T('\nWhat the TV receives from the server gets lighter; the server keeps updating its lists and guides.', '\nSi alleggerisce ciò che la TV riceve dal server; liste e guide il server continua ad aggiornarle.')),
    CHOICES.map((max) => [(max === now ? '✓\u00a0' : '') + (max === null ? T('Off: the best quality', 'Spento: la qualità migliore') : names[max]), pick(max)]), CHOICES.indexOf(now));
  }

  saver = { limit, name, choice, restart, declared, lightest };
}
