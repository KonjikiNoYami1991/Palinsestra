// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

@TestOn('linux || mac-os')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/license_data.dart' show appVersion;
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/update_section.dart';
import 'package:palinsestra/src/updater.dart';
import 'package:storage_core/language.dart';

/// A repository and its clone, with a fake install script.
class _Repo {
  _Repo(this.dir) {
    git(dir.path, ['init', '-q', '-b', 'main', upstream]);
    script('exit 0');
    commit('app/lib/a.dart', 'Prima versione');
    git(dir.path, ['clone', '-q', upstream, clone]);
  }

  final Directory dir;
  String get upstream => '${dir.path}/origine';
  String get clone => '${dir.path}/copia con spazi è';

  String git(String at, List<String> args) {
    final r = Process.runSync('git', [
      '-c',
      'user.name=prova',
      '-c',
      'user.email=prova@example.invalid',
      ...args,
    ], workingDirectory: at);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return '${r.stdout}'.trim();
  }

  void script(String body) => File('$upstream/install/app.sh')
    ..createSync(recursive: true)
    ..writeAsStringSync(body);

  void commit(String file, String title) {
    File('$upstream/$file')
      ..createSync(recursive: true)
      ..writeAsStringSync(title);
    git(upstream, ['add', '-A']);
    git(upstream, ['commit', '-q', '-m', title]);
  }

  InstallOrigin get origin =>
      InstallOrigin(source: clone, commit: git(clone, ['rev-parse', 'HEAD']));
}

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  expect(done(), isTrue);
}

