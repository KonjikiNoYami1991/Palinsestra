// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter_test/flutter_test.dart';
import 'package:palinsestra/src/media_kit_engine.dart';
import 'package:palinsestra/src/playback.dart';

/// Numeri misurati con una libmpv di novembre 2026.
Timeline? read(
  LiveEdge edge,
  double position,
  double duration,
  double? cacheEnd, {
  double from = 0,
  bool seekable = true,
  bool eof = false,
  bool hls = true,
}) => edge.read(
  position: position,
  duration: duration,
  cache: {
    'cache-end': ?cacheEnd,
    'eof-cached': eof,
    'seekable-ranges': [
      if (cacheEnd != null) {'start': from, 'end': cacheEnd - 0.9},
    ],
  },
  network: true,
  seekable: seekable,
  partial: false,
  hls: hls,
);

void main() {
  test('Rai 1: è una diretta anche se dichiara tre ore di durata', () {
    final edge = LiveEdge();
    expect(read(edge, 0, 10775.87, null), isNull);
    final t = read(edge, 10771.08, 10799.9, 10799.9, from: 10770.04)!;
    expect(t.live, isTrue);
    expect(t.start.inSeconds, 10770);
    expect(t.end.inSeconds, 10799);
    read(edge, 10780.08, 10809.91, 10809.91, from: 10770.04);
    // Indietro oltre la memoria: la durata resta avanti, ma è sempre diretta.
    expect(read(edge, 9000, 10809.91, 9020, from: 8999)!.live, isTrue);
  });

  test('con la libmpv di prima la diretta resta tale', () {
    final t = read(LiveEdge(), 5.04, 29.9, 29.9, seekable: false)!;
    expect(t.live, isTrue);
  });

  test('un video HLS finito si scorre per intero, anche tutto in memoria', () {
    final edge = LiveEdge();
    expect(read(edge, 1.02, 600, 4.98)!.live, isFalse);
    final end = read(edge, 560, 600, 600, eof: true)!;
    expect(end.live, isFalse);
    expect(end.end.inSeconds, 600);
    // Per un attimo la fine non è ancora annunciata: poi si corregge.
    final short = LiveEdge();
    read(short, 1, 20, 20);
    expect(read(short, 2, 20, 20, eof: true)!.live, isFalse);
  });

  test('un file normale non è mai una diretta', () {
    expect(read(LiveEdge(), 5, 60, 60, hls: false)!.live, isFalse);
  });
}
