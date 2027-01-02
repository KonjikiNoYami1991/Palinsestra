// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:library_core/library_core.dart' show OfficialVideo;
import 'package:stream_core/stream_core.dart' show DrmSession;

import 'drm_engine.dart';
import 'audio_output.dart';
import 'playback.dart';
import 'stream_stats.dart';
import 'tracks.dart';

/// The two engines together: [clear] (libmpv) for clear channels, [protected] only for those that
/// declare a DRM or live on YouTube or Twitch. Only one plays at any time.
final class HybridEngine
    implements PlaybackEngine, ProtectedPlayback, OfficialPlayback {
  HybridEngine(this.clear, this.protected);

  final PlaybackEngine clear;
  final DrmEngine protected;

  bool _useProtected = false;

  /// Grows at every opening and stop: one that had to wait for the other engine
  /// to close does not open on top of a newer one.
  int _turn = 0;
  Future<void>? _clearing;

  PlaybackEngine get _active => _useProtected ? protected : clear;

  @override
  Future<void> open(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    final turn = ++_turn;
    if (_useProtected) {
      _useProtected = false;
      await protected.stop();
      if (turn != _turn) return;
    }
    await clear.open(url, headers: headers);
  }

  /// False if something else was opened meanwhile.
  Future<bool> _toProtected() async {
    final turn = ++_turn;
    if (!_useProtected) {
      _useProtected = true;
      _clearing = clear.stop();
    }
    await _clearing;
    return turn == _turn;
  }

  @override
  Future<void> openProtected(DrmSession session) async {
    if (await _toProtected()) await protected.openProtected(session);
  }

  @override
  Future<DrmSession?> ownStream(String url, {String title = ''}) =>
      protected.ownStream(url, title: title);

  @override
  Future<void> openOfficial(OfficialVideo video, {String title = ''}) async {
    if (await _toProtected()) {
      await protected.openOfficial(video, title: title);
    }
  }

  @override
  Future<void> openOfficialPage() => protected.openPage();

  @override
  Stream<DrmFailure> get failures => protected.failures;

  @override
  Stream<bool> get pauses => protected.pauses;

  @override
  ValueListenable<bool> get videoOnTop => protected.onTop;

  @override
  bool get inUse => _useProtected;

  @override
  Future<void> stop() async {
    _turn++;
    final e = _active;
    _useProtected = false;
    await e.stop();
  }

  /// Events of the engine in use only.
  Stream<T> _both<T>(Stream<T> Function(PlaybackEngine e) of) {
    late final StreamController<T> out;
    final subs = <StreamSubscription<T>>[];
    out = StreamController<T>.broadcast(
      onListen: () {
        for (final e in [clear, protected]) {
          subs.add(
            of(e).listen((v) {
              if (identical(e, _active)) out.add(v);
            }),
          );
        }
      },
      onCancel: () {
        for (final s in subs) {
          unawaited(s.cancel());
        }
        subs.clear();
      },
    );
    return out.stream;
  }

  @override
  late final Stream<String> errors = _both((e) => e.errors);
  @override
  late final Stream<bool> buffering = _both((e) => e.buffering);
  @override
  late final Stream<void> ended = _both((e) => e.ended);

  // Preferences: they hold for both, whatever the next channel is.
  Future<void> _all(Future<void> Function(PlaybackEngine e) set) async {
    await set(clear);
    await set(protected);
  }

  @override
  Future<void> setVolume(double percent) => _all((e) => e.setVolume(percent));
  @override
  Future<void> setHardwareDecoding(bool enabled) =>
      _all((e) => e.setHardwareDecoding(enabled));
  @override
  Future<void> setDeinterlace(bool enabled) =>
      _all((e) => e.setDeinterlace(enabled));
  @override
  Future<void> setVolumeNormalization(bool enabled) =>
      _all((e) => e.setVolumeNormalization(enabled));
  @override
  Future<void> setAudioOutput(AudioOutput output, {bool passthrough = false}) =>
      _all((e) => e.setAudioOutput(output, passthrough: passthrough));
  @override
  Future<void> setBuffer(Duration ahead) => _all((e) => e.setBuffer(ahead));
  @override
  Future<void> setQualityLimit(int? max) => _all((e) => e.setQualityLimit(max));
  @override
  Future<void> setTimeshift(int megabytes) =>
      _all((e) => e.setTimeshift(megabytes));
  @override
  Future<void> setPreferredLanguages({
    required List<String> audio,
    required List<String> subtitle,
  }) => _all((e) => e.setPreferredLanguages(audio: audio, subtitle: subtitle));

  // Everything else concerns the current channel.
  @override
  Future<StreamStats> stats() => _active.stats();
  @override
  Future<void> setPaused(bool paused) => _active.setPaused(paused);
  @override
  Future<void> seekBy(Duration delta) => _active.seekBy(delta);
  @override
  Future<void> seekTo(Duration position) => _active.seekTo(position);
  @override
  Future<Timeline?> timeline() => _active.timeline();
  @override
  Future<Uint8List?> screenshot() => _active.screenshot();
  @override
  Future<List<MediaTrack>> tracks() => _active.tracks();
  @override
  Future<void> selectTrack(TrackKind kind, String? id) =>
      _active.selectTrack(kind, id);

  @override
  Future<void> dispose() async {
    await protected.dispose();
    await clear.dispose();
  }
}
