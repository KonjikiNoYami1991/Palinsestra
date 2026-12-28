// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Segni che alcune liste aggiungono al nome di un canale, come Ⓖ o
// [Geo-blocked] per quelli bloccati per Paese. Stesse regole di NameMarks in
// library_core (il segno può essere attaccato alla parola prima): una G normale non si tocca mai.
'use strict';
const CIRCLED = '[\\u24b6-\\u24e9\\u{1f110}-\\u{1f12b}\\u{1f130}-\\u{1f149}\\u{1f150}-\\u{1f169}\\u{1f170}-\\u{1f189}]';
const symbols = () => new RegExp(CIRCLED + '+(?=\\s|$)', 'gu');
const SYMBOL = new RegExp(symbols().source, 'u'), ALL = symbols();
const GEO_SYMBOL = new RegExp(CIRCLED + '*[\\u24bc\\u24d6\\u{1f116}\\u{1f136}\\u{1f156}\\u{1f176}]' + CIRCLED + '*(?=\\s|$)', 'u');
const GEO_WORDS = /[[(]\s*geo[\s-]*(blocked|block|restricted|locked|bloccato)?\s*[\])]|(?<=\s)geo[\s-]?(blocked|restricted|bloccato)\s*$/i;

const geoBlocked = (name) => GEO_SYMBOL.test(name) || GEO_WORDS.test(name);

/** Il nome da mostrare: `Rai 1 Ⓖ` → `Rai 1`. */
function clean(name) {
  if (!SYMBOL.test(name) && !GEO_WORDS.test(name)) return name;
  return name.replace(new RegExp(GEO_WORDS.source, 'gi'), ' ').replace(ALL, ' ').replace(/\s+/g, ' ').trim() || name;
}

/** Il nome per i confronti: via anche `[Not 24/7]`, che a chi guarda serve. */
const bare = (name) => clean(name.replace(/\[\s*not 24\/7\s*\]/gi, ' '));

module.exports = { geoBlocked, clean, bare };
