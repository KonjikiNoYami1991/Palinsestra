// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';
import 'package:storage_core/storage_core.dart';

import 'dash.dart';
import 'drm_license.dart';
import 'hls.dart';

/// A protected channel to open in the player page.
final class DrmSession {
  const DrmSession({
    required this.url,
    required this.drm,
    this.headers = const {},
    this.title = '',
    this.otherwise,
  });

  final String url;
  final DrmInfo drm;
  final Map<String, String> headers;
  final String title;

  /// Another way to open the same channel, if this one does not start.
  final void Function()? otherwise;

  DrmSession withOtherwise(void Function() otherwise) => DrmSession(
    url: url,
    drm: drm,
    headers: headers,
    title: title,
    otherwise: otherwise,
  );

  /// Apple's system web view can show it: it plays the playlist by itself.
  bool get forApple =>
      drm.manifest == 'hls' &&
      drm.configs.any((c) => c.system == DrmSystem.fairplay);
}

/// Names given to the page in place of the addresses of a source, which may hold
/// the login of a subscription. The folders keep their depth, so that the
/// addresses the manifest gives relative to its own stay right.
final class HiddenAddresses {
  /// [key]: any text, which makes the names its own.
  HiddenAddresses(String key)
    : _domain =
          '.${key.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '')}.invalid';

  final String _domain;
  final _hosts = <String>[];

  /// Name → real address: folders (ending with `/`) and whole addresses.
  final _real = <String, Uri>{};
  final _names = <String, String>{};

  Uri hide(Uri real) {
    final origin = real.origin;
    var at = _hosts.indexOf(origin);
    if (at < 0) {
      at = _hosts.length;
      _hosts.add(origin);
    }
    var name = 'https://h$at$_domain/', folder = '$origin/';
    _real[name] = Uri.parse(folder);
    final parts = real.path.split('/').skip(1).toList();
    for (final part in parts.take(max(0, parts.length - 1))) {
      folder = '$folder$part/';
      name = '$name${_names[folder] ??= 'd${_names.length}'}/';
      _real[name] = Uri.parse(folder);
    }
    final whole = '${real.removeFragment()}', dot = parts.lastOrNull ?? '';
    // Players also look at the extension.
    final kind = RegExp(r'\.[a-zA-Z0-9]{1,5}$').firstMatch(dot)?[0] ?? '';
    name = '$name${_names[whole] ??= 'f${_names.length}$kind'}';
    _real[name] = real;
    return Uri.parse(name);
  }

  /// The real address of [shown]: one of ours, or one built from ours.
  Uri reveal(Uri shown) {
    if (!shown.host.endsWith(_domain)) return shown;
    final text = '${shown.origin}${shown.path}';
    if (_real[text] case final real? when !text.endsWith('/')) {
      return shown.hasQuery
          ? real.replace(
              query: [if (real.hasQuery) real.query, shown.query].join('&'),
            )
          : real;
    }
    for (var end = text.length; ;) {
      end = text.lastIndexOf('/', end - 1) + 1;
      if (end <= 'https://'.length) return shown;
      if (_real[text.substring(0, end)] case final real?) {
        return Uri.parse(
          '$real${text.substring(end)}'
          '${shown.hasQuery ? '?${shown.query}' : ''}',
        );
      }
      end--;
    }
  }
}

/// Go-between of a protected channel towards its source: manifest, segments
/// (still encrypted) and licence requests already made by the DRM module, with
/// the headers and cookies the source wants. Nothing is decrypted here.
final class DrmRelay {
  DrmRelay(
    this._client,
    this.session, {
    this.route = const [],
    this.allowed,
    this.onRefused,
    this.names,
  }) {
    _known.add(Uri.parse(session.url).origin);
  }

  final HttpClient _client;
  final DrmSession session;

  /// Decides which VPN it goes through.
  final List<String> route;

  /// Which addresses may be opened, redirects included (`null` = all).
  final Future<bool> Function(Uri uri)? allowed;

  /// The playlist has keys the broadcaster did not publish.
  final void Function()? onRefused;

  /// What the page is shown in place of the addresses, when it is somebody
  /// else's (`null` = it is our own, and gets the real ones).
  final HiddenAddresses? names;

  /// Where the channel is: its own site and those its manifests lead to. The
  /// page says which address it wants: somebody else's must not get others, nor
  /// have the source's login sent to them.
  final _known = <String>{};

