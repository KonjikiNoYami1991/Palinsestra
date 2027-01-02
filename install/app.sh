#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
#
# Compiles and installs the Palinsestra app on Linux or macOS, only for your user. Step-by-step
# guide, also without the script: docs/guide/en/install-app.md
#
# Options: install/app.sh --help
#
# Compatible with macOS's bash 3.2.
set -euo pipefail

FLUTTER_VERSION=3.50.4
GO_VERSION=1.27.5 # used by go.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OS="$(uname -s)"
ARCH="$(uname -m)"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
TOOLS="${PALINSESTRA_TOOLS_DIR:-$HOME/.cache/palinsestra-build}"

# shellcheck source=install/comune.sh
. "$ROOT/install/comune.sh"

usage() {
  if [ "$UI_LANG" = it ]; then cat <<'EOF'
Compila e installa l'app Palinsestra su Linux o macOS, solo per il tuo utente.
Guida passo per passo, anche senza script: docs/guide/installare-app.md

  install/app.sh                 installa da solo tutto ciò che manca, senza chiedere conferme
  install/app.sh --update        scarica la versione nuova di Palinsestra e la installa
  install/app.sh --dry-run       mostra che cosa farebbe, senza fare nulla
  install/app.sh --uninstall     toglie l'app; playlist e preferenze restano (con --yes non chiede conferma)
  install/app.sh --lang en       messaggi in inglese (it = italiano); senza, segue il sistema

Può chiedere la password di amministratore. Su Mac accetta a nome tuo la licenza di Xcode.
EOF
  else cat <<'EOF'
Builds and installs the Palinsestra app on Linux or macOS, for your user only.
Step-by-step guide, also without the script: docs/guide/en/install-app.md

  install/app.sh               installs everything that is missing, without asking for confirmation
  install/app.sh --update      downloads the new version of Palinsestra and installs it
  install/app.sh --dry-run     shows what it would do, without doing anything
  install/app.sh --uninstall   removes the app; playlists and settings stay (--yes skips the confirmation)
  install/app.sh --lang it     messages in Italian (en = English); by default it follows the system

It may ask for the administrator password. On a Mac it accepts the Xcode licence on your behalf.
EOF
  fi
}

REMOVE=0 UPDATE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --update | --aggiorna) UPDATE=1 ;;
    --dry-run | --prova) DRY=1 ;;
    --yes | -y | --si) YES=1 ;;
    --uninstall | --disinstalla) REMOVE=1 ;;
    --lang | --lingua) shift ;; # already read by comune.sh
    -h | --help | --aiuto) usage; exit 0 ;;
    *) unknown_option "$1" ;;
  esac
  shift
done

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

case "$OS" in
  Linux)
    PLATFORM=linux
    DEST="${PALINSESTRA_APP_DIR:-$HOME/.local/opt/palinsestra}"
    MARKER="$DEST/palinsestra"
    LINK="$HOME/.local/bin/palinsestra"
    MENU="$DATA_HOME/applications/org.palinsestra.palinsestra.desktop" ;;
  Darwin)
    PLATFORM=macos
    DEST="${PALINSESTRA_APP_DIR:-$HOME/Applications/Palinsestra.app}"
    MARKER="$DEST/Contents/MacOS/Palinsestra" ;;
  *) die "Questo script è per Linux e macOS. Su Windows usa install\\app.ps1." \
    "This script is for Linux and macOS. On Windows use install\\app.ps1." ;;
esac

# When it is the app updating itself (app/lib/src/updater.dart) there are PALINSESTRA_UPDATE_DIR,
# where progress is written, and PALINSESTRA_UPDATE_PID: it compiles while the app is open and
# replaces it when it closes. If the folder has the file "restart", it is then reopened.
STATE="${PALINSESTRA_UPDATE_DIR:-}"
step() { [ -z "$STATE" ] || printf '%s' "$1" > "$STATE/state"; }
closed=0
reopen() {
  local code=$?
  [ "$closed" = 1 ] || return 0
  if [ "$code" = 0 ]; then step "done"; else step failed; fi
  [ -e "$STATE/restart" ] || return 0
  rm -f "$STATE/restart"
  unset PALINSESTRA_UPDATE_DIR PALINSESTRA_UPDATE_PID PALINSESTRA_LOG
  cd "$HOME"
  if [ "$PLATFORM" = macos ]; then open "$DEST"
  else nohup "$MARKER" >/dev/null 2>&1 & fi
}

