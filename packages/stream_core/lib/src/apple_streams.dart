// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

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
  AppleStreams({
    HttpClient Function()? client,
    Uri? la7,
    this._mediaset = const MediasetPlaces(),
  }) : _client = client ?? _network,
       _la7 = la7 ?? Uri.parse('https://www.la7play.it/dirette/');

  static HttpClient _network() =>
      NetworkOptions.client(timeout: const Duration(seconds: 6));

  static const _patience = Duration(seconds: 12);
  static const _fresh = Duration(minutes: 30);

  final HttpClient Function() _client;
  final Uri _la7;
  final MediasetPlaces _mediaset;
  final _pages = <String, (DateTime, _La7Page)>{};
  _MediasetGuest? _guest;
  String? _mediasetCertificate;

  /// The sites change what they give depending on the browser.
  static const _safari =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/18.0 Safari/605.1.15';

  static final _link = RegExp(
    r'^plugin://plugin\.video\.wltvhelper/*\??/*play/(la7|mediaset)/([^/|]+)',
    caseSensitive: false,
  );

  /// Broadcaster and channel of a WorldLiveTV link, as their site calls them.
  static (String, String)? _channel(String url) {
    final m = _link.firstMatch(url.trim());
    if (m == null) return null;
    final String name;
    try {
      name = Uri.decodeComponent(m[2]!).trim();
    } on ArgumentError {
      return null;
    }
    if (m[1]!.toLowerCase() == 'mediaset') {
      // `$C5` is the channel's own code.
      return RegExp(r'^\$[A-Za-z0-9]{2}$').hasMatch(name)
          ? ('mediaset', name.substring(1).toUpperCase())
          : null;
    }
    return switch (name.toLowerCase()) {
      'la7' => ('la7', 'la7'),
      'la7d' || 'la7c' => ('la7', 'la7-cinema'),
      _ => null,
    };
  }

  /// True if [find] knows where to look for [url].
  static bool knows(String url) => _channel(url) != null;

  /// The stream with Apple's protection; `null` if the site does not give it
  /// (or has changed): the usual route remains.
  Future<DrmSession?> find(String url, {String title = ''}) async {
    final channel = _channel(url);
    if (channel == null) return null;
    final http = _client();
    try {
      final (who, name) = channel;
      return await (who == 'la7'
              ? _findLa7(http, name, title)
              : _findMediaset(http, name, title))
          .timeout(_patience);
    } on Object {
      return null;
    } finally {
      http.close(force: true);
    }
  }

  Future<DrmSession?> _findLa7(
    HttpClient http,
    String name,
    String title,
  ) async {
    final headers = _headers(_la7.resolve('/'));
    final now = DateTime.now();
    var page = switch (_pages[name]) {
      (final at, final p) when now.difference(at) < _fresh => p,
      _ => null,
    };
    if (page == null) {
      page = _La7Page.read(await _text(http, _la7.resolve(name), headers));
      if (page == null) return null;
      page.certificate = base64.encode(
        await _get(http, Uri.parse(page.certificateUrl), headers),
      );
      _pages[name] = (now, page);
    }
    // It lasts one hour, and the licence one day: a new one at every opening.
    final answer = jsonDecode(
      await _text(
        http,
        Uri.parse(page.token)
            .replace(queryParameters: {'id': page.id, 'contentType': 'LIVE'}),
        headers,
      ),
    );
    final token = answer is Map ? answer['preAuthToken'] : null;
    if (token is! String || token.isEmpty) return null;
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

  /// As a visitor without an account: the site answers only with what such a
  /// visitor may see, and only in the countries it broadcasts to.
  Future<DrmSession?> _findMediaset(
    HttpClient http,
    String code,
    String title,
  ) async {
    final headers = _headers(_mediaset.site);
    var guest = _guest;
    if (guest == null || DateTime.now().isAfter(guest.until)) {
      final answer = await _post(http, _mediaset.login, headers, {
        'appName': _mediaset.app,
        'client_id': _random(),
      });
      final r = answer is Map ? answer['response'] : null;
      if (r is! Map || r['sid'] is! String || r['beToken'] is! String) {
        return null;
      }
      guest = _guest = _MediasetGuest(
        r['sid'] as String,
        r['beToken'] as String,
      );
    }
    final answer = await _post(
      http,
      _mediaset.check.replace(queryParameters: {'sid': guest.sid}),
      {...headers, HttpHeaders.authorizationHeader: 'Bearer ${guest.token}'},
      {
        'channelCode': code,
        'streamType': 'LIVE',
        'delivery': 'Streaming',
        'createDevice': 'true',
        'overrideAppName': _mediaset.app,
      },
    );
    final response = answer is Map ? answer['response'] : null;
    final selector = response is Map ? response['mediaSelector'] : null;
    if (selector is! Map) {
      // Perhaps the visit has ended: next time a new one.
      _guest = null;
      return null;
    }
    final smil = await _text(
      http,
      Uri.parse('${selector['url']}').replace(
        queryParameters: {
          for (final MapEntry(:key, :value) in selector.entries)
            if (key != 'url') '$key': '$value',
          'auth': guest.token,
        },
      ),
      headers,
    );
    String? find(String pattern) =>
        RegExp(pattern).firstMatch(smil)?.group(1)?.replaceAll('&amp;', '&');
    final stream = find(r'<(?:ref|video)\s[^>]*?src="(https?://[^"]+)"');
    final pid = find(r'name="trackingData"[^>]*?\|pid=([^|"]+)');
    final account = find(r'name="trackingData"[^>]*?\baid=([^|"]+)');
    if (smil.contains('name="isException"') ||
        stream == null ||
        !Uri.parse(stream).path.toLowerCase().endsWith('.m3u8') ||
        pid == null ||
        account == null) {
      return null;
    }
    final certificate = _mediasetCertificate ??= base64.encode(
      await _get(http, _mediaset.certificate, headers),
    );
    return DrmSession(
      url: stream,
      title: title,
      headers: headers,
      drm: DrmInfo([
        DrmConfig(
          DrmSystem.fairplay,
          licenseUrl:
              '${_mediaset.license.replace(queryParameters: {'httpError': 'true', 'form': 'json', 'schema': '1.0', 'releasePid': pid, 'account': 'http://access.auth.theplatform.com/data/Account/$account'})}',
          headers: {
            HttpHeaders.authorizationHeader:
                'Basic ${base64.encode(utf8.encode(':${guest.token}'))}',
          },
          body: jsonEncode({
            'getFairplayLicense': {
              'spcMessage': '{CHA-B64}',
              'releasePid': pid,
            },
          }),
          unwrap: const ['json', 'base64'],
          unwrapPath: 'getFairplayLicenseResponse/ckcResponse',
          certificate: certificate,
          contentId: pid,
        ),
      ], manifest: 'hls'),
    );
  }

  static Map<String, String> _headers(Uri site) => {
    HttpHeaders.userAgentHeader: _safari,
    HttpHeaders.refererHeader: '$site',
  };

  static String _random() => [
    for (var i = 0, r = Random.secure(); i < 32; i++)
      '${const {8, 12, 16, 20}.contains(i) ? '-' : ''}'
          '${r.nextInt(16).toRadixString(16)}',
  ].join();

  Future<String> _text(
    HttpClient http,
    Uri uri,
    Map<String, String> headers,
  ) async => utf8.decode(await _get(http, uri, headers), allowMalformed: true);

  Future<Object?> _post(
    HttpClient http,
    Uri uri,
    Map<String, String> headers,
    Object json,
  ) async => jsonDecode(
    utf8.decode(
      await _get(http, uri, {
        ...headers,
        HttpHeaders.contentTypeHeader: 'application/json',
      }, body: utf8.encode(jsonEncode(json))),
    ),
  );

  Future<List<int>> _get(
    HttpClient http,
    Uri uri,
    Map<String, String> headers, {
    List<int>? body,
  }) async {
    final req = await http.openUrl(body == null ? 'GET' : 'POST', uri);
    headers.forEach(req.headers.set);
    if (body != null) {
      req
        ..contentLength = body.length
        ..add(body);
    }
    final res = await req.answer(const Duration(seconds: 30));
    if (res.statusCode != HttpStatus.ok) {
      throw HttpException('${res.statusCode}');
    }
    final out = BytesBuilder(copy: false);
    await for (final part in res) {
      out.add(part);
      if (out.length > 4 << 20) throw const HttpException('too long');
    }
    return out.takeBytes();
  }
}

/// Where Mediaset's site keeps what its own player asks for.
final class MediasetPlaces {
  const MediasetPlaces([this._test]);

  /// A fake site in the tests.
  final Uri? _test;

  Uri _at(String real) => switch (_test) {
    final t? => t.resolve(Uri.parse(real).path),
    _ => Uri.parse(real),
  };

  String get app => 'web//mediasetplay-web';
  Uri get site => _at('https://mediasetinfinity.mediaset.it/');
  Uri get login => _at(
    'https://api-ott-prod-fe.mediaset.net/PROD/play/idm/anonymous/login/v2.0',
  );
  Uri get check =>
      _at('https://api-ott-prod-fe.mediaset.net/PROD/play/playback/check/v2.0');
  Uri get license =>
      _at('https://fairplay.entitlement.theplatform.eu/fpls/web/FairPlay');
  Uri get certificate => _at(
    'https://static3.mediasetplay.mediaset.it/certs/mediaset-fairplay.cer',
  );
}

/// Visit without an account: the site gives it a day, here it lasts less.
final class _MediasetGuest {
  _MediasetGuest(this.sid, this.token)
    : until = DateTime.now().add(const Duration(hours: 6));

  final String sid;
  final String token;
  final DateTime until;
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
