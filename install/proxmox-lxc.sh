#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
#
# Crea su Proxmox VE un container LXC con Palinsestra Server già installato e
# acceso. Si lancia sull'host Proxmox, come root. Guida: docs/guide/proxmox.md
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/proxmox-lxc.sh)
#
# Dentro il container lavora server-linux.sh: qui c'è solo ciò che riguarda
# Proxmox. Tocca unicamente i container creati da questo script, riconosciuti da
# un segno nelle loro note (MARK).
set -euo pipefail

# Le due variabili servono per provare una copia modificata del progetto.
REPO="${PALINSESTRA_REPO:-https://github.com/KonjikiNoYami1991/Palinsestra.git}"
RAW="${PALINSESTRA_RAW:-https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main}"
MARK=palinsestra-lxc
SRC=/root/Palinsestra             # nel container: la stessa cartella delle guide
REC=/mnt/registrazioni            # nel container: dove compare la cartella di --recordings
SERVER_UID=8750                   # utente «palinsestra» creato da server-linux.sh
HOST_UID=$((100000 + SERVER_UID)) # lo stesso utente visto dall'host

# Lanciato con `bash <(curl …)` non ha accanto comune.sh: lo scarica.
here="$(dirname "${BASH_SOURCE[0]:-/dev/null}")"
if [ -f "$here/comune.sh" ]; then
  # shellcheck source=install/comune.sh
  . "$here/comune.sh"
else
  common="$(curl -fsSL "$RAW/install/comune.sh")" || {
    echo "✗ Non riesco a scaricare Palinsestra: controlla la connessione. / Cannot download Palinsestra: check the connection." >&2
    exit 1
  }
  # shellcheck disable=SC1090
  . <(printf '%s\n' "$common")
fi

usage() {
  if [ "$UI_LANG" = it ]; then cat <<'EOF'
Crea su Proxmox VE un container con Palinsestra Server già installato e acceso.
Si lancia nella Shell dell'host Proxmox, come root. Senza opzioni sceglie tutto da solo.
Se il container c'è già, lo stesso comando aggiorna il server che contiene.

Che cosa fare
  --update            aggiorna il server nel container che c'è già
  --new               crea un altro container, anche se ce n'è già uno
  --uninstall         elimina il container, dopo aver salvato i dati (chiede conferma)
  --id NUMERO         quale container (con --new: il numero da dargli)
  --dry-run           mostra che cosa farebbe, senza fare nulla
  --yes               con --uninstall, non chiede conferma
  --lang it           lingua dei messaggi: it o en

Come crearlo
  --hostname NOME     nome (palinsestra)
  --cores N           processori (2)
  --memory MB         memoria (2048)
  --disk GB           disco (32; con --recordings 12)
  --storage NOME      storage di Proxmox per il disco (il più adatto)
  --recordings DIR    cartella dell'host, anche di un NAS, in cui registrare
  --port N            porta del server (8750)
  --worldlivetv       aggiunge i canali WorldLiveTV
  --no-onboot         non accenderlo da solo insieme a Proxmox

Rete
  --bridge NOME       bridge (il primo, di solito vmbr0)
  --ip 192.168.1.10/24 --gateway 192.168.1.1
                      indirizzo fisso; senza, lo dà il router (DHCP)
  --dns INDIRIZZO     server DNS (quello di Proxmox)
  --vlan N            numero della VLAN

  --keep              se l'installazione fallisce, lascia il container per capire perché
EOF
  else cat <<'EOF'
Creates a Proxmox VE container with Palinsestra Server already installed and running.
Run it in the Shell of the Proxmox host, as root. Without options it picks everything itself.
If the container already exists, the same command updates the server inside it.

What to do
  --update            updates the server in the existing container
  --new               creates another container, even if there is one already
  --uninstall         deletes the container, after saving the data (asks for confirmation)
  --id NUMBER         which container (with --new: the number to give it)
  --dry-run           shows what it would do, without doing anything
  --yes               with --uninstall, skips the confirmation
  --lang en           language of the messages: it or en

How to create it
  --hostname NAME     name (palinsestra)
  --cores N           processors (2)
  --memory MB         memory (2048)
  --disk GB           disk (32; 12 with --recordings)
  --storage NAME      Proxmox storage for the disk (the most suitable one)
  --recordings DIR    folder of the host, also on a NAS, to record into
  --port N            port of the server (8750)
  --worldlivetv       adds the WorldLiveTV channels
  --no-onboot         do not start it together with Proxmox

Network
  --bridge NAME       bridge (the first one, usually vmbr0)
  --ip 192.168.1.10/24 --gateway 192.168.1.1
                      fixed address; without it, the router assigns one (DHCP)
  --dns ADDRESS       DNS server (the one Proxmox uses)
  --vlan N            VLAN number

  --keep              if the installation fails, keep the container to find out why
EOF
  fi
}

