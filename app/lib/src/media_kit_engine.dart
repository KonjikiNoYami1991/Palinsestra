// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'playback.dart';

/// [PlaybackEngine] su libmpv (media_kit), con decodifica hardware
/// automatica "sicura" (`hwdec=auto-safe`).
final class MediaKitEngine implements PlaybackEngine {
  MediaKitEngine()
    : player = Player(
        configuration: const PlayerConfiguration(title: 'Palinsestra'),
      ) {
    controller = VideoController(
      player,
      configuration: const VideoControllerConfiguration(hwdec: 'auto-safe'),
    );
  }

  final Player player;
  late final VideoController controller;

  @override
  Future<void> open(String url, {Map<String, String> headers = const {}}) =>
      player.open(Media(url, httpHeaders: headers));

  @override
  Future<void> stop() => player.stop();

  @override
  Future<void> setVolume(double percent) => player.setVolume(percent);

  @override
  Stream<String> get errors => player.stream.error;

  @override
  Stream<bool> get buffering => player.stream.buffering;

  @override
  Future<void> dispose() => player.dispose();
}
