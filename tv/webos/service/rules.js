// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Regole automatiche di una lista: si riapplicano a ogni aggiornamento, sopra
// la lista originale. Stesso comportamento di source_rules.dart in library_core.
'use strict';
const { UserError } = require('./http');

const ACTIONS = ['hideGroup', 'hideChannel', 'renameGroup', 'moveChannel'], MODES = ['contains', 'equals', 'regex'];
const onGroup = (r) => r.action === 'hideGroup' || r.action === 'renameGroup';

/** Il confronto di una regola, o `null` se il suo testo non va. */
function tester(r) {
  const p = r.pattern.toLowerCase().trim();
  if (!p) return null;
  if (r.mode === 'contains') return (t) => t.toLowerCase().trim().includes(p);
  if (r.mode === 'equals') return (t) => t.toLowerCase().trim() === p;
  try { const x = new RegExp(r.pattern, 'i'); return (t) => x.test(t); } catch (e) { return null; }
}

/** Tiene solo le regole riconosciute; `strict` rifiuta le altre invece di toglierle. */
function cleanRules(raw, strict) {
  const out = [];
  for (const r of (Array.isArray(raw) ? raw : []).slice(0, 200)) {
    const rule = r && typeof r === 'object' && ACTIONS.includes(r.action) && typeof r.pattern === 'string'
      ? { action: r.action, pattern: r.pattern.slice(0, 500), mode: MODES.includes(r.mode) ? r.mode : 'contains' } : null;
    if (!rule || !tester(rule)) { if (strict) throw new UserError('Il testo della regola non è valido'); continue; }
    if (typeof r.target === 'string' && r.target.trim()) rule.target = r.target.trim().slice(0, 200);
    if (r.enabled === false) rule.enabled = false;
    out.push(rule);
  }
  return out;
}

/**
 * Le voci che restano, col gruppo dato dalle regole: ognuna vede il gruppo
 * lasciato da quelle prima. Il gruppo della lista resta in `own`.
 */
function applyRules(entries, rules) {
  const ready = (rules || []).filter((r) => r.enabled !== false).map((r) => [r, tester(r)]).filter((x) => x[1]);
  return entries.filter((e) => {
    e.group = e.own;
    for (const [r, matches] of ready) {
      if (!matches(onGroup(r) ? e.group : e.name)) continue;
      if (r.action === 'hideGroup' || r.action === 'hideChannel') return false;
      e.group = r.target || '';
    }
    return true;
  });
}

module.exports = { cleanRules, applyRules };
