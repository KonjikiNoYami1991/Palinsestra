#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
#
# Prepares and starts Palinsestra Server with Docker (NAS, VM, mini PC).
# Step-by-step guide, also without the script: docs/guide/en/install-server.md
#
# Options: install/server-docker.sh --help
#
# The data is in normal folders inside server/, never in Docker volumes: the script never touches it. In the server/.env file
# it only adds what is missing; a value changes only if you ask for it with an option.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$ROOT/server"
# shellcheck source=install/comune.sh
. "$ROOT/install/comune.sh"

usage() {
  if [ "$UI_LANG" = it ]; then cat <<'EOF'
Prepara e avvia Palinsestra Server con Docker (NAS, VM, mini PC).
Guida passo per passo, anche senza script: docs/guide/installare-server.md

  install/server-docker.sh                 installa il server pronto dell'ultima release
  install/server-docker.sh --wizard        installazione guidata: fa scegliere un passo alla volta
  install/server-docker.sh --update        scarica la versione nuova e la avvia
  install/server-docker.sh --build         compila il codice di questa cartella (serve una copia fatta con git);
                                           da lì in poi anche gli aggiornamenti si compilano
  install/server-docker.sh --worldlivetv   aggiunge i canali WorldLiveTV
  install/server-docker.sh --port 9000     usa un'altra porta (predefinita: 8750)
  install/server-docker.sh --recordings /mnt/recordings
                                           registra in un'altra cartella, per esempio di un NAS
  install/server-docker.sh --backups /mnt/backups
                                           salva lì le copie di sicurezza del server
  install/server-docker.sh --playlists /mnt/playlists
                                           cartella dei file di playlist, in sola lettura
                                           Con «default» le tre cartelle tornano in server/data.
  install/server-docker.sh --timezone Europe/Rome   fuso orario
  install/server-docker.sh --dry-run       mostra che cosa farebbe, senza fare nulla
  install/server-docker.sh --lang en       messaggi in inglese (it = italiano); senza, segue il sistema

I dati stanno in cartelle normali dentro server/ (data, secrets, data-wltv), mai in
volumi di Docker: per un backup basta copiare quella cartella a server fermo. Se prima
usavi un volume, lo script ne copia il contenuto lì e lascia il volume al suo posto.
Lo script non cancella e non sostituisce mai i dati che ci sono. Nel file server/.env
aggiunge solo ciò che manca; un valore cambia solo se lo chiedi con un'opzione.
EOF
  else cat <<'EOF'
Prepares and starts Palinsestra Server with Docker (NAS, VM, mini PC).
Step-by-step guide, also without the script: docs/guide/en/install-server.md

  install/server-docker.sh                 installs the ready-made server of the latest release
  install/server-docker.sh --wizard        guided installation: choose one step at a time
  install/server-docker.sh --update        downloads the new version and starts it
  install/server-docker.sh --build         builds the code of this folder (a copy made with git is needed);
                                           from then on the updates are built too
  install/server-docker.sh --worldlivetv   adds the WorldLiveTV channels
  install/server-docker.sh --port 9000     uses another port (default: 8750)
  install/server-docker.sh --recordings /mnt/recordings
                                           records into another folder, for example on a NAS
  install/server-docker.sh --backups /mnt/backups
                                           saves the backups of the server there
  install/server-docker.sh --playlists /mnt/playlists
                                           folder of the playlist files, read-only
                                           With «default» the three folders go back to server/data.
  install/server-docker.sh --timezone Europe/Rome   time zone
  install/server-docker.sh --dry-run       shows what it would do, without doing anything
  install/server-docker.sh --lang it       messages in Italian (en = English); by default it follows the system

The data is in normal folders inside server/ (data, secrets, data-wltv), never in Docker
volumes: for a backup, just copy that folder while the server is stopped. If you used a
volume before, the script copies its content there and leaves the volume where it is.
The script never deletes or replaces existing data. In server/.env it only
adds what is missing; a value changes only if you ask for it with an option.
EOF
  fi
}

