// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:epg_core/epg_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

const sample = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE tv SYSTEM "xmltv.dtd">
<tv generator-info-name="test">
  <!-- commento -->
  <channel id="rai1.it">
    <display-name lang="it">Rai 1</display-name>
    <display-name>Rai 1 HD</display-name>
    <icon src="https://example.org/rai1.png"/>
    <url>https://example.org</url>
    <lcn>1</lcn>
  </channel>
  <channel id="vuoto.it"/>
  <channel><display-name>Senza id</display-name></channel>
  <programme start="20261217200000 +0100" stop="20261217203000 +0100" channel="rai1.it">
    <title lang="it">Tg1 &amp; Meteo</title>
    <sub-title lang="it"><![CDATA[Edizione <serale>]]></sub-title>
    <desc lang="it">Notizie.</desc>
    <category lang="it">Notiziario</category>
    <episode-num system="onscreen">S1 E2</episode-num>
    <icon src="https://example.org/tg1.png"/>
    <rating system="AGCOM"><value>T</value></rating>
    <credits><presenter>Qualcuno</presenter></credits>
  </programme>
  <programme start="20261217203000 +0100" channel="rai1.it">
    <title>Film</title>
  </programme>
  <programme start="20261217223000 +0100" stop="20261217233000 +0100" channel="rai1.it">
    <title>Ultimo</title>
  </programme>
  <programme start="non valido" channel="rai1.it"><title>Scartato</title></programme>
  <programme start="20261217200000" channel=""><title>Scartato</title></programme>
