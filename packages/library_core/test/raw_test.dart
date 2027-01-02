// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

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
  test('raw view: entries keep the parent and follow the other fields', () {
    final s = child();
    final text = s.rawText
        .replaceFirst(',Rai 2', ',Rai Due')
        .replaceFirst(
          '#EXTINF:-1 group-title="Sport",Sport Uno\nhttp://a/3\n',
          '',
        )
        .replaceFirst('#EXTM3U\n', '#EXTM3U\n#EXTINF:-1,Mio\nhttp://m/1\n');
    expect(s.applyRawText(text), 1, reason: "Sport Uno removed");
    expect(
      [for (final e in s.document.entries) e.title],
      ['Mio', 'Rai 1 HD', 'Rai Due'],
    );
    expect(s.origins.first, isNull);
    expect(s.origins[2]?.parentId, 'a');
    // The parent changes the group of Rai 2: it arrives, the name stays yours.
    // Sport Uno, removed by hand, does not come back.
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
    // An address changed by hand: the entry becomes independent.
    expect(
      s.applyRawText(s.rawText.replaceFirst('http://a/1', 'http://z/1')),
      1,
    );
    expect(s.origins[1], isNull);
  });

  test('text started before an update: what arrived meanwhile comes back', () {
    final s = child();
    final seen = s.rawText;
    // By hand: Rai 2 renamed and Sport Uno removed. Meanwhile the parent
    // renames Rai 1 HD and adds two channels, one with a name already there.
    final text = seen
        .replaceFirst(',Rai 2', ',Rai Due')
        .replaceFirst(
          '#EXTINF:-1 group-title="Sport",Sport Uno\nhttp://a/3\n',
          '',
        );
    final parents = {
      'a': M3uDocument.parseString(
        '${a1.replaceFirst('Rai 1 HD', 'Rai Uno')}'
        '#EXTINF:-1,Nuovo\nhttp://a/4\n#EXTINF:-1,Rai 2\nhttp://a/5\n',
      ),
    };
    syncDerived(s, parents);
    expect(s.document.entries, hasLength(5));
    s.applyRawText(text, seen: seen);
    expect(
      [for (final e in s.document.entries) e.title],
      ['Rai 1 HD', 'Rai Due'],
    );
    syncDerived(s, parents);
    expect(
      [for (final e in s.document.entries) e.title],
      [
        ...['Rai 1 HD', 'Rai Due'],
        ...['Nuovo', 'Rai 2'],
      ],
    );
  });

  test('export without credentials', () {
    final examples = jsonDecode(
      File('test/strip_links.json').readAsStringSync(),
    ) as List<Object?>;
    for (final e in examples.cast<List<Object?>>()) {
      expect(stripCredentials(e[0]! as String), e[1], reason: '${e[0]}');
    }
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

  test('without credentials: options and catch-up too, not the logos', () {
    final doc = M3uDocument.parseString(
      '#EXTM3U\n'
      '#EXTINF:-1 tvg-logo="http://h/loghi/rai/1.png" '
      'catchup-source="http://h/timeshift/io/pw/60/{utc}/1.ts",Uno\n'
      '#EXTVLCOPT:http-cookies=sid=pw\n'
      'http://h/uno.m3u8\n'
      '#EXTINF:-1,Due\nhttp://h/due.m3u8\n',
    );
    final out = withoutCredentials(doc);
    expect(out.secrets, 1);
    expect(out.document.toText(), isNot(contains('pw')));
    expect(out.document.toText(), contains('http://h/loghi/rai/1.png'));
  });

  test('the playlist as it is seen: order, groups, numbers, hidden ones', () {
    PlaylistSource src(String id) => PlaylistSource(
      id: id,
      name: id,
      kind: SourceKind.url,
      location: 'http://$id/',
    );
    LoadedPlaylist list(String id, String text) =>
        LoadedPlaylist(src(id), M3uDocument.parseString(text));
    final playlists = [
      list(
        'a',
        '#EXTM3U url-tvg="http://g/x.xml"\r\n'
            '#EXTINF:-1 strano="1" group-title="ITA | News",Rai 1\r\n'
            '#KODIPROP:p=v\r\nhttp://a/1\r\n'
            '#EXTINF:-1 group-title="Shop",Vendo\r\nhttp://a/2\r\n'
            '#EXTINF:-1 group-title="Sport",Gol\r\nhttp://a/3\r\n'
            '#EXTINF:-1 group-title="Sport",Rete\r\nhttp://a/4',
      ),
      list('b', '#EXTM3U\n#EXTINF:-1 group-title="Sport",Altro\nhttp://b/1\n'),
    ];
    for (final all in [playlists, playlists.take(1).toList()]) {
      const sport = SourceRule(
        action: RuleAction.renameGroup,
        pattern: 'Sport',
        target: 'Calcio',
      );
      const shop = SourceRule(action: RuleAction.hideGroup, pattern: 'Shop');
      final library = const LibraryBuilder(
        LibraryRules(
          sourceRules: {
            'a': [sport, shop],
          },
        ),
      ).build(all);
      final top = library.root.groups.firstWhere(
        (g) => g.unit == 'a',
        orElse: () => library.root,
      );
      final calcio = top.groups.firstWhere((g) => g.name == 'Calcio');
      final rete = calcio.channels.firstWhere((c) => c.name == 'Rete');
      final text = documentAsSeen(
        library,
        'a',
        groupOrder: {
          top.pathKey: [calcio.key],
        },
        numbers: {rete.key.value: 7},
      ).toText();
      expect(
        text,
        '#EXTM3U url-tvg="http://g/x.xml"\n'
        '#EXTINF:-1 group-title="Calcio",Gol\nhttp://a/3\n'
        '#EXTINF:-1 group-title="Calcio" tvg-chno="7",Rete\nhttp://a/4\n'
        '#EXTINF:-1 strano="1" group-title="ITA | News",Rai 1\n'
        '#KODIPROP:p=v\nhttp://a/1\n',
      );
    }
  });

  test('guide matching: certain, approximate, never different numbers', () {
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
    expect(by.containsKey(1), isFalse, reason: 'Rai 3 is not Rai 2');
    expect(by[2]?.id, 'SportItaliaHD.it');
    expect(by[2]?.sure, isFalse);
    expect(by.containsKey(3), isFalse, reason: 'tvg-id already known');
    expect(s.setTvgIds({for (final g in got) g.index: g.id}), got.length);
    expect(s.document.entries.first.tvgId, 'Rai1.it');
  });
}
