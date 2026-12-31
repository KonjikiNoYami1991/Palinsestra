// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Texts in English and Italian: every request is answered in the language of whoever makes it.
'use strict';
const hooks = require('async_hooks');

// Not in the oldest Node versions: there the language of the last request counts.
const asking = hooks.AsyncLocalStorage ? new hooks.AsyncLocalStorage() : null;
let last = /^it/i.test(process.env.PALINSESTRA_LANG || process.env.LANG || '') ? 'it' : 'en';

const T = (en, it) => (((asking && asking.getStore()) || last) === 'it' ? it : en);

/** Runs `body` in the language of the `Accept-Language` header. */
function inLanguageOf(req, body) {
  const wanted = req.headers['accept-language'];
  if (!wanted) return body();
  const lang = /^\s*it\b/i.test(wanted) ? 'it' : 'en';
  // What happens outside the requests (automatic updates) speaks like whoever asked last.
  last = lang;
  return asking ? asking.run(lang, body) : body();
}

module.exports = { T, inLanguageOf };
