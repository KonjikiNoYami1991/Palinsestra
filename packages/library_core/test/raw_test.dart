// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

const a1 =
    '#EXTM3U\n'
    '#EXTINF:-1 group-title="News",Rai 1 HD\nhttp://a/1\n'
    '#EXTINF:-1 group-title="News",Rai 2\nhttp://a/2\n'
    '#EXTINF:-1 group-title="Sport",Sport Uno\nhttp://a/3\n';

DerivedState child() {
  final s = DerivedState.empty('c', [const ParentLink('a')]);
  syncDerived(s, {'a': M3uDocument.parseString(a1)});
  return s;
}

void main() {
  test('vista grezza: le voci tengono la madre e seguono gli altri campi', () {
    final s = child();
    final text = s.rawText
        .replaceFirst(',Rai 2', ',Rai Due')
        .replaceFirst(
          '#EXTINF:-1 group-title="Sport",Sport Uno\nhttp://a/3\n',
          '',
        )
        .replaceFirst('#EXTM3U\n', '#EXTM3U\n#EXTINF:-1,Mio\nhttp://m/1\n');
    expect(s.applyRawText(text), 1, reason: "Sport Uno tolto");
    expect(
      [for (final e in s.document.entries) e.title],
      ['Mio', 'Rai 1 HD', 'Rai Due'],
    );
    expect(s.origins.first, isNull);
    expect(s.origins[2]?.parentId, 'a');
    // La madre cambia il gruppo di Rai 2: arriva, il nome resta il tuo.
    // Sport Uno, tolto a mano, non torna.
    syncDerived(s, {
      'a': M3uDocument.parseString(
        a1.replaceFirst('"News",Rai 2', '"Generalisti",Rai 2'),
      ),
    });
    expect(
      [for (final e in s.document.entries) e.title],
      ['Mio', 'Rai 1 HD', 'Rai Due'],
    );
    expect(s.document.entries[2].group, 'Generalisti');
    // Un indirizzo cambiato a mano: la voce diventa autonoma.
    expect(
      s.applyRawText(s.rawText.replaceFirst('http://a/1', 'http://z/1')),
      1,
    );
    expect(s.origins[1], isNull);
  });

  test('esportazione senza credenziali', () {
    expect(
      stripCredentials('http://h:8080/live/io/segreta/123.ts'),
      'http://h:8080/live/xxx/xxx/123.ts',
    );
    expect(
      stripCredentials('http://h:8080/io/segreta/123'),
      'http://h:8080/xxx/xxx/123',
    );
    expect(
      stripCredentials('https://io:pw@h/x.m3u8?Token=abc&q=1|Cookie=k'),
      'https://h/x.m3u8?Token=xxx&q=1|Cookie=xxx',
    );
    expect(stripCredentials('http://h/a/b.m3u8'), 'http://h/a/b.m3u8');
    final doc = M3uDocument.parseString(
      '#EXTM3U url-tvg="http://h/xmltv.php?username=io&password=pw"\n'
      '#EXTINF:-1,Uno\nhttp://h/live/io/pw/1.ts\n',
    );
    final out = exportText(doc);
    expect(out, isNot(contains('pw')));
    expect(out, contains('username=xxx&password=xxx'));
    expect(exportText(doc, withCredentials: true), doc.toText());
    expect(doc.entries.single.url, 'http://h/live/io/pw/1.ts');
  });

  test('abbinamento alla guida: sicuro, approssimato, mai numeri diversi', () {
    final s = DerivedState.empty('c', const []);
    s
      ..addNewEntry(title: 'Rai 1 HD', url: 'http://a/1')
      ..addNewEntry(title: 'Rai 3', url: 'http://a/3')
      ..addNewEntry(title: 'Sportitalia', url: 'http://a/4')
      ..addNewEntry(title: 'Noto', url: 'http://a/5')
      ..editEntry(3, {'attr:tvg-id': 'noto.it'});
    final got = suggestTvgIds(editorRows(s), [
      (id: 'Rai1.it', names: ['Rai 1']),
      (id: 'Rai2.it', names: ['Rai 2']),
      (id: 'SportItaliaHD.it', names: ['Sport Italia Live']),
      (id: 'noto.it', names: ['Noto']),
    ]);
    final by = {for (final g in got) g.index: g};
    expect(by[0]?.id, 'Rai1.it');
    expect(by[0]?.sure, isTrue);
    expect(by.containsKey(1), isFalse, reason: 'Rai 3 non è Rai 2');
    expect(by[2]?.id, 'SportItaliaHD.it');
    expect(by[2]?.sure, isFalse);
    expect(by.containsKey(3), isFalse, reason: 'tvg-id già noto');
    expect(s.setTvgIds({for (final g in got) g.index: g.id}), got.length);
    expect(s.document.entries.first.tvgId, 'Rai1.it');
  });
}
