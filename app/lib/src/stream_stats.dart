// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:storage_core/language.dart';

import 'data_saver.dart';

/// Statistics of the stream being played, for the diagnostics panel. Any field
/// can be missing: it depends on the stream and on the system.
class StreamStats {
  const StreamStats({
    this.width,
    this.height,
    this.fps,
    this.videoCodec,
    this.audioCodec,
    this.audioChannels,
    this.videoBitrate,
    this.audioBitrate,
    this.buffer,
    this.hwdec,
    this.drm,
    this.audioOutput,
    this.passthrough = false,
    this.upmixed = false,
    this.videoProfile,
    this.gamma,
    this.pixelFormat,
    this.audioLanguage,
    this.dropped,
    this.container,
    this.limit,
    this.qualities,
  });

  /// Profile declared by the stream (for example `High`).
  final String? videoProfile;

  /// Transfer curve: `pq` and `hlg` are HDR.
  final String? gamma;

  /// Pixel format (for example `yuv420p10`): it tells the bits per colour.
  final String? pixelFormat;
  final String? audioLanguage;

  /// Frames dropped since the channel was opened.
  final int? dropped;

  /// Stream type, as libmpv calls it (`hls`, `mpegts`…).
  final String? container;

  /// Data saving in force (see [DataSaver]), `null` = off.
  final int? limit;

  /// How many picture qualities the stream offers (`null` = unknown).
  final int? qualities;

  static String get missing => tr('not available', 'non disponibile');

  /// Channels sent to the speakers (`null` = unknown).
  final int? audioOutput;

  /// Audio sent compressed to the AV receiver.
  final bool passthrough;

  /// The extra speakers are filled by the app.
  final bool upmixed;

  final int? width;
  final int? height;
  final double? fps;
  final String? videoCodec;
  final String? audioCodec;
  final int? audioChannels;

  /// Bits per second.
  final double? videoBitrate;
  final double? audioBitrate;

  /// How much stream is already downloaded ahead of playback.
  final Duration? buffer;

  /// Hardware decoder in use (`null` or `no` = software).
  final String? hwdec;

  /// DRM module in use (protected channels only).
  final String? drm;

  bool get hardware => hwdec != null && hwdec != 'no' && hwdec!.isNotEmpty;

  String? get _depth => switch (pixelFormat) {
    null => null,
    final f when f.contains('10') => '10 bit',
    final f when f.contains('12') => '12 bit',
    _ => null,
  };

  String get _hdr => switch (gamma) {
    null => missing,
    'pq' => tr(
      'yes, PQ (HDR10 or Dolby Vision)',
      'sì, PQ (HDR10 o Dolby Vision)',
    ),
    'hlg' => tr('yes, HLG', 'sì, HLG'),
    _ => 'no',
  };

  static String _flow(String c) => switch (c) {
    _ when c.contains('hls') || c.contains('applehttp') => 'HLS',
    _ when c.contains('dash') => 'DASH',
    'mpegts' => tr('continuous MPEG-TS', 'MPEG-TS continuo'),
    _ when c.contains('mp4') => 'MP4',
    _ when c.contains('matroska') => 'Matroska',
    _ => c,
  };

