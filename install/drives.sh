# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
# shellcheck shell=bash disable=SC2034
#
# Dischi fisici (USB o interni) per proxmox-lxc.sh: li elenca e li collega all'host. Non si lancia
# da solo; chi lo carica ha già caricato comune.sh. Non formatta e non cancella mai nulla.
#
# Un disco si indica con UUID=… o LABEL=…: i nomi come /dev/sdb cambiano quando se ne attacca un altro.

DRIVES_DIR=/mnt/drives # dove compaiono i dischi collegati da qui
FSTAB="${PALINSESTRA_FSTAB:-/etc/fstab}"
DRIVE_FS="ext4 ext3 ext2 xfs btrfs ntfs exfat vfat"

# column DISPOSITIVO CAMPO: un campo solo di lsblk.
column() { lsblk -dnro "$2" "$1" 2>/dev/null | head -1 || true; }
# Le etichette possono avere spazi, che lsblk -r scrive come \x20.
label_of() { printf '%b' "$(column "$1" LABEL)"; }
# Dove il disco è già collegato per intero (non una sua sottocartella).
drive_target() { findmnt -rno TARGET,FSROOT -S "$1" 2>/dev/null | awk '$2 == "/" { print $1; exit }' || true; }
drive_model() {
  local parent; parent="$(column "$1" PKNAME)"
  parent="${parent:+/dev/$parent}"
  lsblk -dno TRAN,VENDOR,MODEL "${parent:-$1}" 2>/dev/null | awk '{ $1 = $1; sub(/^usb /, "USB · "); print; exit }' || true
}