  static final _address = RegExp(r'''(https?:)?//[^/\s"'<>\\]+''');

  void _learn(List<int> manifest, Uri from) {
    _known.add(from.origin);
    for (final m in _address.allMatches(latin1.decode(manifest))) {
      if (Uri.tryParse(
            '${m[1] ?? '${from.scheme}:'}//${m[0]!.split('//').last}',
          )
          case final u? when _isHttp(u)) {
        _known.add(u.origin);
      }
    }
  }

  final _cookies = <String, Map<String, Cookie>>{};

  static bool _isHttp(Uri? u) =>
      u != null &&
      (u.isScheme('http') || u.isScheme('https')) &&
      u.host.isNotEmpty;

  /// Response and address it really comes from. Redirects are followed by hand:
  /// `dart:io` loses the source's headers along the way.
  Future<(HttpClientResponse, Uri)> _fetch(
    String method,
    Uri uri,
    Map<String, String> headers, {
    List<int>? body,
  }) => NetworkOptions.via(
    route,
    () => _follow(method, uri, headers, body: body),
  );

  Future<(HttpClientResponse, Uri)> _follow(
    String method,
    Uri uri,
    Map<String, String> headers, {
    List<int>? body,
  }) async {
    for (var hop = 0; hop < 10; hop++) {
      if (allowed case final check? when !await check(uri)) {
        throw HttpException(
          tr('Address not allowed', 'Indirizzo non permesso'),
        );
      }
      final req = await _client.openUrl(method, uri);
      req
        ..followRedirects = false
        ..headers.set(
          HttpHeaders.userAgentHeader,
          NetworkOptions.current.userAgent,
        );
      headers.forEach(req.headers.set);
      final cookies = [
        ?req.headers.value(HttpHeaders.cookieHeader),
        for (final c in _cookies[_site(uri)]?.values ?? const <Cookie>[])
          '${c.name}=${c.value}',
      ];
      if (cookies.isNotEmpty) {
        req.headers.set(HttpHeaders.cookieHeader, cookies.join('; '));
      }
      if (body != null) {
        req
          ..contentLength = body.length
          ..add(body);
      }
      final res = await req.answer(const Duration(seconds: 30));
      try {
        final jar = _cookies.putIfAbsent(_site(uri), () => {});
        for (final c in res.cookies) {
          jar[c.name] = c;
        }
      } on Object {
        // Cookies badly written by the server: do without.
      }
      final to = res.headers.value(HttpHeaders.locationHeader);
      if (!const {301, 302, 303, 307, 308}.contains(res.statusCode) ||
          to == null) {
        return (res, uri);
      }
      await res.drain<void>();
      final next = uri.resolve(to);
      if (!_isHttp(next)) break;
      if (next.origin != uri.origin) {
        // Credentials written for one site do not go to another.
        headers = _withoutLogin(headers);
      }
      uri = next;
      if (method == 'POST' && res.statusCode < 307) {
        method = 'GET';
        body = null;
      }
    }
    throw HttpException(tr('Too many redirects', 'Troppi rinvii'));
  }

  static Map<String, String> _withoutLogin(Map<String, String> headers) => {
    for (final MapEntry(:key, :value) in headers.entries)
      if (!const {'authorization', 'cookie'}.contains(key.toLowerCase()))
        key: value,
  };

  /// Cookies are valid only for the host that gave them.
  static String _site(Uri u) => u.host.toLowerCase();

  static Map<String, String> _merge(List<Map<String, String>> all) {
    final out = <String, String>{};
    for (final headers in all) {
      for (final MapEntry(:key, :value) in headers.entries) {
        out.removeWhere((k, _) => k.toLowerCase() == key.toLowerCase());
        out[key] = value;
      }
    }
    return out;
  }

