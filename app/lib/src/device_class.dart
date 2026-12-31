// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart' show appFlavor;

/// True in the APK for old devices (Android 8 and 9, Fire OS 7): little memory
/// and slow processors. The two versions are in `android/app/build.gradle.kts`;
/// elsewhere it is always false.
const bool legacyAndroid = appFlavor == 'legacy';

/// mpv hardware decoding. On Android `auto-safe` copies every frame into
/// memory: on old devices the direct way is tried first (from Android 8), then
/// the copy, and failing that mpv decodes in software.
String hardwareDecoder({bool legacy = legacyAndroid}) =>
    legacy ? 'mediacodec,mediacodec-copy' : 'auto-safe';

/// Default memory for pausing live TV, in MB: old boxes have 1 or 2 GB in
/// total.
const int defaultTimeshiftMb = legacyAndroid ? 128 : 512;

/// True on TVs, boxes and sticks (Android TV, Google TV, Fire TV): the system
/// says so at startup. It only decides the "Automatic" value of the TV
/// interface: boxes that pass themselves off as tablets are fixed from
/// Settings.
bool isTvDevice = false;
