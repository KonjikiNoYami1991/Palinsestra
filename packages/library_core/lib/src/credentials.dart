// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'redact.dart';

/// Credenziali di una sorgente. Non vanno **mai** nell'archivio SQLite, nei
/// log o nelle playlist esportate: stanno in un [CredentialVault].
///
/// Uso:
/// - nell'indirizzo salvato (`PlaylistSource.location`) i segreti diventano
///   segnaposto: `http://h/get.php?username={{username}}&password={{password}}`;
///   [expand] li sostituisce solo al momento della richiesta;
/// - se l'indirizzo non usa `{{username}}`/`{{password}}`, utente e password
///   vanno in HTTP Basic;
/// - [token] diventa `Authorization: Bearer …`; [headers] si aggiungono così come sono;
/// - [values]: altri segnaposto (`{{token}}`, `{{key}}`…).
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

  /// Segnaposto usati in [template] e non disponibili qui.
  Set<String> missingFor(String template) => {
    for (final m in placeholder.allMatches(template))
      if (_value(m[1]!) == null) m[1]!,
  };

  /// Sostituisce i segnaposto (valori codificati per l'URL).
  /// Lancia [StateError] se ne manca qualcuno.
  String expand(String template) {
    final missing = missingFor(template);
    if (missing.isNotEmpty) {
      throw StateError('Credenziali mancanti: ${missing.join(', ')}');
    }
    return template.replaceAllMapped(
      placeholder,
      (m) => Uri.encodeComponent(_value(m[1]!)!),
    );
  }

  /// Intestazioni da aggiungere alla richiesta verso [template].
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

  /// Tutti i valori segreti (per toglierli da messaggi e log).
  Iterable<String> get secrets => [
    ?username,
    ?password,
    ?token,
    ...headers.values,
    ...values.values,
  ].where((s) => s.length >= 3);

  /// [text] con ogni valore segreto (anche codificato per l'URL) sostituito
  /// da `***`. Copre anche i percorsi Xtream `/live/utente/password/…`.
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

/// Toglie le credenziali da un indirizzo: `utente:password@` diventa HTTP
/// Basic, i parametri segreti della query (`username`, `password`, `token`…)
/// diventano segnaposto `{{nome}}`. Da usare quando l'utente incolla un
/// indirizzo, prima di salvare la sorgente.
///
/// I segnaposto già presenti restano come sono e non contano come credenziali:
/// salvarli cancellerebbe quelle vere.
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
    user = Uri.decodeComponent(i < 0 ? u.userInfo : u.userInfo.substring(0, i));
    pass = i < 0 ? null : Uri.decodeComponent(u.userInfo.substring(i + 1));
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
          final key = Uri.decodeQueryComponent(rawKey).toLowerCase();
          if (!secretQueryKeys.contains(key)) return p;
          final value = Uri.decodeQueryComponent(p.substring(eq + 1));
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
  // Uri.replace codificherebbe le graffe: si ricompone a mano.
  final base = out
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

/// Dove stanno le credenziali delle sorgenti.
///
/// Implementazioni previste:
/// - app (desktop/mobile): portachiavi del sistema tramite
///   `flutter_secure_storage` (Keychain, Keystore, Secret Service…), da fare
///   in `app/`;
/// - server: [SecretsFileVault] (file in sola lettura, es. secret Docker);
/// - test e anteprime: [MemoryCredentialVault].
abstract interface class CredentialVault {
  Future<SourceCredentials?> read(String sourceId);
  Future<void> write(String sourceId, SourceCredentials credentials);
  Future<void> delete(String sourceId);
}

/// Credenziali solo in memoria (test, sessioni temporanee).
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

/// Credenziali del server lette da un file JSON in sola lettura
/// (`{"id-sorgente": {"username": "…", "password": "…"}}`).
///
/// Pensato per i secret di Docker Compose (`/run/secrets/…`). Attenzione:
/// senza Swarm quel file è un normale file dell'host montato in sola
/// lettura, **non cifrato**: proteggilo con i permessi (`chmod 600`) e, se
/// possibile, con un disco cifrato. Percorso da `PALINSESTRA_SECRETS_FILE`.
final class SecretsFileVault implements CredentialVault {
  SecretsFileVault(this.path);

  /// Percorso da `PALINSESTRA_SECRETS_FILE`, se impostata.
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
      // Niente contenuto nel messaggio: potrebbe contenere segreti.
      throw const FormatException('File delle credenziali non è JSON valido');
    }
    if (data is! Map) {
      throw const FormatException('File delle credenziali: atteso un oggetto');
    }
    final entry = data[sourceId];
    return entry is Map<String, Object?>
        ? SourceCredentials.fromJson(entry)
        : null;
  }

  @override
  Future<void> write(String sourceId, SourceCredentials c) =>
      throw UnsupportedError(
        'Il file delle credenziali del server è in sola lettura: '
        'modificalo sull\'host',
      );

  @override
  Future<void> delete(String sourceId) =>
      write(sourceId, const SourceCredentials());
}

/// Archivio chiave/valore segreto del sistema (portachiavi, o un file
/// riservato sul server).
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<Map<String, String>> readAll();
}
