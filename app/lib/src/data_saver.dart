// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:storage_core/language.dart';

import 'tracks.dart';

/// Data saving, for slow or metered lines: how good the picture may be at most,
/// in lines. 0 = the lightest quality, `null` = off.
abstract final class DataSaver {
  static const choices = [720, 480, 0];

  /// What it starts from when it is switched on.
  static const initial = 480;

  static String get title => tr('Data saving', 'Risparmio dati');

  static String name(int max) => max == 0
      ? tr('The lightest quality', 'La qualità più leggera')
      : tr('Up to ${max}p', 'Fino a ${max}p');

  /// What it does on a stream with [qualities] qualities (`null` = unknown).
  static String effect(int max, int? qualities) => qualities == 1
      ? tr(
          'no effect: this channel has only one quality',
          'nessun effetto: questo canale ha una sola qualità',
        )
      : name(max).toLowerCase();

  /// Bandwidth to start from, as mpv's `hls-bitrate` wants it: mpv takes the
  /// best quality below it, before knowing how many lines each one has.
  static String rate(int? max) => switch (max) {
    null => 'max',
    0 => 'min',
    >= 720 => '3500000',
    _ => '1500000',
  };

  /// The quality to watch among [video]: the best one within [max] or else the
  /// lightest; `null` if there is no way to tell.
  static MediaTrack? pick(List<MediaTrack> video, int? max) {
    final known = video.where((t) => t.height != null).toList();
    final all = [...known.isEmpty ? video : known]
      ..sort((a, b) {
        final lines = (a.height ?? 0) - (b.height ?? 0);
        return lines != 0 ? lines : (a.bitrate ?? 0) - (b.bitrate ?? 0);
      });
    if (all.isEmpty) return null;
    if (max == null) return all.last;
    if (max == 0) return all.first;
    if (known.isEmpty) return null;
    return all.where((t) => t.height! <= max).lastOrNull ?? all.first;
  }
}
