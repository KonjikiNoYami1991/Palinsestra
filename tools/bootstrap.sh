#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Installs the Dart SDK (if missing) and downloads the packages' dependencies. Idempotent: if
# everything is already there it downloads nothing.
# With --flutter it also installs Flutter (in /opt/flutter, ~1.5 GB) for the desktop app.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK=/opt/dart-sdk
if ! command -v dart >/dev/null 2>&1; then
  if [ ! -x "$SDK/bin/dart" ]; then
    echo "Downloading the Dart SDK..."
    tmp="$(mktemp -d)"
    curl -sSfL --retry 3 -o "$tmp/dart.zip" \
      https://storage.googleapis.com/dart-archive/channels/stable/release/latest/sdk/dartsdk-linux-x64-release.zip
    unzip -q "$tmp/dart.zip" -d "$tmp"
    # Whole, or not at all: half an SDK left by an interruption would be taken as good by the next run.
    rm -rf "$SDK"
    mv "$tmp/dart-sdk" "$SDK"
    rm -rf "$tmp"
  fi
  ln -sf "$SDK/bin/dart" /usr/local/bin/dart
fi
if [ "${1:-}" = "--flutter" ] && ! command -v flutter >/dev/null 2>&1; then
  FLUTTER_VERSION=3.50.4   # Dart 3.14, like the packages
  if [ ! -x /opt/flutter/bin/flutter ]; then
    echo "Downloading Flutter $FLUTTER_VERSION..."
    rm -rf /opt/flutter.new
    mkdir /opt/flutter.new
    curl -sSfL --retry 3 \
      "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
      | tar -xJ -C /opt/flutter.new
    rm -rf /opt/flutter
    mv /opt/flutter.new/flutter /opt/flutter
    rmdir /opt/flutter.new
    git config --global --add safe.directory /opt/flutter
  fi
  ln -sf /opt/flutter/bin/flutter /usr/local/bin/flutter
  flutter --disable-analytics >/dev/null 2>&1 || true
fi
if command -v flutter >/dev/null 2>&1 && [ ! -f "$ROOT/app/.dart_tool/package_config.json" ]; then
  (cd "$ROOT/app" && flutter pub get >/dev/null 2>&1)
fi
for p in "$ROOT"/packages/*/pubspec.yaml; do
  [ -f "$p" ] || continue
  d="$(dirname "$p")"
  [ -f "$d/.dart_tool/package_config.json" ] || (cd "$d" && dart pub get >/dev/null)
done
echo "bootstrap ok: $(dart --version 2>&1)"
