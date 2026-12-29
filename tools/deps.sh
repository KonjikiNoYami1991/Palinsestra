#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Dipendenze native in third_party/ (elenco e hash in third_party/deps.tsv). I sorgenti sono nel repository;
# libmpv e ANGLE, già compilate da altri, si scaricano dai siti di origine e git le ignora.
#
#   tools/deps.sh [verify]            controlla che i file ci siano (quelli da scaricare solo se già qui) e lo sha256
#   tools/deps.sh fetch [piattaforma] riscarica dagli URL originali i file mancanti o alterati
#   tools/deps.sh install <macos|ios|android>
#                                     scarica gli archivi che mancano e li mette dove media_kit li cerca
#                                     (Linux e Windows: lo fanno da soli i CMakeLists)
#
# Piattaforme: all (comuni), linux, windows, macos, ios, android. Compatibile con la bash 3.2 di macOS.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TP="$ROOT/third_party"
MANIFEST="$TP/deps.tsv"
# shellcheck source=install/comune.sh
. "$ROOT/install/comune.sh"

# Versioni dei pacchetti per cui valgono gli archivi inclusi (devono combaciare con app/pubspec.lock).
EXPECTED_LOCK="media_kit_libs_linux=1.2.1 media_kit_libs_windows_video=1.0.11
media_kit_libs_macos_video=1.1.4 media_kit_libs_ios_video=1.1.4 media_kit_libs_android_video=1.3.8"

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# Righe del manifest (senza commenti), filtrate per piattaforma se indicata.
entries() {
  grep -v '^#' "$MANIFEST" | grep -v '^[[:space:]]*$' | while IFS=$'\t' read -r plat file hash url; do
    if [ -z "${1:-}" ] || [ "$1" = "$plat" ]; then printf '%s\t%s\t%s\t%s\n' "$plat" "$file" "$hash" "$url"; fi
  done
}

check_lock() {
  local lock="$ROOT/app/pubspec.lock" ok=0 pair name want got
  [ -f "$lock" ] || return 0
  for pair in $EXPECTED_LOCK; do
    name="${pair%%=*}"; want="${pair#*=}"
    got="$(grep -A6 "^  $name:" "$lock" | sed -n 's/^    version: "\(.*\)"/\1/p' | head -1)"
    if [ -n "$got" ] && [ "$got" != "$want" ]; then
      info "⚠ $name è $got in app/pubspec.lock, gli archivi inclusi sono per $want: aggiornare third_party/" \
        "⚠ $name is $got in app/pubspec.lock, the bundled archives are for $want: update third_party/" >&2
      ok=1
    fi
  done
  return $ok
}

verify() {
  local bad=0 n=0 plat file hash url
  while IFS=$'\t' read -r plat file hash url; do
    n=$((n + 1))
    if [ ! -f "$TP/$file" ]; then
      case "$file" in media_kit/*|libmpv/*) n=$((n - 1)); continue ;; esac
      info "✗ manca third_party/$file" "✗ third_party/$file is missing" >&2; bad=1
    elif [ "$(sha256 "$TP/$file")" != "$hash" ]; then info "✗ sha256 errato: third_party/$file" "✗ wrong sha256: third_party/$file" >&2; bad=1; fi
  done < <(entries "${1:-}")
  check_lock || bad=1
  [ $bad -eq 0 ] && info "✓ deps: $n file verificati" "✓ deps: $n files verified"
  return $bad
}

fetch() {
  local tmp plat file hash url dest inside
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"; trap - RETURN' RETURN
  while IFS=$'\t' read -r plat file hash url; do
    dest="$TP/$file"
    [ -f "$dest" ] && [ "$(sha256 "$dest")" = "$hash" ] && continue
    info "Scarico $file..." "Downloading $file..."
    mkdir -p "$(dirname "$dest")"
    case "$url" in
      *.zip) # archivio ufficiale di SQLite: si estrae il singolo file
        [ -f "$tmp/${url##*/}" ] || curl -sSfL --retry 3 -o "$tmp/${url##*/}" "$url"
        unzip -p "$tmp/${url##*/}" "*/$(basename "$file")" > "$tmp/part" ;;
      *.tgz) # pacchetto npm
        [ -f "$tmp/${url##*/}" ] || curl -sSfL --retry 3 -o "$tmp/${url##*/}" "$url"
        case "$file" in */LICENSE) inside=package/LICENSE ;; *) inside="package/dist/$(basename "$file")" ;; esac
        tar -xzOf "$tmp/${url##*/}" "$inside" > "$tmp/part" ;;
      *.nupkg) # pacchetto NuGet (uno zip): il file a 64 bit, le intestazioni o la licenza
        [ -f "$tmp/${url##*/}" ] || curl -sSfL --retry 3 -o "$tmp/${url##*/}" "$url"
        case "$file" in
          *.dll) inside="build/native/x64/$(basename "$file")" ;;
          *.h) inside="build/native/include/$(basename "$file")" ;;
          *) inside="$(basename "$file")" ;;
        esac
        unzip -p "$tmp/${url##*/}" "$inside" > "$tmp/part" ;;
      *) curl -sSfL --retry 3 -o "$tmp/part" "$url" ;;
    esac
    if [ "$(sha256 "$tmp/part")" != "$hash" ]; then
      info "✗ sha256 errato per $url: file scartato" "✗ wrong sha256 for $url: file discarded" >&2; return 1
    fi
    mv "$tmp/part" "$dest"
  done < <(entries "${1:-}")
  verify "${1:-}"
}

