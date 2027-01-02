// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:palinsestra/src/ui/zap_delay.dart';

ChannelNode _channel(String name) => ChannelNode(ChannelKey(name), [
  ChannelVariant(
    source: const PlaylistSource(
      id: 's',
      name: 'Casa',
      kind: SourceKind.url,
      location: '',
    ),
    entry: M3uEntry.create(title: name, url: 'http://x/$name'),
    key: VariantKey('s', name, 0),
    order: 0,
    nameKey: name,
    excludedFromFailover: false,
  ),
]);

void main() {
  test('nextIndex goes round, and starts from an end when not in the list', () {
    expect(nextIndex(1, 1, 5), 2);
    expect(nextIndex(4, 1, 5), 0);
    expect(nextIndex(0, -1, 5), 4);
    expect(nextIndex(-1, 1, 5), 0);
    expect(nextIndex(-1, -1, 5), 4);
  });

  group('ZapDelay', () {
    final list = [for (var i = 0; i < 10; i++) _channel('$i')];
    late ChannelNode? watched;
    late List<String> opened;
    late ZapDelay zap;

    setUp(() {
      watched = list.first;
      opened = [];
      zap = ZapDelay(
        current: () => watched,
        open: (c) {
          opened.add(c.name);
          watched = c;
        },
      );
    });
    tearDown(() => zap.dispose());

    testWidgets('one step at a time opens at once', (tester) async {
      zap.step(1, list);
      expect(opened, ['1']);
      await tester.pump(const Duration(milliseconds: 700));
      zap.step(1, list);
      expect(opened, ['1', '2']);
      expect(zap.pending, isNull);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a key held down opens only the first and the last', (
      tester,
    ) async {
      final shown = <String?>[];
      zap.addListener(() => shown.add(zap.pending?.name));
      for (var i = 0; i < 5; i++) {
        zap.step(1, list);
        await tester.pump(const Duration(milliseconds: 33));
      }
      expect(opened, ['1']);
      expect(shown, ['2', '3', '4', '5']);
      await tester.pump(const Duration(milliseconds: 300));
      expect(opened, ['1', '5']);
      expect(shown.last, isNull);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('going back to the channel being watched opens nothing', (
      tester,
    ) async {
      zap
        ..step(1, list)
        ..step(1, list)
        ..step(-1, list);
      await tester.pump(const Duration(seconds: 1));
      expect(opened, ['1']);
    });

    testWidgets('a channel stopped or chosen meanwhile is left alone', (
      tester,
    ) async {
      zap
        ..step(1, list)
        ..step(1, list);
      watched = null;
      await tester.pump(const Duration(seconds: 1));
      expect(opened, ['1']);
      expect(zap.pending, isNull);

      watched = list.first;
      zap
        ..step(1, list)
        ..step(1, list);
      watched = list[7];
      await tester.pump(const Duration(seconds: 1));
      expect(opened, ['1', '1']);
    });
  });
}
