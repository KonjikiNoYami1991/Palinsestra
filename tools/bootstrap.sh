#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Installa il Dart SDK (se manca) e scarica le dipendenze dei pacchetti.
# Idempotente: se tutto è già pronto non scarica nulla.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK=/opt/dart-sdk
if ! command -v dart >/dev/null 2>&1; then
  if [ ! -x "$SDK/bin/dart" ]; then
    echo "Scarico il Dart SDK..."
    tmp="$(mktemp -d)"
    curl -sSfL --retry 3 -o "$tmp/dart.zip" \
      https://storage.googleapis.com/dart-archive/channels/stable/release/latest/sdk/dartsdk-linux-x64-release.zip
    unzip -q -o "$tmp/dart.zip" -d /opt
    rm -rf "$tmp"
  fi
  ln -sf "$SDK/bin/dart" /usr/local/bin/dart
fi
for p in "$ROOT"/packages/*/pubspec.yaml; do
  [ -f "$p" ] || continue
  d="$(dirname "$p")"
  [ -f "$d/.dart_tool/package_config.json" ] || (cd "$d" && dart pub get >/dev/null)
done
echo "bootstrap ok: $(dart --version 2>&1)"
