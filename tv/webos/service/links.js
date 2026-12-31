// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
'use strict';

// Like `coverLink` in packages/library_core/lib/src/redact.dart, with which it shares the examples
// (test/cover_links.json): the two must be changed together.
const KEYS = new Set(['user', 'username', 'usr', 'login', 'pass', 'password', 'pwd', 'token', 'auth', 'key', 'apikey', 'api_key', 'access_token', 'secret', 'sig', 'signature']);
const NAME = /token|pass|auth|secret|cookie|sign|api_?key|key-pair|hdn|hmac|hash|md5|policy|credential|session|ticket|^(?:sid|st|[kpstu])$/i;
const SIGNED = /^eyJ|hmac|hdn|(?:^|[~;])(?:exp|\w*token)(?:=|%3d)/i;
const UUID = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
// `live` also appears in CDN paths: there it only counts with the number at the end.
const XTREAM = /^((?:\/[^/]+)*?\/(?:movie|series|timeshift)|\/live)\/[^/]+\/[^/]+(?=\/)|^((?:\/[^/]+)*?\/live)\/[^/]+\/[^/]+(?=\/\d+(?:\.\w+)?$)/i;
const SHORT = /^\/[^/]+\/[^/]+(?=\/\d+(?:\.\w+)?$)/;

/** Does it look like an access code, whatever its name? */
function looksSecret(v) {
  if (SIGNED.test(v) || UUID.test(v)) return true;
  if (!/^[\w+=%.~/-]+$/.test(v)) return false;
  return (v.match(/[A-Za-z0-9]{16,}/g) || []).some((r) => /[0-9]/.test(r) && /[A-Za-z]/.test(r))
    || (v.length >= 24 && /[0-9]/.test(v) && /[a-z]/.test(v) && /[A-Z]/.test(v));
}

/** Link to show, with user, password and token covered: in the parameters, in
 * the path (Xtream Codes, signed CDN links) and in the headers after `|`. */
function coverLink(url) {
  const text = url.trim().replace(/^([a-z][a-z0-9+.-]*:\/\/)[^/?#|]+@/i, '$1***@');
  const parts = /^([a-z][a-z0-9+.-]*:\/\/[^/?#|]*)([^?#|]*)/i.exec(text) || ['', '', ''];
  const path = parts[2].replace(XTREAM, (all, a, b) => (a || b) + '/***/***').replace(SHORT, '/***/***')
    .split('/').map((s) => (looksSecret(s) ? '***' : s)).join('/');
  return parts[1] + path + text.slice(parts[0].length).replace(/([?&|;#])([^=&|?#;]+)(?:=([^&|#]*))?/g, (all, start, name, value) => {
    if (value === undefined) return looksSecret(name) ? start + '***' : all;
    return KEYS.has(name.toLowerCase()) || NAME.test(name) || looksSecret(value) ? start + name + '=***' : all;
  });
}

// Like `stripCredentials` in packages/library_core/lib/src/raw.dart (examples in
// test/strip_links.json), for exported lists. It only touches what is certainly a login: a public
// link covered by mistake would no longer work.
const SECRET = /token|pass|auth|secret|cookie|sign|api_?key|credential|policy|hdn|^(?:user|usr|username|login|pwd|key|sig)$/i;
const ACCOUNT = /^((?:\/[^/]+)*?\/(?:movie|series|timeshift))\/[^/]+\/[^/]+(?=\/)|^((?:\/[^/]+)*?\/live)\/[^/]+\/[^/]+(?=\/\d+(?:\.\w+)?(?:\/|$))/i;

/** `url` without users, passwords and tokens; with the path as it is if `path` is false
(logos). */
function stripCredentials(url, path = true) {
  let out = /^(?:udp|rtp):\/\/@/.test(url) ? url : url.replace(/(:\/\/)[^/?#|]+@/, '$1');
  if (path) {
    out = out.replace(/^([^?#|]*?:\/\/[^/?#|]*)([^?#|]*)/, (all, host, way) => {
      const fixed = way.replace(ACCOUNT, (x, a, b) => (a || b) + '/xxx/xxx');
      return host + (fixed === way ? way.replace(SHORT, '/xxx/xxx') : fixed);
    });
  }
  return out.replace(/([?&|#;])([^=&?|#;]+)=([^&|#]*)/g, (all, start, name) => (SECRET.test(name) ? start + name + '=xxx' : all));
}

module.exports = { coverLink, stripCredentials };
