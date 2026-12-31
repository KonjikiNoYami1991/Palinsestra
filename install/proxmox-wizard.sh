# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
# shellcheck shell=bash
#
# Le domande di `proxmox-lxc.sh --wizard`. Non si lancia da solo. Per ogni passo ci sono
# label_X (nome), value_X (che cosa vale adesso) e step_X (la domanda; 1 = indietro).
# Le regole dei valori stanno in set_option, nello script.

# free NOME: GB liberi su uno storage, leggendo «nome tipo KB».
free_gb() { printf '%s\n' "$disks" | awk -v s="$1" '$1 == s { print int($3 / 1048576) }'; }
default_disk() { if has_use recordings; then echo 12; else echo 32; fi; }
or_txt() { if [ -n "$1" ]; then printf '%s' "$1"; else shift; txt "$@"; fi; }

label_id() { txt "Numero" "Number"; }
value_id() { printf '%s' "$CTID"; }
step_id() {
  while ask_option "$(txt "Numero del container" "Container number")" \
    "$(txt "Ogni container ha un numero, che non deve essere già usato. Se non hai preferenze lascia quello proposto." \
      "Every container has a number, which must not be in use already. If you have no preference keep the suggested one.")" "$CTID" --id; do
    if ! compgen -G "/etc/pve/nodes/*/*/$CTID.conf" >/dev/null; then return 0; fi
    ui_error "$(txt "Il numero $CTID è già usato." "Number $CTID is already in use.")"
  done
  return 1
}
label_name() { txt "Nome" "Name"; }
value_name() { printf '%s' "$NAME"; }
step_name() {
  ask_option "$(txt "Nome del container" "Container name")" \
    "$(txt "Come lo vedrai nell'elenco di Proxmox. Lettere, numeri e trattini." "How it will appear in the Proxmox list. Letters, digits and hyphens.")" "$NAME" --hostname
}
label_cores() { txt "Processori" "Processors"; }
value_cores() { printf '%s' "$CORES"; }
step_cores() {
  ask_option "$(txt Processori Processors)" \
    "$(txt "Quanti processori può usare. 2 bastano per la casa; con 4 l'installazione finisce prima." \
      "How many processors it may use. 2 are enough for a home; with 4 the installation is faster.")" "$CORES" --cores
}
label_memory() { txt "Memoria" "Memory"; }
value_memory() { printf '%s MB' "$MEMORY"; }
step_memory() {
  ask_option "$(txt "Memoria, in MB" "Memory, in MB")" \
    "$(txt "2048 MB (2 GB) vanno bene quasi sempre. Metti 4096 se hai liste con decine di migliaia di canali. Minimo 1024." \
      "2048 MB (2 GB) are almost always fine. Use 4096 if your lists have tens of thousands of channels. At least 1024.")" "$MEMORY" --memory
}
label_storage() { txt "Dove mettere il disco" "Where to put the disk"; }
value_storage() { printf '%s' "$STORAGE"; }
step_storage() {
  local items=() name type free
  while read -r name type free; do
    items+=("$name" "$(txt "$name: $((free / 1048576)) GB liberi ($type)" "$name: $((free / 1048576)) GB free ($type)")")
  done <<<"$disks"
  ui_menu "$(txt "Dove mettere il disco" "Where to put the disk")" \
    "$(txt "Lo storage di Proxmox per il disco del container. Meglio un disco di questo computer: su un NAS l'archivio può rovinarsi." \
      "The Proxmox storage for the container disk. A disk of this computer is better: on a NAS the database may get damaged.")" \
    "$STORAGE" "${items[@]}" || return 1
  STORAGE="$VALUE"
}
label_disk() { txt "Disco" "Disk"; }
value_disk() { printf '%s GB' "${DISK:-$(default_disk)}"; }
step_disk() {
  local free; free="$(free_gb "$STORAGE")"
  while ask_option "$(txt "Disco, in GB" "Disk, in GB")" \
    "$(txt "Liberi su $STORAGE: $free GB. Se registri qui dentro conta circa 3-5 GB per ogni ora in alta definizione. Dopo si può solo ingrandire. Minimo 8." \
      "Free on $STORAGE: $free GB. If you record in here, allow about 3-5 GB per hour in high definition. Later it can only grow. At least 8.")" \
    "${DISK:-$(default_disk)}" --disk; do
    if [ "$DISK" -le "$free" ]; then return 0; fi
    ui_error "$(txt "Su $STORAGE restano solo $free GB." "Only $free GB are left on $STORAGE.")"
  done
  return 1
}
# La voce di MOUNTS con un certo uso, e come toglierla.
mount_with() { local m; for m in ${MOUNTS[@]+"${MOUNTS[@]}"}; do if [ "${m##*|}" = "$1" ]; then printf '%s' "$m"; fi; done; }
drop_mount() {
  local m left=()
  for m in ${MOUNTS[@]+"${MOUNTS[@]}"}; do [ "$m" = "$1" ] || left+=("$m"); done
  MOUNTS=(${left[@]+"${left[@]}"})
}
# try_mount DA DOVE RO USO [VECCHIA]: la aggiunge al posto della VECCHIA; se non va spiega perché.
try_mount() {
  local error before=(${MOUNTS[@]+"${MOUNTS[@]}"})
  [ -z "${5:-}" ] || drop_mount "$5"
  if error="$(add_mount "$1:$2${3:+:$3}${4:+:$4}" 2>&1)"; then add_mount "$1:$2${3:+:$3}${4:+:$4}"; return 0; fi
  MOUNTS=(${before[@]+"${before[@]}"})
  error="${error#*✗ }"; error="${error#--*: }"
  ui_error "${error^}"
  return 1
}
# ask_from TESTO [inside]: fa scegliere un disco, un NAS o una cartella; la risposta va in VALUE.
ask_from() {
  local items=() dir nas dev now="${3:-}"
  [ "${2:-}" != inside ] || items=(inside "$(txt "Nel disco del container (la più semplice)" "On the container disk (the simplest)")")
  while read -r dev; do
    if [ -n "$dev" ] && [ -z "$(drive_problem "$dev")" ]; then
      items+=("UUID=$(column "$dev" UUID)" "$(txt "Disco" "Disk"): $(drive_line "$dev")")
    fi
  done <<<"$(drives)"
  for dir in /mnt/pve/*/; do
    nas="${dir%/}"
    if mountpoint -q "$nas" 2>/dev/null; then items+=("$nas/palinsestra" "$(txt "Storage «${nas##*/}», nella cartella palinsestra" "Storage «${nas##*/}», in the palinsestra folder")"); fi
  done
  items+=(other "$(txt "Un'altra cartella di Proxmox…" "Another folder of Proxmox…")")
  while :; do
    case " ${items[*]} " in *" $now "*) ;; *) if [ -n "$now" ] && [ "$now" != inside ]; then now=other; else now="${items[0]}"; fi ;; esac
    ui_menu "$1" "$(txt "Qui compaiono i dischi collegati a questo computer, anche USB, e i NAS aggiunti in Datacenter › Storage. I dischi non vengono mai formattati." \
      "Here are the disks connected to this computer, USB included, and the NAS added in Datacenter › Storage. Disks are never formatted.")" "$now" "${items[@]}" || return 1
    now="$VALUE"
    [ "$VALUE" = other ] || return 0
    case "${3:-}" in /*) VALUE="$3" ;; *) VALUE="" ;; esac
    if ask_option "$(txt "Cartella di Proxmox" "Folder of Proxmox")" \
      "$(txt "Il percorso completo, per esempio /mnt/pve/nas/film. Se non c'è la creo." "The full path, for example /mnt/pve/nas/movies. It is created if missing.")" "$VALUE" --mount-from; then
      VALUE="$FROM"; return 0
    fi
  done
}
ask_to() {
  ask_option "$(txt "Dove dentro il container" "Where inside the container")" \
    "$(txt "Il percorso con cui la vedrà il container. Per esempio /mnt/video" "The path the container will see. For example /mnt/video")" "$1" --mount-to
}
label_recordings() { txt "Registrazioni" "Recordings"; }
value_recordings() { local m; m="$(mount_with recordings)"; if [ -n "$m" ]; then m="${m%|*|*}"; printf '%s' "${m/|/ → }"; else txt "nel disco del container" "on the container disk"; fi; }
step_recordings() {
  local old from to; old="$(mount_with recordings)"
  IFS='|' read -r from to _ <<<"$old"
  while ask_from "$(txt "Dove salvare le registrazioni" "Where to save the recordings")" inside "${from:-inside}"; do
    if [ "$VALUE" = inside ]; then drop_mount "$old"; return 0; fi
    from="$VALUE"
    if ask_to "${to:-$REC}" && try_mount "$from" "$TO" "" recordings "$old"; then return 0; fi
    to="$TO"
  done
  return 1
}
# Le altre cartelle e gli altri dischi: un elenco da cui aggiungere, cambiare e togliere.
LINKED="" # quelle che il container ha già: «mp0|da|dove|ro», una per riga
label_folders() { txt "Cartelle e dischi collegati" "Linked folders and disks"; }
value_folders() { printf '%s' "${#MOUNTS[@]}"; }
edit_mount() { # VECCHIA
  local from to ro use now
  IFS='|' read -r from to ro use <<<"$1"
  ask_from "$(txt "Che cosa vuoi collegare?" "What do you want to link?")" "" "$from" || return 1
  from="$VALUE"
  now="${use:-none}"
  ui_menu "$(txt "A che cosa serve?" "What is it for?")" "$(txt "Il server userà quella cartella per ciò che scegli." "The server will use that folder for what you choose.")" "$now" \
    none "$(txt "Solo da vedere dentro il container" "Just available inside the container")" recordings "$(txt "Registrazioni" "Recordings")" \
    backups "$(txt "Copie di sicurezza del server" "Backups of the server")" playlists "$(txt "File di playlist da aggiungere al server" "Playlist files to add to the server")" || return 1
  use="$VALUE"; [ "$use" != none ] || use=""
  ask_to "${to:-/mnt/${use:-video}}" || return 1
  to="$TO"
  case "$use" in
    recordings | backups) ro="" ;;
    *) ui_yes "$(txt "Sola lettura?" "Read-only?")" "$(txt "Con Sì, da dentro il container nessuno può cambiare o cancellare quei file." "With Yes, nobody inside the container can change or delete those files.")" "$([ -n "$ro" ] && echo 1 || echo 0)" || return 1
      if [ "$VALUE" = 1 ]; then ro=ro; else ro=""; fi ;;
  esac
  try_mount "$from" "$to" "$ro" "$use" "$1"
}
step_folders() {
  local items m i key vol at ro last=ok
  [ "$ACTION" = new ] || last=add
  while :; do
    items=()
    while IFS='|' read -r key vol at ro; do
      if [ -n "$key" ]; then case " ${UNMOUNTS[*]-} " in
        *" $at "*) items+=("keep $at" "$(txt "$vol → $at: DA TOGLIERE" "$vol → $at: TO REMOVE")") ;;
        *) items+=("drop $at" "$vol → $at${ro:+ ($(txt "sola lettura" "read-only"))}") ;;
      esac; fi
    done <<<"$LINKED"
    i=0
    for m in ${MOUNTS[@]+"${MOUNTS[@]}"}; do items+=("edit $i" "$(mount_text "$m")"); i=$((i + 1)); done
    items+=(add "$(txt "+ Aggiungi una cartella o un disco…" "+ Add a folder or a disk…")" ok "$(txt ">>> Fatto" ">>> Done")")
    ui_menu "$(label_folders)" "$(txt "Scegli una riga per cambiarla o toglierla. Il backup di Proxmox non comprende queste cartelle." \
      "Choose a line to change or remove it. The Proxmox backup does not include these folders.")" "$last" "${items[@]}" || return 0
    last=ok
    case "$VALUE" in
      ok) return 0 ;;
      add) edit_mount "" || true ;;
      drop\ *)
        at="${VALUE#* }"
        ui_yes "$(txt "Togliere $at?" "Remove $at?")" "$(txt "I file restano dove sono: il container non li vede più." "The files stay where they are: the container no longer sees them.")" 0 || continue
        [ "$VALUE" = 0 ] || UNMOUNTS+=("$at") ;;
      keep\ *) at="${VALUE#* }"; items=(); for m in "${UNMOUNTS[@]}"; do [ "$m" = "$at" ] || items+=("$m"); done; UNMOUNTS=(${items[@]+"${items[@]}"}) ;;
      edit\ *)
        m="${MOUNTS[${VALUE#* }]}"
        ui_menu "$(label_folders)" "$(mount_text "$m")" change change "$(txt Cambiare Change)" remove "$(txt "Togliere dall'elenco" "Remove from the list")" || continue
        if [ "$VALUE" = remove ]; then drop_mount "$m"; else edit_mount "$m" || true; fi ;;
    esac
  done
}
label_network() { txt "Indirizzo" "Address"; }
value_network() { if [ "$IP" = dhcp ]; then txt "lo dà il router" "from the router"; else printf '%s, router %s' "$IP" "$GATEWAY"; fi; }
step_network() {
  local now=dhcp old="$IP" old_gw="$GATEWAY"
  [ "$IP" = dhcp ] || now=static
  while ui_menu "$(txt "Indirizzo in rete" "Network address")" \
    "$(txt "Se non sai che cosa scegliere, lascia fare al router." "If you do not know which one to choose, leave it to the router.")" "$now" \
    dhcp "$(txt "Lo dà il router (consigliato)" "From the router (recommended)")" \
    static "$(txt "Lo scelgo io" "I choose it")"; do
    now="$VALUE"
    if [ "$VALUE" = dhcp ]; then IP=dhcp GATEWAY=""; return 0; fi
    [ "$IP" != dhcp ] || VALUE=""
    if ask_option "$(txt "Indirizzo fisso" "Fixed address")" \
      "$(txt "Un indirizzo libero della tua rete, seguito da /24. Per esempio 192.168.1.10/24" \
        "A free address of your network, followed by /24. For example 192.168.1.10/24")" "${VALUE:+$IP}" --ip &&
      [ "$IP" != dhcp ] && ask_option "$(txt "Indirizzo del router" "Address of the router")" \
      "$(txt "Di solito finisce con .1 o .254" "It usually ends with .1 or .254")" "${GATEWAY:-${IP%.*}.1}" --gateway; then return 0; fi
    IP="$old" GATEWAY="$old_gw"
  done
  return 1
}
label_worldlive() { printf 'WorldLiveTV'; }
yes_no() { if [ "$1" = 1 ]; then txt Sì Yes; else printf No; fi; }
value_worldlive() { yes_no "$WLTV"; }
step_worldlive() {
  ui_yes "$(txt "Canali WorldLiveTV" "WorldLiveTV channels")" \
    "$(txt "Aggiunge il componente che apre le playlist WorldLiveTV. Se non sai che cosa sono, rispondi No: si aggiunge anche dopo." \
      "Adds the component that opens the WorldLiveTV playlists. If you do not know them answer No: it can be added later.")" "$WLTV" || return 1
  WLTV="$VALUE"
}

label_port() { txt "Porta del server" "Server port"; }
value_port() { printf '%s' "$PORT"; }
step_port() {
  ask_option "$(label_port)" "$(txt "L'ultima parte dell'indirizzo: http://…:$PORT. Va cambiata solo se hai un motivo." \
    "The last part of the address: http://…:$PORT. Change it only if you have a reason.")" "$PORT" --port
}
label_password() { txt "Password di root" "Root password"; }
value_password() { if [ "$ASK_PASSWORD" = 1 ]; then txt "la chiedo tra poco" "asked in a moment"; else txt "nessuna" "none"; fi; }
step_password() {
  ui_yes "$(label_password)" "$(txt "Serve solo per entrare dalla Console di Proxmox. Senza, si entra dalla Shell del nodo con: pct enter $CTID. Vuoi impostarla?" \
    "Only needed to log in from the Proxmox Console. Without it, use the Shell of the node: pct enter $CTID. Do you want to set one?")" "$ASK_PASSWORD" || return 1
  ASK_PASSWORD="$VALUE"
}
label_ssh() { txt "Chiave SSH" "SSH key"; }
value_ssh() { if [ -n "$SSH_KEY" ]; then printf '%.24s…' "$SSH_KEY"; else txt "nessuna" "none"; fi; }
step_ssh() {
  ask_option "$(label_ssh)" "$(txt "La tua chiave pubblica (comincia con ssh-), oppure un file di Proxmox che la contiene, come /root/.ssh/authorized_keys. Vuoto = nessuna." \
    "Your public key (it starts with ssh-), or a file of Proxmox containing it, such as /root/.ssh/authorized_keys. Empty = none.")" "$SSH_KEY" --ssh-key optional
}
label_onboot() { txt "Acceso insieme a Proxmox" "Started with Proxmox"; }
value_onboot() { yes_no "$ONBOOT"; }
step_onboot() { ui_yes "$(label_onboot)" "$(txt "Il container si accende da solo quando si accende Proxmox?" "Does the container start by itself when Proxmox starts?")" "$ONBOOT" || return 1; ONBOOT="$VALUE"; }
label_protection() { txt "Protetto dalle cancellazioni" "Protected from deletion"; }
value_protection() { yes_no "$PROTECTION"; }
step_protection() { ui_yes "$(label_protection)" "$(txt "Proxmox rifiuta di eliminare il container o il suo disco, finché la protezione è accesa?" "Should Proxmox refuse to delete the container or its disk while protection is on?")" "$PROTECTION" || return 1; PROTECTION="$VALUE"; }
label_swap() { txt "Memoria di scorta (swap)" "Spare memory (swap)"; }
value_swap() { printf '%s MB' "$SWAP"; }
step_swap() { ask_option "$(label_swap)" "$(txt "In MB, sul disco. 0 = nessuna." "In MB, on the disk. 0 = none.")" "$SWAP" --swap; }
label_tags() { txt "Etichette" "Tags"; }
value_tags() { printf '%s' "${TAGS//;/, }"; }
step_tags() {
  local more="${TAGS#palinsestra}"; more="${more#;}"
  ask_option "$(label_tags)" "$(txt "Altre etichette oltre a «palinsestra», separate da virgole. Vuoto = nessun'altra." \
    "More tags besides «palinsestra», separated by commas. Empty = no others.")" "${more//;/,}" --tags optional
}
label_zone() { txt "Fuso orario" "Time zone"; }
value_zone() { if [ "$ZONE" = host ]; then txt "quello di Proxmox" "the one of Proxmox"; else printf '%s' "$ZONE"; fi; }
step_zone() {
  ask_option "$(label_zone)" "$(txt "Conta per l'ora delle registrazioni. Per esempio Europe/Rome. Vuoto = quello di Proxmox." \
    "It matters for recording times. For example Europe/Rome. Empty = the one of Proxmox.")" "${ZONE#host}" --timezone optional
}
label_bridge() { printf 'Bridge'; }
value_bridge() { printf '%s' "$BRIDGE"; }
step_bridge() {
  local items=() b
  for b in $bridges; do items+=("$b" "$b"); done
  case " $bridges " in *"$BRIDGE"*) ;; *) items+=("$BRIDGE" "$BRIDGE") ;; esac
  ui_menu Bridge "$(txt "La presa di rete virtuale a cui collegare il container. Di solito vmbr0." \
    "The virtual network socket the container is plugged into. Usually vmbr0.")" "$BRIDGE" "${items[@]}" || return 1
  BRIDGE="$VALUE"
}
none() { or_txt "$1" "nessuno" "none"; }
label_vlan() { printf 'VLAN'; }
value_vlan() { none "$VLAN"; }
step_vlan() { ask_option VLAN "$(txt "Il numero della rete separata, se le usi. Vuoto = nessuna." "The number of the separate network, if you use them. Empty = none.")" "$VLAN" --vlan optional; }
label_dns() { printf 'DNS'; }
value_dns() { or_txt "$DNS" "automatico" "automatic"; }
step_dns() { ask_option DNS "$(txt "Chi traduce i nomi dei siti in indirizzi, per esempio 1.1.1.1,9.9.9.9. Vuoto = automatico." "What turns site names into addresses, for example 1.1.1.1,9.9.9.9. Empty = automatic.")" "${DNS// /,}" --dns optional; }
label_search() { txt "Dominio di ricerca" "Search domain"; }
value_search() { or_txt "$SEARCH" "automatico" "automatic"; }
step_search() { ask_option "$(label_search)" "$(txt "Per esempio casa.lan. Vuoto = automatico." "For example home.lan. Empty = automatic.")" "${SEARCH// /,}" --search-domain optional; }
label_ipv6() { printf 'IPv6'; }
value_ipv6() { or_txt "$IPV6" "spento" "off"; }
step_ipv6() {
  ask_option IPv6 "$(txt "Scrivi auto, dhcp oppure un indirizzo come fd00::10/64. Vuoto = spento." "Write auto, dhcp or an address such as fd00::10/64. Empty = off.")" "$IPV6" --ipv6 optional || return 1
  case "$IPV6" in *:*) ask_option "$(txt "Router IPv6" "IPv6 router")" "$(txt "Per esempio fd00::1. Vuoto = nessuno." "For example fd00::1. Empty = none.")" "$GATEWAY6" --gateway6 optional || true ;; esac
}
label_mtu() { printf 'MTU'; }
value_mtu() { or_txt "$MTU" "quella del bridge" "the one of the bridge"; }
step_mtu() { ask_option MTU "$(txt "La dimensione dei pacchetti di rete, di solito 1500. Vuoto = quella del bridge." "The size of network packets, usually 1500. Empty = the one of the bridge.")" "$MTU" --mtu optional; }
label_mac() { txt "Indirizzo MAC" "MAC address"; }
value_mac() { or_txt "$MAC" "a caso" "random"; }
step_mac() { ask_option "$(label_mac)" "$(txt "Per esempio BC:24:11:0A:0B:0C. Vuoto = lo sceglie Proxmox." "For example BC:24:11:0A:0B:0C. Empty = chosen by Proxmox.")" "$MAC" --mac optional; }
label_template() { txt "Storage per il modello di Debian" "Storage for the Debian template"; }
value_template() { or_txt "$TEMPLATE_STORAGE" "il primo adatto" "the first suitable one"; }
step_template() {
  local items=() s
  for s in $(list_stores); do items+=("$s" "$s"); done
  [ "${#items[@]}" -gt 0 ] || return 1
  ui_menu "$(label_template)" "$(txt "Dove tenere il modello scaricato, circa 130 MB." "Where to keep the downloaded template, about 130 MB.")" \
    "${TEMPLATE_STORAGE:-local}" "${items[@]}" || return 1
  TEMPLATE_STORAGE="$VALUE"
}
step_advanced() {
  wizard_list "$(txt "Altre opzioni" "More options")" "$(txt "Vanno già bene così: cambiale solo se sai perché." "They are fine as they are: change them only if you know why.")" \
    back "$(txt "<<< Torna al riepilogo" "<<< Back to the summary")" \
    port password ssh onboot protection swap tags zone bridge vlan dns search ipv6 mtu mac template
}

# command_line: lo stesso risultato senza domande.
command_line() {
  local o=(--new)
  [ "$NAME" = palinsestra ] || o+=(--hostname "$NAME")
  [ "$CORES" = 2 ] || o+=(--cores "$CORES")
  [ "$MEMORY" = 2048 ] || o+=(--memory "$MEMORY")
  [ "$SWAP" = 512 ] || o+=(--swap "$SWAP")
  [ "$STORAGE" = "$(best_disk "$disks")" ] || o+=(--storage "$STORAGE")
  [ -z "$DISK" ] || [ "$DISK" = "$(default_disk)" ] || o+=(--disk "$DISK")
  [ -z "$TEMPLATE_STORAGE" ] || o+=(--template-storage "$TEMPLATE_STORAGE")
  local m from to ro use
  for m in ${MOUNTS[@]+"${MOUNTS[@]}"}; do
    IFS='|' read -r from to ro use <<<"$m"
    o+=(--mount "$from:$to${ro:+:$ro}${use:+:$use}")
  done
  [ "$PORT" = 8750 ] || o+=(--port "$PORT")
  [ "$WLTV" = 0 ] || o+=(--worldlivetv)
  [ "$ONBOOT" = 1 ] || o+=(--no-onboot)
  [ "$PROTECTION" = 0 ] || o+=(--protection)
  [ "$ASK_PASSWORD" = 0 ] || o+=(--ask-password)
  [ "$TAGS" = palinsestra ] || { local more="${TAGS#palinsestra;}"; o+=(--tags "${more//;/,}"); }
  [ "$ZONE" = host ] || o+=(--timezone "$ZONE")
  [ "$BRIDGE" = "${bridges%%$'\n'*}" ] || o+=(--bridge "$BRIDGE")
  [ "$IP" = dhcp ] || o+=(--ip "$IP" --gateway "$GATEWAY")
  [ -z "$IPV6" ] || o+=(--ipv6 "$IPV6")
  [ -z "$GATEWAY6" ] || o+=(--gateway6 "$GATEWAY6")
  [ -z "$DNS" ] || o+=(--dns "${DNS// /,}")
  [ -z "$SEARCH" ] || o+=(--search-domain "${SEARCH// /,}")
  [ -z "$VLAN" ] || o+=(--vlan "$VLAN")
  [ -z "$MTU" ] || o+=(--mtu "$MTU")
  [ -z "$MAC" ] || o+=(--mac "$MAC")
  [ -z "$SSH_KEY" ] || printf -v SSH_ARG " --ssh-key '%s'" "$SSH_KEY"
  printf 'bash <(curl -fsSL %s/install/proxmox-lxc.sh) --lang %s %s%s\n' "$RAW" "$UI_LANG" "${o[*]}" "${SSH_ARG:-}"
}

wizard() {
  local id items
  wizard_start
  disks="$(list_disks)" bridges="$(list_bridges)"
  # Ci sono già container di Palinsestra? Prima si sceglie che cosa fare.
  if [ "$ACTION" = auto ]; then
    items=()
    for id in $(ours | awk -v n="$NODE" '$1 == n { print $2 }'); do
      items+=("update $id" "$(txt "Aggiorna il server del container $id" "Update the server in container $id")")
      items+=("folders $id" "$(txt "Aggiungi o togli cartelle e dischi del container $id" "Add or remove folders and disks of container $id")")
      items+=("uninstall $id" "$(txt "Elimina il container $id, salvando i dati" "Delete container $id, saving the data")")
    done
    if [ "${#items[@]}" -gt 0 ]; then
      items+=(new "$(txt "Crea un altro container" "Create another container")" quit "$(txt Esci Quit)")
      ui_menu "Palinsestra" "$(txt "Su questo Proxmox Palinsestra c'è già. Che cosa vuoi fare?" "Palinsestra is already on this Proxmox. What do you want to do?")" \
        "${items[0]}" "${items[@]}" || wizard_quit
      case "$VALUE" in
        quit) wizard_quit ;;
        new) ACTION=new ;;
        folders\ *)
          ACTION=update CTID="${VALUE#* }"
          LINKED="$(ct_mounts "$CTID")"
          step_folders
          [ "${#MOUNTS[@]}${#UNMOUNTS[@]}" != 00 ] || wizard_quit
          return 0 ;;
        *) ACTION="${VALUE% *}" CTID="${VALUE#* }"; return 0 ;;
      esac
    else ACTION=new; fi
  fi
  [ "$ACTION" = new ] || return 0
  if [ -z "$disks" ] || [ -z "$bridges" ]; then return 0; fi # lo script spiega che cosa manca
  [ -n "$CTID" ] || CTID="$(pvesh get /cluster/nextid)"
  [ -n "$STORAGE" ] || STORAGE="$(best_disk "$disks")"
  [ -n "$STORAGE" ] || STORAGE="${disks%% *}"
  [ -n "$BRIDGE" ] || BRIDGE="${bridges%%$'\n'*}"
  # shellcheck disable=SC2034 # la usa wizard.sh
  WIZARD_MORE=(advanced)
  merge_recordings
  wizard_run id name recordings folders storage disk cores memory network worldlive
  say "Per rifarlo uguale senza domande, il comando è:" "To do the same again without questions, the command is:"
  command_line
}
