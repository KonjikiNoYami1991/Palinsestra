# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
# shellcheck shell=bash
#
# Guided install (--wizard) of the server scripts: whiptail boxes where available (Debian, Ubuntu,
# Proxmox), otherwise written questions. It is not run by itself; whoever loads it has already
# loaded comune.sh and defines set_option OPTION VALUE.

# Title at the top of the boxes; every answer ends up in VALUE.
UI=text VALUE=""

wizard_start() {
  { [ -t 0 ] && [ -t 1 ]; } || die "--wizard fa domande e qui non c'è un terminale in cui rispondere. Senza --wizard lo script va avanti da solo." \
    "--wizard asks questions and there is no terminal here to answer in. Without --wizard the script goes ahead by itself."
  if command -v whiptail >/dev/null 2>&1 && [ "${TERM:-dumb}" != dumb ] && [ "${PALINSESTRA_UI:-}" != text ]; then UI=whiptail; fi
  # The colours of the boxes: the same as the app's, as far as a terminal can.
  export NEWT_COLORS='root=white,black window=black,white border=black,white title=green,white button=white,green
    actbutton=white,green compactbutton=black,white listbox=black,white actlistbox=white,green actsellistbox=white,green
    entry=black,lightgray label=black,white textbox=black,white roottext=green,black'
}

# box OPTIONS...: a whiptail box; the answer goes in VALUE.
box() {
  local code=0
  VALUE="$(LC_ALL=C.UTF-8 whiptail --backtitle "Palinsestra Server" --ok-button "$(txt Avanti Next)" \
    --cancel-button "$(txt Indietro Back)" "$@" 3>&1 1>&2 2>&3)" || code=$?
  return "$code"
}
# size TEXT EXTRA_LINES: height and width that fit on the screen.
size() {
  local rows cols lines
  read -r rows cols < <(stty size 2>/dev/null || echo 24 80)
  [ "${cols:-0}" -ge 40 ] || cols=80
  [ "${rows:-0}" -ge 12 ] || rows=24
  WIDTH=$((cols - 4)); [ "$WIDTH" -le 78 ] || WIDTH=78
  lines="$(printf '%s\n' "$1" | fold -s -w $((WIDTH - 5)) | wc -l)"
  HEIGHT=$((lines + $2 + 7)); [ "$HEIGHT" -le $((rows - 2)) ] || HEIGHT=$((rows - 2))
  LIST=$((HEIGHT - lines - 7)); [ "$LIST" -ge 1 ] || LIST=1
}

# ui_menu TITLE TEXT DEFAULT ENTRY DESCRIPTION...: 1 = back.
ui_menu() {
  local title="$1" text="$2" default="$3" i answer
  shift 3
  if [ "$UI" = whiptail ]; then
    size "$text" $(($# / 2))
    # The entries are English tags for the script: only the description is shown.
    box --title " $title " --notags --default-item "$default" --menu "$text" "$HEIGHT" "$WIDTH" "$LIST" "$@"
    return
  fi
  printf '\n\033[1m%s\033[0m\n%s\n' "$title" "$text"
  local tags=() pick=1
  i=0
  while [ $# -gt 0 ]; do
    i=$((i + 1)); tags+=("$1")
    [ "$1" != "$default" ] || pick="$i"
    printf '  %2d) %s\n' "$i" "$2"
    shift 2
  done
  while :; do
    printf '%s ' "$(txt "Numero [$pick], oppure < per tornare indietro:" "Number [$pick], or < to go back:")"
    read -r answer || return 1
    case "$answer" in
      "<") return 1 ;;
      "") answer="$pick" ;;
      *[!0-9]* | ????*) continue ;;
    esac
    if [ "$answer" -ge 1 ] && [ "$answer" -le "$i" ]; then VALUE="${tags[$((answer - 1))]}"; return 0; fi
  done
}

