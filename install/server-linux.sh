#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
#
# Installs Palinsestra Server without Docker on Debian or Ubuntu with systemd:
# Proxmox LXC container, virtual machine, mini PC. To be run as root. Step-by-step guide, also
# without the script: docs/guide/en/install-server.md
#
# Options: install/server-linux.sh --help
#
# The data is in /var/lib/palinsestra: the script never deletes it.
set -euo pipefail
umask 022 # system folders and files: never writable by others

DART_VERSION=3.14.5
GO_VERSION=1.27.5 # used by go.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# The ready-made package of the releases (install/server.sh) lives here, and contains this script and the program
# already compiled. From a clone this script moves there by itself, unless --build asks to compile.
PACKAGE_DIR=/opt/palinsestra-server
DEST=/opt/palinsestra
DATA=/var/lib/palinsestra
UNIT=/etc/systemd/system/palinsestra.service
DROPIN="$UNIT.d" # choices made with the options; those of `systemctl edit` take precedence
SERVER_UID=8750  # user number, if it is free: this makes permissions on NAS and containers predictable
WLTV_DEST=/opt/palinsestra-wltv
WLTV_UNIT=/etc/systemd/system/palinsestra-wltv.service
WLTV_ENV=/etc/palinsestra/worldlivetv.env
TOOLS=/opt/palinsestra-build
# Update requested from the administration page: the server leaves the file REQUEST, systemd sees it
# (UPDATE_PATH) and starts this script as administrator (UPDATE_UNIT), always and only with --update. How
# far it has got is written in UPDATE_DIR, which the server can read but not change.
REQUEST="$DATA/update-request"
UPDATE_DIR=/var/lib/palinsestra-update
UPDATE_UNIT=/etc/systemd/system/palinsestra-update.service
UPDATE_PATH=/etc/systemd/system/palinsestra-update.path

# shellcheck source=install/comune.sh
. "$ROOT/install/comune.sh"

usage() {
  if [ "$UI_LANG" = it ]; then cat <<'EOF'
Installa Palinsestra Server senza Docker su Debian o Ubuntu con systemd:
container LXC di Proxmox, macchina virtuale, mini PC. Da lanciare come root.
Guida passo per passo, anche senza script: docs/guide/installare-server.md

  install/server-linux.sh                 installa il server pronto dell'ultima release, senza chiedere conferme
  install/server-linux.sh --wizard        installazione guidata: fa scegliere un passo alla volta
  install/server-linux.sh --update        scarica la versione nuova e la installa
  install/server-linux.sh --build         compila il codice di questa cartella (serve una copia fatta con git);
                                          da lì in poi anche gli aggiornamenti si compilano
  install/server-linux.sh --dry-run       mostra che cosa farebbe, senza fare nulla
  install/server-linux.sh --worldlivetv   aggiunge i canali WorldLiveTV
  install/server-linux.sh --port 9000     usa un'altra porta (predefinita: 8750)
  install/server-linux.sh --recordings /mnt/recordings
                                          registra in un'altra cartella, per esempio di un NAS
  install/server-linux.sh --backups /mnt/backups
                                          salva lì le copie di sicurezza del server
  install/server-linux.sh --playlists /mnt/playlists
                                          cartella dei file di playlist (basta la lettura)
                                          Con «default» le tre cartelle tornano tra i dati del server.
  install/server-linux.sh --uninstall     toglie il server; i dati restano (con --yes non chiede conferma)
  install/server-linux.sh --lang en       messaggi in inglese (it = italiano); senza, segue il sistema

I dati stanno in /var/lib/palinsestra: lo script non li cancella mai. Le scelte
fatte con le opzioni restano anche dopo gli aggiornamenti.
EOF
  else cat <<'EOF'
Installs Palinsestra Server without Docker on Debian or Ubuntu with systemd:
Proxmox LXC container, virtual machine, mini PC. Run it as root.
Step-by-step guide, also without the script: docs/guide/en/install-server.md

  install/server-linux.sh               installs the ready-made server of the latest release, without asking
  install/server-linux.sh --wizard      guided installation: choose one step at a time
  install/server-linux.sh --update      downloads the new version and installs it
  install/server-linux.sh --build       builds the code of this folder (a copy made with git is needed);
                                        from then on the updates are built too
  install/server-linux.sh --dry-run     shows what it would do, without doing anything
  install/server-linux.sh --worldlivetv adds the WorldLiveTV channels
  install/server-linux.sh --port 9000   uses another port (default: 8750)
  install/server-linux.sh --recordings /mnt/recordings
                                        records into another folder, for example on a NAS
  install/server-linux.sh --backups /mnt/backups
                                        saves the backups of the server there
  install/server-linux.sh --playlists /mnt/playlists
                                        folder of the playlist files (reading is enough)
                                        With «default» the three folders go back to the server data.
  install/server-linux.sh --uninstall   removes the server; the data stays (--yes skips the confirmation)
  install/server-linux.sh --lang it     messages in Italian (en = English); by default it follows the system

The data is in /var/lib/palinsestra: this script never deletes it. What you choose
with the options stays after updates too.
EOF
  fi
}

