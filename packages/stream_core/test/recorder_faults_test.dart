// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

/// A live channel: a new segment every 300 ms, five in the playlist. `/ts` is the
/// same as a continuous stream.
class _Live {
  late final HttpServer _http;
  final _age = Stopwatch()..start();

  int get _now => 5 + _age.elapsedMilliseconds ~/ 300;
  int get last => _stopped ?? _now;
  int? _stopped;

  /// Goes on repeating the same playlist (`/other/` does not).
  void freeze() => _stopped = last;
  void thaw() => _stopped = null;

  var ended = false, down = false, silent = false;

  /// Segments that fail the first time.
  final failing = <int>{};
  final asked = <String>[];

  Uri url(String id) => Uri.parse('http://127.0.0.1:${_http.port}/$id');

  static final _segment = [
    for (var i = 0; i < 20; i++) ...[
      0x47,
      0x1f,
      0xff,
      0x10,
      ...List.filled(184, 0xff),
    ],
  ];
  static int get size => _segment.length;

  Future<void> start() async {
    _http = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => _http.close(force: true));
    _http.listen((q) => _answer(q).onError<Object>((_, _) {}));
  }

  Future<void> _answer(HttpRequest q) async {
    final res = q.response, name = q.uri.pathSegments.last;
    asked.add(name);
    if (down) {
      res.statusCode = HttpStatus.serviceUnavailable;
      return res.close();
    }
    if (name == 'ts') {
      res
        ..bufferOutput = false
        ..headers.contentType = ContentType('video', 'mp2t');
      while (!silent) {
        res.add(_segment);
        await res.flush();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      return res.close();
    }
    if (RegExp(r'^s(\d+)\.ts$').firstMatch(name) case final m?) {
      if (failing.remove(int.parse(m[1]!))) {
        res.statusCode = HttpStatus.badGateway;
      } else {
        res
          ..headers.contentType = ContentType('video', 'mp2t')
          ..add(_segment);
      }
      return res.close();
    }
    final now = q.uri.path.startsWith('/other/') ? _now : last;
    res
      ..headers.contentType = ContentType('application', 'vnd.apple.mpegurl')
      ..write(
        '#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXT-X-MEDIA-SEQUENCE:${now - 4}\n'
        '${[for (var i = now - 4; i <= now; i++) '#EXTINF:1,\ns$i.ts\n'].join()}'
        '${ended ? '#EXT-X-ENDLIST\n' : ''}',
      );
    return res.close();
  }
}

/// A file whose writes fail while [broken].
final class _Disk extends IOOverrides {
  var broken = false;

  @override
  File createFile(String path) => _File(super.createFile(path), this);
}

class _File implements File {
  _File(this.real, this.disk);

  final File real;
  final _Disk disk;

  @override
  String get path => real.path;
  @override
  Uri get uri => real.uri;
  @override
  Directory get parent => real.parent;
  @override
  bool existsSync() => real.existsSync();
  @override
  Future<bool> exists() => real.exists();
  @override
  int lengthSync() => real.lengthSync();
  @override
  Future<int> length() => real.length();
  @override
  void deleteSync({bool recursive = false}) =>
      real.deleteSync(recursive: recursive);
  @override
  void createSync({bool recursive = false, bool exclusive = false}) =>
      real.createSync(recursive: recursive, exclusive: exclusive);
  @override
  String readAsStringSync({Encoding encoding = utf8}) =>
      real.readAsStringSync(encoding: encoding);
  @override
  void writeAsStringSync(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) => real.writeAsStringSync(
    contents,
    mode: mode,
    encoding: encoding,
    flush: flush,
  );
  @override
  File renameSync(String newPath) => real.renameSync(newPath);
  @override
  DateTime lastModifiedSync() => real.lastModifiedSync();
  @override
  Future<DateTime> lastModified() => real.lastModified();
  @override
  RandomAccessFile openSync({FileMode mode = FileMode.read}) =>
      _Open(real.openSync(mode: mode), disk);
  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async =>
      _Open(await real.open(mode: mode), disk);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Open implements RandomAccessFile {
  _Open(this.real, this.disk);

  final RandomAccessFile real;
  final _Disk disk;

  void _check() {
    if (disk.broken) throw const FileSystemException('I/O error');
  }

  @override
  Future<RandomAccessFile> writeFrom(
    List<int> buffer, [
    int start = 0,
    int? end,
  ]) async {
    _check();
    return real.writeFrom(buffer, start, end);
  }

  @override
  void writeFromSync(List<int> buffer, [int start = 0, int? end]) {
    _check();
    real.writeFromSync(buffer, start, end);
  }

  @override
  Future<int> length() => real.length();
  @override
  int lengthSync() => real.lengthSync();
  @override
  Future<void> close() => real.close();
  @override
  void closeSync() => real.closeSync();

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory tmp;
  late _Live live;
  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('pal-faults-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    live = _Live();
    await live.start();
  });

  Recorder recorder({
    List<RecordingVersion> Function(String id, String? owner)? versions,
    int? Function()? free,
    Duration checkEvery = const Duration(milliseconds: 100),
    String name = 'a',
  }) {
    final r = Recorder(
      defaultDirectory: '${tmp.path}/rec$name',
      indexFile: '${tmp.path}/$name.json',
      streamUrl: live.url,
      versions: versions,
      log: (_) {},
      free: (_) async => free == null ? 1 << 50 : free(),
      retryAfter: const Duration(milliseconds: 100),
      stall: const Duration(seconds: 1),
      checkEvery: checkEvery,
      before: Duration.zero,
      after: Duration.zero,
    )..start();
    addTearDown(r.close);
    return r;
  }

