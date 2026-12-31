// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:epg_core/epg_core.dart';
import 'package:epg_core/src/xz.dart';
import 'package:test/test.dart';

Stream<List<int>> pieces(List<int> bytes, int step) => Stream.fromIterable([
  for (var i = 0; i < bytes.length; i += step)
    bytes.sublist(i, min(i + step, bytes.length)),
]);

Matcher fails(String text) => throwsA(
  isA<FormatException>().having((e) => e.message, 'message', contains(text)),
);

void main() {
  // Two streams with zeros in between: small dictionary and unusual settings,
  // then the usual ones; CRC64 and CRC32.
  final two = File('test/fixtures/two-streams.xz').readAsBytesSync();
  final large = File('test/fixtures/large-dictionary.xz').readAsBytesSync();
  final once = [
    for (var i = 0; i < 3000; i++) '<p n="$i" k="${i * 7919 % 1000}"/>\n',
  ].join();

  Future<String> unpack(List<int> bytes, int step) =>
      utf8.decodeStream(decompress(pieces(bytes, step)));

  test('xz recognised and decompressed, in pieces of any size', () async {
    for (final step in [1, 7, 1000, two.length]) {
      expect(await unpack(two, step) == '$once$once', isTrue, reason: '$step');
    }
  });

  test('truncated or damaged', () async {
    for (final cut in [6, 100, two.length - 20, two.length - 1]) {
      await expectLater(unpack(two.sublist(0, cut), 50), fails('troncato'));
    }
    for (final at in [8, 14, 300, two.length - 400]) {
      final damaged = [...two];
      damaged[at] ^= 4;
      await expectLater(
        unpack(damaged, 1000),
        throwsFormatException,
        reason: '$at',
      );
    }
  });

  test('limits on memory and size', () async {
    await expectLater(
      unpackXz(pieces(large, 100), maxDictionary: 16 << 20).drain<void>(),
      fails('memoria'),
    );
    await expectLater(
      const XmltvReader(maxBytes: 1000000).read(pieces(large, 100)).toList(),
      fails('troppo grande'),
    );
    // Text without tags would all stay in memory.
    final text = Stream.fromIterable([
      utf8.encode('<tv><x>'),
      for (var i = 0; i < 20; i++) List.filled(1 << 20, 0x61),
    ]);
    await expectLater(
      const XmltvReader().read(text).toList(),
      fails('troppo grande'),
    );
  });
}
