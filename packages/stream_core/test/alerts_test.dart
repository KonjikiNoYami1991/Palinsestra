// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

const _gb = 1000 * 1000 * 1000;

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('palinsestra-alert-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  final now = DateTime.now();
  Recording made(
    String id,
    RecordingState state, {
    Duration ago = const Duration(hours: 2),
    String channel = 'c',
    String? error,
    RecordingHealth? health,
  }) => Recording(
    id: id,
    channelId: channel,
    channel: 'Uno',
    title: 'T$id',
    start: now.subtract(ago),
    stop: now.subtract(ago).add(const Duration(hours: 1)),
    state: state,
    error: error,
    health: health,
  );

  /// The list is read as after a restart; nothing begins, [ready] says no.
  Future<(Recorder, RecordingAlerts)> begin(
    List<Recording> list, {
    int? free = 500 * _gb,
  }) async {
    File('${tmp.path}/index.json').writeAsStringSync(jsonEncode(list));
    final r = Recorder(
      defaultDirectory: tmp.path,
      indexFile: '${tmp.path}/index.json',
      streamUrl: (_) => Uri.parse('http://127.0.0.1:1/'),
      log: (_) {},
      free: (_) async => free,
      ready: () => false,
      checkEvery: const Duration(hours: 1),
    )..start();
    addTearDown(r.close);
    return (r, RecordingAlerts(r, File('${tmp.path}/seen.json')));
  }

  test('failed, incomplete and bad ones are told, and only once', () async {
    final bad = RecordingHealth()
      ..bytes = 1000
      ..recorded = const Duration(minutes: 50)
      ..hole(now, const Duration(minutes: 10));
    final (r, alerts) = await begin([
      made('1', RecordingState.failed, error: 'spento'),
      made('2', RecordingState.done, error: Recorder.stoppedForSpace),
      made('3', RecordingState.done, health: bad),
      made('4', RecordingState.done),
      made('5', RecordingState.failed, ago: const Duration(days: 9)),
    ]);
    final all = await alerts.read();
    expect(
      {for (final a in all) a.id: a.urgent},
      {'recording-1': true, 'recording-2': true, 'recording-3': false},
    );
    expect(all.last.id, 'recording-3');
    expect(all.every((a) => a.dismissible), isTrue);
    expect(all.last.text, contains('10 min'));
    expect(
      all.firstWhere((a) => a.id == 'recording-1').text,
      contains('spento'),
    );

    // Each reader on their own, also after a restart.
    alerts.dismiss(['recording-1', 'recording-3', 'unknown']);
    final again = RecordingAlerts(r, File('${tmp.path}/seen.json'));
    expect((await again.read()).map((a) => a.id), ['recording-2']);
    expect(await again.read(reader: 'u'), hasLength(3));
    expect(await again.read(sees: (r) => r.id == '4'), isEmpty);
    expect(
      File('${tmp.path}/seen.json').readAsStringSync(),
      isNot(contains('unknown')),
    );
  });

  test('the space is reckoned on what is scheduled', () async {
    final soon = made(
      '1',
      RecordingState.scheduled,
      ago: const Duration(hours: -3),
    );
    final late = made(
      '2',
      RecordingState.scheduled,
      ago: const Duration(hours: -5),
    );
    Future<Alert?> space(int? free, [List<Recording>? list]) async {
      final (_, a) = await begin(list ?? [soon, late], free: free);
      return (await a.read()).where((x) => x.kind == 'space').firstOrNull;
    }

    // An hour is about 3.6 GB, and 5 GB stay free.
    expect(await space(500 * _gb), isNull);
    final second = (await space(10 * _gb))!;
    expect(second.title, contains('T2'));
    expect(second.at!.isAtSameMomentAs(late.start), isTrue);
    expect(second.dismissible, isFalse);
    expect((await space(6 * _gb))!.title, contains('T1'));
    expect((await space(4 * _gb))!.urgent, isTrue);
    expect((await space(null))!.urgent, isTrue);
    expect(await space(4 * _gb, const []), isNull);

    // Half an idea of how heavy a channel is counts more than the estimate.
    final light = RecordingHealth()
      ..bytes = 360 * 1000 * 1000
      ..recorded = const Duration(hours: 1);
    expect(
      await space(20 * _gb, [
        soon,
        late,
        made('0', RecordingState.done, health: light),
      ]),
      isNull,
    );
    // Whoever does not see the recording does not read its title.
    final (_, a) = await begin([soon], free: 6 * _gb);
    final hidden = (await a.read(sees: (_) => false)).single;
    expect(hidden.title, isNot(contains('T1')));
  });

  test('a recording at risk, one where nothing arrives', () async {
    final risky = made(
      '1',
      RecordingState.scheduled,
      ago: const Duration(hours: -3),
    )..doubt = 'spento';
    final stuck = made(
      '2',
      RecordingState.recording,
      ago: const Duration(minutes: 5),
    );
    final (_, alerts) = await begin([risky, stuck]);
    final all = await alerts.read();
    expect({for (final a in all) a.id}, {'recording-1', 'recording-2'});
    expect(all.any((a) => a.dismissible), isFalse);
  });
}
