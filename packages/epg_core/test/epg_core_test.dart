// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:epg_core/epg_core.dart';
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

/// Spezza [bytes] in blocchi di [size] byte per simulare la rete.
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
  group('orari XMLTV', () {
    test('forme valide', () {
      expect(parseXmltvTime('20261217200000 +0100'), utc(2026, 12, 17, 19));
      expect(parseXmltvTime('20261217200000 -0230'), utc(2026, 12, 17, 22, 30));
      expect(parseXmltvTime('20261217200000+01:00'), utc(2026, 12, 17, 19));
      expect(parseXmltvTime('202612172000'), utc(2026, 12, 17, 20));
      expect(parseXmltvTime('20261217'), utc(2026, 12, 17));
      expect(parseXmltvTime('20261217200000 UTC'), utc(2026, 12, 17, 20));
      expect(parseXmltvTime('20261217200000Z'), utc(2026, 12, 17, 20));
      expect(
        parseXmltvTime('20261217200000', defaultOffset: Duration(hours: 1)),
        utc(2026, 12, 17, 19),
      );
      // Il fuso esplicito vince su quello predefinito.
      expect(
        parseXmltvTime(
          '20261217200000 +0000',
          defaultOffset: Duration(hours: 1),
        ),
        utc(2026, 12, 17, 20),
      );
    });

    test('forme non valide', () {
      for (final v in [
        null,
        '',
        'abc',
        '20261317000000',
        '20260431000000',
        '20261217250000',
        '2026121720000 +01',
      ]) {
        expect(parseXmltvTime(v), isNull, reason: '$v');
      }
    });

    test('tvg-shift', () {
      expect(parseTvgShift('+1'), Duration(hours: 1));
      expect(parseTvgShift('-2.5'), Duration(hours: -2, minutes: -30));
      expect(parseTvgShift('1,5'), Duration(minutes: 90));
      expect(parseTvgShift(null), Duration.zero);
      expect(parseTvgShift('x'), Duration.zero);
      expect(parseTvgShift('1000'), Duration.zero);
    });
  });

  group('gzip', () {
    final plain = utf8.encode(sample);
    final packed = gzip.encode(plain);

    test('riconosciuto dai magic byte, anche a blocchi di 1 byte', () async {
      for (final size in [1, 7, 1 << 16]) {
        final out = await decompressIfGzip(chunked(packed, size)).toList();
        expect(out.expand((c) => c).toList(), plain);
      }
    });

    test('il testo semplice passa invariato', () async {
      final out = await decompressIfGzip(chunked(plain, 1)).toList();
      expect(out.expand((c) => c).toList(), plain);
      expect(await decompressIfGzip(Stream.empty()).toList(), isEmpty);
    });

    test('il lettore accetta .xml.gz', () async {
      expect((await readAll(packed, chunk: 3)).length, 5);
    });
  });

  group('lettore', () {
    late List<XmltvItem> items;
    setUpAll(() async => items = await readAll(utf8.encode(sample)));

    test('canali', () {
      final ch = items.whereType<EpgChannel>().toList();
      expect(ch.map((c) => c.id), ['rai1.it', 'vuoto.it']);
      expect(ch[0].displayNames, [
        EpgText('Rai 1', lang: 'it'),
        EpgText('Rai 1 HD'),
      ]);
      expect(ch[0].icons, ['https://example.org/rai1.png']);
      expect(ch[0].urls, ['https://example.org']);
      expect(ch[0].extra, ['<lcn>1</lcn>']);
    });

    test('programmi', () {
      final p = items.whereType<EpgProgramme>().toList();
      expect(p.length, 3);
      final tg = p.first;
      expect(tg.channelId, 'rai1.it');
      expect(tg.start, utc(2026, 12, 17, 19));
      expect(tg.stop, utc(2026, 12, 17, 19, 30));
      expect(tg.title, 'Tg1 & Meteo');
      expect(tg.subTitles.single.value, 'Edizione <serale>');
      expect(tg.descriptions.single, EpgText('Notizie.', lang: 'it'));
      expect(tg.categories.single.value, 'Notiziario');
      expect(tg.episodeNums.single, EpgText('S1 E2', lang: 'onscreen'));
      expect(tg.icons, ['https://example.org/tg1.png']);
      expect(tg.ratings.single, EpgText('T', lang: 'AGCOM'));
      expect(tg.extra.single, contains('<presenter>Qualcuno</presenter>'));
      expect(p[1].stop, isNull);
    });

    test('scarti segnalati', () async {
      final skipped = <String>[];
      await XmltvReader(onSkip: skipped.add)
          .read(Stream.value(utf8.encode(sample)))
          .drain<void>();
      expect(skipped.length, 3);
    });

    test('blocchi da 1 byte danno lo stesso risultato', () async {
      final one = await readAll(utf8.encode(sample), chunk: 1);
      expect(one.map((e) => '$e'), items.map((e) => '$e'));
    });

    test('BOM e codifica ISO-8859-1', () async {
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

    test('XML troncato: errore dopo gli elementi già letti', () async {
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

  group('archivio', () {
    late EpgStore store;
    setUp(() => store = EpgStore.inMemory());
    tearDown(() => store.close());

    Future<EpgImportStats> load(String source, String xml) => store.import(
      source,
      const XmltvReader().read(Stream.value(utf8.encode(xml))),
    );

    test('importazione e fine ricavata', () async {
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

    test('ora / dopo e intervalli', () async {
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

    test('tvg-shift', () async {
      await load('a', sample);
      final nn = store.nowNext(
        'rai1.it',
        utc(2026, 12, 17, 20, 10),
        shift: Duration(hours: 1),
      );
      expect(nn.now?.title, 'Tg1 & Meteo');
      expect(nn.now?.start, utc(2026, 12, 17, 20));
    });

    test('duplicati e reimportazione', () async {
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

    test('più sorgenti e rimozione', () async {
      await load('a', sample);
      await load('b', sample.replaceAll('rai1.it', 'rai2.it'));
      expect(store.sources(), ['a', 'b']);
      expect(store.channels(source: 'b').first.id, 'rai2.it');
      store.removeSource('a');
      expect(store.sources(), ['b']);
    });

    test('importazione fallita: resta la versione precedente', () async {
      await load('a', sample);
      final broken = sample.replaceAll('rai1.it', 'x').substring(0, 900);
      await expectLater(load('a', broken), throwsA(anything));
      expect(store.channels().first.id, 'rai1.it');
      expect(
        store.programmes('rai1.it', from: utc(2026), to: utc(2027)).length,
        3,
      );
    });

    test('pulizia dei programmi vecchi', () async {
      await load('a', sample);
      expect(store.pruneBefore(utc(2026, 12, 17, 21, 30)), 2);
      expect(
        store
            .programmes('rai1.it', from: utc(2026), to: utc(2027))
            .single
            .title,
        'Ultimo',
      );
    });

    test('su file: riapertura e versione dello schema', () async {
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
  });

  test('file grande (~60 MB): memoria limitata', () => bigImport(1500));

  test(
    'file molto grande (~250 MB, 1,2 milioni di programmi)',
    () => bigImport(6000),
    tags: 'pesante',
    timeout: Timeout(Duration(minutes: 10)),
  );
}

/// Genera al volo un XMLTV sintetico (200 canali × [perChannel] programmi) a
/// blocchi da 64 KB, come una lettura da file o da rete, e lo importa.
/// Un DOM completo occuperebbe molte volte la dimensione del file: qui la
/// crescita della RSS deve restare sotto una soglia fissa.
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
    expect(peak - before, lessThan(200 << 20), reason: 'RSS cresciuta troppo');
    final nn = store.nowNext('c42', DateTime.utc(2026, 12, 2, 0, 10));
    expect(nn.now?.title, 'Programma 48');
  } finally {
    store.close();
    dir.deleteSync(recursive: true);
  }
}

String pad2(int n) => n.toString().padLeft(2, '0');
