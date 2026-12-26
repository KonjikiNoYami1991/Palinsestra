// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io' show Platform;

/// Su quante casse far uscire l'audio.
enum AudioOutput {
  auto('Automatico', null, null),
  original("Come l'originale", null, null),
  mono('Mono', 'mono', 1),
  stereo('Stereo', 'stereo', 2),
  surround51('Surround 5.1', '5.1', 6),
  surround71('Surround 7.1', '7.1', 8);

  const AudioOutput(this.label, this.layout, this.channels);

  final String label;

  /// Disposizione imposta a mpv (`null` = quella del sistema).
  final String? layout;
  final int? channels;

  /// Valore di `audio-channels`. `auto-safe` è la disposizione preferita dal
  /// sistema: se il canale ne ha di più, mpv li riduce.
  String get mpvChannels => layout ?? 'auto-safe';

  /// Le casse in più si riempiono.
  bool get upmixes => this != original;
}

/// Filtro `pan` che porta un audio di [source] canali su [output] casse
/// (`null` = niente da riempire: pensa a tutto mpv, compresa la riduzione).
///
/// È una matrice passiva: voci al centro, davanti com'era, dietro la
/// differenza tra i due lati, cioè l'ambiente e non i dialoghi. Al subwoofer
/// non si manda nulla: senza un passa basso riceverebbe anche le voci.
String? upmixFilter(int source, int output) {
  if (source < 1 || output <= source) return null;
  const left = '0.6*c0-0.4*c1', right = '0.6*c1-0.4*c0';
  return switch ((source, output)) {
    (1, 6) => 'pan=5.1|FL=0.5*c0|FR=0.5*c0|FC=c0',
    (1, 8) => 'pan=7.1|FL=0.5*c0|FR=0.5*c0|FC=c0',
    (2, 4) => 'pan=quad|FL=c0|FR=c1|BL=$left|BR=$right',
    (2, 6) => 'pan=5.1|FL=c0|FR=c1|FC=0.35*c0+0.35*c1|BL=$left|BR=$right',
    (2, 8) =>
      'pan=7.1|FL=c0|FR=c1|FC=0.35*c0+0.35*c1|'
          'BL=$left|BR=$right|SL=$left|SR=$right',
    (6, 8) =>
      'pan=7.1|FL=c0|FR=c1|FC=c2|LFE=c3|'
          'BL=0.7*c4|BR=0.7*c5|SL=0.7*c4|SR=0.7*c5',
    _ => null,
  };
}

/// Le libmpv per computer hanno tutto: volume livellato, casse in più da
/// riempire, Dolby e DTS compressi. Quelle per telefoni e TV no, e lì i comandi
/// non si mostrano.
final fullAudio = Platform.isWindows || Platform.isLinux || Platform.isMacOS;

/// Codec che si possono mandare compressi al sintoamplificatore. Fuori TrueHD
/// e DTS-HD: vogliono HDMI, e in TV non si usano.
const passthroughCodecs = 'ac3,eac3,dts';
