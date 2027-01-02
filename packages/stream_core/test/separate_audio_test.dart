// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

const _root = 'test/fixtures/separate';

/// A live channel with audio and video in separate playlists, like those of the
/// main Italian channels. The fixtures were made with ffmpeg: 12 seconds from
/// instant 1000, two audio tracks.
final class _Source {
  _Source(this.mp4);

  final bool mp4;
  late final HttpServer http;

  /// Segments already published.
  int ready = 3;
  int window = 3;
  bool ended = false;

  /// Segments the audio has still to publish.
  int late = 0;

  /// The channel has the audio inside the video.
  bool single = false;

  /// The segments of the video last twice as long as those of the audio.
  bool long = false;
  String extra = '';
  final missing = <String>{};
  final asked = <String>[];

  /// What to answer instead of the main playlist.
  (int, String)? refusal;
  final replaced = <String, List<int>>{};

  /// The same channel as a DASH manifest: `timeline`, `number` or `periods`.
  String? dash;
  String dashExtra = '';

  /// Instant of the segments of the sound, in its own units.
  static const _sound = [0, 32768, 64512, 96256, 128000, 160768, 192512];

  /// How far ahead the clock of the sound is, in its units.
  static const _ahead = 7 * 16000;

  String get manifest {
    final from = ready > window ? ready - window : 0;
    final numbers = dash == 'number';
    String template(String t, int first, int end, int origin) {
      final sound = t != 'v', scale = sound ? 16000 : 10240;
      int at(int i) => sound ? _sound[i] + _ahead : i * 20480;
      return '<SegmentTemplate timescale="$scale" startNumber="0" '
          'presentationTimeOffset="${origin + (sound ? _ahead : 0)}" '
          'initialization="\$RepresentationID\$-init.mp4" '
          'media="\$RepresentationID\$${numbers ? r'$Number$' : r'-t$Time$'}.m4s"'
          '${numbers ? ' duration="${2 * scale}"/>' : '><SegmentTimeline>${[
                  for (var i = first; i < end; i++) '<S t="${at(i)}" d="${at(i + 1) - at(i)}"/>', //
                ].join()}</SegmentTimeline></SegmentTemplate>'}';
    }

    String period(String start, int first, int end, [int origin = 0]) =>
        '<Period start="PT${start}S">$dashExtra'
        '<AdaptationSet mimeType="audio/mp4" lang="it">'
        '<Accessibility schemeIdUri="urn:tva:metadata:cs:AudioPurposeCS:2007" '
        'value="1"/>${template('b', first, end, origin ~/ 10240 * 16000)}'
        '<Representation id="b" bandwidth="1" codecs="mp4a.40.2"/>'
        '</AdaptationSet><AdaptationSet mimeType="audio/mp4" lang="it">'
        '${template('a', first, end, origin ~/ 10240 * 16000)}'
        '<Representation id="a" bandwidth="1" codecs="mp4a.40.2"/>'
        '</AdaptationSet><AdaptationSet mimeType="text/vtt"/>'
        '<AdaptationSet mimeType="video/mp4">'
        '${template('v', first, end, origin)}'
        '<Representation id="poor" bandwidth="1"/>'
        '<Representation id="v" bandwidth="9"/></AdaptationSet></Period>';
    // A break after the third segment: the second period counts from there.
    final two = dash == 'periods';
    final now = DateTime.utc(2027)
        .add(Duration(milliseconds: 500500 + 2000 * ready));
    return '<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" '
        'type="${ended ? 'static' : 'dynamic'}" '
        'availabilityStartTime="2027-01-01T00:00:00Z" '
        'timeShiftBufferDepth="PT${2 * window}S">'
        '${two && from < 3 ? period('500', from, min(3, ready)) : ''}'
        '${two && ready > 3 ? period('506', max(3, from), ready, 3 * 20480) : ''}'
        '${two ? '' : period('500', from, ready)}'
        '<UTCTiming schemeIdUri="urn:mpeg:dash:utc:direct:2014" '
        'value="${now.toIso8601String()}"/></MPD>';
  }

  /// A segment of the DASH channel, asked by number or by time.
  List<int>? _dashPart(String name) {
    final m = RegExp(r'^([vab])(?:-t(\d+)|(\d))\.m4s$').firstMatch(name);
    if (m == null) return null;
    final sound = m[1] != 'v';
    final i = m[3] != null
        ? int.parse(m[3]!)
        : sound
        ? _sound.indexOf(int.parse(m[2]!) - _ahead)
        : int.parse(m[2]!) ~/ 20480;
    final file = File('$_root/mp4/${m[1]}$i.m4s');
    if (i < 0 || i >= ready || !file.existsSync()) return null;
    asked.add('${m[1]}$i.m4s');
    final d = file.readAsBytesSync();
    if (sound) {
      final at = latin1.decode(d).indexOf('tfdt') + 8;
      final b = ByteData.sublistView(d);
      b.setUint64(at, b.getUint64(at) + _ahead);
    }
    return d;
  }

  /// Encrypts the segments with this key, given at `/c/key`.
  List<int>? key;