# drive_problem DISPOSITIVO: perché non si può usare (vuoto = va bene).
drive_problem() {
  local fs uuid target; fs="$(column "$1" FSTYPE)" uuid="$(column "$1" UUID)" target="$(drive_target "$1")"
  case "$fs" in
    "") txt "vuoto o senza file system: preparalo in Proxmox, nodo › Disks › Directory" "empty or without a file system: prepare it in Proxmox, node › Disks › Directory"; return ;;
    LVM2_member) txt "è di LVM: lo usa già Proxmox" "belongs to LVM: Proxmox already uses it"; return ;;
    zfs_member) txt "è di un pool ZFS: usa la cartella del pool, per esempio /tank/media" "belongs to a ZFS pool: use the folder of the pool, for example /tank/media"; return ;;
    linux_raid_member) txt "fa parte di un RAID" "is part of a RAID"; return ;;
    crypto_LUKS) txt "è cifrato: aprilo tu, poi usa la sua cartella" "is encrypted: unlock it yourself, then use its folder"; return ;;
    swap) txt "è memoria di scorta" "is swap space"; return ;;
  esac
  case " $DRIVE_FS " in *" $fs "*) ;; *) txt "file system $fs, non previsto" "file system $fs, not supported"; return ;; esac
  case "$target" in / | /boot | /boot/* | /usr | /var | /home) txt "è il disco di sistema" "is the system disk"; return ;; esac
  # Le partizioni di avvio, anche quelle non collegate.
  case "$(column "$1" PARTTYPE)" in c12a7328-*) txt "è una partizione di avvio" "is a boot partition"; return ;; esac
  [ -n "$uuid" ] || txt "non ha un UUID" "has no UUID"
}

# drives: i dispositivi che possono contenere file, uno per riga.
drives() {
  local dev type
  lsblk -rnpo NAME,TYPE 2>/dev/null | while read -r dev type; do
    case "$type" in disk | part) ;; *) continue ;; esac
    # Un disco diviso in partizioni si usa una partizione alla volta.
    [ "$(lsblk -rno NAME "$dev" | wc -l)" = 1 ] || [ -n "$(column "$dev" FSTYPE)" ] || continue
    [ "$(lsblk -bdno SIZE "$dev" | tr -d ' ')" -ge 50000000 ] 2>/dev/null || continue
    printf '%s\n' "$dev"
  done | sort -u
}

# Una riga per un disco: «Nome · 2T · ext4 · USB · Marca modello».
drive_line() {
  local label model; label="$(label_of "$1")" model="$(drive_model "$1")"
  printf '%s · %s · %s%s' "${label:-$(txt "senza nome" "no name")}" "$(column "$1" SIZE)" "$(column "$1" FSTYPE)" "${model:+ · $model}"
}

list_disks() {
  local dev why ok=0 bad=""
  say "Dischi che puoi usare" "Disks you can use"
  while read -r dev; do
    [ -n "$dev" ] || continue
    why="$(drive_problem "$dev")"
    if [ -n "$why" ]; then bad="$bad  $dev  $(column "$dev" SIZE)  $why"$'\n'; continue; fi
    ok=1
    printf '\n  \033[1mUUID=%s\033[0m\n    %s\n' "$(column "$dev" UUID)" "$(drive_line "$dev")"
    [ -z "$(drive_target "$dev")" ] || info "  $(txt "già collegato in" "already mounted at") $(drive_target "$dev")"
  done <<<"$(drives)"
  if [ "$ok" = 1 ]; then echo; info "Copia la riga UUID=… del disco che vuoi e incollala nella pagina dei comandi." "Copy the UUID=… line of the disk you want and paste it into the command page."
  else info "Nessuno. Se hai appena attaccato il disco, aspetta qualche secondo e riprova." "None. If you just plugged the disk in, wait a few seconds and try again."; fi
  [ -z "$bad" ] || { say "Non utilizzabili" "Not usable"; printf '%s' "$bad"; }
}

# find_drive UUID=…|LABEL=…: mette in DRIVE il dispositivo, oppure si ferma spiegando perché.
find_drive() {
  local field="${1%%=*}" want="${1#*=}" dev found="" why
  while read -r dev; do
    [ -n "$dev" ] || continue
    if [ "$field" = LABEL ]; then [ "$(label_of "$dev")" = "$want" ] || continue
    else [ "$(column "$dev" UUID | tr '[:upper:]' '[:lower:]')" = "$(printf '%s' "$want" | tr '[:upper:]' '[:lower:]')" ] || continue; fi
    [ -z "$found" ] || die "Ci sono due dischi con $1: scollegane uno, oppure indica quello giusto con il suo UUID (vedi --list-disks)" \
      "There are two disks with $1: unplug one, or point to the right one with its UUID (see --list-disks)"
    found="$dev"
  done <<<"$(drives)"
  [ -n "$found" ] || die "Il disco $1 non c'è: controlla che sia attaccato e acceso. L'elenco dei dischi: --list-disks" \
    "Disk $1 is not there: check that it is plugged in and on. The list of disks: --list-disks"
  why="$(drive_problem "$found")"
  [ -z "$why" ] || die "Il disco $1 non si può usare: $why" "Disk $1 cannot be used: $why"
  DRIVE="$found"
}

# Il collegamento resta anche al prossimo avvio? (riga di fstab, oppure unità di systemd come quelle
# che crea Proxmox da Disks › Directory).
stays_mounted() {
  findmnt --fstab --tab-file "$FSTAB" -rno TARGET "$1" >/dev/null 2>&1 ||
    [ -f "/etc/systemd/system/$(systemd-escape -p --suffix=mount "$1")" ]
}

# use_drive DISPOSITIVO UTENTE: collega il disco all'host e mette in DRIVE_MOUNT la sua cartella.
DRIVES_ADDED=()
use_drive() {
  local dev="$1" owner="$2" uuid fs type opts pass=0 label dir
  uuid="$(column "$dev" UUID)" fs="$(column "$dev" FSTYPE)"
  dir="$(drive_target "$dev")"
  [ -n "$dir" ] || dir="$(findmnt --fstab --tab-file "$FSTAB" -rno TARGET -S "UUID=$uuid" 2>/dev/null | head -1 || true)"
  case "$dir" in *[!A-Za-z0-9._/-]*) die "Il disco è collegato in «$dir», un percorso con spazi o caratteri particolari: collegalo in un'altra cartella." \
    "The disk is mounted at «$dir», a path with spaces or special characters: mount it in another folder." ;; esac
  DRIVE_MOUNT="$dir"
  if [ -n "$dir" ] && stays_mounted "$dir"; then
    if ! mountpoint -q "$dir"; then run mount "$dir" || die "Il disco non si collega in $dir." "The disk cannot be mounted at $dir."; fi
    info "✓ Il disco è già collegato in $dir" "✓ The disk is already mounted at $dir"
    return 0
  fi

  type="$fs" opts=defaults
  case "$fs" in
    ext*) pass=2 ;;
    ntfs | exfat | vfat)
      # Non ricordano di chi sono i file: diventano tutti del server, visto dall'host.
      opts="uid=$owner,gid=$owner,umask=0022"
      if [ "$fs" = ntfs ]; then
        if modinfo ntfs3 >/dev/null 2>&1; then type=ntfs3; opts="$opts,windows_names"
        elif command -v ntfs-3g >/dev/null 2>&1; then type=ntfs-3g
        else die "Per scrivere sui dischi NTFS qui manca un componente: apt install ntfs-3g" "A component is missing to write on NTFS disks: apt install ntfs-3g"; fi
      fi
      [ "$fs" != vfat ] || info "! Il disco è FAT32: nessun file può superare 4 GB, cioè circa un'ora di registrazione in alta definizione." \
        "! The disk is FAT32: no file can exceed 4 GB, about one hour of recording in high definition." ;;
  esac
  # Se il disco manca Proxmox si accende lo stesso; se c'è, viene collegato prima dei container.
  opts="$opts,nofail,x-systemd.device-timeout=30s,x-systemd.before=pve-guests.service"

  if [ -z "$dir" ]; then
    label="$(label_of "$dev" | tr -c 'A-Za-z0-9._\n-' '-')"
    dir="$DRIVES_DIR/${label:-$uuid}"
    case "$label" in .*) dir="$DRIVES_DIR/$uuid" ;; esac
    if [ -e "$dir" ] || findmnt --fstab --tab-file "$FSTAB" "$dir" >/dev/null 2>&1; then dir="$DRIVES_DIR/$uuid"; fi
    if [ -d "$dir" ] && [ -n "$(ls -A "$dir")" ]; then
      die "La cartella $dir esiste e non è vuota: non ci collego il disco sopra." "The folder $dir exists and is not empty: the disk is not mounted over it."
    fi
    info "Collego il disco in $dir" "Mounting the disk at $dir"
    if [ "$DRY" = 0 ]; then
      mkdir -p "$dir"
      # A disco scollegato resta una cartella vuota in cui nessuno può scrivere: le registrazioni
      # non finiscono per sbaglio sul disco di Proxmox.
      chmod 0555 "$dir"
      chattr +i "$dir" 2>/dev/null || true
    fi
  fi
  info "$FSTAB: UUID=$uuid $dir $type $opts 0 $pass"
  DRIVE_MOUNT="$dir"
  [ "$DRY" = 0 ] || return 0
  DRIVES_ADDED+=("$uuid $dir")
  cp -p "$FSTAB" "$FSTAB.palinsestra-backup"
  [ -z "$(tail -c1 "$FSTAB")" ] || echo >>"$FSTAB"
  printf '# Written by Palinsestra, install/proxmox-lxc.sh\nUUID=%s %s %s %s 0 %s\n' "$uuid" "$dir" "$type" "$opts" "$pass" >>"$FSTAB"
  systemctl daemon-reload
  mountpoint -q "$dir" || mount "$dir" || {
    forget_drives
    die "Il disco non si collega: il motivo è scritto qui sopra. Se è un disco NTFS usato con Windows, riattaccalo a Windows, aprilo e scollegalo con «Rimozione sicura»." \
      "The disk cannot be mounted: the reason is shown above. If it is an NTFS disk used with Windows, plug it back into Windows, open it and remove it with «Safely remove»."
  }
  if findmnt -rno OPTIONS -M "$dir" | grep -qE '(^|,)ro(,|$)'; then
    info "! Il disco è collegato in sola lettura: di solito è stato staccato senza «Rimozione sicura»." \
      "! The disk is mounted read-only: it was usually unplugged without «Safely remove»."
  fi
}

# Toglie i collegamenti nati in questo giro, se l'installazione non va in porto. I file non si toccano.
forget_drives() {
  local entry uuid dir
  for entry in ${DRIVES_ADDED[@]+"${DRIVES_ADDED[@]}"}; do
    uuid="${entry%% *}" dir="${entry#* }"
    case "$dir" in "$DRIVES_DIR"/*)
      umount "$dir" 2>/dev/null || true
      if ! mountpoint -q "$dir"; then chattr -i "$dir" 2>/dev/null || true; rmdir "$dir" 2>/dev/null || true; fi ;;
    esac
    awk -v u="UUID=$uuid" -v d="$dir" '
      /^# Written by Palinsestra/ { held = $0; next }
      $1 == u && $2 == d { held = ""; next }
      { if (held != "") { print held; held = "" } print }
      END { if (held != "") print held }' "$FSTAB" >"$FSTAB.new" && cat "$FSTAB.new" >"$FSTAB"
    rm -f "$FSTAB.new"
  done
  DRIVES_ADDED=()
  systemctl daemon-reload 2>/dev/null || true
}