  /// "label: value" rows to show, always the same ones: what the player does
  /// not say stays "not available", it is not estimated.
  List<(String, String)> describe() => [
    (
      tr('Resolution', 'Risoluzione'),
      width == null || height == null
          ? missing
          : '$width×$height${_quality(height!)}',
    ),
    (
      tr('Frame rate', 'Fotogrammi'),
      fps == null || fps! <= 0 ? missing : '${fps!.toStringAsFixed(2)} fps',
    ),
    ('Video', videoCodec ?? missing),
    (
      tr('Profile', 'Profilo'),
      switch ([?videoProfile, ?_depth]) {
        [] => missing,
        final parts => parts.join(', '),
      },
    ),
    ('HDR', _hdr),
    (
      'Audio',
      switch ([?audioCodec, if (audioChannels case final n?) speakers(n)]) {
        [] => missing,
        final parts => parts.join(', '),
      },
    ),
    (tr('Audio language', 'Lingua audio'), _language),
    if (passthrough)
      (
        tr('Audio output', 'Uscita audio'),
        tr(
          'compressed, to the AV receiver',
          'compressa, al sintoamplificatore',
        ),
      )
    else if (audioOutput case final out?)
      (
        tr('Audio output', 'Uscita audio'),
        '${speakers(out)}${upmixed
            ? ' (upmix)'
            : audioChannels != null && out < audioChannels!
            ? ' (downmix)'
            : ''}',
      ),
    (tr('Video bitrate', 'Bitrate video'), _rate(videoBitrate)),
    (tr('Audio bitrate', 'Bitrate audio'), _rate(audioBitrate)),
    (
      'Buffer',
      buffer == null
          ? missing
          : '${(buffer!.inMilliseconds / 1000).toStringAsFixed(1)} s',
    ),
    (
      tr('Dropped frames', 'Fotogrammi persi'),
      dropped == null ? missing : '$dropped',
    ),
    (tr('Stream', 'Flusso'), container == null ? missing : _flow(container!)),
    if (limit case final max?)
      (DataSaver.title, DataSaver.effect(max, qualities)),
    if (drm case final d?)
      (tr('Protection', 'Protezione'), d)
    else
      (
        tr('Decoding', 'Decodifica'),
        hardware ? 'hardware ($hwdec)' : 'software',
      ),
  ];

  /// `und` and the like mean that the stream does not say it.
  String get _language => switch (audioLanguage?.toLowerCase()) {
    null || '' || 'und' || 'root' || 'mis' || 'mul' || 'zxx' => missing,
    final l => l,
  };

  static String _rate(double? bps) =>
      bps == null || bps <= 0 ? missing : formatBitrate(bps);

  /// Common name of a number of audio channels.
  static String speakers(int n) => switch (n) {
    1 => 'mono',
    2 => 'stereo',
    6 => '5.1',
    8 => '7.1',
    _ => tr('$n channels', '$n canali'),
  };

  /// Common name of a codec (`h264` → `H.264`).
  static String codec(String c) => switch (c.toLowerCase().split(' ').first) {
    'h264' || 'avc' || 'avc1' => 'H.264',
    'hevc' || 'h265' || 'hvc1' => 'HEVC',
    'mpeg2video' => 'MPEG-2',
    'av1' => 'AV1',
    'vp9' => 'VP9',
    'aac' || 'aac_latm' => 'AAC',
    'ac3' => 'Dolby Digital',
    'eac3' => 'Dolby Digital+',
    'mp2' || 'mp2float' => 'MP2',
    'mp3' || 'mp3float' => 'MP3',
    'opus' => 'Opus',
    final other => other.toUpperCase(),
  };

  /// What one wants to know at a glance, for the channel bar. What is unknown
  /// is left out: everything else is in the technical info.
  List<String> get summary => [
    if (height case final h?)
      [if (width case final w?) '$w×$h', ?qualityLabel].join(' '),
    if (fps case final f? when f > 0)
      tr(
        '${f.toStringAsFixed((f - f.round()).abs() < 0.02 ? 0 : 2)} fps',
        '${f.toStringAsFixed((f - f.round()).abs() < 0.02 ? 0 : 2).replaceAll('.', ',')} fps',
      ),
    [
      if (videoCodec case final c? when c.isNotEmpty) codec(c),
      ?_depth,
    ].join(' '),
    if (gamma == 'pq') 'HDR10' else if (gamma == 'hlg') 'HDR HLG',
    [
      if (audioCodec case final c? when c.isNotEmpty) codec(c),
      if (audioChannels case final n?) speakers(n),
      if (_language case final l when l != missing) l.toUpperCase(),
    ].join(' '),
    if (videoBitrate case final b? when b > 0) formatBitrate(b),
  ].where((x) => x.isNotEmpty).toList();

  /// Short resolution label (`null` = unknown).
  String? get qualityLabel => height == null
      ? null
      : _quality(height!)
            .replaceAll(RegExp(r'[() ]'), '')
            .replaceFirst('FullHD', 'Full HD');

  static String _quality(int h) => switch (h) {
    >= 2160 => ' (4K)',
    >= 1080 => ' (Full HD)',
    >= 720 => ' (HD)',
    _ => ' (SD)',
  };
}

String formatBitrate(double bps) => bps >= 1e6
    ? '${(bps / 1e6).toStringAsFixed(1)} Mbit/s'
    : '${(bps / 1e3).round()} kbit/s';
