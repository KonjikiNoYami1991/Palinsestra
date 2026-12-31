# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
# shellcheck shell=bash
#
# Parti comuni agli script: lingua dei messaggi (italiano o inglese), stampa,
# conferme. Non si lancia da solo. Compatibile con la bash 3.2 di macOS.

YES=0 DRY=0

# I parametri hanno nomi inglesi. Gli script accettano ancora quelli italiani di prima, per i
# comandi già salvati.

# choose_lang OPZIONI...: imposta UI_LANG (it, en). Vince --lang, poi PALINSESTRA_LANG,
# poi la lingua del sistema; se non è l'italiano si usa l'inglese.
choose_lang() {
  local wanted="${PALINSESTRA_LANG:-}"
  while [ $# -gt 0 ]; do
    case "$1" in
      --lang | --lingua)
        case "${2:-}" in
          it | en) wanted="$2" ;;
          *) echo "$1: it / en" >&2; exit 64 ;;
        esac
        # Vale anche per lo script che riparte dopo un aggiornamento.
        export PALINSESTRA_LANG="$wanted" ;;
    esac
    shift
  done
  if [ -z "$wanted" ] && [ "$(uname -s)" = Darwin ]; then
    # Sul Mac le variabili del terminale possono non seguire la lingua scelta nelle Impostazioni.
    wanted="$(defaults read -g AppleLanguages 2>/dev/null | tr -d ' ",()' | grep -m1 . || true)"
  fi
  [ -n "$wanted" ] || wanted="${LANGUAGE:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}"
  case "$wanted" in it | it[_.:@-]*) UI_LANG=it ;; *) UI_LANG=en ;; esac
}
UI_LANG=en
choose_lang "$@"

# Ogni messaggio si scrive nelle due lingue, prima italiano e poi inglese.
txt() { if [ "$UI_LANG" = it ]; then printf '%s' "$1"; else printf '%s' "${2-$1}"; fi; }
info() { printf '  %s\n' "$(txt "$@")"; }
say() { printf '\n\033[1m%s\033[0m\n' "$(txt "$@")"; }
die() { printf '\n✗ %s\n' "$(txt "$@")" >&2; exit 1; }
# shellcheck disable=SC2317
unknown_option() {
  printf '%s\n' "$(txt "Opzione sconosciuta: $1 (vedi --help)" "Unknown option: $1 (see --help)")" >&2
  exit 64
}

# Registro dell'installazione. Con il registro aperto a schermo restano solo i passi, in parole semplici:
# i comandi e tutto ciò che raccontano (avvisi compresi) finiscono lì. Senza, si vede tutto.
LOG=""
# start_log FILE: apre il registro. Lo script che riparte dopo un aggiornamento continua lo stesso file.
start_log() {
  [ "$DRY" = 0 ] || return 0
  if [ -n "${PALINSESTRA_LOG:-}" ] && [ -w "$PALINSESTRA_LOG" ]; then LOG="$PALINSESTRA_LOG"; return 0; fi
  mkdir -p "$(dirname "$1")" 2>/dev/null && : 2>/dev/null >"$1" || return 0
  LOG="$1"
  export PALINSESTRA_LOG="$LOG"
  printf 'Palinsestra · %s · %s\n' "$(date '+%F %T')" "$(uname -srm)" >>"$LOG"
}
# run COMANDO...: lavori brevi. Il comando si scrive nel registro, gli errori si vedono.
run() {
  if [ "$DRY" = 1 ] || [ -z "$LOG" ]; then
    printf '  $ %s\n' "$*"
    [ "$DRY" = 1 ] || "$@"
    return
  fi
  printf '$ %s\n' "$*" >>"$LOG"
  "$@"
}
# work ITALIANO INGLESE COMANDO...: lavori lunghi o chiacchieroni. A schermo solo la frase e il tempo
# che passa. Torna il codice del comando: chi chiama usa `fail`, o spiega che cosa mancherà.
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
# Il tempo che passa: si vede che lo script sta ancora lavorando. Finiscono da soli se lo script muore.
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
# fail ITALIANO INGLESE: ferma tutto dopo un `work` non riuscito, con le righe utili e il registro.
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
# details: dove guardare, dopo un problema che non ferma l'installazione.
details() { [ -z "$LOG" ] || info "  Dettagli: $LOG" "  Details: $LOG"; }
# Solo per la disinstallazione: il resto va avanti da solo.
ask() {
  [ "$YES" = 0 ] && [ "$DRY" = 0 ] || return 0
  [ -t 0 ] || die "Serve una conferma: rilancia da un terminale, oppure con --yes." \
    "Confirmation needed: run it again from a terminal, or with --yes."
  printf '%s %s ' "$(txt "$@")" "$(txt '[s/N]' '[y/N]')"
  local answer; read -r answer
  case "$answer" in s|S|si|SI|Si|sì|Sì|y|Y|yes|Yes|YES) ;; *) return 1 ;; esac
}

# server_origin RADICE TIPO COMANDO: da quale versione viene il server e come si aggiorna a mano, in JSON.
# Lo legge la pagina di amministrazione (server/lib/src/updates.dart). Niente, se RADICE non è un clone.
server_origin() {
  local commit date
  commit="$(git -C "$1" rev-parse HEAD 2>/dev/null || true)"
  [ -n "$commit" ] || return 0
  date="$(git -C "$1" log -1 --format=%cI)"
  printf '{"commit": "%s", "date": "%s", "kind": "%s", "command": "%s"}\n' \
    "$commit" "$date" "$2" "$(printf '%s' "$3" | sed 's/[\\"]/\\&/g')"
}
