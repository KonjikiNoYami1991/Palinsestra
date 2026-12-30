# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
# shellcheck shell=bash
#
# Installazione guidata (--wizard) degli script del server: riquadri di whiptail dove
# c'è (Debian, Ubuntu, Proxmox), altrimenti domande scritte. Non si lancia da solo;
# chi lo carica ha già caricato comune.sh e definisce set_option OPZIONE VALORE.

# Titolo in alto nei riquadri; ogni risposta finisce in VALUE.
UI=text VALUE=""

wizard_start() {
  { [ -t 0 ] && [ -t 1 ]; } || die "--wizard fa domande e qui non c'è un terminale in cui rispondere. Senza --wizard lo script va avanti da solo." \
    "--wizard asks questions and there is no terminal here to answer in. Without --wizard the script goes ahead by itself."
  if command -v whiptail >/dev/null 2>&1 && [ "${TERM:-dumb}" != dumb ] && [ "${PALINSESTRA_UI:-}" != text ]; then UI=whiptail; fi
  # I colori dei riquadri: gli stessi dell'app, per quel che può un terminale.
  export NEWT_COLORS='root=white,black window=black,white border=black,white title=green,white button=white,green
    actbutton=white,green compactbutton=black,white listbox=black,white actlistbox=white,green actsellistbox=white,green
    entry=black,lightgray label=black,white textbox=black,white roottext=green,black'
}

# box OPZIONI...: un riquadro di whiptail; la risposta va in VALUE.
box() {
  local code=0
  VALUE="$(LC_ALL=C.UTF-8 whiptail --backtitle "Palinsestra Server" --ok-button "$(txt Avanti Next)" \
    --cancel-button "$(txt Indietro Back)" "$@" 3>&1 1>&2 2>&3)" || code=$?
  return "$code"
}
# size TESTO RIGHE_IN_PIU': altezza e larghezza che stanno nello schermo.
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

# ui_menu TITOLO TESTO PREDEFINITA VOCE DESCRIZIONE...: 1 = indietro.
ui_menu() {
  local title="$1" text="$2" default="$3" i answer
  shift 3
  if [ "$UI" = whiptail ]; then
    size "$text" $(($# / 2))
    # Le voci sono sigle inglesi per lo script: si vede solo la descrizione.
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

# ui_input TITOLO TESTO VALORE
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

# ui_yes TITOLO TESTO VALORE (1 o 0): VALUE diventa 1 o 0.
ui_yes() { ui_menu "$1" "$2" "$3" 1 "$(txt Sì Yes)" 0 "No"; }

# ask_option TITOLO TESTO VALORE OPZIONE [optional]: ripete finché la risposta è valida. Le regole
# sono quelle di set_option, le stesse di chi scrive l'opzione nel comando.
ask_option() {
  local now="$3" error
  while ui_input "$1" "$2" "$now"; do
    now="$VALUE"
    if [ -z "$now" ] && [ -z "${5:-}" ]; then
      ui_error "$(txt "Qui serve una risposta." "An answer is needed here.")"; now="$3"; continue
    fi
    if error="$(set_option "$4" "$now" 2>&1)"; then set_option "$4" "$now"; return 0; fi
    error="${error#*✗ }"
    error="${error#"$4": }"
    ui_error "${error^}"
  done
  return 1
}

wizard_quit() {
  echo
  info "Non ho cambiato nulla." "Nothing was changed."
  exit 0
}

# wizard_list TITOLO TESTO PRIMA-VOCE DESCRIZIONE PASSO...: elenco dei passi col valore di ognuno;
# scegliendone uno lo si cambia. Finisce quando si sceglie la prima voce (0) o «Indietro» (1).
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

# wizard_run PASSO...: le domande una dopo l'altra, poi il riepilogo da cui si può cambiare tutto.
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
