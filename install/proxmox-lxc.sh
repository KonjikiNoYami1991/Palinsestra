#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
#
# Creates on Proxmox VE an LXC container with Palinsestra Server already installed and
# running. Run it on the Proxmox host, as root. Guide: docs/guide/en/proxmox.md
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/proxmox-lxc.sh)
#
# Inside the container server-linux.sh does the work: here there is only what concerns
# Proxmox. It only touches the containers created by this script, recognised by
# a mark in their notes (MARK).
set -euo pipefail

# The two variables serve to try a modified copy of the project.
REPO="${PALINSESTRA_REPO:-https://github.com/KonjikiNoYami1991/Palinsestra.git}"
RAW="${PALINSESTRA_RAW:-https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main}"
MARK=palinsestra-lxc
SRC=/opt/palinsestra-server       # in the container: the ready-made server (install/server.sh)
CLONE=/root/Palinsestra            # the same, in the containers created until 0.10.1
REC=/mnt/recordings               # in the container: where the --recordings folder appears
SERVER_UID=8750                   # "palinsestra" user created by server-linux.sh
HOST_UID=$((100000 + SERVER_UID)) # the same user as seen from the host

# Run with `bash <(curl …)` it does not have comune.sh next to it: it downloads it.
here="$(dirname "${BASH_SOURCE[0]:-/dev/null}")"
load() { # FILE: from the same folder, or downloaded
  local code
  if [ -f "$here/$1" ]; then code="$(cat "$here/$1")"
  else code="$(curl -fsSL "$RAW/install/$1")" || {
    echo "✗ Non riesco a scaricare Palinsestra: controlla la connessione. / Cannot download Palinsestra: check the connection." >&2
    exit 1
  }; fi
  shift
  # shellcheck disable=SC1090
  . <(printf '%s\n' "$code")
}
load comune.sh "$@"

usage() {
  if [ "$UI_LANG" = it ]; then cat <<'EOF'
Crea su Proxmox VE un container con Palinsestra Server già installato e acceso.
Si lancia nella Shell dell'host Proxmox, come root. Senza opzioni sceglie tutto da solo.
Se il container c'è già, lo stesso comando aggiorna il server che contiene.

Che cosa fare
  --wizard            installazione guidata: fa scegliere tutto, un passo alla volta
  --update            aggiorna il server nel container che c'è già
  --new               crea un altro container, anche se ce n'è già uno
  --uninstall         elimina il container, dopo aver salvato i dati (chiede conferma)
  --id NUMERO         quale container (con --new: il numero da dargli)
  --list-disks        elenca i dischi collegati e l'UUID da scrivere in --mount
  --dry-run           mostra che cosa farebbe, senza fare nulla
  --yes               con --uninstall, non chiede conferma
  --lang it           lingua dei messaggi: it o en

Come crearlo
  --hostname NOME     nome (palinsestra)
  --cores N           processori (2)
  --memory MB         memoria (2048)
  --disk GB           disco (32; con --recordings 12)
  --swap MB           memoria di scorta sul disco (512)
  --storage NOME      storage di Proxmox per il disco (il più adatto)
  --template-storage NOME
                      storage per il modello di Debian (local)
  --recordings DIR    cartella dell'host, anche di un NAS, in cui registrare
                      (come --mount DIR:/mnt/recordings:recordings)
  --port N            porta del server (8750)
  --worldlivetv       aggiunge i canali WorldLiveTV
  --no-onboot         non accenderlo da solo insieme a Proxmox
  --protection        Proxmox rifiuta di eliminarlo per sbaglio
  --tags A,B          altre etichette, oltre a «palinsestra»
  --timezone ZONA     fuso orario, per esempio Europe/Rome (quello di Proxmox)
  --ask-password      chiede una password per root (senza, si entra con pct enter)
  --ssh-key CHIAVE    chiave pubblica SSH di root, o il file che la contiene

Cartelle e dischi, da ripetere quanto serve; valgono anche per un container che c'è già
  --mount DA:DOVE[:ro][:USO]
                      DA    cartella di Proxmox, oppure un disco: UUID=… o LABEL=…
                      DOVE  percorso dentro il container, per esempio /mnt/video
                      ro    sola lettura
                      USO   recordings, backups o playlists: dice al server di usarla
  --unmount DOVE      toglie il collegamento; i file restano dove sono
  Per esempio: --mount UUID=1234-ABCD:/mnt/usb:recordings
  I dischi non vengono mai formattati.

Rete
  --bridge NOME       bridge (il primo, di solito vmbr0)
  --ip 192.168.1.10/24 --gateway 192.168.1.1
                      indirizzo fisso; senza, lo dà il router (DHCP)
  --ipv6 auto         IPv6: auto, dhcp o un indirizzo con la maschera (spento)
  --gateway6 INDIRIZZO
                      router IPv6, con un indirizzo IPv6 fisso
  --dns A,B           server DNS (quello del router)
  --search-domain A   dominio di ricerca (quello di Proxmox)
  --vlan N            numero della VLAN
  --mtu N             dimensione dei pacchetti (quella del bridge)
  --mac INDIRIZZO     indirizzo della scheda di rete (a caso)

  --keep              se l'installazione fallisce, lascia il container per capire perché
EOF
  else cat <<'EOF'
Creates a Proxmox VE container with Palinsestra Server already installed and running.
Run it in the Shell of the Proxmox host, as root. Without options it picks everything itself.
If the container already exists, the same command updates the server inside it.

What to do
  --wizard            guided installation: choose everything, one step at a time
  --update            updates the server in the existing container
  --new               creates another container, even if there is one already
  --uninstall         deletes the container, after saving the data (asks for confirmation)
  --id NUMBER         which container (with --new: the number to give it)
  --list-disks        lists the connected disks and the UUID to write in --mount
  --dry-run           shows what it would do, without doing anything
  --yes               with --uninstall, skips the confirmation
  --lang en           language of the messages: it or en

How to create it
  --hostname NAME     name (palinsestra)
  --cores N           processors (2)
  --memory MB         memory (2048)
  --disk GB           disk (32; 12 with --recordings)
  --swap MB           spare memory on the disk (512)
  --storage NAME      Proxmox storage for the disk (the most suitable one)
  --template-storage NAME
                      storage for the Debian template (local)
  --recordings DIR    folder of the host, also on a NAS, to record into
                      (same as --mount DIR:/mnt/recordings:recordings)
  --port N            port of the server (8750)
  --worldlivetv       adds the WorldLiveTV channels
  --no-onboot         do not start it together with Proxmox
  --protection        Proxmox refuses to delete it by mistake
  --tags A,B          more tags, besides «palinsestra»
  --timezone ZONE     time zone, for example Europe/Rome (the one of Proxmox)
  --ask-password      asks for a root password (without it, use pct enter)
  --ssh-key KEY       SSH public key for root, or the file containing it

Folders and disks, repeat as needed; they also apply to an existing container
  --mount FROM:TO[:ro][:USE]
                      FROM  folder of Proxmox, or a disk: UUID=… or LABEL=…
                      TO    path inside the container, for example /mnt/video
                      ro    read-only
                      USE   recordings, backups or playlists: tells the server to use it
  --unmount TO        removes the connection; the files stay where they are
  For example: --mount UUID=1234-ABCD:/mnt/usb:recordings
  Disks are never formatted.

Network
  --bridge NAME       bridge (the first one, usually vmbr0)
  --ip 192.168.1.10/24 --gateway 192.168.1.1
                      fixed address; without it, the router assigns one (DHCP)
  --ipv6 auto         IPv6: auto, dhcp or an address with its mask (off)
  --gateway6 ADDRESS  IPv6 router, with a fixed IPv6 address
  --dns A,B           DNS servers (the ones of the router)
  --search-domain A   search domain (the one Proxmox uses)
  --vlan N            VLAN number
  --mtu N             packet size (the one of the bridge)
  --mac ADDRESS       address of the network card (random)

  --keep              if the installation fails, keep the container to find out why
EOF
  fi
}