# Cartella di un pacchetto Dart risolto per l'app (da app/.dart_tool/package_config.json).
package_root() {
  local cfg="$ROOT/app/.dart_tool/package_config.json" uri
  [ -f "$cfg" ] || { info "✗ manca $cfg: eseguire prima 'flutter pub get' in app/" "✗ $cfg is missing: run 'flutter pub get' in app/ first" >&2; return 1; }
  uri="$(grep -A2 "\"name\": \"$1\"" "$cfg" | sed -n 's/.*"rootUri": "\(.*\)".*/\1/p' | head -1)"
  case "$uri" in
    file://*) uri="${uri#file://}" ;;
    *) uri="$ROOT/app/.dart_tool/$uri" ;;
  esac
  [ -d "$uri" ] || { info "✗ pacchetto $1 non trovato" "✗ package $1 not found" >&2; return 1; }
  (cd "$uri" && pwd)
}

install_deps() {
  local plat="$1" root plat_file cache stamp hash
  fetch "$plat" >&2
  case "$plat" in
    macos|ios)
      # Il podspec esegue `make`, che salta il download se l'archivio è già nella sua cache.
      # Il nome dev'essere quello che il Makefile si aspetta, anche se la versione scelta è un'altra.
      root="$(package_root "media_kit_libs_${plat}_video")"
      plat_file="$(entries "$plat" | cut -f2 | head -1)"
      cache="$root/$plat/.cache/xcframeworks/libmpv-xcframeworks-v0.6.0-$plat-universal.tar.gz"
      if ! cmp -s "$TP/$plat_file" "$cache"; then
        mkdir -p "$(dirname "$cache")"
        rm -rf "$root/$plat/Frameworks"
        cp "$TP/$plat_file" "$cache"
      fi
      # `pod install` elenca le librerie una volta sola: se cambiano, va rifatto da capo. Si tolgono
      # solo cartelle generate dalla build.
      stamp="$ROOT/app/$plat/Flutter/ephemeral/libmpv.sha256"
      hash="$(sha256 "$TP/$plat_file")"
      if [ "$(cat "$stamp" 2>/dev/null)" != "$hash" ]; then
        rm -rf "$ROOT/app/$plat/Pods" "$ROOT/app/build/$plat"
        mkdir -p "$(dirname "$stamp")"
        echo "$hash" > "$stamp"
      fi ;;
    android)
      # Gradle li cerca in build/<plugin>/v1.1.7/ (cartella di build di Flutter: app/build).
      mkdir -p "$ROOT/app/build/media_kit_libs_android_video/v1.1.7"
      cp "$TP"/media_kit/android/v1.1.7/*.jar "$ROOT/app/build/media_kit_libs_android_video/v1.1.7/" ;;
    linux|windows) info "Niente da fare: ci pensa app/$plat/CMakeLists.txt" "Nothing to do: app/$plat/CMakeLists.txt takes care of it" ;;
    *) info "Piattaforma sconosciuta: $plat" "Unknown platform: $plat" >&2; return 2 ;;
  esac
  info "✓ deps $plat pronte" "✓ deps $plat ready"
}

case "${1:-verify}" in
  verify) verify "${2:-}" ;;
  fetch) fetch "${2:-}" ;;
  install) install_deps "${2:?indicare la piattaforma}" ;;
  *) sed -n '3,12p' "$0"; exit 2 ;;
esac
