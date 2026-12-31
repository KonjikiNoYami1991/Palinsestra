// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

void main() {
  final cases = (jsonDecode(
    File('test/foreign_lists.json').readAsStringSync(),
  ) as List).cast<Map<String, Object?>>();
  for (final c in cases) {
    test(c['name'], () {
      String? read() => ForeignList.toM3u(
        utf8.encode(c['text']! as String),
        base: Uri.tryParse(c['base'] as String? ?? 'http://x.it/'),
      );
      if (c['error'] case final String error) {
        expect(
          read,
          throwsA(
            isA<FormatException>().having((e) => e.message, 'motivo', error),
          ),
        );
      } else {
        expect(read(), c['m3u']);
      }
    });
  }

  test('what is exported to JSON is imported back the same', () {
    const text =
        '#EXTM3U url-tvg="http://x.it/g.xml"\n'
        '#EXTINF:-1 tvg-id="uno.it" tvg-logo="http://x.it/1.png" '
        'group-title="Italia",Uno\n'
        '#EXTVLCOPT:http-user-agent=P\n'
        'http://x.it/1.m3u8|X-Prova=a%20b\n'
        '#EXTINF:120,Due\nhttp://x.it/2.mp4\n';
    String json(String m3u) =>
        exportDocument(M3uDocument.parseString(m3u), M3uExportFormat.json);
    final out = json(text);
    // The order of the attributes may change.
    expect(
      jsonDecode(json(ForeignList.toM3u(utf8.encode(out))!)),
      jsonDecode(out),
    );
  });

  test('too many levels: an error, not a hang', () {
    for (final text in [
      '${'[' * 5000}${']' * 5000}',
      '${'<a>' * 5000}${'</a>' * 5000}',
    ]) {
      expect(
        () => ForeignList.toM3u(utf8.encode(text)),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'motivo',
            contains('livelli'),
          ),
        ),
      );
    }
  });
}
