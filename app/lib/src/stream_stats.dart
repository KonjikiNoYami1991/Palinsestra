// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Statistiche del flusso in riproduzione, per il riquadro di diagnosi.
/// Ogni campo può mancare: dipende dal flusso e dal sistema.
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
  });

  /// Canali mandati alle casse (`null` = non si sa).
  final int? audioOutput;

  /// Audio mandato compresso al sintoamplificatore.
  final bool passthrough;

  /// Le casse in più sono riempite dall'app.
  final bool upmixed;

  final int? width;
  final int? height;
  final double? fps;
  final String? videoCodec;
  final String? audioCodec;
  final int? audioChannels;

  /// Bit al secondo.
  final double? videoBitrate;
  final double? audioBitrate;

  /// Quanto flusso è già scaricato davanti alla riproduzione.
  final Duration? buffer;

  /// Decoder hardware in uso (`null` o `no` = software).
  final String? hwdec;

  /// Modulo DRM in uso (solo canali protetti).
  final String? drm;

  bool get hardware => hwdec != null && hwdec != 'no' && hwdec!.isNotEmpty;

  /// Righe "etichetta: valore" da mostrare (solo i dati presenti).
  List<(String, String)> describe() => [
    if (width != null && height != null)
      ('Risoluzione', '$width×$height${_quality(height!)}'),
    if (fps != null && fps! > 0)
      ('Fotogrammi', '${fps!.toStringAsFixed(2)} fps'),
    if (videoCodec != null) ('Video', videoCodec!),
    if (audioCodec != null)
      (
        'Audio',
        audioChannels == null
            ? audioCodec!
            : '$audioCodec, ${speakers(audioChannels!)}',
      ),
    if (passthrough)
      ('Uscita audio', 'compressa, al sintoamplificatore')
    else if (audioOutput case final out?)
      (
        'Uscita audio',
        '${speakers(out)}${upmixed
            ? ' (upmix)'
            : audioChannels != null && out < audioChannels!
            ? ' (downmix)'
            : ''}',
      ),
    if (videoBitrate != null && videoBitrate! > 0)
      ('Bitrate video', formatBitrate(videoBitrate!)),
    if (audioBitrate != null && audioBitrate! > 0)
      ('Bitrate audio', formatBitrate(audioBitrate!)),
    if (buffer != null)
      ('Buffer', '${(buffer!.inMilliseconds / 1000).toStringAsFixed(1)} s'),
    if (drm case final d?)
      ('Protezione', d)
    else
      ('Decodifica', hardware ? 'hardware ($hwdec)' : 'software'),
  ];

  /// Nome comune di un numero di canali audio.
  static String speakers(int n) => switch (n) {
    1 => 'mono',
    2 => 'stereo',
    6 => '5.1',
    8 => '7.1',
    _ => '$n canali',
  };

  /// Etichetta breve della risoluzione (`null` = non si sa).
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