# Started from the page: PALINSESTRA_UPDATE_STATUS is the folder where the steps and the outcome are
# reported.
STATUS="${PALINSESTRA_UPDATE_STATUS:-}"
step() { [ -z "$STATUS" ] || printf '%s' "$1" >"$STATUS/state"; }
# Between the moment the previous version is switched off and the one the new version answers, whatever stops this
# script (full disk, Ctrl+C) ends here, and the previous version goes back on.
swapped=0 started=""
finish() {
  local code=$?
  trap '' INT TERM HUP
  if [ "$swapped" = 1 ] && [ -n "$started" ] && [ -d "$DATA/db" ] && [ ! -d "$DATA/db.before-update" ]; then
    # It may already have upgraded the archives, and there was no room for a copy: the previous one could not read them.
    say "Non ho aspettato che la versione nuova rispondesse: è accesa e sta ancora lavorando." \
      "Stopped waiting for the new version to answer: it is on and still working." >&2 || true
  elif [ "$swapped" = 1 ]; then
    put_back || true
    say "L'installazione si è interrotta: il server è di nuovo acceso con la versione di prima e i suoi dati." \
      "The installation was interrupted: the server is running again with the previous version and its data." >&2 || true
  fi
  if [ "$code" = 0 ]; then step "done"; else step failed; fi
  exit "$code"
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

REMOVE=0 UPDATE=0 WLTV=0 PORT="" RECORDINGS="" BACKUPS="" PLAYLISTS="" WIZARD=0 BUILD=0
# set_option OPTION VALUE: checks the value and keeps it. It applies to the options on the command
# line and to the answers of the guided procedure.
set_option() {
  local v="$2"
  case "$1" in
    --port)
      # Below 1024 it would take permissions the server does not have.
      case "$v" in "" | *[!0-9]* | ??????*) v=0 ;; esac
      { [ "$v" -ge 1024 ] && [ "$v" -le 65535 ]; } || die "--port: serve un numero tra 1024 e 65535" \
        "--port: a number between 1024 and 65535 is needed"
      PORT="$v" ;;
    --recordings | --backups | --playlists)
      case "$v" in
        default) ;; # together with the server's data again
        *[!A-Za-z0-9._/-]*) die "$1: nel percorso usa solo lettere senza accento, numeri, punti e trattini" \
          "$1: only plain letters, digits, dots, hyphens and underscores in the path" ;;
        /*/*) ;;
        *) die "$1: serve il percorso completo di una cartella dedicata, per esempio /mnt/${1#--}" \
          "$1: the full path of a dedicated folder is needed, for example /mnt/${1#--}" ;;
      esac
      case "$1" in --recordings) RECORDINGS="$v" ;; --backups) BACKUPS="$v" ;; *) PLAYLISTS="$v" ;; esac ;;
  esac
}
while [ $# -gt 0 ]; do
  case "$1" in
    --wizard) WIZARD=1 ;;
    --update | --aggiorna) UPDATE=1 ;;
    --dry-run | --prova) DRY=1 ;;
    --yes | -y | --si) YES=1 ;;
    --uninstall | --disinstalla) REMOVE=1 ;;
    --worldlivetv) WLTV=1 ;;
    --build) BUILD=1 ;;
    --port | --recordings | --backups | --playlists) set_option "$1" "${2:-}"; shift || true ;;
    --lang | --lingua) shift ;; # already read by comune.sh
    -h | --help | --aiuto) usage; exit 0 ;;
    *) unknown_option "$1" ;;
  esac
  shift || true
done

[ "$DRY" = 1 ] || [ "$(id -u)" = 0 ] || die "Servono i permessi di amministratore: sudo $0" \
  "Administrator rights are needed: sudo $0"
[ -d /run/systemd/system ] || [ "$DRY" = 1 ] ||
  die "Qui non c'è systemd in funzione. Con Docker usa invece install/server-docker.sh" \
    "systemd is not running here. With Docker, use install/server-docker.sh instead"
PREVIOUS="$DEST.previous" NEW="$DEST.new"
# put_back: the version that worked, from beside back to its place, with its archives.
put_back() {
  systemctl stop palinsestra || true
  if [ -d "$PREVIOUS" ]; then
    rm -rf "$DEST"
    mv "$PREVIOUS" "$DEST"
  fi
  restore_archives "$DATA"
  systemctl reset-failed palinsestra 2>/dev/null || true
  systemctl start palinsestra || true
}
# An update cut halfway (a power cut) may have left only that one.
if [ "$DRY" = 0 ] && [ ! -f "$DEST/bin/palinsestra_server" ] && [ -f "$PREVIOUS/bin/palinsestra_server" ]; then
  rm -rf "$DEST"
  mv "$PREVIOUS" "$DEST"
fi
if [ -e "$DEST" ] && [ ! -f "$DEST/bin/palinsestra_server" ]; then
  die "$DEST esiste ma non sembra Palinsestra Server: non la tocco." \
    "$DEST exists but does not look like Palinsestra Server: leaving it alone."
fi

PACKAGE=0
[ ! -x "$ROOT/bundle/bin/palinsestra_server" ] || PACKAGE=1
if [ "$PACKAGE" = 1 ] && [ "$BUILD" = 1 ]; then
  die "Qui c'è il server già compilato. Per compilarlo tu serve una copia fatta con git: vedi docs/guide/installare-server.md" \
    "This is the server already compiled. To build it yourself a copy made with git is needed: see docs/guide/en/install-server.md"
fi
# Chosen in the past: it stays, until the command of the ready-made server is run.
if [ "$PACKAGE" = 0 ] && grep -qs '"source": "build"' "$DEST/install.json"; then BUILD=1; fi

# ---------------------------------------------------------- guided procedure
# For each step: label_X (name), value_X (what holds now), step_X (the question; 1 = back).
label_port() { txt "Porta del server" "Server port"; }
value_port() { printf '%s' "$PORT"; }
step_port() {
  ask_option "$(label_port)" "$(txt "L'ultima parte dell'indirizzo da aprire nel browser. Va cambiata solo se la 8750 è già usata da un altro programma." \
    "The last part of the address to open in the browser. Change it only if 8750 is already used by another program.")" "$PORT" --port
}
label_recordings() { txt "Registrazioni" "Recordings"; }
value_recordings() { if [ "${RECORDINGS:-default}" != default ]; then printf '%s' "$RECORDINGS"; else printf '%s/recordings' "$DATA"; fi; }
step_recordings() {
  local now=inside
  [ "${RECORDINGS:-default}" = default ] || now=other
  local dir=/mnt/recordings
  [ "$now" = inside ] || dir="$RECORDINGS"
  while :; do
    set -- inside "$(txt "Insieme ai dati del server (la più semplice)" "With the server data (the simplest)")"
    ui_menu "$(txt "Dove salvare le registrazioni" "Where to save the recordings")" \
      "$(txt "Per usare un NAS o un altro disco, prima va collegato a questo sistema: docs/guide/mount-point.md" \
        "To use a NAS or another disk, connect it to this system first: docs/guide/en/mount-points.md")" "$now" \
      "$@" other "$(txt "In un'altra cartella…" "In another folder…")" || return 1
    now="$VALUE"
    if [ "$now" = inside ]; then RECORDINGS=default; return 0; fi
    if ask_option "$(txt "Cartella delle registrazioni" "Recordings folder")" \
      "$(txt "Il percorso completo, per esempio /mnt/recordings. Se non c'è la creo." "The full path, for example /mnt/recordings. It is created if missing.")" \
      "$dir" --recordings; then return 0; fi
  done
}
label_worldlive() { printf 'WorldLiveTV'; }
value_worldlive() { if [ "$WLTV" = 1 ]; then txt Sì Yes; else printf No; fi; }
step_worldlive() {
  [ ! -f "$DROPIN/10-worldlivetv.conf" ] || { WLTV=1; return 0; } # chosen in the past: it stays
  ui_yes "$(txt "Canali WorldLiveTV" "WorldLiveTV channels")" \
    "$(txt "Aggiunge il componente che apre le playlist WorldLiveTV. Se non sai che cosa sono, rispondi No: si aggiunge anche dopo." \
      "Adds the component that opens the WorldLiveTV playlists. If you do not know them answer No: it can be added later.")" "$WLTV" || return 1
  WLTV="$VALUE"
}
wizard() {
  # shellcheck source=install/wizard.sh
  . "$ROOT/install/wizard.sh"
  wizard_start
  # Start from what is already there.
  local env; env="$(systemctl show palinsestra -p Environment --value 2>/dev/null | tr ' ' '\n' || true)"
  [ -n "$PORT" ] || PORT="$(printf '%s\n' "$env" | sed -n 's/^PALINSESTRA_PORT=//p' | tail -1)"
  PORT="${PORT:-8750}"
  RECORDINGS="${RECORDINGS:-$(printf '%s\n' "$env" | sed -n 's/^PALINSESTRA_RECORDINGS_DIR=//p' | tail -1)}"
  [ ! -f "$DROPIN/10-worldlivetv.conf" ] || WLTV=1
  if [ -f "$UNIT" ]; then
    ui_menu "Palinsestra Server" "$(txt "Il server qui c'è già. Che cosa vuoi fare?" "The server is already here. What do you want to do?")" install \
      install "$(txt "Aggiornarlo, o cambiare le impostazioni" "Update it, or change its settings")" \
      remove "$(txt "Toglierlo (i dati restano)" "Remove it (the data stays)")" quit "$(txt Esci Quit)" || wizard_quit
    case "$VALUE" in quit) wizard_quit ;; remove) REMOVE=1; return 0 ;; esac
  fi
  # shellcheck disable=SC2034 # wizard.sh uses it
  WIZARD_MORE=()
  wizard_run recordings port worldlive
}
if [ "$WIZARD" = 1 ] && [ "$UPDATE" = 0 ]; then wizard; fi

# ---------------------------------------------------------------- uninstall
if [ "$REMOVE" = 1 ]; then
  say "Fermo e tolgo il server" "Stopping and removing the server"
  printf '  %s\n' "$DEST" "$UNIT" "$TOOLS"
  [ ! -f "$WLTV_UNIT" ] || printf '  %s\n' "$WLTV_DEST" "$WLTV_UNIT"
  info "I dati in $DATA e l'utente palinsestra restano." "The data in $DATA and the palinsestra user stay."
  if ! ask "Procedo?" "Continue?"; then
    info "Non ho cambiato nulla." "Nothing was changed."
    exit 0
  fi
  if [ -f "$UNIT" ]; then
    run systemctl disable --now palinsestra
    run rm -f "$UNIT"
  fi
  if [ -f "$WLTV_UNIT" ]; then
    run systemctl disable --now palinsestra-wltv
    run rm -rf "$WLTV_UNIT" "$WLTV_DEST" "$WLTV_ENV"
  fi
  if [ -f "$UPDATE_PATH" ]; then run systemctl disable --now palinsestra-update.path; fi
  run rm -rf "$UPDATE_PATH" "$UPDATE_UNIT" "$UPDATE_DIR" "$REQUEST"
  run rm -f "$DROPIN/10-port.conf" "$DROPIN/10-recordings.conf" "$DROPIN/10-backups.conf" "$DROPIN/10-playlists.conf" "$DROPIN/10-worldlivetv.conf" "$DROPIN/10-language.conf" "$DROPIN/10-porta.conf" "$DROPIN/10-registrazioni.conf"
  # Only if empty: whoever used `systemctl edit` finds their choices again.
  [ "$DRY" = 1 ] || rmdir "$DROPIN" "$(dirname "$WLTV_ENV")" 2>/dev/null || true
  run systemctl daemon-reload
  run rm -rf "$DEST" "$PREVIOUS" "$NEW" "$TOOLS" "$PACKAGE_DIR" /var/log/palinsestra-install.log
  say "✓ Fatto. I tuoi dati sono ancora in $DATA" "✓ Done. Your data is still in $DATA"
  exit 0
fi

start_log /var/log/palinsestra-install.log

# ------------------------------------------------------------------ update
# restart_options: in OPTIONS, the choices of this run for the script that goes on from here.
restart_options() {
  OPTIONS=()
  [ "$WLTV" = 0 ] || OPTIONS+=(--worldlivetv)
  [ -z "$PORT" ] || OPTIONS+=(--port "$PORT")
  [ -z "$RECORDINGS" ] || OPTIONS+=(--recordings "$RECORDINGS")
  [ -z "$BACKUPS" ] || OPTIONS+=(--backups "$BACKUPS")
  [ -z "$PLAYLISTS" ] || OPTIONS+=(--playlists "$PLAYLISTS")
  # Without --update the guided procedure has already been through.
  [ "$WIZARD" = 0 ] || [ "$UPDATE" = 0 ] || OPTIONS+=(--wizard)
  [ "$DRY" = 0 ] || OPTIONS+=(--dry-run)
}
# The ready-made server: from a clone always, from its own folder to update.
if { [ "$PACKAGE" = 1 ] && [ "$UPDATE" = 1 ]; } || { [ "$PACKAGE" = 0 ] && [ "$BUILD" = 0 ]; }; then
  say "Cerco il server pronto nell'ultima release" "Looking for the ready-made server in the latest release"
  step download
  code=0
  # A trial changes nothing: the package goes in a folder that is then thrown away.
  target="$PACKAGE_DIR"
  if [ "$DRY" = 1 ]; then target="$(mktemp -d)"; fi
  PALINSESTRA_LANG="$UI_LANG" bash "$ROOT/install/server.sh" --fetch linux "$target" || code=$?
  case "$code" in
    0)
      restart_options
      if [ "$DRY" = 1 ]; then
        bash "$target/install/server-linux.sh" ${OPTIONS[@]+"${OPTIONS[@]}"} || code=$?
        rm -rf "$target"
        exit "$code"
      fi
      exec bash "$target/install/server-linux.sh" ${OPTIONS[@]+"${OPTIONS[@]}"} ;;
    3)
      [ "$PACKAGE" = 0 ] || die "L'ultima release non ha un server pronto per questo computer: resta la versione che c'è." \
        "The latest release has no ready-made server for this computer: the version in place stays."
      info "L'ultima release non ce l'ha per questo computer: lo compilo." "The latest release has none for this computer: building it." ;;
    4)
      info "✓ Il server installato è già più recente dell'ultima release" "✓ The installed server is already newer than the latest release"
      if [ "$UPDATE" = 1 ]; then
        info "Non c'è nulla da aggiornare. Per avere subito il codice più recente, compilandolo: --update --build" \
          "Nothing to update. To have the latest code right away, building it: --update --build"
        exit 0
      fi ;;
    *) exit 1 ;; # the reason is already on screen
  esac
  if [ "$DRY" = 1 ]; then rm -rf "$target"; fi
fi
if [ "$UPDATE" = 1 ]; then
  say "Scarico la versione nuova" "Downloading the new version"
  step download
  [ -e "$ROOT/.git" ] ||
    die "Questa cartella viene da uno ZIP, che non si può aggiornare: vedi docs/guide/installare-server.md, «Aggiornare»." \
      "This folder comes from a ZIP, which cannot be updated: see docs/guide/en/install-server.md, “Updating”."
  # shellcheck source=install/aggiorna.sh
  . "$ROOT/install/aggiorna.sh"
  pull_source "$ROOT" || fail "Aggiornamento non riuscito." "Update failed."
  # The script just downloaded starts over, with the same options.
  restart_options
  [ "$BUILD" = 0 ] || OPTIONS+=(--build)
  exec bash "$ROOT/install/server-linux.sh" ${OPTIONS[@]+"${OPTIONS[@]}"}
fi

command -v apt-get >/dev/null 2>&1 || die "Questo script è per Debian e Ubuntu. Su altri sistemi usa Docker." \
  "This script is for Debian and Ubuntu. On other systems use Docker."

[ ! -f "$DROPIN/10-worldlivetv.conf" ] || WLTV=1 # chosen in the past: an update does not turn it off

say "Che cosa sto per fare" "What is about to happen"
if [ "$PACKAGE" = 1 ]; then
  info "• installare con apt ciò che serve al server (curl e ffmpeg)" "• install what the server needs with apt (curl and ffmpeg)"
elif [ "$UI_LANG" = it ]; then cat <<EOF
  • installare con apt gli strumenti per compilare (curl, unzip, clang, lld, llvm)
  • scaricare Dart $DART_VERSION e Go $GO_VERSION in $TOOLS
EOF
else cat <<EOF
  • install the build tools with apt (curl, unzip, clang, lld, llvm)
  • download Dart $DART_VERSION and Go $GO_VERSION to $TOOLS
EOF
fi
if [ "$UI_LANG" = it ]; then cat <<EOF
  • mettere il programma in $DEST
  • creare l'utente di sistema «palinsestra», senza password né accesso
  • creare il servizio $UNIT, che parte da solo all'accensione
  I dati staranno in $DATA. Se ci sono già, restano come sono.
EOF
else cat <<EOF
  • put the program in $DEST
  • create the «palinsestra» system user, with no password or login
  • create the $UNIT service, which starts by itself at boot
  The data will be in $DATA. If it is already there, it stays as it is.
EOF
fi

# write_file PATH PERMISSIONS: writes its input there.
write_file() {
  local text; text="$(cat)"
  info "Scrivo $1" "Writing $1"
  [ "$DRY" = 0 ] || return 0
  mkdir -p "$(dirname "$1")"
  (umask 077; printf '%s\n' "$text" >"$1.new")
  chmod "$2" "$1.new"
  mv "$1.new" "$1"
}

# The port can be changed with --port or with `systemctl edit palinsestra`.
read_port() {
  port="$(systemctl show palinsestra -p Environment 2>/dev/null | grep -o 'PALINSESTRA_PORT=[0-9]*' | cut -d= -f2 || true)"
  port="${port:-8750}"
}
read_port
[ -z "$PORT" ] || [ "$PORT" = "$port" ] || { port="$PORT"; new_port=1; }
if { [ -n "${new_port:-}" ] || ! systemctl is-active --quiet palinsestra; } && (: <"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
  die "La porta $port è già usata da un altro programma: chiudilo, oppure scegline un'altra con --port" \
    "Port $port is already used by another program: close it, or choose another one with --port"
fi

steps=4
[ "$PACKAGE" = 0 ] || steps=2
say "1/$steps · Pacchetti" "1/$steps · Packages"
step packages
work "Aggiorno l'elenco dei pacchetti" "Refreshing the package list" apt-get update -q ||
  info "! Proseguo con l'elenco che c'è già." "! Going on with the list already there."
set -- ca-certificates curl
[ "$PACKAGE" = 1 ] || set -- "$@" unzip clang lld llvm libc6-dev
[ "$WLTV" = 0 ] || set -- "$@" python3 python3-requests
# No questions: they would stay hidden in the log. Your configuration files remain yours.
work "Installo i programmi che servono" "Installing the required programs" env DEBIAN_FRONTEND=noninteractive \
  apt-get install -y -q --no-install-recommends -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@" ||
  fail "I programmi che servono non si sono installati: controlla la connessione." "The required programs could not be installed: check the connection."
# To watch from the browser the formats it does not know. Without it, everything else works all the
# same.
work "Installo ffmpeg" "Installing ffmpeg" env DEBIAN_FRONTEND=noninteractive \
  apt-get install -y -q --no-install-recommends -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold ffmpeg || {
  info "! Senza ffmpeg dal browser si vedranno solo i canali che il browser legge da sé" \
    "! Without ffmpeg the browser will only play the channels it can read by itself"
  details
}

if ! id palinsestra >/dev/null 2>&1; then
  set -- --system --home-dir "$DATA" --shell /usr/sbin/nologin
  if ! getent passwd "$SERVER_UID" >/dev/null && ! getent group "$SERVER_UID" >/dev/null && ! getent group palinsestra >/dev/null; then
    run groupadd --gid "$SERVER_UID" palinsestra
    # The number is outside the system range on purpose: useradd's warning is not needed.
    set -- "$@" --uid "$SERVER_UID" --gid palinsestra --key SYS_UID_MAX=60000
  fi
  run useradd "$@" palinsestra
fi

# check_folder FOLDER TITLE ENGLISH-TITLE [read]: creates it if missing and tests the permissions.
# Before compiling: if it cannot be written to, better to know right away.
check_folder() {
  local dir="$1" file="$1/.palinsestra-test-$$" number
  case "$dir" in "" | default) return 0 ;; esac
  say "$2: $dir" "$3: $dir"
  if [ ! -d "$dir" ]; then
    run mkdir -p "$dir"
    run chown palinsestra: "$dir"
  fi
  [ "$DRY" = 0 ] || return 0
  can_use() {
    if [ "$1" = read ]; then runuser -u palinsestra -- test -r "$dir" -a -x "$dir"
    else runuser -u palinsestra -- touch "$file" 2>/dev/null && rm -f "$file"; fi
  }
  # An empty folder can be assigned to the server; one already in use keeps its owner.
  if ! can_use "${4:-}" && [ -z "$(find "$dir" -mindepth 1 -maxdepth 1 ! -name lost+found -print -quit)" ]; then chown palinsestra: "$dir" 2>/dev/null || true; fi
  number="$(id -u palinsestra)"
  if [ "${4:-}" = read ]; then
    can_use read || die "Il server non può leggere $dir (è l'utente palinsestra, numero $number). Come rimediare, su un disco o su un NAS: docs/guide/mount-point.md, «I permessi»" \
      "The server cannot read $dir (it is user palinsestra, number $number). How to fix it, on a disk or on a NAS: docs/guide/en/mount-points.md, “The permissions”"
    info "✓ Il server la può leggere" "✓ The server can read it"
  else
    can_use write || die "Il server non può scrivere in $dir (è l'utente palinsestra, numero $number). Come rimediare, su un disco o su un NAS: docs/guide/mount-point.md, «I permessi»" \
      "The server cannot write to $dir (it is user palinsestra, number $number). How to fix it, on a disk or on a NAS: docs/guide/en/mount-points.md, “The permissions”"
    info "✓ Il server ci può scrivere" "✓ The server can write there"
  fi
}
check_folder "$RECORDINGS" "Cartella delle registrazioni" "Recordings folder"
check_folder "$BACKUPS" "Cartella delle copie di sicurezza" "Backup folder"
check_folder "$PLAYLISTS" "Cartella delle playlist" "Playlist folder" read

if [ "$PACKAGE" = 1 ]; then
  out="$ROOT"
else
say "2/4 · Dart $DART_VERSION"
step tools
case "$(uname -m)" in
  x86_64) arch=x64 hash=a3adc63537fd9b84a3cc53bd3efff002f9360afb73ca9da6c43e1295e1b1051c ;;
  aarch64) arch=arm64 hash=7558b59d3e4c1155a18227a57cbeef7d03169037cb56c08a7e09dca0b80bf8f5 ;;
  *) die "Processore non supportato: $(uname -m)" "Unsupported processor: $(uname -m)" ;;
esac
PLATFORM=linux ARCH="$(uname -m)" # for go.sh
SDK="$TOOLS/dart-$DART_VERSION"
if [ -x "$SDK/bin/dart" ]; then
  info "✓ C'è già" "✓ Already there"
else
  tmp="$TOOLS/download"
  run rm -rf "$tmp"
  run mkdir -p "$tmp"
  run curl -fL --retry 3 --progress-bar -o "$tmp/dart.zip" \
    "https://storage.googleapis.com/dart-archive/channels/stable/release/$DART_VERSION/sdk/dartsdk-linux-$arch-release.zip" ||
    die "Dart non si è scaricato: controlla la connessione, e che in $TOOLS ci sia posto (1 GB). Poi rilancia." \
      "Dart could not be downloaded: check the connection, and that there is room in $TOOLS (1 GB). Then run this again."
  if [ "$DRY" = 0 ]; then
    echo "$hash  $tmp/dart.zip" | sha256sum -c --quiet - ||
      { rm -rf "$tmp"; die "Il file scaricato non è quello atteso (sha256 diverso): l'ho buttato. Riprova." \
        "The downloaded file is not the expected one (different sha256): it was discarded. Try again."; }
  fi
  work "Preparo Dart" "Preparing Dart" unzip -q "$tmp/dart.zip" -d "$tmp" ||
    fail "Dart non si è estratto." "Dart could not be extracted."
  run mv "$tmp/dart-sdk" "$SDK"
  run rm -rf "$tmp"
fi
# The earlier versions downloaded by this script are no longer needed.
for old in "$TOOLS"/dart-[0-9]*; do
  case "$old" in *'*' | "$SDK") ;; *) run rm -rf "$old" ;; esac
done

sha256() { sha256sum "$1" | cut -d' ' -f1; } # for go.sh
# Go, and `build_vpn` to compile the VPN component.
# shellcheck source=install/go.sh
. "$ROOT/install/go.sh"

say "3/4 · Compilo il server" "3/4 · Building the server"
step build
out="$TOOLS/output"
run rm -rf "$out"
# Package cache inside the tools folder, not in root's home.
export PUB_CACHE="$TOOLS/pub-cache"
cd "$ROOT/server"
if [ "$DRY" = 0 ]; then "$SDK/bin/dart" --disable-analytics >/dev/null 2>&1 || true; fi
work "Scarico i componenti del server" "Downloading the server's components" "$SDK/bin/dart" pub get --enforce-lockfile ||
  fail "I componenti del server non si sono scaricati: controlla la connessione e riprova." \
    "The server's components could not be downloaded: check the connection and try again."
work "Compilo Palinsestra Server" "Building Palinsestra Server" "$SDK/bin/dart" build cli -o "$out" ||
  fail "La compilazione non è riuscita." "The build failed."
build_vpn "$out/bundle/bin/palinsestra-vpn"
fi

say "$steps/$steps · Installo e avvio" "$steps/$steps · Installing and starting"
step install
# First beside the version in use, which stays on: if there is no room, nothing has happened yet. The package keeps its
# own copy, to change the options without downloading again. install.json says which version it is and how to update
# it: the administration page shows it.
run rm -rf "$NEW" "$PREVIOUS"
{ if [ "$PACKAGE" = 1 ]; then run cp -R "$out/bundle" "$NEW"; else run mv "$out/bundle" "$NEW"; fi &&
  run cp "$ROOT/LICENSE" "$NEW/" &&
  { [ "$DRY" = 1 ] || server_origin "$ROOT" linux "sudo $ROOT/install/server-linux.sh --update" >"$NEW/install.json"; }; } || {
  rm -rf "$NEW"
  die "Non riesco a scrivere in $NEW: se il disco è pieno, libera un po' di posto e rilancia. Non ho cambiato nulla." \
    "Cannot write to $NEW: if there is no space left on the disk, make room and run this again. Nothing was changed."
}
if [ -f "$UNIT" ]; then
  # From here to the end even if the connection drops: halfway the server would be off.
  trap '' HUP
  [ "$DRY" = 1 ] || [ ! -d "$DEST" ] || swapped=1
  run systemctl stop palinsestra
fi
# The version that works stays at hand until the new one answers.
if [ -d "$DEST" ]; then
  run mv "$DEST" "$PREVIOUS"
  [ "$DRY" = 1 ] || save_archives "$DATA"
fi
run mv "$NEW" "$DEST"
# "Update now" from the page: only from a clone or the ready-made package, and only if the path can be written as it is in systemd.
case "$ROOT" in
  *[!A-Za-z0-9._/-]*) page_update=0 ;;
  *) if [ -e "$ROOT/.git" ] || [ "$PACKAGE" = 1 ]; then page_update=1; else page_update=0; fi ;;
esac
if [ "$page_update" = 1 ]; then
  run install -d -m 750 -g palinsestra "$UPDATE_DIR"
  write_file "$UPDATE_UNIT" 644 <<EOF
# Written by install/server-linux.sh. Started by palinsestra-update.path, never by hand.
[Unit]
Description=Palinsestra Server: update asked from the administration page

[Service]
Type=oneshot
Environment=HOME=/root
Environment=PALINSESTRA_LANG=$UI_LANG
Environment=PALINSESTRA_UPDATE_STATUS=$UPDATE_DIR
ExecStartPre=/bin/rm -f $REQUEST
ExecStart=/bin/bash $ROOT/install/server-linux.sh --update
StandardOutput=truncate:$UPDATE_DIR/log.txt
StandardError=inherit
EOF
  write_file "$UPDATE_PATH" 644 <<EOF
# Written by install/server-linux.sh. The server only leaves an empty file; what runs is always the
# same command, in palinsestra-update.service.
[Unit]
Description=Palinsestra Server: watches for an update asked from the administration page

[Path]
PathExists=$REQUEST

[Install]
WantedBy=multi-user.target
EOF
elif [ -f "$UPDATE_PATH" ]; then
  run systemctl disable --now palinsestra-update.path
  run rm -rf "$UPDATE_PATH" "$UPDATE_UNIT" "$UPDATE_DIR"
fi
# Language of the messages in the log and of the names the server gives; the pages follow the browser.
# An installation without it keeps finding out by itself (time zone).
if [ ! -f "$DROPIN/10-language.conf" ] && { [ "$UI_LANG" = it ] || [ ! -f "$UNIT" ]; }; then
  write_file "$DROPIN/10-language.conf" 644 <<EOF
# Written by install/server-linux.sh
[Service]
Environment=PALINSESTRA_LANG=$UI_LANG
EOF
fi
run install -m 644 "$ROOT/server/palinsestra.service" "$UNIT"
# The Italian names used until 30/12/2026: the choices they contain stay valid.
rename_dropin() { if [ -f "$DROPIN/$1" ]; then run mv "$DROPIN/$1" "$DROPIN/$2"; fi; }
rename_dropin 10-porta.conf 10-port.conf
rename_dropin 10-registrazioni.conf 10-recordings.conf
if [ -n "$PORT" ]; then
  write_file "$DROPIN/10-port.conf" 644 <<EOF
# Written by install/server-linux.sh --port
[Service]
Environment=PALINSESTRA_PORT=$PORT
EOF
fi
# keep_folder NAME VARIABLE FOLDER: the choice survives updates too.
keep_folder() {
  case "$3" in
    "") return 0 ;;
    default) if [ -f "$DROPIN/10-$1.conf" ]; then run rm -f "$DROPIN/10-$1.conf"; fi; return 0 ;;
  esac
  # If the folder belongs to a NAS or a drive in /etc/fstab, wait for it to be mounted, without requiring
  # it.
  write_file "$DROPIN/10-$1.conf" 644 <<EOF
# Written by install/server-linux.sh --$1
[Unit]
WantsMountsFor=$3
[Service]
Environment=$2=$3
ReadWritePaths=-$3
EOF
}
keep_folder recordings PALINSESTRA_RECORDINGS_DIR "$RECORDINGS"
keep_folder backups PALINSESTRA_BACKUP_DIR "$BACKUPS"
keep_folder playlists PALINSESTRA_PLAYLIST_DIR "$PLAYLISTS"
if [ "$WLTV" = 1 ]; then
  # The component runs code downloaded from the WorldLiveTV project: it lives in a service of its
  # own, with a temporary user that does not see the server's data.
  if [ -f "$WLTV_UNIT" ]; then run systemctl stop palinsestra-wltv; fi
  run rm -rf "$WLTV_DEST"
  run mkdir -p "$WLTV_DEST"
  run cp -r "$ROOT/sidecar/wltv_resolver/wltv_resolver" "$WLTV_DEST/"
  if [ ! -s "$WLTV_ENV" ]; then
    token="$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')"
    write_file "$WLTV_ENV" 600 <<EOF
PALINSESTRA_WLTV_URL=http://127.0.0.1:8765
PALINSESTRA_WLTV_TOKEN=$token
EOF
  fi
  run install -m 644 "$ROOT/server/palinsestra-wltv.service" "$WLTV_UNIT"
  write_file "$DROPIN/10-worldlivetv.conf" 644 <<EOF
# Written by install/server-linux.sh --worldlivetv
[Unit]
Wants=palinsestra-wltv.service
[Service]
EnvironmentFile=$WLTV_ENV
EOF
fi
run systemctl daemon-reload
[ "$WLTV" = 0 ] || work "Avvio il componente WorldLiveTV" "Starting the WorldLiveTV component" systemctl enable --now palinsestra-wltv || true # said at the end
started="$(date +%s)" # only the lines of the new version are shown, if it does not answer
work "Avvio il server" "Starting the server" systemctl enable --now palinsestra || true # checked below
# A request left there from before must not start another update right away.
if [ "$page_update" = 1 ]; then
  run rm -f "$REQUEST"
  run systemctl enable --quiet --now palinsestra-update.path
fi
[ "$DRY" = 0 ] || { say "Era solo una prova: non ho cambiato nulla." \
  "This was only a dry run: nothing was changed."; exit 0; }

read_port # only now is the service loaded with its changes
# answers: waits for the server, up to ten minutes as long as it is working: upgrading the archives on a
# slow disk can take a while. It gives up early if the server keeps falling. $why says what went wrong.
why=""
answers() {
  local begin=$SECONDS told=0 minutes
  while [ $((SECONDS - begin)) -lt 600 ]; do
    # The service must be exactly ours: something else might answer on the same port.
    if systemctl is-active --quiet palinsestra && curl -fsS -m 5 --noproxy '*' -o /dev/null "http://127.0.0.1:$port/health" 2>/dev/null; then return 0; fi
    if systemctl is-failed --quiet palinsestra || [ "$(systemctl show -p NRestarts --value palinsestra)" -ge 3 ]; then
      why="$(txt "il server si è chiuso da solo più volte ($(systemctl show -p Result --value palinsestra)): il perché è nelle righe qui sopra" \
        "the server closed by itself several times ($(systemctl show -p Result --value palinsestra)): the lines above say why")"
      return 1
    fi
    minutes=$(((SECONDS - begin) / 60))
    if [ "$minutes" -gt "$told" ]; then
      told=$minutes
      info "… il server è acceso ma non risponde ancora: aspetto (minuto $minutes di 10)" \
        "… the server is on but does not answer yet: waiting (minute $minutes of 10)"
    fi
    sleep 1
  done
  why="$(txt "il server è rimasto acceso 10 minuti senza rispondere sulla porta $port: l'ultima riga qui sopra dice a che punto era" \
    "the server stayed on for 10 minutes without answering on port $port: the last line above says how far it got")"
  return 1
}
if ! answers; then
  # Only the lines of the new version: those of the previous one look like the reason and are not.
  journalctl -u palinsestra --since "@$started" -n 40 --no-pager >&2 || true
  say "Motivo: $why" "Reason: $why"
  if [ -d "$PREVIOUS" ]; then
    say "La versione nuova non parte: rimetto quella di prima" "The new version does not start: putting the previous one back"
    swapped=0
    put_back
    if answers; then
      die "Aggiornamento non riuscito, qui sopra c'è il motivo. Il server è di nuovo acceso con la versione di prima e i suoi dati." \
        "Update failed, the reason is shown above. The server is running again with the previous version and its data."
    fi
  fi
  die "Il server non risponde: qui sopra ci sono le sue ultime righe. Vedi docs/guide/problemi.md" \
    "The server is not responding: its last lines are shown above. See docs/guide/en/troubleshooting.md"
fi
swapped=0
rm -rf "$PREVIOUS"
drop_archives "$DATA"
# The ready-made server needs no build tools: those of a past build took more than a GB.
if [ "$PACKAGE" = 1 ]; then rm -rf "$TOOLS"; fi
ip="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
say "✓ Palinsestra Server è acceso" "✓ Palinsestra Server is running"
info "Apri dal browser:  http://${ip:-indirizzo-di-questa-macchina}:$port" \
  "Open in your browser:  http://${ip:-address-of-this-machine}:$port"
# Never in the log the page reads.
if [ -z "$STATUS" ] && [ -r "$DATA/server-token" ]; then info "Token per entrare: $(cat "$DATA/server-token")" \
  "Sign-in token: $(cat "$DATA/server-token")"; fi
[ "$WLTV" = 0 ] || systemctl is-active --quiet palinsestra-wltv ||
  info "! Il componente WorldLiveTV non è partito: journalctl -u palinsestra-wltv dice perché. Il resto funziona." \
    "! The WorldLiveTV component did not start: journalctl -u palinsestra-wltv tells why. The rest works."
info "Il token è una password: non condividerlo, e non aprire la porta $port sul router." \
  "The token is a password: do not share it, and do not open port $port on your router."
info "Adesso: docs/guide/usare-server.md" "Next: docs/guide/en/using-the-server.md"
