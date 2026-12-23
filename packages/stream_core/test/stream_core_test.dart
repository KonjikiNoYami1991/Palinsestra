// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('palinsestra-stream-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('HLS', () {
    final base = Uri.parse('http://h/live/index.m3u8');
    String link(Uri u) => 'X<$u>';

    test('riscrive righe e URI, il resto resta identico', () {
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

    test('non tocca chiavi non http', () {
      const text = '#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://k"\n';
      expect(rewriteHls(text, base, link), text);
    });

    test('riconosce le playlist', () {
      expect(looksLikePlaylist(utf8.encode('\ufeff#extm3u\n')), isTrue);
      expect(looksLikePlaylist([0x47, 0x40, 0]), isFalse);
    });
  });

  test('registrazioni HLS: variante migliore con audio, formati rifiutati', () {
    expect(
      bestVariant(
        '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",URI="a.m3u8"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=900,AUDIO="a"\nsenza.m3u8\n'
        '#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=999,BANDWIDTH=100\nbassa.m3u8\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=500\nalta.m3u8\n',
      ),
      'alta.m3u8',
    );
    final p = MediaPlaylist.parse(
      '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-MEDIA-SEQUENCE:7\n'
      '#EXT-X-MAP:URI="i.mp4"\n#EXTINF:4,\na.m4s\n#EXT-X-ENDLIST\n',
    );
    expect((p.first, p.target, p.ended, p.unsupported), (7, 4, true, null));
    expect(p.segments.single, (uri: 'a.m4s', map: 'i.mp4'));
    expect(
      MediaPlaylist.parse('#EXT-X-KEY:METHOD=AES-128,URI="k"\n').unsupported,
      contains('cifrato'),
    );
  });

  test('nomi dei file: data, ora con millesimi, canale e trasmissione', () {
    expect(
      recordingBaseName(
        DateTime(2026, 12, 2, 20, 30, 5, 7),
        'Rai 1',
        'Telegiornale',
      ),
      '2026.12.02-20.30.05.007-Rai 1-Telegiornale',
    );
  });

  test('spazio libero letto dal sistema', () async {
    expect(await freeSpace(tmp.path), greaterThan(0));
    expect(await freeSpace('${tmp.path}/manca'), isNull);
  }, testOn: '!windows');

  test('XML: caratteri speciali e vietati, orari in UTC', () {
    expect(xmlEscape('a<b & "c"\u0001'), 'a&lt;b &amp; &quot;c&quot;');
    expect(
      xmltvTime(DateTime.utc(2026, 12, 22, 18, 5)),
      '20261222180500 +0000',
    );
  });

  test('regole automatiche: giorni, fascia oltre la mezzanotte, errori', () {
    RecordRule rule(Map<String, Object?> j) =>
        RecordRule.fromJson({'text': 'x', ...j});
    final night = rule({'fromMinute': 22 * 60, 'toMinute': 60});
    // Lunedì.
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
}
