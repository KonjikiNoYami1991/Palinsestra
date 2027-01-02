// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/storage_core.dart';
import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

/// The rules against a real archive with an invented guide.
void main() {
  late Directory tmp;
  late Backend backend;
  late Recorder recorder;
  late AutoRecorder auto;
  var clock = DateTime.now;
  var guides = 0;
  final logs = <String>[];

  final today = DateTime.now();
  DateTime at(int day, int hour, [int minute = 0]) =>
      DateTime(today.year, today.month, today.day + day, hour, minute);

  String show(
    String channel,
    String title,
    DateTime from,
    DateTime to, {
    String? sub,
    String? plot,
  }) =>
      '<programme channel="$channel" start="${xmltvTime(from)}" '
      'stop="${xmltvTime(to)}"><title>$title</title>'
      '${sub == null ? '' : '<sub-title>$sub</sub-title>'}'
      '${plot == null ? '' : '<desc>$plot</desc>'}</programme>';

  ChannelIndex channels(int count, {String more = ''}) => ChannelIndex.of(
    const LibraryBuilder().build([
      LoadedPlaylist(
        PlaylistSource(
          kind: SourceKind.url,
          id: 'p',
          name: 'Prova',
          location: 'http://x/p.m3u',
        ),
        M3uDocument.parseString(
          '#EXTM3U\n${[for (var i = 0; i < count; i++) '#EXTINF:-1 tvg-id="c$i.it"$more,Canale $i\nhttp://x/$i.ts\n'].join()}',
        ),
      ),
    ]),
  );
  late ChannelIndex index;

  Future<void> guide(String programmes) async {
    final file = File('${tmp.path}/g${++guides}.xml')
      ..writeAsStringSync('<tv>$programmes</tv>');
    await backend.saveGuide(
      EpgFeed(name: 'g$guides', kind: EpgFeedKind.file, location: file.path),
    );
    while (!(await backend.guides()).any(
      (g) => g.name == 'g$guides' && g.importedAt != null,
    )) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    if (guides > 1) await backend.removeGuide('g${guides - 1}');
  }

  RecordRule rule(String text, [Map<String, Object?> more = const {}]) =>
      RecordRule.fromJson({'text': text, ...more});

  List<String> planned() {
    final out = [
      for (final r in recorder.all.reversed)
        if (r.state == RecordingState.scheduled)
          '${r.start.toLocal().difference(at(0, 0)).inHours ~/ 24} '
              '${r.start.toLocal().hour}:${'${r.start.toLocal().minute}'.padLeft(2, '0')} '
              '${r.title}',
    ];
    return out;
  }

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('pal-auto-');
    guides = 0;
    clock = DateTime.now;
    logs.clear();
    backend = await Backend.spawn(
      _servicesIn(tmp.path),
      credentials: MemoryCredentialVault(),
    );
    index = channels(2);
    recorder = Recorder(
      defaultDirectory: '${tmp.path}/rec',
      indexFile: '${tmp.path}/recordings.json',
      streamUrl: (_) => Uri.parse('http://127.0.0.1:1/'),
      log: (_) {},
      free: (_) async => 1 << 50,
      before: Duration.zero,
      after: Duration.zero,
    )..start();
    auto = AutoRecorder(
      backend: backend,
      recorder: recorder,
      index: () => index,
      file: File('${tmp.path}/rules.json'),
      log: logs.add,
      clock: () => clock(),
      connections: (_) async => null,
    );
  });
  tearDown(() async {
    await auto.close();
    await recorder.close();
    await backend.close();
    tmp.deleteSync(recursive: true);
  });

  test('a rule that finds a great many programmes stops nobody', () async {
    index = channels(300);
    await guide(
      [
        for (var c = 0; c < 300; c++)
          for (var h = 0; h < 6; h++)
            show('c$c.it', 'Commissario', at(1, h), at(1, h + 1), sub: '$c $h'),
      ].join(),
    );
    var longest = 0;
    final watch = Stopwatch()..start();
    final timer = Timer.periodic(const Duration(milliseconds: 5), (_) {
      longest = max(longest, watch.elapsedMilliseconds);
      watch.reset();
    });
    final wide = rule('commissario');
    await auto.save(wide);
    expect(planned(), hasLength(1800));
    await auto.remove(wide.id);
    expect(planned(), isEmpty);
    timer.cancel();
    expect(max(longest, watch.elapsedMilliseconds), lessThan(1500));
  });

  test('a common word: nothing of what the rule wants is left out', () async {
    index = channels(60);
    await guide(
      [
        for (var c = 0; c < 60; c++)
          for (var q = 0; q < 24 * 7 * 2; q++)
            show('c$c.it', 'Film', at(-1, 0, q * 30), at(-1, 0, q * 30 + 30)),
        show('c7.it', 'Film raro', at(6, 3, 10), at(6, 3, 20)),
      ].join(),
    );
    final found = await auto.preview(rule('film', {'maxMinutes': 10}));
    expect(found.map((f) => f.programme.title), ['Film raro']);
  });

  test(
    'nothing came out of the first airing: the repeat is recorded',
    () async {
      final soon = DateTime.now().add(const Duration(seconds: 1));
      await guide(
        show(
              'c0.it',
              'Serie',
              soon,
              soon.add(const Duration(seconds: 2)),
              sub: 'Uno',
            ) +
            show('c0.it', 'Serie', at(2, 15), at(2, 16), sub: 'Uno') +
            show('c0.it', 'Serie', at(3, 15), at(3, 16), sub: 'Due'),
      );
      final r = rule('serie', {'limit': 1});
      await auto.save(r);
      for (var i = 0; i < 300; i++) {
        if (recorder.all.any((x) => x.state == RecordingState.failed)) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(auto.madeBy(r.id), 0);
      await auto.run();
      expect(planned(), ['2 15:00 Serie - Uno']);
      expect(auto.madeBy(r.id), 1);
    },
  );

  test('the news with the same plot every day are new ones', () async {
    String news(int from, int to) => [
      for (var d = from; d < to; d++)
        show(
          'c0.it',
          'TG',
          at(d, 20, d % 3),
          at(d, 20, 35),
          plot: 'Le notizie',
        ),
    ].join();
    await guide(news(1, 7));
    await auto.save(rule('tg'));
    expect(planned(), hasLength(6));
    // A film shown again twice is always the same one.
    await guide(
      news(1, 7) +
          show('c0.it', 'Film', at(1, 21), at(1, 23), plot: 'Una storia') +
          show('c0.it', 'Film', at(3, 21), at(3, 23), plot: 'Una storia'),
    );
    final film = rule('film');
    await auto.save(film);
    expect(planned(), hasLength(7));
  });

  test('one connection: the repeat at a free hour, moved or not', () async {
    auto.connections = (_) async => (provider: 'p', max: 1);
    final other = show('c1.it', 'Film', at(1, 23), at(2, 0, 30), sub: 'x');
    final again = show('c0.it', 'Serie', at(3, 15), at(3, 16), sub: 'Uno');
    await guide(
      show('c0.it', 'Serie', at(1, 21), at(1, 22), sub: 'Uno') + other,
    );
    await auto.save(rule('film'));
    await auto.save(rule('serie'));
    expect(planned(), ['1 21:00 Serie - Uno', '1 23:00 Film - x']);
    // The guide moves it over the film.
    await guide(
      show('c0.it', 'Serie', at(1, 23), at(2, 0), sub: 'Uno') + other + again,
    );
    await auto.run();
    expect(planned(), ['1 23:00 Film - x', '3 15:00 Serie - Uno']);
  });

  test('only a title: moved it follows, replaced it goes away', () async {
    await guide(
      show('c0.it', 'Partita', at(1, 21), at(1, 23)) +
          show('c0.it', 'Partita', at(2, 21), at(2, 23)) +
          show('c1.it', 'Partita', at(3, 21), at(3, 23)),
    );
    await auto.save(rule('partita'));
    expect(planned(), hasLength(3));
    await guide(
      show('c0.it', 'Partita', at(1, 21, 10), at(1, 23, 10)) +
          show('c0.it', 'Edizione straordinaria', at(2, 20), at(2, 23)),
      // Nothing known of the other channel: its recording stays.
    );
    await auto.run();
    expect(planned(), ['1 21:10 Partita', '3 21:00 Partita']);
  });

  test(
    'limit reached: what is scheduled goes on following the guide',
    () async {
      await guide(show('c0.it', 'Serie', at(2, 21), at(2, 22), sub: 'Due'));
      await auto.save(rule('serie', {'limit': 1}));
      await guide(
        show('c0.it', 'Serie', at(1, 21), at(1, 22), sub: 'Speciale') +
            show('c0.it', 'Serie', at(2, 22, 30), at(2, 23, 30), sub: 'Due'),
      );
      await auto.run();
      expect(planned(), ['2 22:30 Serie - Due']);
    },
  );

  test('an end written wrong does not record for weeks', () async {
    await guide(show('c0.it', 'Maratona', at(1, 21), at(31, 21)));
    await auto.save(rule('maratona'));
    final r = recorder.all.single;
    expect(r.stop.difference(r.start), EpgStore.fallbackDuration);
  });

  test(
    'deleted during its first round, a rule leaves nothing behind',
    () async {
      await guide(
        [
          for (var d = 1; d < 7; d++)
            show('c0.it', 'Serie', at(d, 21), at(d, 22), sub: '$d'),
        ].join(),
      );
      final r = rule('serie');
      // The provider takes its time to say how many connections it gives.
      auto.connections = (_) async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        return null;
      };
      final saving = auto.save(r);
      while (recorder.all.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await auto.remove(r.id);
      await saving;
      expect(recorder.all, isEmpty);
    },
  );

  test('one rule that fails does not stop the others', () async {
    await guide(
      show('c0.it', 'Uno', at(1, 21), at(1, 22)) +
          show('c1.it', 'Due', at(1, 21), at(1, 22)),
    );
    auto.connections = (c) async =>
        c.node.name == 'Canale 0' ? throw StateError('no') : null;
    await auto.save(rule('uno'));
    await auto.save(rule('due'));
    expect(planned(), ['1 21:00 Due']);
    expect(logs, contains(contains('uno')));
  });

  test('a provider that does not answer is asked once', () async {
    var asked = 0;
    final server = await ServerSocket.bind('127.0.0.1', 0);
    server.listen((s) {
      asked++;
      s.listen((_) {}, onError: (_) {}).onDone(s.destroy);
    });
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.port}';
    final found = ChannelIndex.of(
      const LibraryBuilder().build([
        LoadedPlaylist(
          PlaylistSource(
            kind: SourceKind.url,
            id: 'p',
            name: 'Prova',
            location: '$base/player_api.php?username=u&password=p',
          ),
          M3uDocument.parseString(
            '#EXTM3U\n#EXTINF:-1,Uno\n$base/live/u/p/1.ts\n'
            '#EXTINF:-1,Due\n$base/live/u/p/2.ts\n',
          ),
        ),
      ]),
    );
    final limits = XtreamLimits();
    await Future.wait([for (final c in found.channels) limits(c)]);
    final once = asked;
    expect(once, greaterThan(0));
    for (final c in found.channels) {
      expect(await limits(c), isNull);
    }
    expect(asked, once);
  }, timeout: const Timeout(Duration(seconds: 60)));
}

ServicesFactory _servicesIn(String dir) => (vault) {
  final data = DataDir.resolve(root: dir, environment: const {})..ensure();
  return AppServices.create(
    library: LibraryStore.openIn(data),
    epg: EpgStore.openIn(data),
    cacheDir: '${data.cache}/playlists',
    credentials: vault,
    dataDir: data,
  );
};
