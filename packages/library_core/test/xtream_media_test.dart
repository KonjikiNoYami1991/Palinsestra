// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

List<int> json(Object? v) => utf8.encode(jsonEncode(v));

void main() {
  group('catalogue', () {
    late XtreamCatalog catalog;
    setUp(() {
      catalog = XtreamCatalog.inMemory()
        ..replace('a', [
          (
            kind: MediaKind.movie,
            categories: json([
              {'category_id': '1', 'category_name': 'Commedie'},
              {'category_id': 2, 'category_name': 'XXX'},
              {'category_id': '3', 'category_name': 'Vuota'},
            ]),
            titles: json([
              {
                'stream_id': 10,
                'name': 'Però 100% (1999)',
                'category_id': '1',
                'stream_icon': 'http://l/1.jpg',
                'rating': '7.5',
                'added': '100',
                'container_extension': 'mkv',
              },
              {
                'stream_id': '11',
                'name': 'Altro film',
                'category_id': '1',
                'rating': 0,
                'added': 300,
                'stream_icon': '',
              },
              {'stream_id': 12, 'name': 'Rosso', 'category_id': 2},
              {'name': 'senza id'},
            ]),
          ),
          (
            kind: MediaKind.series,
            categories: json(<Object?>[]),
            titles: json([
              {'series_id': 5, 'name': 'Serie', 'releaseDate': '2020-01-02'},
            ]),
          ),
        ], DateTime(2026));
    });
    tearDown(() => catalog.close());

    CatalogQuery q({
      String? category,
      String text = '',
      MediaSort sort = MediaSort.server,
      Set<String> hidden = const {},
    }) => CatalogQuery(
      sourceId: 'a',
      kind: MediaKind.movie,
      categoryId: category,
      text: text,
      sort: sort,
      hiddenCategories: hidden,
    );
    List<int> ids(CatalogQuery q) => [for (final t in catalog.titles(q)) t.id];

    test('categories, orders, search and pages', () {
      expect(
        [for (final c in catalog.categories('a', MediaKind.movie)) c.name],
        ['Commedie', 'XXX'],
      );
      expect(ids(q()), [10, 11, 12]);
      expect(ids(q(sort: MediaSort.added)), [11, 10, 12]);
      expect(ids(q(sort: MediaSort.name)), [11, 10, 12]);
      expect(ids(q(sort: MediaSort.rating)).first, 10);
      expect(ids(q(category: '1')), [10, 11]);
      expect(ids(q(hidden: {'2'})), [10, 11]);
      expect(ids(q(text: 'pero')), [10], reason: 'without accents');
      expect(ids(q(text: 'FILM altro')), [11]);
      expect(ids(q(text: '%')), [10], reason: 'it is not a wildcard');
      expect(catalog.count(q()), 3);
      expect(catalog.titles(q(), offset: 2).single.id, 12);
      final t = catalog.titles(q()).first;
      expect((t.year, t.rating, t.category), (1999, 7.5, 'Commedie'));
      expect(catalog.titles(q())[1].poster, isNull);
      final s = catalog
          .titles(const CatalogQuery(sourceId: 'a', kind: MediaKind.series))
          .single;
      expect((s.id, s.year), (5, 2020));
    });

    test('damaged response: the previous catalogue stays', () {
      expect(
        () => catalog.replace('a', [
          (
            kind: MediaKind.movie,
            categories: json(<Object?>[]),
            titles: utf8.encode('<html>'),
          ),
        ], DateTime(2027)),
        throwsA(isA<XtreamException>()),
      );
      expect(catalog.count(q()), 3);
      expect(catalog.loadedAt('a'), DateTime(2026));
      catalog.forget('a');
      expect(catalog.count(q()), 0);
      expect(catalog.loadedAt('a'), isNull);
    });
  });

  group('title pages', () {
    test('series with seasons as an object and as a list', () {
      final episode = {
        'id': '1001',
        'episode_num': 2,
        'title': 'Due',
        'container_extension': 'mkv',
        'info': {'duration': '00:45:00', 'plot': 'Trama'},
      };
      final d = XtreamMedia.parseDetails(
        json({
          'seasons': [
            {'season_number': 1, 'name': 'Prima'},
          ],
          'info': {'plot': 'Di cosa parla', 'cover': 'http://l/c.jpg'},
          'episodes': {
            '2': [
              {'id': 2001, 'episode_num': '1', 'info': <Object?>[]},
            ],
            '1': [
              episode,
              {'id': 1000, 'episode_num': 1, 'title': 'Uno'},
            ],
          },
        }),
      );
      expect([for (final s in d.seasons) s.name], ['Prima', 'Stagione 2']);
      expect(
        [for (final e in d.seasons.first.episodes) e.title],
        ['Uno', 'Due'],
      );
      expect(
        d.seasons.first.episodes.last.duration,
        const Duration(minutes: 45),
      );
      expect(d.seasons.last.episodes.single.title, 'Episodio 1');
      final list = XtreamMedia.parseDetails(
        json({
          'episodes': [
            [
              {...episode, 'season': 3},
            ],
          ],
        }),
      );
      expect(list.seasons.single.number, 3);
    });

    test('film without information', () {
      expect(XtreamMedia.parseDetails(json(<Object?>[])).plot, isNull);
      final d = XtreamMedia.parseDetails(
        json({
          'info': <Object?>[],
          'movie_data': {'container_extension': 'mp4'},
        }),
      );
      expect((d.plot, d.duration, d.format), (null, null, 'mp4'));
    });
  });

  test(
    'from the server to disk, addresses and errors without secrets',
    () async {
      final tmp = Directory.systemTemp.createTempSync('media');
      addTearDown(() => tmp.deleteSync(recursive: true));
      var status = 200;
      final seen = <String?>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
        ..listen((req) async {
          final action = req.uri.queryParameters['action'];
          seen.add(action);
          req.response
            ..statusCode = status
            ..write(
              jsonEncode(switch (action) {
                'get_vod_streams' => [
                  for (var i = 0; i < 3000; i++)
                    {'stream_id': i, 'name': 'Film $i', 'category_id': '1'},
                ],
                'get_vod_info' => {
                  'info': {
                    'plot': 'Trama ${req.uri.queryParameters['vod_id']}',
                  },
                },
                _ => <Object?>[],
              }),
            );
          await req.response.close();
        });
      addTearDown(() => server.close(force: true));
      final base = 'http://127.0.0.1:${server.port}';
      final e = extractCredentials(
        XtreamLogin(Uri.parse('$base/'), 'io', 'segre/ta').apiUrl,
      );
      final vault = MemoryCredentialVault();
      await vault.write('x', e.credentials!);
      final source = PlaylistSource(
        id: 'x',
        name: 'X',
        kind: SourceKind.url,
        location: e.template,
      );
      expect(XtreamLogin.isSource(source.location), isTrue);
      expect(XtreamLogin.isSource('$base/lista.m3u'), isFalse);
      final media = XtreamMedia(vault, path: '${tmp.path}/c/catalog.db');
      addTearDown(media.close);
      await media.refresh(source);
      expect(seen, hasLength(4));
      const all = CatalogQuery(sourceId: 'x', kind: MediaKind.movie);
      expect(media.catalog.count(all), 3000);
      expect((await media.details(source, MediaKind.movie, 7)).plot, 'Trama 7');
      expect(
        await media.streamUrl(source, MediaKind.movie, 7, 'mkv'),
        '$base/movie/io/segre%2Fta/7.mkv',
      );
      expect(
        await media.streamUrl(source, MediaKind.series, 8, '../x'),
        '$base/series/io/segre%2Fta/8.mp4',
      );
      status = 500;
      await expectLater(
        media.refresh(source),
        throwsA(
          isA<XtreamException>().having(
            (e) => e.message,
            'messaggio',
            allOf(contains('HTTP 500'), isNot(contains('segre'))),
          ),
        ),
      );
      expect(media.catalog.count(all), 3000);
    },
  );
}
