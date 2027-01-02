// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/language.dart';

/// Protection systems, with the name used by browsers and Kodi.
enum DrmSystem {
  widevine('com.widevine.alpha', 'Widevine'),
  playready('com.microsoft.playready', 'PlayReady'),
  fairplay('com.apple.fps', 'FairPlay'),
  clearkey('org.w3.clearkey', 'ClearKey');

  const DrmSystem(this.id, this.label);

  final String id;
  final String label;

  /// From `com.widevine.alpha`, `widevine`, `clearkey`, …; `null` if unknown.
  static DrmSystem? parse(String name) {
    final n = name.toLowerCase();
    return switch (n) {
      _ when n.contains('widevine') => widevine,
      _ when n.contains('playready') => playready,
      _ when n.contains('clearkey') => clearkey,
      _ when n.contains('fairplay') || n.startsWith('com.apple.fps') =>
        fairplay,
      _ => null,
    };
  }
}

/// How to ask the broadcaster for the licence, for a protection system.
///
/// These are the instructions given by the source (the properties of
/// InputStream Adaptive, Kodi's component). The system's official DRM module
/// requests and uses the licence: nothing is decrypted here.
final class DrmConfig {
  const DrmConfig(
    this.system, {
    this.licenseUrl,
    this.headers = const {},
    this.body,
    this.wrap = const [],
    this.unwrap = const [],
    this.unwrapPath,
    this.useGet = false,
    this.keys = const {},
    this.certificate,
    this.contentId,
    this.priority = 100,
  });

  final DrmSystem system;

  /// Licence server (`null` = the one written in the manifest). It can have
  /// `{CHA-…}` placeholders.
  final String? licenseUrl;
  final Map<String, String> headers;

  /// Request body with the placeholders (`{CHA-RAW}`, `{SID-B64}`, …); `null` =
  /// the DRM module's request as it is.
  final String? body;

  /// Steps on the finished body: `base64`, `urlenc`.
  final List<String> wrap;

  /// Steps on the response: `base64`, `json`, `xml`, `auto`, `http`.
  final List<String> unwrap;

  /// Where the licence is in the JSON or XML response (`a/b`, or just the
  /// name).
  final String? unwrapPath;
  final bool useGet;

  /// ClearKey only: keys published by the source (KID → key, hex).
  final Map<String, String> keys;

  /// Certificate of the licence server, in base64.
  final String? certificate;

  /// FairPlay only: name of the content for the licence server, when it is not
  /// the one written in the playlist.
  final String? contentId;

  /// Lower = preferred.
  final int priority;

  Map<String, Object?> toJson() => {
    'system': system.id,
    'url': ?licenseUrl,
    if (headers.isNotEmpty) 'headers': headers,
    'body': ?body,
    if (wrap.isNotEmpty) 'wrap': wrap,
    if (unwrap.isNotEmpty) 'unwrap': unwrap,
    'path': ?unwrapPath,
    if (useGet) 'get': true,
    if (keys.isNotEmpty) 'keys': keys,
    'certificate': ?certificate,
    'contentId': ?contentId,
    'priority': priority,
  };

  static DrmConfig? fromJson(Object? json) {
    if (json is! Map) return null;
    final system = DrmSystem.parse('${json['system']}');
    if (system == null) return null;
    return DrmConfig(
      system,
      licenseUrl: json['url'] as String?,
      headers: _strings(json['headers']),
      body: json['body'] as String?,
      wrap: _list(json['wrap']),
      unwrap: _list(json['unwrap']),
      unwrapPath: json['path'] as String?,
      useGet: json['get'] == true,
      keys: _strings(json['keys']),
      certificate: json['certificate'] as String?,
      contentId: json['contentId'] as String?,
      priority: json['priority'] as int? ?? 100,
    );
  }
}

/// Protection declared by a channel.
final class DrmInfo {
  const DrmInfo(
    this.configs, {
    this.unknown,
    this.manifest,
    this.manifestHeaders = const {},
    this.streamHeaders = const {},
  });

  /// Usable systems, preferred first.
  final List<DrmConfig> configs;

  /// Name of a system the app does not know, if it is the only one declared.
  final String? unknown;

