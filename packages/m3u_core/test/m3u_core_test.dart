// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:math';

import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

List<int> b(String s) => utf8.encode(s);

void expectRoundTrip(List<int> bytes) {
  final doc = M3uDocument.parse(bytes);
  expect(doc.toBytes(), equals(bytes));
}

const sample =
    '#EXTM3U x-tvg-url="https://e.example/a.xml.gz,https://e.example/b.xml"\n'
    '#EXTINF:-1 tvg-id="rai1.it" tvg-name="Rai 1" tvg-logo="https://l.example/rai1.png" group-title="Generalisti",Rai 1 HD\n'
    'https://s.example/rai1.m3u8\n'
    '\n'
    '# commento libero\n'
    '#EXTINF:-1 tvg-id="x" novita-2027="sì",Canale, con virgola\n'
    '#EXTGRP:Notizie\n'
    '#KODIPROP:inputstream=inputstream.adaptive\n'
    '#EXTVLCOPT:http-user-agent=Mozilla/5.0\n'
    'https://s.example/x.mpd|Referer=https%3A%2F%2Fsite.example%2F&User-Agent=Test\n'
    '#EXTINF:-1 tvg-id="wltv",WLTV\n'
    'plugin://plugin.video.wltvhelper/play/?ch=1\n';

void main() {
  group('byte-for-byte round trip', () {
    test('typical playlist', () => expectRoundTrip(b(sample)));

    test('CRLF', () => expectRoundTrip(b(sample.replaceAll('\n', '\r\n'))));

    test(
        'mixed terminators and \\r alone',
        () =>
            expectRoundTrip(b('#EXTM3U\r\n#EXTINF:-1,A\rhttp://a\nhttp://b')));

    test('BOM UTF-8', () => expectRoundTrip([0xEF, 0xBB, 0xBF, ...b(sample)]));

    test('Latin-1 / non UTF-8 bytes', () {
      final bytes = [
        ...b('#EXTINF:-1,Canal'),
        0xE9,
        ...b('\nhttp://x\n'),
        0xFF
      ];
      final doc = M3uDocument.parse(bytes);
      expect(doc.encoding, M3uEncoding.latin1);
      expect(doc.entries.first.title, 'Canalé');
      expect(doc.toBytes(), bytes);
    });

    test('UTF-16 LE and BE with BOM', () {
      const text = '#EXTM3U\r\n#EXTINF:-1 tvg-id="ç",Città 📺\r\nhttp://x\r\n';
      for (final little in [true, false]) {
        final bytes = <int>[little ? 0xFF : 0xFE, little ? 0xFE : 0xFF];
        for (final u in text.codeUnits) {
          bytes.addAll(little ? [u & 0xFF, u >> 8] : [u >> 8, u & 0xFF]);
        }
        final doc = M3uDocument.parse(bytes);
        expect(
            doc.encoding, little ? M3uEncoding.utf16le : M3uEncoding.utf16be);
        expect(doc.entries.single.title, 'Città 📺');
        expect(doc.entries.single.tvgId, 'ç');
        expect(doc.toBytes(), bytes);
        doc.entries.single.title = 'Nuovo';
        final again = M3uDocument.parse(doc.toBytes());
        expect(again.encoding, doc.encoding);
        expect(again.entries.single.title, 'Nuovo');
      }
    });

    test('UTF-16: unpaired surrogates and odd bytes stay identical', () {
      // Lone high surrogate (0xD800) in UTF-16 LE.
      expectRoundTrip([0xFF, 0xFE, 0x41, 0x00, 0x00, 0xD8, 0x0A, 0x00]);
      // Odd number of bytes: it is not UTF-16, it falls back on Latin-1.
      final odd = [0xFF, 0xFE, 0x41, 0x00, 0x42];
      expect(M3uDocument.parse(odd).encoding, M3uEncoding.latin1);
      expectRoundTrip(odd);
    });

    test('empty file and only spaces', () {
      expectRoundTrip([]);
      expectRoundTrip(b('   \n\n\t'));
    });

    test('unclosed quotes, attributes stuck together, strange spaces', () {
      expectRoundTrip(b('#EXTM3U\n'
          '#EXTINF: -1  tvg-id="a"tvg-name=\'B\' group-title="Rotto,Titolo\n'
          '  http://a  \n'));
    });

    test('fuzz: 3000 random documents', () {
      final rnd = Random(42);
      const pieces = [
        '#EXTM3U',
        '#EXTINF:',
        '-1',
        ' ',
        '\t',
        '"',
        "'",
        ',',
        '=',
        'tvg-id',
        'group-title',
        '#EXTGRP:',
        '#KODIPROP:',
        'http://x',
        'plugin://p',
        '|',
        '\n',
        '\r\n',
        '\r',
        '#',
        'è',
        '📺',
        'abc',
      ];
      for (var n = 0; n < 3000; n++) {
        final sb = StringBuffer();
        final len = rnd.nextInt(40);
        for (var i = 0; i < len; i++) {
          sb.write(pieces[rnd.nextInt(pieces.length)]);
        }
        final bytes = utf8.encode(sb.toString()).toList();
        if (rnd.nextInt(5) == 0) bytes.add(rnd.nextInt(256));
        if (rnd.nextInt(5) == 0) bytes.insertAll(0, [0xEF, 0xBB, 0xBF]);
        expectRoundTrip(bytes);
      }
    });
  });

  group('semantic reading', () {
    final doc = M3uDocument.parse(b(sample));
    final entries = doc.entries;

    test('channels and EPG', () {
      expect(entries, hasLength(3));
      expect(doc.epgUrls,
          ['https://e.example/a.xml.gz', 'https://e.example/b.xml']);
    });

    test('known attributes', () {
      final e = entries[0];
      expect(e.title, 'Rai 1 HD');
      expect(e.tvgId, 'rai1.it');
      expect(e.tvgLogo, 'https://l.example/rai1.png');
      expect(e.group, 'Generalisti');
      expect(e.duration, '-1');
    });

    test('title with comma, #EXTGRP and unknown attributes', () {
      final e = entries[1];
      expect(e.title, 'Canale, con virgola');
      expect(e.group, 'Notizie');
      expect(e.unknownAttributes, {'novita-2027': 'sì'});
    });

    test('KODIPROP before EXTINF: it belongs to the channel that follows', () {
      const text = '#EXTM3U\n'
          '#KODIPROP:inputstream=inputstream.adaptive\r\n'
          '#KODIPROP:inputstream.adaptive.manifest_type=mpd\n'
          '#EXTINF:-1,A\nhttp://a\n'
          '# commento\n'
          '#KODIPROP:x=y\n';
      final doc = M3uDocument.parseString(text);
      expect(doc.toText(), text);
      final e = doc.entries.single;
      expect(e.kodiProps, {
        'inputstream': 'inputstream.adaptive',
        'inputstream.adaptive.manifest_type': 'mpd',
      });
      expect(e.title, 'A');
      expect(e.hasOptionsBeforeExtinf, isTrue);
      // The final KODIPROP without a channel stays a loose line.
      expect(doc.nodes.last, isA<M3uRawNode>());
      expect(e.moveOptionsAfterExtinf(), isTrue);
      expect(e.moveOptionsAfterExtinf(), isFalse);
      expect(
        doc.toText(),
        '#EXTM3U\n#EXTINF:-1,A\n'
        '#KODIPROP:inputstream=inputstream.adaptive\r\n'
        '#KODIPROP:inputstream.adaptive.manifest_type=mpd\n'
        'http://a\n# commento\n#KODIPROP:x=y\n',
      );
    });

    test('KODIPROP, EXTVLCOPT and HTTP headers', () {
      final e = entries[1];
      expect(e.kodiProps, {'inputstream': 'inputstream.adaptive'});
      expect(e.streamUrl, 'https://s.example/x.mpd');
      expect(e.httpHeaders, {
        'User-Agent': 'Test', // the | suffix wins over #EXTVLCOPT
        'Referer': 'https://site.example/',
      });
    });

    test('plugin:// links of Kodi', () {
      expect(entries[2].isPluginUrl, isTrue);
      expect(entries[0].isPluginUrl, isFalse);
    });

    test('URL without #EXTINF', () {
      final d = M3uDocument.parse(b('http://solo-url\n'));
      expect(d.entries.single.title, 'http://solo-url');
    });

    test('orphan #EXTINF', () {
      final d = M3uDocument.parse(
          b('#EXTINF:-1,Senza URL\n#EXTINF:-1,Ok\nhttp://ok\n'));
      expect(d.entries.single.title, 'Ok');
      expect(d.orphanLines.single.text, '#EXTINF:-1,Senza URL');
    });
  });

  group('surgical edits', () {
    test('duration of #EXTINF: only its token changes', () {
      String edit(String line, String? value) {
        final doc = M3uDocument.parse(b('$line\nhttp://x\n'));
        doc.entries.single.duration = value;
        return utf8.decode(doc.toBytes()).split('\n').first;
      }

      expect(
          edit('#EXTINF:-1 tvg-id="a",T', '3600'), '#EXTINF:3600 tvg-id="a",T');
      expect(
          edit('#EXTINF: -1  tvg-id="a",T', '0'), '#EXTINF: 0  tvg-id="a",T');
      expect(edit('#EXTINF:-1,T', '120.5'), '#EXTINF:120.5,T');
      expect(edit('#EXTINF:tvg-id="a",T', '-1'), '#EXTINF:-1 tvg-id="a",T');
      expect(edit('#EXTINF:,T', '-1'), '#EXTINF:-1,T');
      expect(edit('#EXTINF:-1 tvg-id="a",T', null), '#EXTINF:tvg-id="a",T');
      expect(edit('#EXTINF:-1,T', null), '#EXTINF:,T');
      expect(edit('#EXTINF:,T', null), '#EXTINF:,T');
      expect(edit('#EXTINF', '-1'), '#EXTINF:-1,');
      final doc = M3uDocument.parse(b('#EXTINF:-1 a="1",T\nhttp://x\n'));
      doc.entries.single.duration = '30';
      expect(doc.entries.single.duration, '30');
      expect(doc.entries.single.attribute('a'), '1');
      expect(doc.entries.single.title, 'T');
      expect(() => doc.entries.single.duration = '1 2', throwsArgumentError);
      expect(() => doc.entries.single.duration = '', throwsArgumentError);
    });

    test('duration on a channel without #EXTINF', () {
      final doc = M3uDocument.parse(b('#EXTM3U\nhttp://x\n'));
      doc.entries.single.duration = '10';
      expect(utf8.decode(doc.toBytes()), contains('#EXTINF:10,'));
    });

    test('changing an attribute touches only that line', () {
      final bytes = b(sample.replaceAll('\n', '\r\n'));
      final doc = M3uDocument.parse(bytes);
      doc.entries[0].setAttribute('tvg-logo', 'https://nuovo/logo.png');
      final before = utf8.decode(bytes).split('\r\n');
      final after = utf8.decode(doc.toBytes()).split('\r\n');
      expect(after.length, before.length);
      for (var i = 0; i < before.length; i++) {
        if (i == 1) {
          expect(after[i],
              contains('tvg-logo="https://nuovo/logo.png" group-title'));
        } else {
          expect(after[i], before[i], reason: 'line $i modified');
        }
      }
    });

    test('adding and removing attributes', () {
      final doc =
          M3uDocument.parseString('#EXTINF:-1 tvg-id="a",Titolo\nhttp://a\n');
      final e = doc.entries.single;
      e.setAttribute('tvg-chno', '5');
      expect(e.extinfLine!.text, '#EXTINF:-1 tvg-id="a" tvg-chno="5",Titolo');
      e.removeAttribute('tvg-id');
      expect(e.extinfLine!.text, '#EXTINF:-1 tvg-chno="5",Titolo');
    });

    test('safe quotes and closing of broken quotes', () {
      final doc = M3uDocument.parseString(
          '#EXTINF:-1 tvg-id=abc group-title="Rotto,Titolo\nhttp://a\n');
      final e = doc.entries.single;
      e.setAttribute('tvg-id', 'con spazio');
      e.setAttribute('group-title', 'Sistemato');
      expect(e.extinfLine!.text,
          '#EXTINF:-1 tvg-id="con spazio" group-title="Sistemato",Titolo');
    });

    test('title and group consistent with #EXTGRP', () {
      final doc =
          M3uDocument.parseString('#EXTINF:-1,Vecchio\n#EXTGRP:A\nhttp://a\n');
      final e = doc.entries.single;
      e.title = 'Nuovo, bello';
      e.group = 'B';
      expect(doc.toText(), '#EXTINF:-1,Nuovo, bello\n#EXTGRP:B\nhttp://a\n');
    });

    test('KODIPROP added before the URL with the same line break', () {
      final doc = M3uDocument.parseString('#EXTINF:-1,A\r\nhttp://a\r\n');
      doc.entries.single
          .setKodiProp('inputstream.adaptive.manifest_type', 'mpd');
      expect(doc.toText(),
          '#EXTINF:-1,A\r\n#KODIPROP:inputstream.adaptive.manifest_type=mpd\r\nhttp://a\r\n');
    });

    test('adding and moving channels without merging lines', () {
      final doc = M3uDocument.parseString('#EXTM3U\n#EXTINF:-1,A\nhttp://a');
      doc.addEntry(M3uEntry.create(
          title: 'B', url: 'http://b', attributes: {'tvg-id': 'b'}));
      expect(doc.toText(),
          '#EXTM3U\n#EXTINF:-1,A\nhttp://a\n#EXTINF:-1 tvg-id="b",B\nhttp://b\n');
      doc.moveEntry(doc.entries[1], 0);
      expect(doc.entries.map((e) => e.title), ['B', 'A']);
    });

    test('Latin-1 switches to UTF-8 only if needed', () {
      final doc = M3uDocument.parse(
          [...b('#EXTINF:-1,Canal'), 0xE9, ...b('\nhttp://x\n')]);
      doc.entries.single.title = 'Canale €';
      final out = doc.toBytes();
      expect(doc.encoding, M3uEncoding.utf8);
      expect(utf8.decode(out), '#EXTINF:-1,Canale €\nhttp://x\n');
    });

    test('several channels added and removed together', () {
      M3uEntry e(String n) => M3uEntry([
            M3uLine('#EXTINF:-1,$n', ''),
            M3uLine('http://$n', ''),
          ]);
      final doc = M3uDocument.parseString(
          '#EXTM3U\r\n#EXTINF:-1,A\r\nhttp://a\r\n# note\r\n'
          '#EXTINF:-1,B\r\nhttp://b');
      doc.addEntries([e('1'), e('2')], index: 1);
      doc.addEntries([e('3')], index: 9);
      doc.addEntries([e('4')]);
      doc.addEntries(const []);
      expect([for (final x in doc.entries) x.title],
          ['A', '1', '2', 'B', '3', '4']);
      doc.removeEntries([doc.entries[0], doc.entries[2], e('B')]);
      expect(
          doc.toText(),
          '#EXTM3U\r\n# note\r\n#EXTINF:-1,1\r\nhttp://1\r\n'
          '#EXTINF:-1,B\r\nhttp://b\r\n#EXTINF:-1,3\r\nhttp://3\r\n'
          '#EXTINF:-1,4\r\nhttp://4\r\n');
    });

    test('header: EPG added', () {
      final doc = M3uDocument.parseString('#EXTINF:-1,A\nhttp://a\n');
      doc.setHeaderAttribute('x-tvg-url', 'https://e.example/g.xml.gz');
      expect(doc.toText(),
          '#EXTM3U x-tvg-url="https://e.example/g.xml.gz"\n#EXTINF:-1,A\nhttp://a\n');
      expect(doc.epgUrls, ['https://e.example/g.xml.gz']);
    });
  });
}