# ------------------------------------------------------------------- options
ACTION=auto CTID="" NAME=palinsestra CORES=2 MEMORY=2048 DISK="" STORAGE="" RECORDINGS="" PORT=8750 WLTV=0
ONBOOT=1 BRIDGE="" IP=dhcp GATEWAY="" DNS="" VLAN="" KEEP=0 CREATE_OPTS=0
SWAP=512 TEMPLATE_STORAGE="" PROTECTION=0 TAGS=palinsestra ZONE=host ASK_PASSWORD=0 SSH_KEY="" IPV6="" GATEWAY6="" SEARCH="" MTU="" MAC="" WIZARD=0
MOUNTS=() UNMOUNTS=() # MOUNTS: "from|to|ro|use", as in --mount

need() { [ -n "${2:-}" ] || die "$1: manca il valore (vedi --help)" "$1: missing value (see --help)"; }
number() { # NAME VALUE MIN MAX
  case "$2" in
    *[!0-9]* | ??????????*) ;;
    *) if [ "$2" -ge "$3" ] && [ "$2" -le "$4" ]; then return 0; fi ;;
  esac
  die "$1: serve un numero tra $3 e $4" "$1: a number between $3 and $4 is needed"
}
# set_option OPTION VALUE: checks the value and keeps it; empty = back to the initial choice. It
# applies to the options on the command line and to the answers of the guided procedure.
# shellcheck disable=SC2034 # the guided procedure reads FROM and TO
set_option() {
  local v="$2"
  case "$1" in
    --id) [ -z "$v" ] || number "$1" "$v" 100 999999999; CTID="$v" ;;
    --hostname)
      case "$v" in
        *[!A-Za-z0-9-]* | -* | *- | ????????????????????????????????????????????????????????????????*)
          die "--hostname: solo lettere, numeri e trattini" "--hostname: only letters, digits and hyphens" ;;
      esac
      NAME="${v:-palinsestra}" ;;
    --cores) number "$1" "$v" 1 512; CORES="$v" ;;
    --memory) number "$1" "$v" 1024 4194304; MEMORY="$v" ;;
    --swap) number "$1" "$v" 0 1048576; SWAP="$v" ;;
    --disk) [ -z "$v" ] || number "$1" "$v" 8 65536; DISK="$v" ;;
    --storage) STORAGE="$v" ;;
    --template-storage) TEMPLATE_STORAGE="$v" ;;
    --recordings) check_recordings "${v%/}" ;;
    --mount) add_mount "$v" ;;
    --mount-from) check_from "$v"; FROM="$CHECKED" ;;
    --mount-to) check_to "$v"; TO="$CHECKED" ;;
    --unmount) check_to "$v"; UNMOUNTS+=("$CHECKED") ;;
    --port) number "$1" "$v" 1024 65535; PORT="$v" ;;
    --tags)
      v="palinsestra${v:+;${v//,/;}}"
      case "$v" in
        *[!A-Za-z0-9_.+\;-]* | *';;'* | *';' | *';'[.+-]*) die "--tags: solo lettere, numeri, punti e trattini, separati da virgole" \
          "--tags: only letters, digits, dots and hyphens, separated by commas" ;;
      esac
      TAGS="$v" ;;
    --timezone)
      case "$v" in
        "" | host) v=host ;;
        *[!A-Za-z0-9_+/-]* | /*) die "--timezone: scrivi un fuso come Europe/Rome" "--timezone: write a zone such as Europe/Rome" ;;
        *) [ ! -d /usr/share/zoneinfo ] || [ -f "/usr/share/zoneinfo/$v" ] ||
          die "--timezone: $v non esiste; per l'Italia è Europe/Rome" "--timezone: $v does not exist; write it like Europe/Rome" ;;
      esac
      ZONE="$v" ;;
    --ssh-key) check_ssh_key "$v" ;;
    --bridge) BRIDGE="$v" ;;
    --ip)
      case "$v" in
        "" | dhcp) v=dhcp GATEWAY="" ;;
        *) printf '%s\n' "$v" | grep -qE '^([0-9]{1,3}\.){3}[0-9]{1,3}/([1-9]|[12][0-9]|3[0-2])$' ||
          die "--ip: serve l'indirizzo con la maschera, per esempio 192.168.1.10/24" \
            "--ip: the address needs its mask, for example 192.168.1.10/24" ;;
      esac
      IP="$v" ;;
    --gateway)
      [ -z "$v" ] || printf '%s\n' "$v" | grep -qE '^([0-9]{1,3}\.){3}[0-9]{1,3}$' ||
        die "--gateway: serve l'indirizzo del router, per esempio 192.168.1.1" "--gateway: the address of the router is needed, for example 192.168.1.1"
      GATEWAY="$v" ;;
    --ipv6)
      case "$v" in
        "" | auto | dhcp) GATEWAY6="" ;;
        *[!0-9A-Fa-f:/]*) v=- ;;
        *:*/[0-9]*) ;;
        *) v=- ;;
      esac
      [ "$v" != - ] || die "--ipv6: scrivi auto, dhcp oppure un indirizzo con la maschera, per esempio fd00::10/64" \
        "--ipv6: write auto, dhcp or an address with its mask, for example fd00::10/64"
      IPV6="$v" ;;
    --gateway6)
      case "$v" in *[!0-9A-Fa-f:]*) die "--gateway6: serve un indirizzo IPv6, per esempio fd00::1" \
        "--gateway6: an IPv6 address is needed, for example fd00::1" ;; esac
      GATEWAY6="$v" ;;
    --dns)
      case "$v" in *[!0-9A-Fa-f.:,]*) die "--dns: servono indirizzi, per esempio 192.168.1.1 oppure 1.1.1.1,9.9.9.9" \
        "--dns: addresses are needed, for example 192.168.1.1 or 1.1.1.1,9.9.9.9" ;; esac
      DNS="${v//,/ }" ;;
    --search-domain)
      case "$v" in *[!A-Za-z0-9.,-]*) die "--search-domain: scrivi un dominio, per esempio casa.lan" \
        "--search-domain: write a domain, for example home.lan" ;; esac
      SEARCH="${v//,/ }" ;;
    --vlan) [ -z "$v" ] || number "$1" "$v" 1 4094; VLAN="$v" ;;
    --mtu) [ -z "$v" ] || number "$1" "$v" 1280 65535; MTU="$v" ;;
    --mac)
      # The even second digit tells real cards from group addresses, which Proxmox rejects.
      [ -z "$v" ] || printf '%s\n' "$v" | grep -qiE '^[0-9a-f][02468ace](:[0-9a-f]{2}){5}$' ||
        die "--mac: servono sei coppie, per esempio BC:24:11:0A:0B:0C, con la seconda cifra pari (0 2 4 6 8 A C E)" \
          "--mac: six pairs are needed, for example BC:24:11:0A:0B:0C, with an even second digit (0 2 4 6 8 A C E)"
      MAC="$v" ;;
    *) return 1 ;;
  esac
}
check_recordings() {
  local dir="$1"
  # Proxmox does not accept symbolic links in the path: the real one is used.
  case "$dir" in /*) dir="$(realpath -m -- "$dir")" ;; esac
  case "$dir" in
    "") ;;
    *[!A-Za-z0-9._/-]* | */../* | */..) die "--recordings: nel percorso usa solo lettere senza accento, numeri, punti e trattini" \
      "--recordings: only plain letters, digits, dots, hyphens and underscores in the path" ;;
    # System folders, and the root of a storage: if the NAS is off, its folder stays and recordings
    # would go to Proxmox's disk. A subfolder instead disappears with it.
    /etc/* | /usr/* | /boot/* | /proc/* | /sys/* | /dev/* | /run/* | /tmp/* | /bin/* | /sbin/* | /lib*/* | /mnt/pve)
      die "--recordings: scegli un'altra cartella, per esempio /mnt/pve/NOME-DELLO-STORAGE/palinsestra" \
        "--recordings: choose another folder, for example /mnt/pve/STORAGE-NAME/palinsestra" ;;
    /mnt/pve/*/*) ;;
    /mnt/pve/*) die "--recordings: usa una cartella dentro il NAS, per esempio $dir/palinsestra" \
      "--recordings: use a folder inside the NAS, for example $dir/palinsestra" ;;
    /*/*) ;;
    *) die "--recordings: serve il percorso completo di una cartella dedicata, per esempio /mnt/pve/NOME-DELLO-STORAGE/palinsestra" \
      "--recordings: the full path of a dedicated folder is needed, for example /mnt/pve/STORAGE-NAME/palinsestra" ;;
  esac
  RECORDINGS="$dir"
}
# check_from and check_to: --mount's "from" and "to"; the cleaned-up value ends up in CHECKED.
check_from() {
  local v="$1" bad="--mount: non è una cartella né un disco: $1. Scrivi il percorso completo, oppure UUID=… (vedi --list-disks)"
  local bad_en="--mount: not a folder nor a disk: $1. Write the full path, or UUID=… (see --list-disks)"
  case "$v" in
    UUID=* | LABEL=*)
      case "${v#*=}" in "" | *[!A-Za-z0-9._-]*) die "$bad" "$bad_en" ;; esac ;;
    /*)
      case "$v" in *[!A-Za-z0-9._/-]*) die "--mount: nel percorso usa solo lettere senza accento, numeri, punti e trattini: $v" \
        "--mount: only plain letters, digits, dots, hyphens and underscores in the path: $v" ;; esac
      # Proxmox does not accept symbolic links in the path: the real one is used.
      v="$(realpath -m -- "$v")"
      case "$v" in
        / | /mnt | /mnt/pve | /mnt/drives | /media | /opt | /root | /var | /etc | /etc/* | /usr | /usr/* | /boot | /boot/* | /proc | /proc/* | /sys | /sys/* | \
          /dev | /dev/* | /run | /run/* | /tmp | /tmp/* | /bin | /bin/* | /sbin | /sbin/* | /lib*)
          die "--mount: $v è una cartella di sistema di Proxmox: scegline un'altra" "--mount: $v is a system folder of Proxmox: choose another one" ;;
      esac ;;
    *) die "$bad" "$bad_en" ;;
  esac
  CHECKED="$v"
}
check_to() {
  local v="${1%/}"
  case "$v" in
    /*/*) ;;
    *) die "--mount: dentro il container serve un percorso completo di almeno due cartelle, per esempio /mnt/video" \
      "--mount: inside the container a full path of at least two folders is needed, for example /mnt/video" ;;
  esac
  case "$v" in
    *[!A-Za-z0-9._/-]* | *//* | */./* | */. | */../* | */..) die "--mount: nel percorso usa solo lettere senza accento, numeri, punti e trattini: $v" \
      "--mount: only plain letters, digits, dots, hyphens and underscores in the path: $v" ;;
    /etc/* | /usr/* | /boot/* | /proc/* | /sys/* | /dev/* | /run/* | /tmp/* | /bin/* | /sbin/* | /lib*/* | /var/* | /root/* | /home/* | /opt/palinsestra*)
      die "--mount: dentro il container $v serve al sistema: usa per esempio /mnt/video" "--mount: inside the container $v is used by the system: use for example /mnt/video" ;;
  esac
  CHECKED="$v"
}
# add_mount FROM:TO[:ro][:USE]
add_mount() {
  local from to="" ro="" use="" part m rest="$1:"
  from="${rest%%:*}" rest="${rest#*:}"
  [ -z "$rest" ] || { to="${rest%%:*}"; rest="${rest#*:}"; }
  check_from "$from"; from="$CHECKED"
  check_to "$to"; to="$CHECKED"
  while [ -n "$rest" ]; do
    part="${rest%%:*}" rest="${rest#*:}"
    case "$part" in
      ro) ro=ro ;;
      recordings | backups | playlists)
        [ -z "$use" ] || die "--mount: un uso solo per volta: $1" "--mount: only one use at a time: $1"
        use="$part" ;;
      *) die "--mount: non conosco «$part». Dopo la cartella puoi scrivere ro, recordings, backups o playlists" \
        "--mount: unknown «$part». After the folder you can write ro, recordings, backups or playlists" ;;
    esac
  done
  case "$ro$use" in rorecordings | robackups) die "--mount: il server deve scrivere in $to: togli ro" "--mount: the server must write to $to: remove ro" ;; esac
  # The main folder of a NAS stays even when the NAS is off, and one would write to Proxmox's disk.
  # A subfolder instead disappears with it.
  case "$from" in /mnt/pve/*/*) ;; /mnt/pve/*) [ -n "$ro" ] || die "--mount: usa una cartella dentro il NAS, per esempio $from/palinsestra (oppure aggiungi :ro)" \
    "--mount: use a folder inside the NAS, for example $from/palinsestra (or add :ro)" ;; esac
  for m in ${MOUNTS[@]+"${MOUNTS[@]}"}; do
    m="${m#*|}"
    ! overlap "$to" "${m%%|*}" || die "--mount: $to e ${m%%|*} si sovrappongono: scegli due percorsi separati" \
      "--mount: $to and ${m%%|*} overlap: choose two separate paths"
    [ -z "$use" ] || [ "${m##*|}" != "$use" ] || die "--mount: una cartella sola può avere l'uso $use" "--mount: only one folder can have the use $use"
  done
  MOUNTS+=("$from|$to|$ro|$use")
}
overlap() { case "$1/" in "$2"/*) return 0 ;; esac; case "$2/" in "$1"/*) return 0 ;; esac; return 1; }
has_use() { local m; for m in ${MOUNTS[@]+"${MOUNTS[@]}"}; do [ "${m##*|}" != "$1" ] || return 0; done; return 1; }
# The --recordings folder is a --mount like the others.
merge_recordings() {
  [ -z "$RECORDINGS" ] || { local dir="$RECORDINGS"; RECORDINGS=""; add_mount "$dir:$REC:recordings"; }
}
use_name() {
  case "$1" in
    recordings) txt registrazioni recordings ;;
    backups) txt "copie di sicurezza" backups ;;
    playlists) txt playlist playlists ;;
  esac
}
# mount_text ENTRY: "from → to (use, read-only)"
mount_text() {
  local from to ro use more; IFS='|' read -r from to ro use <<<"$1"
  more="$(use_name "$use")"
  [ -z "$ro" ] || more="${more:+$more, }$(txt "sola lettura" "read-only")"
  printf '%s → %s%s' "$from" "$to" "${more:+ ($more)}"
}
# The key written in the command, or in a file on the host. It is public, not a secret.
check_ssh_key() {
  local key
  case "$1" in
    "" | ssh-*\ * | ecdsa-*\ * | sk-*\ *) key="$1" ;;
    *) key="$(cat -- "$1" 2>/dev/null)" ||
      die "--ssh-key: scrivi la chiave pubblica intera tra apici, oppure un file che esiste." \
        "--ssh-key: write the whole public key in quotes, or a file that exists." ;;
  esac
  case "$key" in *"PRIVATE KEY"*) die "--ssh-key: questa è la chiave PRIVATA, da non dare a nessuno. Serve quella che finisce in .pub" \
    "--ssh-key: this is the PRIVATE key, never give it to anyone. The one ending in .pub is needed" ;; esac
  [ -z "$key" ] || printf '%s\n' "$key" | ssh-keygen -l -f - >/dev/null 2>&1 ||
    die "--ssh-key: non è una chiave pubblica completa. Copiala di nuovo, tutta su una riga." \
      "--ssh-key: this is not a complete public key. Copy it again, all on one line."
  SSH_KEY="$key"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --wizard) WIZARD=1 ;;
    --update) ACTION=update ;;
    --new) ACTION=new ;;
    --uninstall) ACTION=uninstall ;;
    --list-disks) ACTION=list ;;
    --dry-run) DRY=1 ;;
    --yes | -y) YES=1 ;;
    --keep) KEEP=1 ;;
    --lang) shift ;; # already read by comune.sh
    -h | --help) usage; exit 0 ;;
    --no-onboot) ONBOOT=0 CREATE_OPTS=1 ;;
    --worldlivetv) WLTV=1 CREATE_OPTS=1 ;;
    --protection) PROTECTION=1 CREATE_OPTS=1 ;;
    --ask-password) ASK_PASSWORD=1 CREATE_OPTS=1 ;;
    --mount | --unmount) need "$@"; set_option "$1" "$2"; shift ;;
    --id | --hostname | --cores | --memory | --swap | --disk | --storage | --template-storage | --recordings | --port | --tags | --timezone | \
      --ssh-key | --bridge | --ip | --gateway | --ipv6 | --gateway6 | --dns | --search-domain | --vlan | --mtu | --mac)
      need "$@"
      [ "$1" = --id ] || CREATE_OPTS=1
      set_option "$1" "$2"
      shift ;;
    *) unknown_option "$1" ;;
  esac
  shift || true
done
[ "$IP" = dhcp ] || [ -n "$GATEWAY" ] || [ "$WIZARD" = 1 ] ||
  die "Con --ip serve anche --gateway: è l'indirizzo del router, per esempio 192.168.1.1" \
    "--ip also needs --gateway: it is the address of the router, for example 192.168.1.1"

# -------------------------------------------------------------------- checks
for tool in pct pveam pvesm pvesh pveversion; do
  command -v "$tool" >/dev/null 2>&1 ||
    die "Questo comando va dato all'host Proxmox VE: nella pagina di Proxmox, clic sul nome del nodo e poi Shell. Qui invece siamo altrove, per esempio dentro un container o una macchina virtuale. Su un sistema senza Proxmox usa install/server-linux.sh" \
      "This command is for the Proxmox VE host: in the Proxmox page, click the node name and then Shell. This is somewhere else, for example inside a container or a virtual machine. On a system without Proxmox use install/server-linux.sh"
done
[ "$(id -u)" = 0 ] || die "Servono i permessi di amministratore: entra in Proxmox come root." \
  "Administrator rights are needed: log in to Proxmox as root."
pve="$(pveversion | sed -n 's|^pve-manager/\([0-9]*\).*|\1|p')"
[ "${pve:-0}" -ge 8 ] || die "Serve Proxmox VE 8 o successivo." "Proxmox VE 8 or newer is needed."
load drives.sh
if [ "$ACTION" = list ]; then list_disks; exit 0; fi
NODE="$(hostname -s)"
info "Guardo com'è fatto questo Proxmox…" "Looking at this Proxmox…"

# Puts on a single line a list that has one entry per line.
flat() { printf '%s\n' "$1" | paste -sd ' ' -; }

# Containers created by this script: "node number", one per line.
ours() {
  local f
  for f in /etc/pve/nodes/*/lxc/*.conf; do
    if [ -f "$f" ] && grep -q "^#.*$MARK" "$f"; then
      f="${f#/etc/pve/nodes/}"
      printf '%s %s\n' "${f%%/*}" "$(basename "$f" .conf)"
    fi
  done
}

# Chooses in CTID the container to work on (empty if there is none).
pick() {
  local all mine other
  all="$(ours)"
  mine="$(printf '%s\n' "$all" | awk -v n="$NODE" '$1 == n { print $2 }')"
  other="$(printf '%s\n' "$all" | awk -v n="$NODE" 'NF && $1 != n { print $2 " (" $1 ")" }')"
  if [ -n "$CTID" ]; then
    printf '%s\n' "$mine" | grep -qx "$CTID" ||
      die "Il container $CTID non è stato creato da questo script, oppure non è su questo nodo: non lo tocco." \
        "Container $CTID was not created by this script, or is not on this node: leaving it alone."
    return
  fi
  if [ "$(printf '%s\n' "$mine" | wc -l)" -gt 1 ]; then
    die "Ci sono più container di Palinsestra ($(flat "$mine")): scegli con --id NUMERO" \
      "There is more than one Palinsestra container ($(flat "$mine")): choose with --id NUMBER"
  fi
  CTID="$mine"
  if [ -z "$CTID" ] && [ -n "$other" ]; then
    die "Il container di Palinsestra è su un altro nodo: $(flat "$other"). Dai lì il comando, oppure aggiungi --new per crearne uno qui." \
      "The Palinsestra container is on another node: $(flat "$other"). Run the command there, or add --new to create one here."
  fi
}

# If the host reaches the Internet through a proxy, the container must too.
PROXY=()
for v in http_proxy https_proxy no_proxy PALINSESTRA_RELEASE_URL; do [ -z "${!v:-}" ] || PROXY+=("$v=${!v}"); done
# in_ct COMMAND...: runs it as root in the container.
in_ct() { pct exec "$CTID" -- env LANG=C.UTF-8 HOME=/root ${PROXY[@]+"${PROXY[@]}"} "$@" </dev/null; }
# server_dir: where the install script is in the container. Older containers move to the ready-made server by themselves
# at the first update.
server_dir() { if in_ct test -x "$SRC/install/server-linux.sh"; then printf '%s' "$SRC"; else printf '%s' "$CLONE"; fi; }
# Like in_ct, but it shows it and respects --dry-run.
run_ct() { printf '  $ pct exec %s -- %s\n' "$CTID" "$*"; [ "$DRY" = 1 ] || in_ct "$@"; }
start_ct() {
  [ "$(pct status "$CTID" 2>/dev/null)" = "status: running" ] || run pct start "$CTID"
  [ "$DRY" = 0 ] || return 0
  local end=$((SECONDS + 60))
  while [ "$SECONDS" -lt "$end" ]; do if in_ct true 2>/dev/null; then return 0; fi; sleep 1; done
  die "Il container $CTID non si accende." "Container $CTID does not start."
}
address() { in_ct ip -4 -o addr show dev eth0 scope global 2>/dev/null | awk '{ sub("/.*", "", $4); print $4; exit }'; }
finished_dry() {
  [ "$DRY" = 1 ] || return 0
  say "Era solo una prova: non ho cambiato nulla." "This was only a dry run: nothing was changed."
  exit 0
}

# What this Proxmox offers: "name type free-KB" for the disks, one name per line for the rest.
list_bridges() { find /sys/class/net/vmbr*/bridge -maxdepth 0 2>/dev/null | cut -d/ -f5 | sort -V || true; }
list_disks() { pvesm status --content rootdir 2>/dev/null | awk 'NR > 1 && $3 == "active" { print $1, $2, $6 }'; }
list_stores() { pvesm status --content vztmpl 2>/dev/null | awk 'NR > 1 && $3 == "active" { print $1 }'; }
best_disk() {
  printf '%s\n' "$1" | awk '
    $2 ~ /^(nfs|cifs|glusterfs|cephfs)$/ { next }
    { score = $3 + 1; if ($1 == "local-lvm" || $1 == "local-zfs") score += 1e15
      if (score > best) { best = score; name = $1 } }
    END { print name }'
}

