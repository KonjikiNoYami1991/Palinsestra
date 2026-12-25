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
run() { printf '  $ %s\n' "$*"; [ "$DRY" = 1 ] || "$@"; }
# Solo per la disinstallazione: il resto va avanti da solo.
ask() {
  [ "$YES" = 0 ] && [ "$DRY" = 0 ] || return 0
  [ -t 0 ] || die "Serve una conferma: rilancia da un terminale, oppure con --yes." \
    "Confirmation needed: run it again from a terminal, or with --yes."
  printf '%s %s ' "$(txt "$@")" "$(txt '[s/N]' '[y/N]')"
  local answer; read -r answer
  case "$answer" in s|S|si|SI|Si|sì|Sì|y|Y|yes|Yes|YES) ;; *) return 1 ;; esac
}
