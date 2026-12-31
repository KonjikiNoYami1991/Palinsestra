// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:test/test.dart';

/// Only the guides, in memory.
class _Library implements ListLibrary {
  final feeds = <EpgFeed>[];

  @override
  Future<List<EpgSource>> guides() async => [
    for (final (i, f) in feeds.indexed)
      EpgSource(name: f.name, priority: i, feed: f),
  ];

  @override
  Future<String?> addGuide({
    required String name,
    required String location,
    List<String> mirrors = const [],
  }) async {
    feeds.add(
      EpgFeed(
        name: name,
        kind: EpgFeedKind.url,
        location: location,
        mirrors: mirrors,
      ),
    );
    return null;
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  String source(String name, List<String> urls, {String type = 'gen_xmltv'}) =>
      '<source type="$type" channels="x"><description>$name</description>'
      '${[for (final u in urls) '<url>$u</url>'].join('\n')}</source>';

  test('the lists: names, countries, addresses to discard', () {
    final all = GuideSources.merged(
      GuideSources.parse(
        '<sources><!-- ${source('Finta', ['http://a.example/x.xz'])} -->'
            '<mappings><channel name="a">b</channel></mappings>'
            '<sourcecat sourcecatname="Prova Ellada XMLTV">'
            '${source('Italia - Base (xz)', ['http://a.example/it.xz', 'http://b.example/it.xz'])}'
            '${source('Vlaanderen/Nederland &amp; altri', ['http://a.example/bn.xz'])}'
            '${source('Genikos', ['&quot;&gt;http://a.example/gr.xz'])}'
            '${source('Altro tipo', ['http://a.example/o.xz'], type: 'gen_altro')}'
            '${source('Casa', ['http://192.168.1.1/x.xz', 'http://io:pw@a.example/x.xz', 'ftp://a.example/x'])}'
            '</sourcecat>',
        'prova.sources.xml',
      ),
    );
    expect(
      [for (final c in all) '${c.name}: ${c.countries.join(',')}'],
      [
        'Italia - Base: it',
        'Vlaanderen/Nederland & altri: nl,be',
        'Genikos: gr',
      ],
    );
    expect(all.first.addresses, hasLength(2));
    expect(all.last.id, 'http://a.example/gr.xz');
  });

  test('the same file many times, and several files in one', () {
    final all = GuideSources.merged(
      GuideSources.parse(
        '${source('(epg by Tizio@casa)- Sat 1', ['http://a.example/sat.gz'])}'
            '${source('Sat 2', ['http://a.example/sat.gz'])}'
            '${source('Sat 3', ['http://a.example/sat.gz'])}'
            '${source('Due', ['http://a.example/1.gz', 'http://a.example/2.gz'])}',
        'spainProva.sources.xml',
      ),
    );
    expect([for (final c in all) c.name], ['sat.gz', '1.gz', '2.gz']);
    expect(all.every((c) => c.countries.single == 'es'), isTrue);
    expect(
      GuideSources.parse(
        source('Notizie', ['http://a.example/n']),
        'x.xml',
      ).single.countries,
      isEmpty,
    );
  });

  test('read, checked and added with the server that answers', () async {
    var listing = true;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final base = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final res = req.response;
      switch (req.uri.path) {
        case '/listing' when listing:
          res.write(
            jsonEncode([
              {'name': 'README.md'},
              {'name': 'nuova.sources.xml'},
            ]),
          );
        case '/files/nuova.sources.xml':
          res.write(
            source('Italia - Uno', ['$base/morto/uno.xz', '$base/uno.xz']) +
                source('Italia/Due', ['$base/due.xml']) +
                source('Italia pagina', ['$base/pagina']) +
                source('Notizie', ['$base/morto/tre.xz']),
          );
        case '/uno.xz':
          res
            ..statusCode = 206
            ..headers.set('content-range', 'bytes 0-511/123456')
            ..add([0xfd, 0x37, 0x7a, 0x58, 0x5a, 0, 1, 2, 3]);
        case '/due.xml':
          res.write('<?xml version="1.0"?><tv></tv>');
        case '/pagina':
          res.write('<!doctype html><html>In vendita</html>');
        default:
          res.statusCode = 404;
      }
      await res.close();
    });
    final sources = GuideSources(
      listing: '$base/listing',
      files: '$base/files/',
      local: true,
    );
    final library = _Library();
    Future<List<Map<String, Object?>>> countries() async =>
        ((await sources.countries(await library.guides()))['countries']!
                as List)
            .cast();
    var all = await countries();
    expect([for (final c in all) c['code']], ['it', '']);
    final ids = [
      for (final c in all)
        for (final g in (c['choices']! as List).cast<Map<String, Object?>>())
          g['id'],
    ];
    final states =
        (await sources.check(ids))['states']! as Map<String, Object?>;
    expect(
      [for (final id in ids) (states[id]! as Map)['ok']],
      [true, true, false, false],
    );
    expect((states[ids.first]! as Map)['bytes'], 123456);
    expect('${states[ids[2]]}', contains('pag'));
    expect('${states[ids[3]]}', contains('404'));

    await sources.add(ids.take(2).toList(), library);
    await sources.add(ids.take(1).toList(), library);
    expect(
      [for (final f in library.feeds) f.name],
      ['Italia - Uno', 'Italia+Due'],
    );
    expect(library.feeds.first.location, '$base/uno.xz');
    expect(library.feeds.first.mirrors, ['$base/morto/uno.xz']);
    all = await countries();
    expect(
      [for (final g in all.first['choices']! as List) (g as Map)['added']],
      [true, true, false],
    );
    await expectLater(
      sources.add(['http://altro.example/'], library),
      throwsA(isA<RemoteRefused>()),
    );

    // Without the listing the known names are tried: here they do not exist.
    listing = false;
    await expectLater(
      GuideSources(
        listing: '$base/listing',
        files: '$base/files/',
        local: true,
      ).countries(const []),
      throwsA(isA<RemoteRefused>()),
    );
  });
}
