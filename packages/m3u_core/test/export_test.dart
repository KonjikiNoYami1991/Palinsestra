// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

const _source = '#EXTM3U url-tvg="https://e.example/g.xml"\n'
    '#EXTINF:-1 tvg-id="a.it" tvg-logo="https://l.example/a.png",Canale A\n'
    '#EXTGRP:Notizie\n'
    '#EXTVLCOPT:http-user-agent=Lettore/1.0\n'
    'https://s.example/a.m3u8\n'
    '#EXTINF:-1 tvg-id="b" group-title="Sport",=Canale "B", bis\n'
    '#KODIPROP:inputstream=inputstream.adaptive\n'
    'https://s.example/b.mpd|Referer=https%3A%2F%2Fr.example%2F&Cookie=c%3D1\n';

M3uDocument _doc() => M3uDocument.parseString(_source);

void main() {
  test('originale: identico, e il documento non cambia', () {
    final doc = _doc();
    for (final f in M3uExportFormat.values) {
      exportDocument(doc, f);
    }
    expect(exportDocument(doc, M3uExportFormat.original), _source);
    expect(doc.toText(), _source);
  });

  test('standard: group-title, header VLC, suffisso solo se serve', () {
    final out = M3uDocument.parseString(
        exportDocument(_doc(), M3uExportFormat.standard));
    final [a, b] = out.entries;
    expect(a.attribute('group-title'), 'Notizie');
    expect(a.vlcOptions['http-user-agent'], 'Lettore/1.0');
    expect(a.url, 'https://s.example/a.m3u8');
    expect(b.vlcOptions['http-referrer'], 'https://r.example/');
    expect(b.url, 'https://s.example/b.mpd|Cookie=c%3D1');
    expect(b.kodiProps['inputstream'], 'inputstream.adaptive');
    expect(b.httpHeaders, {'Referer': 'https://r.example/', 'Cookie': 'c=1'});
  });

  test('kodi: tutti gli header nel suffisso, niente EXTVLCOPT http', () {
    final out =
        M3uDocument.parseString(exportDocument(_doc(), M3uExportFormat.kodi));
    final [a, b] = out.entries;
    expect(a.vlcOptions, isEmpty);
    expect(a.url, 'https://s.example/a.m3u8|User-Agent=Lettore%2F1.0');
    expect(a.httpHeaders, {'User-Agent': 'Lettore/1.0'});
    expect(b.httpHeaders, {'Referer': 'https://r.example/', 'Cookie': 'c=1'});
    expect(b.kodiProps['inputstream'], 'inputstream.adaptive');
  });

  test('senza #EXTM3U: le conversioni M3U lo aggiungono', () {
    final doc = M3uDocument.parseString('#EXTINF:-1,X\nhttp://x\n');
    expect(exportDocument(doc, M3uExportFormat.standard),
        startsWith('#EXTM3U\n#EXTINF:-1,X\n'));
  });

  test('json', () {
    final data = jsonDecode(exportDocument(_doc(), M3uExportFormat.json))
        as Map<String, Object?>;
    expect(data['header'], {'url-tvg': 'https://e.example/g.xml'});
    final channels = data['channels'] as List;
    expect(channels, hasLength(2));
    final a = channels[0] as Map;
    expect(a['name'], 'Canale A');
    expect(a['group'], 'Notizie');
    expect(a['headers'], {'User-Agent': 'Lettore/1.0'});
    final b = channels[1] as Map;
    expect(b['url'], 'https://s.example/b.mpd');
    expect(b['kodiProps'], {'inputstream': 'inputstream.adaptive'});
  });

  test('csv: virgolette, formule neutralizzate, numeri intatti', () {
    final lines = exportDocument(_doc(), M3uExportFormat.csv).split('\r\n');
    expect(lines.first,
        'name,group,tvg-id,tvg-name,tvg-logo,tvg-chno,duration,url');
    expect(lines[1],
        'Canale A,Notizie,a.it,,https://l.example/a.png,,-1,https://s.example/a.m3u8');
    expect(lines[2], startsWith('"\'=Canale ""B"", bis",Sport,b,,,,-1,'));
    expect(lines.last, '');
  });
}
