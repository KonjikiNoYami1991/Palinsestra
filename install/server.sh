#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
#
# Installs the ready-made Palinsestra Server of the latest release, without building anything: it downloads
# the package, checks its sha256 and starts the install script it contains. Run again, it updates.
#
#   curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/server.sh | sudo bash
#                                  Debian and Ubuntu with systemd: computer, virtual machine, LXC container
#   … | bash -s -- --docker        with Docker, in ~/palinsestra-server
#   … | sudo bash -s -- --help     the other options: port, folders, WorldLiveTV, uninstalling
#
# Used by the other scripts too: `server.sh --fetch linux|docker FOLDER` only downloads and unpacks. It ends with
# 3 if the latest release has no package for this computer, 4 if the installed server is newer than the release.
#
# It stands alone (it does not use comune.sh). Everything is in functions: a download cut halfway runs nothing, and
# an update can replace this very file.
set -euo pipefail

REPO=https://github.com/KonjikiNoYami1991/Palinsestra
# Another address is only for the tests.
BASE="${PALINSESTRA_RELEASE_URL:-$REPO/releases/latest/download}"
LINUX_DIR=/opt/palinsestra-server
TMP="" NEW=""
UI_LANG=en

txt() { if [ "$UI_LANG" = it ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }
say() { printf '  %s\n' "$(txt "$@")"; }
die() { printf '\n✗ %s\n' "$(txt "$@")" >&2; exit 1; }
# shellcheck disable=SC2317
clean() { [ -z "$TMP" ] || rm -rf "$TMP"; [ -z "$NEW" ] || rm -rf "$NEW"; }

choose_lang() {
  local wanted="${PALINSESTRA_LANG:-}"
  while [ $# -gt 0 ]; do
    case "$1" in --lang | --lingua) wanted="${2:-}" ;; esac
    shift
  done
  [ -n "$wanted" ] || wanted="${LANGUAGE:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}"
  case "$wanted" in it | it[_.:@-]*) UI_LANG=it ;; *) UI_LANG=en ;; esac
}

json() { sed -n "s/.*\"$1\": *\"\([^\"]*\)\".*/\1/p" | head -1; } # json NAME: a text of a file on one line

# installed_date KIND: when the installed server was written, empty if there is none or it is unknown.
installed_date() {
  case "$1" in
    linux) [ ! -f /opt/palinsestra/install.json ] || json date </opt/palinsestra/install.json ;;
    docker) docker run --rm --network none --entrypoint cat palinsestra-server /opt/palinsestra/install.json 2>/dev/null | json date || true ;;
  esac
}

