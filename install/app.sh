#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
#
# Compila e installa l'app Palinsestra su Linux o macOS, solo per il tuo utente.
# Guida passo per passo, anche senza script: docs/guide/installare-app.md
#
#   install/app.sh                 installa da solo tutto ciò che manca, senza chiedere conferme
#   install/app.sh --aggiorna      scarica la versione nuova di Palinsestra e la installa
#   install/app.sh --prova         mostra che cosa farebbe, senza fare nulla
#   install/app.sh --disinstalla   toglie l'app; playlist e preferenze restano (con --si non chiede conferma)
#
# Può chiedere la password di amministratore. Su Mac accetta a nome tuo la licenza di Xcode.
# Compatibile con la bash 3.2 di macOS.
set -euo pipefail

FLUTTER_VERSION=3.50.4
GO_VERSION=1.27.5
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OS="$(uname -s)"
ARCH="$(uname -m)"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
TOOLS="${PALINSESTRA_TOOLS_DIR:-$HOME/.cache/palinsestra-build}"

YES=0 DRY=0 REMOVE=0 UPDATE=0
for arg in "$@"; do
  case "$arg" in
    --si|-y) YES=1 ;;
    --prova) DRY=1 ;;
    --disinstalla) REMOVE=1 ;;
    --aggiorna) UPDATE=1 ;;
    -h|--aiuto|--help) sed -n '5,13p' "$0" | cut -c3-; exit 0 ;;
    *) echo "Opzione sconosciuta: $arg (vedi --aiuto)" >&2; exit 64 ;;
  esac
done

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }
die() { printf '\n✗ %s\n' "$*" >&2; exit 1; }
run() { printf '  $ %s\n' "$*"; [ "$DRY" = 1 ] || "$@"; }
# Solo per la disinstallazione: il resto va avanti da solo.
ask() {
  [ "$YES" = 0 ] && [ "$DRY" = 0 ] || return 0
  [ -t 0 ] || die "Serve una conferma: rilancia da un terminale, oppure con --si."
  printf '%s [s/N] ' "$1"
  local answer; read -r answer
  case "$answer" in s|S|si|SI|Si|sì|Sì|y|Y) ;; *) return 1 ;; esac
}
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
  *) die "Questo script è per Linux e macOS. Su Windows usa install\\app.ps1." ;;
esac

# Si sostituisce o si toglie solo una cartella che contiene davvero l'app.
check_dest() {
  if [ -e "$DEST" ] && [ ! -f "$MARKER" ]; then
    die "$DEST esiste ma non sembra Palinsestra: non la tocco. Spostala, o scegli un'altra cartella con PALINSESTRA_APP_DIR."
  fi
}

# --------------------------------------------------------- disinstallazione
if [ "$REMOVE" = 1 ]; then
  check_dest
  say "Tolgo l'app"
  echo "  $DEST"
  [ "$PLATFORM" = linux ] && printf '  %s\n  %s\n' "$LINK" "$MENU"
  echo "  $TOOLS (gli strumenti per compilare, se ci sono)"
  ask "Procedo?" || { echo "Non ho cambiato nulla."; exit 0; }
  [ -e "$DEST" ] && run rm -rf "$DEST"
  if [ "$PLATFORM" = linux ]; then
    [ "$(readlink "$LINK" 2>/dev/null || true)" = "$DEST/palinsestra" ] && run rm -f "$LINK"
    [ -f "$MENU" ] && run rm -f "$MENU"
    data="${PALINSESTRA_DATA_DIR:-$DATA_HOME/palinsestra}"
  else
    data="$HOME/Library/Application Support/Palinsestra"
  fi
  [ -d "$TOOLS/flutter-$FLUTTER_VERSION" ] && run rm -rf "$TOOLS/flutter-$FLUTTER_VERSION"
  for d in "go-$GO_VERSION" go-moduli go-cache; do
    [ -d "$TOOLS/$d" ] && run rm -rf "${TOOLS:?}/$d"
  done
  [ -d "$TOOLS" ] && { rmdir "$TOOLS" 2>/dev/null || true; }
  say "✓ Fatto. Playlist, preferiti e impostazioni sono rimasti in:"
  echo "  $data"
  exit 0
