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
