#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Formato + analisi + test con output minimo: in caso di successo stampa una
# riga per pacchetto, in caso di errore solo i dettagli utili.
# Uso: tools/check.sh [nome_pacchetto ... | app | server | sidecar | vpn | tv]
#      (default: tutti i pacchetti; app, server, sidecar, vpn e tv solo se nominati)
# L'app Flutter (app/) usa flutter analyze/test: serve Flutter (tools/bootstrap.sh --flutter).
# Il sidecar Python (sidecar/wltv_resolver) usa ruff (se installato) e unittest.
# L'app per le TV (tv/, JavaScript) usa Node: controllo della sintassi e test del servizio interno.
# Il programma della VPN (vpn/, in Go) usa gofmt, go vet e go test.
# Con CI=true la formattazione non viene corretta: un file non formattato fa fallire il controllo.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ $# -gt 0 ]; then pkgs=("$@"); else
  pkgs=(); for p in "$ROOT"/packages/*/pubspec.yaml; do [ -f "$p" ] && pkgs+=("$(basename "$(dirname "$p")")"); done
fi
# Dart serve solo se c'è almeno un pacchetto Dart o l'app.
for name in "${pkgs[@]}"; do
  if [ "$name" != sidecar ] && [ "$name" != vpn ] && [ "$name" != tv ]; then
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
        if [ "${CI:-}" = "true" ]; then echo "✗ sidecar: formato"; ruff format --check . 2>&1 | head -20; fail=1; continue; fi
        ruff format . >/dev/null; echo "• sidecar: formattazione corretta automaticamente"
      fi
      if ! out="$(ruff check . 2>&1)"; then echo "✗ sidecar: ruff"; echo "$out" | head -40; fail=1; continue; fi
    else
      echo "• sidecar: ruff mancante, salto formato e analisi (pip install ruff)"
    fi
    if ! out="$(python3 -m unittest discover -s tests -t . 2>&1)"; then
      echo "✗ sidecar: test"; echo "$out" | tail -60; fail=1; continue
    fi
    echo "✓ sidecar: $(echo "$out" | grep -E '^Ran ' )"
    continue
  fi
  if [ "$name" = vpn ]; then
    command -v go >/dev/null 2>&1 || { echo "✗ vpn: Go mancante (https://go.dev/dl/)"; fail=1; continue; }
    cd "$ROOT/vpn" || { fail=1; continue; }
    if [ -n "$(gofmt -l .)" ]; then
      if [ "${CI:-}" = "true" ]; then echo "✗ vpn: formato"; gofmt -l .; fail=1; continue; fi
      gofmt -w .; echo "• vpn: formattazione corretta automaticamente"
    fi
    if ! out="$(go vet ./... 2>&1 && go vet -tags noinstaller . 2>&1)"; then echo "✗ vpn: vet"; echo "$out" | head -20; fail=1; continue; fi
    if ! out="$(go test ./... 2>&1)"; then echo "✗ vpn: test"; echo "$out" | head -60; fail=1; continue; fi
    echo "✓ vpn: $(echo "$out" | grep '^ok' | head -1)"
    continue
  fi
  if [ "$name" = tv ]; then
    command -v node >/dev/null 2>&1 || { echo "✗ tv: Node.js mancante (https://nodejs.org/)"; fail=1; continue; }
    cd "$ROOT/tv" || { fail=1; continue; }
    bad=0
    for f in ui/*.js remote/*.js webos/*.js webos/app/*.js webos/service/*.js webos/test/*.js; do
      if ! out="$(node --check "$f" 2>&1)"; then echo "✗ tv: $f"; echo "$out" | head -8; bad=1; fi
    done
    [ $bad = 0 ] || { fail=1; continue; }
    if ! out="$(node webos/test/service.test.js 2>&1)"; then echo "✗ tv: test"; echo "$out" | head -40; fail=1; continue; fi
    echo "✓ tv: $(echo "$out" | tail -1)"
    continue
  fi
  if [ "$name" = app ]; then
    d="$ROOT/app"; tool=flutter
    command -v flutter >/dev/null 2>&1 || { echo "✗ app: Flutter mancante (tools/bootstrap.sh --flutter)"; fail=1; continue; }
  elif [ "$name" = server ]; then
    d="$ROOT/server"; tool=dart
  else
    d="$ROOT/packages/$name"; tool=dart
  fi
  cd "$d" || { echo "✗ $name: pacchetto inesistente"; fail=1; continue; }
  dirs=(lib test); [ -d bin ] && dirs+=(bin)
  [ -f .dart_tool/package_config.json ] || $tool pub get >/dev/null 2>&1
  if ! dart format --output=none --set-exit-if-changed "${dirs[@]}" >/dev/null 2>&1; then
    # In CI (CI=true, impostata da GitHub Actions) un file non formattato è un errore.
    if [ "${CI:-}" = "true" ]; then
      echo "✗ $name: formato"; dart format --output=none "${dirs[@]}" 2>&1 | grep "^Changed" | head -20
      fail=1; continue
    fi
    dart format "${dirs[@]}" >/dev/null; echo "• $name: formattazione corretta automaticamente"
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