  /// Manifest and segments, just as they arrive (still encrypted).
  ///
  /// [link]: for a player that fetches everything by itself (Apple's), the HLS
  /// playlist is given with its addresses passed through it; [limit] leaves out
  /// the qualities above that height.
  Future<void> fetch(
    HttpRequest req,
    Uri? target, {
    required bool manifest,
    String Function(Uri target, {required bool playlist})? link,
    int? limit,
  }) async {
    final res = req.response;
    final s = session;
    if (!_isHttp(target)) {
      res.statusCode = HttpStatus.badRequest;
      return;
    }
    target = names?.reveal(target!) ?? target;
    if (names != null && !_known.contains(target!.origin)) {
      throw HttpException(tr('Address not allowed', 'Indirizzo non permesso'));
    }
    final range = req.headers.value(HttpHeaders.rangeHeader);
    final (up, from) = await _fetch(
      req.method,
      target!,
      _merge([
        s.headers,
        manifest ? s.drm.manifestHeaders : s.drm.streamHeaders,
        // A rewritten playlist has a length of its own: the piece is cut here.
        {HttpHeaders.rangeHeader: ?(link == null ? range : null)},
      ]),
    );
    final plain =
        up.compressionState == HttpClientResponseCompressionState.notCompressed;
    res
      ..statusCode = up.statusCode
      ..bufferOutput = false
      ..headers.set(
        'X-Final-Url',
        Uri.encodeComponent('${names?.hide(from) ?? from}'),
      );
    for (final h in const [
      HttpHeaders.contentTypeHeader,
      HttpHeaders.contentRangeHeader,
      HttpHeaders.acceptRangesHeader,
      HttpHeaders.dateHeader,
      HttpHeaders.lastModifiedHeader,
    ]) {
      if (up.headers.value(h) case final v?) res.headers.set(h, v);
    }
    if (manifest && req.method == 'GET') {
      final bytes = [for (final part in await up.toList()) ...part];
      _learn(bytes, from);
      if (publishedKeysNotAllowed(s.drm, latin1.decode(bytes))) {
        res.statusCode = HttpStatus.forbidden;
        onRefused?.call();
        return;
      }
      if (link != null && looksLikePlaylist(bytes)) {
        final text = utf8.decode(bytes, allowMalformed: true);
        // Only the main playlist leads to other playlists.
        final main = text.contains('#EXT-X-STREAM-INF');
        final out = utf8.encode(
          rewriteHls(
            limit == null ? text : limitHls(text, limit),
            from,
            (to) => link(to, playlist: main),
          ),
        );
        final piece = _piece(range, out.length);
        if (piece case (final from, final to)) {
          res
            ..statusCode = HttpStatus.partialContent
            ..headers.set(
              HttpHeaders.contentRangeHeader,
              'bytes $from-${to - 1}/${out.length}',
            );
        }
        res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        final body = switch (piece) {
          (final from, final to) => out.sublist(from, to),
          _ => out,
        };
        res
          ..contentLength = body.length
          ..add(body);
        return;
      }
      res.add(bytes);
      return;
    }
    if (plain && up.contentLength >= 0) res.contentLength = up.contentLength;
    await res.addStream(up);
  }

  /// Whether the channel is really protected, for one whose playlist does not
  /// say it: its manifest does. A plain channel has no business here.
  Future<bool> isProtected() async {
    var at = Uri.parse(session.url);
    for (var depth = 0; depth < 2; depth++) {
      final (up, from) = await _fetch(
        'GET',
        at,
        _merge([session.headers, session.drm.manifestHeaders]),
      );
      final bytes = <int>[];
      await for (final part in up) {
        bytes.addAll(part);
        final start = bytes.indexWhere((b) => b > 0x20);
        final manifest =
            start < 0 || const [0x3c, 0x23, 0xef].contains(bytes[start]);
        // Leaving the loop closes the connection: a stream never ends.
        if (!manifest || bytes.length > 8 * 1024 * 1024) return false;
      }
      if (up.statusCode >= 300) return false;
      final text = utf8.decode(bytes, allowMalformed: true);
      if (!looksLikePlaylist(bytes)) {
        return DashManifest.parse(text)?.protected ?? false;
      }
      if (_hlsDrm.hasMatch(text)) return true;
      // A main playlist: the keys may be only in the others.
      final next = RegExp(r'#EXT-X-STREAM-INF[^\n]*\n\s*([^#\s][^\r\n]*)')
          .firstMatch(text);
      if (next == null) return false;
      at = from.resolve(next[1]!.trim());
      if (!_isHttp(at)) return false;
    }
    return false;
  }

  static final _hlsDrm = RegExp(
    r'#EXT-X-(SESSION-)?KEY:[^\n]*(METHOD=SAMPLE-AES|KEYFORMAT="'
    r'(urn:uuid:|com\.|org\.w3))',
    caseSensitive: false,
  );

