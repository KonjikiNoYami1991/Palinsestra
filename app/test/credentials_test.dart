// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/credentials_dialog.dart';

import 'helpers.dart';

void main() {
  test('credentials updated only in the keychain', () async {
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

  testWidgets('the window closes without waiting for the download', (
    tester,
  ) async {
    late Backend backend;
    late Directory dir;
    late HttpServer slow;
    late LibraryController lib;
    await tester.runAsync(() async {
      HttpOverrides.global = null;
      final t = await testBackend();
      (backend, dir) = (t.backend, t.dir);
      lib = LibraryController(backend);
      // A provider that accepts the request and takes its time.
      slow = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      slow.listen((_) {});
      await backend.saveSource(
        PlaylistSource(
          id: 'u',
          name: 'Mia',
          kind: SourceKind.url,
          location: 'http://127.0.0.1:${slow.port}/a.m3u',
        ),
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCredentialsDialog(
              context,
              lib,
              const PlaylistSource(
                id: 'u',
                name: 'Mia',
                kind: SourceKind.url,
                location: 'http://x/a.m3u',
              ),
            ),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('credentials-password')), 'pw');
    await tester.tap(find.byKey(const Key('credentials-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('credentials-save')), findsNothing);
    expect(lib.loading, isTrue);
    expect((await backend.credentials.read('u'))?.password, 'pw');

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => slow.close(force: true));
    while (lib.loading) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.runAsync(() async {
      lib.dispose();
      await backend.close();
      dir.deleteSync(recursive: true);
    });
  });

  test('errors that depend on the credentials', () {
    expect(isCredentialError('HTTP 401 per https://x/…'), isTrue);
    expect(isCredentialError('HTTP 403 per https://x/…'), isTrue);
    expect(isCredentialError('Credenziali mancanti: password'), isTrue);
    expect(isCredentialError('HTTP 404 per https://x/…'), isFalse);
    expect(isCredentialError(null), isFalse);
  });
}
