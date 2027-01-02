# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
# shellcheck shell=bash
#
# Parts shared by the scripts: message language (Italian or English), printing, confirmations. It is
# not run by itself. Compatible with macOS's bash 3.2.

YES=0 DRY=0

# Parameters have English names. The scripts still accept the earlier Italian ones, for commands
# already saved.

# choose_lang OPTIONS...: sets UI_LANG (it, en). --lang wins, then PALINSESTRA_LANG, then the system
# language; if it is not Italian, English is used.
choose_lang() {
  local wanted="${PALINSESTRA_LANG:-}"
  while [ $# -gt 0 ]; do
    case "$1" in
      --lang | --lingua)
        case "${2:-}" in
          it | en) wanted="$2" ;;
          *) echo "$1: it / en" >&2; exit 64 ;;
        esac
        # It also applies to the script that restarts after an update.
        export PALINSESTRA_LANG="$wanted" ;;
    esac
    shift
  done
  if [ -z "$wanted" ] && [ "$(uname -s)" = Darwin ]; then
    # On a Mac the terminal's variables may not follow the language chosen in Settings.
    wanted="$(defaults read -g AppleLanguages 2>/dev/null | tr -d ' ",()' | grep -m1 . || true)"
  fi
  [ -n "$wanted" ] || wanted="${LANGUAGE:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}"
  case "$wanted" in it | it[_.:@-]*) UI_LANG=it ;; *) UI_LANG=en ;; esac
}
UI_LANG=en
choose_lang "$@"

# Every message is written in both languages, first Italian and then English.
txt() { if [ "$UI_LANG" = it ]; then printf '%s' "$1"; else printf '%s' "${2-$1}"; fi; }
info() { printf '  %s\n' "$(txt "$@")"; }
say() { printf '\n\033[1m%s\033[0m\n' "$(txt "$@")"; }
die() { printf '\n✗ %s\n' "$(txt "$@")" >&2; exit 1; }
# shellcheck disable=SC2317
unknown_option() {
  printf '%s\n' "$(txt "Opzione sconosciuta: $1 (vedi --help)" "Unknown option: $1 (see --help)")" >&2
  exit 64
}

