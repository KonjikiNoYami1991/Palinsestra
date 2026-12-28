// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Parametri della query che di solito contengono segreti (Xtream Codes e
/// simili usano `username`/`password` nell'URL).
const secretQueryKeys = <String>{
  'user', 'username', 'usr', 'login', 'pass', 'password', 'pwd', //
  'token', 'auth', 'key', 'apikey', 'api_key', 'access_token', 'secret',
  'sig', 'signature',
};

/// Vero se [url] contiene credenziali: `utente:password@host` o parametri
/// della query con nomi da segreto.
bool urlHasCredentials(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return false;
  return u.userInfo.isNotEmpty ||
      u.queryParametersAll.keys.any(
        (k) => secretQueryKeys.contains(k.toLowerCase()),
      );
}

/// Versione di [url] sicura per log, messaggi d'errore e interfaccia:
/// credenziali nell'host e valori dei parametri segreti sostituiti da `***`.
/// Il percorso resta intatto (Xtream mette le credenziali anche nel percorso
/// `/live/utente/password/…`: per quello serve il contesto della sorgente).
String redactUrl(String url) {
  final u = Uri.tryParse(url);
  if (u == null || !u.hasScheme) return url;
  var out = u;
  if (u.userInfo.isNotEmpty) out = out.replace(userInfo: '***');
  if (u.hasQuery) {
    final parts = u.query.split('&').map((p) {
      final eq = p.indexOf('=');
      if (eq < 0) return p;
      final key = Uri.decodeQueryComponent(p.substring(0, eq)).toLowerCase();
      return secretQueryKeys.contains(key) ? '${p.substring(0, eq)}=***' : p;
    });
    out = out.replace(query: parts.join('&'));
  }
  return out.toString();
}

final _userInfo = RegExp(
  r'^([a-z][a-z0-9+.\-]*://)[^/?#|]+@',
  caseSensitive: false,
);

/// Indirizzo, percorso e tutto ciò che segue (`?`, `#` e le intestazioni `|`).
final _parts = RegExp(
  r'^([a-z][a-z0-9+.\-]*://[^/?#|]*)([^?#|]*)',
  caseSensitive: false,
);
final _parameter = RegExp(r'([?&|;#])([^=&|?#;]+)(?:=([^&|#]*))?');
final _secretName = RegExp(
  'token|pass|auth|secret|cookie|sign|api_?key|key-pair|hdn|hmac|hash|md5'
  '|policy|credential|session|ticket|^(?:sid|st|[kpstu])\$',
  caseSensitive: false,
);

/// `live` compare anche nei percorsi dei CDN (`/hls/live/2032780/rai1/…`): lì
/// vale solo se in fondo c'è il numero di un canale.
final _xtreamPath = RegExp(
  r'^((?:/[^/]+)*?/(?:movie|series|timeshift)|/live)/[^/]+/[^/]+(?=/)'
  r'|^((?:/[^/]+)*?/live)/[^/]+/[^/]+(?=/\d+(?:\.\w+)?$)',
  caseSensitive: false,
);
final _xtreamShort = RegExp(r'^/[^/]+/[^/]+(?=/\d+(?:\.\w+)?$)');

final _signed = RegExp(
  r'^eyJ|hmac|hdn|(?:^|[~;])(?:exp|\w*token)(?:=|%3d)',
  caseSensitive: false,
);
final _codeOnly = RegExp(r'^[\w+=%.~/\-]+$');
final _run = RegExp(r'[A-Za-z0-9]{16,}');
final _uuid = RegExp(
  r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
  caseSensitive: false,
);
final _digit = RegExp('[0-9]'),
    _lower = RegExp('[a-z]'),
    _upper = RegExp('[A-Z]');

/// Vero se [v] ha l'aria di un codice d'accesso, qualunque sia il suo nome:
/// una firma, o una sequenza lunga di lettere e cifre mescolate.
bool _looksSecret(String v) =>
    _signed.hasMatch(v) ||
    _uuid.hasMatch(v) ||
    _codeOnly.hasMatch(v) &&
        (_run
                .allMatches(v)
                .any(
                  (m) =>
                      m[0]!.contains(_digit) &&
                      m[0]!.contains(RegExp('[A-Za-z]')),
                ) ||
            v.length >= 24 &&
                v.contains(_digit) &&
                v.contains(_lower) &&
                v.contains(_upper));

/// Il link di un canale da far vedere a chi guarda, con utente, password e
/// token coperti finché non chiede di vederli.
///
/// Rispetto a [redactUrl] copre anche il percorso degli Xtream Codes
/// (`/live/utente/password/1.ts`, `/utente/password/1`), i link firmati dei
/// CDN (nei parametri e nel percorso) e le intestazioni dopo `|`, e funziona
/// pure con gli indirizzi scritti male. Meglio coprire qualcosa di troppo: il
/// link intero resta a un clic. La TV LG ha la stessa funzione in
/// `tv/webos/service/links.js`: gli esempi di `test/cover_links.json` valgono
/// per tutte e due.
String coverLink(String url) {
  final text = url.trim().replaceFirstMapped(_userInfo, (m) => '${m[1]}***@');
  final parts = _parts.firstMatch(text);
  final path = (parts?[2] ?? '')
      .replaceFirstMapped(_xtreamPath, (m) => '${m[1] ?? m[2]}/***/***')
      .replaceFirst(_xtreamShort, '/***/***')
      .split('/')
      .map((s) => _looksSecret(s) ? '***' : s)
      .join('/');
  final rest = text.substring(parts?.end ?? 0);
  return (parts?[1] ?? '') +
      path +
      rest.replaceAllMapped(_parameter, (m) {
        final name = m[2]!, value = m[3];
        if (value == null) return _looksSecret(name) ? '${m[1]}***' : m[0]!;
        return secretQueryKeys.contains(name.toLowerCase()) ||
                _secretName.hasMatch(name) ||
                _looksSecret(value)
            ? '${m[1]}$name=***'
            : m[0]!;
      });
}
