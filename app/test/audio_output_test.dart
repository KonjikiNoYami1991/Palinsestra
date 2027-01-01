// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:palinsestra/src/audio_output.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/stream_stats.dart';

import 'helpers.dart';

void main() {
  test('it fills up only when there are more speakers than channels', () {
    expect(upmixFilter(2, 6), startsWith('pan=5.1|FL=c0|FR=c1|FC='));
    expect(upmixFilter(2, 8), startsWith('pan=7.1|'));
    expect(upmixFilter(1, 6), contains('FC=c0'));
    expect(upmixFilter(6, 8), contains('LFE=c3'));
    expect(upmixFilter(2, 2), isNull);
    expect(upmixFilter(6, 2), isNull, reason: 'mpv does the downmix');
    expect(upmixFilter(2, 1), isNull);
    expect(upmixFilter(3, 5), isNull);
  });

  test('a tile uses fewer resources, and never compressed audio', () async {
    final s = AppSettings(
      audioOutput: AudioOutput.surround51,
      audioPassthrough: true,
      timeshiftMb: 1024,
    );
    final e = FakeEngine();
    await s.applyTo(e);
    expect(e.audioOutput, (AudioOutput.surround51, true));
    expect((e.qualityLimit, e.timeshift), (null, 1024));
    await s.applyTo(e, small: true);
    expect(e.audioOutput, (AudioOutput.surround51, false));
    expect((e.qualityLimit, e.timeshift), (0, AppSettings.smallTimeshiftMb));
    expect(AppSettings.fromJson(s.toJson()).audioOutput, s.audioOutput);
  });

  test('the info says what comes in and what goes out', () {
    String? out(StreamStats s) =>
        {for (final (a, b) in s.describe()) a: b}['Uscita audio'];
    expect(
      out(
        const StreamStats(audioCodec: 'ac3', audioChannels: 6, audioOutput: 2),
      ),
      'stereo (downmix)',
    );
    expect(
      out(
        const StreamStats(
          audioCodec: 'aac',
          audioChannels: 2,
          audioOutput: 6,
          upmixed: true,
        ),
      ),
      '5.1 (upmix)',
    );
    expect(out(const StreamStats(passthrough: true)), startsWith('compressa'));
  });
}
