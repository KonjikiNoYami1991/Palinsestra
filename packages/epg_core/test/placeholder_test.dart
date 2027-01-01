// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:epg_core/epg_core.dart';
import 'package:test/test.dart';

void main() {
  test('notices are told from programmes', () {
    final cases =
        jsonDecode(File('test/placeholders.json').readAsStringSync()) as Map;
    for (final t in cases['notices'] as List) {
      expect(isPlaceholderTitle(t as String), isTrue, reason: t);
    }
    for (final t in cases['programmes'] as List) {
      expect(isPlaceholderTitle(t as String), isFalse, reason: t);
    }
  });

  test('a guide of notices leaves the channel to the next one', () async {
    final store = EpgStore.inMemory();
    addTearDown(store.close);
    final at = DateTime.utc(2027, 1, 1, 20);
    Stream<XmltvItem> guide(String title) => Stream.fromIterable([
      const EpgChannel(id: 'Sky TG24.it'),
      EpgProgramme(
        channelId: 'Sky TG24.it',
        start: at,
        stop: at.add(const Duration(hours: 1)),
        titles: [EpgText(title)],
      ),
    ]);
    await store.import('a', guide('EPG non disponibile'));
    await store.import('b', guide('News'));
    expect(store.nowNext('skytg24', at).now?.title, 'News');
  });
}
