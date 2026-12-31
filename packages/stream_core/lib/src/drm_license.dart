// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

/// Licence request prepared by the official DRM module: for the app it is a
/// closed block, to be delivered to the licence server.
final class LicenseChallenge {
  const LicenseChallenge(
    this.bytes, {
    this.sessionId = '',
    this.keyId = '',
    this.initData = const [],
  });

  final List<int> bytes;
  final String sessionId;

  /// In hexadecimal, if the manifest declares it.
  final String keyId;
  final List<int> initData;
}

/// Address of the request, with the placeholders filled in.
String licenseUrl(String template, LicenseChallenge c) =>
    utf8.decode(_fill(utf8.encode(template), c), allowMalformed: true);

/// Body of the request according to the source's instructions.
List<int> licenseBody(DrmConfig config, LicenseChallenge c) {
  var out = switch (config.body) {
    final t? => _fill(utf8.encode(t), c),
    _ => c.bytes,
  };
  for (final step in config.wrap) {
    out = switch (step) {
      'base64' => ascii.encode(base64.encode(out)),
      'urlenc' => ascii.encode(_percent(out)),
      _ => out,
    };
  }
  return out;
}

/// The licence inside the server's response. [FormatException] if it is not
/// where the source says.
List<int> licenseFrom(DrmConfig config, List<int> response) {
  var out = response;
  for (final step in config.unwrap) {
    out = switch (step) {
      'base64' => _unbase64(out),
      'json' => utf8.encode(_inJson(jsonDecode(utf8.decode(out)), config)),
      'xml' => utf8.encode(_inXml(utf8.decode(out), config)),
      'http' => _afterHeaders(out),
      'auto' => _auto(out),
      _ => out,
    };
  }
  return out;
}

final _slot = RegExp(r'\{(CHA|SID|KID|PSSH)-(RAW|B64U|B64|DEC|MD5|UUID|HEX)\}');

/// Works on the bytes: the request can sit in the body as it is.
List<int> _fill(List<int> template, LicenseChallenge c) {
  final text = latin1.decode(template);
  final out = BytesBuilder();
  var at = 0;
  for (final m in _slot.allMatches(text)) {
    out
      ..add(latin1.encode(text.substring(at, m.start)))
      ..add(_value(m[1]!, m[2]!, c));
    at = m.end;
  }
  out.add(latin1.encode(text.substring(at)));
  return out.takeBytes();
}

List<int> _value(String what, String how, LicenseChallenge c) {
  final data = switch (what) {
    'CHA' => c.bytes,
    'SID' => utf8.encode(c.sessionId),
    'PSSH' => c.initData,
    _ => _bytesOfHex(c.keyId),
  };
  return switch (how) {
    'B64' => ascii.encode(base64.encode(data)),
    'B64U' => ascii.encode(Uri.encodeQueryComponent(base64.encode(data))),
    'DEC' => ascii.encode(data.join(',')),
    'MD5' => ascii.encode('${md5.convert(data)}'),
    'HEX' => ascii.encode(_hex(data)),
    'UUID' => ascii.encode(
      _hex(data).replaceFirstMapped(
        RegExp(r'^(.{8})(.{4})(.{4})(.{4})(.{12})$'),
        (m) => '${m[1]}-${m[2]}-${m[3]}-${m[4]}-${m[5]}',
      ),
    ),
    _ => data,
  };
}

String _hex(List<int> b) =>
    [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

List<int> _bytesOfHex(String hex) => [
  for (var i = 0; i + 1 < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
];

String _percent(List<int> bytes) => [
  for (final b in bytes)
    if (b < 128 && RegExp(r'[A-Za-z0-9\-_.~]').hasMatch(String.fromCharCode(b)))
      String.fromCharCode(b)
    else
      '%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}',
].join();

List<int> _unbase64(List<int> data) {
  final text = latin1.decode(data).replaceAll(RegExp(r'[\s"]'), '');
  return base64.decode(
    base64.normalize(text.replaceAll('-', '+').replaceAll('_', '/')),
  );
}

List<int> _afterHeaders(List<int> data) {
  final at = latin1.decode(data).indexOf('\r\n\r\n');
  return at < 0 ? data : data.sublist(at + 4);
}

/// Base64 if it looks like it, otherwise as it is.
List<int> _auto(List<int> data) {
  if (data.any((b) => b > 127)) return data;
  try {
    return _unbase64(data);
  } on FormatException {
    return data;
  }
}

/// Path `a/b` from the root; if it is not there, the first field with that
/// name.
String _inJson(Object? json, DrmConfig config) {
  final path = config.unwrapPath ?? 'license';
  Object? at = json;
  for (final step in path.split('/').where((s) => s.isNotEmpty)) {
    at = switch (at) {
      final Map<Object?, Object?> m => m[step],
      final List<Object?> l => l.elementAtOrNull(int.tryParse(step) ?? -1),
      _ => null,
    };
  }
  at ??= _find(json, path.split('/').last);
  if (at is List && at.isNotEmpty) at = at.first;
  if (at is String) return at;
  throw FormatException(
    tr('Licence not found in the answer', 'Licenza non trovata nella risposta'),
  );
}

Object? _find(Object? json, String name) {
  if (json is Map) {
    if (json[name] case final Object found) return found;
    for (final v in json.values) {
      if (_find(v, name) case final Object found) return found;
    }
  } else if (json is List) {
    for (final v in json) {
      if (_find(v, name) case final Object found) return found;
    }
  }
  return null;
}

String _inXml(String xml, DrmConfig config) {
  final name = RegExp.escape((config.unwrapPath ?? 'license').split('/').last);
  final m = RegExp('<(?:\\w+:)?$name(?:\\s[^>]*)?>([^<]*)</').firstMatch(xml);
  if (m == null) {
    throw FormatException(
      tr(
        'Licence not found in the answer',
        'Licenza non trovata nella risposta',
      ),
    );
  }
  return m[1]!.trim();
}