# fetch KIND FOLDER: the package of the latest release in FOLDER. What the server wrote there stays.
fetch() {
  local kind="$1" dir="$2" arch file expected got installed part
  case "$(uname -s)-$(uname -m)" in
    Linux-x86_64 | Linux-amd64) arch=x64 ;;
    Linux-aarch64 | Linux-arm64) arch=arm64 ;;
    # Docker on a Mac or on Windows runs the Linux image of the same processor.
    *-arm64 | *-aarch64) arch=arm64 ;;
    *-x86_64 | *-amd64) arch=x64 ;;
    *) return 3 ;;
  esac
  file="palinsestra-server-linux-$arch.tar.gz"
  TMP="$(mktemp -d)" || full
  trap clean EXIT
  download "$TMP/sums" SHA256SUMS.txt ||
    die "The latest release cannot be read: check the connection and try again. The files are here: $REPO/releases/latest" \
      "Non riesco a leggere l'ultima release: controlla la connessione e riprova. I file sono qui: $REPO/releases/latest"
  expected="$(tr -d '\r' <"$TMP/sums" | sed -n "s/^\([0-9a-f]\{64\}\) [ *]*$file\$/\1/p")"
  [ -n "$expected" ] || return 3
  say "Downloading Palinsestra Server…" "Scarico Palinsestra Server…"
  download "$TMP/$file" "$file" ||
    die "The download did not succeed: check the connection and try again. Nothing was changed." \
      "Lo scaricamento non è riuscito: controlla la connessione e riprova. Non ho cambiato nulla."
  if command -v sha256sum >/dev/null 2>&1; then got="$(sha256sum "$TMP/$file")"; else got="$(shasum -a 256 "$TMP/$file")"; fi
  [ "${got%% *}" = "$expected" ] ||
    die "The downloaded file is not the expected one (different sha256): thrown away. Nothing was changed." \
      "Il file scaricato non è quello atteso (sha256 diverso): l'ho buttato. Non ho cambiato nulla."
  # Beside the version in use, which is touched only when the new one is complete: a full disk or an interruption
  # leaves a server that works. Every step has its `||`, because the caller's own switches off `set -e` in here.
  NEW="$dir/.new"
  mkdir -p "$dir" && rm -rf "$NEW" && mkdir "$NEW" && tar -xzf "$TMP/$file" -C "$NEW" --no-same-owner || full "$dir"
  installed="$(installed_date "$kind")"
  # An older version could not read the archives of a newer one.
  if [ -n "$installed" ] && older "$(json date <"$NEW/release.json")" "$installed"; then return 4; fi
  # Only the parts of the package are replaced: with Docker the data are in server/.
  mkdir -p "$dir/server" || full "$dir"
  # With sudo the files with Docker stay of whoever ran it, folders included: the next update may come without sudo.
  if [ "$kind" = docker ] && [ "$(id -u)" = 0 ] && [ -n "${SUDO_UID:-}" ]; then
    chown -R "$SUDO_UID:${SUDO_GID:-$SUDO_UID}" "$NEW" && chown "$SUDO_UID:${SUDO_GID:-$SUDO_UID}" "$dir" "$dir/server" || true
  fi
  for part in "$NEW"/server/* "$NEW"/server/.[!.]* "$NEW"/*; do
    part="${part#"$NEW/"}"
    case "$part" in server | 'server/.[!.]*') continue ;; server/*) ;; *) rm -rf "${dir:?}/$part" ;; esac
    mv -f "$NEW/$part" "$dir/$part" || die "Could not write in $dir: run the same command again." \
      "Non riesco a scrivere in $dir: rilancia lo stesso comando."
  done
  rm -rf "$NEW"
  say "✓ Version $(json version <"$dir/release.json"), downloaded and verified" \
    "✓ Versione $(json version <"$dir/release.json"), scaricata e verificata"
}

# full [FOLDER]: there is no room, or it cannot be written. Called before anything in use is touched.
full() {
  if [ -d "${1:-}" ] && [ ! -w "$1" ]; then
    die "$1 belongs to another user: run the same command with sudo. Nothing was changed." \
      "$1 è di un altro utente: rilancia lo stesso comando con sudo. Non ho cambiato nulla."
  fi
  die "There is not enough space${1:+ for $1}, or it cannot be written to: make room and run the same command again. Nothing was changed." \
    "Non c'è abbastanza spazio${1:+ per $1}, oppure non ci si può scrivere: libera un po' di posto e rilancia lo stesso comando. Non ho cambiato nulla."
}
download() { # FILE NAME: from the release
  local code=0
  curl -fsSL --retry 3 -o "$1" "$BASE/$2" || code=$?
  [ "$code" != 23 ] || full "${TMPDIR:-/tmp}" # curl could not write
  return "$code"
}

older() { # DATE DATE: the first is before the second. Without GNU date they count as not older.
  local a b
  a="$(date -d "$1" +%s 2>/dev/null)" && b="$(date -d "$2" +%s 2>/dev/null)" || return 1
  [ "$a" -lt "$b" ]
}

# start SCRIPT...: in place of this one. The questions of --wizard and --uninstall come from the terminal, because the
# input here is this script.
start() {
  if (: </dev/tty) 2>/dev/null; then exec bash "$@" </dev/tty; fi
  exec bash "$@" </dev/null
}

main() {
  local kind=linux dir="" code=0 options=() remove=0 here
  choose_lang "$@"
  if [ "${1:-}" = --fetch ]; then
    fetch "$2" "$3" || exit $?
    exit 0
  fi
  while [ $# -gt 0 ]; do
    case "$1" in
      --docker) kind=docker ;;
      --uninstall | --disinstalla) remove=1; options+=("$1") ;;
      # Downloading the latest version is what this command always does.
      --update | --aggiorna) ;;
      *) options+=("$1") ;;
    esac
    shift
  done
  if [ "$kind" = linux ]; then
    dir="$LINUX_DIR"
    [ "$(id -u)" = 0 ] || die "Administrator rights are needed: put sudo before bash, as in the guide." \
      "Servono i permessi di amministratore: metti sudo davanti a bash, come nella guida."
    command -v apt-get >/dev/null 2>&1 ||
      die "This command is for Debian and Ubuntu. On other systems use Docker: add -s -- --docker" \
        "Questo comando è per Debian e Ubuntu. Su altri sistemi usa Docker: aggiungi -s -- --docker"
  else
    command -v docker >/dev/null 2>&1 || die "Docker is missing: https://docs.docker.com/engine/install/" \
      "Manca Docker: https://docs.docker.com/engine/install/"
    docker info >/dev/null 2>&1 || die "Docker is not responding: it is off, or your user is not allowed to use it (then put sudo before bash)." \
      "Docker non risponde: è spento, oppure il tuo utente non può usarlo (allora metti sudo davanti a bash)."
    # A server already here keeps its folder, because its data are inside.
    here="$(docker ps -aq --filter label=com.docker.compose.service=palinsestra --filter ancestor=palinsestra-server | head -1)"
    [ -z "$here" ] || dir="$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$here")"
    dir="${dir%/server}"
    [ -n "$dir" ] && [ -f "$dir/install/server-docker.sh" ] || dir="${PALINSESTRA_SERVER_DIR:-$(eval "printf '%s' ~${SUDO_USER:-}")/palinsestra-server}"
    if [ "$remove" = 1 ]; then
      [ -f "$dir/server/docker-compose.yml" ] || die "There is no server in $dir." "In $dir non c'è un server."
      (cd "$dir/server" && docker compose --profile wltv down)
      say "Removed. Your data is still in $dir/server: if you no longer need it, delete the folder." \
        "Rimosso. I tuoi dati restano in $dir/server: se non ti servono più, elimina la cartella."
      return
    fi
    if [ -e "$dir/.git" ]; then
      # Cloned with git: its own script goes on from there, with the data where they are.
      options+=(--update)
      start "$dir/install/server-docker.sh" ${options[@]+"${options[@]}"}
    fi
  fi
  if [ "$remove" = 1 ]; then
    [ -f "$dir/install/server-$kind.sh" ] || die "There is no server installed with this command in $dir." "In $dir non c'è un server installato con questo comando."
  else
    fetch "$kind" "$dir" || code=$?
    case "$code" in
      0) ;;
      3) die "The latest release has no ready-made server for this computer. How to build it: $REPO/blob/main/docs/guide/en/install-server.md" \
        "L'ultima release non ha un server pronto per questo computer. Come compilarlo: $REPO/blob/main/docs/guide/installare-server.md" ;;
      4) die "The server installed here is newer than the latest release: leaving it as it is. Run this command again when the next version comes out." \
        "Il server installato qui è più recente dell'ultima release: lo lascio com'è. Rilancia questo comando quando esce la prossima versione." ;;
      *) exit "$code" ;;
    esac
  fi
  clean
  trap - EXIT
  start "$dir/install/server-$kind.sh" ${options[@]+"${options[@]}"}
}

main "$@"