</tv>
''';

/// Splits [bytes] into chunks of [size] bytes to simulate the network.
Stream<List<int>> chunked(List<int> bytes, int size) async* {
  for (var i = 0; i < bytes.length; i += size) {
    yield bytes.sublist(i, i + size > bytes.length ? bytes.length : i + size);
  }
}

Future<List<XmltvItem>> readAll(List<int> bytes, {int chunk = 1 << 16}) =>
    const XmltvReader().read(chunked(bytes, chunk)).toList();

DateTime utc(
  int y, [
  int mo = 1,
  int d = 1,
  int h = 0,
  int mi = 0,
  int s = 0,
]) => DateTime.utc(y, mo, d, h, mi, s);

void main() {
  group('XMLTV times', () {
    test('valid forms', () {
      expect(parseXmltvTime('20261217200000 +0100'), utc(2026, 12, 17, 19));
      expect(parseXmltvTime('20261217200000 -0230'), utc(2026, 12, 17, 22, 30));
      expect(parseXmltvTime('20261217200000+01:00'), utc(2026, 12, 17, 19));
      expect(parseXmltvTime('202612172000'), utc(2026, 12, 17, 20));
      expect(parseXmltvTime('20261217'), utc(2026, 12, 17));
      expect(parseXmltvTime('20261217200000 UTC'), utc(2026, 12, 17, 20));
      expect(parseXmltvTime('20261217200000Z'), utc(2026, 12, 17, 20));
      expect(
        parseXmltvTime(
          '20261217200000',
          defaultOffset: const Duration(hours: 1),
        ),
        utc(2026, 12, 17, 19),
      );
      for (final v in [
        '20261217200000 CET',
        '20261217200000 +1',
        '20261217200000 +01',
        '20261217200000 GMT+1',
        '2026-12-17T20:00:00+01:00',
        '2026-12-17 19:00:00',
        '2026-12-17T19:00:00.000Z',
      ]) {
        expect(parseXmltvTime(v), utc(2026, 12, 17, 19), reason: v);
      }
      expect(parseXmltvTime('20261231240000'), utc(2027));
      // The explicit time zone wins over the default one.
      expect(
        parseXmltvTime(
          '20261217200000 +0000',
          defaultOffset: const Duration(hours: 1),
        ),
        utc(2026, 12, 17, 20),
      );
    });

    test('invalid forms', () {
      for (final v in [
        null,
        '',
        'abc',
        '20261317000000',
        '20260431000000',
        '20261217250000',
        '2026121720000 +01',
        '20261217240100',
        '20261217200000 XYZ',
      ]) {
        expect(parseXmltvTime(v), isNull, reason: '$v');
      }
    });

    test('tvg-shift', () {
      expect(parseTvgShift('+1'), const Duration(hours: 1));
      expect(parseTvgShift('-2.5'), const Duration(hours: -2, minutes: -30));
      expect(parseTvgShift('1,5'), const Duration(minutes: 90));
      expect(parseTvgShift(null), Duration.zero);
      expect(parseTvgShift('x'), Duration.zero);
      expect(parseTvgShift('1000'), Duration.zero);
    });
  });

  group('gzip', () {
    final plain = utf8.encode(sample);
    final packed = gzip.encode(plain);

    test('recognised by the magic bytes, even in 1-byte chunks', () async {
      for (final size in [1, 7, 1 << 16]) {
        final out = await decompress(chunked(packed, size)).toList();
        expect(out.expand((c) => c).toList(), plain);
      }
    });

    test('plain text passes unchanged', () async {
      final out = await decompress(chunked(plain, 1)).toList();
      expect(out.expand((c) => c).toList(), plain);
      expect(await decompress(const Stream.empty()).toList(), isEmpty);
    });

    test('the reader accepts .xml.gz', () async {
      expect((await readAll(packed, chunk: 3)).length, 5);
    });
  });

  group('reader', () {
    late List<XmltvItem> items;
    setUpAll(() async => items = await readAll(utf8.encode(sample)));

    test('channels', () {
      final ch = items.whereType<EpgChannel>().toList();
      expect(ch.map((c) => c.id), ['rai1.it', 'vuoto.it']);
      expect(ch[0].displayNames, [
        const EpgText('Rai 1', lang: 'it'),
        const EpgText('Rai 1 HD'),
      ]);
      expect(ch[0].icons, ['https://example.org/rai1.png']);
      expect(ch[0].urls, ['https://example.org']);
      expect(ch[0].extra, ['<lcn>1</lcn>']);
    });

    test('programmes', () {
      final p = items.whereType<EpgProgramme>().toList();
      expect(p.length, 3);
      final tg = p.first;
      expect(tg.channelId, 'rai1.it');
      expect(tg.start, utc(2026, 12, 17, 19));
      expect(tg.stop, utc(2026, 12, 17, 19, 30));
      expect(tg.title, 'Tg1 & Meteo');
      expect(tg.subTitles.single.value, 'Edizione <serale>');
      expect(tg.descriptions.single, const EpgText('Notizie.', lang: 'it'));
      expect(tg.categories.single.value, 'Notiziario');
      expect(tg.episodeNums.single, const EpgText('S1 E2', lang: 'onscreen'));
      expect(tg.icons, ['https://example.org/tg1.png']);
      expect(tg.ratings.single, const EpgText('T', lang: 'AGCOM'));
      expect(tg.extra.single, contains('<presenter>Qualcuno</presenter>'));
      expect(p[1].stop, isNull);
    });

    test('discards reported', () async {
      final skipped = <String>[];
      await XmltvReader(onSkip: skipped.add)
          .read(Stream.value(utf8.encode(sample)))
          .drain<void>();
      expect(skipped.length, 3);
    });

    test('1-byte chunks give the same result', () async {
      final one = await readAll(utf8.encode(sample), chunk: 1);
      expect(one.map((e) => '$e'), items.map((e) => '$e'));
    });

    test('BOM and ISO-8859-1 encoding', () async {
      const xml =
          '<?xml version="1.0" encoding="ISO-8859-1"?>'
          '<tv><channel id="c"><display-name>Città</display-name></channel></tv>';
      final latin = await readAll(latin1.encode(xml), chunk: 5);
      expect((latin.single as EpgChannel).displayNames.single.value, 'Città');
      final bom = await readAll([
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode(xml.replaceFirst('ISO-8859-1', 'UTF-8')),
      ]);
      expect((bom.single as EpgChannel).displayNames.single.value, 'Città');
    });

    test('wrong, missing or other encodings: at worst a letter', () async {
      String doc(String? encoding) =>
          '<?xml version="1.0"${encoding == null ? '' : ' encoding="$encoding"'}?>'
          '<tv><programme start="20261217200000" channel="c">'
          '<title>Perch\u00e9 no</title></programme></tv>';
      Future<String?> title(List<int> bytes, {int chunk = 1 << 16}) async =>
          (await readAll(bytes, chunk: chunk) as List)
              .cast<EpgProgramme>()
              .single
              .title;
      for (final bytes in [
        latin1.encode(doc(null)),
        latin1.encode(doc('UTF-8')),
        latin1.encode(doc('windows-1252')),
        latin1.encode(doc('ISO-8859-15')),
        utf8.encode(doc('made-up')),
      ]) {
        for (final chunk in [1, 7, 1 << 16]) {
          expect(await title(bytes, chunk: chunk), 'Perch\u00e9 no');
        }
      }
      final russian = doc('windows-1251').split('Perch\u00e9 no');
      expect(
        await title([
          ...ascii.encode(russian[0]),
          0xcf, 0xf0, 0xe8, 0xe2, 0xe5, 0xf2, //
          ...ascii.encode(russian[1]),
        ]),
        '\u041f\u0440\u0438\u0432\u0435\u0442',
      );
    });

    test('truncated XML: error after the elements already read', () async {
      final cut = utf8.encode(
        sample.substring(0, sample.indexOf('<title>Film')),
      );
      final got = <XmltvItem>[];
      await expectLater(
        const XmltvReader().read(Stream.value(cut)).forEach(got.add),
        throwsA(anything),
      );
      expect(got.length, 3);
    });
  });

  group('database', () {
    late EpgStore store;
    setUp(() => store = EpgStore.inMemory());
    tearDown(() => store.close());

    Future<EpgImportStats> load(String source, String xml) => store.import(
      source,
      const XmltvReader().read(Stream.value(utf8.encode(xml))),
    );

    test('import and derived end', () async {
      final stats = await load('a', sample);
      expect(stats.channels, 2);
      expect(stats.programmes, 3);
      expect(stats.inferredStops, 1);
      expect(store.channels().first.displayNames.length, 2);
      final list = store.programmes(
        'rai1.it',
        from: utc(2026, 12, 17),
        to: utc(2026, 12, 18),
      );
      expect(list.map((p) => p.title), ['Tg1 & Meteo', 'Film', 'Ultimo']);
      expect(list[1].stop, utc(2026, 12, 17, 21, 30));
      expect(list.first.ratings.single.value, 'T');
      expect(list.first.extra.single, contains('presenter'));
    });

    test('tvg-id ignoring case; end of the guide', () async {
      await load('a', sample);
      final nn = store.nowNext('RAI1.IT', utc(2026, 12, 17, 19, 10));
      expect(nn.now?.title, 'Tg1 & Meteo');
      expect(
        store.programmes(
          'Rai1.It',
          from: utc(2026, 12, 17),
          to: utc(2026, 12, 18),
        ),
        hasLength(3),
      );
      expect((await store.guideEnds())['rai1.it'], isNotNull);
      await load('b', sample.replaceAll('rai1.it', 'Rai2.It'));
      expect(
        store.nowNext('rai2.it', utc(2026, 12, 17, 19, 10)).now,
        isNotNull,
      );
      expect(
        (await store.guideEnds()).keys,
        containsAll(['rai1.it', 'rai2.it']),
      );
    });

    test('now / next and intervals', () async {
      await load('a', sample);
      var nn = store.nowNext('rai1.it', utc(2026, 12, 17, 19, 10));
      expect(nn.now?.title, 'Tg1 & Meteo');
      expect(nn.next?.title, 'Film');
      nn = store.nowNext('rai1.it', utc(2026, 12, 17, 19, 30));
      expect(nn.now?.title, 'Film');
      nn = store.nowNext('rai1.it', utc(2026, 12, 18));
      expect(nn.now, isNull);
      expect(nn.next, isNull);
      final mid = store.programmes(
        'rai1.it',
        from: utc(2026, 12, 17, 19, 45),
        to: utc(2026, 12, 17, 21, 31),
      );
      expect(mid.map((p) => p.title), ['Film', 'Ultimo']);
    });

    test('a programme that lasts for hours or days, over others', () async {
      EpgProgramme p(String title, int from, int to) => EpgProgramme(
        channelId: 'c',
        start: utc(2026, 12, 17, from),
        stop: utc(2026, 12, 17, to),
        titles: [EpgText(title)],
      );
      await store.import(
        'a',
        Stream.fromIterable([p('Lungo', 0, 20), p('Breve', 1, 2)]),
      );
      await store.import(
        'b',
        Stream.value(
          EpgProgramme(
            channelId: 'giorni',
            start: utc(2026, 12, 1),
            stop: utc(2026, 12, 31),
            titles: const [EpgText('Giorni')],
          ),
        ),
      );
      for (final (id, title) in [('c', 'Lungo'), ('giorni', 'Giorni')]) {
        final at = utc(2026, 12, 17, 12);
        expect(store.nowNext(id, at).now?.title, title);
        expect(
          store
              .programmes(id, from: at, to: utc(2026, 12, 17, 13))
              .single
              .title,
          title,
        );
      }
    });

    test('tvg-shift', () async {
      await load('a', sample);
      final nn = store.nowNext(
        'rai1.it',
        utc(2026, 12, 17, 20, 10),
        shift: const Duration(hours: 1),
      );
      expect(nn.now?.title, 'Tg1 & Meteo');
      expect(nn.now?.start, utc(2026, 12, 17, 20));
    });

    test('duplicates and reimport', () async {
      final dup = sample.replaceFirst('</tv>', '''
        <programme start="20261217200000 +0100" channel="rai1.it">
          <title>Doppio</title></programme></tv>''');
      final stats = await load('a', dup);
      expect(stats.duplicates, 1);
      await load('a', sample);
      expect(
        store.programmes('rai1.it', from: utc(2026), to: utc(2027)).length,
        3,
      );
    });

    test('several sources and removal', () async {
      await load('a', sample);
      await load('b', sample.replaceAll('rai1.it', 'rai2.it'));
      expect(store.sources(), ['a', 'b']);
      expect(store.channels(source: 'b').first.id, 'rai2.it');
      store.removeSource('a');
      expect(store.sources(), ['b']);
    });

    test('changes during an import: they count anyway', () async {
      await load('a', sample);
      await load('b', sample);
      for (final fails in [false, true]) {
        final items = StreamController<XmltvItem>();
        final done = store.import('b', items.stream);
        items.add(const EpgChannel(id: 'nuovo.it'));
        await pumpEventQueue();
        store
          ..removeSource('b')
          ..saveFeed(
            const EpgFeed(
              name: 'c',
              kind: EpgFeedKind.url,
              location: 'http://h',
            ),
          );
        if (fails) items.addError(StateError('interrotta'));
        unawaited(items.close());
        await (fails ? expectLater(done, throwsStateError) : done);
        expect(store.sources(), ['a', 'c']);
        expect(store.channels().map((c) => c.id), isNot(contains('nuovo.it')));
      }
    });

    test('during an import everyone still has the previous guide', () async {
      await load('a', sample);
      final items = StreamController<XmltvItem>();
      final done = store.import('a', items.stream);
      for (var i = 0; i < 500; i++) {
        items.add(
          EpgProgramme(
            channelId: 'rai1.it',
            start: utc(2026, 12, 17).add(Duration(minutes: i)),
            titles: const [EpgText('Nuovo')],
          ),
        );
      }
      await pumpEventQueue();
      List<EpgProgramme> now() =>
          store.programmes('rai1.it', from: utc(2026), to: utc(2027));
      expect(now().map((p) => p.title), ['Tg1 & Meteo', 'Film', 'Ultimo']);
      expect(store.channels(), hasLength(2));
      // The cleaning does not touch the copy being written.
      await store.purge();
      await items.close();
      expect((await done).programmes, 500);
      expect(now(), hasLength(500));
      expect(now().first.stop, utc(2026, 12, 17, 0, 1));
      expect(store.channels(), isEmpty);
    });

    test('failed import: the previous version stays', () async {
      await load('a', sample);
      final broken = sample.replaceAll('rai1.it', 'x').substring(0, 900);
      await expectLater(load('a', broken), throwsA(anything));
      expect(store.channels().first.id, 'rai1.it');
      expect(
        store.programmes('rai1.it', from: utc(2026), to: utc(2027)).length,
        3,
      );
    });

    test(
      'a removed source disappears at once, then its programmes go',
      () async {
        List<EpgProgramme> found() =>
            store.programmes('rai1.it', from: utc(2026), to: utc(2027));
        await load('a', sample);
        await load('b', sample);
        store
          ..removeSource('a')
          ..removeSource('b');
        expect(found(), isEmpty);
        expect(await store.guideEnds(), isEmpty);
        expect(store.channels(), isEmpty);
        // Added again before the cleaning: the new programmes stay.
        await load('a', sample);
        expect(found(), hasLength(3));
        await store.purge();
        expect(found(), hasLength(3));
        expect(store.sources(), ['a']);
        expect(await store.pruneBefore(utc(2028)), 3);
      },
    );

    test('cleanup of old programmes', () async {
      await load('a', sample);
      expect(await store.pruneBefore(utc(2026, 12, 17, 21, 30)), 2);
      expect(
        store
            .programmes('rai1.it', from: utc(2026), to: utc(2027))
            .single
            .title,
        'Ultimo',
      );
    });

    test('searches: one channel at a time, the others do not wait', () async {
      var turns = 0;
      final xml = StringBuffer('<tv>');
      for (var c = 0; c < 400; c++) {
        for (var i = 0; i < 40; i++) {
          final h = pad2(i % 24), d = pad2(17 + i ~/ 24);
          xml.write(
            '<programme start="202612$d${h}0000 +0000" channel="c$c">'
            '<title>${i == 30 ? 'Perché no' : 'Programma'} $c</title>'
            '</programme>',
          );
        }
      }
      await load('a', '$xml</tv>');
      final counting = Timer.periodic(Duration.zero, (_) => turns++);
      Future<List<EpgProgramme>> search(String text, {Set<String>? channels}) =>
          store.search(
            text,
            from: utc(2026, 12, 17),
            to: utc(2026, 12, 20),
            test: (p) => p.title.contains(text),
            limit: 100,
            channels: channels,
          );
      expect(await search('Perché'), hasLength(100));
      counting.cancel();
      expect(turns, greaterThan(1));
      expect((await search('Perché', channels: {'C7'})).single.channelId, 'C7');
      // A word found everywhere: the nearest ones.
      final wide = await search('Programma');
      expect(wide, hasLength(100));
      expect(wide.last.start, utc(2026, 12, 17));
    });

    test('on file: reopening and schema version', () async {
      final dir = Directory.systemTemp.createTempSync('epg');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/epg.sqlite';
      final s = EpgStore.open(path);
      await s.import(
        'a',
        const XmltvReader().read(Stream.value(utf8.encode(sample))),
      );
      s.close();
      final again = EpgStore.open(path);
      expect(again.channels().length, 2);
      again.close();
    });

    test('on file: an import left half-way, and the journal chosen', () async {
      final dir = Directory.systemTemp.createTempSync('epg');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/epg.sqlite';
      const classic = DatabaseOptions(journal: JournalPreference.delete);
      final s = EpgStore.open(path, options: classic);
      await s.import(
        'a',
        const XmltvReader().read(Stream.value(utf8.encode(sample))),
      );
      // Like a program killed while it was writing the next copy.
      final other = sqlite3.open(path);
      addTearDown(other.close);
      expect(journalModeOf(other), 'delete');
      other.execute("""
        INSERT INTO removed VALUES ('#9');
        INSERT INTO channel(source, id, data)
          VALUES ('#9', 'meta.it', '{"id":"meta.it"}');
        INSERT INTO guide_id(data, channel_id) VALUES ('#9', 'rai1.it');
        INSERT INTO programme(source, channel_id, start, title, data)
          VALUES ('#9', 'rai1.it', 1, 'Mezza', '{}');
      """);
      expect(s.channels().length, 2);
      expect(s.programmes('rai1.it', from: utc(1970), to: utc(1971)), isEmpty);
      await s.purge();
      int count(String table) =>
          other.select('SELECT count(*) FROM $table').first.columnAt(0) as int;
      expect([for (final t in _tables) count(t)], [3, 2, 1, 0]);
      s.close();
    });

    test('data folder (bind mount) and hot backup', () async {
      final dir = Directory.systemTemp.createTempSync('epgdata');
      addTearDown(() => dir.deleteSync(recursive: true));
      final data = DataDir.resolve(
        environment: {'PALINSESTRA_DATA_DIR': '${dir.path}/data'},
      );
      final s = EpgStore.openIn(data);
      await s.import(
        'a',
        const XmltvReader().read(Stream.value(utf8.encode(sample))),
      );
      expect(File('${dir.path}/data/db/epg.db').existsSync(), isTrue);
      s.backup('${dir.path}/backup/epg.db');
      s.close();
      final copy = EpgStore.open('${dir.path}/backup/epg.db');
      expect(copy.channels().length, 2);
      copy.close();
    });
  });

  group('several sources with priority', () {
    late EpgStore store;
    setUp(() => store = EpgStore.inMemory());
    tearDown(() => store.close());

    // Source "b": one programme before, one overlapping "a" and one after.
    const other = '''<tv>
  <channel id="rai1.it"><display-name>Rai Uno B</display-name></channel>
  <channel id="solo-b.it"/>
  <programme start="20261217180000 +0000" stop="20261217190000 +0000" channel="rai1.it"><title>B prima</title></programme>
  <programme start="20261217191500 +0000" stop="20261217194500 +0000" channel="rai1.it"><title>B sovrapposto</title></programme>
  <programme start="20261217230000 +0000" stop="20261218000000 +0000" channel="rai1.it"><title>B dopo</title></programme>
