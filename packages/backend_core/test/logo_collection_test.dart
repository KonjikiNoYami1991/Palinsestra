// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:test/test.dart';

void main() {
  final cases = jsonDecode(
    File('test/logos.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final asked = (cases['asked']! as List).cast<Map<String, Object?>>();
  final wanted = [
    for (final (i, a) in asked.indexed)
      (
        key: '$i',
        id: a['id']! as String,
        name: a['name']! as String,
        country: a['country']! as String,
        list: a['list'] as String? ?? 'l',
      ),
  ];

  test('downloaded once, an old copy is better than nothing', () async {
    var requests = 0, off = false;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) {
      requests++;
      if (off) r.response.statusCode = 500;
      r.response.write(
        jsonEncode(cases[r.uri.path.substring(1).replaceAll('.json', '')]),
      );
      r.response.close();
    });
    final dir = Directory.systemTemp.createTempSync('logos');
    addTearDown(() => dir.deleteSync(recursive: true));
    LogoCollection collection() =>
        LogoCollection(dir.path, source: 'http://127.0.0.1:${server.port}/');

    final found = await collection().find(wanted);
    for (final (i, a) in asked.indexed) {
      expect(found['$i'], a['logos'], reason: '${a['id']} ${a['name']}');
    }
    await collection().find(wanted);
    expect(requests, 2);
    File('${dir.path}/logos-2.jsonl').setLastModifiedSync(DateTime(2020));
    off = true;
    expect(await collection().find(wanted), hasLength(found.length));
  });
}