# Without this list GNOME, Xfce, Cinnamon, MATE and others do not offer Palinsestra to open .m3u
# files. KDE rebuilds it by itself, and where the program is missing it is not needed.
update_menu() {
  command -v update-desktop-database >/dev/null 2>&1 || return 0
  run update-desktop-database -q "$(dirname "$MENU")" || true
}

# A folder is replaced or removed only if it really contains the app.
check_dest() {
  if [ -e "$DEST" ] && [ ! -f "$MARKER" ]; then
    die "$DEST esiste ma non sembra Palinsestra: non la tocco. Spostala, o scegli un'altra cartella con PALINSESTRA_APP_DIR." \
      "$DEST exists but does not look like Palinsestra: leaving it alone. Move it, or choose another folder with PALINSESTRA_APP_DIR."
  fi
}

NEW="$DEST.new" OLD="$DEST.old"
# Interrupted right between the two versions (a power cut): the previous one goes back to its place.
if [ "$DRY" = 0 ] && [ ! -e "$DEST" ] && [ -f "$OLD${MARKER#"$DEST"}" ]; then mv "$OLD" "$DEST"; fi
# The names used until 2/1/2027 and until 30/12/2026.
drop_leftovers() { for d in "$NEW" "$DEST.nuova" "$DEST.vecchia"; do [ ! -e "$d" ] || run rm -rf "$d"; done; }

# ---------------------------------------------------------------- uninstall
if [ "$REMOVE" = 1 ]; then
  check_dest
  say "Tolgo l'app" "Removing the app"
  info "$DEST"
  [ "$PLATFORM" = linux ] && printf '  %s\n  %s\n' "$LINK" "$MENU"
  info "$TOOLS (gli strumenti per compilare, se ci sono)" "$TOOLS (the build tools, if present)"
  if ! ask "Procedo?" "Continue?"; then
    info "Non ho cambiato nulla." "Nothing was changed."
    exit 0
  fi
  [ -e "$DEST" ] && run rm -rf "$DEST"
  if [ "$PLATFORM" = linux ]; then
    [ "$(readlink "$LINK" 2>/dev/null || true)" = "$DEST/palinsestra" ] && run rm -f "$LINK"
    if [ -f "$MENU" ]; then
      run rm -f "$MENU"
      update_menu
    fi
    data="${PALINSESTRA_DATA_DIR:-$DATA_HOME/palinsestra}"
  else
    data="$HOME/Library/Application Support/Palinsestra"
  fi
  [ ! -e "$OLD" ] || run rm -rf "$OLD"
  drop_leftovers
  # Only what this script puts there, of every version, downloads cut halfway included.
  for d in "$TOOLS"/flutter-[0-9]* "$TOOLS"/go-[0-9]* "$TOOLS"/go-modules "$TOOLS"/go-moduli "$TOOLS"/go-cache "$TOOLS"/download "$TOOLS"/download-go; do
    [ -d "$d" ] || continue
    # Go's modules are read-only.
    run chmod -R u+w "$d"
    run rm -rf "$d"
  done
  [ -f "$TOOLS/install.log" ] && run rm -f "$TOOLS/install.log"
  [ -d "$TOOLS" ] && { rmdir "$TOOLS" 2>/dev/null || true; }
  say "✓ Fatto. Playlist, preferiti e impostazioni sono rimasti in:" \
    "✓ Done. Playlists, favourites and settings are still in:"
  info "$data"
  exit 0
fi

[ "$(id -u)" != 0 ] || die "Lancia lo script col tuo utente, senza sudo: la password serve solo per i pacchetti di sistema, e te la chiedo prima." \
  "Run this script as your own user, without sudo: the password is only needed for system packages, and you will be asked for it."
[ -f "$ROOT/app/pubspec.yaml" ] || die "Lo script va lanciato dalla copia completa del repository." \
  "Run this script from a full copy of the repository."
check_dest
start_log "$TOOLS/install.log"

