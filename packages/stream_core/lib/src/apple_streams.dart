// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart';

import 'drm_relay.dart';

/// The protected stream a broadcaster's own website gives to Apple's browser.
///
/// The WorldLiveTV component only knows the Widevine one, which a Mac app
/// cannot show inside itself: the system's web view has Apple's module
/// (FairPlay) alone. Addresses, certificate and access token are the ones the
/// site's public page declares to everybody; the licence is asked for by the
/// official module, as on the site.
final class AppleStreams {
  AppleStreams({HttpClient Function()? client, Uri? la7})
    : _client = client ?? _network,
      _la7 = la7 ?? Uri.parse('https://www.la7play.it/dirette/');

  static HttpClient _network() =>
      NetworkOptions.client(timeout: const Duration(seconds: 6));

  static const _patience = Duration(seconds: 10);
  static const _fresh = Duration(minutes: 30);

  final HttpClient Function() _client;
  final Uri _la7;
  final _pages = <String, (DateTime, _La7Page)>{};

  /// The site changes what it gives depending on the browser.
  static const _safari =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/18.0 Safari/605.1.15';

  static final _link = RegExp(
    r'^plugin://plugin\.video\.wltvhelper/*\??/*play/la7/([^/|]+)',
    caseSensitive: false,
  );

  /// Page of La7's site for the channel [url] of WorldLiveTV.
  static String? _page(String url) {
    final name = _link.firstMatch(url.trim())?.group(1);
    if (name == null) return null;
    return switch (Uri.decodeComponent(name).trim().toLowerCase()) {
      'la7' => 'la7',
      'la7d' => 'la7-cinema',
      _ => null,
    };
  }

  /// True if [find] knows where to look for [url].
  static bool knows(String url) {
    try {
      return _page(url) != null;
    } on ArgumentError {
      return false;
    }
  }

  /// The stream with Apple's protection; `null` if the site does not give it
  /// (or has changed): the usual route remains.
  Future<DrmSession?> find(String url, {String title = ''}) async {
    if (!knows(url)) return null;
    final name = _page(url)!;
    final http = _client();
    try {
      return await _find(http, name, title).timeout(_patience);
    } on Object {
      return null;
    } finally {
      http.close(force: true);
    }
  }

  Future<DrmSession?> _find(HttpClient http, String name, String title) async {
    final now = DateTime.now();
    var page = switch (_pages[name]) {
      (final at, final p) when now.difference(at) < _fresh => p,
      _ => null,
    };
    if (page == null) {
      page = _La7Page.read(
        utf8.decode(await _get(http, _la7.resolve(name)), allowMalformed: true),
      );
      if (page == null) return null;
      page.certificate = base64.encode(
        await _get(http, Uri.parse(page.certificateUrl)),
      );
      _pages[name] = (now, page);
    }
    // It lasts one hour, and the licence one day: a new one at every opening.
    final answer = jsonDecode(
      utf8.decode(
        await _get(
          http,
          Uri.parse(page.token)
              .replace(queryParameters: {'id': page.id, 'contentType': 'LIVE'}),
        ),
      ),
    );
    final token = answer is Map ? answer['preAuthToken'] : null;
    if (token is! String || token.isEmpty) return null;
    final headers = {
      HttpHeaders.userAgentHeader: _safari,
      HttpHeaders.refererHeader: '${_la7.resolve('/')}',
    };
    return DrmSession(
      url: page.stream,
      title: title,
      headers: headers,
      drm: DrmInfo([
        DrmConfig(
          DrmSystem.fairplay,
          licenseUrl: page.license,
          headers: {'PreAuthorization': token},
          unwrap: const ['json', 'base64'],
          unwrapPath: 'CkcMessage',
          certificate: page.certificate,
        ),
      ], manifest: 'hls'),
    );
  }

  Future<List<int>> _get(HttpClient http, Uri uri) async {
    final req = await http.getUrl(uri);
    req.headers
      ..set(HttpHeaders.userAgentHeader, _safari)
      ..set(HttpHeaders.refererHeader, '${_la7.resolve('/')}');
    final res = await req.close();
    if (res.statusCode != HttpStatus.ok) {
      throw HttpException('${res.statusCode}');
    }
    final out = <int>[];
    await for (final part in res) {
      out.addAll(part);
      if (out.length > 4 << 20) throw const HttpException('too long');
    }
    return out;
  }
}

/// What La7's page tells its own player.
final class _La7Page {
  _La7Page({
    required this.stream,
    required this.license,
    required this.certificateUrl,
    required this.token,
    required this.id,
  });

  final String stream;
  final String license;
  final String certificateUrl;
  final String token;
  final String id;
  String certificate = '';

  static _La7Page? read(String html) {
    final text = html.replaceAll(r'\"', '"').replaceAll(r'\/', '/');
    // The two channels' pages do not write the names with the same capitals.
    String? find(String pattern) =>
        RegExp(pattern, caseSensitive: false).firstMatch(text)?.group(1);
    final stream = find(r'"mainLiveUrl":"[^"]*?(https?://[^"|]+\.m3u8[^"|]*)');
    final license = find(r'[;"]fairplay\|(https?://[^;"]+)');
    final certificate = find(r'fairplaycertificateUri\|(https?://[^;"]+)');
    final token = find(r'"drmTokenEndpoint":"(https?://[^"]+)');
    final id = find(r'"drmContentId":"([^"]+)');
    if (stream == null ||
        license == null ||
        certificate == null ||
        token == null ||
        id == null) {
      return null;
    }
    return _La7Page(
      stream: stream,
      license: license,
      certificateUrl: certificate,
      token: token,
      id: id,
    );
  }
}
