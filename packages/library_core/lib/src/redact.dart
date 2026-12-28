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
final _parameter = RegExp(r'([?&|])([^=&|?#]+)=([^&|#]*)');
final _secretName = RegExp(
  'token|pass|auth|secret|cookie|signature|api_?key',
  caseSensitive: false,
);
final _xtreamPath = RegExp(
  r'^([a-z]+://[^/?#|]+(?:/[^/?#|]+)*?/(?:live|movie|series|timeshift))/[^/?#|]+/[^/?#|]+/',
  caseSensitive: false,
);
final _xtreamShort = RegExp(
  r'^([a-z]+://[^/?#|]+)/[^/?#|]+/[^/?#|]+/(\d+(?:\.\w+)?(?:[?#|]|$))',
  caseSensitive: false,
);

/// Il link di un canale da far vedere a chi guarda, con utente, password e
/// token coperti finché non chiede di vederli.
///
/// Rispetto a [redactUrl] copre anche il percorso degli Xtream Codes
/// (`/live/utente/password/1.ts`, `/utente/password/1`) e le intestazioni
/// dopo `|`, e funziona pure con gli indirizzi scritti male. Meglio coprire
/// qualcosa di troppo: il link intero resta a un clic.
String coverLink(String url) => url
    .trim()
    .replaceFirstMapped(_userInfo, (m) => '${m[1]}***@')
    .replaceAllMapped(_parameter, (m) {
      final name = m[2]!.toLowerCase();
      return secretQueryKeys.contains(name) || _secretName.hasMatch(name)
          ? '${m[1]}${m[2]}=***'
          : m[0]!;
    })
    .replaceFirstMapped(_xtreamPath, (m) => '${m[1]}/***/***/')
    .replaceFirstMapped(_xtreamShort, (m) => '${m[1]}/***/***/${m[2]}');