# ------------------------------------------- Python for WorldLiveTV (Mac only)
# wltv_python FOLDER: prepares in FOLDER a Python with `requests` just for Palinsestra, inside the app:
# it does not touch the system's Python. If something fails the install goes on: only the WorldLiveTV
# channels are left out, and the app says what is missing.
wltv_python() {
  local dest="$1" py=""
  say "Preparo Python per i canali WorldLiveTV" "Setting up Python for WorldLiveTV channels"
  if [ "$DRY" = 1 ]; then
    info "(prova: non creo nulla)" "(dry run: nothing is created)"
    return 0
  fi
  use_brew || true
  for c in "$(command -v python3 || true)" /opt/homebrew/bin/python3 /usr/local/bin/python3; do
    if [ -n "$c" ] && [ -x "$c" ] &&
      "$c" -c 'import sys; sys.exit(sys.version_info < (3, 10))' 2>/dev/null; then
      py="$c"
      break
    fi
  done
  # In a shell of its own: without Homebrew only these channels are missing, the rest goes on.
  if [ -z "$py" ] && (need_brew "Python") && use_brew && work "Installo Python" "Installing Python" brew install python; then
    py="$(brew --prefix)/bin/python3"
  fi
  if [ -n "$py" ] && work "Creo l'ambiente di Python" "Creating the Python environment" "$py" -m venv "$dest" &&
    work "Scarico il modulo requests" "Downloading the requests module" "$dest/bin/python3" -m pip install --quiet --disable-pip-version-check requests; then
    info "✓ Python pronto: i canali WorldLiveTV funzionano senza altri passi." \
      "✓ Python is ready: WorldLiveTV channels work with no further steps."
  else
    rm -rf "$dest"
    info "! Python per WorldLiveTV non si è preparato: il resto dell'app funziona. Vedi docs/guide/worldlivetv.md" \
      "! Python for WorldLiveTV could not be set up: the rest of the app works. See docs/guide/en/worldlivetv.md"
    details
  fi
}

# ------------------------------------------------------- Homebrew (Mac only)
# A Homebrew already installed may not be in the terminal's PATH.
use_brew() {
  local b
  for b in "$(command -v brew || true)" /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -x "$b" ]; then eval "$("$b" shellenv)"; return 0; fi
  done
  return 1
}
# need_brew WHAT: Homebrew is there, or it installs it with the official program.
need_brew() {
  if use_brew; then return 0; fi
  info "Per $1 serve Homebrew, il gestore di programmi più usato su Mac (https://brew.sh/it/)." \
    "Homebrew, the most widely used Mac package manager (https://brew.sh), is needed for $1."
  info "Lo installo col suo programma ufficiale, con la tua password di amministratore." \
    "Installing it with its official installer, using your administrator password."
  info "Mentre la scrivi non si vede nulla: è normale." "Nothing is shown while you type it: that is normal."
  local installer="${TMPDIR:-/tmp}/palinsestra-homebrew.sh"
  run curl -fsSL --retry 3 -o "$installer" https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh ||
    die "Homebrew non si è scaricato: controlla la connessione e rilancia." \
      "Homebrew could not be downloaded: check the connection and run this again."
  run sudo -v || die "Senza password di amministratore Homebrew non si installa." \
    "Homebrew cannot be installed without the administrator password."
  # With no questions, Homebrew cannot ask for the password: keep it valid while it works.
  local keep=""
  if [ "$DRY" = 0 ]; then
    while kill -0 "$$" 2>/dev/null && sudo -n -v 2>/dev/null; do sleep 50; done &
    keep=$!
  fi
  work "Installo Homebrew" "Installing Homebrew" env NONINTERACTIVE=1 /bin/bash "$installer" || true
  [ -z "$keep" ] || kill "$keep" 2>/dev/null || true
  run rm -f "$installer"
  [ "$DRY" = 1 ] || use_brew || fail "Homebrew non risulta installato." \
    "Homebrew does not appear to be installed."
}

