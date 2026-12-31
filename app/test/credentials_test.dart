// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/credentials_dialog.dart';

import 'helpers.dart';

void main() {
  test('credenziali aggiornate solo nel portachiavi', () async {
    final t = await testBackend();
    addTearDown(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final lib = LibraryController(t.backend);
    final id = await lib.addSource(name: 'L', location: t.playlistFile.path);
    expect(await lib.usernameOf(id), isNull);

    await lib.updateCredentials(id, username: ' io ', password: 'pw');
    var saved = await t.backend.credentials.read(id);
    expect(saved!.username, 'io');
    expect(saved.password, 'pw');

    // Empty password: the previous one stays.
    await lib.updateCredentials(id, username: 'io', password: '', token: 'tk');
    saved = await t.backend.credentials.read(id);
    expect(saved!.password, 'pw');
    expect(saved.token, 'tk');
    expect(await lib.usernameOf(id), 'io');

    // Empty user name: removed.
    await lib.updateCredentials(id, username: '');
    expect(await lib.usernameOf(id), isNull);
    expect(
      lib.sources.firstWhere((s) => s.id == id).location,
      isNot(contains('pw')),
    );
  });

  test('errori che dipendono dalle credenziali', () {
    expect(isCredentialError('HTTP 401 per https://x/…'), isTrue);
    expect(isCredentialError('HTTP 403 per https://x/…'), isTrue);
    expect(isCredentialError('Credenziali mancanti: password'), isTrue);
    expect(isCredentialError('HTTP 404 per https://x/…'), isFalse);
    expect(isCredentialError(null), isFalse);
  });
}