# --------------------------------------------------------- folders and drives
as_server() { setpriv --reuid "$HOST_UID" --regid "$HOST_UID" --clear-groups "$@" 2>/dev/null; }
can_write() { local file="$1/.palinsestra-test-$$"; as_server touch "$file" && rm -f "$file"; }
is_empty_dir() { [ -z "$(find "$1" -mindepth 1 -maxdepth 1 ! -name lost+found -print -quit)" ]; }
# check_mounts: what can be checked before touching anything.
check_mounts() {
  local m from nas
  for m in ${MOUNTS[@]+"${MOUNTS[@]}"}; do
    from="${m%%|*}"
    case "$from" in UUID=* | LABEL=*) find_drive "$from"; continue ;; esac
    [ ! -e "$from" ] || [ -d "$from" ] || die "$from non è una cartella." "$from is not a folder."
    [ ! -d "$from" ] || continue
    case "$from" in /mnt/pve/*)
      nas="$(printf '%s' "$from" | cut -d/ -f1-4)"
      mountpoint -q "$nas" || die "In questo momento $nas non è collegato: controlla il nome in Datacenter › Storage e che il NAS sia acceso." \
        "$nas is not connected right now: check the name in Datacenter › Storage and that the NAS is on." ;;
    esac
    [ -d "$(dirname "$from")" ] || die "La cartella $(dirname "$from") non esiste: controlla il percorso." \
      "The folder $(dirname "$from") does not exist: check the path."
  done
}
# prepare_mounts: connects the drives, creates missing folders and checks permissions. Fills READY
# ("host folder|to|ro") and SERVER_DIRS (the options for server-linux.sh).
READY=() SERVER_DIRS=() MADE_DIRS=()
make_dir() { # creates a folder and gives it to the server
  [ ! -d "$1" ] || return 0
  run mkdir "$1" || die "Non riesco a creare $1: se è un disco, potrebbe essere in sola lettura." "Cannot create $1: if it is a disk, it may be read-only."
  [ "$DRY" = 0 ] || return 0
  MADE_DIRS+=("$1")
  chown "$HOST_UID:$HOST_UID" "$1" 2>/dev/null || true
}
prepare_mounts() {
  local m from to ro use dir inner
  for m in ${MOUNTS[@]+"${MOUNTS[@]}"}; do
    IFS='|' read -r from to ro use <<<"$m"
    say "$(mount_text "$m")"
    dir="$from" inner="$to"
    case "$from" in
      UUID=* | LABEL=*)
        find_drive "$from"
        use_drive "$DRIVE" "$HOST_UID"
        dir="$DRIVE_MOUNT"
        # A drive may already contain other things: the server only writes in a folder of its own.
        case "$use" in recordings | backups)
          make_dir "$dir/palinsestra"; make_dir "$dir/palinsestra/$use"
          inner="$to/palinsestra/$use" ;;
        esac ;;
      *) make_dir "$dir" ;;
    esac
    READY+=("$dir|$to|$ro")
    [ -z "$use" ] || SERVER_DIRS+=("--$use" "$inner")
    [ "$DRY" = 0 ] || continue
    check_access "$dir${inner#"$to"}" "$ro" "$use"
    if findmnt -rno TARGET | grep -q "^$dir/"; then
      info "! Dentro $dir ci sono altri dischi collegati: nel container quelle cartelle si vedono vuote. Aggiungili uno per uno." \
        "! Other disks are mounted inside $dir: in the container those folders look empty. Add them one by one."
    fi
  done
}
# check_access FOLDER RO USE: tests with the user number the server has as seen from the host. An
# empty folder can be assigned to the server; one already in use keeps its owner.
check_access() {
  if [ -n "$2" ] || [ "$3" = playlists ]; then
    if as_server test -r "$1" -a -x "$1"; then info "✓ Il server la potrà leggere" "✓ The server will be able to read it"
    else info "! Il server non potrebbe leggere $1: per Proxmox è l'utente numero $HOST_UID. Come rimediare: docs/guide/mount-point.md, «I permessi»" \
      "! The server could not read $1: for Proxmox it is user number $HOST_UID. How to fix it: docs/guide/en/mount-points.md, “The permissions”"; fi
    return 0
  fi
  if ! can_write "$1" && is_empty_dir "$1"; then chown "$HOST_UID:$HOST_UID" "$1" 2>/dev/null || true; fi
  if can_write "$1"; then info "✓ Il server ci potrà scrivere" "✓ The server will be able to write there"; return 0; fi
  [ -n "$3" ] || { info "! Il server la vedrà ma non potrà scriverci (per Proxmox è l'utente numero $HOST_UID). Come rimediare: docs/guide/mount-point.md, «I permessi»" \
    "! The server will see it but cannot write there (for Proxmox it is user number $HOST_UID). How to fix it: docs/guide/en/mount-points.md, “The permissions”"; return 0; }
  die "Il server non potrebbe scrivere in $1: per Proxmox è l'utente numero $HOST_UID e quella cartella non glielo permette. Come rimediare, su un disco o su un NAS: docs/guide/mount-point.md, «I permessi»" \
    "The server could not write to $1: for Proxmox it is user number $HOST_UID and that folder does not allow it. How to fix it, on a disk or on a NAS: docs/guide/en/mount-points.md, “The permissions”"
}
undo_mounts() {
  local i
  for ((i = ${#MADE_DIRS[@]} - 1; i >= 0; i--)); do rmdir "${MADE_DIRS[$i]}" 2>/dev/null || true; done # only if it is empty
  forget_drives
}
# A container's mount points: "mp0|folder or drive|to|ro", one per line.
ct_mounts() {
  pct config "$1" | sed -n 's/^\(mp[0-9]*\): \(.*\)$/\1 \2/p' | awk '{
    n = split(substr($0, length($1) + 2), part, ","); at = ro = ""
    for (i = 2; i <= n; i++) { if (part[i] ~ /^mp=/) at = substr(part[i], 4); if (part[i] == "ro=1") ro = "ro" }
    sub(/\/$/, "", at); print $1 "|" part[1] "|" at "|" ro }'
}
# What change_mounts has changed so far. From when it switches the container off until the container is on again, whatever
# stops the script (an error, Ctrl+C, the page of Proxmox closed) goes through mounts_back.
CHANGING=0 PROTECTED=0 LINKED=() UNLINKED=()
mounts_back() {
  local key end=$((SECONDS + 75))
  CHANGING=0
  # It may still be switching off: nothing can be changed until it has finished.
  while [ "$(pct status "$CTID" 2>/dev/null)" = "status: running" ] && ! pct stop "$CTID" >/dev/null 2>&1 && [ "$SECONDS" -lt "$end" ]; do sleep 2; done
  for key in ${LINKED[@]+"${LINKED[@]}"}; do pct set "$CTID" --delete "$key" || true; done
  [ "${#UNLINKED[@]}" = 0 ] || pct set "$CTID" "${UNLINKED[@]}" || true
  [ "$PROTECTED" = 0 ] || pct set "$CTID" --protection 1 || true
  pct start "$CTID" || true
}
# shellcheck disable=SC2317
change_ended() {
  local code=$?
  trap '' INT TERM HUP
  if [ "$CHANGING" = 1 ]; then
    info "Mi sono fermato a metà: rimetto le cartelle di prima e riaccendo il container." \
      "Stopped halfway: putting the previous folders back and turning the container on again." >&2 || true
    mounts_back >&2
    info "Le cartelle non sono cambiate. Puoi rilanciare lo stesso comando." "The folders were not changed. You can run the same command again." >&2 || true
  fi
  [ "$DRY" = 1 ] || undo_mounts
  exit "$code"
}
# change_mounts: applies --unmount and --mount to container CTID, which already exists.
change_mounts() {
  local now line key vol at ro ready dir to mode dest env name i found keep=() add=() del=()
  now="$(ct_mounts "$CTID")"
  for dest in ${UNMOUNTS[@]+"${UNMOUNTS[@]}"}; do
    found=0
    while IFS='|' read -r key vol at ro; do
      [ -n "$key" ] && [ "$at" = "$dest" ] || continue
      case "$vol" in /*) ;; *) die "$dest è un disco virtuale del container, non una cartella collegata: si toglie dalla pagina di Proxmox, in Resources." \
        "$dest is a virtual disk of the container, not a linked folder: remove it from the Proxmox page, in Resources." ;; esac
      del+=("$key"); found=1
    done <<<"$now"
    [ "$found" = 1 ] || info "$dest non è collegata: niente da togliere." "$dest is not linked: nothing to remove."
  done
  check_mounts
  while IFS='|' read -r key vol at ro; do
    if [ -n "$key" ]; then case " ${del[*]-} " in *" $key "*) ;; *) keep+=("$key|$vol|$at|$ro") ;; esac; fi
  done <<<"$now"
  # First check whether something is already there, then touch the drives.
  trap change_ended EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM HUP
  prepare_mounts
  for ready in ${READY[@]+"${READY[@]}"}; do
    IFS='|' read -r dir to mode <<<"$ready"
    found=0
    for line in ${keep[@]+"${keep[@]}"}; do
      IFS='|' read -r key vol at ro <<<"$line"
      if [ "$vol|$at|$ro" = "$dir|$to|$mode" ]; then found=1; info "✓ $to è già collegata" "✓ $to is already linked"
      elif overlap "$at" "$to"; then
        die "Nel container $CTID in $at c'è già $vol. Per cambiarla aggiungi: --unmount $at" "In container $CTID, $at already shows $vol. To change it add: --unmount $at"
      fi
    done
    [ "$found" = 1 ] || add+=("$ready")
  done
  # If a folder the server is using is removed, it goes back to its own.
  for name in recordings backups playlists; do
    case " ${SERVER_DIRS[*]-} " in *" --$name "*) continue ;; esac
    env="$(in_ct systemctl show palinsestra -p Environment --value 2>/dev/null | tr ' ' '\n' | sed -n "s/^PALINSESTRA_$(server_var "$name")=//p" | tail -1 || true)"
    for dest in ${UNMOUNTS[@]+"${UNMOUNTS[@]}"}; do case "$env/" in "$dest"/*) SERVER_DIRS+=("--$name" default) ;; esac; done
  done
  if [ "${#add[@]}${#del[@]}" = 00 ]; then trap - EXIT INT TERM HUP; return 0; fi

  say "Cambio le cartelle del container $CTID (lo spengo e lo riaccendo)" "Changing the folders of container $CTID (it is turned off and on again)"
  CHANGING=$((1 - DRY))
  if grep -q '^protection: 1' "/etc/pve/lxc/$CTID.conf" 2>/dev/null; then PROTECTED=1; run pct set "$CTID" --protection 0; fi
  run pct shutdown "$CTID" --forceStop 1 --timeout 60
  for key in ${del[@]+"${del[@]}"}; do
    UNLINKED+=("--$key" "$(pct config "$CTID" | sed -n "s/^$key: //p")")
    run pct set "$CTID" --delete "$key"
  done
  found=1 i=0
  for ready in ${add[@]+"${add[@]}"}; do
    IFS='|' read -r dir to mode <<<"$ready"
    while printf '%s\n' "$now" | grep -q "^mp$i|"; do i=$((i + 1)); done
    LINKED+=("mp$i")
    run pct set "$CTID" "--mp$i" "$dir,mp=$to${mode:+,ro=1}" || { found=0; break; }
    i=$((i + 1))
  done
  if [ "$found" = 0 ] || ! (start_ct); then
    info "✗ Così il container non si accende: rimetto le cartelle di prima." "✗ The container does not start this way: putting the previous folders back." >&2
    mounts_back
    die "Le cartelle non sono cambiate: il motivo è scritto qui sopra." "The folders were not changed: the reason is shown above."
  fi
  [ "$PROTECTED" = 0 ] || run pct set "$CTID" --protection 1
  CHANGING=0
  trap - EXIT INT TERM HUP
}
server_var() { case "$1" in recordings) echo RECORDINGS_DIR ;; backups) echo BACKUP_DIR ;; playlists) echo PLAYLIST_DIR ;; esac; }

if [ "$WIZARD" = 1 ]; then
  load wizard.sh
  load proxmox-wizard.sh
  wizard
fi

# ------------------------------------------------------------------- deletion
if [ "$ACTION" = uninstall ]; then
  pick
  [ -n "$CTID" ] || die "Su questo nodo non c'è nessun container creato da questo script." \
    "There is no container created by this script on this node."
  save="/root/palinsestra-data-$CTID-$(date +%Y%m%d-%H%M%S).tar.gz"
  say "Elimino il container $CTID" "Deleting container $CTID"
  start_ct
  if [ "$DRY" = 0 ]; then
    size="$(in_ct sh -c 'cd /var/lib/palinsestra/recordings 2>/dev/null && [ -n "$(ls -A)" ] && du -sh . | cut -f1' || true)"
    [ -z "$size" ] || info "! Le registrazioni DENTRO il container ($size) andranno perse: se ti servono, scaricale prima dalla pagina del server." \
      "! The recordings INSIDE the container ($size) will be lost: if you need them, download them first from the server page."
  fi
  info "Prima salvo su Proxmox playlist, impostazioni, utenti e token: $save" \
    "First, playlists, settings, users and token are saved on Proxmox: $save"
  info "Le registrazioni in una cartella di Proxmox o di un NAS restano dove sono." \
    "Recordings in a folder of Proxmox or of a NAS stay where they are."
  if ! ask "Elimino il container $CTID e il suo disco?" "Delete container $CTID and its disk?"; then
    info "Non ho cambiato nulla." "Nothing was changed."
    exit 0
  fi
  finished_dry
  in_ct systemctl stop palinsestra || true
  if ! (umask 077; in_ct tar -C /var/lib -cz --numeric-owner --exclude=palinsestra/recordings \
    --exclude=palinsestra/cache palinsestra >"$save") || ! tar -tzf "$save" >/dev/null; then
    rm -f "$save"
    in_ct systemctl start palinsestra || true
    die "Non riesco a salvare i dati, quindi non elimino nulla. Se non ti servono: pct destroy $CTID --force" \
      "The data cannot be saved, so nothing is deleted. If you do not need it: pct destroy $CTID --force"
  fi
  run pct stop "$CTID"
  # Whoever used --protection did it against mistakes: here confirmation was already given.
  if grep -q '^protection: 1' "/etc/pve/lxc/$CTID.conf"; then run pct set "$CTID" --protection 0; fi
  run pct destroy "$CTID" --purge 1
  say "✓ Container $CTID eliminato" "✓ Container $CTID deleted"
  info "I tuoi dati sono in $save (contiene password: custodiscilo)." \
    "Your data is in $save (it contains passwords: keep it safe)."
  exit 0
fi

# -------------------------------------------------------------------- update
[ "$ACTION" = new ] || {
  # A number not in use yet, without --new, means "create it with this number".
  if [ "$ACTION" = update ] || [ -z "$CTID" ] || compgen -G "/etc/pve/nodes/*/*/$CTID.conf" >/dev/null; then pick; else ACTION=new; fi
}
if [ "$ACTION" = update ] && [ -z "$CTID" ]; then
  die "Su questo nodo non c'è ancora un container di Palinsestra: per crearlo, lancia il comando senza --update." \
    "There is no Palinsestra container on this node yet: to create it, run the command without --update."