# ------------------------------------------------------------------ update
if [ "$UPDATE" = 1 ]; then
  say "Scarico la versione nuova" "Downloading the new version"
  src="$ROOT"
  if [ ! -e "$ROOT/.git" ]; then
    # Copy downloaded as a ZIP: move once and for all to a copy that updates itself.
    src="${PALINSESTRA_SOURCE_DIR:-$HOME/Palinsestra}"
    if [ -e "$src" ] && { [ ! -e "$src/.git" ] || [ ! -f "$src/install/app.sh" ]; }; then
      die "$src esiste già e non è una copia aggiornabile di Palinsestra: non la tocco. Spostala, o scegli un'altra cartella con PALINSESTRA_SOURCE_DIR." \
        "$src already exists and is not an updatable copy of Palinsestra: leaving it alone. Move it, or choose another folder with PALINSESTRA_SOURCE_DIR."
    fi
  fi
  if [ -e "$src/.git" ]; then
    # shellcheck source=install/aggiorna.sh
    . "$ROOT/install/aggiorna.sh"
    pull_source "$src" ||
      fail "Aggiornamento non riuscito. Se hai modificato dei file, mettili da parte e riprova." \
        "Update failed. If you changed any files, set them aside and try again."
  else
    info "Questa cartella viene da uno ZIP, che non si può aggiornare. Metto una copia aggiornabile in:" \
      "This folder comes from a ZIP, which cannot be updated. Putting an updatable copy in:"
    info "  $src"
    if ! command -v git >/dev/null 2>&1; then
      [ "$PLATFORM" = macos ] ||
        die "Serve Git: installalo dai pacchetti del tuo sistema, poi rilancia." \
          "Git is needed: install it from your system's packages, then run this again."
      need_brew "Git"
      command -v git >/dev/null 2>&1 || work "Installo Git" "Installing Git" brew install git ||
        fail "Git non si è installato." "Git could not be installed."
    fi
    work "Scarico Palinsestra" "Downloading Palinsestra" git clone --quiet https://github.com/KonjikiNoYami1991/Palinsestra.git "$src" ||
      fail "Non riesco a scaricare Palinsestra: controlla la connessione a Internet." \
        "Could not download Palinsestra: check your internet connection."
    info "La cartella dello ZIP resta dov'è. D'ora in poi usa $src" \
      "The ZIP folder stays where it is. From now on use $src"
  fi
  [ "$DRY" = 0 ] || { say "Era solo una prova: non ho cambiato nulla." \
    "This was only a dry run: nothing was changed."; exit 0; }
  # The script just downloaded starts over.
  exec bash "$src/install/app.sh"
fi

# -------------------------------------------------------- required programs
say "1/4 · Programmi necessari" "1/4 · Required programs"
step tools
if [ "$PLATFORM" = linux ]; then
  # The build looks for compiler and libraries; `requests` is for the WorldLiveTV channels.
  missing=""
  for c in curl git unzip xz clang cmake ninja pkg-config; do
    command -v "$c" >/dev/null 2>&1 || missing="$missing $c"
  done
  for lib in gtk+-3.0 mpv libsecret-1; do
    pkg-config --exists "$lib" 2>/dev/null || missing="$missing $lib"
  done
  python3 -c 'import requests' 2>/dev/null || missing="$missing python3-requests"
  if [ -n "$missing" ]; then
    info "Mancano:$missing" "Missing:$missing"
    if command -v apt-get >/dev/null 2>&1; then
      set -- apt-get install -y curl git unzip xz-utils clang g++ cmake ninja-build pkg-config \
        libgtk-3-dev libmpv-dev libsecret-1-dev python3 python3-requests
    elif command -v dnf >/dev/null 2>&1; then
      set -- dnf install -y curl git unzip xz clang gcc-c++ cmake ninja-build pkgconf-pkg-config \
        gtk3-devel mpv-devel libsecret-devel python3 python3-requests
    elif command -v pacman >/dev/null 2>&1; then
      set -- pacman -S --needed --noconfirm curl git unzip xz clang cmake ninja pkgconf \
        gtk3 mpv libsecret python python-requests
    elif command -v zypper >/dev/null 2>&1; then
      set -- zypper --non-interactive install curl git unzip xz clang gcc-c++ cmake ninja pkgconf-pkg-config \
        "pkgconfig(gtk+-3.0)" "pkgconfig(mpv)" "pkgconfig(libsecret-1)" python3 python3-requests
    else
      die "Non riconosco il gestore dei pacchetti: installa a mano quelli elencati e rilancia." \
        "Unknown package manager: install the ones listed above by hand and run this again."
    fi
    info "Per installarli serve la password di amministratore. Il comando è:" \
      "The administrator password is needed to install them. The command is:"
    info "  sudo $*"
    # Package list old or missing: on Debian and derivatives it must be updated first. The password
    # is asked for now: afterwards the command works silently.
    run sudo true || die "Senza password di amministratore non posso installarli." \
      "They cannot be installed without the administrator password."
    if [ "$1" = apt-get ]; then
      work "Aggiorno l'elenco dei pacchetti" "Refreshing the package list" sudo apt-get update ||
        info "! Proseguo con l'elenco che c'è già." "! Going on with the list already there."
      # No questions: they would stay hidden in the log. Your configuration files remain yours.
      shift
      set -- env DEBIAN_FRONTEND=noninteractive apt-get -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@"
    fi
    work "Installo i programmi che mancano" "Installing the missing programs" sudo "$@" ||
      fail "I programmi che mancano non si sono installati." "The missing programs could not be installed."
  else
    info "✓ Ci sono già tutti" "✓ All already there"
  fi
