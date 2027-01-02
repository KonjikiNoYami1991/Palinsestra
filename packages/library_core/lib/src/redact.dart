// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Query parameters that usually contain secrets (Xtream Codes and the like use
/// `username`/`password` in the URL).
const secretQueryKeys = <String>{
  'user', 'username', 'usr', 'login', 'pass', 'password', 'pwd', //
  'token', 'auth', 'key', 'apikey', 'api_key', 'access_token', 'secret',
  'sig', 'signature',
};

/// True if [url] contains credentials: `user:password@host` or query parameters
/// with secret-sounding names.
bool urlHasCredentials(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return false;
  return u.userInfo.isNotEmpty ||
      u.query
          .split('&')
          .any((p) => secretQueryKeys.contains(queryKey(p.split('=').first)));
}

/// The name of a query parameter in lower case, as it is if it cannot be decoded:
/// some links carry bytes that are not UTF-8 (`%E0`).
String queryKey(String raw) {
  try {
    return Uri.decodeQueryComponent(raw).toLowerCase();
  } on FormatException {
    return raw.toLowerCase();
  } on ArgumentError {
    return raw.toLowerCase();
  }
}

/// Version of [url] that is safe for logs, error messages and interface:
/// credentials in the host and values of the secret parameters replaced by
/// `***`. The path stays intact (Xtream also puts credentials in the path
/// `/live/user/password/…`: that takes the source's context).
String redactUrl(String url) {
  final u = Uri.tryParse(url);
  if (u == null || !u.hasScheme) return url;
  var out = u;
  if (u.userInfo.isNotEmpty) out = out.replace(userInfo: '***');
  if (u.hasQuery) {
    final parts = u.query.split('&').map((p) {
      final eq = p.indexOf('=');
      if (eq < 0) return p;
      final key = queryKey(p.substring(0, eq));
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

/// Address, path and everything after (`?`, `#` and the `|` headers).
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

/// `live` also appears in CDN paths (`/hls/live/2032780/rai1/…`): there it only
/// counts if there is a channel number at the end.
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

/// True if [v] looks like an access code, whatever its name:
/// a signature, or a long sequence of mixed letters and digits.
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

/// A channel's link to show to the viewer, with user, password and token
/// covered until they ask to see them.
///
/// Compared with [redactUrl] it also covers the Xtream Codes path
/// (`/live/user/password/1.ts`, `/user/password/1`), the signed links of CDNs
/// (in the parameters and in the path) and the headers after `|`, and it also
/// works with badly written addresses. Better to cover a bit too much: the full
/// link is one click away. The LG TV has the same function in
/// `tv/webos/service/links.js`: the examples in `test/cover_links.json` apply
/// to both.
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
