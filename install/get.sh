#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
#
# Installs the ready-made package of the latest release on Linux (x64) or macOS, for your user only.
# Nothing is built: it downloads the file, checks its sha256 and puts the app where install/app.sh
# would. Run again, it updates.
#
#   curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.sh | bash
#   … | bash -s -- --uninstall     removes the app; playlists and settings stay
#   … | bash -s -- --lang it       messages in Italian (en = English)
#
# It stands alone (it does not use comune.sh) and is compatible with macOS's bash 3.2. Everything is in
# functions: a download cut halfway runs nothing.
set -euo pipefail

REPO=https://github.com/KonjikiNoYami1991/Palinsestra
# Another address is only for the tests (.github/workflows/install.yml).
BASE="${PALINSESTRA_RELEASE_URL:-$REPO/releases/latest/download}"
TMP="" NEW=""
UI_LANG=en

txt() { if [ "$UI_LANG" = it ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }
say() { printf '  %s\n' "$(txt "$@")"; }
die() { printf '\n✗ %s\n' "$(txt "$@")" >&2; exit 1; }
# shellcheck disable=SC2317
clean() { [ -z "$TMP" ] || rm -rf "$TMP"; [ -z "$NEW" ] || rm -rf "$NEW"; }
# full FOLDER: there is no room, or it cannot be written. Called before the installed app is touched.
full() {
  die "There is not enough space for $1, or it cannot be written to: make room and run the same command again. Nothing was changed." \
    "Non c'è abbastanza spazio per $1, oppure non ci si può scrivere: libera un po' di posto e rilancia lo stesso comando. Non ho cambiato nulla."
}
# download FILE NAME [OPTION]: from the release. Without a connection it returns an error; a full disk is not that.
download() {
  local code=0
  curl -fL --retry 3 "${3:--sS}" -o "$1" "$BASE/$2" || code=$?
  [ "$code" != 23 ] || full "${TMPDIR:-/tmp}"
  return "$code"
}

choose_lang() {
  local wanted="${1:-${PALINSESTRA_LANG:-}}"
  if [ -z "$wanted" ] && [ "$(uname -s)" = Darwin ]; then
    wanted="$(defaults read -g AppleLanguages 2>/dev/null | tr -d ' ",()' | grep -m1 . || true)"
  fi
  [ -n "$wanted" ] || wanted="${LANGUAGE:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}"
  case "$wanted" in it | it[_.:@-]*) UI_LANG=it ;; *) UI_LANG=en ;; esac
}

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

build_hint() {
  txt "use the command that builds the app, in the guide: $REPO/blob/main/docs/guide/en/install-app.md" \
    "usa il comando che compila l'app, nella guida: $REPO/blob/main/docs/guide/installare-app.md"
}

update_menu() {
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database -q "$(dirname "$MENU")" || true
  fi
}

# The libraries the app in folder $1 needs and the system does not have, one per line. libjvm is only
# for a part used on Android.
missing_libs() {
  {
    LD_LIBRARY_PATH="$1/lib" ldd "$1/palinsestra" "$1"/lib/*.so 2>/dev/null |
      sed -n 's/^[[:space:]]*\([^ ]*\) => not found.*/\1/p' | grep -vx 'libjvm\.so' || true
    # Opened while running, so ldd does not see it.
    { PATH="$PATH:/sbin:/usr/sbin" ldconfig -p 2>/dev/null || true; } | grep 'libGLESv2\.so\.2' >/dev/null || echo libGLESv2.so.2
  } | sort -u
}