else
  # The active path may point to the command line tools alone, even if Xcode is there.
  dev="$(xcode-select -p 2>/dev/null || true)"
  if [ ! -x "$dev/usr/bin/xcodebuild" ]; then
    dev=""
    for x in /Applications/Xcode.app /Applications/Xcode*.app "$HOME"/Applications/Xcode*.app; do
      if [ -x "$x/Contents/Developer/usr/bin/xcodebuild" ]; then dev="$x/Contents/Developer"; break; fi
    done
    if [ -z "$dev" ]; then
      info "Manca Xcode, il programma di Apple per compilare: è gratuito ma molto grande." \
        "Xcode, Apple's build tool, is missing: it is free but very large."
      info "Si scarica solo dall'App Store, col tuo account Apple." \
        "It can only be downloaded from the App Store, with your Apple account."
      run open "macappstore://apps.apple.com/app/id497799835" || true
      [ "$DRY" = 1 ] || die "Quando Xcode è installato, rilancia lo script: al resto penso io." \
        "Once Xcode is installed, run this script again: it takes care of the rest."
      dev=/Applications/Xcode.app/Contents/Developer
    fi
    # It only applies to this script: the system's choice does not change.
    export DEVELOPER_DIR="$dev"
    info "Uso Xcode in ${dev%/Contents/Developer}" "Using Xcode in ${dev%/Contents/Developer}"
  fi
  # License and first launch: without them, the build stops later with an obscure error. 64 = option
  # unknown to an old Xcode, so there is no telling.
  xcode_todo() {
    local code=0
    "$dev/usr/bin/xcodebuild" "$@" </dev/null >/dev/null 2>&1 || code=$?
    [ "$code" != 0 ] && [ "$code" != 64 ]
  }
  license=0 first_launch=0
  if xcode_todo -license check; then license=1; fi
  if xcode_todo -checkFirstLaunchStatus; then first_launch=1; fi
  if [ "$license$first_launch" != 00 ]; then
    info "Xcode va completato. Con la tua password di amministratore:" \
      "Xcode needs finishing. With your administrator password, this script will:"
    [ "$license" = 0 ] || info "  • accetto a nome tuo la licenza di Xcode (https://www.apple.com/legal/sla/)" \
      "  • accept the Xcode licence on your behalf (https://www.apple.com/legal/sla/)"
    [ "$first_launch" = 0 ] || info "  • installo i componenti del primo avvio" \
      "  • install the first-launch components"
    info "Mentre scrivi la password non si vede nulla: è normale." \
      "Nothing is shown while you type the password: that is normal."
    if [ "$license" = 1 ]; then
      run sudo true || die "Serve la password di amministratore." "The administrator password is needed."
      work "Accetto la licenza di Xcode" "Accepting the Xcode licence" sudo "$dev/usr/bin/xcodebuild" -license accept ||
        fail "Licenza non accettata." "Licence not accepted."
    fi
    if [ "$first_launch" = 1 ]; then
      run sudo true || die "Serve la password di amministratore." "The administrator password is needed."
      work "Installo i componenti di Xcode" "Installing the Xcode components" sudo "$dev/usr/bin/xcodebuild" -runFirstLaunch ||
        fail "Componenti di Xcode non installati." "Xcode components not installed."
      if [ "$DRY" = 0 ] && xcode_todo -checkFirstLaunchStatus; then
        info "! Xcode dice ancora di non essere a posto: provo lo stesso. Se si ferma, aprilo una volta e rilancia." \
          "! Xcode still says it is not ready: trying anyway. If this stops, open it once and run this again."
      fi
    fi
  fi
  use_brew || true
  if ! command -v pod >/dev/null 2>&1; then
    need_brew "CocoaPods"
    if ! command -v pod >/dev/null 2>&1; then
      info "Manca CocoaPods, che collega il lettore video all'app: lo installo con Homebrew." \
        "CocoaPods, which links the video player to the app, is missing: installing it with Homebrew."
      work "Installo CocoaPods" "Installing CocoaPods" brew install cocoapods || true
      [ "$DRY" = 1 ] || command -v pod >/dev/null 2>&1 || fail "CocoaPods non risulta installato." \
        "CocoaPods does not appear to be installed."
    fi
  fi
  info "✓ Xcode e CocoaPods ci sono" "✓ Xcode and CocoaPods are there"