fi

[ "$(id -u)" != 0 ] || die "Lancia lo script col tuo utente, senza sudo: la password serve solo per i pacchetti di sistema, e te la chiedo prima."
[ -f "$ROOT/app/pubspec.yaml" ] || die "Lo script va lanciato dalla copia completa del repository."
check_dest

# ------------------------------------------------------- Homebrew (solo Mac)
# Un Homebrew già installato può non essere nel PATH del terminale.
use_brew() {
  local b
  for b in "$(command -v brew || true)" /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -x "$b" ]; then eval "$("$b" shellenv)"; return 0; fi
  done
  return 1
}
# need_brew COSA: Homebrew c'è, oppure lo installa col programma ufficiale.
need_brew() {
  if use_brew; then return 0; fi
  echo "  Per $1 serve Homebrew, il gestore di programmi più usato su Mac (https://brew.sh/it/)."
  echo "  Lo installo col suo programma ufficiale, con la tua password di amministratore."
  echo "  Mentre la scrivi non si vede nulla: è normale."
  local installer="${TMPDIR:-/tmp}/palinsestra-homebrew.sh"
  run curl -fsSL -o "$installer" https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh
  run sudo -v || die "Senza password di amministratore Homebrew non si installa."
  # Senza domande, Homebrew non può richiedere la password: la si tiene valida finché lavora.
  local keep=""
  if [ "$DRY" = 0 ]; then
    while kill -0 "$$" 2>/dev/null && sudo -n -v 2>/dev/null; do sleep 50; done &
    keep=$!
  fi
  run env NONINTERACTIVE=1 /bin/bash "$installer" || true
  [ -z "$keep" ] || kill "$keep" 2>/dev/null || true
  run rm -f "$installer"
  [ "$DRY" = 1 ] || use_brew || die "Homebrew non risulta installato: qui sopra c'è il motivo."
}

# ----------------------------------------------------------- aggiornamento
if [ "$UPDATE" = 1 ]; then
  say "Scarico la versione nuova"
  src="$ROOT"
  if [ ! -e "$ROOT/.git" ]; then
    # Copia scaricata come ZIP: si passa una volta per tutte a una copia che si aggiorna da sola.
    src="${PALINSESTRA_SOURCE_DIR:-$HOME/Palinsestra}"
    if [ -e "$src" ] && { [ ! -e "$src/.git" ] || [ ! -f "$src/install/app.sh" ]; }; then
      die "$src esiste già e non è una copia aggiornabile di Palinsestra: non la tocco. Spostala, o scegli un'altra cartella con PALINSESTRA_SOURCE_DIR."
    fi
  fi
  if [ -e "$src/.git" ]; then
    # shellcheck source=install/aggiorna.sh
    . "$ROOT/install/aggiorna.sh"
    pull_source "$src" ||
      die "Aggiornamento non riuscito: qui sopra c'è il motivo. Se hai modificato dei file, mettili da parte e riprova."
  else
    echo "  Questa cartella viene da uno ZIP, che non si può aggiornare. Metto una copia aggiornabile in:"
    echo "    $src"
    echo "  Il repository è privato: la prima volta si apre il browser per entrare in GitHub."
    if ! command -v gh >/dev/null 2>&1; then
      [ "$PLATFORM" = macos ] ||
        die "Serve il programma ufficiale di GitHub (gh): installalo dai pacchetti del tuo sistema, poi rilancia."
      need_brew "entrare in GitHub"
      command -v gh >/dev/null 2>&1 || run brew install gh
    fi
    if [ "$DRY" = 1 ] || ! gh auth status --hostname github.com >/dev/null 2>&1; then
      run gh auth login --hostname github.com --git-protocol https --web
    fi
    run gh auth setup-git --hostname github.com
    run gh repo clone KonjikiNoYami1991/Palinsestra "$src" ||
      die "Non riesco a scaricare Palinsestra: controlla che il tuo account GitHub possa vedere il repository."
    echo "  La cartella dello ZIP resta dov'è. D'ora in poi usa $src"
  fi
  [ "$DRY" = 0 ] || { say "Era solo una prova: non ho cambiato nulla."; exit 0; }
  # Riparte lo script appena scaricato.
  exec bash "$src/install/app.sh"
