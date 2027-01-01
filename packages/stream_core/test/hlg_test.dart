// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

// Parameter sets as a real 4K channel sends them (the same as the LG TV's
// test): BT.2020 SDR in the description, HLG only in the SEI.
const _sps =
    '420101022000000300b00000030000030099a001e020021c4d9447b914af016a121c1228'
    '000003000800000301978297b9f80004c4b40002625b20';
final _fixed = _sps.replaceFirst('6a121c12', '6a122412');

Uint8List _bytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);
String _hex(List<int> data) =>
    data.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List _init(String sei) {
  List<int> array(int type, String hex) => [
    ...[type, 0, 1, 0, hex.length ~/ 2],
    ..._bytes(hex),
  ];
  final body = [
    ...List.filled(22, 0),
    2,
    ...array(0xa1, _sps),
    ...array(0xa7, sei),
  ];
  return Uint8List.fromList([
    ..._bytes('0000001066747970'),
    ...List.filled(8, 0),
    ...[0, 0, 0, body.length + 8],
    ...'hvcC'.codeUnits,
    ...body,
  ]);
}

void main() {
  final hlg = _init('4e0193011280'), sdr = _init('4e0193010e80');
  final piece = Uint8List.fromList([
    ...'prima'.codeUnits,
    ..._bytes(_sps),
    ...List.filled(5000, 7),
    ..._bytes(_sps),
    ...'dopo'.codeUnits,
  ]);
  final wanted = _hex(piece).replaceAll(_sps, _fixed);

  test('the description says HLG, wherever the stream is split', () async {
    expect(SteadyHlg.learn(sdr), isNull);
    expect(SteadyHlg.learn(piece, sure: true), isNull);
    expect(SteadyHlg.learn(Uint8List.sublistView(hlg, 0, 60)), isNull);
    expect(SteadyHlg.learn(sdr, sure: true), isNotNull);
    final found = SteadyHlg.learn(hlg)!;
    for (final size in [1, 13, 58, 59, 60, 9999]) {
      final parts = [
        for (var i = 0; i < piece.length; i += size)
          piece.sublist(i, (i + size).clamp(0, piece.length)),
      ];
      final out = await found.through(Stream.fromIterable(parts)).toList();
      expect(_hex(out.expand((c) => c).toList()), wanted, reason: '$size');
    }
  });

  test(
    'HLG channels are corrected by the relay, the others untouched',
    () async {
      final source = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => source.close(force: true));
      source.listen((r) async {
        final [kind, name] = r.uri.pathSegments;
        final data = switch (name) {
          'x.m3u8' => utf8.encode(
            '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1'
            '${kind == 'hlg' ? ',VIDEO-RANGE=HLG' : ''}\nv.m3u8\n',
          ),
          'v.m3u8' => utf8.encode(
            '#EXTM3U\n#EXT-X-MAP:URI="i.mp4"\n#EXTINF:6,\ns.mp4\n',
          ),
          'i.mp4' => kind == 'hlg' ? hlg : sdr,
          _ => piece,
        };
        r.response
          ..contentLength = data.length
          ..add(data);
        await r.response.close();
      });
      final base = 'http://127.0.0.1:${source.port}';
      final channels = const LibraryBuilder()
          .build([
            LoadedPlaylist(
              const PlaylistSource(
                id: 'a',
                name: 'a',
                kind: SourceKind.url,
                location: '',
              ),
              M3uDocument.parseString(
                '#EXTM3U\n#EXTINF:-1,Uno\n$base/hlg/x.m3u8\n'
                '#EXTINF:-1,Due\n$base/sdr/x.m3u8\n',
              ),
            ),
          ])
          .allChannels
          .toList();
      final hub = StreamHub();
      addTearDown(hub.close);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) {
        final id = r.uri.pathSegments.first, name = r.uri.pathSegments.last;
        if (name == 'x') {
          hub.serve(
            r,
            ServedChannel(id, channels[int.parse(id)], const []),
            query: '',
          );
        } else {
          hub.servePart(r, id, name, query: '');
        }
      });
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      Future<List<int>> get(Uri url, [String? range]) async {
        final req = await client.getUrl(url);
        if (range != null) req.headers.set('range', range);
        return (await req.close()).expand((c) => c).toList();
      }

      for (final (i, header, body) in [
        (0, _hex(hlg).replaceFirst(_sps, _fixed), wanted),
        (1, _hex(sdr), _hex(piece)),
      ]) {
        Uri at(String name) =>
            Uri.parse('http://127.0.0.1:${server.port}/$i/$name');
        final master = utf8.decode(await get(at('x'))).trim().split('\n').last;
        final media = utf8.decode(await get(at(master.split('/').last)));
        final map = RegExp('URI="([^"]+)"').firstMatch(media)![1]!;
        expect(_hex(await get(at(map))), header);
        final segment = at(media.trim().split('\n').last);
        // Twice, the second time from memory; then as some players ask for it.
        for (final range in [null, null, 'bytes=0-', 'bytes=0-99999']) {
          expect(_hex(await get(segment, range)), body, reason: '$i $range');
        }
      }
    },
  );
}