fi
if [ "$ACTION" != new ] && [ -n "$CTID" ]; then
  say "Il container di Palinsestra c'è già (numero $CTID): aggiorno il server che contiene" \
    "The Palinsestra container already exists (number $CTID): updating the server inside it"
  [ "$CREATE_OPTS" = 0 ] ||
    info "! Le opzioni di creazione non valgono per un container che c'è già. Per crearne un altro: --new" \
      "! Creation options do not apply to an existing container. To create another one: --new"
  info "Playlist, registrazioni e impostazioni restano come sono." "Playlists, recordings and settings stay as they are."
  start_ct
  if [ "${#MOUNTS[@]}${#UNMOUNTS[@]}" = 00 ]; then
    run_ct "$(server_dir)/install/server-linux.sh" --update --lang "$UI_LANG"
  else
    change_mounts
    # The new version first: the previous one might not know these options.
    run_ct "$(server_dir)/install/server-linux.sh" --update --lang "$UI_LANG" ||
      die "Le cartelle sono collegate, ma il server non si è aggiornato. Rilancia lo stesso comando." \
        "The folders are linked, but the server was not updated. Run the same command again."
    run_ct "$(server_dir)/install/server-linux.sh" --lang "$UI_LANG" ${SERVER_DIRS[@]+"${SERVER_DIRS[@]}"}
    info "! Il backup di Proxmox NON contiene le cartelle e i dischi collegati." "! The Proxmox backup does NOT contain the linked folders and disks."
  fi
  finished_dry
  exit 0