fi

# ----------------------------------------------------------------- Flutter
say "2/4 · Flutter $FLUTTER_VERSION e Go $GO_VERSION" "2/4 · Flutter $FLUTTER_VERSION and Go $GO_VERSION"
if command -v flutter >/dev/null 2>&1 &&
  flutter --version 2>/dev/null | grep -q "^Flutter $FLUTTER_VERSION "; then
  FLUTTER="$(command -v flutter)"
  info "✓ Uso quello già installato: $FLUTTER" "✓ Using the one already installed: $FLUTTER"
else
  FLUTTER="$TOOLS/flutter-$FLUTTER_VERSION/bin/flutter"
  base=https://storage.googleapis.com/flutter_infra_release/releases/stable
  case "$PLATFORM-$ARCH" in
    linux-x86_64)
      url="$base/linux/flutter_linux_$FLUTTER_VERSION-stable.tar.xz"
      hash=42e2c5ae1fb14b1653570b17d5f7b30d11cc3fb412d03e695ef8150bb8abf468 ;;
    macos-arm64)
      url="$base/macos/flutter_macos_arm64_$FLUTTER_VERSION-stable.zip"
      hash=1a2b7f8d79929ac65234d9e779f88be6f7ef94b1244abd694637c371ed72f8ed ;;
    macos-x86_64)
      url="$base/macos/flutter_macos_$FLUTTER_VERSION-stable.zip"
      hash=e8bda45ddb055a6358e5d466f98390a713e52de3703980fd248e9660be03a539 ;;
    linux-aarch64) url="" hash="" ;; # no official archive: git is used
    *) die "Processore non supportato: $ARCH" "Unsupported processor: $ARCH" ;;
  esac
  if [ -x "$FLUTTER" ]; then
    info "✓ Già scaricato in $TOOLS" "✓ Already downloaded in $TOOLS"
  else
    info "Lo scarico in $TOOLS: circa 1,5 GB, usati solo per compilare." \
      "Downloading it to $TOOLS: about 1.5 GB, only used for building."
    # In a temporary folder: an interrupted download does not leave half a Flutter.
    tmp="$TOOLS/download"
    run rm -rf "$tmp"
    run mkdir -p "$tmp"
    if [ -n "$url" ]; then
      run curl -fL --retry 3 --progress-bar -o "$tmp/${url##*/}" "$url" ||
        die "Flutter non si è scaricato: controlla la connessione, e che in $TOOLS ci sia posto (3 GB). Poi rilancia." \
          "Flutter could not be downloaded: check the connection, and that there is room in $TOOLS (3 GB). Then run this again."
      if [ "$DRY" = 0 ]; then
        [ "$(sha256 "$tmp/${url##*/}")" = "$hash" ] ||
          { rm -rf "$tmp"; die "Il file scaricato non è quello atteso (sha256 diverso): l'ho buttato. Riprova." \
            "The downloaded file is not the expected one (different sha256): it was discarded. Try again."; }
      fi
      case "$url" in
        *.zip) set -- unzip -q "$tmp/${url##*/}" -d "$tmp" ;;
        *) set -- tar -xJf "$tmp/${url##*/}" -C "$tmp" ;;
      esac
      work "Preparo Flutter" "Preparing Flutter" "$@" || fail "Flutter non si è estratto." "Flutter could not be extracted."
    else
      work "Scarico Flutter" "Downloading Flutter" \
        git -c advice.detachedHead=false clone --depth 1 -b "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$tmp/flutter" ||
        fail "Flutter non si è scaricato." "Flutter could not be downloaded."
    fi
    run mv "$tmp/flutter" "$TOOLS/flutter-$FLUTTER_VERSION"
    run rm -rf "$tmp"
  fi
