// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

const _kid = '000102030405060708090a0b0c0d0e0f';
const _key = '00112233445566778899aabbccddeeff';

DrmInfo? _drm(List<String> props) => drmOf(
  M3uDocument.parse(
    utf8.encode(
      '#EXTM3U\n#EXTINF:-1,Uno\n'
      '${props.map((p) => '#KODIPROP:$p\n').join()}'
      'https://cdn.example/x.mpd\n',
    ),
  ).entries.single,
);

DrmConfig _one(List<String> props) => _drm(props)!.configs.single;

void main() {
  test('canale in chiaro, HLS con AES-128 e "none" non sono DRM', () {
    expect(_drm([]), isNull);
    expect(_drm(['inputstream=inputstream.adaptive']), isNull);
    expect(_drm(['inputstream.adaptive.manifest_type=mpd']), isNull);
    expect(_drm(['inputstream.adaptive.license_type=none']), isNull);
    expect(_drm(['inputstream.adaptive.drm={"none":{}}']), isNull);
  });

  test(
    'license_type e license_key: indirizzo, intestazioni, corpo, risposta',
    () {
      final c = _one([
        'inputstream.adaptive.license_type=com.widevine.alpha',
        'inputstream.adaptive.license_key=https://lic.example/w?a=1|'
            'User-Agent=Uno%2F1.0&X-Token=a%3Db|'
            '{"c":"b{SSM}","s":"B{SID}","k":"R{KID}"}|JBlicense;hdcp',
        'inputstream.adaptive.server_certificate=Q0VSVA==',
      ]);
      expect(c.system, DrmSystem.widevine);
      expect(c.licenseUrl, 'https://lic.example/w?a=1');
      expect(c.headers, {'User-Agent': 'Uno/1.0', 'X-Token': 'a=b'});
      expect(c.body, '{"c":"{CHA-B64}","s":"{SID-B64U}","k":"{KID-UUID}"}');
      expect(c.unwrap, ['json', 'base64']);
      expect(c.unwrapPath, 'license');
      expect(c.certificate, 'Q0VSVA==');
    },
  );

  test('forma più comune: R{SSM} e R sono il comportamento normale', () {
    for (final tail in ['', '||R{SSM}|', '||R{SSM}|R']) {
      final c = _one([
        'inputstream.adaptive.license_type=com.widevine.alpha',
        'inputstream.adaptive.license_key=https://lic.example/w$tail',
      ]);
      expect(c.licenseUrl, 'https://lic.example/w');
      expect(c.body, isNull);
      expect(c.unwrap, isEmpty);
    }
  });

  test('drm_legacy', () {
    final c = _one([
      'inputstream.adaptive.drm_legacy='
          'com.microsoft.playready|https://lic.example/p|X-A=1',
    ]);
    expect(c.system, DrmSystem.playready);
    expect(c.licenseUrl, 'https://lic.example/p');
    expect(c.headers, {'X-A': '1'});
    // PlayReady può avere l'indirizzo nel manifest.
    expect(
      _one(['inputstream.adaptive.drm_legacy=com.microsoft.playready'])
          .licenseUrl,
      isNull,
    );
  });

  test('drm (JSON): più sistemi in ordine di priorità', () {
    final d = _drm([
      'inputstream.adaptive.drm=${jsonEncode({
        'com.widevine.alpha': {
          'priority': 2,
          'license': {
            'server_url': 'https://lic.example/w',
            'req_params': '?x=1',
            'req_data': base64.encode(utf8.encode('{"c":"{CHA-B64}"}')),
            'wrapper': 'base64',
            'unwrapper': 'base64,json,base64',
            'unwrapper_params': {'path_data': 'a/b'},
          },
        },
        'com.microsoft.playready': {'priority': 1},
      })}',
      'inputstream.adaptive.manifest_type=mpd',
      'inputstream.adaptive.common_headers=Referer=https%3A%2F%2Fa.example',
      'inputstream.adaptive.stream_headers=X-S=1',
    ])!;
    expect(d.label, 'PlayReady o Widevine');
    expect(d.manifest, 'dash');
    expect(d.manifestHeaders, {'Referer': 'https://a.example'});
    expect(d.streamHeaders, {'Referer': 'https://a.example', 'X-S': '1'});
    final w = d.configs.last;
    expect(w.licenseUrl, 'https://lic.example/w?x=1');
    expect(w.body, '{"c":"{CHA-B64}"}');
    expect(w.wrap, ['base64']);
    expect(w.unwrap, ['base64', 'json', 'base64']);
    expect(w.unwrapPath, 'a/b');
    // Andata e ritorno verso le finestre staccate.
    expect(DrmInfo.fromJson(jsonDecode(jsonEncode(d)))!.toJson(), d.toJson());
  });

  test('ClearKey: coppie, JSON, JWK, data: e server', () {
    String b64(String hex) => base64Url
        .encode([
          for (var i = 0; i < 32; i += 2)
            int.parse(hex.substring(i, i + 2), radix: 16),
        ])
        .replaceAll('=', '');
    final jwk = jsonEncode({
      'keys': [
        {'kty': 'oct', 'kid': b64(_kid), 'k': b64(_key)},
      ],
    });
    for (final value in [
      '$_kid:$_key',
      '{"$_kid":"$_key"}',
      jwk,
      'data:application/json;base64,${base64.encode(utf8.encode(jwk))}',
    ]) {
      expect(
        _one([
          'inputstream.adaptive.license_type=clearkey',
          'inputstream.adaptive.license_key=$value',
        ]).keys,
        {_kid: _key},
        reason: value,
      );
    }
    final server = _one([
      'inputstream.adaptive.drm_legacy=org.w3.clearkey|https://lic.example/c',
    ]);
    expect(server.keys, isEmpty);
    expect(server.licenseUrl, 'https://lic.example/c');
  });

  test('sistema sconosciuto: si sa che è protetto e come si chiama', () {
    final d = _drm([
      'inputstream.adaptive.license_type=com.huawei.wiseplay',
      'inputstream.adaptive.license_key=https://lic.example/h',
    ])!;
    expect(d.configs, isEmpty);
    expect(d.label, 'com.huawei.wiseplay');
  });

  test('risposta del sidecar WorldLiveTV', () {
    final s = ResolvedStream.fromJson({
      'url': 'https://cdn.example/m',
      'manifest': 'dash',
      'drm': {
        'system': 'widevine',
        'license_key': 'https://lic.example/w|A=1|R{SSM}|',
      },
    });
    expect(s.drm!.manifest, 'dash');
    expect(s.drm!.configs.single.licenseUrl, 'https://lic.example/w');
    expect(s.drm!.configs.single.headers, {'A': '1'});
    expect(
      ResolvedStream.fromJson({'url': 'https://cdn.example/m'}).drm,
      isNull,
    );
  });
}