  /// OpenSSL as the other party: our code only decrypts.
  List<int> _sealed(List<int> data, int number) {
    String hex(Iterable<int> b) =>
        [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
    final dir = Directory.systemTemp.createTempSync('palinsestra-aes-');
    try {
      final plain = File('${dir.path}/a')..writeAsBytesSync(data);
      final r = Process.runSync('openssl', [
        'enc', '-aes-128-cbc', '-in', plain.path, '-out', '${dir.path}/b', //
        '-K', hex(key!), '-iv', number.toRadixString(16).padLeft(32, '0'),
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      return File('${dir.path}/b').readAsBytesSync();
    } finally {
      dir.deleteSync(recursive: true);
    }
  }

  String get kind => mp4 ? 'mp4' : 'ts';
  String get tail => mp4 ? 'm4s' : 'ts';

  Future<void> start() async {
    http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen((r) async {
      final name = r.uri.pathSegments.last, res = r.response;
      asked.add(name);
      if (missing.contains(name)) {
        res.statusCode = 404;
      } else if (name == 'x' && refusal != null) {
        res
          ..statusCode = refusal!.$1
          ..write(refusal!.$2);
      } else if (name == 'x' && dash != null) {
        res.headers.contentType = ContentType('application', 'dash+xml');
        res.write(manifest);
      } else if (dash != null && !name.contains('init')) {
        final part = _dashPart(name);
        part == null ? res.statusCode = 404 : res.add(part);
      } else if (name == 'x' || name.endsWith('.m3u8')) {
        res.headers.contentType = ContentType('application', 'x-mpegurl');
        res.write(
          name == 'x' && !single ? master : list(single ? 'v' : name[0]),
        );
      } else if (name == 'key') {
        res.add(key!);
      } else if (key != null && !name.contains('init')) {
        res.add(
          _sealed(
            File('$_root/$kind/$name').readAsBytesSync(),
            int.parse(name[1]),
          ),
        );
      } else {
        res.add(replaced[name] ?? File('$_root/$kind/$name').readAsBytesSync());
      }
      await res.close();
    });
    addTearDown(() => http.close(force: true));
  }

  String get master =>
      '#EXTM3U\n'
      '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="g",NAME="Audiodescrizione",'
      'LANGUAGE="it",CHARACTERISTICS="public.accessibility.describes-video",'
      'URI="b.m3u8"\n'
      '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="g",NAME="Italiano, principale",'
      'LANGUAGE="it",DEFAULT=YES,URI="a.m3u8"\n'
      '#EXT-X-STREAM-INF:BANDWIDTH=9,AUDIO="g"\nv.m3u8\n';

  String list(String track) {
    final ready = this.ready - (track == 'v' ? 0 : late);
    final from = ready > window ? ready - window : 0;
    return [
      '#EXTM3U', '#EXT-X-TARGETDURATION:1', '#EXT-X-MEDIA-SEQUENCE:$from', //
      extra,
      if (key != null && !mp4) '#EXT-X-KEY:METHOD=AES-128,URI="key"',
      if (mp4) '#EXT-X-MAP:URI="$track-init.mp4"',
      if (key != null && mp4) '#EXT-X-KEY:METHOD=AES-128,URI="key"',
      for (var i = from; i < ready; i++) ...[
        '#EXTINF:${long && track == 'v' ? 4 : 2},', //
        '$track$i.$tail',
      ],
      if (ended) '#EXT-X-ENDLIST',
      '',
    ].join('\n');
  }

  Uri url(String id) => Uri.parse('http://127.0.0.1:${http.port}/c/x');
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('palinsestra-sep-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Recorder recorder(_Source s, {bool Function(String)? mayCheck}) {
    final r = Recorder(
      defaultDirectory: tmp.path,
      indexFile: '${tmp.path}/index.json',
      streamUrl: s.url,
      log: (_) {},
      free: (_) async => 1 << 50,
      retryAfter: const Duration(milliseconds: 50),
      checkEvery: const Duration(milliseconds: 50),
      closedFor: Duration.zero,
      mayCheck: mayCheck,
    )..start();
    addTearDown(r.close);
    return r;
  }

  Future<void> until(bool Function() test, [String? why]) async {
    for (var i = 0; i < 400; i++) {
      if (test()) return;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    fail('never happened: $why');
  }

  Future<Recording> add(Recorder r, {DateTime? start}) {
    final from = start ?? DateTime.now();
    return r.add(
      channelId: 'c',
      channel: 'Uno',
      title: 'Prova',
      start: from,
      stop: from.add(const Duration(minutes: 1)),
    );
  }

  /// The channel was live and its source closed it: what is missing up to the end
  /// is told, besides [holes] others.
  void closed(Recording x, {int holes = 0}) {
    expect(x.error, Recorder.closedBySource);
    expect(x.health.holes.last.length.inSeconds, greaterThan(20));
    x.health.holes.removeLast();
    expect(x.health.holeCount, holes);
  }

  test('a full disk does not stop who is recording, and the list is saved as '
      'soon as there is room', () async {
    final s = _Source(false)..single = true;
    await s.start();
    final r = recorder(s);
    // A folder in its place: writing fails, as on a full disk.
    final block = Directory('${tmp.path}/index.json.tmp')..createSync();
    final x = await add(r);
    await until(() => r.sizeOf(x) > 0);
    expect(x.state, RecordingState.recording);
    expect(File('${tmp.path}/index.json').existsSync(), isFalse);
    block.deleteSync();
    await until(() => File('${tmp.path}/index.json').existsSync());
  });

  test('a damaged list of recordings is set aside', () async {
    final s = _Source(false);
    await s.start();
    for (final text in ['', '[{"id": "1"', '[{"id": 7}]']) {
      File('${tmp.path}/index.json').writeAsStringSync(text);
      final r = recorder(s);
      expect(r.all, isEmpty);
      expect(File('${tmp.path}/index.json.rotto').readAsStringSync(), text);
      await r.close();
    }
  });

  final tools = () {
    try {
      return Process.runSync('ffprobe', ['-version']).exitCode == 0 &&
          Process.runSync('ffmpeg', ['-version']).exitCode == 0;
    } on ProcessException {
      return false;
    }
  }();

  /// Packets of a stream of [file]: (time, MD5), with the time from the first
  /// picture.
  List<(double, String)> packets(String file, String stream) {
    List<(double, String)> read(String s) {
      final out = Process.runSync('ffmpeg', [
        '-v', 'error', '-copyts', '-i', file, '-map', '0:$s', '-c', 'copy', //
        // The same sound or picture has headers of its own in the two formats.
        '-f', 'framemd5', '-',
      ]);
      expect(out.stderr, isEmpty, reason: '$file $s');
      var tick = 1.0;
      final all = <(double, String)>[];
      for (final l in const LineSplitter().convert(out.stdout as String)) {
        if (RegExp(r'^#tb 0: (\d+)/(\d+)').firstMatch(l) case final m?) {
          tick = int.parse(m[1]!) / int.parse(m[2]!);
        }
        if (l.startsWith('#')) continue;
        final f = l.split(',').map((x) => x.trim()).toList();
        all.add((int.parse(f[2]) * tick, f[5]));
      }
      return all;
    }

    final zero = read('v:0').first.$1;
    return [for (final (t, hash) in read(stream)) (t - zero, hash)];
  }

  /// The recording has the same data as the source, at the same instants.
  void faithful(_Source s, String file, {bool whole = true}) {
    String joined(String track) {
      final f = File('${tmp.path}/source-$track.${s.kind}');
      f.writeAsBytesSync([
        if (s.mp4) ...File('$_root/mp4/$track-init.mp4').readAsBytesSync(),
        for (
          var i = 0;
          File('$_root/${s.kind}/$track$i.${s.tail}').existsSync();
          i++
        )
          ...File('$_root/${s.kind}/$track$i.${s.tail}').readAsBytesSync(),
      ]);
      return f.path;
    }

    // The original audio has no picture to count from: its own start is known.
    List<(double, String)> source(String track, String kind) {
      final out = Process.runSync('ffmpeg', [
        '-v', 'error', '-copyts', '-i', joined(track), '-map', '0:$kind:0', //
        '-c', 'copy', '-f', 'framemd5', '-',
      ]);
      var tick = 1.0;
      final all = <(double, String)>[];
      for (final l in const LineSplitter().convert(out.stdout as String)) {
        if (RegExp(r'^#tb 0: (\d+)/(\d+)').firstMatch(l) case final m?) {
          tick = int.parse(m[1]!) / int.parse(m[2]!);
        }
        if (l.startsWith('#')) continue;
        final f = l.split(',').map((x) => x.trim()).toList();
        all.add((int.parse(f[2]) * tick, f[5]));
      }
      return all;
    }

    final start = source('v', 'v').first.$1;
    for (final (track, kind, out) in [
      ('v', 'v', 'v:0'),
      ('a', 'a', 'a:0'),
      ('b', 'a', 'a:1'),
    ]) {
      final got = packets(file, out);
      final want = [
        for (final (t, hash) in source(track, kind)) (t - start, hash),
      ];
      if (whole) {
        expect(got.length, greaterThan(want.length * 0.95), reason: out);
      }
      // The sound begins with the picture, not seconds earlier.
      expect(got.first.$1, greaterThan(-0.1), reason: out);
      for (final (t, hash) in got) {
        final same = want.where((w) => (w.$1 - t).abs() < 0.002);
        expect(same.map((w) => w.$2), [hash], reason: '$out at $t');
      }
    }
  }

  for (final dash in ['timeline', 'number', 'periods']) {
    test(
      'DASH, $dash: one file with all the tracks, also after a restart',
      () async {
        final s = _Source(true)..dash = dash;
        await s.start();
        final first = recorder(s);
        expect(await first.check('c'), (problem: null, lasting: false));
        await add(first);
        await until(() => s.asked.contains('b2.m4s'));
        await until(() => first.sizeOf(first.all.single) > 0);
        s.ready = 4;
        await until(() => s.asked.contains('b3.m4s'), 'fourth segment');
        await first.close();
        s
          ..window = 4
          ..ready = 5;
        s.asked.clear();
        final again = recorder(s);
        await until(() => s.asked.contains('b4.m4s'), 'after the restart');
        s.ready = 6;
        await until(() => s.asked.contains('b5.m4s'), 'the last one');
        await until(() => s.asked.contains('v5.m4s'));
        s.ended = true;
        final x = again.all.single;
        await until(() => x.state == RecordingState.done);
        closed(x);
        expect(x.file, endsWith('-Uno-Prova.mp4'));
        if (!tools) return;
        final file = again.fileOf(x)!.path;
        faithful(s, file);
        expect(packets(file, 'v:0').length, 120, reason: 'nothing twice');
      },
    );
  }

  test('DASH: what cannot be recorded is known at once', () async {
    final s = _Source(true)
      ..dash = 'timeline'
      ..ended = true;
    await s.start();
    final r = recorder(s);
    // A film, a protected channel, a format that is not MP4.
    var found = await r.check('c');
    expect(found.problem, contains('Film'));
    expect(found.lasting, isTrue);
    s
      ..ended = false
      ..dashExtra =
          '<AdaptationSet><ContentProtection schemeIdUri="x"/></AdaptationSet>';
    found = await r.check('c');
    expect(
      (found.problem, found.lasting),
      (ServedChannel.notRecordedDrm, true),
    );
    expect(s.asked.where((n) => n.contains('init')), isEmpty);
  });

  for (final mp4 in [false, true]) {
    final kind = mp4 ? 'mp4' : 'ts';

    test('live, $kind: one file with all the tracks in step', () async {
      final s = _Source(mp4);
      await s.start();
      final r = recorder(s);
      final x = await add(r);
      await until(() => s.asked.contains('v2.${s.tail}'));
      for (s.ready = 4; s.ready < 6; s.ready++) {
        await until(() => s.asked.contains('b${s.ready - 1}.${s.tail}'));
      }
      s.ended = true;
      await until(() => x.state == RecordingState.done);
      closed(x);
      expect(x.file, endsWith('-Uno-Prova.$kind'));
      final file = r.fileOf(x)!;
      if (mp4) {
        final d = file.readAsBytesSync();
        expect(latin1.decode(d), allOf(contains('mehd'), contains('mfra')));
      }
      if (!tools) return;
      faithful(s, file.path);
      final info = jsonDecode(
        Process.runSync('ffprobe', [
              '-v', 'error', '-show_streams', '-show_format', //
              '-of', 'json', file.path,
            ]).stdout
            as String,
      );
      final streams = (info as Map)['streams'] as List;
      expect(
        [for (final x in streams) (x as Map)['codec_type']],
        [
          'video', 'audio', 'audio', //
        ],
      );
      expect((streams[1] as Map)['tags'], containsPair('language', 'ita'));
      expect(
        double.parse((info['format'] as Map)['duration'] as String),
        closeTo(12, 0.3),
      );
    });

    test('restart, $kind: the same file goes on', () async {
      final s = _Source(mp4);
      await s.start();
      final first = recorder(s);
      await add(first);
      await until(() => first.sizeOf(first.all.single) > 0);
      await until(() => s.asked.contains('b2.${s.tail}'));
      await first.close();
      final file = first.fileOf(first.all.single)!;
      final before = file.lengthSync();
      if (mp4) {
        // Switched off while writing: a piece is cut short.
        file.writeAsBytesSync(
          File('$_root/mp4/v0.m4s').readAsBytesSync().sublist(0, 900),
          mode: FileMode.append,
        );
      }
      // While it was off a segment came out, and it is still there.
      s
        ..window = 4
        ..ready = 5;
      s.asked.clear();
      final again = recorder(s);
      await until(() => s.asked.contains('b4.${s.tail}'));
      s.ready = 6;
      await until(() => s.asked.contains('b5.${s.tail}'));
      s.ended = true;
      final x = again.all.single;
      await until(() => x.state == RecordingState.done);
      expect(again.fileOf(x)!.path, file.path);
      expect(file.lengthSync(), greaterThan(before));
      closed(x);
      if (!tools) return;
      faithful(s, file.path);
      final seconds = packets(file.path, 'v:0');
      expect(seconds.length, 120, reason: 'nothing missing, nothing twice');
    });

    test('restart, $kind: what the source no longer has is counted', () async {
      final s = _Source(mp4);
      await s.start();
      final first = recorder(s);
      await add(first);
      await until(() => s.asked.contains('b2.${s.tail}'));
      await until(() => first.sizeOf(first.all.single) > 0);
      await first.close();
      s
        ..window = 2
        ..ready = 6
        ..ended = true;
      final again = recorder(s);
      final x = again.all.single;
      await until(() => x.state == RecordingState.done);
      // Segment 3, two seconds long.
      closed(x, holes: 1);
      expect(x.health.lost.inSeconds, inInclusiveRange(2, 3));
      if (tools) faithful(s, again.fileOf(x)!.path, whole: false);
    });

    test('restart, $kind, audio inside the video: nothing twice, and what is '
        'gone is counted', () async {
      final s = _Source(mp4)..single = true;
      await s.start();
      final first = recorder(s);
      await add(first);
      await until(() => first.all.single.position?['segment'] == 2);
      await first.close();
      // 2 was already written, 3 and 4 came out while it was off.
      s
        ..window = 3
        ..ready = 5;
      s.asked.clear();
      final again = recorder(s);
      await until(() => again.all.single.position?['segment'] == 4);
      expect(s.asked, isNot(contains('v2.${s.tail}')));
      expect(again.all.single.health.holeCount, 0);
      await again.close();
      s
        ..window = 2
        ..ready = 8
        ..ended = true;
      for (final n in [6, 7]) {
        s.replaced['v$n.${s.tail}'] = File('$_root/${s.kind}/v5.${s.tail}')
            .readAsBytesSync();
      }
      final last = recorder(s);
      final x = last.all.single;
      await until(() => x.state == RecordingState.done);
      closed(x, holes: 1); // segment 5
    });

    test('AES-128 with the key in the stream, $kind', () async {
      if (!tools) return;
      final s = _Source(mp4)
        ..key = [for (var i = 0; i < 16; i++) i * 7 + 1]
        ..ended = true
        ..window = 6
        ..ready = 6;
      await s.start();
      final r = recorder(s);
      expect(await r.check('c'), (problem: null, lasting: false));
      final x = await add(r);
      await until(() => x.state == RecordingState.done);
      expect(x.error, isNull);
      faithful(s, r.fileOf(x)!.path);
      expect(s.asked.where((n) => n == 'key'), hasLength(2));

      // Not a key but something else: it is left alone.
      s.key = utf8.encode('{"license": "..."}');
      final no = await r.check('c');
      expect((no.problem, no.lasting), (MediaPlaylist.encrypted, true));
      s.missing.add('key');
      final off = await r.check('c');
      expect(off.problem, contains('chiave'));
      expect(off.lasting, isFalse);
    });

    test('the last sound is waited for, $kind', () async {
      final s = _Source(mp4)
        ..window = 6
        ..ready = 6
        ..late = 1;
      await s.start();
      final r = recorder(s);
      final now = DateTime.now();
      final x = await r.add(
        channelId: 'c',
        channel: 'Uno',
        title: 'Prova',
        start: now,
        stop: now.add(const Duration(seconds: 2)),
      );
      await until(() => s.asked.contains('v5.${s.tail}'));
      await until(() => DateTime.now().isAfter(x.to));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(x.state, RecordingState.recording);
      s.late = 0;
      await until(() => x.state == RecordingState.done);
      if (!tools) return;
      final file = r.fileOf(x)!.path;
      final end = packets(file, 'v:0').last.$1;
      for (final sound in ['a:0', 'a:1']) {
        expect(packets(file, sound).last.$1, closeTo(end, 0.3));
      }
    });

    test(
      'sound published before the picture: no seconds of it alone, $kind',
      () async {
        final s = _Source(mp4)
          ..window = 6
          ..ready = 3
          ..late = -1;
        await s.start();
        final r = recorder(s);
        final now = DateTime.now();
        final x = await r.add(
          channelId: 'c',
          channel: 'Uno',
          title: 'Prova',
          start: now,
          stop: now.add(const Duration(seconds: 2)),
        );
        await until(() => s.asked.contains('v2.${s.tail}'));
        await until(() => DateTime.now().isAfter(x.to));
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(x.state, RecordingState.recording);
        // The video gets where the audio was, which is already further on.
        s.ready = 4;
        await until(() => x.state == RecordingState.done);
        if (!tools) return;
        final file = r.fileOf(x)!.path;
        faithful(s, file, whole: false);
        final end = packets(file, 'v:0').last.$1;
        expect(end, closeTo(8, 0.2), reason: 'segments from 0 to 3');
        for (final sound in ['a:0', 'a:1']) {
          final all = packets(file, sound);
          expect(all.first.$1, closeTo(0, 0.15));
          expect(all.last.$1, closeTo(end, 0.3));
        }
      },
    );

    test(
      'a track that does not arrive does not stop the rest, $kind',
      () async {
        final s = _Source(mp4)
          ..ended = true
          ..window = 6
          ..ready = 6;
        s.missing.add('b.m3u8');
        await s.start();
        final r = recorder(s);
        final x = await add(r);
        await until(() => x.state == RecordingState.done);
        if (!tools) return;
        expect(packets(r.fileOf(x)!.path, 'a:0'), hasLength(greaterThan(150)));
      },
    );
  }

  for (final dash in [null, 'timeline']) {
    test(
      '${dash == null ? 'HLS' : 'DASH'} through the relay, as in the app and '
      'on the server',
      () async {
        final s = _Source(true)
          ..dash = dash
          ..ended = dash == null
          ..window = 6
          ..ready = dash == null ? 6 : 3;
        await s.start();
        final node = const LibraryBuilder()
            .build([
              LoadedPlaylist(
                const PlaylistSource(
                  id: 'a',
                  name: 'a',
                  kind: SourceKind.url,
                  location: '',
                ),
                M3uDocument.parseString(
                  '#EXTM3U\n#EXTINF:-1,Uno\n${s.url('c')}\n',
                ),
              ),
            ])
            .allChannels
            .single;
        final hub = StreamHub();
        addTearDown(hub.close);
        final relay = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => relay.close(force: true));
        relay.listen((q) {
          final path = q.uri.pathSegments;
          path.length == 2
              ? hub.serve(q, ServedChannel('c', node, const []), query: 'k=1')
              : hub.servePart(q, 'c', path.last, query: 'k=1');
        });
        final r = Recorder(
          defaultDirectory: tmp.path,
          indexFile: '${tmp.path}/index.json',
          streamUrl: (id) =>
              Uri.parse('http://127.0.0.1:${relay.port}/s/$id?k=1'),
          log: (_) {},
          free: (_) async => 1 << 50,
          closedFor: Duration.zero,
        )..start();
        addTearDown(r.close);
        expect(await r.check('c'), (problem: null, lasting: false));
        final x = await add(r);
        if (dash != null) {
          await until(() => s.asked.contains('v2.m4s'));
          s.ready = 6;
          await until(() => s.asked.contains('b5.m4s'));
          await until(() => s.asked.contains('v5.m4s'));
          s.ended = true;
        }
        await until(() => x.state == RecordingState.done);
        dash == null ? expect(x.error, isNull) : closed(x);
        if (tools) faithful(s, r.fileOf(x)!.path);
      },
    );
  }

  test('bare AAC audio: put in the MPEG-TS at the time it declares', () async {
    final s = _Source(false)
      ..ended = true
      ..window = 6
      ..ready = 6;
    if (!tools) return;
    for (final track in ['a', 'b']) {
      for (var i = 0; i < 7; i++) {
        final name = '$track$i.ts';
        final aac = Process.runSync('ffmpeg', [
          '-v', 'error', '-i', '$_root/ts/$name', '-c', 'copy', //
          '-f', 'adts', '-',
        ], stdoutEncoding: null).stdout;
        final at = Process.runSync('ffprobe', [
          '-v', 'error', '-show_entries', 'packet=pts', '-of', 'csv=p=0', //
          '$_root/ts/$name',
        ]).stdout;
        final pts = int.parse((at as String).split('\n').first.split(',')[0]);
        const owner = 'com.apple.streaming.transportStreamTimestamp';
        final body = [
          ...owner.codeUnits, 0, //
          for (var k = 7; k >= 0; k--) pts >> (k * 8) & 255,
        ];
        s.replaced[name] = [
          ...'ID3'.codeUnits, 4, 0, 0, 0, 0, 0, body.length + 10, //
          ...'PRIV'.codeUnits, 0, 0, 0, body.length, 0, 0, ...body,
          ...aac as List<int>,
        ];
      }
    }
    await s.start();
    final r = recorder(s);
    final x = await add(r);
    await until(() => x.state == RecordingState.done);
    expect(x.error, isNull);
    final sound = packets(r.fileOf(x)!.path, 'a:0');
    final video = packets(r.fileOf(x)!.path, 'v:0');
    expect(video, hasLength(120));
    expect(sound, hasLength(greaterThan(180)));
    expect(sound.first.$1.abs(), lessThan(0.15));
    expect(sound.last.$1, closeTo(video.last.$1, 0.15));
  });

  test('MP4: after a change of source the file goes on without jumps', () {
    final m = Mp4Merger();
    final v = MergeTrack('v'), a = MergeTrack('a', language: 'en');
    m.tracks.addAll([v, a]);
    final file = File('${tmp.path}/x.mp4')..createSync();
    Uint8List read(String n) => File('$_root/mp4/$n').readAsBytesSync();
    void round(int from, int to, {bool jump = false}) {
      for (final (t, n) in [(v, 'v'), (a, 'a')]) {
        m.setInit(t, read('$n-init.mp4'));
        for (var i = from; i < to; i++) {
          m.add(t, read('$n$i.m4s'), jump: jump && i == from);
        }
      }
      for (final b in m.take(all: true)) {
        file.writeAsBytesSync(b, mode: FileMode.append);
      }
    }

    // The sound of the first segment begins well before the picture.
    m.setInit(a, read('a-init.mp4'));
    m.add(a, read('a2.m4s'));
    round(3, 6);
    // Back of four seconds, as if another encoder had taken over.
    round(0, 3, jump: true);
    expect(m.changed, isFalse, reason: 'same codecs: one header is enough');
    Mp4Merger.finish(file);
    if (!tools) return;
    final video = packets(file.path, 'v:0'), audio = packets(file.path, 'a:0');
    expect(video, hasLength(120));
    expect(audio.first.$1, closeTo(0, 0.13));
    final times = [for (final (t, _) in video) t]..sort();
    for (var i = 1; i < times.length; i++) {
      expect(times[i] - times[i - 1], closeTo(0.1, 0.07), reason: '$i');
    }
    expect(audio.last.$1, closeTo(12, 0.3));
  });

  test('AES-128: the vectors of NIST SP 800-38A, a wrong key is noticed', () {
    Uint8List hex(String s) => Uint8List.fromList([
      for (var i = 0; i < s.length; i += 2)
        int.parse(s.substring(i, i + 2), radix: 16),
    ]);
    final key = hex('2b7e151628aed2a6abf7158809cf4f3c');
    final iv = hex('000102030405060708090a0b0c0d0e0f');
    final data = hex(
      '7649abac8119b246cee98e9b12e9197d5086cb9b507219ee95db113a917678b2'
      '73bed6b8e3c1743b7116e69e222295163ff1caa1681fac09120eca307586e1a7'
      '8cb82807230e1321d3fae00d18cc2012',
    );
    expect(
      decryptAes128(data, key, iv),
      hex(
        '6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51'
        '30c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710',
      ),
    );
    expect(() => decryptAes128(data, iv, iv), throwsFormatException);
    expect(
      () => decryptAes128(Uint8List.sublistView(data, 1), key, iv),
      throwsFormatException,
    );
  });

  test('the clock of MPEG-TS restarts, a new one begins: always forward', () {
    final m = _Clock();
    final v = MergeTrack('v'), a = MergeTrack('a');
    m.tracks.addAll([v, a]);
    List<int> next() => [for (final b in m.take()) b.first];
    // 33 bits run out between one segment and the next.
    final top = (1 << 33) - 90000;
    for (final at in [top, 90000]) {
      m.add(v, _Clock.at(at, 1));
      m.add(a, _Clock.at(at, 2));
    }
    expect(next(), [1, 2, 1]);
    // A change of source: the two tracks learn it at different moments.
    m.add(v, _Clock.at(5000, 3), jump: true);
    expect(next(), [2]);
    m.add(a, _Clock.at(270000, 2));
    m.add(a, _Clock.at(5000, 4), jump: true);
    expect(next(), [2, 3]);
    // A segment already received is not written twice.
    m.add(v, _Clock.at(5000, 3));
    expect(m.take(all: true).map((b) => b.first), [4]);
  });

  for (final single in [true, false]) {
    test('an older playlist for a moment repeats nothing, '
        '${single ? 'audio inside' : 'audio apart'}', () async {
      final s = _Source(false)
        ..single = single
        ..window = 4
        ..ready = 4;
      await s.start();
      final r = recorder(s);
      final x = await add(r);
      final tracks = single ? ['v'] : ['v', 'a', 'b'];
      Future<void> taken(int n) => until(
        () => tracks.every((t) => s.asked.contains('$t$n.ts')),
        'segment $n',
      );
      await taken(3);
      // Another node of the CDN, one segment behind.
      s.ready = 3;
      s.asked.removeWhere((n) => n.length > 5 || n == 'x');
      await until(
        () =>
            s.asked.where((n) => n == 'x' || n == 'v.m3u8').isNotEmpty &&
            (single || s.asked.contains('b.m3u8')),
      );
      s.ready = 5;
      await taken(4);
      final segments = s.asked.where((n) => n.endsWith('.ts')).toList();
      expect(segments.toSet(), hasLength(segments.length));
      if (!single) return;
      // The numbering really began again.
      s.asked.clear();
      s.ready = 2;
      await until(() => s.asked.contains('v1.ts'), 'restart');
      expect(x.state, RecordingState.recording);
    });
  }

  test('segments cut at different points: the end is the same', () async {
    if (!tools) return;
    final s = _Source(false)
      ..long = true
      ..window = 6
      ..ready = 1
      ..late = -2;
    Uint8List read(int i) => File('$_root/ts/v$i.ts').readAsBytesSync();
    for (var i = 0; i < 3; i++) {
      s.replaced['v$i.ts'] = [...read(i * 2), ...read(i * 2 + 1)];
    }
    await s.start();
    final r = recorder(s);
    final now = DateTime.now();
    final x = await r.add(
      channelId: 'c',
      channel: 'Uno',
      title: 'Prova',
      start: now,
      stop: now.add(const Duration(seconds: 2)),
    );
    await until(() => s.asked.contains('a2.ts'));
    await until(() => DateTime.now().isAfter(x.to));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    // The sound was ahead of the video, which now ends after it.
    s.ready = 2;
    await until(() => x.state == RecordingState.done);
    final file = r.fileOf(x)!.path;
    final end = packets(file, 'v:0').last.$1;
    expect(end, closeTo(8, 0.2));
    expect(packets(file, 'a:0').last.$1, closeTo(end, 0.3));
  });

  test('a track still on its way is waited for, one given up is not', () {
    final m = _Clock();
    final v = MergeTrack('v')..coming = true, a = MergeTrack('a');
    m.tracks.addAll([v, a]);
    for (var i = 0; i < 40; i++) {
      m.add(a, _Clock.at(i * 90000, 2));
    }
    expect(m.take(), isEmpty);
    expect((m.isAhead(a), m.isAhead(v)), (true, false));
    v.coming = false;
    expect(m.isAhead(a), isFalse);
    expect(m.take(), isNotEmpty);
  });

  test('MPEG-TS: after a restart each track keeps its PID', () {
    final tracks = {for (final n in 'vab'.split('')) n: MergeTrack(n)};
    Uint8List read(String n) => File('$_root/ts/$n.ts').readAsBytesSync();
    Map<String, int> languages(Iterable<Uint8List> out) {
      final d = [for (final b in out) ...b];
      // Which fixture a PES is from: looked for by its bytes.
      final found = <String, int>{};
      for (var i = 0; i + 188 <= d.length; i += 188) {
        for (final n in tracks.keys) {
          for (final k in [0, 3]) {
            final s = read('$n$k');
            for (var j = 0; j + 188 <= s.length && j < 188 * 12; j += 188) {
              if (s[j + 1] & 0x1f == 0 || s[j + 1] & 0x1f == 0x10) continue;
              var same = true;
              for (var z = 4; same && z < 188; z++) {
                same = s[j + z] == d[i + z];
              }
              if (same) found[n] = (d[i + 1] & 0x1f) << 8 | d[i + 2];
            }
          }
        }
      }
      return found;
    }

    final m = TsMerger()..tracks.addAll(tracks.values);
    tracks.forEach((n, t) => m.add(t, read('${n}0'), number: 0));
    final before = languages(m.take(all: true));
    expect(before.values.toSet(), hasLength(3));
    final saved = jsonDecode(jsonEncode(m.position((t) => t.id)));

    final next = {for (final n in 'vab'.split('')) n: MergeTrack(n)};
    final again = TsMerger()..tracks.addAll(next.values);
    again.restore(saved as Map<String, Object?>, (n) => next[n]);
    // This time the other language is the first to arrive.
    again.add(next['b']!, read('b3'), number: 3);
    final after = languages(again.take(all: true).toList());
    for (final n in ['v', 'a']) {
      again.add(next[n]!, read('${n}3'), number: 3);
    }
    after.addAll(languages(again.take(all: true).toList()));
    expect(after, before);
  });

  test('what cannot be recorded is known when it is scheduled', () async {
    Future<RecordingCheck> check(void Function(_Source s) set) async {
      final s = _Source(true);
      set(s);
      await s.start();
      final r = recorder(s);
      final out = await r.check('c');
      // Only playlists and initialisation: it is a light look.
      expect(s.asked.where((n) => n.endsWith('.m4s')), isEmpty);
      return out;
    }

    expect(await check((_) {}), (problem: null, lasting: false));
    final key = await check((s) => s.extra = '#EXT-X-KEY:METHOD=SAMPLE-AES');
    expect(key.problem, contains('cifrato'));
    expect(key.lasting, isTrue);
    final drm = await check(
      (s) => s.refusal = (502, '{"message":"no","protected":true}'),
    );
    expect(drm, (problem: ServedChannel.notRecordedDrm, lasting: true));
    final off = await check((s) => s.refusal = (502, '{"message":"spento"}'));
    expect(off, (problem: 'spento', lasting: false));
    // Protected without saying so in the playlist.
    final sealed = await check((s) {
      final d = File('$_root/mp4/v-init.mp4').readAsBytesSync();
      final i = latin1.decode(d).indexOf('avc1', 100);
      s.replaced['v-init.mp4'] = d..setRange(i, i + 4, 'encv'.codeUnits);
    });
    expect(sealed, (problem: ServedChannel.notRecordedDrm, lasting: true));
  });

  test(
    'the same channel elsewhere: when one cannot, the other records',
    () async {
      final sealed = _Source(false)..extra = '#EXT-X-KEY:METHOD=SAMPLE-AES';
      final one = _Source(false), two = _Source(false);
      for (final s in [sealed, one, two]) {
        await s.start();
      }
      final all = {'s': sealed, '1': one, '2': two};
      final r = Recorder(
        defaultDirectory: tmp.path,
        indexFile: '${tmp.path}/index.json',
        streamUrl: (id) => all[id]!.url(id),
        versions: (_, _) => [
          for (final id in all.keys) (id: id, playlist: 'Lista $id'),
        ],
        log: (_) {},
        free: (_) async => 1 << 50,
        retryAfter: const Duration(milliseconds: 50),
        checkEvery: const Duration(milliseconds: 50),
        closedFor: Duration.zero,
      )..start();
      addTearDown(r.close);
      expect(await r.check('c'), (problem: null, lasting: false));
      final x = await add(r);
      await until(() => r.sizeOf(x) > 0);
      expect((x.via, x.playlist, x.error), ('1', 'Lista 1', null));
      expect(two.asked, isEmpty, reason: 'one connection');
      // The source falls halfway through: the file goes on from the other one,
      // whose segments have other numbers.
      await until(() => one.asked.contains('b2.ts'));
      one.refusal = (502, '{"message":"spento"}');
      one.missing.addAll(['v.m3u8', 'a.m3u8', 'b.m3u8']);
      two
        ..window = 6
        ..ready = 6;
      await until(() => two.asked.contains('b5.ts'), 'the other one');
      two.ended = true;
      await until(() => x.state == RecordingState.done);
      expect((x.channelId, x.via), ('c', '2'));
      expect(
        two.asked,
        isNot(contains('v0.ts')),
        reason: 'not the whole window',
      );
      if (tools) expect(packets(r.fileOf(x)!.path, 'v:0').length, 120);
    },
  );

  test('a scheduled recording says in advance that it would fail', () async {
    final s = _Source(true)..refusal = (502, '{"message":"spento"}');
    await s.start();
    var free = false;
    final r = recorder(s, mayCheck: (_) => free);
    final x = await add(r, start: DateTime.now().add(const Duration(hours: 1)));
    final y = await add(r, start: DateTime.now().add(const Duration(hours: 2)));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(s.asked, isEmpty, reason: 'someone else is using the connection');
    free = true;
    await until(() => x.doubt != null);
    expect(x.notice, contains('spento'));
    expect(y.doubt, x.doubt, reason: 'one look for the whole channel');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(s.asked, ['x']);
    final back = Recording.fromJson(x.toJson());
    expect((back.doubt, back.state), (x.doubt, RecordingState.scheduled));
    // The channel opens again: nothing to report any more.
    s.refusal = null;
    final soon = await add(
      r,
      start: DateTime.now().add(const Duration(minutes: 5)),
    );
    await until(() => soon.checked != null);
    expect(soon.doubt, isNull);
  });
}

/// A merger with segments made only of a time and a name.
final class _Clock extends TrackMerger {
  static Uint8List at(int time, int name) => Uint8List.fromList([
    name, for (var k = 7; k >= 0; k--) time >> (k * 8) & 255, //
  ]);

  @override
  String get extension => 'x';
  @override
  int get period => 1 << 33;
  @override
  List<MergeUnit> split(MergeTrack track, Uint8List d) {
    final t = ByteData.sublistView(d).getUint64(1);
    return [_Named(t, t + 90000, d)];
  }

  @override
  Uint8List render(MergeUnit unit) => (unit as _Named).data;
}

final class _Named extends MergeUnit {
  _Named(super.at, super.end, this.data);
  final Uint8List data;
}