# ------------------------------------------------------------------- opzioni
ACTION=auto CTID="" NAME=palinsestra CORES=2 MEMORY=2048 DISK="" STORAGE="" RECORDINGS="" PORT=8750 WLTV=0
ONBOOT=1 BRIDGE="" IP=dhcp GATEWAY="" DNS="" VLAN="" KEEP=0 CREATE_OPTS=0

need() { [ -n "${2:-}" ] || die "$1: manca il valore (vedi --help)" "$1: missing value (see --help)"; }
number() { # NOME VALORE MIN MAX
  case "$2" in
    *[!0-9]* | ??????????*) ;;
    *) if [ "$2" -ge "$3" ] && [ "$2" -le "$4" ]; then return 0; fi ;;
  esac
  die "$1: serve un numero tra $3 e $4" "$1: a number between $3 and $4 is needed"
}
while [ $# -gt 0 ]; do
  case "$1" in
    --update) ACTION=update ;;
    --new) ACTION=new ;;
    --uninstall) ACTION=uninstall ;;
    --dry-run) DRY=1 ;;
    --yes | -y) YES=1 ;;
    --keep) KEEP=1 ;;
    --lang) shift ;; # già letta da comune.sh
    -h | --help) usage; exit 0 ;;
    --id) need "$@"; number "$1" "$2" 100 999999999; CTID="$2"; shift ;;
    --no-onboot) ONBOOT=0 CREATE_OPTS=1 ;;
    --worldlivetv) WLTV=1 CREATE_OPTS=1 ;;
    --hostname | --cores | --memory | --disk | --storage | --recordings | --port | --bridge | --ip | --gateway | --dns | --vlan)
      need "$@"
      CREATE_OPTS=1
      case "$1" in
        --hostname) NAME="$2" ;;
        --cores) number "$1" "$2" 1 512; CORES="$2" ;;
        --memory) number "$1" "$2" 1024 4194304; MEMORY="$2" ;;
        --disk) number "$1" "$2" 8 65536; DISK="$2" ;;
        --storage) STORAGE="$2" ;;
        --recordings) RECORDINGS="${2%/}" ;;
        --port) number "$1" "$2" 1024 65535; PORT="$2" ;;
        --bridge) BRIDGE="$2" ;;
        --ip) IP="$2" ;;
        --gateway) GATEWAY="$2" ;;
        --dns) DNS="$2" ;;
        --vlan) number "$1" "$2" 1 4094; VLAN="$2" ;;
      esac
      shift ;;
    *) unknown_option "$1" ;;
  esac
  shift || true
done
case "$NAME" in
  *[!A-Za-z0-9-]* | -* | *-) die "--hostname: solo lettere, numeri e trattini" "--hostname: only letters, digits and hyphens" ;;
esac
if [ "$IP" != dhcp ]; then
  case "$IP" in
    *.*.*.*/[0-9]*) ;;
    *) die "--ip: serve l'indirizzo con la maschera, per esempio 192.168.1.10/24" \
      "--ip: the address needs its mask, for example 192.168.1.10/24" ;;
  esac
  [ -n "$GATEWAY" ] || die "Con --ip serve anche --gateway: è l'indirizzo del router, per esempio 192.168.1.1" \
    "--ip also needs --gateway: it is the address of the router, for example 192.168.1.1"
