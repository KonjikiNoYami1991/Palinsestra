#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
# Compiles the two Android APKs in app/build/apk/:
#   standard  Android 10 or later
#   legacy    from Android 8.0 (Fire OS 7 too), for old devices
# Each works on both 32-bit and 64-bit ARM processors.
# Usage: tools/android.sh [standard|legacy]   (default: both)
# It needs Flutter and the Android tools (ANDROID_HOME, accepted licences).
# Signature: PALINSESTRA_ANDROID_KEY=/path/key.properties (see app/android/app/build.gradle.kts);
# without it, this computer's debug key is used.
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

# VPN component. With cgo, because names are looked up the way Android does it (in pure Go it would
# look for /etc/resolv.conf, which is not there). 16 KB pages: new devices want them.
build_vpn() {
  local ndk out
  rm -rf build/vpn
  command -v go >/dev/null 2>&1 || { echo "! Go mancante: APK senza VPN" >&2; return 0; }
  # The same version as the app (`ndkVersion`), if it is there; otherwise the most recent.
  ndk="$(ls -d "$ANDROID_HOME"/ndk/28.* 2>/dev/null | sort -V | tail -1)"
  [ -n "$ndk" ] || ndk="$(ls -d "$ANDROID_HOME"/ndk/* 2>/dev/null | sort -V | tail -1)"
  [ -n "$ndk" ] || { echo "! NDK mancante: APK senza VPN" >&2; return 0; }
  ndk="$(ls -d "$ndk"/toolchains/llvm/prebuilt/*/bin)"
  for abi in armeabi-v7a:arm:armv7a-linux-androideabi26 arm64-v8a:arm64:aarch64-linux-android26; do
    IFS=: read -r abi goarch target <<<"$abi"
    out="$PWD/build/vpn/jniLibs/$abi/libpalinsestra_vpn.so"
    mkdir -p "$(dirname "$out")"
    (cd "$ROOT/vpn" && env CC="$ndk/$target-clang" GOOS=android GOARCH="$goarch" GOARM=7 CGO_ENABLED=1 \
      GOWORK=off GOFLAGS=-mod=readonly go build -trimpath \
      -ldflags '-s -w -extldflags=-Wl,-z,max-page-size=16384' -o "$out" .)
  done
  echo "✓ componente della VPN (arm 32 e 64 bit)"
}
# WorldLiveTV component: its Python code goes where Chaquopy looks for it (see
# app/android/app/build.gradle.kts). The add-on is not there: it is downloaded at first use.
copy_wltv() {
  rm -rf build/wltv
  mkdir -p build/wltv/python
  cp -R "$ROOT/sidecar/wltv_resolver/wltv_resolver" build/wltv/python/
  find build/wltv -name __pycache__ -prune -exec rm -rf {} +
  command -v python3.11 >/dev/null 2>&1 ||
    { echo "✗ Python 3.11 mancante: serve a compilare la parte Python dell'app (apt install python3.11)" >&2; exit 1; }
  echo "✓ componente WorldLiveTV"
}
[ -n "${ANDROID_HOME:-}" ] || { echo "✗ ANDROID_HOME non impostata" >&2; exit 1; }
build_vpn
copy_wltv
for flavor in "$@"; do
  flutter build apk --release --flavor "$flavor" --target-platform android-arm,android-arm64
  cp "build/app/outputs/flutter-apk/app-$flavor-release.apk" "build/apk/palinsestra-$flavor.apk"
  echo "✓ app/build/apk/palinsestra-$flavor.apk"
done