fi
FLUTTER_BIN="$(dirname "$FLUTTER")"

# Go, and `build_vpn` to compile the VPN component.
# shellcheck source=install/go.sh
. "$ROOT/install/go.sh"

# -------------------------------------------------------------- compilation
say "3/4 · Compilo l'app (la prima volta possono volerci diversi minuti)" \
  "3/4 · Building the app (the first time this can take several minutes)"
if [ "$PLATFORM" = linux ]; then
  case "$ARCH" in aarch64) dir=arm64 ;; *) dir=x64 ;; esac
  BUILT="$ROOT/app/build/linux/$dir/release/bundle"
else
  BUILT="$ROOT/app/build/macos/Build/Products/Release"
fi
cd "$ROOT/app"
work "Scarico i componenti dell'app" "Downloading the app's components" "$FLUTTER" pub get --enforce-lockfile ||
  fail "I componenti dell'app non si sono scaricati: controlla la connessione e riprova." \
    "The app's components could not be downloaded: check your connection and try again."
if [ "$PLATFORM" = macos ]; then
  work "Preparo il lettore video" "Preparing the video player" "$ROOT/tools/deps.sh" install macos ||
    fail "Il lettore video non si è preparato." "The video player could not be prepared."
fi
step build
# With the app open, compiling gives way to whoever is watching or recording.
set --
[ -z "$STATE" ] || set -- nice -n 10
work "Compilo Palinsestra" "Building Palinsestra" "$@" "$FLUTTER" build "$PLATFORM" --release ||
  fail "La compilazione non è riuscita." "The build failed."
work "Aggiungo le licenze" "Adding the licences" "$FLUTTER_BIN/dart" tool/notices.dart "$PLATFORM" "$BUILT" ||
  fail "Le licenze non si sono aggiunte." "The licences could not be added."

# ------------------------------------------------------------- installation
say "4/4 · Installo in $DEST" "4/4 · Installing to $DEST"
if [ -z "$STATE" ] && [ "$PLATFORM" = linux ] && [ "$DRY" = 0 ] && pgrep -u "$(id -u)" -x palinsestra >/dev/null 2>&1; then
  info "Palinsestra è aperta: la versione nuova parte dalla prossima apertura." \
    "Palinsestra is open: the new version starts the next time you open it."
fi
new="$NEW"
drop_leftovers
# no_room: the copy beside the installed version did not fit. That one has not been touched.
no_room() {
  rm -rf "$new"
  die "Non riesco a copiare l'app in $new: se il disco è pieno, libera un po' di posto e rilancia. La versione installata, se c'era, è rimasta com'era." \
    "The app cannot be copied to $new: if there is no space left on the disk, make room and run this again. The installed version, if any, is untouched."
}
# write_origin FILE: where this copy comes from, to notice new versions.
write_origin() {
  local commit date
  commit="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || true)"
  if [ "$DRY" = 1 ] || [ -z "$commit" ]; then return 0; fi
  date="$(git -C "$ROOT" log -1 --format=%cI)"
  printf '{"source": "%s", "commit": "%s", "date": "%s"}\n' \
    "$(printf '%s' "$ROOT" | sed 's/[\\"]/\\&/g')" "$commit" "$date" > "$1"
}
run mkdir -p "$(dirname "$DEST")"
if [ "$PLATFORM" = linux ]; then
  run cp -R "$BUILT" "$new" || no_room
  run cp "$ROOT/app/linux/palinsestra.png" "$new/" || no_room
  # The WorldLiveTV component: the app looks for it next to its executable.
  run mkdir -p "$new/sidecar/wltv_resolver"
  run cp -R "$ROOT/sidecar/wltv_resolver/wltv_resolver" "$new/sidecar/wltv_resolver/" || no_room
  build_vpn "$new/palinsestra-vpn"
  write_origin "$new/install.json"