  /// `dash`, `hls`, `smooth` or `null` (the address is looked at).
  final String? manifest;
  final Map<String, String> manifestHeaders;
  final Map<String, String> streamHeaders;

  /// "Widevine", "Widevine or PlayReady".
  String get label => configs.isEmpty
      ? unknown ?? tr('unknown', 'sconosciuto')
      : {for (final c in configs) c.system.label}.join(tr(' or ', ' o '));

  Map<String, Object?> toJson() => {
    'system': label,
    'configs': [for (final c in configs) c.toJson()],
    'unknown': ?unknown,
    'manifest': ?manifest,
    'manifestHeaders': manifestHeaders,
    'streamHeaders': streamHeaders,
  };

  /// From [toJson], or from the WorldLiveTV sidecar's response (`{"system": …,
  /// "license_key": …}`). `null` = no protection.
  static DrmInfo? fromJson(Object? json, {String? manifest}) {
    if (json is! Map) return null;
    if (json['configs'] case final List<Object?> list) {
      return DrmInfo(
        [for (final c in list) ?DrmConfig.fromJson(c)],
        unknown: json['unknown'] as String?,
        manifest: json['manifest'] as String?,
        manifestHeaders: _strings(json['manifestHeaders']),
        streamHeaders: _strings(json['streamHeaders']),
      );
    }
    final name = '${json['system'] ?? 'drm'}';
    final system = DrmSystem.parse(name);
    return DrmInfo(
      [
        if (system != null)
          _fromLicenseKey(system, json['license_key'] as String? ?? ''),
      ],
      unknown: system == null ? name : null,
      manifest: manifest,
    );
  }
}

/// Protection declared by [entry] with `#KODIPROP`, in the three ways of
/// InputStream Adaptive (`license_*`, `drm_legacy`, `drm`); `null` if the
/// channel is clear (including HLS with AES-128, which is not a DRM).
DrmInfo? drmOf(M3uEntry entry) {
  final props = <String, String>{};
  for (final MapEntry(:key, :value) in entry.kodiProps.entries) {
    final k = key.toLowerCase();
    // Some playlists still write the old component's name.
    for (final prefix in const ['inputstream.adaptive.', 'inputstreamaddon.']) {
      if (k.startsWith(prefix) && value.isNotEmpty) {
        props[k.substring(prefix.length)] = value;
      }
    }
    if (k == 'mimetype' && value.isNotEmpty) props['mimetype'] = value;
  }
  final (found, unknown) = _configs(props);
  final configs = [...found];
  if (configs.isEmpty && unknown == null) return null;
  configs.sort((a, b) => a.priority.compareTo(b.priority));
  return DrmInfo(
    configs,
    unknown: configs.isEmpty ? unknown : null,
    manifest: _manifest(props['manifest_type'] ?? props['mimetype'] ?? ''),
    manifestHeaders: {
      ..._headers(props['common_headers']),
      ..._headers(props['manifest_headers']),
    },
    streamHeaders: {
      ..._headers(props['common_headers']),
      ..._headers(props['stream_headers']),
    },
  );
}

(List<DrmConfig>, String?) _configs(Map<String, String> props) {
  if (props['drm'] case final text?) {
    try {
      final json = jsonDecode(text);
      if (json is Map) {
        final out = <DrmConfig>[];
        String? unknown;
        for (final MapEntry(:key, :value) in json.entries) {
          final name = '$key';
          if (name == 'none') continue;
          final system = DrmSystem.parse(name);
          if (system == null) {
            unknown = name;
          } else {
            out.add(_fromDrmProperty(system, value is Map ? value : const {}));
          }
        }
        return (out, unknown);
      }
    } on FormatException {
      return (const [], tr('unreadable data', 'dati non leggibili'));
    }
  }
  if (props['drm_legacy'] case final text?) {
    final parts = _split(text, 3);
    final name = parts.first.trim();
    if (name.isEmpty || name == 'none') return (const [], null);
    final system = DrmSystem.parse(name);
    if (system == null) return (const [], name);
    return ([_withAccess(system, _at(parts, 1), _at(parts, 2))], null);
  }
  final type = props['license_type']?.trim() ?? '';
  final key = props['license_key']?.trim() ?? '';
  if (type.toLowerCase() == 'none' || (type.isEmpty && key.isEmpty)) {
    return (const [], null);
  }
  // Without a type: keys written out = ClearKey, otherwise Widevine (the most
  // common).
  final system = type.isEmpty
      ? (_keys(key).isEmpty ? DrmSystem.widevine : DrmSystem.clearkey)
      : DrmSystem.parse(type);
  if (system == null) return (const [], type);
  return (
    [_fromLicenseKey(system, key, certificate: props['server_certificate'])],
    null,
  );
}

