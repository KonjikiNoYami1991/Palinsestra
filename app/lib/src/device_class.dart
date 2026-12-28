// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart' show appFlavor;

/// Vero nell'APK per i dispositivi vecchi (Android 8 e 9, Fire OS 7): poca
/// memoria e processori lenti. Le due versioni sono in
/// `android/app/build.gradle.kts`; altrove è sempre falso.
const bool legacyAndroid = appFlavor == 'legacy';

/// Decodifica hardware di mpv. Su Android `auto-safe` copia ogni fotogramma
/// in memoria: sui dispositivi vecchi si prova prima la via diretta (da
/// Android 8), poi la copia, e se no mpv decodifica in software.
String hardwareDecoder({bool legacy = legacyAndroid}) =>
    legacy ? 'mediacodec,mediacodec-copy' : 'auto-safe';

/// Memoria predefinita per la pausa della diretta, in MB: i box vecchi ne
/// hanno in tutto 1 o 2 GB.
const int defaultTimeshiftMb = legacyAndroid ? 128 : 512;

/// Vero su TV, box e chiavette (Android TV, Google TV, Fire TV): lo dice il
/// sistema all'avvio. Decide solo il valore «Automatica» dell'interfaccia per
/// la TV: i box che si spacciano per tablet si sistemano dalle Impostazioni.
bool isTvDevice = false;
