// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

/// The same feed is read by the LG TV's service (tv/webos/test/service.test.js).
void main() {
  const id = 'UCabcdefghijklmnopqrstuv';
  final xml = File('test/youtube_feed.xml').readAsStringSync();
  late HttpServer server;
  final usual = YoutubeChannel.feed;

  setUp(() async {
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((req) {
      final q = req.uri.queryParameters;
      if (q['channel_id'] == id || q['user']?.toLowerCase() == 'laprovac') {
        req.response.write(xml);
      } else {
        req.response.statusCode = 404;
      }
      req.response.close();
    });
    YoutubeChannel.feed = Uri.parse('http://127.0.0.1:${server.port}/');
  });
  tearDown(() async {
    YoutubeChannel.feed = usual;
    await server.close(force: true);
  });

  test('what is a YouTube channel, and not a list to download', () {
    expect(
      [
        'https://www.youtube.com/channel/$id',
        'https://youtube.com/@qualcuno',
        'https://youtu.be/M7lc1UVf-VE',
        'https://youtube.com.example.org/lista.m3u',
        'youtube.com/@x',
        '/home/youtube.com.m3u',
      ].map(YoutubeChannel.isLink),
      [true, true, true, false, false, false],
    );
  });

  test('the live stream and the videos, in a playlist', () {
    final doc = M3uDocument.parse(
      utf8.encode(YoutubeChannel.parse(xml)!.toM3u()),
    );
    expect(doc.entries.map((e) => e.title), [
      'La "Prova" & C · LIVE',
      'Uno, "due" <tre>',
      'Secondo',
    ]);
  });

  test(
    'links of every form lead to the same channel, or say why not',
    () async {
      for (final link in [
        'https://www.youtube.com/channel/$id',
        'https://www.youtube.com/feeds/videos.xml?channel_id=$id',
        'https://www.youtube.com/user/laprovac',
        'https://www.youtube.com/@LaProvaC',
      ]) {
        final c = await YoutubeChannel.read(link);
        expect(
          (c.link, c.videos.length),
          ('https://www.youtube.com/channel/$id', 2),
          reason: link,
        );
      }
      for (final link in [
        'https://www.youtube.com/@another',
        'https://youtu.be/M7lc1UVf-VE',
        'https://www.youtube.com/',
        'https://www.youtube.com/channel/UCzzzzzzzzzzzzzzzzzzzzzz',
      ]) {
        await expectLater(
          YoutubeChannel.read(link),
          throwsA(isA<YoutubeException>()),
          reason: link,
        );
      }
    },
  );

  test('the loader keeps it like any other playlist', () async {
    final dir = Directory.systemTemp.createTempSync('yt');
    final store = LibraryStore.open(':memory:');
    final loader = PlaylistLoader(store: store, cacheDir: dir.path);
    addTearDown(() {
      loader.close();
      store.close();
      dir.deleteSync(recursive: true);
    });
    const source = PlaylistSource(
      id: 'y',
      name: 'Y',
      kind: SourceKind.url,
      location: 'https://www.youtube.com/channel/$id',
    );
    store.saveSource(source);
    final load = await loader.load(source);
    expect(load.playlist.document.entries, hasLength(3));
    expect(
      load.playlist.document.entries.map((e) => OfficialVideo.of(e.url)?.kind),
      [OfficialKind.live, OfficialKind.video, OfficialKind.video],
    );
  });
}