void main() {
  late Directory dir;
  late _Repo repo;
  var quits = 0;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('palinsestra_updater');
    repo = _Repo(dir);
    quits = 0;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  AppUpdater updater({bool dispose = true}) {
    final u = AppUpdater(
      origin: repo.origin,
      settings: AppSettings(),
      folder: Directory('${dir.path}/stato è'),
      quit: () async => quits++,
      poll: const Duration(milliseconds: 20),
    );
    if (dispose) addTearDown(u.dispose);
    return u;
  }

  test('install.json says where the copy comes from', () {
    final exe = '${dir.path}/palinsestra';
    expect(InstallOrigin.find(executable: exe), isNull);
    final file = File('${dir.path}/install.json');
    file.writeAsStringSync('{"source": "/x", "commit": "--output=/etc/x"}');
    expect(InstallOrigin.find(executable: exe), isNull);
    file.writeAsStringSync(
      '{"source": "/a \\"b\\"", "commit": "${'a' * 40}", '
      '"date": "2026-12-25T21:00:00+01:00"}',
    );
    final o = InstallOrigin.find(executable: exe)!;
    expect(o.source, '/a "b"');
    expect(o.date!.toUtc().hour, 20);
  }, testOn: 'linux');

  test('it notices what is new, not the changes to the guides', () async {
    final u = updater();
    await u.check();
    expect(u.stage, UpdateStage.current);
    repo.commit('docs/guida.md', 'Guida');
    await u.check();
    expect(u.stage, UpdateStage.current);
    repo.commit('packages/uno/lib/src/b.dart', 'Correzione');
    repo.commit('app/lib/c.dart', 'Novità');
    await u.check();
    expect(u.stage, UpdateStage.available);
    expect(u.changes, ['Novità', 'Correzione']);
  });

  test('without network: silent on its own, a message if asked for', () async {
    final u = updater();
    Directory(repo.upstream).renameSync('${dir.path}/altrove');
    await u.check(quiet: true);
    expect(u.stage, UpdateStage.unknown);
    await u.check();
    expect(u.stage, UpdateStage.failed);
    expect(u.problem, contains('verifica la rete'));
  });

  test('compiles with the app open, then restarts', () async {
    // It waits like the real script, but for a file instead of the app closing.
    File('${repo.clone}/install/app.sh').writeAsStringSync(r'''
[ "$1" = --update ] || exit 1
cd "$PALINSESTRA_UPDATE_DIR"
printf build > state; sleep 0.2; printf ready > state
while [ ! -e fine ]; do sleep 0.05; done
''');
    repo.commit('app/lib/c.dart', 'Novità');
    final u = updater();
    await u.check();
    await u.install();
    expect(u.stage, UpdateStage.building);
    await _until(() => u.stage == UpdateStage.ready);
    // Windows answers at once, while the app is still closing: the script must
    // find the request to reopen it.
    await u.restart();
    expect(quits, 1);
    expect(File('${dir.path}/stato è/restart').existsSync(), isTrue);
    // The viewer chooses to stay: no surprise reopening later.
    u.stay();
    expect(File('${dir.path}/stato è/restart').existsSync(), isFalse);
    File('${dir.path}/stato è/fine').writeAsStringSync('');
    await _until(() => u.stage == UpdateStage.failed);
  });

  test('if the script stops it shows the reason', () async {
    File('${repo.clone}/install/app.sh').writeAsStringSync(
      'echo avvio; printf "\\n✗ Spazio finito\\n" >&2; exit 1',
    );
    repo.commit('app/lib/c.dart', 'Novità');
    final u = updater();
    await u.check();
    await u.install();
    await _until(() => u.stage == UpdateStage.failed);
    expect(u.problem, 'Spazio finito');
    // Even if it happened after the app closed.
    File('${dir.path}/stato è/state').writeAsStringSync('failed');
    final next = updater()..begin();
    expect(next.stage, UpdateStage.failed);
    expect(next.problem, 'Spazio finito');
    File('${dir.path}/stato è/state').writeAsStringSync('done');
    expect((updater()..begin()).justUpdated, isTrue);
  });

  test(
    'closed and reopened while it compiles: it goes on from there',
    () async {
      File('${repo.clone}/install/app.sh').writeAsStringSync(r'''
echo run >> "$PALINSESTRA_UPDATE_SCRIPT.runs"
cd "$PALINSESTRA_UPDATE_DIR"
printf build > state
while [ ! -e pronta ]; do sleep 0.05; done
printf ready > state
while [ ! -e fine ]; do sleep 0.05; done
printf 'done' > state
''');
      repo.commit('app/lib/c.dart', 'Novità');
      final first = updater(dispose: false);
      await first.check();
      await first.install();
      await _until(() => first.step == 'build');
      first.dispose();
      File('${dir.path}/stato è/restart').createSync();

      final second = updater()..begin();
      await second.check(quiet: true);
      expect((second.stage, second.step), (UpdateStage.building, 'build'));
      expect(second.buildingSince, isNotNull);
      expect(File('${dir.path}/stato è/restart').existsSync(), isFalse);
      await second.install();
      File('${dir.path}/stato è/pronta').createSync();
      await _until(() => second.stage == UpdateStage.ready);
      expect(
        File('${repo.clone}/install/app.sh.runs').readAsLinesSync(),
        hasLength(1),
      );
      File('${dir.path}/stato è/fine').createSync();
      await _until(() => second.justUpdated);
      expect(second.stage, UpdateStage.unknown);
    },
  );

  test(
    'the number of a script that is no longer there means nothing',
    () async {
      final state = Directory('${dir.path}/stato è')..createSync();
      File('${state.path}/state').writeAsStringSync('build');
      File('${state.path}/script.pid').writeAsStringSync('$pid');
      final u = updater()..begin();
      await u.check();
      expect(u.stage, UpdateStage.current);
    },
  );

  testWidgets('why an update failed stays there to be read', (tester) async {
    final state = Directory('${dir.path}/stato è')..createSync();
    File('${state.path}/state').writeAsStringSync('failed');
    File('${state.path}/log.txt').writeAsStringSync('✗ Spazio finito\n');
    final u = updater();
    await tester.runAsync(() async {
      u.begin();
      repo.commit('app/lib/c.dart', 'Novità');
      // What happens by itself half a minute after the start.
      await u.check(quiet: true);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: UpdateButton(updater: u)),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('update-button')));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();
    expect(find.text('Non è riuscito: Spazio finito'), findsOneWidget);
    // Asked for, the check happens.
    await tester.runAsync(u.check);
    expect(u.stage, UpdateStage.available);
  });

  testWidgets('without the source folder it says so, once by itself', (
    tester,
  ) async {
    final u = updater();
    Directory(repo.clone).renameSync('${dir.path}/altrove');
    await tester.runAsync(() => u.check(quiet: true));
    expect(u.stage, UpdateStage.failed);
    expect(u.problem, contains(repo.clone));
    expect(u.problem, isNot(contains('rete')));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: UpdateSection(updater: u)),
      ),
    );
    expect(find.textContaining('non c\'è più'), findsOneWidget);
    expect(find.text(u.command), findsNothing);
    u.dismiss();
    await tester.runAsync(() => u.check(quiet: true));
    expect(u.dismissed, isTrue);
  });

  test('rewritten history: still a new version, not an error', () async {
    final u = updater();
    // The project starts over, as on 29/12/2026.
    Directory('${repo.upstream}/.git').deleteSync(recursive: true);
    repo.git(dir.path, ['init', '-q', '-b', 'main', repo.upstream]);
    repo.commit('app/lib/a.dart', 'Da capo');
    await u.check();
    expect(u.stage, UpdateStage.available);
    expect(u.changes, ['Da capo']);
    expect(u.latest, isNotNull);
    // With the date of the installation only the changes that came later
    // count.
    final dated = AppUpdater(
      origin: InstallOrigin(
        source: repo.clone,
        commit: repo.origin.commit,
        date: DateTime.now().add(const Duration(minutes: 1)),
      ),
      settings: AppSettings(),
      folder: Directory('${dir.path}/stato è'),
      quit: () async {},
    );
    addTearDown(dated.dispose);
    await dated.check();
    expect(dated.stage, UpdateStage.current);
  });

  test('it reports which step the script is at', () async {
    File('${repo.clone}/install/app.sh').writeAsStringSync(r'''
cd "$PALINSESTRA_UPDATE_DIR"
printf tools > state
while [ ! -e avanti ]; do sleep 0.05; done
printf build > state
while [ ! -e fine ]; do sleep 0.05; done
''');
    repo.commit('app/lib/c.dart', 'Novità');
    final u = updater();
    await u.check();
    expect(u.wantsAttention, isTrue);
    await u.install();
    expect(u.step, isNull);
    await _until(() => u.step == 'tools');
    File('${dir.path}/stato è/avanti').writeAsStringSync('');
    await _until(() => u.step == 'build');
    expect(u.stage, UpdateStage.building);
    File('${dir.path}/stato è/fine').writeAsStringSync('');
    await _until(() => u.stage == UpdateStage.failed);
  });

  testWidgets('notice and settings', (tester) async {
    final u = updater();
    await tester.runAsync(() async {
      repo.commit('app/lib/c.dart', 'Novità');
      await u.check();
    });
    Widget page() => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(
            children: [
              UpdateButton(updater: u),
              UpdateNotice(updater: u),
              UpdateSection(updater: u),
              const UpdateSection(updater: null),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(page());
    expect(find.textContaining('(una modifica)'), findsOneWidget);
    expect(find.text('• Novità'), findsOneWidget);
    expect(find.textContaining('Versione installata: '), findsNWidgets(2));
    // The ready-made package: which version it is, and that it stays so.
    expect(find.text('Versione installata: $appVersion'), findsOneWidget);
    expect(find.textContaining('non si aggiornano da soli'), findsOneWidget);
    expect(find.textContaining('Ultimo controllo: '), findsOneWidget);
    final badge = tester.widget<Badge>(
      find.descendant(
        of: find.byKey(const Key('update-button')),
        matching: find.byType(Badge),
      ),
    );
    expect(badge.isLabelVisible, isTrue);
    expect(find.byKey(const Key('update-install')), findsOneWidget);
    systemLanguage = 'en';
    addTearDown(() => systemLanguage = 'it');
    await tester.pumpWidget(page());
    expect(
      find.textContaining('There is a new version, from '),
      findsOneWidget,
    );
    systemLanguage = 'it';
    await tester.pumpWidget(page());
    await tester.tap(find.byKey(const Key('settings-check-updates')));
    await tester.pump();
    expect(u.settings.checkUpdates, isFalse);
    await tester.tap(find.text('Più tardi'));
    await tester.pump();
    expect(find.byKey(const Key('update-notice')), findsNothing);
    expect(find.byKey(const Key('settings-update')), findsOneWidget);
  });
}
