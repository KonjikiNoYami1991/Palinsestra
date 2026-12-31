// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Automatic rules of a list: they are reapplied at every update, on top of the original list. Same
// behaviour as source_rules.dart in library_core.
'use strict';
const { T } = require('./lang');
const { UserError } = require('./http');

const ACTIONS = ['hideGroup', 'hideChannel', 'renameGroup', 'moveChannel'], MODES = ['contains', 'equals', 'regex'];
const onGroup = (r) => r.action === 'hideGroup' || r.action === 'renameGroup';

/** The comparison of a rule, or `null` if its text is no good. */
function tester(r) {
  const p = r.pattern.toLowerCase().trim();
  if (!p) return null;
  if (r.mode === 'contains') return (t) => t.toLowerCase().trim().includes(p);
  if (r.mode === 'equals') return (t) => t.toLowerCase().trim() === p;
  try { const x = new RegExp(r.pattern, 'i'); return (t) => x.test(t); } catch (e) { return null; }
}

/** Keeps only the known rules; `strict` refuses the others instead of removing them. */
function cleanRules(raw, strict) {
  const out = [];
  for (const r of (Array.isArray(raw) ? raw : []).slice(0, 200)) {
    const rule = r && typeof r === 'object' && ACTIONS.includes(r.action) && typeof r.pattern === 'string'
      ? { action: r.action, pattern: r.pattern.slice(0, 500), mode: MODES.includes(r.mode) ? r.mode : 'contains' } : null;
    if (!rule || !tester(rule)) { if (strict) throw new UserError(T('The text of the rule is not valid', 'Il testo della regola non è valido')); continue; }
    if (typeof r.target === 'string' && r.target.trim()) rule.target = r.target.trim().slice(0, 200);
    if (r.enabled === false) rule.enabled = false;
    out.push(rule);
  }
  return out;
}

/**
 * The entries that stay, with the group given by the rules: each sees the group
 * left by the previous ones. The list's own group stays in `own`.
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
