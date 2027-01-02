// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra/src/audio_output.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/stream_stats.dart';
import 'package:palinsestra/src/tracks.dart';
import 'package:palinsestra/src/window.dart';

/// Fake window: it records the full-screen requests.
class FakeWindow implements WindowControl {
  final fullscreen = <bool>[];

  @override
  Future<void> setFullscreen(bool on) async => fullscreen.add(on);

  final mini = <bool>[];

  @override
  Future<bool> setMiniPlayer(bool on) async {
    mini.add(on);
    return mayStayOnTop;
  }

  final awake = <bool>[];

  @override
  Future<void> setKeepAwake(bool on) async => awake.add(on);

  void Function(bool on)? miniListener;

  @override
  void onMiniPlayer(void Function(bool on)? listener) =>
      miniListener = listener;

  VoidCallback? leftFullscreen;

  @override
  void onLeftFullscreen(VoidCallback? listener) => leftFullscreen = listener;

  final onTop = <bool>[];

  @override
  Future<bool> setAlwaysOnTop(bool on) async {
    onTop.add(on);
    return mayStayOnTop;
  }

  /// False: desktop that does not let apps stay on top (Wayland).
  bool mayStayOnTop = true;

  final titleBars = <WindowTitleBar>[];

  @override
  Future<void> setTitleBar(WindowTitleBar bar) async => titleBars.add(bar);

  @override
  Future<void> present() async {}

  double? light;

  @override
  Future<double?> brightness() async => light;

  @override
  Future<void> setBrightness(double value) async => light = value;
}

/// Fake engine: it records the addresses opened, errors are injected.
class FakeEngine implements PlaybackEngine {
  final opened = <String>[];
  final headers = <Map<String, String>>[];
  final _errors = StreamController<String>.broadcast(sync: true);
  final _buffering = StreamController<bool>.broadcast(sync: true);
  double volume = 100;

  void fail([String message = 'errore']) => _errors.add(message);
  void ready() => _buffering.add(false);

  /// The picture stops: it waits for data.
  void waiting() => _buffering.add(true);

  @override
  Future<void> open(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    opened.add(url);
    this.headers.add(headers);
  }

  final _ended = StreamController<void>.broadcast(sync: true);
  void end() => _ended.add(null);

  @override
  Stream<void> get ended => _ended.stream;

  bool paused = false;
  int? timeshift;
  Timeline? line;
  final seeks = <Duration>[];

  @override
  Future<void> setPaused(bool on) async => paused = on;

  @override
  Future<void> setTimeshift(int megabytes) async => timeshift = megabytes;

  @override
  Future<void> seekBy(Duration delta) async =>
      seeks.add((line?.position ?? Duration.zero) + delta);

  @override
  Future<void> seekTo(Duration position) async => seeks.add(position);

  @override
  Future<Timeline?> timeline() async => line;

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> setVolume(double percent) async => volume = percent;

  @override
  Stream<String> get errors => _errors.stream;

  @override
  Stream<bool> get buffering => _buffering.stream;

  bool hardwareDecoding = true;
  List<MediaTrack> trackList = const [];
  bool deinterlace = false;
  Duration? buffer;
  int? qualityLimit;

  @override
  Future<void> setBuffer(Duration ahead) async => buffer = ahead;