WLTV=0 UPDATE=0 PORT="" RECORDINGS="" BACKUPS="" PLAYLISTS="" ZONE="" WIZARD=0 BUILD=0
OVERRIDE=docker-compose.override.yml
OVERRIDE_MARK="# Written by install/server-docker.sh" # same beginning also in files written until 31/12/2026
# set_option OPTION VALUE: checks the value and keeps it. It applies to the options on the command
# line and to the answers of the guided procedure.
set_option() {
  local v="$2"
  case "$1" in
    --port)
      case "$v" in "" | *[!0-9]* | ??????*) v=0 ;; esac
      { [ "$v" -ge 1 ] && [ "$v" -le 65535 ]; } || die "--port: serve un numero tra 1 e 65535" \
        "--port: a number between 1 and 65535 is needed"
      PORT="$v" ;;
    --recordings | --backups | --playlists)
      v="${v%/}"
      case "$v" in
        default) ;; # together with the server's data again
        *[!A-Za-z0-9._/-]*) die "$1: nel percorso usa solo lettere senza accento, numeri, punti e trattini" \
          "$1: only plain letters, digits, dots, hyphens and underscores in the path" ;;
        /*/*) ;;
        *) die "$1: serve il percorso completo di una cartella dedicata, per esempio /mnt/${1#--}" \
          "$1: the full path of a dedicated folder is needed, for example /mnt/${1#--}" ;;
      esac
      case "$1" in --recordings) RECORDINGS="$v" ;; --backups) BACKUPS="$v" ;; *) PLAYLISTS="$v" ;; esac ;;
    --timezone)
      case "$v" in
        "" | *[!A-Za-z0-9_+/-]* | /*) die "--timezone: scrivi un fuso come Europe/Rome" "--timezone: write a zone such as Europe/Rome" ;;
      esac
      [ ! -d /usr/share/zoneinfo ] || [ -f "/usr/share/zoneinfo/$v" ] ||
        die "--timezone: $v non esiste; per l'Italia è Europe/Rome" "--timezone: $v does not exist; write it like Europe/Rome"
      ZONE="$v" ;;
  esac
}
while [ $# -gt 0 ]; do
  case "$1" in
    --wizard) WIZARD=1 ;;
    --worldlivetv) WLTV=1 ;;
    --build) BUILD=1 ;;
    --update | --aggiorna) UPDATE=1 ;;
    --port | --porta) set_option --port "${2:-}"; shift || true ;;
    --recordings | --backups | --playlists | --timezone) set_option "$1" "${2:-}"; shift || true ;;
    --dry-run | --prova) DRY=1 ;;
    --lang | --lingua) shift ;; # already read by comune.sh
    -h | --help | --aiuto) usage; exit 0 ;;
    *) unknown_option "$1" ;;
  esac
  shift || true
done

# --------------------------------------------------------------------- checks
command -v docker >/dev/null 2>&1 ||
  die "Docker non c'è. Installalo seguendo https://docs.docker.com/engine/install/ (sui NAS: dal loro centro applicazioni) e rilancia." \
    "Docker is missing. Install it following https://docs.docker.com/engine/install/ (on a NAS: from its app centre) and run this again."
docker compose version >/dev/null 2>&1 ||
  die "Manca Docker Compose v2 (il comando «docker compose»): https://docs.docker.com/compose/install/" \
    "Docker Compose v2 (the «docker compose» command) is missing: https://docs.docker.com/compose/install/"
docker info >/dev/null 2>&1 ||
  die "Docker non risponde: è spento, oppure il tuo utente non può usarlo. Prova con: sudo $0" \
    "Docker is not responding: it is off, or your user is not allowed to use it. Try: sudo $0"

# With sudo the data must stay the real user's, not root's.
OWNER_UID="${SUDO_UID:-$(id -u)}"
OWNER_GID="${SUDO_GID:-$(id -g)}"
if [ "$OWNER_UID" = 0 ]; then OWNER_UID=1000 OWNER_GID=1000; fi
start_log "$DIR/install.log"
if [ -n "$LOG" ] && [ "$(id -u)" = 0 ]; then chown "$OWNER_UID:$OWNER_GID" "$LOG"; fi

# ------------------------------------------------------------- ready-made server
# The package of the releases (install/server.sh) contains this script and the program already compiled, in $ROOT.
# In a clone it goes in server/package, and the data stay where they are. Only --build compiles.
PACKAGE=0
[ ! -x "$ROOT/bundle/bin/palinsestra_server" ] || PACKAGE=1
if [ "$PACKAGE" = 1 ] && [ "$BUILD" = 1 ]; then
  die "Qui c'è il server già compilato. Per compilarlo tu serve una copia fatta con git: vedi docs/guide/installare-server.md" \
    "This is the server already compiled. To build it yourself a copy made with git is needed: see docs/guide/en/install-server.md"
fi
# Chosen in the past with --build: it stays.
if [ "$PACKAGE" = 0 ] && grep -qsx 'PALINSESTRA_BUILD=\.\.' "$DIR/.env"; then BUILD=1; fi
# ready_made FOLDER: downloads it. Returns 3 if the release has none for this computer, 4 if this server is newer.
ready_made() {
  say "Cerco il server pronto nell'ultima release" "Looking for the ready-made server in the latest release"
  PALINSESTRA_LANG="$UI_LANG" bash "$ROOT/install/server.sh" --fetch docker "$1"
}
newer_here() {
  info "✓ Il server installato è già più recente dell'ultima release: non c'è nulla da aggiornare." \
    "✓ The installed server is already newer than the latest release: nothing to update."
}

# -------------------------------------------------------------------- update
if [ "$UPDATE" = 1 ] && [ "$PACKAGE" = 1 ]; then
  code=0 target="$ROOT"
  if [ "$DRY" = 1 ]; then target="$(mktemp -d)"; fi
  ready_made "$target" || code=$?
  if [ "$DRY" = 1 ]; then rm -rf "$target"; fi
  case "$code" in
    0) UPDATE=0 ;;
    3) die "L'ultima release non ha un server pronto per questo computer: resta la versione che c'è." \
      "The latest release has no ready-made server for this computer: the version in place stays." ;;
    4) newer_here; exit 0 ;;
    *) exit 1 ;; # the reason is already on screen
  esac
  again=1
fi
if [ "$UPDATE" = 1 ] || [ "${again:-0}" = 1 ]; then
  if [ "${again:-0}" = 0 ]; then
  say "Scarico la versione nuova" "Downloading the new version"
  [ -e "$ROOT/.git" ] ||
    die "Questa cartella viene da uno ZIP, che non si può aggiornare: vedi docs/guide/installare-server.md, «Aggiornare»." \
      "This folder comes from a ZIP, which cannot be updated: see docs/guide/en/install-server.md, “Updating”."
  # shellcheck source=install/aggiorna.sh
  . "$ROOT/install/aggiorna.sh"
  pull_source "$ROOT" || fail "Aggiornamento non riuscito." "Update failed."
  fi
  # The script just downloaded starts over, with the same options.
  set --
  [ "$WLTV" = 0 ] || set -- "$@" --worldlivetv
  [ -z "$PORT" ] || set -- "$@" --port "$PORT"
  [ -z "$RECORDINGS" ] || set -- "$@" --recordings "$RECORDINGS"
  [ -z "$BACKUPS" ] || set -- "$@" --backups "$BACKUPS"
  [ -z "$PLAYLISTS" ] || set -- "$@" --playlists "$PLAYLISTS"
  [ -z "$ZONE" ] || set -- "$@" --timezone "$ZONE"
  [ "$WIZARD" = 0 ] || set -- "$@" --wizard
  [ "$BUILD" = 0 ] || set -- "$@" --build
  [ "$DRY" = 0 ] || set -- "$@" --dry-run
  exec bash "$ROOT/install/server-docker.sh" "$@"
fi

cd "$DIR"

# -------------------------------------------------------------- configuration
# Value of an active line of .env (empty if missing or commented out).
value() { if [ -f .env ]; then sed -n "s/^$1=//p" .env | tail -1; fi; }
# Writes a variable only where needed: active line, commented line or at the end.
put() {
  if [ "$DRY" = 1 ]; then info ".env: $1"; return; fi
  local tmp; tmp="$(mktemp ./.env.XXXXXX)"
  awk -v k="$1" -v v="$2" '
    { line[NR] = $0; if (index($0, k "=") == 1) on = NR
      if (index($0, "# " k "=") == 1) off = NR }
    END { at = on ? on : off
      for (i = 1; i <= NR; i++) print (i == at ? k "=" v : line[i])
      if (!at) print k "=" v }' .env > "$tmp"
  # `cat` and not `mv`: the file's owner and permissions stay.
  cat "$tmp" > .env
  rm -f "$tmp"
  info ".env: $1"
}

# ----------------------------------------------------------- guided procedure
# For each step: label_X (name), value_X (what holds now), step_X (the question; 1 = back).
label_port() { txt "Porta del server" "Server port"; }
value_port() { printf '%s' "$PORT"; }
step_port() {
  ask_option "$(label_port)" "$(txt "L'ultima parte dell'indirizzo da aprire nel browser. Va cambiata solo se la 8750 è già usata da un altro programma." \
    "The last part of the address to open in the browser. Change it only if 8750 is already used by another program.")" "$PORT" --port
}
label_recordings() { txt "Registrazioni" "Recordings"; }
value_recordings() { if [ "${RECORDINGS:-default}" = default ]; then printf '%s' "$DIR/data/recordings"; else printf '%s' "$RECORDINGS"; fi; }
step_recordings() {
  local now=inside dir=/mnt/recordings
  [ "${RECORDINGS:-default}" = default ] || now=other dir="$RECORDINGS"
  if [ -f "$OVERRIDE" ] && ! ours_override; then return 0; fi # written by whoever uses the server
  while :; do
    ui_menu "$(txt "Dove salvare le registrazioni" "Where to save the recordings")" \
      "$(txt "Con le registrazioni in un'altra cartella, il backup di server/ resta piccolo ma non le comprende." \
        "With the recordings in another folder, the backup of server/ stays small but does not include them.")" "$now" \
      inside "$(txt "Insieme ai dati del server (la più semplice)" "With the server data (the simplest)")" \
      other "$(txt "In un'altra cartella…" "In another folder…")" || return 1
    now="$VALUE"
    if [ "$now" = inside ]; then RECORDINGS=default; return 0; fi
    if ask_option "$(txt "Cartella delle registrazioni" "Recordings folder")" \
      "$(txt "Il percorso completo, per esempio /mnt/recordings. Se non c'è la creo." "The full path, for example /mnt/recordings. It is created if missing.")" \
      "$dir" --recordings; then return 0; fi
  done
}
label_zone() { txt "Fuso orario" "Time zone"; }
value_zone() { printf '%s' "$ZONE"; }
step_zone() {
  ask_option "$(label_zone)" "$(txt "Conta per l'ora delle registrazioni. Per esempio Europe/Rome." "It matters for recording times. For example Europe/Rome.")" "$ZONE" --timezone
}
label_worldlive() { printf 'WorldLiveTV'; }
value_worldlive() { if [ "$WLTV" = 1 ]; then txt Sì Yes; else printf No; fi; }
step_worldlive() {
  [ -z "$(value PALINSESTRA_WLTV_URL)" ] || { WLTV=1; return 0; } # chosen in the past: it stays
  ui_yes "$(txt "Canali WorldLiveTV" "WorldLiveTV channels")" \
    "$(txt "Aggiunge il componente che apre le playlist WorldLiveTV. Se non sai che cosa sono, rispondi No: si aggiunge anche dopo." \
      "Adds the component that opens the WorldLiveTV playlists. If you do not know them answer No: it can be added later.")" "$WLTV" || return 1
  WLTV="$VALUE"
}
ours_override() { [ -f "$OVERRIDE" ] && grep -qF "$OVERRIDE_MARK" "$OVERRIDE"; }
# old_folder NAME: the folder chosen in the past with --NAME.
old_folder() { if ours_override; then sed -n "s|^ *- \(/.*\):/data/$1\(:.*\)\{0,1\}\$|\1|p" "$OVERRIDE"; fi; }
if [ "$WIZARD" = 1 ]; then
  # shellcheck source=install/wizard.sh
  . "$ROOT/install/wizard.sh"
  wizard_start
  [ -n "$PORT" ] || PORT="$(value PALINSESTRA_PORT)"
  PORT="${PORT:-8750}"
  [ -n "$ZONE" ] || ZONE="$(value TZ)"
  [ -n "$ZONE" ] || ZONE="$(cat /etc/timezone 2>/dev/null || readlink /etc/localtime 2>/dev/null | sed 's|.*/zoneinfo/||')"
  case "$ZONE" in "" | Etc/UTC | UTC) ZONE=Europe/Rome ;; esac
  RECORDINGS="${RECORDINGS:-$(old_folder recordings)}"
  [ -z "$(value PALINSESTRA_WLTV_URL)" ] || WLTV=1
  # shellcheck disable=SC2034 # wizard.sh uses it
  WIZARD_MORE=()
  wizard_run recordings port zone worldlive