/// `[address]|[headers]|[body]|[response]` (Kodi up to 21).
DrmConfig _fromLicenseKey(
  DrmSystem system,
  String text, {
  String? certificate,
}) {
  if (system == DrmSystem.clearkey) {
    final keys = _keys(text);
    if (keys.isNotEmpty) return DrmConfig(system, keys: keys);
  }
  final parts = _split(text, 4);
  final base = _withAccess(
    system,
    parts.first
        .replaceAll('B{SSM}', '{CHA-B64U}')
        .replaceAll('{HASH}', '{CHA-MD5}'),
    _at(parts, 1),
  );
  final body = _modernBody(_at(parts, 2));
  final (unwrap, path) = _modernResponse(_at(parts, 3));
  return DrmConfig(
    system,
    licenseUrl: base.licenseUrl,
    headers: base.headers,
    keys: base.keys,
    // `R{SSM}` alone is the normal behaviour.
    body: body.isEmpty || body == '{CHA-RAW}' ? null : body,
    unwrap: unwrap,
    unwrapPath: path,
    certificate: _nonEmpty(certificate),
  );
}

/// Address (or keys, for ClearKey) and headers.
DrmConfig _withAccess(DrmSystem system, String where, String headers) {
  final keys = system == DrmSystem.clearkey
      ? _keys(where)
      : const <String, String>{};
  return DrmConfig(
    system,
    licenseUrl: keys.isEmpty ? _nonEmpty(where) : null,
    headers: _headers(headers),
    keys: keys,
  );
}

/// A system inside `inputstream.adaptive.drm` (Kodi 22).
DrmConfig _fromDrmProperty(DrmSystem system, Map<Object?, Object?> json) {
  final license = json['license'];
  final l = license is Map ? license : const <Object?, Object?>{};
  String? text(String key) => _nonEmpty(l[key] is String ? '${l[key]}' : null);
  List<String> steps(String key) => [
    for (final s in (text(key) ?? '').split(','))
      if (s.trim().isNotEmpty && s.trim() != 'none') s.trim().toLowerCase(),
  ];
  final access = _withAccess(
    system,
    text('server_url') ?? '',
    text('req_headers') ?? '',
  );
  final params = l['unwrapper_params'];
  final url = access.licenseUrl;
  final priority = json['priority'];
  return DrmConfig(
    system,
    licenseUrl: url == null ? null : '$url${text('req_params') ?? ''}',
    headers: access.headers,
    body: switch (text('req_data')) {
      final d? => _base64Text(d),
      _ => null,
    },
    wrap: steps('wrapper'),
    unwrap: steps('unwrapper'),
    unwrapPath: params is Map ? params['path_data'] as String? : null,
    useGet: l['use_http_get_request'] == true,
    keys: system != DrmSystem.clearkey
        ? const {}
        : l['keyids'] is Map
        ? _hexKeys(l['keyids'] as Map)
        : access.keys,
    certificate: text('server_certificate'),
    priority: priority is int && priority > 0 ? priority : 100,
  );
}

/// Old placeholders (`b{SSM}`) into the new ones (`{CHA-B64}`).
String _modernBody(String text) {
  var t = text;
  if (!t.contains('{') && t.contains('%')) {
    try {
      t = Uri.decodeComponent(t);
    } on ArgumentError {
      // It was not encoded.
    }
  }
  return t.replaceAllMapped(RegExp(r'([RbBDH])\{(SSM|SID|KID|PSSH)\}'), (m) {
    final what = switch (m[2]!) {
      'SSM' => 'CHA',
      final w => w,
    };
    final how = switch (m[1]!) {
      'b' => 'B64',
      'B' => 'B64U',
      'D' => 'DEC',
      'H' => 'HEX',
      _ when what == 'KID' => 'UUID',
      _ => 'RAW',
    };
    return '{$what-$how}';
  });
}

