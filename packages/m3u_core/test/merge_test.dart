// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

final _a = M3uDocument.parseString(
    '#EXTM3U x-tvg-url="https://e.example/1.xml" catchup="default"\n'
    '#EXTINF:-1 tvg-id="Rai1.it" novita="x",Rai 1\n'
    '#KODIPROP:inputstream=inputstream.adaptive\n'
    'https://S.example/rai1.m3u8\n'
    '#EXTINF:-1 tvg-id="rai1.it",Rai 1 HD\n'
    'https://s.example/rai1hd.m3u8\n');

final _b = M3uDocument.parseString(
    '#EXTM3U url-tvg="https://e.example/1.xml,https://e.example/2.xml" catchup="altro"\r\n'
    '#EXTINF:-1 tvg-id="rai1.IT",Rai Uno\r\n'
    'https://s.example/rai1.m3u8|User-Agent=X\r\n'
    '#EXTINF:-1,Rai 2\r\n'
    'https://u:Pw@s.example/rai2\r\n'
    '#EXTINF:-1,Rai 2 bis\r\n'
    'https://u:pw@s.example/rai2\r\n');

List<String> _titles(M3uMergeResult r) =>
    [for (final e in r.document.entries) e.title];

void main() {
  test('per indirizzo: host senza maiuscole, credenziali sì', () {
    final r = mergeDocuments([_a, _b]);
    expect(_titles(r), ['Rai 1', 'Rai 1 HD', 'Rai 2', 'Rai 2 bis']);
    expect(r.skipped.single.source, 1);
    expect(r.skipped.single.entry.title, 'Rai Uno');
  });

  test('per tvg-id, entrambi, nessuno', () {
    expect(_titles(mergeDocuments([_a, _b], dedup: M3uMergeDedup.tvgId)),
        ['Rai 1', 'Rai 2', 'Rai 2 bis']);
    expect(_titles(mergeDocuments([_a, _b], dedup: M3uMergeDedup.urlOrTvgId)),
        ['Rai 1', 'Rai 2', 'Rai 2 bis']);
    expect(mergeDocuments([_a, _b], dedup: M3uMergeDedup.none).document.entries,
        hasLength(5));
  });

  test('canali copiati intatti, intestazione riunita, originali fermi', () {
    final before = _a.toText();
    final doc = mergeDocuments([_a, _b]).document;
    expect(_a.toText(), before);
    expect(
        doc.toText(),
        '#EXTM3U catchup="default" '
        'x-tvg-url="https://e.example/1.xml,https://e.example/2.xml"\n'
        '#EXTINF:-1 tvg-id="Rai1.it" novita="x",Rai 1\n'
        '#KODIPROP:inputstream=inputstream.adaptive\n'
        'https://S.example/rai1.m3u8\n'
        '#EXTINF:-1 tvg-id="rai1.it",Rai 1 HD\n'
        'https://s.example/rai1hd.m3u8\n'
        '#EXTINF:-1,Rai 2\n'
        'https://u:Pw@s.example/rai2\n'
        '#EXTINF:-1,Rai 2 bis\n'
        'https://u:pw@s.example/rai2\n');
    // Editing the merge does not touch the starting playlists.
    doc.entries.first.title = 'Cambiato';
    expect(_a.entries.first.title, 'Rai 1');
  });

  test('nessuna playlist: solo #EXTM3U', () {
    expect(mergeDocuments([]).document.toText(), '#EXTM3U\n');
  });
}
