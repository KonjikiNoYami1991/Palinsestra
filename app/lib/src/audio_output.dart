// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:storage_core/language.dart';

import 'folders.dart';

/// How many speakers the audio is sent to.
enum AudioOutput {
  auto(('Automatic', 'Automatico'), null, null),
  original(('As the original', "Come l'originale"), null, null),
  mono(('Mono', 'Mono'), 'mono', 1),
  stereo(('Stereo', 'Stereo'), 'stereo', 2),
  surround51(('Surround 5.1', 'Surround 5.1'), '5.1', 6),
  surround71(('Surround 7.1', 'Surround 7.1'), '7.1', 8);

  const AudioOutput(this._label, this.layout, this.channels);

  final (String, String) _label;
  String get label => trPair(_label);

  /// Layout forced on mpv (`null` = the system's).
  final String? layout;
  final int? channels;

  /// Value of `audio-channels`. `auto-safe` is the system's preferred layout:
  /// if the channel has more, mpv downmixes them.
  String get mpvChannels => layout ?? 'auto-safe';

  /// The extra speakers get filled.
  bool get upmixes => this != original;
}

/// `pan` filter that spreads audio with [source] channels over [output]
/// speakers (`null` = nothing to fill: mpv handles everything, downmix
/// included).
///
/// It is a passive matrix: voices in the centre, front as it was, and behind
/// the difference between the two sides, that is the ambience and not the
/// dialogue. Nothing goes to the subwoofer: without a low-pass filter it would
/// receive the voices too.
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

/// The desktop libmpv builds have everything: levelled volume, extra speakers
/// to fill, compressed Dolby and DTS. Those for phones and TVs do not, and the
/// controls are not shown there.
bool get fullAudio => !AppFolders.mobile;

/// The same for the deinterlacer: phones and TVs deinterlace by themselves, or
/// not at all.
bool get fullVideo => fullAudio;

/// Codecs that can be sent compressed to the AV receiver. TrueHD and DTS-HD are
/// left out: they need HDMI, and are not used in TV.
const passthroughCodecs = 'ac3,eac3,dts';
