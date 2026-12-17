#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Formato + analisi + test con output minimo: in caso di successo stampa una
# riga per pacchetto, in caso di errore solo i dettagli utili.
# Uso: tools/check.sh [nome_pacchetto ...]   (default: tutti)
# Con CI=true la formattazione non viene corretta: un file non formattato fa fallire il controllo.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
command -v dart >/dev/null 2>&1 || "$ROOT/tools/bootstrap.sh" >/dev/null
if [ $# -gt 0 ]; then pkgs=("$@"); else
  pkgs=(); for p in "$ROOT"/packages/*/pubspec.yaml; do [ -f "$p" ] && pkgs+=("$(basename "$(dirname "$p")")"); done
fi
fail=0
for name in "${pkgs[@]}"; do
  d="$ROOT/packages/$name"
  cd "$d" || { echo "✗ $name: pacchetto inesistente"; fail=1; continue; }
  [ -f .dart_tool/package_config.json ] || dart pub get >/dev/null
  if ! dart format --output=none --set-exit-if-changed lib test >/dev/null 2>&1; then
    # In CI (CI=true, impostata da GitHub Actions) un file non formattato è un errore.
    if [ "${CI:-}" = "true" ]; then
      echo "✗ $name: formato"; dart format --output=none lib test 2>&1 | grep "^Changed" | head -20
      fail=1; continue
    fi
    dart format lib test >/dev/null; echo "• $name: formattazione corretta automaticamente"
  fi
  if ! out="$(dart analyze --fatal-infos 2>&1)"; then
    echo "✗ $name: analyze"; echo "$out" | grep -E '^\s*(error|warning|info)' | head -20; fail=1; continue
  fi
  if ! out="$(dart test -r failures-only 2>&1)"; then
    echo "✗ $name: test"; echo "$out" | head -60; fail=1; continue
  fi
  echo "✓ $name: $(echo "$out" | tail -1)"
done
exit $fail