fi

# ------------------------------------------------------ programmi necessari
say "1/4 · Programmi necessari"
if [ "$PLATFORM" = linux ]; then
  # La build cerca compilatore e librerie; `requests` serve ai canali WorldLiveTV.
  missing=""
  for c in curl git unzip xz clang cmake ninja pkg-config; do
    command -v "$c" >/dev/null 2>&1 || missing="$missing $c"
  done
  for lib in gtk+-3.0 mpv libsecret-1; do
    pkg-config --exists "$lib" 2>/dev/null || missing="$missing $lib"
  done
  python3 -c 'import requests' 2>/dev/null || missing="$missing python3-requests"
  if [ -n "$missing" ]; then
    echo "  Mancano:$missing"
    if command -v apt-get >/dev/null 2>&1; then
      set -- apt-get install -y curl git unzip xz-utils clang g++ cmake ninja-build pkg-config \
        libgtk-3-dev libmpv-dev libsecret-1-dev python3 python3-requests
    elif command -v dnf >/dev/null 2>&1; then
      set -- dnf install -y curl git unzip xz clang gcc-c++ cmake ninja-build pkgconf-pkg-config \
        gtk3-devel mpv-devel libsecret-devel python3 python3-requests
    elif command -v pacman >/dev/null 2>&1; then
      set -- pacman -S --needed --noconfirm curl git unzip xz clang cmake ninja pkgconf \
        gtk3 mpv libsecret python python-requests
    else
      die "Non riconosco il gestore dei pacchetti: installa a mano quelli elencati e rilancia."
    fi
    echo "  Per installarli serve la password di amministratore. Il comando è:"
    echo "    sudo $*"
    # Elenco dei pacchetti vecchio o assente: su Debian e derivate va aggiornato prima.
    [ "$1" != apt-get ] || run sudo apt-get update
    run sudo "$@"
  else
    echo "  ✓ Ci sono già tutti"
  fi