</tv>''';

    Future<void> load(String source, String xml) => store.import(
      source,
      const XmltvReader().read(Stream.value(utf8.encode(xml))),
    );

    List<String> titles({DateTime? from, DateTime? to, String? source}) => [
      for (final p in store.programmes(
        'rai1.it',
        from: from ?? utc(2026),
        to: to ?? utc(2027),
        source: source,
      ))
        p.title,
    ];

    setUp(() async {
      await load('a', sample);
      await load('b', other);
    });

    test('import order = priority', () {
      expect(store.sources(), ['a', 'b']);
      expect(store.sourceInfos().map((s) => s.priority), [0, 1]);
      expect(store.sourceInfo('b')?.importedAt, isNotNull);
      expect(store.sourceInfo('x'), isNull);
    });

    test('merge: the worse source only fills the gaps', () {
      expect(titles(), ['B prima', 'Tg1 & Meteo', 'Film', 'Ultimo', 'B dopo']);
      expect(titles(source: 'b'), ['B prima', 'B sovrapposto', 'B dopo']);
      final nn = store.nowNext('rai1.it', utc(2026, 12, 17, 18, 30));
      expect(nn.now?.title, 'B prima');
      expect(nn.next?.title, 'Tg1 & Meteo');
      expect(
        store.nowNext('rai1.it', utc(2026, 12, 17, 22, 40)).next?.title,
        'B dopo',
      );
    });

    test('channels: one per id, data from the best source', () {
      final list = store.channels();
      expect(list.map((c) => c.id), ['rai1.it', 'vuoto.it', 'solo-b.it']);
      expect(list.first.displayNames.first.value, 'Rai 1');
      expect(store.channels(source: 'b').length, 2);
    });

    test('reordering of the priorities', () {
      store.setPriorities(['b', 'sconosciuta']);
      expect(store.sources(), ['b', 'a']);
      expect(titles(), ['B prima', 'B sovrapposto', 'Ultimo', 'B dopo']);
      expect(store.channels().first.displayNames.first.value, 'Rai Uno B');
      // Tg1 is hidden by "B sovrapposto" even if the window does not include
      // it.
      expect(
        titles(from: utc(2026, 12, 17, 19), to: utc(2026, 12, 17, 19, 10)),
        isEmpty,
      );
      final nn = store.nowNext('rai1.it', utc(2026, 12, 17, 19, 5));
      expect(nn.now, isNull);
      expect(nn.next?.title, 'B sovrapposto');
    });

    test('removal and reimport keep the priority', () async {
      store.setPriorities(['b']);
      await load('a', sample);
      expect(store.sources(), ['b', 'a']);
      store.removeSource('b');
      expect(store.sources(), ['a']);
      await load('c', other);
      expect(store.sourceInfo('c')?.priority, 2);
    });
  });

  test('schema migration v1 → v2', () {
    final dir = Directory.systemTemp.createTempSync('epg');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/v1.sqlite';
    final db = sqlite3.open(path);
    db.execute('''
      CREATE TABLE channel(ord INTEGER PRIMARY KEY, source TEXT NOT NULL,
        id TEXT NOT NULL, data TEXT NOT NULL, UNIQUE (source, id));
      CREATE TABLE programme(id INTEGER PRIMARY KEY, source TEXT NOT NULL,
        channel_id TEXT NOT NULL, start INTEGER NOT NULL, stop INTEGER,
        title TEXT NOT NULL, data TEXT NOT NULL);
      CREATE UNIQUE INDEX programme_channel_start
        ON programme(channel_id, start, source);
      INSERT INTO channel(source, id, data) VALUES ('z', 'c1', '{"id":"c1"}');
      INSERT INTO programme(source, channel_id, start, stop, title, data)
        VALUES ('a', 'c1', 0, 60, 'T', '{}');
      PRAGMA user_version = 1;
    ''');
    db.close();
    final store = EpgStore.open(path);
    addTearDown(store.close);
    expect(store.sources(), ['a', 'z']);
    expect(store.sourceInfo('a')?.importedAt, isNull);
    expect(store.channels().single.id, 'c1');
  });

  test('schema migration v8 → v9: data, ids and sources removed', () async {
    final dir = Directory.systemTemp.createTempSync('epg');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/v8.sqlite';
    final db = sqlite3.open(path);
    db.execute("""
      CREATE TABLE channel(ord INTEGER PRIMARY KEY, source TEXT NOT NULL,
        id TEXT NOT NULL, data TEXT NOT NULL, UNIQUE (source, id));
      CREATE TABLE programme(id INTEGER PRIMARY KEY, source TEXT NOT NULL,
        channel_id TEXT NOT NULL, start INTEGER NOT NULL, stop INTEGER,
        title TEXT NOT NULL, data TEXT NOT NULL);
      CREATE UNIQUE INDEX programme_channel_start
        ON programme(channel_id, start, source);
      CREATE TABLE source(name TEXT PRIMARY KEY, priority INTEGER NOT NULL,
        url TEXT, etag TEXT, last_modified TEXT, checked_at INTEGER,
        imported_at INTEGER, kind TEXT, location TEXT, refresh_secs INTEGER,
        error TEXT, error_at INTEGER, file_size INTEGER, file_modified INTEGER,
        mirrors TEXT);
      CREATE TABLE removed(name TEXT PRIMARY KEY);
      INSERT INTO source(name, priority, kind, location) VALUES
        ('a', 0, 'url', 'http://h/a'), ('tornata', 1, 'url', 'http://h/b');
      INSERT INTO removed VALUES ('tolta'), ('tornata');
      INSERT INTO channel(source, id, data)
        VALUES ('a', 'Rai1.it', '{"id":"Rai1.it"}');
      INSERT INTO programme(source, channel_id, start, stop, title, data) VALUES
        ('a', 'rai1.it', 100, 160, 'A', '{"t":[{"v":"A"}]}'),
        ('tolta', 'rai1.it', 200, 260, 'B', '{}'),
        ('tornata', 'rai1.it', 300, 360, 'C', '{}');
      PRAGMA user_version = 8;
    """);
    final store = EpgStore.open(path);
    addTearDown(store.close);
    List<DateTime> starts() => [
      for (final p in store.programmes('RAI 1', from: utc(1970), to: utc(1971)))
        p.start,
    ];
    expect(starts(), [utc(1970, 1, 1, 0, 1, 40)]);
    expect((await store.guideEnds()).keys, ['rai1.it']);
    await store.purge();
    expect([for (final f in store.feeds()) f.name], ['a', 'tornata']);
    expect(starts(), hasLength(1));
    expect(
      [
        for (final t in _tables)
          db.select('SELECT count(*) FROM $t').first.columnAt(0),
      ],
      [1, 1, 1, 0],
    );
    db.close();
  });

  group('download (EpgUpdater)', () {
    late HttpServer server;
    late EpgStore store;
    late EpgUpdater updater;
    late Uri url;
    List<int> body = utf8.encode(sample);
    var status = 200;
    var gzipEncoding = false;
    final seen = <HttpHeaders>[];

    setUp(() async {
      body = utf8.encode(sample);
      status = 200;
      gzipEncoding = false;
      seen.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
        ..autoCompress = false;
      server.listen((req) async {
        seen.add(req.headers);
        final res = req.response;
        if (req.headers.value('if-none-match') == '"v1"') {
          res.statusCode = 304;
        } else {
          res.statusCode = status;
          res.headers
            ..set('etag', '"v1"')
            ..set('last-modified', 'Thu, 17 Dec 2026 10:00:00 GMT');
          if (gzipEncoding) {
            res.headers.set('content-encoding', 'gzip');
            res.add(gzip.encode(body));
          } else {
            res.add(body);
          }
        }
        await res.close();
      });
      url = Uri.parse('http://127.0.0.1:${server.port}/guida.xml');
      store = EpgStore.inMemory();
      updater = EpgUpdater(store, idleTimeout: const Duration(seconds: 5));
    });

    tearDown(() async {
      updater.close();
      store.close();
      await server.close(force: true);
    });

    int count() =>
        store.programmes('rai1.it', from: utc(2026), to: utc(2027)).length;

    test('first download, then 304 with the saved validators', () async {
      final first = await updater.update('a', url);
      expect(first.status, EpgUpdateStatus.updated);
      expect(first.stats?.programmes, 3);
      expect(first.bytes, body.length);
      final info = store.sourceInfo('a')!;
      expect(info.etag, '"v1"');
      expect(info.lastModified, 'Thu, 17 Dec 2026 10:00:00 GMT');
      expect(info.url, url.toString());
      expect(seen.single.value('if-none-match'), isNull);

      final second = await updater.update('a', url);
      expect(second.status, EpgUpdateStatus.notModified);
      expect(seen.last.value('if-none-match'), '"v1"');
      expect(
        seen.last.value('if-modified-since'),
        'Thu, 17 Dec 2026 10:00:00 GMT',
      );
      expect(count(), 3);

      final forced = await updater.update('a', url, force: true);
      expect(forced.status, EpgUpdateStatus.updated);
      expect(seen.last.value('if-none-match'), isNull);
    });

    test('changed address: unconditional request', () async {
      await updater.update('a', url);
      final res = await updater.update('a', url.replace(query: 'x=1'));
      expect(res.status, EpgUpdateStatus.updated);
      expect(seen.last.value('if-none-match'), isNull);
    });

    test('Content-Encoding gzip and .xml.gz file', () async {
      gzipEncoding = true;
      expect((await updater.update('a', url)).stats?.programmes, 3);
      gzipEncoding = false;
      body = gzip.encode(utf8.encode(sample));
      final res = await updater.update('b', url);
      expect(res.stats?.programmes, 3);
    });

    test('errors: the previous copy stays', () async {
      await updater.update('a', url);
      status = 500;
      await expectLater(
        updater.update('a', url, force: true),
        throwsA(
          isA<EpgHttpException>().having((e) => e.statusCode, 'stato', 500),
        ),
      );
      status = 200;
      body = utf8.encode(sample.replaceAll('rai1.it', 'x').substring(0, 900));
      await expectLater(
        updater.update('a', url, force: true),
        throwsA(isA<FormatException>()),
      );
      expect(count(), 3);
      expect(store.sourceInfo('a')?.etag, '"v1"');
    });
  });

  test('large file (~60 MB): limited memory', () => bigImport(1500));

  test(
    'very large file (~250 MB, 1.2 million programmes)',
    () => bigImport(6000),
    tags: 'pesante',
    timeout: const Timeout(Duration(minutes: 10)),
  );
}

const _tables = ['programme', 'channel', 'guide_id', 'removed'];

/// Generates on the fly a synthetic XMLTV (200 channels × [perChannel]
/// programmes) in 64 KB chunks, like a read from file or network, and imports
/// it. A full DOM would take many times the size of the file: here RSS growth
/// must stay under a fixed threshold.
Future<void> bigImport(int perChannel) async {
  const channels = 200;
  Stream<List<int>> generate() async* {
    final out = BytesBuilder(copy: false);
    Iterable<List<int>> drain({bool all = false}) sync* {
      while (out.length >= 65536 || (all && out.length > 0)) {
        final bytes = out.takeBytes();
        final n = bytes.length < 65536 ? bytes.length : 65536;
        yield bytes.sublist(0, n);
        out.add(bytes.sublist(n));
      }
    }

    out.add(utf8.encode('<?xml version="1.0" encoding="UTF-8"?><tv>'));
    for (var c = 0; c < channels; c++) {
      out.add(
        utf8.encode(
          '<channel id="c$c"><display-name>C $c</display-name></channel>',
        ),
      );
      for (var i = 0; i < perChannel; i++) {
        final t = DateTime.utc(2026, 12, 1).add(Duration(minutes: 30 * i));
        final s =
            '${t.year}${pad2(t.month)}${pad2(t.day)}${pad2(t.hour)}'
            '${pad2(t.minute)}00 +0000';
        out.add(
          utf8.encode(
            '<programme start="$s" channel="c$c"><title lang="it">'
            'Programma $i</title><desc lang="it">${'Descrizione. ' * 6}'
            '</desc></programme>',
          ),
        );
        for (final chunk in drain()) {
          yield chunk;
        }
      }
    }
    out.add(utf8.encode('</tv>'));
    for (final chunk in drain(all: true)) {
      yield chunk;
    }
  }

  final dir = Directory.systemTemp.createTempSync('epg');
  final store = EpgStore.open('${dir.path}/big.sqlite');
  try {
    final before = ProcessInfo.currentRss;
    var peak = before;
    final stats = await store.import(
      'big',
      const XmltvReader().read(generate()).map((item) {
        final rss = ProcessInfo.currentRss;
        if (rss > peak) peak = rss;
        return item;
      }),
    );
    expect(stats.programmes, channels * perChannel);
    expect(stats.inferredStops, channels * perChannel);
    expect(peak - before, lessThan(200 << 20), reason: 'RSS grew too much');
    final nn = store.nowNext('c42', DateTime.utc(2026, 12, 2, 0, 10));
    expect(nn.now?.title, 'Programma 48');
  } finally {
    store.close();
    dir.deleteSync(recursive: true);
  }
}

String pad2(int n) => n.toString().padLeft(2, '0');
