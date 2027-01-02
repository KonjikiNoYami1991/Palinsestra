// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra/src/keychain_vault.dart';

/// Fake keychain; with [broken] every operation fails.
class FakeSecretStore implements SecretStore {
  final data = <String, String>{};
  final reads = <String>[];
  bool broken = false;
  String code = 'no-keyring';

  void _check() {
    if (broken) throw PlatformException(code: code);
  }

  @override
  Future<String?> read(String key) async {
    reads.add(key);
    _check();
    return data[key];
  }

  @override
  Future<void> write(String key, String value) async {
    _check();
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _check();
    data.remove(key);
  }

  @override
  Future<Map<String, String>> readAll() async {
    _check();
    return Map.of(data);
  }
}

/// A keychain that answers when the user does.
class _Waiting extends FakeSecretStore {
  var gate = Completer<void>();

  @override
  Future<String?> read(String key) async {
    final value = data[key];
    await gate.future;
    _check();
    return value;
  }
}

void main() {
  const creds = SourceCredentials(username: 'io', password: 'segreta');

  test('saves, reads back after a "restart", deletes', () async {
    final store = FakeSecretStore();
    await KeychainVault(store).write('epg:playlist:s1', creds);
    final key = store.data.keys.single;
    expect(key, matches(RegExp(r'^palinsestra\.cred\.[0-9a-f]+$')));
    expect(KeychainVault.idOf(key), 'epg:playlist:s1');

    // New instance = new start of the app: read from the keychain.
    final again = KeychainVault(store);
    expect((await again.read('epg:playlist:s1'))?.password, 'segreta');
    await again.delete('epg:playlist:s1');
    expect(store.data, isEmpty);
    expect(again.problem.value, isNull);
  });

  test('no keychain: memory only, notice, no file', () async {
    final store = FakeSecretStore()..broken = true;
    final v = KeychainVault(store);
    await v.write('s1', creds);
    expect(v.problem.value, contains('solo per questa sessione'));
    expect((await v.read('s1'))?.password, 'segreta');
    expect(store.data, isEmpty);
  });

  test('locked keychain: it says so in the right words', () async {
    final v = KeychainVault(
      FakeSecretStore()
        ..broken = true
        ..code = 'KeyringLocked',
    );
    expect(await v.read('s1'), isNull);
    expect(v.problem.value, startsWith('Portachiavi bloccato'));
  });

  test('damaged entry = missing credentials', () async {
    final store = FakeSecretStore();
    store.data[KeychainVault.keyOf('s1')] = '{non json';
    expect(await KeychainVault(store).read('s1'), isNull);
  });

  test(
    'refused permission: nothing is written over what was not read',
    () async {
      // On Android there is no permission to give: see below.
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final store = FakeSecretStore();
      await KeychainVault(store).write('s1', creds);
      final saved = {...store.data};
      final v = KeychainVault(store);
      store.broken = true;
      expect(await v.read('s1'), isNull);
      expect(v.isUnread('s1'), isTrue);
      store.broken = false;
      await v.write('s1', const SourceCredentials(username: 'altro'));
      expect(store.data, saved);
      expect((await v.read('s1'))?.username, 'altro');
      expect((await KeychainVault(store).read('s1'))?.password, 'segreta');
    },
  );

  test(
    'typed while the keychain was waiting: the new password holds',
    () async {
      final store = _Waiting()
        ..data[KeychainVault.keyOf('s1')] = '{"password":"old"}';
      final v = KeychainVault(store);
      for (final refused in [false, true]) {
        final reading = v.read('s1');
        await v.write('s1', const SourceCredentials(password: 'new'));
        store.broken = refused;
        store.gate.complete();
        expect((await reading)?.password, 'new');
        expect((await v.read('s1'))?.password, 'new');
        expect(v.isUnread('s1'), isFalse);
        await v.delete('s1');
        store.gate = Completer();
      }
    },
  );

  test('refused on Linux: asked once, even if many ask together', () async {
    final store = FakeSecretStore()
      ..broken = true
      ..code = 'KeyringLocked';
    final v = KeychainVault(AskOnceStore(store));
    await Future.wait([
      for (final id in ['s1', 's2', 's3']) v.read(id),
    ]);
    await v.read('s1');
    await v.write('s4', creds);
    expect(store.reads, hasLength(1));
    expect(v.problem.value, startsWith('Portachiavi bloccato'));
    expect(v.isUnread('s3'), isTrue);

    // Any other problem may pass.
    final other = FakeSecretStore()..broken = true;
    final w = KeychainVault(AskOnceStore(other));
    expect(await w.read('s1'), isNull);
    other.broken = false;
    other.data[KeychainVault.keyOf('s1')] = '{"password":"x"}';
    expect((await w.read('s1'))?.password, 'x');
  });

  group('single entry (macOS)', () {
    test('older entries are copied once, and stay', () async {
      final store = FakeSecretStore()..data.addAll({'a': '1', 'b': '2'});
      final first = SingleEntryStore(store);
      expect(await Future.wait([first.read('a'), first.read('b')]), ['1', '2']);
      expect(await first.read('c'), isNull);
      expect(store.data, containsPair('a', '1'));

      store.reads.clear();
      final again = SingleEntryStore(store);
      expect(await Future.wait([again.read('a'), again.read('b')]), ['1', '2']);
      expect(store.reads, [SingleEntryStore.entry]);
    });

    test('changes made together are all kept; deleted is deleted', () async {
      final store = FakeSecretStore()..data['a'] = 'old';
      final s = SingleEntryStore(store);
      await Future.wait([s.write('a', 'new'), s.write('b', '2')]);
      await s.delete('b');
      final again = SingleEntryStore(store);
      expect(await again.read('a'), 'new');
      expect(await again.read('b'), isNull);
      await again.delete('a');
      expect(await again.read('a'), isNull);
      expect(await SingleEntryStore(store).read('a'), isNull);
    });

    test('refused: asked once, nothing overwritten', () async {
      final store = FakeSecretStore();
      await SingleEntryStore(store).write('a', '1');
      final saved = {...store.data};
      store.reads.clear();
      final s = SingleEntryStore(store);
      store.broken = true;
      await expectLater(s.read('a'), throwsA(isA<PlatformException>()));
      store.broken = false;
      await expectLater(s.read('a'), throwsA(isA<PlatformException>()));
      await expectLater(s.write('b', '2'), throwsA(isA<PlatformException>()));
      expect(store.reads, hasLength(1));
      expect(store.data, saved);
    });
  });

  group('Android', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    /// What reaches the plugin: the method and its `resetOnError`.
    List<String> calls(Object? Function(int call, bool reset) answer) {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final made = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        final reset =
            ((call.arguments as Map)['options'] as Map)['resetOnError'];
        made.add('${call.method} $reset');
        return answer(made.length, reset == 'true');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      return made;
    }

    PlatformException lost() => PlatformException(
      code: 'Exception encountered',
      message: 'Migration failed after algorithm change (…)',
    );

    test('an error of the Keystore does not delete the passwords', () async {
      final made = calls((_, _) => throw lost());
      final v = KeychainVault(SystemSecretStore());
      expect(await v.read('s1'), isNull);
      expect(made, ['read false']);
      expect(v.problem.value, contains('scrivile di nuovo'));
    });

    test('typed again, a password that no longer opens is saved', () async {
      final store = FakeSecretStore();
      final v = KeychainVault(store);
      store.broken = true;
      expect(await v.read('s1'), isNull);
      store.broken = false;
      await v.write('s1', creds);
      expect((await KeychainVault(store).read('s1'))?.password, 'segreta');
      expect((v.isUnread('s1'), v.problem.value), (false, null));
    });

    test('a hitch while saving: a second attempt, nothing deleted', () {
      fakeAsync((async) {
        final made = calls((n, _) => n == 1 ? throw lost() : null);
        var saved = false;
        SystemSecretStore().write('a', '1').then((_) => saved = true);
        async.elapse(const Duration(seconds: 3));
        expect(saved, isTrue);
        expect(made, ['write false', 'write false']);
      });
    });

    test('key lost for good: saving starts the archive over', () {
      fakeAsync((async) {
        final made = calls((_, reset) => reset ? null : throw lost());
        var saved = false;
        SystemSecretStore().write('a', '1').then((_) => saved = true);
        async.elapse(const Duration(seconds: 3));
        expect(saved, isTrue);
        expect(made, ['write false', 'write false', 'write true']);
      });
    });

    test('any other error deletes nothing', () async {
      final made = calls((_, _) => throw PlatformException(code: 'x'));
      await expectLater(
        SystemSecretStore().write('a', '1'),
        throwsA(isA<PlatformException>()),
      );
      expect(made, ['write false']);
    });
  });
}