(List<String>, String?) _modernResponse(String text) {
  final t = text.trim();
  // The second name, after `;`, is the HDCP limit: the DRM module enforces it.
  String? path(int skip) => _nonEmpty(t.substring(skip).split(';').first);
  return switch (t) {
    '' || 'R' => (const [], null),
    'B' => (const ['base64'], null),
    'HB' => (const ['http'], null),
    _ when t.startsWith('JB') => (const ['json', 'base64'], path(2)),
    _ when t.startsWith('BJ') => (const ['base64', 'json'], path(2)),
    _ when t.startsWith('J') => (const ['json'], path(1)),
    _ => (const [], null),
  };
}

/// ClearKey keys written out: `kid:key,…` in hexadecimal, JSON `{"kid":"key"}`,
/// JSON Web Key Set or `data:` with the same JSON.
Map<String, String> _keys(String text) {
  var t = text.trim();
  if (t.toLowerCase().startsWith('data:')) {
    try {
      t = UriData.parse(t).contentAsString();
    } on FormatException {
      return const {};
    }
  }
  if (t.startsWith('{')) {
    try {
      final json = jsonDecode(t);
      if (json is! Map) return const {};
      if (json['keys'] case final List<Object?> list) {
        return {
          for (final k in list)
            if (k is Map)
              ?_hexOfBase64('${k['kid']}'): ?_hexOfBase64('${k['k']}'),
        };
      }
      return _hexKeys(json);
    } on FormatException {
      return const {};
    }
  }
  return _hexKeys({
    for (final pair in t.split(','))
      if (pair.split(':') case [final kid, final key]) kid: key,
  });
}

final _hex128 = RegExp(r'^[0-9a-f]{32}$');

Map<String, String> _hexKeys(Map<Object?, Object?> raw) {
  String clean(Object? s) => '$s'.trim().toLowerCase().replaceAll('-', '');
  return {
    for (final MapEntry(:key, :value) in raw.entries)
      if (_hex128.hasMatch(clean(key)) && _hex128.hasMatch(clean(value)))
        clean(key): clean(value),
  };
}

String? _hexOfBase64(String text) {
  try {
    final bytes = base64Url.decode(base64Url.normalize(text));
    if (bytes.length != 16) return null;
    return [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();
  } on FormatException {
    return null;
  }
}

String? _base64Text(String text) {
  try {
    return utf8.decode(base64.decode(base64.normalize(text)));
  } on FormatException {
    return null;
  }
}

String? _manifest(String type) {
  final t = type.toLowerCase();
  if (t.contains('dash') || t == 'mpd') return 'dash';
  if (t.contains('mpegurl') || t == 'hls') return 'hls';
  if (t.contains('sstr') || t == 'ism') return 'smooth';
  return null;
}

/// `Name=value&…` with the values encoded as in addresses.
Map<String, String> _headers(String? text) {
  final out = <String, String>{};
  for (final part in (text ?? '').split('&')) {
    final eq = part.indexOf('=');
    if (eq <= 0) continue;
    final raw = part.substring(eq + 1);
    String value;
    try {
      value = Uri.decodeQueryComponent(raw);
    } on ArgumentError {
      value = raw;
    }
    // A line break would split the request.
    out[part.substring(0, eq).trim()] = value.replaceAll(
      RegExp(r'[\r\n]+'),
      ' ',
    );
  }
  return out;
}

/// Splits on `|` into at most [max] parts.
List<String> _split(String text, int max) {
  final parts = text.split('|');
  return parts.length <= max
      ? parts
      : [...parts.take(max - 1), parts.skip(max - 1).join('|')];
}

String _at(List<String> parts, int i) => i < parts.length ? parts[i] : '';

String? _nonEmpty(String? s) => s == null || s.trim().isEmpty ? null : s.trim();

Map<String, String> _strings(Object? json) => json is Map
    ? {for (final e in json.entries) '${e.key}': '${e.value}'}
    : const {};

List<String> _list(Object? json) =>
    json is List ? [for (final s in json) '$s'] : const [];