# Install log. With the log open only the steps stay on screen, in plain words: the commands and
# everything they say (warnings included) end up there. Without it, everything is shown.
LOG=""
# start_log FILE: opens the log. The script that restarts after an update continues the same file.
start_log() {
  [ "$DRY" = 0 ] || return 0
  if [ -n "${PALINSESTRA_LOG:-}" ] && [ -w "$PALINSESTRA_LOG" ]; then LOG="$PALINSESTRA_LOG"; return 0; fi
  mkdir -p "$(dirname "$1")" 2>/dev/null && : 2>/dev/null >"$1" || return 0
  LOG="$1"
  export PALINSESTRA_LOG="$LOG"
  printf 'Palinsestra · %s · %s\n' "$(date '+%F %T')" "$(uname -srm)" >>"$LOG"
}
# run COMMAND...: short jobs. The command is written to the log, errors are shown.
run() {
  if [ "$DRY" = 1 ] || [ -z "$LOG" ]; then
    printf '  $ %s\n' "$*"
    [ "$DRY" = 1 ] || "$@"
    return
  fi
  printf '$ %s\n' "$*" >>"$LOG"
  "$@"
}
# work ITALIAN ENGLISH COMMAND...: long or chatty jobs. On screen only the sentence and the time
# passing. Returns the command's code: the caller uses `fail`, or explains what will be missing.
WORK_FROM=1
work() {
  local text code=0 start="$SECONDS" ticker
  text="$(txt "$1" "$2")"
  shift 2
  if [ "$DRY" = 1 ]; then printf '  %s\n  $ %s\n' "$text" "$*"; return 0; fi
  if [ -z "$LOG" ]; then printf '  %s…\n' "$text"; "$@"; return; fi
  printf '\n### %s · %s\n$ %s\n' "$(date '+%T')" "$text" "$*" >>"$LOG"
  WORK_FROM="$(($(wc -c <"$LOG") + 1))"
  if [ -t 1 ]; then work_clock "$text" "$start" & else
    printf '  %s…\n' "$text"
    work_minutes "$start" &
  fi
  ticker=$!
  "$@" >>"$LOG" 2>&1 || code=$?
  kill "$ticker" 2>/dev/null || true
  wait "$ticker" 2>/dev/null || true
  [ ! -t 1 ] || printf '\r\033[K'
  if [ "$code" = 0 ]; then
    [ ! -t 1 ] || printf '  ✓ %s\n' "$text"
  else
    printf '  ! %s: %s\n' "$text" "$(txt "non riuscito" "failed")"
    printf '(%s)\n' "$code" >>"$LOG"
  fi
  return "$code"
}
# The time passing: it shows that the script is still working. They end by themselves if the script
# dies.
work_clock() {
  local s
  while kill -0 "$$" 2>/dev/null; do
    s=$((SECONDS - $2))
    printf '\r  … %s (%d:%02d)\033[K' "$1" $((s / 60)) $((s % 60))
    sleep 1
  done
}
work_minutes() {
  local n=0
  while kill -0 "$$" 2>/dev/null; do
    sleep 1
    n=$((n + 1))
    [ $((n % 60)) != 0 ] || printf '    %s\n' "$(txt "ancora al lavoro: $((n / 60)) min" "still working: $((n / 60)) min")"
  done
}
# fail ITALIAN ENGLISH: stops everything after a failed `work`, with the useful lines and the log.
fail() {
  local lines=""
  if [ -n "$LOG" ]; then
    lines="$(tail -c "+$WORK_FROM" "$LOG" | tr '\r' '\n' | grep -v '^[[:space:]]*$' || true)"
    printf '\n  %s\n' "$(txt "Che cosa è successo:" "What happened:")" >&2
    {
      printf '%s\n' "$lines" | grep -iE 'error|errore|fatal|failed|denied|cannot|could not|unable|not found|no space' |
        grep -viE 'warning|deprecat' | tail -n 12 | grep . || printf '%s\n' "$lines" | tail -n 12
    } | cut -c 1-300 | sed 's/^/    /' >&2
    die "$1 Tutti i dettagli sono in $LOG" "$2 All the details are in $LOG"
  fi
  die "$@"
}
# details: where to look, after a problem that does not stop the install.
details() { [ -z "$LOG" ] || info "  Dettagli: $LOG" "  Details: $LOG"; }
# Only for uninstalling: the rest goes on by itself.
ask() {
  [ "$YES" = 0 ] && [ "$DRY" = 0 ] || return 0
  [ -t 0 ] || die "Serve una conferma: rilancia da un terminale, oppure con --yes." \
    "Confirmation needed: run it again from a terminal, or with --yes."
  printf '%s %s ' "$(txt "$@")" "$(txt '[s/N]' '[y/N]')"
  local answer; read -r answer
  case "$answer" in s|S|si|SI|Si|sì|Sì|y|Y|yes|Yes|YES) ;; *) return 1 ;; esac
}

# Before a new version of the server touches the archives (an upgraded one is not read by the previous
# version), with the server stopped: save_archives DATA keeps a copy, restore_archives DATA puts it
# back, drop_archives DATA throws it away.
save_archives() {
  rm -rf "$1/db.before-update"
  [ -d "$1/db" ] || return 0
  cp -a "$1/db" "$1/db.before-update" 2>/dev/null || {
    rm -rf "$1/db.before-update"
    info "! Non c'è posto per una copia degli archivi: proseguo senza" "! No room for a copy of the archives: going on without it"
  }
}
restore_archives() {
  [ -d "$1/db.before-update" ] || return 0
  # Never a moment without archives: the server would make new, empty ones.
  rm -rf "$1/db.failed"
  { [ ! -d "$1/db" ] || mv "$1/db" "$1/db.failed"; } && mv "$1/db.before-update" "$1/db"
  rm -rf "$1/db.failed"
}
drop_archives() { rm -rf "$1/db.before-update"; }

# server_origin ROOT KIND COMMAND: which version the server comes from and how to update it by hand, in
# JSON. The administration page reads it (server/lib/src/updates.dart). Nothing, if ROOT is neither a clone nor a
# ready-made package. With BUILD=1 whoever installs asked to build: the server follows the code, not the releases.
server_origin() {
  local commit date command
  command="$(printf '%s' "$3" | sed 's/[\\"]/\\&/g')"
  if [ -f "$1/release.json" ]; then
    sed -n "1s|}[[:space:]]*\$|, \"kind\": \"$2\", \"command\": \"$command\"}|p" "$1/release.json"
    return 0
  fi
  commit="$(git -C "$1" rev-parse HEAD 2>/dev/null || true)"
  [ -n "$commit" ] || return 0
  date="$(git -C "$1" log -1 --format=%cI)"
  printf '{"commit": "%s", "date": "%s", "kind": "%s", "command": "%s"%s}\n' \
    "$commit" "$date" "$2" "$command" "$([ "${BUILD:-0}" = 0 ] || printf ', "source": "build"')"
}
