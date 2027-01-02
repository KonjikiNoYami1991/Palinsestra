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
    final c5 = la7.replaceAll('la7/La7', r'mediaset/$C5');
    expect(AppleStreams.knows(c5), isTrue);
    expect(AppleStreams.knows(c5.replaceAll(r'$', '')), isFalse);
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

  test('Mediaset: a visitor without an account, as on its site', () async {
    final site = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => site.close(force: true));
    final at = 'http://127.0.0.1:${site.port}';
    final asked = <String>[];
    var abroad = false;
    site.listen((r) async {
      final body = await utf8.decodeStream(r);
      asked.add(
        '${r.uri.path.split('/').lastWhere((p) => p.isNotEmpty)} '
        '${r.headers.value('authorization')} $body',
      );
      r.response.write(switch (r.uri.path) {
        final p when p.contains('login') =>
          '{"response":{"sid":"s","beToken":"tok"}}',
        final p when p.contains('check') =>
          '{"response":{"mediaSelector":{"url":"$at/media","formats":"M3U"}}}',
        '/media' when abroad =>
          '<ref src="$at/no.mp4"><param name="isException" value="true"/>',
        '/media' =>
          '<ref src="$at/c5.m3u8?a=1&amp;b=2" security="x"><param '
              'name="trackingData" value="aid=27|ci=1|pid=PID|d=1"/></ref>',
        _ => 'cert',
      });
      await r.response.close();
    });
    final all = AppleStreams(
      client: HttpClient.new,
      mediaset: MediasetPlaces(Uri.parse('$at/')),
    );
    final link = la7.replaceAll('la7/La7', r'mediaset/$C5');
    final s = (await all.find(link))!;
    expect(s.url, '$at/c5.m3u8?a=1&b=2');
    expect(asked[1], contains('Bearer tok {"channelCode":"C5"'));
    final c = s.drm.configs.single;
    expect(c.contentId, 'PID');
    expect(
      Uri.parse(c.licenseUrl!).queryParameters,
      containsPair('releasePid', 'PID'),
    );
    expect(c.licenseUrl, contains('Account%2F27'));
    expect(
      utf8.decode(licenseBody(c, const LicenseChallenge([1, 2, 3]))),
      '{"getFairplayLicense":{"spcMessage":"AQID","releasePid":"PID"}}',
    );
    expect(
      licenseFrom(
        c,
        utf8.encode('{"getFairplayLicenseResponse":{"ckcResponse":"AAH6"}}'),
      ),
      [0, 1, 250],
    );
    // Where it does not broadcast: the usual route, which says why.
    abroad = true;
    expect(await all.find(link), isNull);
    expect(
      asked.where((a) => a.startsWith('v2.0') && a.contains('client_id')),
      hasLength(1),
    );
  });
}
