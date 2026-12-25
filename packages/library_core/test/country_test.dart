// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

void main() {
  Set<String> of(String extinf, [String url = 'http://1.2.3.4/x']) =>
      countriesOf(
        const LibraryBuilder()
            .build([
              LoadedPlaylist(
                const PlaylistSource(
                  id: 'a',
                  name: 'a',
                  kind: SourceKind.url,
                  location: '',
                ),
                M3uDocument.parseString('#EXTM3U\n#EXTINF:-1$extinf\n$url\n'),
              ),
            ])
            .allChannels
            .single
            .primary,
      );

  test('Paese di un canale', () {
    expect(of(' tvg-country="CH;IT",RSI'), {'ch', 'it'});
    expect(of(' tvg-id="RSILa1.ch@SD",RSI LA 1'), {'ch'});
    expect(of(',UK: BBC One'), {'gb'});
    expect(of(' group-title="Télé | Suisse",RTS 1'), {'ch'});
    expect(of(',RSI', 'plugin://plugin.video.wltvhelper/play/rsi/RSI LA 1'), {
      'ch',
    });
    expect(of(',Uno', 'https://live.esempio.de/x.m3u8'), {'de'});
    expect(of(',Film in prima visione'), isEmpty);
    expect(of(',Italia Francia, la partita'), isEmpty);
    expect(of(',Uno', 'https://live.esempio.is/x.m3u8'), isEmpty);
  });

  test('Paese di una VPN', () {
    expect(countryOfVpn('x', 'ch305.esempio.com:1194'), 'ch');
    expect(countryOfVpn('x', 'uk-lon.esempio.com:1194'), 'gb');
    expect(countryOfVpn('Svizzera', '9.9.9.9:1194'), 'ch');
    expect(countryOfVpn('it-mil.prod_udp', '9.9.9.9:1194'), 'it');
    expect(countryOfVpn('VPN di casa', 'casa.esempio.org:51820'), isNull);
    expect(countryName('gb'), 'Regno Unito');
  });

  test('blocco per Paese: dichiarato, possibile, no', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) async {
      final code = int.parse(r.uri.pathSegments.first);
      r.response.statusCode = r.headers.value('referer') == 'ok' ? 200 : code;
      r.response.write(r.uri.queryParameters['t'] ?? 'x');
      await r.response.close();
    });
    final probe = StreamProbe();
    addTearDown(probe.close);
    Future<CountryBlock> block(String path) async =>
        (await probe.probe('http://127.0.0.1:${server.port}/$path'))
            .countryBlock;
    expect(await block('451'), CountryBlock.declared);
    expect(
      await block('403?t=Not+available+in+your+country'),
      CountryBlock.declared,
    );
    expect(
      await block('404?t=Contenuto+non+disponibile+nel+tuo+Paese'),
      CountryBlock.declared,
    );
    expect(await block('403'), CountryBlock.maybe);
    for (final code in [401, 404, 500, 200]) {
      expect(await block('$code'), CountryBlock.no, reason: '$code');
    }
    final r = await probe.probe(
      'http://127.0.0.1:${server.port}/403',
      headers: {'Referer': 'ok'},
    );
    expect(r.status.isAlive, isTrue);
  });
}