  @override
  Future<void> setQualityLimit(int? max) async => qualityLimit = max;
  Uint8List? frame = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);

  @override
  Future<Uint8List?> screenshot() async => frame;
  bool volumeNormalization = false;

  @override
  Future<void> setDeinterlace(bool enabled) async => deinterlace = enabled;

  (AudioOutput, bool)? audioOutput;

  @override
  Future<void> setAudioOutput(
    AudioOutput output, {
    bool passthrough = false,
  }) async => audioOutput = (output, passthrough);

  int stops = 0;

  @override
  Future<void> setVolumeNormalization(bool enabled) async =>
      volumeNormalization = enabled;
  final selectedTracks = <(TrackKind, String?)>[];
  (List<String>, List<String>)? languages;

  @override
  Future<List<MediaTrack>> tracks() async => trackList;

  @override
  Future<void> selectTrack(TrackKind kind, String? id) async =>
      selectedTracks.add((kind, id));

  @override
  Future<void> setPreferredLanguages({
    required List<String> audio,
    required List<String> subtitle,
  }) async => languages = (audio, subtitle);

  @override
  Future<void> setHardwareDecoding(bool enabled) async =>
      hardwareDecoding = enabled;

  @override
  Future<StreamStats> stats() async => const StreamStats(
    width: 1920,
    height: 1080,
    fps: 25,
    videoCodec: 'h264',
    audioCodec: 'aac',
    audioChannels: 2,
    videoBitrate: 4.2e6,
    buffer: Duration(seconds: 3),
    hwdec: 'vaapi',
  );

  @override
  Future<void> dispose() async {
    await _errors.close();
    await _ended.close();
    await _buffering.close();
  }
}

const playlist =
    '''#EXTM3U url-tvg="http://127.0.0.1:9/xmltv.php?username=io&password=pw"
#EXTINF:-1 tvg-id="uno.it" group-title="Italia | Generalisti",Uno HD
http://flussi.example/uno-hd
#EXTINF:-1 tvg-id="uno.it" group-title="Italia | Generalisti",Uno
http://flussi.example/uno
#EXTINF:-1 tvg-id="due.it" group-title="Italia | Generalisti" catchup="shift",Due
http://flussi.example/due
#EXTINF:-1 group-title="Musica",Radio Tre
http://flussi.example/tre
#EXTINF:-1 group-title="Musica",Plugin
plugin://plugin.video.wltvhelper/?x=1
''';

/// In-memory databases in the worker isolate, temporary folder, in-memory
/// keychain (never on disk).
Future<({Backend backend, Directory dir, File playlistFile})> testBackend({
  CredentialVault? credentials,
}) async {
  final dir = Directory.systemTemp.createTempSync('app');
  final file = File('${dir.path}/lista.m3u')..writeAsStringSync(playlist);
  final cacheDir = '${dir.path}/cache';
  final backend = await Backend.spawn(
    (vault) => AppServices.create(
      library: LibraryStore.inMemory(),
      epg: EpgStore.inMemory(),
      cacheDir: cacheDir,
      credentials: vault,
      tick: const Duration(hours: 1),
    ),
    credentials: credentials ?? MemoryCredentialVault(),
  );
  return (backend: backend, dir: dir, playlistFile: file);
}

/// Import to run in the isolate (closure created here, so it does not capture
/// the test's context).
Future<EpgImportStats> Function(AppServices) importXmltv(String xml) =>
    (s) => s.epg.import(
      'prova',
      const XmltvReader().read(Stream.value(utf8.encode(xml))),
    );

/// Minimal XMLTV: (channel, start, title); each programme ends where the next
/// one begins.
String xmltv(List<(String, DateTime, String)> items) {
  String t(DateTime d) {
    final u = d.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${u.year}${two(u.month)}${two(u.day)}'
        '${two(u.hour)}${two(u.minute)}${two(u.second)} +0000';
  }

  final b = StringBuffer('<tv>');
  for (var i = 0; i < items.length; i++) {
    final (ch, start, title) = items[i];
    final stop = i + 1 < items.length
        ? items[i + 1].$2
        : start.add(const Duration(hours: 1));
    b.write(
      '<programme channel="$ch" start="${t(start)}" stop="${t(stop)}">'
      '<title>$title</title></programme>',
    );
  }
  return (b..write('</tv>')).toString();
}

/// Waits for the next notification of [c].
Future<void> untilNotified(Listenable c) {
  final done = Completer<void>();
  void listener() {
    if (!done.isCompleted) done.complete();
  }

  c.addListener(listener);
  return done.future
      .timeout(const Duration(seconds: 5))
      .whenComplete(() => c.removeListener(listener));
}