else
  run cp -R "$BUILT/Palinsestra.app" "$new" || no_room
  res="$new/Contents/Resources/sidecar"
  run mkdir -p "$res/wltv_resolver"
  run cp -R "$ROOT/sidecar/wltv_resolver/wltv_resolver" "$res/wltv_resolver/" || no_room
  wltv_python "$res/python"
  helper="$new/Contents/MacOS/palinsestra-vpn"
  build_vpn "$helper"
  write_origin "$new/Contents/Resources/install.json"
  [ ! -f "$helper" ] || work "Firmo il componente della VPN" "Signing the VPN component" codesign --force --sign - "$helper" ||
    fail "La firma del componente della VPN non è riuscita." "Signing the VPN component failed."
  # The added files change the app's contents: the local signature must be redone.
  work "Firmo l'app" "Signing the app" codesign --force --sign - --preserve-metadata=entitlements "$new" ||
    fail "La firma dell'app non è riuscita." "Signing the app failed."
fi
if [ -n "$STATE" ]; then
  step ready
  info "Pronta: la sostituisco quando chiudi Palinsestra." "Ready: it is swapped in when you close Palinsestra."
  # Also for a copy opened again meanwhile. On a Mac pgrep does not see the app that started this script.
  while kill -0 "$PALINSESTRA_UPDATE_PID" 2>/dev/null || pgrep -u "$(id -u)" -x "${MARKER##*/}" >/dev/null 2>&1; do sleep 1; done
  closed=1
  trap reopen EXIT
fi
# The previous version is thrown away only when the new one is in place. Ctrl+C waits these two moves.
old_app="$DEST.old"
run rm -rf "$old_app"
trap '' INT TERM HUP
[ ! -e "$DEST" ] || run mv "$DEST" "$old_app"
if ! run mv "$new" "$DEST"; then
  [ ! -e "$old_app" ] || run mv "$old_app" "$DEST"
  die "Non riesco a mettere al suo posto la versione nuova: resta quella di prima." \
    "Could not put the new version in place: the previous one stays."
fi
trap - INT TERM HUP
run rm -rf "$old_app"

if [ "$PLATFORM" = linux ]; then
  run mkdir -p "$(dirname "$LINK")" "$(dirname "$MENU")"
  if [ ! -e "$LINK" ] || [ -L "$LINK" ]; then run ln -sfn "$DEST/palinsestra" "$LINK"; fi
  info "Voce nel menù: $MENU" "Menu entry: $MENU"
  [ "$DRY" = 1 ] || cat > "$MENU" <<EOF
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
EOF
  update_menu
fi

# The earlier versions of the tools downloaded by this script are no longer needed.
for old in "$TOOLS"/flutter-[0-9]* "$TOOLS"/go-[0-9]*; do
  case "$old" in *'*' | "$TOOLS/flutter-$FLUTTER_VERSION" | "$GO_DIR") continue ;; esac
  # Go's modules are read-only.
  run chmod -R u+w "$old"
  run rm -rf "$old"
done

[ "$DRY" = 0 ] || { say "Era solo una prova: non ho cambiato nulla." \
  "This was only a dry run: nothing was changed."; exit 0; }
say "✓ Palinsestra è installata" "✓ Palinsestra is installed"
if [ "$PLATFORM" = linux ]; then
  info "Aprila dal menù delle applicazioni, oppure con: $DEST/palinsestra" \
    "Open it from the applications menu, or with: $DEST/palinsestra"
else
  info "La trovi in Applicazioni, dentro la tua cartella Inizio: $DEST" \
    "It is in Applications, inside your home folder: $DEST"
fi
info "Per aggiornarla: install/app.sh --update" "To update it: install/app.sh --update"
info "Primi passi: docs/guide/primi-passi.md" "Getting started: docs/guide/en/first-steps.md"
