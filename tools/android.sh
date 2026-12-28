#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
# Compila i due APK Android in app/build/apk/:
#   standard  Android 10 o più recente
#   legacy    da Android 8.0 (anche Fire OS 7), per i dispositivi vecchi
# Ognuno vale per i processori ARM a 32 e a 64 bit.
# Uso: tools/android.sh [standard|legacy]   (default: tutti e due)
# Servono Flutter e gli strumenti di Android (ANDROID_HOME, licenze accettate).
# Firma: PALINSESTRA_ANDROID_KEY=/percorso/key.properties (vedi app/android/app/build.gradle.kts);
# senza, vale la chiave di prova di questo computer.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
[ $# -gt 0 ] || set -- standard legacy
for flavor in "$@"; do
  case "$flavor" in standard | legacy) ;; *) echo "✗ versione sconosciuta: $flavor (standard, legacy)" >&2; exit 2 ;; esac
done
command -v flutter >/dev/null 2>&1 || { echo "✗ Flutter mancante (tools/bootstrap.sh --flutter)" >&2; exit 1; }
if [ -n "${PALINSESTRA_ANDROID_KEY:-}" ]; then
  [ -f "$PALINSESTRA_ANDROID_KEY" ] || { echo "✗ chiave di firma non trovata: $PALINSESTRA_ANDROID_KEY" >&2; exit 1; }
  PALINSESTRA_ANDROID_KEY="$(realpath "$PALINSESTRA_ANDROID_KEY")"
  export PALINSESTRA_ANDROID_KEY
else
  echo "! firma con la chiave di prova di questo computer (PALINSESTRA_ANDROID_KEY non impostata)"
fi
"$ROOT/tools/deps.sh" install android
cd "$ROOT/app"
flutter pub get --enforce-lockfile >/dev/null
mkdir -p build/apk
for flavor in "$@"; do
  flutter build apk --release --flavor "$flavor" --target-platform android-arm,android-arm64
  cp "build/app/outputs/flutter-apk/app-$flavor-release.apk" "build/apk/palinsestra-$flavor.apk"
  echo "✓ app/build/apk/palinsestra-$flavor.apk"
done