fi

FROM="$ROOT" # where the program comes from
if [ "$PACKAGE" = 0 ] && [ "$BUILD" = 0 ]; then
  code=0 target="$DIR/package"
  if [ "$DRY" = 1 ]; then target="$(mktemp -d)"; fi
  ready_made "$target" || code=$?
  if [ "$DRY" = 1 ]; then rm -rf "$target"; fi
  case "$code" in
    0) FROM="$DIR/package" ;;
    3) info "L'ultima release non ce l'ha per questo computer: lo compilo." "The latest release has none for this computer: building it." ;;
    4) newer_here
      # The program stays; the options are applied all the same.
      FROM="" ;;
    *) exit 1 ;;
  esac
fi

say "1/3 · Configurazione in $DIR" "1/3 · Configuration in $DIR"
if [ -f .env ]; then
  info ".env c'è già: lo tengo" ".env is already there: keeping it"
  first=0
else
  info "Creo .env (dati dell'utente $OWNER_UID:$OWNER_GID)" "Creating .env (data owned by user $OWNER_UID:$OWNER_GID)"
  first=1
  if [ "$DRY" = 0 ]; then
    cp .env.example .env
    chmod 600 .env
    if [ "$(id -u)" = 0 ]; then chown "$OWNER_UID:$OWNER_GID" .env; fi
  fi
  put PUID "$OWNER_UID"
  put PGID "$OWNER_GID"
