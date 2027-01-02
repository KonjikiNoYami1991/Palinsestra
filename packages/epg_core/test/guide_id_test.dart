// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:epg_core/epg_core.dart';
import 'package:test/test.dart';

String? find(List<String> guide, String id) {
  final ids = GuideIds();
  guide.forEach(ids.add);
  return ids.find(id);
}

String programme(String channel, String start, String stop, String title) =>
    '<programme channel="$channel" start="$start +0000" stop="$stop +0000">'
    '<title>$title</title></programme>';

Future<EpgImportStats> load(EpgStore store, String source, String body) =>
    store.import(
      source,
      const XmltvReader().read(Stream.value(utf8.encode('<tv>$body</tv>'))),
    );

void main() {
  test('ids spelled in another way', () {
    expect(find(['Rai 1'], 'rai1'), 'rai 1');
    expect(find(['Rai 1', 'RAI1'], 'rai1'), 'rai1');
    expect(find(['Mediaset.20.it'], 'mediaset20'), 'mediaset.20.it');
    // The free services, with and without their `Tv`.
    expect(find(['PlutoAnime.it'], 'PlutoTvAnime.it'), 'plutoanime.it');
    expect(find(['SamsungPlutoTvFilm.it'], 'PlutoTvFilm.it'), isNull);
    expect(find(['Anime.it'], 'PlutoTvAnime.it'), isNull);
    expect(find(['Rai1.it'], 'Rai 1.IT'), 'rai1.it');
    expect(find(['RTL 102.5 TV'], 'rtl102.5tv'), 'rtl 102.5 tv');
    expect(find(['Первый канал'], 'первыйканал'), 'первый канал');
  });

  test('the name the guide shows', () {
    final ids = GuideIds()
      ..add('RaiNews.it')
      ..addName('RaiNews.it', 'Rai News 24')
      ..add('a1')
      ..addName('a1', 'Same')
      ..add('a2')
      ..addName('a2', 'Same')
      ..add('Rai1Plus1.it')
      ..addName('Rai1Plus1.it', 'Rai 1 +1');
    expect(ids.find('rainews24'), 'rainews.it');
    expect(ids.find('same'), isNull);
    expect(ids.find('rai1'), isNull);
    expect(ids.find('rai1+1'), 'rai1plus1.it');
    expect(find(['20Mediaset.it'], 'mediaset20'), '20mediaset.it');
  });

  test('different channels stay different', () {
    const guide = [
      'Rai 1 +1', 'Rai 1 HD', 'Rai 3 TGR Lazio', 'Rai 2', 'Rete 4 4K', //
      'RTL 1025', 'A&E',
    ];
    for (final id in ['rai1', 'rai3', 'rete44k', 'rtl102.5', 'ae']) {
      expect(find(guide, id), isNull, reason: id);
    }
    // Another country, or more than one to choose from.
    expect(find(['Rai1.fr'], 'rai1.it'), isNull);
    expect(find(['Rai 1'], 'rai1.it'), isNull);
    expect(find(['One.it', 'One.de'], 'one'), isNull);
    // Numbers only: the guide's 20 is not the list's channel number 20.
    expect(find(['20.it'], '20'), isNull);
    expect(find(['1 0'], '10'), isNull);
  });

  group('store', () {
    late EpgStore store;
    setUp(() => store = EpgStore.inMemory());
    tearDown(() => store.close());
    final at = DateTime.utc(2026, 12, 31, 20, 30);
    final from = DateTime.utc(2026, 12, 31), to = DateTime.utc(2027);

    test('the playlist and the guide spell the id differently', () async {
      await load(
        store,
        'a',
        '<channel id="Rai 1"><display-name>First</display-name>'
            '<icon src="https://logo.example/1.png"/></channel>'
            '${programme('Rai 1', '20261231200000', '20261231210000', 'News')}',
      );
      await load(
        store,
        'b',
        programme('Rai1.it', '20261231210000', '20261231220000', 'Film') +
            programme('Rai1.it', '20261231200000', '20261231210000', 'Other'),
      );
      expect(store.programmes('rai1', from: from, to: to).map((p) => p.title), [
        'News',
        'Film',
      ]);
      expect(store.nowNext('rai1', at).now?.title, 'News');
      expect(store.nowNext('first', at).now?.title, 'News');
      expect(store.nowNext('rai1', at).next?.title, 'Film');
      expect(store.nowNext('rai1', at, source: 'b').now?.title, 'Other');
      final found = await store.search(
        'news',
        from: from,
        to: to,
        test: (p) => p.title == 'News',
        channels: {'rai1', 'rai2'},
      );
      expect(found.single.channelId, 'rai1');
      expect(store.icons(['rai1', 'rai2']), {
        'rai1': 'https://logo.example/1.png',
      });
      expect(
        (await store.guideEnds(wanted: ['rai1']))['rai1'],
        DateTime.utc(2026, 12, 31, 22),
      );
      store.removeSource('a');
      expect(store.nowNext('rai1', at).now?.title, 'Other');
      expect(store.icons(['rai1']), isEmpty);
    });

    test('a channel repeated in different case counts once', () async {
      final stats = await load(
        store,
        'a',
        '<channel id="Iris"/><channel id="IRIS"/>'
            '${programme('Iris', '20261231200031', '20261231210000', 'Kojak')}'
            '${programme('IRIS', '20261231200000', '20261231210000', 'Kojak')}'
            // Not declared: just written carelessly.
            '${programme('iris', '20261231210000', '20261231220000', 'Film')}',
      );
      expect(stats.duplicates, 1);
      expect(store.programmes('iris', from: from, to: to).map((p) => p.title), [
        'Kojak',
        'Film',
      ]);
    });
  });
}
