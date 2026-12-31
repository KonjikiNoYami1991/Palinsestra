// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

@TestOn('linux || mac-os')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/update_section.dart';
import 'package:palinsestra/src/updater.dart';

/// Un repository e il suo clone, con uno script d'installazione finto.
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

  AppUpdater updater() {
    final u = AppUpdater(
      origin: repo.origin,
      settings: AppSettings(),
      folder: Directory('${dir.path}/stato è'),
      quit: () async => quits++,
      poll: const Duration(milliseconds: 20),
    );
    addTearDown(u.dispose);
    return u;
  }

  test('install.json dice da dove viene la copia', () {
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

  test('si accorge delle novità, non delle modifiche alle guide', () async {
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

  test('senza rete: in silenzio da sola, un messaggio se richiesto', () async {
    final u = updater();
    Directory(repo.upstream).renameSync('${dir.path}/altrove');
    await u.check(quiet: true);
    expect(u.stage, UpdateStage.unknown);
    await u.check();
    expect(u.stage, UpdateStage.failed);
    expect(u.problem, contains('verifica la rete'));
  });

  test('compila con l\'app aperta, poi si riavvia', () async {
    // Aspetta come lo script vero, ma un file al posto della chiusura.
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
    // Chi guarda sceglie di restare: niente riapertura a sorpresa più tardi.
    await u.restart();
    expect(quits, 1);
    expect(File('${dir.path}/stato è/restart').existsSync(), isFalse);
    File('${dir.path}/stato è/fine').writeAsStringSync('');
    await _until(() => u.stage == UpdateStage.failed);
  });

  test('se lo script si ferma mostra il motivo', () async {
    File('${repo.clone}/install/app.sh').writeAsStringSync(
      'echo avvio; printf "\\n✗ Spazio finito\\n" >&2; exit 1',
    );
    repo.commit('app/lib/c.dart', 'Novità');
    final u = updater();
    await u.check();
    await u.install();
    await _until(() => u.stage == UpdateStage.failed);
    expect(u.problem, 'Spazio finito');
    // Anche se è successo dopo la chiusura dell'app.
    File('${dir.path}/stato è/state').writeAsStringSync('failed');
    final next = updater()..begin();
    expect(next.stage, UpdateStage.failed);
    expect(next.problem, 'Spazio finito');
    File('${dir.path}/stato è/state').writeAsStringSync('done');
    expect((updater()..begin()).justUpdated, isTrue);
  });

  test(
    'cronologia riscritta: resta una versione nuova, non un errore',
    () async {
      final u = updater();
      // Il progetto riparte da capo, come il 29/12/2026.
      Directory('${repo.upstream}/.git').deleteSync(recursive: true);
      repo.git(dir.path, ['init', '-q', '-b', 'main', repo.upstream]);
      repo.commit('app/lib/a.dart', 'Da capo');
      await u.check();
      expect(u.stage, UpdateStage.available);
      expect(u.changes, ['Da capo']);
      expect(u.latest, isNotNull);
      // Con la data dell'installazione contano solo le modifiche venute dopo.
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
    },
  );

  test('racconta a che passo è lo script', () async {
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

  testWidgets('avviso e impostazioni', (tester) async {
    final u = updater();
    await tester.runAsync(() async {
      repo.commit('app/lib/c.dart', 'Novità');
      await u.check();
    });
    await tester.pumpWidget(
      MaterialApp(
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
      ),
    );
    expect(find.textContaining('(una modifica)'), findsOneWidget);
    expect(find.text('• Novità'), findsOneWidget);
    expect(find.textContaining('Versione installata: '), findsOneWidget);
    expect(find.textContaining('Ultimo controllo: '), findsOneWidget);
    final badge = tester.widget<Badge>(
      find.descendant(
        of: find.byKey(const Key('update-button')),
        matching: find.byType(Badge),
      ),
    );
    expect(badge.isLabelVisible, isTrue);
    expect(find.byKey(const Key('update-install')), findsOneWidget);
    await tester.tap(find.byKey(const Key('settings-check-updates')));
    await tester.pump();
    expect(u.settings.checkUpdates, isFalse);
    await tester.tap(find.text('Più tardi'));
    await tester.pump();
    expect(find.byKey(const Key('update-notice')), findsNothing);
    expect(find.byKey(const Key('settings-update')), findsOneWidget);
  });
}
