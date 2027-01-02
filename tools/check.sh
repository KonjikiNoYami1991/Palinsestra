#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Format + analysis + tests with minimal output: on success it prints one
# line per package, on error only the useful details.
# Usage: tools/check.sh [package_name ... | app | server | sidecar | vpn | tv | install]
#      (default: all the packages; app, server, sidecar, vpn, tv and install only if named)
# The Flutter app (app/) uses flutter analyze/test: it needs Flutter (tools/bootstrap.sh --flutter).
# The Python sidecar (sidecar/wltv_resolver) uses ruff (if installed) and unittest.
# The TV app (tv/, JavaScript) uses Node: syntax check and tests of the internal service. The VPN
# program (vpn/, in Go) uses gofmt, go vet and go test.
# With CI=true the formatting is not corrected: an unformatted file makes the check fail.
set -uo pipefail
# The tests look for the Italian texts, whatever the language of the computer
# (those of the English ones set the language by themselves).
export PALINSESTRA_LANG=it
# The tests do not download the real WorldLiveTV guide.
export PALINSESTRA_WLTV_GUIDE=no PALINSESTRA_LOGOS=no
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ $# -gt 0 ]; then pkgs=("$@"); else
  pkgs=(); for p in "$ROOT"/packages/*/pubspec.yaml; do [ -f "$p" ] && pkgs+=("$(basename "$(dirname "$p")")"); done
fi
# Dart is only needed if there is at least one Dart package or the app.
for name in "${pkgs[@]}"; do
  if [ "$name" != sidecar ] && [ "$name" != vpn ] && [ "$name" != tv ] && [ "$name" != install ]; then
    command -v dart >/dev/null 2>&1 || "$ROOT/tools/bootstrap.sh" >/dev/null
    break
  fi
done
fail=0
for name in "${pkgs[@]}"; do
  if [ "$name" = sidecar ]; then
    cd "$ROOT/sidecar/wltv_resolver" || { fail=1; continue; }
    if command -v ruff >/dev/null 2>&1; then
      if ! ruff format --check . >/dev/null 2>&1; then
        if [ "${CI:-}" = "true" ]; then echo "✗ sidecar: format"; ruff format --check . 2>&1 | head -20; fail=1; continue; fi
        ruff format . >/dev/null; echo "• sidecar: formatting fixed automatically"
      fi
      if ! out="$(ruff check . 2>&1)"; then echo "✗ sidecar: ruff"; echo "$out" | head -40; fail=1; continue; fi
    else
      echo "• sidecar: ruff is missing, skipping format and analysis (pip install ruff)"
    fi
    if ! out="$(python3 -m unittest discover -s tests -t . 2>&1)"; then
      echo "✗ sidecar: test"; echo "$out" | tail -60; fail=1; continue
    fi
    echo "✓ sidecar: $(echo "$out" | grep -E '^Ran ' )"
    continue
  fi
  if [ "$name" = vpn ]; then
    command -v go >/dev/null 2>&1 || { echo "✗ vpn: Go is missing (https://go.dev/dl/)"; fail=1; continue; }
    cd "$ROOT/vpn" || { fail=1; continue; }
    if [ -n "$(gofmt -l .)" ]; then
      if [ "${CI:-}" = "true" ]; then echo "✗ vpn: format"; gofmt -l .; fail=1; continue; fi
      gofmt -w .; echo "• vpn: formatting fixed automatically"
    fi
    if ! out="$(go vet ./... 2>&1 && go vet -tags noinstaller . 2>&1)"; then echo "✗ vpn: vet"; echo "$out" | head -20; fail=1; continue; fi
    if ! out="$(go test ./... 2>&1)"; then echo "✗ vpn: test"; echo "$out" | head -60; fail=1; continue; fi
    echo "✓ vpn: $(echo "$out" | grep '^ok' | head -1)"
    continue
  fi
  if [ "$name" = tv ]; then
    command -v node >/dev/null 2>&1 || { echo "✗ tv: Node.js is missing (https://nodejs.org/)"; fail=1; continue; }
    cd "$ROOT/tv" || { fail=1; continue; }
    bad=0
    for f in ui/*.js remote/*.js webos/*.js webos/app/*.js webos/service/*.js webos/test/*.js; do
      if ! out="$(node --check "$f" 2>&1)"; then echo "✗ tv: $f"; echo "$out" | head -8; bad=1; fi
    done
    [ $bad = 0 ] || { fail=1; continue; }
    if ! out="$(node webos/test/service.test.js 2>&1)"; then echo "✗ tv: test"; echo "$out" | head -40; fail=1; continue; fi
    if node -e "require('playwright')" 2>/dev/null; then
      if ! page="$(node "$ROOT/tools/test_tv.js" 2>&1)"; then echo "✗ tv: interface"; echo "$page" | head -40; fail=1; continue; fi
    else
      echo "• tv: Playwright is missing, skipping the tests of the interface (npm install -g playwright)"
    fi
    echo "✓ tv: $(echo "$out" | tail -1)"
    continue
  fi
  if [ "$name" = install ]; then
    bad=0
    for f in "$ROOT"/install/*.sh; do
      if ! out="$(bash -n "$f" 2>&1)"; then echo "✗ install: ${f##*/}"; echo "$out" | head -5; bad=1; fi
    done
    # Read from the network by Windows PowerShell 5.1, which would spoil anything else.
    if LC_ALL=C grep -nP '[^\x00-\x7F]' "$ROOT/install/get.ps1"; then echo "✗ install: get.ps1 must be ASCII only"; bad=1; fi
    [ $bad = 0 ] || { fail=1; continue; }
    if ! out="$("$ROOT/tools/test_install.sh" 2>&1)"; then echo "✗ install: test"; echo "$out" | head -80; fail=1; continue; fi
    echo "✓ install: $(echo "$out" | tail -1)"
    continue
  fi
  if [ "$name" = app ]; then
    d="$ROOT/app"; tool=flutter
    command -v flutter >/dev/null 2>&1 || { echo "✗ app: Flutter is missing (tools/bootstrap.sh --flutter)"; fail=1; continue; }
  elif [ "$name" = server ]; then
    d="$ROOT/server"; tool=dart
  else
    d="$ROOT/packages/$name"; tool=dart
  fi
  cd "$d" || { echo "✗ $name: no such package"; fail=1; continue; }
  dirs=(lib test); [ -d bin ] && dirs+=(bin)
  [ -f .dart_tool/package_config.json ] || $tool pub get >/dev/null 2>&1
  if ! dart format --output=none --set-exit-if-changed "${dirs[@]}" >/dev/null 2>&1; then
    # In CI (CI=true, set by GitHub Actions) an unformatted file is an error.
    if [ "${CI:-}" = "true" ]; then
      echo "✗ $name: format"; dart format --output=none "${dirs[@]}" 2>&1 | grep "^Changed" | head -20
      fail=1; continue
    fi
    dart format "${dirs[@]}" >/dev/null; echo "• $name: formatting fixed automatically"
  fi
  if ! out="$($tool analyze --fatal-infos 2>&1)"; then
    echo "✗ $name: analyze"; echo "$out" | grep -E '^\s*(error|warning|info)' | head -20; fail=1; continue
  fi
  if ! out="$($tool test -r failures-only 2>&1)"; then
    echo "✗ $name: test"; echo "$out" | head -60; fail=1; continue
  fi
  echo "✓ $name: $(echo "$out" | tail -1)"
done
exit $fail
