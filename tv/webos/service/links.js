// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
'use strict';

// Come `coverLink` di packages/library_core/lib/src/redact.dart, con cui
// condivide gli esempi (test/cover_links.json): le due vanno cambiate insieme.
const KEYS = new Set(['user', 'username', 'usr', 'login', 'pass', 'password', 'pwd', 'token', 'auth', 'key', 'apikey', 'api_key', 'access_token', 'secret', 'sig', 'signature']);
const NAME = /token|pass|auth|secret|cookie|sign|api_?key|key-pair|hdn|hmac|hash|md5|policy|credential|session|ticket|^(?:sid|st|[kpstu])$/i;
const SIGNED = /^eyJ|hmac|hdn|(?:^|[~;])(?:exp|\w*token)(?:=|%3d)/i;
const UUID = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
// `live` compare anche nei percorsi dei CDN: lì vale solo col numero in fondo.
const XTREAM = /^((?:\/[^/]+)*?\/(?:movie|series|timeshift)|\/live)\/[^/]+\/[^/]+(?=\/)|^((?:\/[^/]+)*?\/live)\/[^/]+\/[^/]+(?=\/\d+(?:\.\w+)?$)/i;
const SHORT = /^\/[^/]+\/[^/]+(?=\/\d+(?:\.\w+)?$)/;

/** Ha l'aria di un codice d'accesso, qualunque sia il suo nome? */
function looksSecret(v) {
  if (SIGNED.test(v) || UUID.test(v)) return true;
  if (!/^[\w+=%.~/-]+$/.test(v)) return false;
  return (v.match(/[A-Za-z0-9]{16,}/g) || []).some((r) => /[0-9]/.test(r) && /[A-Za-z]/.test(r))
    || (v.length >= 24 && /[0-9]/.test(v) && /[a-z]/.test(v) && /[A-Z]/.test(v));
}

/** Link da mostrare, con utente, password e token coperti: nei parametri, nel
 * percorso (Xtream Codes, link firmati dei CDN) e nelle intestazioni dopo `|`. */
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

module.exports = { coverLink };
