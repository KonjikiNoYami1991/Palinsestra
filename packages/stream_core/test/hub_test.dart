// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

/// A piece of MPEG-TS, enough to be taken for a stream.
final ts = Uint8List.fromList([
  for (var i = 0; i < 20; i++) ...[
    0x47,
    0x1f,
    0xff,
    0x10,
    ...List.filled(184, 0xff),
  ],
]);

void main() {
  late HttpServer source;
  late HttpServer server;
  late StreamHub hub;
  late HttpClient client;
  late List<ChannelNode> channels;

  /// What the source does for each path.
  final routes = <String, FutureOr<void> Function(HttpRequest)>{};
  final asked = <String>[];

  /// The list, where `BASE` is the source.
  void channelsOf(String m3u) {
    final library = const LibraryBuilder().build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 'a',
          name: 'a',
          kind: SourceKind.url,
          location: '',
        ),
        M3uDocument.parseString(
          '#EXTM3U\n${m3u.replaceAll('BASE', '127.0.0.1:${source.port}')}',
        ),
      ),
    ]);
    channels = library.allChannels.toList();
  }

  void makeHub({Duration stall = const Duration(milliseconds: 400)}) {
    hub = StreamHub(
      stallTimeout: stall,
      fileStallTimeout: stall,
      openTimeout: const Duration(seconds: 1),
      cooldown: const Duration(milliseconds: 500),
      playlistTtl: Duration.zero,
      retry: const RetryBackoff(
        base: Duration(milliseconds: 50),
        max: Duration(milliseconds: 100),
      ),
    );
  }

  setUp(() async {
    routes.clear();
    asked.clear();
    source = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    source.listen((req) async {
      asked.add(req.uri.path);
      try {
        await (routes[req.uri.path] ??
            (r) async {
              r.response.statusCode = 404;
              r.response.write('not here ' * 100);
              await r.response.close();
            })(req);
      } on Object {
        // Gone.
      }
    });
    makeHub();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      final [id, name] = r.uri.pathSegments;
      try {
        if (name == 'x') {
          final c = ServedChannel(id, channels[int.parse(id)], const []);
          await hub.serve(r, c, query: 'token=t');
        } else {
          await hub.servePart(r, id, name, query: 'token=t');
        }
      } on StreamUnavailable catch (e) {
        r.response.statusCode = 502;
        r.response.write(e.message);
        await r.response.close();
      }
    });
    client = HttpClient();
  });
  tearDown(() async {
    client.close(force: true);
    await hub.close();
    await server.close(force: true);
    await source.close(force: true);
  });

  Future<HttpClientResponse> open(String path, {String? range}) async {
    final r = await client.getUrl(
      Uri.parse('http://127.0.0.1:${server.port}$path'),
    );
    if (range != null) r.headers.set('range', range);
    return r.close();
  }

  Future<(int, String)> get(String path, {String? range}) async {
    final res = await open(path, range: range);
    return (
      res.statusCode,
      await res
          .transform(latin1.decoder)
          .join()
          .timeout(const Duration(seconds: 8)),
    );
  }

  /// The names of the pieces of channel [id], from its playlist.
  Future<List<String>> pieces(String id, [String from = 'x']) async {
    final (status, text) = await get('/$id/$from');
    expect(status, 200, reason: text);
    return [
      for (final l in text.split('\n'))
        if (l.trim().isNotEmpty && !l.startsWith('#'))
          '/$id/${l.trim().split('/').last}',
    ];
  }

  void playlist(String path, String Function() text) =>
      routes[path] = (r) async {
        r.response.headers.set('content-type', 'application/vnd.apple.mpegurl');
        r.response.write(text());
        await r.response.close();
      };

  /// Sends a few bytes and then nothing more, without closing.
  void silent(String path) => routes[path] = (r) async {
    r.response
      ..bufferOutput = false
      ..add(ts);
    await r.response.flush();
  };
  void steady(String path) => routes[path] = (r) async {
    r.response.bufferOutput = false;
    for (var i = 0; i < 400; i++) {
      r.response.add(ts);
      await r.response.flush();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  };
  Future<void> until(bool Function() done, {String? why}) async {
    for (var i = 0; i < 150 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue, reason: why);
  }

  const two =
      '#EXTINF:-1 tvg-id="c",Uno\nhttp://BASE/a\n'
      '#EXTINF:-1 tvg-id="c",Uno\nhttp://BASE/b\n';

  test('a source that goes silent: the other version takes over', () async {
    channelsOf(two);
    expect(channels, hasLength(1));
    silent('/a');
    steady('/b');
    var bytes = 0;
    final res = await open('/0/x');
    final sub = res.listen((c) => bytes += c.length);
    addTearDown(sub.cancel);
    await until(() => bytes > ts.length * 5, why: 'it went on with /b');
    expect(asked, ['/a', '/b']);
  });

  test('a piece and a playlist that stop halfway block nobody', () async {
    channelsOf('#EXTINF:-1,Uno\nhttp://BASE/l.m3u8\n');
    playlist('/l.m3u8', () => '#EXTM3U\n#EXTINF:4,\ns1.ts\n');
    silent('/s1.ts');
    final first = (await pieces('0')).single;
    expect((await get(first)).$1, 502);
    routes['/s1.ts'] = (r) async {
      r.response.add(ts);
      await r.response.close();
    };
    expect((await get(first)).$2.length, ts.length);
  });

  test('refused openings leave no connection open', () async {
    channelsOf('#EXTINF:-1,Uno\nhttp://BASE/none\n');
    for (var i = 0; i < 12; i++) {
      expect((await get('/0/x')).$1, 502);
    }
    expect(asked, hasLength(12));
    await until(() => source.connectionsInfo().total <= 2);
  });

  test('redirects keep the headers of the channel; cookies go back', () async {
    final seen = <String, HttpHeaders>{};
    channelsOf(
      '#EXTINF:-1,Uno\n#EXTVLCOPT:http-user-agent=MyBox/1.0\n'
      'http://us%40er:pa%3Ass@BASE/l.m3u8\n',
    );
    routes['/l.m3u8'] = (r) async {
      seen['first'] = r.headers;
      r.response.cookies.add(Cookie('pass', 'yes'));
      await r.response.redirect(Uri.parse('/edge/l.m3u8'));
    };
    routes['/edge/l.m3u8'] = (r) async {
      seen['edge'] = r.headers;
      r.response.write('#EXTM3U\n#EXTINF:4,\ns1.ts\n');
      await r.response.close();
    };
    routes['/edge/s1.ts'] = (r) async {
      seen['piece'] = r.headers;
      r.response.add(ts);
      await r.response.close();
    };
    final part = (await pieces('0')).single;
    expect((await get(part)).$1, 200);
    for (final h in seen.values) {
      expect(h.value('user-agent'), 'MyBox/1.0');
      expect(h.value('accept-encoding'), 'identity');
    }
    expect(
      seen['first']!.value('authorization'),
      'Basic ${base64.encode(utf8.encode('us@er:pa:ss'))}',
    );
    expect(seen['edge']!.value('cookie'), 'pass=yes');
    expect(seen['piece']!.value('cookie'), 'pass=yes');
  });

  test('HLS: one stays on the version being watched', () async {
    channelsOf(two);
    var dead = true;
    routes['/a'] = (r) async {
      if (dead) return; // Accepts and never answers.
      r.response.write('#EXTM3U\n#EXTINF:4,\na1.ts\n');
      await r.response.close();
    };
    playlist('/b', () => '#EXTM3U\n#EXTINF:4,\nb1.ts\n');
    await pieces('0');
    expect(asked, ['/a', '/b']);
    // Beyond the cooldown, and with the first one back.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    dead = false;
    await pieces('0');
    expect(asked, ['/a', '/b', '/b']);
  });

  test('HLS: a second viewer does not cut off the first', () async {
    channelsOf(two);
    for (final v in ['a', 'b']) {
      playlist(
        '/$v',
        () => '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\n$v.m3u8\n',
      );
    }
    var broken = false;
    routes['/a.m3u8'] = (r) async {
      if (broken) r.response.statusCode = 503;
      r.response.write('#EXTM3U\n#EXTINF:4,\na1.ts\n');
      await r.response.close();
    };
    playlist('/b.m3u8', () => '#EXTM3U\n#EXTINF:4,\nb1.ts\n');
    final anna = (await pieces('0')).single;
    await pieces('0', anna.split('/').last);
    broken = true;
    expect((await get(anna)).$1, 502);
    broken = false;
    await pieces('0'); // Bruno, on the other version.
    expect(asked, contains('/b'));
    await pieces('0', anna.split('/').last);
  });

  test('a range does not show the addresses of a playlist', () async {
    channelsOf('#EXTINF:-1,Uno\nhttp://BASE/live/mario/segreta/1.m3u8\n');
    Future<void> ranged(HttpRequest r, String text) async {
      final m = RegExp(r'bytes=(\d+)-')
          .firstMatch(r.headers.value('range') ?? '');
      if (m != null) r.response.statusCode = 206;
      r.response.write(text.substring(int.parse(m?[1] ?? '0')));
      await r.response.close();
    }

    final base = 'http://127.0.0.1:${source.port}/live/mario/segreta';
    routes['/live/mario/segreta/1.m3u8'] = (r) =>
        ranged(r, '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\n$base/low\n');
    routes['/live/mario/segreta/low'] = (r) =>
        ranged(r, '#EXTM3U\n#EXTINF:4,\n$base/s1.ts\n');
    routes['/live/mario/segreta/s1.ts'] = (r) => ranged(r, 'GGGGGGGGGGGGGGGG');
    final inner = (await pieces('0')).single;
    for (final path in ['/0/x', inner]) {
      for (final range in ['bytes=1-', 'bytes=0-60', 'bytes=0-']) {
        final (status, text) = await get(path, range: range);
        expect(status, 200, reason: '$path $range');
        expect(text, startsWith('#EXTM3U'));
        expect(text, isNot(contains('segreta')));
      }
    }
    final piece = (await pieces('0', inner.split('/').last)).single;
    final (status, text) = await get(piece, range: 'bytes=10-');
    expect((status, text), (206, 'GGGGGG'));
  });

  test('wrong types and error messages given as good', () async {
    channelsOf(
      '#EXTINF:-1,Uno\nhttp://BASE/live.php\n'
      '#EXTINF:-1 tvg-id="c",Due\nhttp://BASE/busy\n'
      '#EXTINF:-1 tvg-id="c",Due\nhttp://BASE/l.m3u8\n',
    );
    Future<void> say(HttpRequest r, String type, List<int> body) async {
      r.response.headers.set('content-type', type);
      r.response
        ..contentLength = body.length
        ..add(body);
      await r.response.close();
    }

    routes['/live.php'] = (r) => say(r, 'text/html; charset=UTF-8', ts);
    routes['/busy'] = (r) =>
        say(r, 'application/json', utf8.encode('{"error":"max connections"}'));
    playlist(
      '/l.m3u8',
      () => '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key.php"\ns1.ts\n',
    );
    routes['/key.php'] = (r) => say(r, 'text/html', List.filled(16, 0xa7));
    expect((await get('/0/x')).$1, 200);
    final (status, text) = await get('/1/x');
    expect(status, 200);
    expect(text, contains('#EXTM3U'));
    final key = RegExp(r'URI="[^"]*?([^/"]+)"').firstMatch(text)![1]!;
    expect((await get('/1/$key')).$1, 200);
  });

  test('whoever waited in the queue does not wait again', () async {
    channelsOf('#EXTINF:-1,Uno\nhttp://BASE/mute\n');
    routes['/mute'] = (_) {};
    final time = Stopwatch()..start();
    final all = await Future.wait([for (var i = 0; i < 6; i++) get('/0/x')]);
    expect(all.map((r) => r.$1).toSet(), {502});
    expect(time.elapsed, lessThan(const Duration(seconds: 3)));
    expect(asked, hasLength(1));
  });

  test('pieces without a length are downloaded once; names reused', () async {
    channelsOf('#EXTINF:-1,Uno\nhttp://BASE/l.m3u8\n');
    playlist('/l.m3u8', () => '#EXTM3U\n#EXTINF:4,\n0.ts\n');
    routes['/0.ts'] = (r) async {
      r.response
        ..headers.set('cache-control', 'no-cache')
        ..bufferOutput = false
        ..add(ts);
      await r.response.flush();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      r.response.add(ts);
      await r.response.close();
    };
    final part = (await pieces('0')).single;
    final all = await Future.wait([for (var i = 0; i < 3; i++) get(part)]);
    expect(all.map((r) => r.$2.length).toSet(), {ts.length * 2});
    expect(asked.where((p) => p == '/0.ts'), hasLength(1));
    final res = await open(part);
    await res.drain<void>();
    expect(res.headers.value('cache-control'), 'private, max-age=8');
  });

  test('a film whose source goes silent is given up', () async {
    channelsOf('#EXTINF:5400,Film\nhttp://BASE/film.mp4\n');
    routes['/film.mp4'] = (r) async {
      r.response.contentLength = 1 << 30;
      r.response.add(ts);
      await r.response.flush();
    };
    final res = await open('/0/x');
    final ended = Completer<void>();
    res.listen(
      (_) {},
      onError: (_) => ended.isCompleted ? null : ended.complete(),
      onDone: () => ended.isCompleted ? null : ended.complete(),
    );
    await ended.future.timeout(const Duration(seconds: 5));
  });

  test('a radio that ends in .mp3 is a stream like the others', () async {
    channelsOf('#EXTINF:-1 radio="true",Radio\nhttp://BASE/r.mp3\n');
    steady('/r.mp3');
    final got = [0, 0];
    for (var i = 0; i < 2; i++) {
      final sub = (await open('/0/x')).listen((c) => got[i] += c.length);
      addTearDown(sub.cancel);
    }
    await until(() => got.every((n) => n > ts.length * 3));
    expect(asked, ['/r.mp3']);
  });

  test('names in the addresses, and waiting for the next piece', () {
    final out = rewriteHls(
      '#EXTM3U\n#EXT-X-DEFINE:NAME="h",VALUE="cdn.example"\n'
      '#EXT-X-DEFINE:QUERYPARAM="k"\n'
      '#EXT-X-SERVER-CONTROL:CAN-BLOCK-RELOAD=YES,PART-HOLD-BACK=1.0\n'
      '#EXTINF:4,\nhttp://{\$h}/s1.ts?k={\$k}\n',
      Uri.parse('http://x/l.m3u8?k=7'),
      (u) => '<$u>',
    );
    expect(out, contains('<http://cdn.example/s1.ts?k=7>'));
    expect(out, contains('#EXT-X-SERVER-CONTROL:PART-HOLD-BACK=1.0\n'));
  });
}