fi
# For those who then use `docker compose` by hand: the same program.
build="$(value PALINSESTRA_BUILD)"
if [ "$FROM" = "$DIR/package" ]; then build=./package; elif [ "$BUILD" = 1 ]; then build=..; elif [ -n "$FROM" ]; then build=""; fi
if [ "$build" != "$(value PALINSESTRA_BUILD)" ]; then put PALINSESTRA_BUILD "$build"; fi
if [ -n "$PORT" ]; then put PALINSESTRA_PORT "$PORT"; fi
if [ -n "$ZONE" ]; then put TZ "$ZONE"; fi
# Language of the messages in the log and of the names the server gives; the pages follow the browser.
if [ "$first" = 1 ]; then put PALINSESTRA_LANG "$UI_LANG"; fi
PORT="${PORT:-$(value PALINSESTRA_PORT)}"
PORT="${PORT:-8750}"

if [ "$WLTV" = 1 ]; then
  if [ -z "$(value PALINSESTRA_WLTV_URL)" ]; then put PALINSESTRA_WLTV_URL http://wltv:8765; fi
  if [ -z "$(value PALINSESTRA_WLTV_TOKEN)" ]; then
    put PALINSESTRA_WLTV_TOKEN "$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')"
  fi
elif [ -n "$(value PALINSESTRA_WLTV_URL)" ]; then
  WLTV=1 # chosen in the past: an update does not turn it off