fi

# ------------------------------------------------------------------ creation
[ "${#UNMOUNTS[@]}" = 0 ] || die "--unmount serve per un container che c'è già." "--unmount is for an existing container."
[ "$pve" -ge 9 ] || info "! Proxmox VE $pve non riceve più aggiornamenti di sicurezza: conviene passare alla versione nuova." \
  "! Proxmox VE $pve no longer gets security updates: moving to the new version is advisable."

if [ -z "$CTID" ]; then
  CTID="$(pvesh get /cluster/nextid)"
elif compgen -G "/etc/pve/nodes/*/*/$CTID.conf" >/dev/null; then
  die "Il numero $CTID è già usato da un altro container o da una macchina virtuale." \
    "Number $CTID is already used by another container or virtual machine."
fi

# Network.
bridges="$(list_bridges)"
if [ -z "$BRIDGE" ]; then BRIDGE="$(printf '%s\n' "$bridges" | head -1)"; fi
[ -n "$BRIDGE" ] || die "Non trovo un bridge di rete (di solito vmbr0). In Proxmox: nodo › System › Network." \
  "No network bridge found (usually vmbr0). In Proxmox: node › System › Network."
[ -d "/sys/class/net/$BRIDGE" ] || die "Il bridge $BRIDGE non esiste. Ci sono: $(flat "$bridges")" \
  "Bridge $BRIDGE does not exist. Available: $(flat "$bridges")"
