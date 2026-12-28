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
    this.videoProfile,
    this.gamma,
    this.pixelFormat,
    this.audioLanguage,
    this.dropped,
    this.container,
  });

  /// Profilo dichiarato dal flusso (per esempio `High`).
  final String? videoProfile;

  /// Curva di luce: `pq` e `hlg` sono HDR.
  final String? gamma;

  /// Formato dei punti (per esempio `yuv420p10`): dice i bit per colore.
  final String? pixelFormat;
  final String? audioLanguage;

  /// Fotogrammi scartati dall'apertura del canale.
  final int? dropped;

  /// Tipo di flusso, come lo chiama libmpv (`hls`, `mpegts`…).
  final String? container;

  static const missing = 'non disponibile';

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

  String? get _depth => switch (pixelFormat) {
    null => null,
    final f when f.contains('10') => '10 bit',
    final f when f.contains('12') => '12 bit',
    _ => null,
  };

  String get _hdr => switch (gamma) {
    null => missing,
    'pq' => 'sì, PQ (HDR10 o Dolby Vision)',
    'hlg' => 'sì, HLG',
    _ => 'no',
  };

  static String _flow(String c) => switch (c) {
    _ when c.contains('hls') || c.contains('applehttp') => 'HLS',
    _ when c.contains('dash') => 'DASH',
    'mpegts' => 'MPEG-TS continuo',
    _ when c.contains('mp4') => 'MP4',
    _ when c.contains('matroska') => 'Matroska',
    _ => c,
  };

  /// Righe "etichetta: valore" da mostrare, sempre le stesse: ciò che il
  /// lettore non dice resta «non disponibile», non si stima.
  List<(String, String)> describe() => [
    (
      'Risoluzione',
      width == null || height == null
          ? missing
          : '$width×$height${_quality(height!)}',
    ),
    (
      'Fotogrammi',
      fps == null || fps! <= 0 ? missing : '${fps!.toStringAsFixed(2)} fps',
    ),
    ('Video', videoCodec ?? missing),
    (
      'Profilo',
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
    ('Lingua audio', _language),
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
    ('Bitrate video', _rate(videoBitrate)),
    ('Bitrate audio', _rate(audioBitrate)),
    (
      'Buffer',
      buffer == null
          ? missing
          : '${(buffer!.inMilliseconds / 1000).toStringAsFixed(1)} s',
    ),
    ('Fotogrammi persi', dropped == null ? missing : '$dropped'),
    ('Flusso', container == null ? missing : _flow(container!)),
    if (drm case final d?)
      ('Protezione', d)
    else
      ('Decodifica', hardware ? 'hardware ($hwdec)' : 'software'),
  ];

  /// `und` e simili vogliono dire che il flusso non la dice.
  String get _language => switch (audioLanguage?.toLowerCase()) {
    null || '' || 'und' || 'root' || 'mis' || 'mul' || 'zxx' => missing,
    final l => l,
  };

  static String _rate(double? bps) =>
      bps == null || bps <= 0 ? missing : formatBitrate(bps);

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