fi

RUN_UID="$(value PUID)"; RUN_UID="${RUN_UID:-$OWNER_UID}"
RUN_GID="$(value PGID)"; RUN_GID="${RUN_GID:-$OWNER_GID}"
for d in data secrets data-wltv; do
  if [ -d "$d" ]; then info "$d/ c'è già: la tengo" "$d/ is already there: keeping it"; continue; fi
  run mkdir "$d"
  if [ "$(id -u)" = 0 ]; then run chown "$RUN_UID:$RUN_GID" "$d"; fi
done
[ "$DRY" = 1 ] || chmod 700 secrets 2>/dev/null || true

# Folders elsewhere: Docker reads this second file by itself. The one written by hand is not
# touched.
can_use() { # FOLDER read|write
  local do=(touch "$1/.palinsestra-test-$$")
  [ "$2" = write ] || do=(test -r "$1" -a -x "$1")
  if [ "$(id -u)" = 0 ]; then setpriv --reuid "$RUN_UID" --regid "$RUN_GID" --clear-groups "${do[@]}" 2>/dev/null || return 1
  elif [ "$(id -u)" = "$RUN_UID" ]; then "${do[@]}" 2>/dev/null || return 1
  else return 1; fi
  rm -f "$1/.palinsestra-test-$$"
}
VOLUMES="" changed=0
# link_folder NAME FOLDER read|write TITLE ENGLISH-TITLE
link_folder() {
  local old dir="$2"; old="$(old_folder "$1")"
  [ -n "$dir" ] || dir="$old"
  if [ "$dir" = default ]; then
    [ -n "$old" ] || return 0
    changed=1
    info "$4: di nuovo in $DIR/data/$1; i file di prima restano in $old" "$5: back in $DIR/data/$1; the previous files stay in $old"
    return 0
  fi
  [ -n "$dir" ] || return 0
  if [ "$dir" != "$old" ]; then
    changed=1
    if [ -f "$OVERRIDE" ] && ! ours_override; then
      die "$DIR/$OVERRIDE l'hai scritto tu e non lo tocco. Aggiungi tu la riga, sotto volumes:  - $dir:/data/$1" \
        "You wrote $DIR/$OVERRIDE yourself, so it is left alone. Add this line under volumes:  - $dir:/data/$1"
    fi
    if [ ! -d "$dir" ]; then
      run mkdir -p "$dir" || die "Non riesco a creare $dir: creala tu, oppure rilancia con sudo." \
        "Cannot create $dir: create it yourself, or run this again with sudo."
      if [ "$(id -u)" = 0 ]; then run chown "$RUN_UID:$RUN_GID" "$dir"; fi
    fi
    if [ "$DRY" = 0 ]; then
      can_use "$dir" "$3" || die "Il server non potrebbe usare $dir: è l'utente numero $RUN_UID. Come rimediare: docs/guide/mount-point.md, «I permessi»" \
        "The server could not use $dir: it is user number $RUN_UID. How to fix it: docs/guide/en/mount-points.md, “The permissions”"
      if [ -d "data/$1" ] && [ -n "$(ls -A "data/$1" 2>/dev/null)" ]; then
        info "! I file di prima restano in $DIR/data/$1. Per ritrovarli nella pagina, spostali in $dir" \
          "! The previous files stay in $DIR/data/$1. To see them in the page, move them to $dir"
      fi
    fi
  fi
  info "$4: $dir" "$5: $dir"
  [ "$3" = write ] && dir="$dir:/data/$1" || dir="$dir:/data/$1:ro"
  VOLUMES="$VOLUMES      - $dir"$'\n'
}
link_folder recordings "$RECORDINGS" write "Registrazioni" "Recordings"
link_folder backups "$BACKUPS" write "Copie di sicurezza" "Backups"
link_folder playlists "$PLAYLISTS" read "File di playlist" "Playlist files"
if [ "$changed" = 1 ]; then
  if [ -z "$VOLUMES" ]; then run rm -f "$OVERRIDE"
  elif [ "$DRY" = 0 ]; then
    printf '%s\nservices:\n  palinsestra:\n    volumes:\n%s' "$OVERRIDE_MARK" "$VOLUMES" >"$OVERRIDE"
    if [ "$(id -u)" = 0 ]; then chown "$OWNER_UID:$OWNER_GID" "$OVERRIDE"; fi
  fi
