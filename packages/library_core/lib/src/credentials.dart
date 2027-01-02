// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'redact.dart';

import 'package:storage_core/language.dart';

/// Credentials of a source. They **never** go in the SQLite database, in the logs or in
/// exported playlists: they live in a [CredentialVault].
///
/// Use:
/// - in the saved address (`PlaylistSource.location`) secrets become placeholders:
///   `http://h/get.php?username={{username}}&password={{password}}`; [expand] replaces
///   them only at request time;
/// - if the address does not use `{{username}}`/`{{password}}`, user and password go in
///   HTTP Basic;
/// - [token] becomes `Authorization: Bearer …`; [headers] are added as they are;
/// - [values]: other placeholders (`{{token}}`, `{{key}}`…).
final class SourceCredentials {
  const SourceCredentials({
    this.username,
    this.password,
    this.token,
    this.headers = const {},
    this.values = const {},
  });

  factory SourceCredentials.fromJson(Map<String, Object?> j) =>
      SourceCredentials(
        username: j['username'] as String?,
        password: j['password'] as String?,
        token: j['token'] as String?,
        headers: _strMap(j['headers']),
        values: _strMap(j['values']),
      );

  final String? username;
  final String? password;
  final String? token;
  final Map<String, String> headers;
  final Map<String, String> values;

  static final placeholder = RegExp(r'\{\{([A-Za-z0-9_.-]+)\}\}');

  Map<String, Object?> toJson() => {
    if (username != null) 'username': username,
    if (password != null) 'password': password,
    if (token != null) 'token': token,
    if (headers.isNotEmpty) 'headers': headers,
    if (values.isNotEmpty) 'values': values,
  };

  String? _value(String name) => switch (name) {
    'username' => username,
    'password' => password,
    'token' => token ?? values['token'],
    _ => values[name],
  };

  /// Placeholders used in [template] and not available here.
  Set<String> missingFor(String template) => {
    for (final m in placeholder.allMatches(template))
      if (_value(m[1]!) == null) m[1]!,
  };

  /// Replaces the placeholders (values encoded for the URL). Throws
  /// [StateError] if any is missing.
  String expand(String template) {
    final missing = missingFor(template);
    if (missing.isNotEmpty) {
      throw StateError(
        tr(
          'Missing credentials: ${missing.join(', ')}',
          'Credenziali mancanti: ${missing.join(', ')}',
        ),
      );
    }
    return template.replaceAllMapped(
      placeholder,
      (m) => Uri.encodeComponent(_value(m[1]!)!),
    );
  }

  /// Headers to add to the request to [template].
  Map<String, String> headersFor(String template) {
    final used = {for (final m in placeholder.allMatches(template)) m[1]!};
    final out = <String, String>{};
    if (username != null &&
        !used.contains('username') &&
        !used.contains('password')) {
      final raw = utf8.encode('$username:${password ?? ''}');
      out['authorization'] = 'Basic ${base64.encode(raw)}';
    }
    if (token != null && !used.contains('token')) {
      out['authorization'] = 'Bearer $token';
    }
    for (final e in headers.entries) {
      out[e.key.toLowerCase()] = e.value;
    }
    return out;
  }

  /// All the secret values (to remove them from messages and logs).
  Iterable<String> get secrets => [
    ?username,
    ?password,
    ?token,
    ...headers.values,
    ...values.values,
  ].where((s) => s.length >= 3);

  /// [text] with every secret value (URL-encoded too) replaced by `***`. It
  /// also covers Xtream paths `/live/user/password/…`.
  String redact(String text) {
    var out = text;
    final all = {
      for (final s in secrets) ...[s, Uri.encodeComponent(s)],
    }.toList()..sort((a, b) => b.length.compareTo(a.length));
    for (final s in all) {
      out = out.replaceAll(s, '***');
    }
    return out;
  }

  static Map<String, String> _strMap(Object? v) => v is Map
      ? {for (final e in v.entries) '${e.key}': '${e.value}'}
      : const {};

  @override
  String toString() => 'SourceCredentials(***)';
}