else
  # Il percorso attivo può indicare i soli strumenti da riga di comando, anche se Xcode c'è.
  dev="$(xcode-select -p 2>/dev/null || true)"
  if [ ! -x "$dev/usr/bin/xcodebuild" ]; then
    dev=""
    for x in /Applications/Xcode.app /Applications/Xcode*.app "$HOME"/Applications/Xcode*.app; do
      if [ -x "$x/Contents/Developer/usr/bin/xcodebuild" ]; then dev="$x/Contents/Developer"; break; fi
    done
    if [ -z "$dev" ]; then
      echo "  Manca Xcode, il programma di Apple per compilare: è gratuito ma molto grande."
      echo "  Si scarica solo dall'App Store, col tuo account Apple."
      run open "macappstore://apps.apple.com/app/id497799835" || true
      [ "$DRY" = 1 ] || die "Quando Xcode è installato, rilancia lo script: al resto penso io."
      dev=/Applications/Xcode.app/Contents/Developer
    fi
    # Vale solo per questo script: la scelta del sistema non cambia.
    export DEVELOPER_DIR="$dev"
    echo "  Uso Xcode in ${dev%/Contents/Developer}"
  fi
  # Licenza e primo avvio: senza, la compilazione si ferma più avanti con un errore oscuro.
  # 64 = opzione sconosciuta a un Xcode vecchio, quindi non si può dire.
  xcode_todo() {
    local code=0
    "$dev/usr/bin/xcodebuild" "$@" </dev/null >/dev/null 2>&1 || code=$?
    [ "$code" != 0 ] && [ "$code" != 64 ]
  }
  license=0 first_launch=0
  if xcode_todo -license check; then license=1; fi
  if xcode_todo -checkFirstLaunchStatus; then first_launch=1; fi
  if [ "$license$first_launch" != 00 ]; then
    echo "  Xcode va completato. Con la tua password di amministratore:"
    [ "$license" = 0 ] || echo "    • accetto a nome tuo la licenza di Xcode (https://www.apple.com/legal/sla/)"
    [ "$first_launch" = 0 ] || echo "    • installo i componenti del primo avvio"
    echo "  Mentre scrivi la password non si vede nulla: è normale."
    if [ "$license" = 1 ]; then
      run sudo "$dev/usr/bin/xcodebuild" -license accept || die "Licenza non accettata: qui sopra c'è il motivo."
    fi
    if [ "$first_launch" = 1 ]; then
      run sudo "$dev/usr/bin/xcodebuild" -runFirstLaunch || die "Componenti di Xcode non installati: qui sopra c'è il motivo."
      if [ "$DRY" = 0 ] && xcode_todo -checkFirstLaunchStatus; then
        echo "  ! Xcode dice ancora di non essere a posto: provo lo stesso. Se si ferma, aprilo una volta e rilancia."
      fi
    fi
  fi
  use_brew || true
  if ! command -v pod >/dev/null 2>&1; then
    need_brew "CocoaPods"
    if ! command -v pod >/dev/null 2>&1; then
      echo "  Manca CocoaPods, che collega il lettore video all'app: lo installo con Homebrew."
      run brew install cocoapods
      [ "$DRY" = 1 ] || command -v pod >/dev/null 2>&1 || die "CocoaPods non risulta installato: qui sopra c'è il motivo."
    fi
  fi
  echo "  ✓ Xcode e CocoaPods ci sono"
fi

# ----------------------------------------------------------------- Flutter
say "2/4 · Flutter $FLUTTER_VERSION e Go $GO_VERSION"
if command -v flutter >/dev/null 2>&1 &&
  flutter --version 2>/dev/null | grep -q "^Flutter $FLUTTER_VERSION "; then
  FLUTTER="$(command -v flutter)"
  echo "  ✓ Uso quello già installato: $FLUTTER"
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
    linux-aarch64) url="" hash="" ;; # nessun archivio ufficiale: si usa git
    *) die "Processore non supportato: $ARCH" ;;
  esac
  if [ -x "$FLUTTER" ]; then
    echo "  ✓ Già scaricato in $TOOLS"
  else
    echo "  Lo scarico in $TOOLS: circa 1,5 GB, usati solo per compilare."
    # In una cartella provvisoria: un download interrotto non lascia un Flutter a metà.
    tmp="$TOOLS/scaricamento"
    run rm -rf "$tmp"
    run mkdir -p "$tmp"
    if [ -n "$url" ]; then
      run curl -fL --retry 3 --progress-bar -o "$tmp/${url##*/}" "$url"
      if [ "$DRY" = 0 ]; then
        [ "$(sha256 "$tmp/${url##*/}")" = "$hash" ] ||
          { rm -rf "$tmp"; die "Il file scaricato non è quello atteso (sha256 diverso): l'ho buttato. Riprova."; }
      fi
      case "$url" in
        *.zip) run unzip -q "$tmp/${url##*/}" -d "$tmp" ;;
        *) run tar -xJf "$tmp/${url##*/}" -C "$tmp" ;;
      esac
    else
      run git clone --depth 1 -b "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$tmp/flutter"
    fi
    run mv "$tmp/flutter" "$TOOLS/flutter-$FLUTTER_VERSION"
    run rm -rf "$tmp"
  fi
fi
FLUTTER_BIN="$(dirname "$FLUTTER")"