net="name=eth0,bridge=$BRIDGE,ip=$IP"
[ -z "$GATEWAY" ] || net="$net,gw=$GATEWAY"
[ -z "$IPV6" ] || net="$net,ip6=$IPV6"
[ -z "$GATEWAY6" ] || net="$net,gw6=$GATEWAY6"
[ -z "$VLAN" ] || net="$net,tag=$VLAN"
[ -z "$MTU" ] || net="$net,mtu=$MTU"
[ -z "$MAC" ] || net="$net,hwaddr=$MAC"

merge_recordings
check_mounts

# Disk: the chosen storage, or local-lvm or local-zfs, or the one with most free space. Never a
# network storage by itself: Palinsestra's database wants a local disk (docs/DATA_AND_BACKUP.md).
if [ -z "$DISK" ]; then if has_use recordings; then DISK=12; else DISK=32; fi; fi
disks="$(list_disks)"
[ -n "$disks" ] || die "Nessuno storage di Proxmox accetta i dischi dei container. In Datacenter › Storage apri uno storage e aggiungi «Container» a Content." \
  "No Proxmox storage accepts container disks. In Datacenter › Storage open a storage and add «Container» to Content."
names="$(printf '%s\n' "$disks" | cut -d' ' -f1)"
if [ -n "$STORAGE" ]; then
  printf '%s\n' "$names" | grep -qxF -- "$STORAGE" ||
    die "Lo storage $STORAGE non esiste, è spento o non accetta container. Vanno bene: $(flat "$names")" \
      "Storage $STORAGE does not exist, is off or does not accept containers. Suitable: $(flat "$names")"
