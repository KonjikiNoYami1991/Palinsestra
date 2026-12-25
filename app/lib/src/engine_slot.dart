// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;

import 'audio_output.dart';
import 'playback.dart';
import 'stream_stats.dart';
import 'tracks.dart';

/// Posto per un motore, che si può scambiare con quello di un altro posto
/// ([exchange]) mentre i due flussi continuano: è così che un riquadro
/// diventa grande senza ricollegarsi.
final class EngineSlot implements PlaybackEngine {
  EngineSlot(PlaybackEngine engine) : _engine = ValueNotifier(engine) {
    _listen();
  }

  final ValueNotifier<PlaybackEngine> _engine;

  /// Il motore che c'è adesso (per la superficie video).
  ValueListenable<PlaybackEngine> get engine => _engine;
  PlaybackEngine get _e => _engine.value;

  final _errors = StreamController<String>.broadcast(sync: true);
  final _buffering = StreamController<bool>.broadcast(sync: true);
  final _ended = StreamController<void>.broadcast(sync: true);
  var _subs = <StreamSubscription<Object?>>[];

  void _listen() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs = [
      _e.errors.listen(_errors.add),
      _e.buffering.listen(_buffering.add),
      _e.ended.listen(_ended.add),
    ];
  }

  static void exchange(EngineSlot a, EngineSlot b) {
    final (x, y) = (a._e, b._e);
    a._engine.value = y;
    b._engine.value = x;
    a._listen();
    b._listen();
  }

  @override
  Stream<String> get errors => _errors.stream;
  @override
  Stream<bool> get buffering => _buffering.stream;
  @override
  Stream<void> get ended => _ended.stream;

  @override
  Future<void> open(String url, {Map<String, String> headers = const {}}) =>
      _e.open(url, headers: headers);
  @override
  Future<void> stop() => _e.stop();
  @override
  Future<void> setVolume(double percent) => _e.setVolume(percent);
  @override
  Future<StreamStats> stats() => _e.stats();
  @override
  Future<void> setHardwareDecoding(bool enabled) =>
      _e.setHardwareDecoding(enabled);
  @override
  Future<void> setDeinterlace(bool enabled) => _e.setDeinterlace(enabled);
  @override
  Future<void> setVolumeNormalization(bool enabled) =>
      _e.setVolumeNormalization(enabled);
  @override
  Future<void> setAudioOutput(AudioOutput output, {bool passthrough = false}) =>
      _e.setAudioOutput(output, passthrough: passthrough);
  @override
  Future<void> setBuffer(Duration ahead) => _e.setBuffer(ahead);
  @override
  Future<void> setLowQuality(bool low) => _e.setLowQuality(low);
  @override
  Future<void> setPaused(bool paused) => _e.setPaused(paused);
  @override
  Future<void> setTimeshift(int megabytes) => _e.setTimeshift(megabytes);
  @override
  Future<void> seekBy(Duration delta) => _e.seekBy(delta);
  @override
  Future<void> seekTo(Duration position) => _e.seekTo(position);
  @override
  Future<Timeline?> timeline() => _e.timeline();
  @override
  Future<Uint8List?> screenshot() => _e.screenshot();
  @override
  Future<List<MediaTrack>> tracks() => _e.tracks();
  @override
  Future<void> selectTrack(TrackKind kind, String? id) =>
      _e.selectTrack(kind, id);
  @override
  Future<void> setPreferredLanguages({
    required List<String> audio,
    required List<String> subtitle,
  }) => _e.setPreferredLanguages(audio: audio, subtitle: subtitle);

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _errors.close();
    await _buffering.close();
    await _ended.close();
    await _e.dispose();
  }
}