# Installs the missing libraries with the system's package manager.
linux_libs() {
  local libs sudo="" capabilities="" l
  libs="$(missing_libs "$1")"
  if [ -n "$libs" ]; then
    [ "$(id -u)" = 0 ] || sudo=sudo
    say "Installing the missing system libraries (the password may be asked): $(echo $libs)" \
      "Installo le librerie di sistema che mancano (può chiedere la password): $(echo $libs)"
    for l in $libs; do capabilities="$capabilities $l()(64bit)"; done
    # shellcheck disable=SC2086
    if command -v apt-get >/dev/null 2>&1; then
      # If only one repository does not answer, the list already there is enough.
      $sudo apt-get update -qq </dev/null || true
      $sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq libmpv2 libgtk-3-0 libsecret-1-0 libgles2 </dev/null >/dev/null || true
    elif command -v dnf >/dev/null 2>&1; then $sudo dnf install -y -q --setopt=install_weak_deps=False $capabilities </dev/null || true
    elif command -v zypper >/dev/null 2>&1; then $sudo zypper --non-interactive --quiet install --no-recommends $capabilities </dev/null || true
    elif command -v pacman >/dev/null 2>&1; then $sudo pacman -S --needed --noconfirm gtk3 mpv libsecret libglvnd </dev/null || true
    fi
    libs="$(missing_libs "$1")"
    [ -z "$libs" ] || die "These libraries are still missing: $(echo $libs). Nothing was installed. If your system does not have them, $(build_hint)" \
      "Mancano ancora queste librerie: $(echo $libs). Non ho installato nulla. Se il tuo sistema non le ha, $(build_hint)"
  fi
  # Built on a recent system: an older C library cannot open it.
  if LD_LIBRARY_PATH="$1/lib" ldd "$1/palinsestra" "$1"/lib/*.so 2>&1 | grep -q "version .* not found"; then
    die "This system is too old for the ready-made package: $(build_hint)" \
      "Questo sistema è troppo vecchio per il pacchetto pronto: $(build_hint)"
  fi
}

main() {
  local remove=0 lang="" os file marker origin data old expected
  while [ $# -gt 0 ]; do
    case "$1" in
      --uninstall) remove=1 ;;
      --lang) lang="${2:-}"; [ $# -lt 2 ] || shift ;;
      *) echo "get.sh [--uninstall] [--lang en|it]" >&2; exit 64 ;;
    esac
    shift
  done
  choose_lang "$lang"
  [ "$(id -u)" != 0 ] || [ -n "${PALINSESTRA_ALLOW_ROOT:-}" ] ||
    die "Run this as your own user, without sudo." "Lancia il comando col tuo utente, senza sudo."

  os="$(uname -s)"
  case "$os" in
    Linux)
      file=palinsestra-linux-x64.tar.gz
      DEST="${PALINSESTRA_APP_DIR:-$HOME/.local/opt/palinsestra}"
      marker="$DEST/palinsestra" origin="$DEST/install.json"
      LINK="$HOME/.local/bin/palinsestra"
      MENU="${XDG_DATA_HOME:-$HOME/.local/share}/applications/org.palinsestra.palinsestra.desktop"
      data="${PALINSESTRA_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/palinsestra}" ;;
    Darwin)
      file=palinsestra-macos.zip
      DEST="${PALINSESTRA_APP_DIR:-$HOME/Applications/Palinsestra.app}"
      marker="$DEST/Contents/MacOS/Palinsestra" origin="$DEST/Contents/Resources/install.json"
      data="$HOME/Library/Application Support/Palinsestra" ;;
    *) die "This command is for Linux and macOS." "Questo comando è per Linux e macOS." ;;
  esac
  old="$DEST.old"
  # Interrupted right between the two versions (a power cut): the previous one goes back to its place.
  if [ ! -e "$DEST" ] && [ -f "$old${marker#"$DEST"}" ]; then mv "$old" "$DEST"; fi
  # A folder is replaced or removed only if it really contains the app.
  if [ -e "$DEST" ] && [ ! -f "$marker" ]; then
    die "$DEST exists but does not look like Palinsestra: leaving it alone." \
      "$DEST esiste ma non sembra Palinsestra: non la tocco."
  fi
  if pgrep -u "$(id -u)" -x "$(basename "$marker")" >/dev/null 2>&1; then
    die "Palinsestra is open: close it and run the command again." \
      "Palinsestra è aperta: chiudila e rilancia il comando."
  fi

  if [ "$remove" = 1 ]; then
    [ -e "$DEST" ] || die "Palinsestra is not installed in $DEST." "Palinsestra non è installata in $DEST."
    rm -rf "$DEST" "$old" "$DEST.new"
    if [ "$os" = Linux ]; then
      [ "$(readlink "$LINK" 2>/dev/null || true)" != "$marker" ] || rm -f "$LINK"
      rm -f "$MENU"
      update_menu
    fi
    say "✓ Removed. Playlists and settings are still in: $data" "✓ Tolta. Playlist e impostazioni sono rimaste in: $data"
    return 0
  fi

  # Built here with install/app.sh: it is usually newer than the package and updates itself.
  if [ -f "$origin" ]; then
    die "Palinsestra is already installed with the command that builds it: it updates from its own Updates button. Nothing was changed." \
      "Palinsestra è già installata col comando che la compila: si aggiorna dal suo pulsante Aggiornamenti. Non ho cambiato nulla."
  fi
  if [ "$os" = Linux ]; then
    case "$(uname -m)" in
      x86_64 | amd64) ;;
      *) die "The ready-made package is only for 64-bit Intel and AMD computers: $(build_hint)" \
        "Il pacchetto pronto è solo per computer Intel e AMD a 64 bit: $(build_hint)" ;;
    esac
  elif [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 12 ]; then
    die "macOS 12 or later is needed." "Serve macOS 12 o successivo."
  fi

  TMP="$(mktemp -d)" || full "${TMPDIR:-/tmp}"
  trap clean EXIT
  say "Downloading Palinsestra…" "Scarico Palinsestra…"
  if ! download "$TMP/sums" SHA256SUMS.txt || ! download "$TMP/$file" "$file" --progress-bar; then
    die "The download did not succeed: check the connection and try again. The files are here: $REPO/releases/latest" \
      "Lo scaricamento non è riuscito: controlla la connessione e riprova. I file sono qui: $REPO/releases/latest"
  fi
  expected="$(tr -d '\r' <"$TMP/sums" | sed -n "s/^\([0-9a-f]\{64\}\)  *$file\$/\1/p")"
  [ -n "$expected" ] && [ "$(sha256 "$TMP/$file")" = "$expected" ] ||
    die "The downloaded file is not the expected one (different sha256): thrown away. Nothing was changed." \
      "Il file scaricato non è quello atteso (sha256 diverso): l'ho buttato. Non ho cambiato nulla."
  say "✓ Downloaded and verified" "✓ Scaricato e verificato"

  mkdir -p "$TMP/app" "$(dirname "$DEST")" || full "$(dirname "$DEST")"
  NEW="$DEST.new"
  rm -rf "$NEW" "$old"
  if [ "$os" = Linux ]; then
    tar -xzf "$TMP/$file" -C "$TMP/app" || full "${TMPDIR:-/tmp}"
    linux_libs "$TMP/app/Palinsestra"
    cp -R "$TMP/app/Palinsestra" "$NEW" || full "$DEST"
  else
    ditto -x -k "$TMP/$file" "$TMP/app" || full "${TMPDIR:-/tmp}"
    codesign --verify --deep --strict "$TMP/app/Palinsestra/Palinsestra.app" ||
      die "The app is damaged. Nothing was changed." "L'app è danneggiata. Non ho cambiato nulla."
    ditto "$TMP/app/Palinsestra/Palinsestra.app" "$NEW" || full "$DEST"
  fi
  # The previous version is thrown away only when the new one is in place. Ctrl+C waits these two moves.
  trap '' INT TERM HUP
  [ ! -e "$DEST" ] || mv "$DEST" "$old"
  if ! mv "$NEW" "$DEST"; then
    [ ! -e "$old" ] || mv "$old" "$DEST"
    die "Could not put the new version in place: the previous one stays." \
      "Non riesco a mettere al suo posto la versione nuova: resta quella di prima."
  fi
  trap - INT TERM HUP
  rm -rf "$old"

  if [ "$os" = Linux ]; then
    mkdir -p "$(dirname "$LINK")" "$(dirname "$MENU")"
    if [ ! -e "$LINK" ] || [ -L "$LINK" ]; then ln -sfn "$marker" "$LINK"; fi
    # The same entry as install/app.sh.
    cat >"$MENU" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Palinsestra
GenericName=IPTV player
GenericName[it]=Lettore IPTV
Comment=Watch your legal IPTV playlists
Comment[it]=Guarda le tue playlist IPTV legali
Exec="$DEST/palinsestra" %u
MimeType=application/xspf+xml;audio/x-mpegurl;audio/mpegurl;application/x-mpegurl;application/vnd.apple.mpegurl;
Icon=$DEST/palinsestra.png
Categories=AudioVideo;Video;Player;TV;
Keywords=IPTV;TV;M3U;streaming;
StartupNotify=true
StartupWMClass=org.palinsestra.palinsestra
DESKTOP
    update_menu
    say "✓ Palinsestra is installed. Open it from the applications menu, or with: $marker" \
      "✓ Palinsestra è installata. Aprila dal menù delle applicazioni, oppure con: $marker"
  else
    say "✓ Palinsestra is installed. Open it with: open \"$DEST\"" \
      "✓ Palinsestra è installata. Aprila con: open \"$DEST\""
  fi
  say "To update it, run the same command again." "Per aggiornarla, rilancia lo stesso comando."
}

main "$@"
