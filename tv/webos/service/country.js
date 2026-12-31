// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Which country a channel and a VPN are from. Same rules as
// packages/library_core/lib/src/country.dart.
'use strict';
const { T } = require('./lang');

const NAMES = {
  al: 'albania', at: 'austria|austria|osterreich', au: 'australia', ba: 'bosnia', be: 'belgio|belgium|belgique', bg: 'bulgaria',
  br: 'brasile|brazil|brasil', ca: 'canada', ch: 'svizzera|switzerland|schweiz|suisse', cy: 'cipro|cyprus', cz: 'cechia|czechia|czech',
  de: 'germania|germany|deutschland', dk: 'danimarca|denmark|danmark', ee: 'estonia', es: 'spagna|spain|espana', fi: 'finlandia|finland|suomi',
  fr: 'francia|france', gb: 'regno unito|united kingdom|england|inghilterra', gr: 'grecia|greece', hr: 'croazia|croatia|hrvatska',
  hu: 'ungheria|hungary', ie: 'irlanda|ireland', il: 'israele|israel', in: 'india', is: 'islanda|iceland', it: 'italia|italy', jp: 'giappone|japan',
  lt: 'lituania|lithuania', lu: 'lussemburgo|luxembourg', lv: 'lettonia|latvia', md: 'moldavia|moldova', mt: 'malta', mx: 'messico|mexico',
  nl: 'paesi bassi|netherlands|olanda|nederland', no: 'norvegia|norway|norge', pl: 'polonia|poland|polska', pt: 'portogallo|portugal', ro: 'romania',
  rs: 'serbia', ru: 'russia', se: 'svezia|sweden|sverige', si: 'slovenia', sk: 'slovacchia|slovakia', sm: 'san marino', tr: 'turchia|turkey|turkiye',
  ua: 'ucraina|ukraine', us: 'stati uniti|united states|usa',
};
/** Codes that in links are almost never the country (`.is`, `.in`…). */
const DOUBTFUL = ['in', 'is', 'md', 'sm'];

function code(text) {
  const t = String(text || '').trim().toLowerCase(), c = t === 'uk' ? 'gb' : t;
  return Object.prototype.hasOwnProperty.call(NAMES, c) ? c : '';
}

/** Countries named in full in `text`. */
function named(text) {
  const plain = ' ' + String(text || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^a-z0-9]+/g, ' ') + ' ';
  return Object.keys(NAMES).filter((c) => NAMES[c].split('|').some((n) => plain.includes(' ' + n + ' ')));
}

const countryName = (c) => (NAMES[c] || c.toUpperCase()).split('|').slice(0, 2).reduce((it, en) => T(en, it)).replace(/(^| )[a-z]/g, (l) => l.toUpperCase());

/** Countries of a channel, from the list's clues; empty if unknown. */
function countriesOf(entry) {
  const declared = String(entry.country || '').split(/[\s;,/|]+/).map(code).filter(Boolean);
  if (declared.length) return declared;
  const id = (entry.tvgId || '').split('@')[0];
  if (id.includes('.') && code(id.split('.').pop())) return [code(id.split('.').pop())];
  const prefix = /^[^\w]*([A-Za-z]{2})\s*[:|\]]/.exec(entry.name);
  if (prefix && code(prefix[1])) return [code(prefix[1])];
  for (const text of [entry.group, entry.name]) { const found = named(text); if (found.length === 1) return found; }
  let host = '';
  try { host = new URL(entry.url).hostname; } catch (e) { /* unknown */ }
  const c = /[a-z]/.test(host) ? code(host.split('.').pop()) : '';
  return c && !DOUBTFUL.includes(c) ? [c] : [];
}

/** Country of a VPN, from its server or name: it is a guess. */
function countryOfVpn(name, endpoint) {
  for (const text of [endpoint, name]) {
    const m = /^([a-z]{2})(?=\d|[-_. ]|$)/i.exec(String(text || '').trim());
    if (m && code(m[1])) return code(m[1]);
  }
  const found = named(name + ' ' + endpoint);
  return found.length === 1 ? found[0] : '';
}

module.exports = { named, code, countriesOf, countryOfVpn, countryName };
