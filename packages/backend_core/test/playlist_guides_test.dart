// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart' show wltvGuides;
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

void main() {
  List<List<String>> guides(String header, String url, [String? env]) =>
      playlistGuides(
        M3uDocument.parse(
          utf8.encode('#EXTM3U$header\n#EXTINF:-1,Uno\n$url\n'),
        ),
        environment: {'PALINSESTRA_WLTV_GUIDE': ?env},
      );
  const world = 'plugin://plugin.video.wltvhelper/?play/rai/Rai 1';

  test('WorldLiveTV has its guides, unless the playlist declares one', () {
    expect(guides('', world), wltvGuides);
    expect(guides(' url-tvg="http://a/1, http://a/2"', world), [
      ['http://a/1'],
      ['http://a/2'],
    ]);
    expect(guides('', 'http://s/1.ts'), isEmpty);
    expect(guides('', world, 'no'), isEmpty);
  });
}
