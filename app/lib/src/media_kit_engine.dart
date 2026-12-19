// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:typed_data';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'playback.dart';
import 'stream_stats.dart';
import 'tracks.dart';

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
  Future<void> setHardwareDecoding(bool enabled) async {
    final native = player.platform;
    if (native is NativePlayer) {
      // Vale dal prossimo flusso aperto (mpv può anche cambiarlo al volo).
      await native.setProperty('hwdec', enabled ? 'auto-safe' : 'no');
    }
  }

  Future<void> _set(String name, String value) async {
    final native = player.platform;
    if (native is NativePlayer) await native.setProperty(name, value);
  }

  @override
  Future<Uint8List?> screenshot() => player.screenshot(format: 'image/png');

  @override
  Future<void> setBuffer(Duration ahead) async {
    final secs = ahead.inMilliseconds / 1000;
    await _set('cache', 'yes');
    await _set('demuxer-readahead-secs', '$secs');
    await _set('cache-secs', '${secs < 10 ? 10 : secs}');
  }

  // Opzione del demuxer di libavformat per HLS.
  @override
  Future<void> setLowQuality(bool low) =>
      _set('hls-bitrate', low ? 'min' : 'max');

  @override
  Future<void> setDeinterlace(bool enabled) =>
      _set('deinterlace', enabled ? 'yes' : 'no');

  // Normalizzazione dinamica di ffmpeg: lavora in tempo reale, adatta al
  // live (loudnorm vorrebbe tutto il brano).
  @override
  Future<void> setVolumeNormalization(bool enabled) =>
      _set('af', enabled ? 'lavfi=[dynaudnorm=f=250:g=31]' : '');

  @override
  Future<List<MediaTrack>> tracks() async {
    final all = player.state.tracks;
    final current = player.state.track;
    // `auto` e `no` sono scelte del motore, non tracce del flusso.
    bool real(String id) => id != 'auto' && id != 'no';
    return [
      for (final t in all.audio.where((t) => real(t.id)))
        MediaTrack(
          kind: TrackKind.audio,
          id: t.id,
          title: t.title,
          language: t.language,
          codec: t.codec,
          selected: t.id == current.audio.id,
        ),
      for (final t in all.subtitle.where((t) => real(t.id)))
        MediaTrack(
          kind: TrackKind.subtitle,
          id: t.id,
          title: t.title,
          language: t.language,
          codec: t.codec,
          selected: t.id == current.subtitle.id,
        ),
    ];
  }

  @override
  Future<void> selectTrack(TrackKind kind, String? id) async {
    final all = player.state.tracks;
    switch (kind) {
      case TrackKind.audio:
        await player.setAudioTrack(
          all.audio.where((t) => t.id == id).firstOrNull ?? AudioTrack.auto(),
        );
      case TrackKind.subtitle:
        await player.setSubtitleTrack(
          all.subtitle.where((t) => t.id == id).firstOrNull ??
              SubtitleTrack.no(),
        );
    }
  }

  @override
  Future<void> setPreferredLanguages({
    required List<String> audio,
    required List<String> subtitle,
  }) async {
    final native = player.platform;
    if (native is! NativePlayer) return;
    await native.setProperty('alang', audio.join(','));
    await native.setProperty('slang', subtitle.join(','));
  }

  @override
  Future<StreamStats> stats() async {
    final native = player.platform;
    Future<String?> prop(String name) async {
      if (native is! NativePlayer) return null;
      try {
        final v = await native.getProperty(name);
        return v.isEmpty ? null : v;
      } on Object {
        return null; // proprietà non disponibile per questo flusso
      }
    }

    final s = player.state;
    return StreamStats(
      width: s.videoParams.w ?? s.width,
      height: s.videoParams.h ?? s.height,
      fps: double.tryParse(await prop('estimated-vf-fps') ?? ''),
      videoCodec: await prop('video-codec'),
      audioCodec: await prop('audio-codec-name'),
      audioChannels: s.audioParams.channelCount,
      videoBitrate: double.tryParse(await prop('video-bitrate') ?? ''),
      audioBitrate:
          s.audioBitrate ?? double.tryParse(await prop('audio-bitrate') ?? ''),
      buffer: s.buffer > s.position ? s.buffer - s.position : null,
      hwdec: await prop('hwdec-current'),
    );
  }

  @override
  Future<void> dispose() => player.dispose();
}