# Go compila il componente della VPN. Archivio ufficiale (quello che Go stesso
# scarica per aggiornarsi), con lo sha256 verificato su sum.golang.org. Se
# qualcosa va storto manca solo la VPN: l'installazione continua.
case "$PLATFORM-$ARCH" in
  linux-x86_64) goarch=linux-amd64 gohash=4759eb3a2fe575e774414e1d470f4ba6306dabcd41721064d788ef09836a1476 ;;
  linux-aarch64) goarch=linux-arm64 gohash=925e6c32e83fc4081e5728484cfb43feefb530e39d38ee355a9753dba7d0993e ;;
  macos-arm64) goarch=darwin-arm64 gohash=1d2284c0d7ad8581c9013f112bbcf7d5d920bb1eaaf81c504acc11f0b9d536a0 ;;
  *) goarch=darwin-amd64 gohash=a81f9857a8c0b7894dea9881dadd966e6e30289f90d607138d4e6fe35d92eb8b ;;
esac
GO_DIR="$TOOLS/go-$GO_VERSION"
get_go() {
  local tmp="$TOOLS/scaricamento-go" name="v0.0.1-go$GO_VERSION.$goarch"
  run rm -rf "$tmp" && run mkdir -p "$tmp" &&
    run curl -fL --retry 3 --progress-bar -o "$tmp/go.zip" \
      "https://proxy.golang.org/golang.org/toolchain/@v/$name.zip" || return 1
  if [ "$DRY" = 0 ] && [ "$(sha256 "$tmp/go.zip")" != "$gohash" ]; then
    echo "  Il file scaricato non è quello atteso (sha256 diverso): l'ho buttato."
    rm -rf "$tmp"
    return 1
  fi
  run unzip -q "$tmp/go.zip" -d "$tmp" || return 1
  # Questo archivio non conserva i permessi di esecuzione.
  run chmod -R u+x "$tmp/golang.org/toolchain@$name/bin" "$tmp/golang.org/toolchain@$name/pkg/tool" || return 1
  run mv "$tmp/golang.org/toolchain@$name" "$GO_DIR" && run rm -rf "$tmp"
}
if [ -x "$GO_DIR/bin/go" ]; then
  echo "  ✓ Go già scaricato in $TOOLS"
else
  echo "  Per la VPN integrata serve Go (circa 80 MB, usato solo per compilare)."
  get_go || echo "  ! Go non scaricato: la VPN integrata non ci sarà, tutto il resto sì."
fi
# build_vpn FILE: compila il componente della VPN.
build_vpn() {
  if [ "$DRY" = 0 ] && [ ! -x "$GO_DIR/bin/go" ]; then
    echo "  ! Senza Go niente VPN integrata; tutto il resto sì."
    return 0
  fi
  echo "  Componente della VPN: $1"
  [ "$DRY" = 0 ] || return 0
  (cd "$ROOT/vpn" && env GOROOT="$GO_DIR" GOTOOLCHAIN=local GOWORK=off CGO_ENABLED=0 \
    GOFLAGS="-mod=readonly -modcacherw" GOMODCACHE="$TOOLS/go-moduli" GOCACHE="$TOOLS/go-cache" \
    "$GO_DIR/bin/go" build -trimpath -ldflags '-s -w' -o "$1" .) ||
    echo "  ! Non riuscito: la VPN integrata non ci sarà, tutto il resto sì."
}

# ------------------------------------------------------------- compilazione
say "3/4 · Compilo l'app (la prima volta possono volerci diversi minuti)"
if [ "$PLATFORM" = linux ]; then
  case "$ARCH" in aarch64) dir=arm64 ;; *) dir=x64 ;; esac
  BUILT="$ROOT/app/build/linux/$dir/release/bundle"
else
  BUILT="$ROOT/app/build/macos/Build/Products/Release"
fi
cd "$ROOT/app"
run "$FLUTTER" pub get --enforce-lockfile
if [ "$PLATFORM" = macos ]; then run "$ROOT/tools/deps.sh" install macos; fi
run "$FLUTTER" build "$PLATFORM" --release
run "$FLUTTER_BIN/dart" tool/notices.dart "$PLATFORM" "$BUILT"