  Future<Recording> record(
    Recorder r, {
    String id = 'live.m3u8',
    Duration length = const Duration(minutes: 1),
  }) {
    final now = DateTime.now();
    return r.add(
      channelId: id,
      channel: 'Uno',
      title: 'Film',
      start: now,
      stop: now.add(length),
    );
  }

  Future<void> until(
    bool Function() ok, [
    String what = '',
    int ms = 8000,
  ]) async {
    for (var i = 0; i < ms ~/ 20 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(ok(), isTrue, reason: what);
  }

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  test('the source closes the playlist for a moment: it goes on', () async {
    final r = recorder(), x = await record(r);
    final end = x.stop;
    await until(() => r.sizeOf(x) > 0);
    live
      ..ended = true
      ..freeze();
    await wait(600);
    expect(x.state, RecordingState.recording);
    live
      ..ended = false
      ..thaw();
    final before = r.sizeOf(x);
    await until(() => r.sizeOf(x) > before + 2 * _Live.size, 'new segments');
    expect(x.stop, end);
  });

  test('a large part missing at the beginning or at the end is told', () async {
    const length = Duration(seconds: 7);
    final a = recorder(), b = recorder(name: 'b');
    final dies = await record(a, length: length);
    await until(() => a.sizeOf(dies) > 0);
    live.down = true;
    final late = await record(b, length: length + const Duration(seconds: 2));
    await until(() => dies.state != RecordingState.recording);
    live.down = false;
    await until(() => late.state != RecordingState.recording);
    for (final (r, x) in [(a, dies), (b, late)]) {
      expect(x.state, RecordingState.done);
      expect(x.health.lost.inSeconds, greaterThan(4));
      expect(x.health.quality, RecordingQuality.poor);
      final told = RecordingAlerts(r, File('${tmp.path}/seen.json'));
      expect((await told.read()).single.text, contains('second'));
    }
  });

  test('a playlist that no longer changes: the other copy records', () async {
    final r = recorder(
      versions: (_, _) => [
        (id: 'live.m3u8', playlist: 'A'),
        (id: 'other/live.m3u8', playlist: 'B'),
      ],
    );
    final x = await record(r);
    await until(() => r.sizeOf(x) > 0);
    live.freeze();
    await until(() => x.playlist == 'B', 'the other copy', 12000);
  });

  test('a segment that fails once is asked again', () async {
    final r = recorder(), x = await record(r);
    await until(() => r.sizeOf(x) > 0);
    final n = live.last + 2;
    live.failing.add(n);
    await until(() => live.last > n + 2);
    await until(() => live.asked.contains('s${n + 2}.ts'));
    expect(live.asked.where((s) => s == 's$n.ts').length, 2);
    expect(x.health.holeCount, 0);
  });

  test('a write that fails for a moment does not end the recording', () async {
    final disk = _Disk();
    await IOOverrides.runWithIOOverrides(() async {
      final r = recorder(), x = await record(r);
      await until(() => r.sizeOf(x) > 0);
      disk.broken = true;
      await wait(500);
      disk.broken = false;
      final before = r.sizeOf(x);
      await until(() => r.sizeOf(x) > before + 2 * _Live.size, 'goes on');
      expect(x.state, RecordingState.recording);
      await r.stop(x);
      expect(r.fileOf(x)!.lengthSync() % _Live.size, 0, reason: 'whole pieces');
    }, disk);
  });

  test('a folder that is not there yet is waited for', () async {
    final r = recorder();
    final folder = Directory('${tmp.path}/reca');
    if (folder.existsSync()) folder.deleteSync();
    final plug = File(folder.path)..writeAsStringSync('not mounted');
    final x = await record(r);
    await wait(500);
    expect(x.state, RecordingState.recording);
    plug.deleteSync();
    await until(() => r.sizeOf(x) > 0);
  });

  test('Stop works on one that waits for space after a restart', () async {
    final first = recorder();
    await record(first);
    await until(() => first.sizeOf(first.all.single) > 0);
    await first.close();
    final r = recorder(free: () => 0), x = r.all.single;
    await wait(300);
    expect(x.state, RecordingState.recording);
    await r.stop(x);
    expect(x.state, RecordingState.done);
  });

  test('a restart does not forget what was missing', () async {
    final first = recorder(), x = await record(first, id: 'ts');
    await until(() => first.sizeOf(x) > 0);
    // Meanwhile the source answers, but with nothing inside.
    live.silent = true;
    await wait(3500);
    live.silent = false;
    await until(() => x.health.holeCount == 1, 'the hole');
    expect(x.state, RecordingState.recording);
    await first.close();
    final again = recorder().all.single;
    expect(again.health.holeCount, 1);
    expect(again.health.lost.inSeconds, greaterThan(2));
  });

  test('the list is not written again at every segment', () async {
    final r = recorder(checkEvery: const Duration(hours: 1));
    final x = await record(r);
    await until(() => r.sizeOf(x) > 0);
    await wait(200);
    final list = File('${tmp.path}/a.json');
    DateTime written() => list.statSync().modified;
    final before = written();
    await until(() => r.sizeOf(x) > 12 * _Live.size);
    expect(written(), before);
  });

  test('after the computer sleeps it ends at its time', () async {
    // The timer of the end does not count the time asleep: here it never rings.
    await runZoned(
      () async {
        final r = recorder();
        final x = await record(r, length: const Duration(seconds: 2));
        await until(() => r.sizeOf(x) > 0);
        await until(() => x.state == RecordingState.done, 'the end', 4000);
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, d, f) => parent.createTimer(
          zone,
          d > const Duration(milliseconds: 1500) && d.inSeconds < 3
              ? const Duration(hours: 1)
              : d,
          f,
        ),
      ),
    );
  });
}
