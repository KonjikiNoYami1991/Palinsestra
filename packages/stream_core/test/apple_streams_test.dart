// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

void main() {
  const la7 = 'plugin://plugin.video.wltvhelper/?play/la7/La7';

  test('only the channels whose site gives an Apple stream', () {
    expect(AppleStreams.knows(la7), isTrue);
    expect(AppleStreams.knows('$la7|User-Agent=x'), isTrue);
    expect(AppleStreams.knows(la7.replaceAll('La7', 'La7d')), isTrue);
    expect(AppleStreams.knows(la7.replaceAll('/la7/', '/rai/')), isFalse);
    expect(AppleStreams.knows('${la7}x%'), isFalse);
    expect(AppleStreams.knows('https://www.la7.it/'), isFalse);
  });

  test('address, certificate and a new token, as the site says', () async {
    final site = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => site.close(force: true));
    final at = 'http://127.0.0.1:${site.port}';
    final asked = <String>[];
    var changed = false;
    site.listen((r) async {
      asked.add('${r.uri}');
      r.response.write(switch (r.uri.path) {
        '/dirette/la7' when changed => '<html></html>',
        '/dirette/la7' =>
          r'x\"drmContentId\":\"1\",\"drmLicenseServer\":\"com.widevine.alpha|'
              '$at/w;fairplay|$at/f;fairplaycertificateUri|$at/c'
              r'\",\"drmTokenEndpoint\":\"'
              '$at/t'
              r'\",\"mainLiveUrl\":\"'
              '$at/a.mpd|$at/a.m3u8'
              r'\"',
        '/c' => 'cert',
        _ => '{"preAuthToken":"t${asked.length}"}',
      });
      await r.response.close();
    });
    AppleStreams streams() =>
        AppleStreams(client: HttpClient.new, la7: Uri.parse('$at/dirette/'));
    final all = streams();
    final s = (await all.find(la7, title: 'La7'))!;
    final c = s.drm.configs.single;
    expect((s.url, s.title, s.forApple), ('$at/a.m3u8', 'La7', true));
    expect((c.system, c.licenseUrl), (DrmSystem.fairplay, '$at/f'));
    expect(c.certificate, base64.encode(utf8.encode('cert')));
    expect(c.headers, {'PreAuthorization': 't3'});
    expect(asked.last, '/t?id=1&contentType=LIVE');
    // The page is remembered for a while, the token never.
    final again = (await all.find(la7))!;
    expect(again.drm.configs.single.headers['PreAuthorization'], 't4');
    // The site has changed: the usual route remains.
    changed = true;
    expect(await streams().find(la7), isNull);
  });
}