else
  STORAGE="$(best_disk "$disks")"
  [ -n "$STORAGE" ] || die "Ci sono solo storage di rete, sconsigliati per il disco del container. Se lo vuoi comunque: --storage NOME" \
    "Only network storages are available, not recommended for the container disk. If you want one anyway: --storage NAME"
fi
free="$(printf '%s\n' "$disks" | awk -v s="$STORAGE" '$1 == s { print int($3 / 1048576) }')"
[ "$free" -ge "$DISK" ] || die "Su $STORAGE restano $free GB e ne servono $DISK. Fai spazio, oppure usa --storage NOME o --disk GB (almeno 8)." \
  "$STORAGE has $free GB left and $DISK are needed. Free some space, or use --storage NAME or --disk GB (at least 8)."

# Most recent Debian 13 template for this processor: Proxmox's list has one for each kind.
arch="$(dpkg --print-architecture)"
stores="$(list_stores)"
[ -n "$stores" ] || die "Nessuno storage di Proxmox accetta i modelli. In Datacenter › Storage apri «local» e aggiungi «Container template» a Content." \
  "No Proxmox storage accepts templates. In Datacenter › Storage open «local» and add «Container template» to Content."
if [ -n "$TEMPLATE_STORAGE" ]; then
  printf '%s\n' "$stores" | grep -qxF -- "$TEMPLATE_STORAGE" ||
    die "Lo storage $TEMPLATE_STORAGE non esiste, è spento o non accetta modelli. Vanno bene: $(flat "$stores")" \
      "Storage $TEMPLATE_STORAGE does not exist, is off or does not accept templates. Suitable: $(flat "$stores")"
  store="$TEMPLATE_STORAGE"
elif printf '%s\n' "$stores" | grep -qx local; then store=local; else store="$(printf '%s\n' "$stores" | head -1)"; fi
newest() { grep -o "debian-13-standard_[^ /]*_$arch\.tar\.[a-z]*" | sort -V | tail -1 || true; }
if [ "$DRY" = 0 ]; then pveam update >/dev/null 2>&1 || true; fi # if it fails, the list already there is used
have="$(pveam list "$store" 2>/dev/null | newest)"
template="$(pveam available --section system 2>/dev/null | newest)"
[ -n "$template" ] || template="$have"
[ -n "$template" ] || die "Non trovo il modello di Debian 13 per questo processore ($arch): controlla che Proxmox raggiunga Internet." \
  "The Debian 13 template for this processor ($arch) was not found: check that Proxmox can reach the Internet."

mounts=""
has_use recordings || mounts="  • $(txt "registrare sul suo disco" "record on its own disk")"$'\n'
for m in ${MOUNTS[@]+"${MOUNTS[@]}"}; do mounts="$mounts  • $(txt "collegare" "link") $(mount_text "$m")"$'\n'; done
say "Che cosa sto per fare" "What is about to happen"
if [ "$UI_LANG" = it ]; then
  if [ "$IP" = dhcp ]; then where="lo dà il router"; else where="$IP"; fi
  cat <<EOF
  • creare il container numero $CTID, «$NAME»: un piccolo sistema Debian 13 separato dal resto
  • dargli $CORES processori, $MEMORY MB di memoria e $DISK GB di disco su «$STORAGE»
  • collegarlo alla rete di casa con $BRIDGE${VLAN:+, VLAN $VLAN} (indirizzo: $where)
$mounts  • installarci dentro Palinsestra Server
  Gli altri container e le macchine virtuali non vengono toccati.
EOF
else
  if [ "$IP" = dhcp ]; then where="assigned by the router"; else where="$IP"; fi
  cat <<EOF
  • create container number $CTID, «$NAME»: a small Debian 13 system, separate from the rest
  • give it $CORES processors, $MEMORY MB of memory and $DISK GB of disk on «$STORAGE»
  • connect it to the home network with $BRIDGE${VLAN:+, VLAN $VLAN} (address: $where)
$mounts  • install Palinsestra Server inside it
  Other containers and virtual machines are not touched.
EOF
fi

# The password is asked for: written in the command it would stay in Proxmox's history.
password=""
if [ "$ASK_PASSWORD" = 1 ] && [ "$DRY" = 0 ]; then
  [ -t 0 ] || die "--ask-password: serve un terminale in cui scrivere la password." "--ask-password: a terminal is needed to type the password."
  say "Password di root del nuovo container (mentre scrivi non si vede nulla: è normale)" \
    "Root password of the new container (nothing shows while you type: that is normal)"
  while :; do
    read -r -s -p "  $(txt 'Password (almeno 8 caratteri): ' 'Password (at least 8 characters): ')" password; echo
    if [ "${#password}" -lt 8 ]; then info "✗ Troppo corta." "✗ Too short."; continue; fi
    read -r -s -p "  $(txt 'Di nuovo: ' 'Again: ')" again; echo
    if [ "$password" = "$again" ]; then break; fi
    info "✗ Le due non sono uguali." "✗ The two do not match."
  done
fi