# ------------------------------------------------------------ installazione
say "4/4 · Installo in $DEST"
if [ "$PLATFORM" = linux ] && [ "$DRY" = 0 ] && pgrep -u "$(id -u)" -x palinsestra >/dev/null 2>&1; then
  echo "  Palinsestra è aperta: la versione nuova parte dalla prossima apertura."
fi
new="$DEST.nuova"
run rm -rf "$new"
run mkdir -p "$(dirname "$DEST")"
if [ "$PLATFORM" = linux ]; then
  run cp -R "$BUILT" "$new"
  run cp "$ROOT/app/linux/palinsestra.png" "$new/"
  # Il componente WorldLiveTV: l'app lo cerca accanto al suo eseguibile.
  run mkdir -p "$new/sidecar/wltv_resolver"
  run cp -R "$ROOT/sidecar/wltv_resolver/wltv_resolver" "$new/sidecar/wltv_resolver/"
  build_vpn "$new/palinsestra-vpn"
else
  run cp -R "$BUILT/Palinsestra.app" "$new"
  res="$new/Contents/Resources/sidecar"
  run mkdir -p "$res/wltv_resolver"
  run cp -R "$ROOT/sidecar/wltv_resolver/wltv_resolver" "$res/wltv_resolver/"
  python3 -c 'import requests' 2>/dev/null ||
    echo "  ! Per i canali WorldLiveTV servono Python 3.10 o superiore e il modulo requests: vedi la guida."
  helper="$new/Contents/MacOS/palinsestra-vpn"
  build_vpn "$helper"
  [ ! -f "$helper" ] || run codesign --force --sign - "$helper"
  # I file aggiunti cambiano il contenuto dell'app: la firma locale va rifatta.
  run codesign --force --sign - --preserve-metadata=entitlements "$new"
fi
[ ! -e "$DEST" ] || run rm -rf "$DEST"
run mv "$new" "$DEST"

if [ "$PLATFORM" = linux ]; then
  run mkdir -p "$(dirname "$LINK")" "$(dirname "$MENU")"
  if [ ! -e "$LINK" ] || [ -L "$LINK" ]; then run ln -sfn "$DEST/palinsestra" "$LINK"; fi
  echo "  Voce nel menù: $MENU"
  [ "$DRY" = 1 ] || cat > "$MENU" <<EOF
[Desktop Entry]
Type=Application
Name=Palinsestra
GenericName=Lettore IPTV
Comment=Guarda le tue playlist IPTV legali
Exec="$DEST/palinsestra" %u
MimeType=audio/x-mpegurl;audio/mpegurl;application/x-mpegurl;application/vnd.apple.mpegurl;
Icon=$DEST/palinsestra.png
Categories=AudioVideo;Video;Player;TV;
StartupWMClass=org.palinsestra.palinsestra
EOF
fi

# Le versioni precedenti degli strumenti, scaricate da questo script, non servono più.
for old in "$TOOLS"/flutter-[0-9]* "$TOOLS"/go-[0-9]*; do
  case "$old" in *'*' | "$TOOLS/flutter-$FLUTTER_VERSION" | "$GO_DIR") continue ;; esac
  # I moduli di Go sono in sola lettura.
  run chmod -R u+w "$old"
  run rm -rf "$old"
done

[ "$DRY" = 0 ] || { say "Era solo una prova: non ho cambiato nulla."; exit 0; }
say "✓ Palinsestra è installata"
if [ "$PLATFORM" = linux ]; then
  echo "  Aprila dal menù delle applicazioni, oppure con: $DEST/palinsestra"
else
  echo "  La trovi in Applicazioni, dentro la tua cartella Inizio: $DEST"
fi
echo "  Per aggiornarla: install/app.sh --aggiorna"
echo "  Primi passi: docs/guide/primi-passi.md"
