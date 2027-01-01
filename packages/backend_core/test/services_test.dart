// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

void main() {
  // In the Docker image the system is read-only: only the data folder can be
  // written, and with the system's temporary folder no guide ever arrived.
  test('guides are downloaded inside the data folder', () async {
    final root = Directory.systemTemp.createTempSync('palinsestra-test');
    addTearDown(() => root.deleteSync(recursive: true));
    final web = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => web.close(force: true));
    final dir = DataDir.resolve(root: root.path)..ensure();
    web.listen((r) {
      r.response
        ..write('<tv><channel id="a"><display-name>A</display-name></channel>')
        ..write('<programme channel="a" start="20270101000000 +0000" ')
        ..write('stop="20270101010000 +0000"><title>T</title></programme></tv>')
        ..close();
    });
    final left = Directory('${dir.cache}/guides/epgOld')
      ..createSync(recursive: true);
    await Process.run('touch', ['-d', '2020-01-01', left.path]);
    final services = AppServices.open(MemoryCredentialVault(), dir: dir);
    addTearDown(services.close);

    expect(left.existsSync(), isFalse, reason: 'left by an abrupt stop');
    final folder = services.epgUpdater.tempDir!;
    expect(folder.path, startsWith(dir.cache));
    await services.epgUpdater.update(
      'g',
      Uri.parse('http://127.0.0.1:${web.port}/g.xml'),
    );
    expect(services.epg.sourceInfo('g')?.importedAt, isNotNull);
    expect(folder.listSync(), isEmpty);
  }, testOn: '!windows');
}
