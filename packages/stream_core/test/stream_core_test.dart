// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/storage_core.dart';
import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('palinsestra-stream-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('HLS', () {
    final base = Uri.parse('http://h/live/index.m3u8');
    String link(Uri u) => 'X<$u>';

    test('rewrites lines and URIs, the rest stays identical', () {
      const text =
          '#EXTM3U\r\n#EXT-X-NUOVO:a=1\r\n'
          '#EXT-X-KEY:METHOD=AES-128,URI="k.bin",IV=0x1\r\n'
          '#EXTINF:4,\r\nseg 1.ts\r\n# commento URI="x"\r\n/abs.ts?a=1\r\n';
      expect(
        rewriteHls(text, base, link),
        '#EXTM3U\r\n#EXT-X-NUOVO:a=1\r\n'
        '#EXT-X-KEY:METHOD=AES-128,URI="X<http://h/live/k.bin>",IV=0x1\r\n'
        '#EXTINF:4,\r\nX<http://h/live/seg%201.ts>\r\n'
        '# commento URI="x"\r\nX<http://h/abs.ts?a=1>\r\n',
      );
    });

    test('does not touch non-http keys', () {
      const text = '#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://k"\n';
      expect(rewriteHls(text, base, link), text);
    });

    test('recognises playlists', () {
      expect(looksLikePlaylist(utf8.encode('\ufeff#extm3u\n')), isTrue);
      expect(looksLikePlaylist([0x47, 0x40, 0]), isFalse);
    });
  });

  group('DASH', () {
    final base = Uri.parse('http://h/live/m.mpd?k=1');
    (String, List<DashTemplate>) rewrite(String periods, {bool live = true}) {
      final links = <DashTemplate>[];
      final text =
          DashManifest.parse(
            '<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" '
            'type="${live ? 'dynamic' : 'static'}">$periods</MPD>',
          )!.rewrite(
            base,
            now: DateTime.utc(2027),
            link: (t, {nested = false}) {
              links.add(t);
              return 'L${links.length - 1}?${t.query}';
            },
          );
      return (text, links);
    }

    test('templates: each track gets its own, with the numbers only', () {
      final (text, links) = rewrite(
        '<Location>http://h2/x/m.mpd?s=2</Location>'
        '<UTCTiming schemeIdUri="urn:mpeg:dash:utc:http-iso:2014" '
        'value="http://clock/"/>'
        '<Period><BaseURL>p/</BaseURL><AdaptationSet><SegmentTemplate '
        'timescale="10" initialization="\$RepresentationID\$/i.mp4?a=1&amp;b=2" '
        r'media="$RepresentationID$/$Bandwidth$-$Number%05d$.m4s?t=$Time$$$">'
        '<SegmentTimeline><S t="0" d="20" r="3"/></SegmentTimeline>'
        '</SegmentTemplate><Representation id="v=1" bandwidth="9"/>'
        '<Representation id="v=2" bandwidth="8">'
        '<BaseURL>http://cdn/q/</BaseURL></Representation>'
        '</AdaptationSet></Period>',
      );
      expect(text, isNot(anyOf(contains('http://h'), contains('cdn'))));
      expect(text, isNot(anyOf(contains('clock'), contains('BaseURL'))));
      expect(text, contains('2027-01-01T00:00:00.000Z'));
      expect('<SegmentTimeline>'.allMatches(text), hasLength(1));
      expect(text, contains(r'?n=$Number$&amp;t=$Time$"'));
      final media = links.where((t) => t.query.isNotEmpty).toList();
      expect(links.map((t) => '${t.key}'), [
        contains('palinsestra'),
        'http://h/live/p/v=1/i.mp4?a=1&b=2',
        contains('palinsestra'),
        'http://cdn/q/v=2/i.mp4?a=1&b=2',
      ]);
      expect(
        '${media.first.fill({'n': '42', 't': '100'})}',
        r'http://h/live/p/v=1/9-00042.m4s?t=100$',
      );
      for (final bad in ['', '../x', '1/2', '-1']) {
        expect(media.first.fill({'n': bad, 't': '1'}), isNull);
      }
    });

    test('lists and single files; the manifest is asked again where told', () {
      final (text, links) = rewrite(
        '<Period><AdaptationSet><SegmentList duration="2">'
        '<Initialization sourceURL="i.mp4"/><SegmentURL media="1.m4s"/>'
        '</SegmentList><Representation id="a"/></AdaptationSet>'
        '<AdaptationSet><Representation id="b"><BaseURL>b.mp4</BaseURL>'
        '<SegmentBase indexRange="0-9"/></Representation></AdaptationSet>'
        '</Period>',
        live: false,
      );
      expect(links.map((t) => '${t.key}'), [
        'http://h/live/i.mp4',
        'http://h/live/1.m4s',
        'http://h/live/b.mp4',
      ]);
      expect(text, contains('<BaseURL>L2?</BaseURL>'));
      expect(text, contains('indexRange="0-9"'));
      expect(text, isNot(contains('UTCTiming')));
      final moved = DashManifest.parse(
        '<MPD><Location>/n.mpd</Location></MPD>',
      );
      expect('${moved!.again(base)}', 'http://h/n.mpd');
      expect(moved.protected, isFalse);
      expect(
        DashManifest.parse('<MPD><ContentProtection/></MPD>')!.protected,
        isTrue,
      );
      expect(DashManifest.parse('<html></html>'), isNull);
      expect(DashManifest.parse('<MPD'), isNull);
    });
  });

  test('HLS recordings: best variant with audio, refused formats', () {
    const master =
        '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Uno, due",'
        'LANGUAGE="en",URI="a.m3u8"\n'
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",DEFAULT=YES,URI="b.m3u8"\n'
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="z",URI="z.m3u8"\n'
        '#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=999,BANDWIDTH=100\nbassa.m3u8\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=500\nalta.m3u8\n';
    final joined = chooseHls(master)!;
    expect(joined.video, 'alta.m3u8');
    expect(joined.audio, isEmpty);
    final apart = chooseHls(
      '$master#EXT-X-STREAM-INF:BANDWIDTH=900,AUDIO="a"\nsenza.m3u8\n',
    )!;
    expect(apart.video, 'senza.m3u8');
    expect([for (final a in apart.audio) a.uri], ['b.m3u8', 'a.m3u8']);
    expect(apart.audio.last.name, 'Uno, due');
    final p = MediaPlaylist.parse(
      '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-MEDIA-SEQUENCE:7\n'
      '#EXT-X-MAP:URI="i.mp4"\n#EXTINF:4,\na.m4s\n#EXT-X-ENDLIST\n',
    );
    expect((p.first, p.target, p.ended, p.unsupported), (7, 4, true, null));
    expect((p.segments.single.uri, p.segments.single.map), ('a.m4s', 'i.mp4'));
    expect((p.segments.single.key, p.segments.single.jump), (null, false));
    final open = MediaPlaylist.parse(
      '#EXT-X-MEDIA-SEQUENCE:258\n#EXT-X-KEY:METHOD=AES-128,URI="k"\na.ts\n'
      '#EXT-X-KEY:METHOD=AES-128,URI="k,2",IV=0x0A\nb.ts\n'
      '#EXT-X-KEY:METHOD=NONE\nc.ts\n',
    );
    expect(open.unsupported, isNull);
    final [a, b, c] = open.segments;
    expect(a.key!.iv.sublist(13), [0, 1, 2], reason: 'the segment number');
    expect((b.key!.uri, b.key!.iv.last), ('k,2', 10));
    expect(c.key, isNull);
    // With a licence, or a key that is not simply handed over: never.
    for (final key in [
      'METHOD=SAMPLE-AES,URI="k"',
      'METHOD=SAMPLE-AES-CTR,URI="k"',
      'METHOD=AES-128,URI="skd://k"',
      'METHOD=AES-128,KEYFORMAT="com.apple.streamingkeydelivery",URI="k"',
      'METHOD=AES-128',
    ]) {
      expect(
        MediaPlaylist.parse('#EXT-X-KEY:$key\na.ts\n').unsupported,
        contains('cifrato'),
        reason: key,
      );
    }
  });

  test('file names: date, time with milliseconds, channel and programme', () {
    expect(
      recordingBaseName(
        DateTime(2026, 12, 2, 20, 30, 5, 7),
        'Rai 1',
        'Telegiornale',
      ),
      '2026.12.02-20.30.05.007-Rai 1-Telegiornale',
    );
  });

  test('health: speed, gaps, verdict, JSON round trip', () {
    final h = RecordingHealth();
    final t = DateTime.utc(2026);
    for (var i = 0; i <= 60; i++) {
      h.received(1000000, t.add(Duration(seconds: i)));
    }
    final now = t.add(const Duration(seconds: 60));
    expect(h.rate(now), 8000000);
    expect(h.averageRate, closeTo(8000000, 200000));
    expect(h.quality, RecordingQuality.good);
    // A short wait or one without errors is not a gap.
    h.received(1, now.add(const Duration(seconds: 2)), broken: true);
    expect(h.holeCount, 0);
    h.received(1, now.add(const Duration(seconds: 12)), broken: true);
    expect(h.lost, const Duration(seconds: 10));
    expect(h.quality, RecordingQuality.poor);
    // A deliberate pause does not count.
    h.pause();
    h.received(1, now.add(const Duration(minutes: 9)), broken: true);
    expect(h.holeCount, 1);
    final back = RecordingHealth.fromJson(jsonDecode(jsonEncode(h.toJson())));
    expect(back.toJson(), h.toJson());
    expect(RecordingHealth.fromJson('x').quality, RecordingQuality.good);
  });

  test('MPEG-TS continuity, even with split packets', () {
    List<int> packet(int pid, int counter, {bool announced = false}) => [
      0x47,
      pid >> 8,
      pid & 0xff,
      (announced ? 0x30 : 0x10) | counter,
      if (announced) ...[1, 0x80],
      ...List.filled(announced ? 182 : 184, 0),
    ];
    final data = [
      for (var i = 0; i < 40; i++) ...packet(0x100, i % 16),
      ...packet(0x100, 7), // duplicate: 39 % 16
      ...packet(0x1fff, 3),
      ...packet(0x100, 11), // jump
      ...packet(0x100, 2, announced: true), // announced jump
      ...packet(0x100, 3),
    ];
    for (final size in [data.length, 100, 188, 1000]) {
      final c = TsContinuity();
      var jumps = 0;
      for (var i = 0; i < data.length; i += size) {
        jumps += c.scan(
          data.sublist(i, i + size > data.length ? data.length : i + size),
        );
      }
      expect(jumps, 1, reason: '$size');
    }
  });

  test('free space read from the system', () async {
    expect(await freeSpace(tmp.path), greaterThan(0));
    expect(await freeSpace('${tmp.path}/manca'), isNull);
  }, testOn: '!windows');

  test('XML: special and forbidden characters, times in UTC', () {
    expect(xmlEscape('a<b & "c"\u0001'), 'a&lt;b &amp; &quot;c&quot;');
    expect(
      xmltvTime(DateTime.utc(2026, 12, 22, 18, 5)),
      '20261222180500 +0000',
    );
  });

  test('automatic rules: days, slot across midnight, errors', () {
    RecordRule rule(Map<String, Object?> j) =>
        RecordRule.fromJson({'text': 'x', ...j});
    final night = rule({'fromMinute': 22 * 60, 'toMinute': 60});
    // Monday.
    expect(night.acceptsStart(DateTime(2026, 12, 21, 23)), isTrue);
    expect(night.acceptsStart(DateTime(2026, 12, 21, 0, 30)), isTrue);
    expect(night.acceptsStart(DateTime(2026, 12, 21, 12)), isFalse);
    final monday = rule({
      'days': [1],
    });
    expect(monday.acceptsStart(DateTime(2026, 12, 21, 12)), isTrue);
    expect(monday.acceptsStart(DateTime(2026, 12, 22, 12)), isFalse);
    expect(RecordRule.fromJson(night.toJson()).toJson(), night.toJson());
    for (final bad in [
      {'text': ''},
      {
        'days': [8],
      },
      {'fromMinute': 1440},
      {'keep': 'tre'},
      {'match': 'boh'},
    ]) {
      expect(() => rule(bad), throwsFormatException, reason: '$bad');
    }
  });

  test('every channel through its own VPN', () async {
    Future<(int, List<String>)> proxy() async {
      final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => s.close(force: true));
      final asked = <String>[];
      s.listen((r) async {
        asked.add(r.uri.path);
        r.response.write('#EXTM3U\n#EXTINF:4,\nsegmento.ts\n');
        await r.response.close();
      });
      return (s.port, asked);
    }

    final ((vpn, viaVpn), (normal, viaNormal)) = (await proxy(), await proxy());
    addTearDown(() {
      NetworkOptions.current = const NetworkOptions();
      NetworkOptions.routes = const NetworkRoutes();
    });
    NetworkOptions.current = NetworkOptions(proxy: '127.0.0.1:$normal');
    NetworkOptions.routes = NetworkRoutes(
      tunnels: {'ch': NetworkTunnel(proxy: '127.0.0.1:$vpn')},
      rules: const {'c:id:rsi.ch': 'ch'},
    );
    final library = const LibraryBuilder().build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 'a',
          name: 'a',
          kind: SourceKind.url,
          location: '',
        ),
        M3uDocument.parseString(
          '#EXTM3U\n#EXTINF:-1 tvg-id="rsi.ch",RSI\nhttp://a.example/1/x.m3u8\n'
          '#EXTINF:-1 tvg-id="rai.it",Rai\nhttp://a.example/2/x.m3u8\n',
        ),
      ),
    ]);
    final hub = StreamHub();
    addTearDown(hub.close);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) {
      final n = library.allChannels.elementAt(
        int.parse(r.uri.pathSegments.first),
      );
      final id = r.uri.pathSegments.first;
      if (r.uri.pathSegments.last != 'x') {
        hub.servePart(r, id, r.uri.pathSegments.last, query: '');
      } else {
        hub.serve(r, ServedChannel(id, n, const []), query: '');
      }
    });
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => client.close(force: true));
    Future<String> get(Uri url) async =>
        utf8.decodeStream(await (await client.getUrl(url)).close());
    for (var i = 0; i < 2; i++) {
      final url = Uri.parse('http://127.0.0.1:${server.port}/$i/x');
      final part = (await get(url)).trim().split('\n').last;
      await get(
        url.replace(path: '/$i/${part.split('?').first.split('/').last}'),
      );
    }
    expect(viaVpn, ['/1/x.m3u8', '/1/segmento.ts']);
    expect(viaNormal, ['/2/x.m3u8', '/2/segmento.ts']);
  });
}