fi

# ------------------------------------------------------- earlier volumes
# The project's compose file has never used volumes, but whoever started the image by hand or
# changed its configuration may have the data in a Docker volume. Its content is copied into the
# folders, with the container stopped; the volume stays where it is, as a safety copy.
is_empty() { [ ! -d "$1" ] || [ -z "$(ls -A "$1" 2>/dev/null)" ]; }
# in_volume VOLUME FOLDER COMMAND: runs it as root with the volume in /da (read-only) and the folder in /a.
in_volume() {
  docker run --rm --user 0:0 --network none --entrypoint sh -v "$1:/da:ro" -v "$DIR/$2:/a:Z" palinsestra-server -c "$3"
}
import_volumes() {
  local id image volume target folder was
  for id in $(docker ps -aq); do
    image="$(docker inspect -f '{{.Config.Image}}' "$id")"
    case "$image" in palinsestra-server | palinsestra-server:* | palinsestra-wltv | palinsestra-wltv:*) ;; *) continue ;; esac
    while IFS=' ' read -r volume target; do
      case "$image $target" in
        palinsestra-server*' /data') folder=data ;;
        palinsestra-server*' /secrets') folder=secrets ;;
        palinsestra-wltv*' /data') folder=data-wltv ;;
        *) continue ;;
      esac
      say "Trovati dati in un volume di Docker ($volume)" "Found data in a Docker volume ($volume)"
      if ! is_empty "$folder"; then
        info "! $DIR/$folder contiene già qualcosa: uso quella e non tocco il volume." \
          "! $DIR/$folder already contains something: using that and leaving the volume alone."
        continue
      fi
      info "Li copio in $DIR/$folder" "Copying them to $DIR/$folder"
      [ "$DRY" = 0 ] || continue
      # With the container stopped the copy is consistent, SQLite database included.
      was="$(docker inspect -f '{{.State.Running}}' "$id")"
      docker stop "$id" >/dev/null
      # .copia is the name used until 30/12/2026.
      if [ -d "$folder.copia" ] && [ ! -e "$folder.copy" ]; then mv "$folder.copia" "$folder.copy"; fi
      # First in a temporary folder: if it is interrupted halfway, next time it starts again.
      if ! mkdir -p "$folder.copy" || ! in_volume "$volume" "$folder.copy" "set -e
          find /a -mindepth 1 -delete; cp -a /da/. /a/
          sums() { cd \"\$1\"; find . -type f -exec sha256sum {} + | sort -k 2; }
          [ \"\$(sums /da)\" = \"\$(sums /a)\" ]; chown -R $RUN_UID:$RUN_GID /a" ||
        { [ -d "$folder" ] && ! rmdir "$folder"; } || ! mv "$folder.copy" "$folder"; then
        [ "$was" = false ] || docker start "$id" >/dev/null || true
        die "La copia non è riuscita o non è uguale all'originale: non ho cambiato nulla, i dati sono ancora nel volume $volume." \
          "The copy failed or differs from the original: nothing was changed, the data is still in volume $volume."
      fi
      info "✓ Copiati e ricontrollati uno per uno" "✓ Copied and checked one by one"
      moved="$moved $volume" old="$old $id"
      # The previous container must not restart and take the port.
      docker update --restart no "$id" >/dev/null 2>&1 || true
    done <<LIST
$(docker inspect -f '{{range .Mounts}}{{if eq .Type "volume"}}{{.Name}} {{.Destination}}{{println}}{{end}}{{end}}' "$id")
LIST
  done
}
moved="" old=""
# put_back: the version that worked and its archives. Between the moment it is switched off and the one the new version
# answers, whatever stops this script (full disk, Ctrl+C) ends here too.
stopped=0 started=""
put_back() {
  stopped=0
  docker compose stop palinsestra >/dev/null 2>&1 || true
  restore_archives data
  docker tag "$IMAGE:previous" "$IMAGE" || true
  docker compose ${PROFILE[@]+"${PROFILE[@]}"} up -d >/dev/null 2>&1 || true
}
finish() {
  local code=$?
  trap '' INT TERM HUP
  if [ "$stopped" = 1 ] && [ -n "$started" ] && [ -d data/db ] && [ ! -d data/db.before-update ]; then
    # It may already have upgraded the archives, and there was no room for a copy: the previous one could not read them.
    say "Non ho aspettato che la versione nuova rispondesse: è accesa e sta ancora lavorando." \
      "Stopped waiting for the new version to answer: it is on and still working." >&2 || true
  elif [ "$stopped" = 1 ]; then
    put_back || true
    say "L'installazione si è interrotta: il server è di nuovo acceso con la versione di prima e i suoi dati." \
      "The installation was interrupted: the server is running again with the previous version and its data." >&2 || true
  fi
  exit "$code"
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

# ---------------------------------------------------------------------- start
if [ "$PACKAGE" = 1 ] || [ "$FROM" != "$ROOT" ]; then
  say "2/3 · Preparo e avvio" "2/3 · Preparing and starting"
else
  say "2/3 · Compilo e avvio (la prima volta possono volerci diversi minuti)" \
    "2/3 · Building and starting (the first time this can take several minutes)"
fi
PROFILE=()
[ "$WLTV" = 0 ] || PROFILE=(--profile wltv)
# --pull: the base images (Dart, Debian) are the up-to-date ones too.
# Which version it is and how to update it: the administration page shows it (see server/Dockerfile).
PALINSESTRA_INSTALL="$(server_origin "${FROM:-$ROOT}" docker "$ROOT/install/server-docker.sh --update")"
export PALINSESTRA_INSTALL
# The version that works stays at hand until the new one answers.
IMAGE=palinsestra-server
previous=0
if [ "$DRY" = 0 ] && docker image inspect "$IMAGE" >/dev/null 2>&1 && [ -n "$(docker compose ps -aq palinsestra 2>/dev/null)" ]; then
  docker tag "$IMAGE" "$IMAGE:previous" && previous=1
fi
if [ -n "$FROM" ]; then
  work "Preparo l'immagine" "Preparing the image" docker compose ${PROFILE[@]+"${PROFILE[@]}"} build --pull ||
    fail "L'immagine non si è preparata." "The image could not be prepared."
fi
import_volumes
if [ "$previous" = 1 ]; then
  # From here to the end even if the connection drops: halfway the server would be off.
  trap '' HUP
  stopped=1
  work "Metto da parte gli archivi" "Setting the archives aside" docker compose stop palinsestra || true
  save_archives data
fi
started="$(date +%s)" # only the lines of the new version are shown, if it does not answer
on=1
work "Avvio il server" "Starting the server" docker compose ${PROFILE[@]+"${PROFILE[@]}"} up -d || on=0
if [ "$on" = 0 ] && [ "$(docker inspect -f '{{.State.Running}}' "$(docker compose ps -aq palinsestra 2>/dev/null)" 2>/dev/null)" = true ]; then
  # Only the other component: the server goes on without it.
  on=1
  info "! Il componente WorldLiveTV non è partito. Il resto funziona." "! The WorldLiveTV component did not start. The rest works."
  details
fi
[ "$on$previous" != 00 ] || fail "Il server non si avvia." "The server does not start."
[ "$DRY" = 0 ] || { say "Era solo una prova: non ho cambiato nulla." \
  "This was only a dry run: nothing was changed."; exit 0; }

say "3/3 · Controllo che risponda" "3/3 · Checking that it responds"
# answers: waits for the server, up to ten minutes as long as it is working: upgrading the archives on a
# slow disk can take a while. It gives up early if the server keeps falling. $why says what went wrong.
why=""
why_not() { [ -z "$LOG" ] || tail -c "+$WORK_FROM" "$LOG" | tr '\r' '\n' | grep -i 'error' | tail -n 1 | cut -c 1-300; }
answers() {
  local n=0 id begin=$SECONDS told=0 minutes
  while [ $((SECONDS - begin)) -lt 600 ]; do
    n=$((n + 1))
    if docker compose exec -T palinsestra /opt/palinsestra/bin/palinsestra_server healthcheck >/dev/null 2>&1; then return 0; fi
    id="$(docker compose ps -aq palinsestra 2>/dev/null)"
    if [ "$n" -ge 15 ] && { [ -z "$id" ] || [ "$(docker inspect -f '{{.RestartCount}}' "$id")" -ge 3 ]; }; then
      why="$(txt "il server si è chiuso da solo più volte: il perché è nelle righe qui sopra" \
        "the server closed by itself several times: the lines above say why")"
      return 1
    fi
    minutes=$(((SECONDS - begin) / 60))
    if [ "$minutes" -gt "$told" ]; then
      told=$minutes
      info "… il server è acceso ma non risponde ancora: aspetto (minuto $minutes di 10)" \
        "… the server is on but does not answer yet: waiting (minute $minutes of 10)"
    fi
    sleep 2
  done
  why="$(txt "il server è rimasto acceso 10 minuti senza rispondere: l'ultima riga qui sopra dice a che punto era" \
    "the server stayed on for 10 minutes without answering: the last line above says how far it got")"
  return 1
}
# Docker may have refused to start it (a port already taken, a folder that is gone): then there is nothing to wait for.
if [ "$on" = 0 ]; then
  why="$(txt "Docker non lo avvia. $(why_not)" "Docker does not start it. $(why_not)")"
fi
if [ "$on" = 0 ] || ! answers; then
  docker compose logs --since "$started" --tail 40 palinsestra >&2 || true
  say "Motivo: $why" "Reason: $why"
  if [ "$previous" = 1 ]; then
    say "La versione nuova non parte: rimetto quella di prima" "The new version does not start: putting the previous one back"
    put_back
    if answers; then
      docker rmi "$IMAGE:previous" >/dev/null 2>&1 || true
      die "Aggiornamento non riuscito, qui sopra c'è il motivo. Il server è di nuovo acceso con la versione di prima e i suoi dati." \
        "Update failed, the reason is shown above. The server is running again with the previous version and its data."
    fi
  fi
  die "Il server non risponde: qui sopra ci sono le sue ultime righe. Vedi docs/guide/problemi.md" \
    "The server is not responding: its last lines are shown above. See docs/guide/en/troubleshooting.md"
fi

stopped=0
[ "$previous" = 0 ] || docker rmi "$IMAGE:previous" >/dev/null 2>&1 || true
drop_archives data
ip="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
say "✓ Palinsestra Server è acceso" "✓ Palinsestra Server is running"
info "Apri dal browser:  http://${ip:-indirizzo-di-questo-computer}:$PORT" \
  "Open in your browser:  http://${ip:-address-of-this-computer}:$PORT"
if [ -s data/server-token ] && [ -r data/server-token ]; then
  info "Token per entrare: $(cat data/server-token)" "Sign-in token: $(cat data/server-token)"
else
  info "Token per entrare: sudo cat $DIR/data/server-token" "Sign-in token: sudo cat $DIR/data/server-token"
fi
info "Il token è una password: non condividerlo, e non aprire la porta $PORT sul router." \
  "The token is a password: do not share it, and do not open port $PORT on your router."
if [ "$first" = 0 ]; then info "Impostazioni e dati di prima sono rimasti al loro posto." \
  "Your previous settings and data are still in place."; fi
if docker compose config 2>/dev/null | grep -q '^ *type: volume'; then
  info "! In docker-compose.override.yml c'è ancora un volume di Docker: sostituiscilo con una cartella, altrimenti il server continua a usare quello." \
    "! docker-compose.override.yml still has a Docker volume: replace it with a folder, otherwise the server keeps using it."
elif [ -n "$moved" ]; then
  info "I dati di prima sono anche nel vecchio volume, che non serve più. Controlla che ci sia tutto; poi, per toglierlo:" \
    "The previous data is also in the old volume, which is no longer needed. Check that everything is there; then, to remove it:"
  for id in $old; do if docker inspect "$id" >/dev/null 2>&1; then info "  docker rm $id"; fi; done
  info "  docker volume rm$moved"
fi
info "Adesso: docs/guide/usare-server.md" "Next: docs/guide/en/using-the-server.md"