fi
if [ -n "$RECORDINGS" ]; then
  # Proxmox non accetta collegamenti simbolici nel percorso: si usa quello vero.
  case "$RECORDINGS" in /*) RECORDINGS="$(realpath -m -- "$RECORDINGS")" ;; esac
  case "$RECORDINGS" in
    *[!A-Za-z0-9._/-]* | */../* | */..) die "--recordings: nel percorso usa solo lettere senza accento, numeri, punti e trattini" \
      "--recordings: only plain letters, digits, dots, hyphens and underscores in the path" ;;
    # Cartelle di sistema, e la radice di uno storage: se il NAS è spento, la sua cartella
    # resta e si registrerebbe sul disco di Proxmox. Una sottocartella invece sparisce con lui.
    /etc/* | /usr/* | /boot/* | /proc/* | /sys/* | /dev/* | /run/* | /tmp/* | /bin/* | /sbin/* | /lib*/* | /mnt/pve)
      die "--recordings: scegli un'altra cartella, per esempio /mnt/pve/NOME-DELLO-STORAGE/palinsestra" \
        "--recordings: choose another folder, for example /mnt/pve/STORAGE-NAME/palinsestra" ;;
    /mnt/pve/*/*) ;;
    /mnt/pve/*) die "--recordings: usa una cartella dentro il NAS, per esempio $RECORDINGS/palinsestra" \
      "--recordings: use a folder inside the NAS, for example $RECORDINGS/palinsestra" ;;
    /*/*) ;;
    *) die "--recordings: serve il percorso completo di una cartella dedicata, per esempio /mnt/pve/NOME-DELLO-STORAGE/palinsestra" \
      "--recordings: the full path of a dedicated folder is needed, for example /mnt/pve/STORAGE-NAME/palinsestra" ;;
  esac
fi

# ----------------------------------------------------------------- controlli
for tool in pct pveam pvesm pvesh pveversion; do
  command -v "$tool" >/dev/null 2>&1 ||
    die "Questo comando va dato all'host Proxmox VE: nella pagina di Proxmox, clic sul nome del nodo e poi Shell. Qui invece siamo altrove, per esempio dentro un container o una macchina virtuale. Su un sistema senza Proxmox usa install/server-linux.sh" \
      "This command is for the Proxmox VE host: in the Proxmox page, click the node name and then Shell. This is somewhere else, for example inside a container or a virtual machine. On a system without Proxmox use install/server-linux.sh"
done
[ "$(id -u)" = 0 ] || die "Servono i permessi di amministratore: entra in Proxmox come root." \
  "Administrator rights are needed: log in to Proxmox as root."
pve="$(pveversion | sed -n 's|^pve-manager/\([0-9]*\).*|\1|p')"
[ "${pve:-0}" -ge 8 ] || die "Serve Proxmox VE 8 o successivo." "Proxmox VE 8 or newer is needed."
NODE="$(hostname -s)"
info "Guardo com'è fatto questo Proxmox…" "Looking at this Proxmox…"

# Mette su una riga sola un elenco che ne ha una per voce.
flat() { printf '%s\n' "$1" | paste -sd ' ' -; }

