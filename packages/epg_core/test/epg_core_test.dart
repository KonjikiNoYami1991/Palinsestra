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
      // The explicit time zone wins over the default one.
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

    test('tvg-id senza badare alle maiuscole; fine della guida', () async {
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
      expect(store.guideEnds()['rai1.it'], isNotNull);
      await load('b', sample.replaceAll('rai1.it', 'Rai2.It'));
      expect(
        store.nowNext('rai2.it', utc(2026, 12, 17, 19, 10)).now,
        isNotNull,
      );
      expect(store.guideEnds().keys, containsAll(['rai1.it', 'rai2.it']));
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

    test('modifiche durante un\'importazione: valgono comunque', () async {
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

    test('cartella dei dati (bind mount) e backup a caldo', () async {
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

  group('più sorgenti con priorità', () {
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

    test('ordine di importazione = priorità', () {
      expect(store.sources(), ['a', 'b']);
      expect(store.sourceInfos().map((s) => s.priority), [0, 1]);
      expect(store.sourceInfo('b')?.importedAt, isNotNull);
      expect(store.sourceInfo('x'), isNull);
    });

    test('fusione: la sorgente peggiore riempie solo i buchi', () {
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

    test('canali: uno per id, dati della sorgente migliore', () {
      final list = store.channels();
      expect(list.map((c) => c.id), ['rai1.it', 'vuoto.it', 'solo-b.it']);
      expect(list.first.displayNames.first.value, 'Rai 1');
      expect(store.channels(source: 'b').length, 2);
    });

    test('riordino delle priorità', () {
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

    test('rimozione e reimportazione mantengono la priorità', () async {
      store.setPriorities(['b']);
      await load('a', sample);
      expect(store.sources(), ['b', 'a']);
      store.removeSource('b');
      expect(store.sources(), ['a']);
      await load('c', other);
      expect(store.sourceInfo('c')?.priority, 2);
    });
  });

  test('migrazione dello schema v1 → v2', () {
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

    test('primo download, poi 304 con i validatori salvati', () async {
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

    test('indirizzo cambiato: richiesta non condizionale', () async {
      await updater.update('a', url);
      final res = await updater.update('a', url.replace(query: 'x=1'));
      expect(res.status, EpgUpdateStatus.updated);
      expect(seen.last.value('if-none-match'), isNull);
    });

    test('Content-Encoding gzip e file .xml.gz', () async {
      gzipEncoding = true;
      expect((await updater.update('a', url)).stats?.programmes, 3);
      gzipEncoding = false;
      body = gzip.encode(utf8.encode(sample));
      final res = await updater.update('b', url);
      expect(res.stats?.programmes, 3);
    });

    test('errori: resta la copia precedente', () async {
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

  test('file grande (~60 MB): memoria limitata', () => bigImport(1500));

  test(
    'file molto grande (~250 MB, 1,2 milioni di programmi)',
    () => bigImport(6000),
    tags: 'pesante',
    timeout: Timeout(Duration(minutes: 10)),
  );
}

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
    expect(peak - before, lessThan(200 << 20), reason: 'RSS cresciuta troppo');
    final nn = store.nowNext('c42', DateTime.utc(2026, 12, 2, 0, 10));
    expect(nn.now?.title, 'Programma 48');
  } finally {
    store.close();
    dir.deleteSync(recursive: true);
  }
}

String pad2(int n) => n.toString().padLeft(2, '0');