/// Removes the credentials from an address: `user:password@` becomes HTTP
/// Basic, the secret parameters of the query (`username`, `password`, `token`…)
/// become `{{name}}` placeholders. To be used when the user pastes an address,
/// before saving the source.
///
/// Placeholders already present stay as they are and do not count as
/// credentials: saving them would erase the real ones.
({String template, SourceCredentials? credentials}) extractCredentials(
  String url,
) {
  final u = Uri.tryParse(url);
  if (u == null || !u.hasScheme || !urlHasCredentials(url)) {
    return (template: url, credentials: null);
  }
  String? user, pass, token;
  final values = <String, String>{};
  var out = u;
  if (u.userInfo.isNotEmpty) {
    final i = u.userInfo.indexOf(':');
    String part(int from, [int? to]) =>
        _decoded(u.userInfo.substring(from, to), Uri.decodeComponent);
    user = i < 0 ? part(0) : part(0, i);
    pass = i < 0 ? null : part(i + 1);
    out = out.replace(userInfo: '');
  }
  var query = out.query;
  if (out.hasQuery) {
    query = out.query
        .split('&')
        .map((p) {
          final eq = p.indexOf('=');
          if (eq < 0) return p;
          final rawKey = p.substring(0, eq);
          final key = queryKey(rawKey);
          if (!secretQueryKeys.contains(key)) return p;
          final value = _decoded(p.substring(eq + 1), Uri.decodeQueryComponent);
          if (SourceCredentials.placeholder.hasMatch(value)) return p;
          final name = switch (key) {
            'user' || 'username' || 'usr' || 'login' => 'username',
            'pass' || 'password' || 'pwd' => 'password',
            _ => key,
          };
          switch (name) {
            case 'username':
              user = value;
            case 'password':
              pass = value;
            case 'token':
              token = value;
            default:
              values[name] = value;
          }
          return '$rawKey={{$name}}';
        })
        .join('&');
  }
  if (user == null && pass == null && token == null && values.isEmpty) {
    return (template: url, credentials: null);
  }
  // Uri.replace would encode the braces: it is put together by hand.
  final base = out
      .removeFragment()
      .replace(query: '')
      .toString()
      .replaceFirst(RegExp(r'\?$'), '');
  final template = out.hasQuery ? '$base?$query' : base;
  return (
    template: u.hasFragment ? '$template#${u.fragment}' : template,
    credentials: SourceCredentials(
      username: user,
      password: pass,
      token: token,
      values: values,
    ),
  );
}

/// [raw] as it is if it cannot be decoded (bytes that are not UTF-8).
String _decoded(String raw, String Function(String) decode) {
  try {
    return decode(raw);
  } on FormatException {
    return raw;
  } on ArgumentError {
    return raw;
  }
}

/// Where the sources' credentials live.
///
/// Intended implementations:
/// - app (desktop/mobile): system keychain through `flutter_secure_storage`
///   (Keychain, Keystore, Secret Service…), in `app/`;
/// - server: [SecretsFileVault] (read-only file, e.g. a Docker secret);
/// - tests and previews: [MemoryCredentialVault].
abstract interface class CredentialVault {
  Future<SourceCredentials?> read(String sourceId);
  Future<void> write(String sourceId, SourceCredentials credentials);
  Future<void> delete(String sourceId);
}

/// Credentials in memory only (tests, temporary sessions).
final class MemoryCredentialVault implements CredentialVault {
  final _data = <String, SourceCredentials>{};

  @override
  Future<SourceCredentials?> read(String sourceId) async => _data[sourceId];

  @override
  Future<void> write(String sourceId, SourceCredentials c) async =>
      _data[sourceId] = c;

  @override
  Future<void> delete(String sourceId) async => _data.remove(sourceId);
}

/// The server's credentials read from a read-only JSON file (`{"source-id":
/// {"username": "…", "password": "…"}}`).
///
/// Designed for Docker Compose secrets (`/run/secrets/…`). Careful: without
/// Swarm that file is a normal host file mounted read-only, **not encrypted**:
/// protect it with permissions (`chmod 600`) and, if possible, with an
/// encrypted disk. Path from `PALINSESTRA_SECRETS_FILE`.
final class SecretsFileVault implements CredentialVault {
  SecretsFileVault(this.path);

  /// Path from `PALINSESTRA_SECRETS_FILE`, if set.
  static SecretsFileVault? fromEnvironment([Map<String, String>? env]) {
    final p = (env ?? Platform.environment)[envSecretsFile]?.trim();
    return p == null || p.isEmpty ? null : SecretsFileVault(p);
  }

  static const envSecretsFile = 'PALINSESTRA_SECRETS_FILE';

  final String path;

  @override
  Future<SourceCredentials?> read(String sourceId) async {
    final f = File(path);
    if (!await f.exists()) return null;
    final Object? data;
    try {
      data = jsonDecode(await f.readAsString());
    } on FormatException {
      // No content in the message: it could contain secrets.
      throw FormatException(
        tr(
          'The credentials file is not valid JSON',
          'File delle credenziali non è JSON valido',
        ),
      );
    }
    if (data is! Map) {
      throw FormatException(
        tr(
          'Credentials file: an object was expected',
          'File delle credenziali: atteso un oggetto',
        ),
      );
    }
    final entry = data[sourceId];
    return entry is Map<String, Object?>
        ? SourceCredentials.fromJson(entry)
        : null;
  }

  @override
  Future<void> write(String sourceId, SourceCredentials c) =>
      throw UnsupportedError(
        tr(
          'The server\'s credentials file is read-only: edit it on the host',
          'Il file delle credenziali del server è in sola lettura: '
              'modificalo sull\'host',
        ),
      );

  @override
  Future<void> delete(String sourceId) =>
      write(sourceId, const SourceCredentials());
}

/// Secret key/value store of the system (keychain, or a private file on the
/// server).
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<Map<String, String>> readAll();
}
