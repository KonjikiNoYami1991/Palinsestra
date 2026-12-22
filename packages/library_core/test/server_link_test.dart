// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

void main() {
  test('indirizzo del server come lo scrive l\'utente', () {
    String? base(String s) => ServerLink.parseAddress(s)?.base.toString();
    expect(base(' 192.168.1.5 '), 'http://192.168.1.5:8750/');
    expect(base('nas:9000'), 'http://nas:9000/');
    expect(base('[fd00::1]'), 'http://[fd00::1]:8750/');
    expect(base('https://tv.example/iptv/'), 'https://tv.example/iptv/');
    expect(base('http://tv.example'), 'http://tv.example/');
    expect(base('ftp://nas'), isNull);
    expect(base(''), isNull);
    final pasted = ServerLink.parseAddress(
      'http://nas:8750/playlist.m3u?token=abc',
    )!;
    expect('${pasted.base}', 'http://nas:8750/');
    expect(pasted.token, 'abc');
  });
}