  /// `bytes=0-1` within [length]: from and to (excluded); `null` = everything.
  /// Apple's player asks for the first two bytes to see if ranges are honoured.
  static (int, int)? _piece(String? range, int length) {
    final m = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(range ?? '');
    if (m == null) return null;
    final from = int.parse(m[1]!);
    final to = m[2]!.isEmpty ? length : min(int.parse(m[2]!) + 1, length);
    return from < to ? (from, to) : null;
  }

  /// Delivers the DRM module's request to the licence server. [about]: session,
  /// key, initialisation data and headers written by the module.
  Future<void> license(
    HttpRequest req,
    List<int> challenge, {
    required String system,
    required Uri? embedded,
    Map<Object?, Object?> about = const {},
  }) async {
    final s = session;
    final asked = DrmSystem.parse(system);
    final config =
        s.drm.configs.where((c) => c.system == asked).firstOrNull ??
        // Nothing in the playlist: the address may be in the manifest.
        (s.drm.configs.isEmpty && asked != null ? DrmConfig(asked) : null);
    final c = LicenseChallenge(
      challenge,
      sessionId: '${about['session'] ?? ''}',
      keyId: '${about['kid'] ?? ''}',
      initData: base64.decode('${about['init'] ?? ''}'),
    );
    final template = config?.licenseUrl;
    if (embedded != null) embedded = names?.reveal(embedded) ?? embedded;
    final uri = template == null
        ? embedded
        : Uri.tryParse(licenseUrl(template, c));
    if (config == null || !_isHttp(uri)) {
      req.response.statusCode = HttpStatus.badRequest;
      return;
    }
    // A server that wants the request in the address wants it as GET.
    final get =
        config.useGet ||
        (template != null && template.contains('{CHA-') && config.body == null);
    final (up, _) = await _fetch(
      get ? 'GET' : 'POST',
      uri!,
      _merge([
        // Written by the page: the source's login does not go just anywhere.
        names != null && template == null && !_known.contains(uri.origin)
            ? _withoutLogin(s.headers)
            : s.headers,
        {HttpHeaders.contentTypeHeader: _licenseType(config.system)},
        // PlayReady: SOAPAction and the like are written by the DRM module.
        if (about['headers'] case final Map<Object?, Object?> h)
          {for (final e in h.entries) '${e.key}': '${e.value}'},
        config.headers,
      ]),
      body: get ? null : licenseBody(config, c),
    );
    final bytes = [for (final part in await up.toList()) ...part];
    if (up.statusCode < 200 || up.statusCode >= 300) {
      req.response.statusCode = up.statusCode;
      return;
    }
    req.response.add(licenseFrom(config, bytes));
  }

  static String _licenseType(DrmSystem system) => switch (system) {
    DrmSystem.playready => 'text/xml; charset=utf-8',
    DrmSystem.clearkey => 'application/json',
    _ => 'application/octet-stream',
  };
}

/// True if the playlist carries keys in clear (or a server that gives them) for
/// a channel the broadcaster protects **only** with a commercial DRM: the
/// broadcaster did not publish them, so they are not used. Real ClearKey,
/// declared by the manifest, passes.
bool publishedKeysNotAllowed(DrmInfo drm, String manifest) {
  if (!drm.configs.any((c) => c.keys.isNotEmpty) &&
      !drm.configs.every((c) => c.system == DrmSystem.clearkey)) {
    return false;
  }
  final m = manifest.toLowerCase();
  const commercial = [
    'edef8ba9-79d6-4ace-a3c8-27dcd51d21ed', // Widevine
    '9a04f079-9840-4286-ab92-e65be0885f95', // PlayReady
    'com.microsoft.playready',
    'com.widevine',
    'com.apple.streamingkeydelivery', // FairPlay
    '94ce86fb-07ff-4f43-adb8-93d2fa968ca2',
  ];
  const open = [
    'e2719d58-a985-b3c9-781a-b030af78d30e', // ClearKey (DASH-IF)
    '1077efec-c0b2-4d02-ace3-3c1e52e2fb4b', // ClearKey (W3C)
    'org.w3.clearkey',
  ];
  return commercial.any(m.contains) && !open.any(m.contains);
}