# ui_input TITLE TEXT VALUE
ui_input() {
  if [ "$UI" = whiptail ]; then
    size "$2" 1
    box --title " $1 " --inputbox "$2" "$HEIGHT" "$WIDTH" -- "$3"
    return
  fi
  local answer
  printf '\n\033[1m%s\033[0m\n%s\n' "$1" "$2"
  printf '%s ' "$(txt "[${3:-vuoto}] Invio per tenerlo, - per svuotare, < per tornare indietro:" \
    "[${3:-empty}] Enter to keep it, - to clear it, < to go back:")"
  read -r answer || return 1
  case "$answer" in "<") return 1 ;; "") VALUE="$3" ;; -) VALUE="" ;; *) VALUE="$answer" ;; esac
}

ui_error() {
  if [ "$UI" = whiptail ]; then
    size "$1" 0
    LC_ALL=C.UTF-8 whiptail --backtitle "Palinsestra Server" --title " $(txt "Così non va" "That does not work") " --msgbox "$1" "$HEIGHT" "$WIDTH" || true
  else printf '\n✗ %s\n' "$1"; fi
}

# ui_yes TITLE TEXT VALUE (1 or 0): VALUE becomes 1 or 0.
ui_yes() { ui_menu "$1" "$2" "$3" 1 "$(txt Sì Yes)" 0 "No"; }

# ask_option TITLE TEXT VALUE OPTION [optional]: repeats until the answer is valid. The rules are
# those of set_option, the same as for whoever writes the option in the command.
ask_option() {
  local now="$3" error
  while ui_input "$1" "$2" "$now"; do
    now="$VALUE"
    if [ -z "$now" ] && [ -z "${5:-}" ]; then
      ui_error "$(txt "Qui serve una risposta." "An answer is needed here.")"; now="$3"; continue
    fi
    if error="$(set_option "$4" "$now" 2>&1)"; then set_option "$4" "$now"; return 0; fi
    error="${error#*✗ }"
    error="${error#--*: }"
    ui_error "${error^}"
  done
  return 1
}

wizard_quit() {
  echo
  info "Non ho cambiato nulla." "Nothing was changed."
  exit 0
}

# wizard_list TITLE TEXT FIRST-ENTRY DESCRIPTION STEP...: list of the steps with the value of each;
# choosing one changes it. It ends when the first entry (0) or "Back" (1) is chosen.
wizard_list() {
  local title="$1" text="$2" first="$3" label="$4" last="$3" items s
  shift 4
  while :; do
    items=("$first" "$label")
    for s in "$@"; do
      if [ "$s" = advanced ]; then items+=(advanced "$(txt "Altre opzioni…" "More options…")")
      else items+=("$s" "$(printf '%s: %s' "$("label_$s")" "$("value_$s")")"); fi
    done
    ui_menu "$title" "$text" "$last" "${items[@]}" || return 1
    last="$VALUE"
    [ "$VALUE" != "$first" ] || return 0
    "step_$VALUE" || true
  done
}

# wizard_run STEP...: the questions one after the other, then the summary from which everything can
# be changed.
wizard_run() {
  local i=1
  while :; do
    if [ "$i" -gt $# ]; then
      if wizard_list "$(txt Riepilogo Summary)" \
        "$(txt "Controlla: scegli una riga per cambiarla, oppure installa." "Check: choose a line to change it, or install.")" \
        go "$(txt ">>> Installa con queste scelte" ">>> Install with these choices")" "$@" "${WIZARD_MORE[@]}"; then return 0; fi
      i=$#
    fi
    if "step_${!i}"; then i=$((i + 1))
    elif [ "$i" -gt 1 ]; then i=$((i - 1))
    else
      if ui_yes "$(txt Uscire? Quit?)" "$(txt "Esci senza installare nulla?" "Quit without installing anything?")" 0 && [ "$VALUE" = 1 ]; then wizard_quit; fi
    fi
  done
}