# Container creati da questo script: «nodo numero», uno per riga.
ours() {
  local f
  for f in /etc/pve/nodes/*/lxc/*.conf; do
    if [ -f "$f" ] && grep -q "^#.*$MARK" "$f"; then
      f="${f#/etc/pve/nodes/}"
      printf '%s %s\n' "${f%%/*}" "$(basename "$f" .conf)"
    fi
  done
}

# Sceglie in CTID il container su cui lavorare (vuoto se non ce n'è).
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

# Se l'host esce su Internet passando da un proxy, deve farlo anche il container.
PROXY=()
for v in http_proxy https_proxy no_proxy; do [ -z "${!v:-}" ] || PROXY+=("$v=${!v}"); done
# in_ct COMANDO...: lo esegue da root nel container.
in_ct() { pct exec "$CTID" -- env LANG=C.UTF-8 HOME=/root ${PROXY[@]+"${PROXY[@]}"} "$@" </dev/null; }
# Come in_ct, ma lo mostra e rispetta --dry-run.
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

# --------------------------------------------------------------- eliminazione
if [ "$ACTION" = uninstall ]; then
  pick
  [ -n "$CTID" ] || die "Su questo nodo non c'è nessun container creato da questo script." \
    "There is no container created by this script on this node."
  save="/root/palinsestra-dati-$CTID-$(date +%Y%m%d-%H%M%S).tar.gz"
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
  run pct destroy "$CTID" --purge 1
  say "✓ Container $CTID eliminato" "✓ Container $CTID deleted"
  info "I tuoi dati sono in $save (contiene password: custodiscilo)." \
    "Your data is in $save (it contains passwords: keep it safe)."
  exit 0
fi

# ------------------------------------------------------------- aggiornamento
[ "$ACTION" = new ] || {
  # Un numero non ancora usato, senza --new, vuol dire «crealo con questo numero».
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
  run_ct "$SRC/install/server-linux.sh" --update --lang "$UI_LANG"
  finished_dry
  exit 0
fi

# ----------------------------------------------------------------- creazione
[ "$pve" -ge 9 ] || info "! Proxmox VE $pve non riceve più aggiornamenti di sicurezza: conviene passare alla versione nuova." \
  "! Proxmox VE $pve no longer gets security updates: moving to the new version is advisable."

if [ -z "$CTID" ]; then
  CTID="$(pvesh get /cluster/nextid)"
elif compgen -G "/etc/pve/nodes/*/*/$CTID.conf" >/dev/null; then
  die "Il numero $CTID è già usato da un altro container o da una macchina virtuale." \
    "Number $CTID is already used by another container or virtual machine."
fi

# Rete.
bridges="$(find /sys/class/net/vmbr*/bridge -maxdepth 0 2>/dev/null | cut -d/ -f5 | sort -V || true)"
if [ -z "$BRIDGE" ]; then BRIDGE="$(printf '%s\n' "$bridges" | head -1)"; fi
[ -n "$BRIDGE" ] || die "Non trovo un bridge di rete (di solito vmbr0). In Proxmox: nodo › System › Network." \
  "No network bridge found (usually vmbr0). In Proxmox: node › System › Network."
[ -d "/sys/class/net/$BRIDGE" ] || die "Il bridge $BRIDGE non esiste. Ci sono: $(flat "$bridges")" \
  "Bridge $BRIDGE does not exist. Available: $(flat "$bridges")"
net="name=eth0,bridge=$BRIDGE,ip=$IP"
[ -z "$GATEWAY" ] || net="$net,gw=$GATEWAY"
[ -z "$VLAN" ] || net="$net,tag=$VLAN"

# Cartella delle registrazioni.
if [ -n "$RECORDINGS" ] && [ ! -d "$RECORDINGS" ]; then
  case "$RECORDINGS" in /mnt/pve/*)
    nas="$(printf '%s' "$RECORDINGS" | cut -d/ -f1-4)"
    mountpoint -q "$nas" || die "In questo momento $nas non è collegato: controlla il nome in Datacenter › Storage e che il NAS sia acceso." \
      "$nas is not connected right now: check the name in Datacenter › Storage and that the NAS is on." ;;
  esac
  [ -d "$(dirname "$RECORDINGS")" ] || die "La cartella $(dirname "$RECORDINGS") non esiste: controlla il percorso." \
    "The folder $(dirname "$RECORDINGS") does not exist: check the path."
fi

# Disco: lo storage scelto, oppure local-lvm o local-zfs, oppure il più libero. Mai da soli uno
# storage di rete: l'archivio di Palinsestra vuole un disco locale (docs/DATI_E_BACKUP.md).
if [ -z "$DISK" ]; then if [ -n "$RECORDINGS" ]; then DISK=12; else DISK=32; fi; fi
disks="$(pvesm status --content rootdir 2>/dev/null | awk 'NR > 1 && $3 == "active" { print $1, $2, $6 }')"
[ -n "$disks" ] || die "Nessuno storage di Proxmox accetta i dischi dei container. In Datacenter › Storage apri uno storage e aggiungi «Container» a Content." \
  "No Proxmox storage accepts container disks. In Datacenter › Storage open a storage and add «Container» to Content."
names="$(printf '%s\n' "$disks" | cut -d' ' -f1)"
if [ -n "$STORAGE" ]; then
  printf '%s\n' "$names" | grep -qxF -- "$STORAGE" ||
    die "Lo storage $STORAGE non esiste, è spento o non accetta container. Vanno bene: $(flat "$names")" \
      "Storage $STORAGE does not exist, is off or does not accept containers. Suitable: $(flat "$names")"
else
  STORAGE="$(printf '%s\n' "$disks" | awk '
    $2 ~ /^(nfs|cifs|glusterfs|cephfs)$/ { next }
    { score = $3 + 1; if ($1 == "local-lvm" || $1 == "local-zfs") score += 1e15
      if (score > best) { best = score; name = $1 } }
    END { print name }')"
  [ -n "$STORAGE" ] || die "Ci sono solo storage di rete, sconsigliati per il disco del container. Se lo vuoi comunque: --storage NOME" \
    "Only network storages are available, not recommended for the container disk. If you want one anyway: --storage NAME"
fi
free="$(printf '%s\n' "$disks" | awk -v s="$STORAGE" '$1 == s { print int($3 / 1048576) }')"
[ "$free" -ge "$DISK" ] || die "Su $STORAGE restano $free GB e ne servono $DISK. Fai spazio, oppure usa --storage NOME o --disk GB (almeno 8)." \
  "$STORAGE has $free GB left and $DISK are needed. Free some space, or use --storage NAME or --disk GB (at least 8)."

# Modello di Debian 13 più recente per questo processore: l'elenco di Proxmox ne ha uno per ogni tipo.
arch="$(dpkg --print-architecture)"
stores="$(pvesm status --content vztmpl 2>/dev/null | awk 'NR > 1 && $3 == "active" { print $1 }')"
[ -n "$stores" ] || die "Nessuno storage di Proxmox accetta i modelli. In Datacenter › Storage apri «local» e aggiungi «Container template» a Content." \
  "No Proxmox storage accepts templates. In Datacenter › Storage open «local» and add «Container template» to Content."
if printf '%s\n' "$stores" | grep -qx local; then store=local; else store="$(printf '%s\n' "$stores" | head -1)"; fi
newest() { grep -o "debian-13-standard_[^ /]*_$arch\.tar\.[a-z]*" | sort -V | tail -1 || true; }
if [ "$DRY" = 0 ]; then pveam update >/dev/null 2>&1 || true; fi # se non riesce, vale l'elenco che c'è già
have="$(pveam list "$store" 2>/dev/null | newest)"
template="$(pveam available --section system 2>/dev/null | newest)"
[ -n "$template" ] || template="$have"
[ -n "$template" ] || die "Non trovo il modello di Debian 13 per questo processore ($arch): controlla che Proxmox raggiunga Internet." \
  "The Debian 13 template for this processor ($arch) was not found: check that Proxmox can reach the Internet."

say "Che cosa sto per fare" "What is about to happen"
if [ "$UI_LANG" = it ]; then
  if [ "$IP" = dhcp ]; then where="lo dà il router"; else where="$IP"; fi
  cat <<EOF
  • creare il container numero $CTID, «$NAME»: un piccolo sistema Debian 13 separato dal resto
  • dargli $CORES processori, $MEMORY MB di memoria e $DISK GB di disco su «$STORAGE»
  • collegarlo alla rete di casa con $BRIDGE${VLAN:+, VLAN $VLAN} (indirizzo: $where)
  • registrare in ${RECORDINGS:-una cartella sul suo disco}
  • installarci dentro Palinsestra Server
  Gli altri container e le macchine virtuali non vengono toccati.
EOF
else
  if [ "$IP" = dhcp ]; then where="assigned by the router"; else where="$IP"; fi
  cat <<EOF
  • create container number $CTID, «$NAME»: a small Debian 13 system, separate from the rest
  • give it $CORES processors, $MEMORY MB of memory and $DISK GB of disk on «$STORAGE»
  • connect it to the home network with $BRIDGE${VLAN:+, VLAN $VLAN} (address: $where)
  • record to ${RECORDINGS:-a folder on its own disk}
  • install Palinsestra Server inside it
  Other containers and virtual machines are not touched.
EOF
fi

# Da qui in poi, se qualcosa va storto si toglie solo ciò che è nato in questo giro.
RUN_ID="$MARK $(date +%s)-$$"
made_dir=0 ok=0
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
  # rmdir toglie la cartella solo se è vuota.
  if [ "$made_dir" = 1 ] && [ "$KEEP" = 0 ]; then rmdir "$RECORDINGS" 2>/dev/null || true; fi
  exit "$code"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

if [ -n "$RECORDINGS" ]; then
  say "Cartella delle registrazioni: $RECORDINGS" "Recordings folder: $RECORDINGS"
  if [ ! -d "$RECORDINGS" ]; then run mkdir "$RECORDINGS"; made_dir=1; fi
  # Prova con il numero di utente che il server ha visto dall'host. Una cartella vuota si può
  # assegnare al server; una già usata resta di chi è.
  can_write() {
    local file="$RECORDINGS/.prova-palinsestra-$$"
    setpriv --reuid "$HOST_UID" --regid "$HOST_UID" --clear-groups touch "$file" 2>/dev/null && rm -f "$file"
  }
  if [ "$DRY" = 0 ]; then
    if ! can_write && [ -z "$(find "$RECORDINGS" -mindepth 1 -maxdepth 1 ! -name lost+found -print -quit)" ]; then chown "$HOST_UID:$HOST_UID" "$RECORDINGS" 2>/dev/null || true; fi
    can_write ||
      die "Il server non potrebbe scrivere in $RECORDINGS: per Proxmox è l'utente numero $HOST_UID e quella cartella non glielo permette. Come rimediare, su un disco o su un NAS: docs/guide/mount-point.md, «I permessi»" \
        "The server could not write to $RECORDINGS: for Proxmox it is user number $HOST_UID and that folder does not allow it. How to fix it, on a disk or on a NAS: docs/guide/mount-point.md, «I permessi» (in Italian)"
    info "✓ Il server ci potrà scrivere" "✓ The server will be able to write there"
  fi
fi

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
  --cores "$CORES" --memory "$MEMORY" --swap 512 --rootfs "$STORAGE:$DISK" --net0 "$net" --onboot "$ONBOOT" \
  --timezone host --tags palinsestra
[ -z "$DNS" ] || set -- "$@" --nameserver "$DNS"
[ -z "$RECORDINGS" ] || set -- "$@" --mp0 "$RECORDINGS,mp=$REC"
info "\$ pct create $*"
[ "$DRY" = 1 ] || pct create "$@" --description "$notes" >/dev/null ||
  die "Proxmox non è riuscito a creare il container: il motivo è scritto qui sopra." \
    "Proxmox could not create the container: the reason is shown above."
start_ct

say "3/4 · Aspetto la rete" "3/4 · Waiting for the network"
if [ "$DRY" = 0 ]; then
  ip=""
  end=$((SECONDS + 60))
  while [ -z "$ip" ] && [ "$SECONDS" -lt "$end" ]; do ip="$(address || true)"; [ -n "$ip" ] || sleep 1; done
  [ -n "$ip" ] || die "Il container non ha ricevuto un indirizzo dal router (bridge $BRIDGE). Se il tuo router non li dà da solo, aggiungi --ip e --gateway." \
    "The container got no address from the router (bridge $BRIDGE). If your router does not assign them, add --ip and --gateway."
  info "✓ Indirizzo: $ip" "✓ Address: $ip"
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

say "4/4 · Installo Palinsestra Server (scorrerà molto testo, per qualche minuto: è normale)" \
  "4/4 · Installing Palinsestra Server (a lot of text will scroll by for a few minutes: that is normal)"
{ run_ct env DEBIAN_FRONTEND=noninteractive apt-get -y -q upgrade &&
  run_ct env DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends git ca-certificates; } ||
  die "Non riesco a preparare Debian nel container." "Cannot prepare Debian in the container."
run_ct git clone --quiet "$REPO" "$SRC" || die "Non riesco a scaricare Palinsestra." "Cannot download Palinsestra."
set -- --lang "$UI_LANG"
[ "$PORT" = 8750 ] || set -- "$@" --port "$PORT"
[ -z "$RECORDINGS" ] || set -- "$@" --recordings "$REC"
[ "$WLTV" = 0 ] || set -- "$@" --worldlivetv
run_ct "$SRC/install/server-linux.sh" "$@" ||
  die "L'installazione dentro il container non è riuscita: il motivo è scritto qui sopra." \
    "The installation inside the container failed: the reason is shown above."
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
[ -z "$RECORDINGS" ] || info "! Il backup di Proxmox NON contiene le registrazioni in $RECORDINGS." \
  "! The Proxmox backup does NOT contain the recordings in $RECORDINGS."
info "Guida: https://github.com/KonjikiNoYami1991/Palinsestra/blob/main/docs/guide/usare-server.md" \
  "Guide (in Italian): https://github.com/KonjikiNoYami1991/Palinsestra/blob/main/docs/guide/usare-server.md"