# From here on, if something goes wrong only what was created in this run is removed.
RUN_ID="$MARK $(date +%s)-$$"
ok=0
# shellcheck disable=SC2317
cleanup() {
  local code=$? conf="/etc/pve/lxc/$CTID.conf"
  trap '' INT TERM HUP
  if [ "$ok" = 1 ] || [ "$DRY" = 1 ]; then return 0; fi
  if [ -f "$conf" ] && grep -qF "$RUN_ID" "$conf"; then
    if [ "$KEEP" = 1 ]; then
      info "Lascio il container $CTID, come hai chiesto. Per entrarci: pct enter $CTID" \
        "Keeping container $CTID, as you asked. To get in: pct enter $CTID"
    else
      info "Tolgo il container $CTID appena creato: tutto il resto è come prima." \
        "Removing container $CTID just created: everything else is as before."
      pct stop "$CTID" >/dev/null 2>&1 || true
      pct destroy "$CTID" --purge 1 >/dev/null 2>&1 ||
        info "! Non ci sono riuscito. A mano: pct destroy $CTID --force" "! That failed. By hand: pct destroy $CTID --force"
    fi
  fi >&2
  [ "$KEEP" = 1 ] || undo_mounts >&2
  exit "$code"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

prepare_mounts

say "1/4 · Modello di Debian" "1/4 · Debian template"
if [ "$template" = "$have" ]; then info "✓ C'è già: $template" "✓ Already there: $template"
else run pveam download "$store" "$template" || die "Non riesco a scaricare $template." "Cannot download $template."; fi

say "2/4 · Creo il container $CTID" "2/4 · Creating container $CTID"
notes="$(txt "**Palinsestra Server**

Creato da install/proxmox-lxc.sh: lo stesso comando lo aggiorna.

Non cancellare la riga qui sotto, serve allo script per riconoscerlo." "**Palinsestra Server**

Created by install/proxmox-lxc.sh: the same command updates it.

Do not delete the line below, the script uses it to recognise it.")

$RUN_ID"
set -- "$CTID" "$store:vztmpl/$template" --hostname "$NAME" --ostype debian --unprivileged 1 --features nesting=1 \
  --cores "$CORES" --memory "$MEMORY" --swap "$SWAP" --rootfs "$STORAGE:$DISK" --net0 "$net" --onboot "$ONBOOT" \
  --timezone "$ZONE" --tags "$TAGS"
[ -z "$DNS" ] || set -- "$@" --nameserver "$DNS"
[ -z "$SEARCH" ] || set -- "$@" --searchdomain "$SEARCH"
i=0
for m in ${READY[@]+"${READY[@]}"}; do
  IFS='|' read -r dir to ro <<<"$m"
  set -- "$@" "--mp$i" "$dir,mp=$to${ro:+,ro=1}"
  i=$((i + 1))
done
info "\$ pct create $*"
create() {
  if [ -z "$SSH_KEY" ]; then pct create "$@"; else pct create "$@" --ssh-public-keys <(printf '%s\n' "$SSH_KEY"); fi
}
[ "$DRY" = 1 ] || create "$@" --description "$notes" >/dev/null ||
  die "Proxmox non è riuscito a creare il container: il motivo è scritto qui sopra." \
    "Proxmox could not create the container: the reason is shown above."
# With the address given by the router, Debian also takes its DNS and erases the chosen ones: here these stay.
# shellcheck disable=SC2016
keep_dns() {
  in_ct sh -ec 'hooks=/etc/dhcp/dhclient-enter-hooks.d file=/etc/resolv.conf
[ ! -d "$hooks" ] || printf "%s\n" "# Written by install/proxmox-lxc.sh: keep the DNS set in Proxmox, not the one of the router." \
  "make_resolv_conf() { :; }" >"$hooks/palinsestra-dns"
old="$(grep ^nameserver "$file" || true)"
{ [ -z "$1" ] || echo "search $1"
  if [ -n "$2" ]; then for dns in $2; do echo "nameserver $dns"; done; else echo "$old"; fi; } >"$file"' sh "$SEARCH" "$DNS"
}
start_ct
if [ -n "$password" ]; then
  printf 'root:%s\n' "$password" | pct exec "$CTID" -- chpasswd ||
    die "Non riesco a impostare la password di root." "Cannot set the root password."
  password="" again=""
  info "✓ Password di root impostata" "✓ Root password set"
fi

say "3/4 · Aspetto la rete" "3/4 · Waiting for the network"
if [ "$DRY" = 0 ]; then
  ip=""
  end=$((SECONDS + 60))
  while [ -z "$ip" ] && [ "$SECONDS" -lt "$end" ]; do ip="$(address || true)"; [ -n "$ip" ] || sleep 1; done
  [ -n "$ip" ] || die "Il container non ha ricevuto un indirizzo dal router (bridge $BRIDGE). Se il tuo router non li dà da solo, aggiungi --ip e --gateway." \
    "The container got no address from the router (bridge $BRIDGE). If your router does not assign them, add --ip and --gateway."
  info "✓ Indirizzo: $ip" "✓ Address: $ip"
  [ -z "$DNS$SEARCH" ] || keep_dns || die "Non riesco a impostare i DNS nel container." "Cannot set the DNS in the container."
  online=0
  for _ in 1 2 3 4 5; do
    if in_ct apt-get update -q --error-on=any >/dev/null 2>&1; then online=1; break; fi
    sleep 3
  done
  [ "$online" = 1 ] || { in_ct apt-get update -q --error-on=any >&2 ||
    die "Il container ha un indirizzo ma non raggiunge Internet: controlla gateway, DNS e firewall di Proxmox." \
      "The container has an address but cannot reach the Internet: check gateway, DNS and the Proxmox firewall."; }
  info "✓ Raggiunge Internet" "✓ It can reach the Internet"
fi

say "4/4 · Installo Palinsestra Server" "4/4 · Installing Palinsestra Server"
{ run_ct env DEBIAN_FRONTEND=noninteractive apt-get -y -q upgrade &&
  run_ct env DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends curl ca-certificates; } ||
  die "Non riesco a preparare Debian nel container." "Cannot prepare Debian in the container."
code=0
# The same command as in the guides, inside the container.
# shellcheck disable=SC2016
run_ct bash -c 'curl -fsSL --retry 3 "$1" -o /tmp/server.sh && PALINSESTRA_LANG="$2" bash /tmp/server.sh --fetch linux "$3"' \
  bash "$RAW/install/server.sh" "$UI_LANG" "$SRC" || code=$?
if [ "$code" = 3 ]; then
  # A release without the server, or an uncommon processor: it is built from the code.
  info "L'ultima release non ha un server pronto per questo computer: lo compilo (qualche minuto)." \
    "The latest release has no ready-made server for this computer: building it (a few minutes)."
  SRC="$CLONE"
  { run_ct env DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends git &&
    run_ct git clone --quiet "$REPO" "$SRC"; } || die "Non riesco a scaricare Palinsestra." "Cannot download Palinsestra."
elif [ "$code" != 0 ]; then
  die "Non riesco a scaricare Palinsestra." "Cannot download Palinsestra."
fi
set -- --lang "$UI_LANG"
[ "$PORT" = 8750 ] || set -- "$@" --port "$PORT"
set -- "$@" ${SERVER_DIRS[@]+"${SERVER_DIRS[@]}"}
[ "$WLTV" = 0 ] || set -- "$@" --worldlivetv
run_ct "$SRC/install/server-linux.sh" "$@" ||
  die "L'installazione dentro il container non è riuscita: il motivo è scritto qui sopra." \
    "The installation inside the container failed: the reason is shown above."
if [ "$PROTECTION" = 1 ]; then run pct set "$CTID" --protection 1; fi
finished_dry
ok=1

mac="$(pct config "$CTID" | sed -n 's/^net0:.*hwaddr=\([0-9A-Fa-f:]*\).*/\1/p')"
say "✓ Il container $CTID «$NAME» è pronto" "✓ Container $CTID «$NAME» is ready"
if ! curl -fsS --noproxy "$ip" -m 10 -o /dev/null "http://$ip:$PORT/health" 2>/dev/null; then
  info "! Da Proxmox la pagina del server non si apre: controlla il firewall di Proxmox e la VLAN." \
    "! The server page does not open from Proxmox: check the Proxmox firewall and the VLAN."
fi
info "1. Dal computer o dal telefono apri nel browser:  http://$ip:$PORT" \
  "1. On your computer or phone, open in the browser:  http://$ip:$PORT"
info "2. Entra con il token scritto qui sopra: copialo e custodiscilo, è una password." \
  "2. Sign in with the token shown above: copy it and keep it safe, it is a password."
[ "$IP" != dhcp ] || info "3. Nella pagina del router riserva l'indirizzo $ip alla scheda di rete $mac, così non cambia." \
  "3. In the router page, reserve address $ip for network card $mac, so that it does not change."
echo
info "Aggiornare: di nuovo lo stesso comando." "To update: the same command again."
info "Entrare nel container: pct enter $CTID" "To get inside the container: pct enter $CTID"
info "Backup: in Datacenter › Backup comprendi anche il container $CTID." \
  "Backup: in Datacenter › Backup include container $CTID too."
[ "${#MOUNTS[@]}" = 0 ] || info "! Il backup di Proxmox NON contiene le cartelle e i dischi collegati: salvali a parte." \
  "! The Proxmox backup does NOT contain the linked folders and disks: save them separately."
info "Guida: https://github.com/KonjikiNoYami1991/Palinsestra/blob/main/docs/guide/usare-server.md" \
  "Guide: https://github.com/KonjikiNoYami1991/Palinsestra/blob/main/docs/guide/en/using-the-server.md"
