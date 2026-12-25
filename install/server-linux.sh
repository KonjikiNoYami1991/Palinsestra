#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
#
# Installa Palinsestra Server senza Docker su Debian o Ubuntu con systemd:
# container LXC di Proxmox, macchina virtuale, mini PC. Da lanciare come root.
# Guida passo per passo, anche senza script: docs/guide/installare-server.md
#
#   install/server-linux.sh                 installa, senza chiedere conferme
#   install/server-linux.sh --aggiorna      scarica la versione nuova e la installa
#   install/server-linux.sh --prova         mostra che cosa farebbe, senza fare nulla
#   install/server-linux.sh --disinstalla   toglie il server; i dati restano (con --si non chiede conferma)
#
# I dati stanno in /var/lib/palinsestra: lo script non li cancella mai.
set -euo pipefail

DART_VERSION=3.14.5
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST=/opt/palinsestra
DATA=/var/lib/palinsestra
UNIT=/etc/systemd/system/palinsestra.service
TOOLS=/opt/palinsestra-build

YES=0 DRY=0 REMOVE=0 UPDATE=0
for arg in "$@"; do
  case "$arg" in
    --si|-y) YES=1 ;;
    --prova) DRY=1 ;;
    --disinstalla) REMOVE=1 ;;
    --aggiorna) UPDATE=1 ;;
    -h|--aiuto|--help) sed -n '5,14p' "$0" | cut -c3-; exit 0 ;;
    *) echo "Opzione sconosciuta: $arg (vedi --aiuto)" >&2; exit 64 ;;
  esac
done

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }
die() { printf '\n✗ %s\n' "$*" >&2; exit 1; }
run() { printf '  $ %s\n' "$*"; [ "$DRY" = 1 ] || "$@"; }
# Solo per la disinstallazione: il resto va avanti da solo.
ask() {
  [ "$YES" = 0 ] && [ "$DRY" = 0 ] || return 0
  [ -t 0 ] || die "Serve una conferma: rilancia da un terminale, oppure con --si."
  printf '%s [s/N] ' "$1"
  local answer; read -r answer
  case "$answer" in s|S|si|SI|Si|sì|Sì|y|Y) ;; *) return 1 ;; esac
}

[ "$DRY" = 1 ] || [ "$(id -u)" = 0 ] || die "Servono i permessi di amministratore: sudo $0"
[ -d /run/systemd/system ] || [ "$DRY" = 1 ] ||
  die "Qui non c'è systemd in funzione. Con Docker usa invece install/server-docker.sh"
if [ -e "$DEST" ] && [ ! -f "$DEST/bin/palinsestra_server" ]; then
  die "$DEST esiste ma non sembra Palinsestra Server: non la tocco."
fi

# --------------------------------------------------------- disinstallazione
if [ "$REMOVE" = 1 ]; then
  say "Fermo e tolgo il server"
  printf '  %s\n' "$DEST" "$UNIT" "$TOOLS"
  echo "  I dati in $DATA e l'utente palinsestra restano."
  ask "Procedo?" || { echo "Non ho cambiato nulla."; exit 0; }
  if [ -f "$UNIT" ]; then
    run systemctl disable --now palinsestra
    run rm -f "$UNIT"
    run systemctl daemon-reload
  fi
  run rm -rf "$DEST" "$TOOLS"
  say "✓ Fatto. I tuoi dati sono ancora in $DATA"
  exit 0
fi

# ----------------------------------------------------------- aggiornamento
if [ "$UPDATE" = 1 ]; then
  say "Scarico la versione nuova"
  [ -e "$ROOT/.git" ] ||
    die "Questa cartella viene da uno ZIP, che non si può aggiornare: vedi docs/guide/installare-server.md, «Aggiornare»."
  # shellcheck source=install/aggiorna.sh
  . "$ROOT/install/aggiorna.sh"
  pull_source "$ROOT" || die "Aggiornamento non riuscito: qui sopra c'è il motivo."
  # Riparte lo script appena scaricato, con le stesse opzioni.
  set --
  [ "$DRY" = 0 ] || set -- "$@" --prova
  exec bash "$ROOT/install/server-linux.sh" "$@"
fi

command -v apt-get >/dev/null 2>&1 || die "Questo script è per Debian e Ubuntu. Su altri sistemi usa Docker."

say "Che cosa sto per fare"
cat <<EOF
  • installare con apt gli strumenti per compilare (curl, unzip, clang, lld, llvm)
  • scaricare Dart $DART_VERSION in $TOOLS
  • mettere il programma in $DEST
  • creare l'utente di sistema «palinsestra», senza password né accesso
  • creare il servizio $UNIT, che parte da solo all'accensione
  I dati staranno in $DATA. Se ci sono già, restano come sono.
EOF

# La porta può essere cambiata con `systemctl edit palinsestra`.
read_port() {
  port="$(systemctl show palinsestra -p Environment 2>/dev/null | grep -o 'PALINSESTRA_PORT=[0-9]*' | cut -d= -f2 || true)"
  port="${port:-8750}"
}
read_port
if ! systemctl is-active --quiet palinsestra && (: <"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
  die "La porta $port è già usata da un altro programma: chiudilo, oppure vedi docs/guide/problemi.md"
fi

say "1/4 · Pacchetti"
run apt-get update -q
run env DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends \
  ca-certificates curl unzip clang lld llvm libc6-dev

say "2/4 · Dart $DART_VERSION"
case "$(uname -m)" in
  x86_64) arch=x64 hash=a3adc63537fd9b84a3cc53bd3efff002f9360afb73ca9da6c43e1295e1b1051c ;;
  aarch64) arch=arm64 hash=7558b59d3e4c1155a18227a57cbeef7d03169037cb56c08a7e09dca0b80bf8f5 ;;
  *) die "Processore non supportato: $(uname -m)" ;;
esac
SDK="$TOOLS/dart-$DART_VERSION"
if [ -x "$SDK/bin/dart" ]; then
  echo "  ✓ C'è già"
else
  tmp="$TOOLS/scaricamento"
  run rm -rf "$tmp"
  run mkdir -p "$tmp"
  run curl -fL --retry 3 --progress-bar -o "$tmp/dart.zip" \
    "https://storage.googleapis.com/dart-archive/channels/stable/release/$DART_VERSION/sdk/dartsdk-linux-$arch-release.zip"
  if [ "$DRY" = 0 ]; then
    echo "$hash  $tmp/dart.zip" | sha256sum -c --quiet - ||
      { rm -rf "$tmp"; die "Il file scaricato non è quello atteso (sha256 diverso): l'ho buttato. Riprova."; }
  fi
  run unzip -q "$tmp/dart.zip" -d "$tmp"
  run mv "$tmp/dart-sdk" "$SDK"
  run rm -rf "$tmp"
fi
# Le versioni precedenti scaricate da questo script non servono più.
for old in "$TOOLS"/dart-[0-9]*; do
  case "$old" in *'*' | "$SDK") ;; *) run rm -rf "$old" ;; esac
done

say "3/4 · Compilo il server"
out="$TOOLS/uscita"
run rm -rf "$out"
# Cache dei pacchetti dentro la cartella degli strumenti, non nella home di root.
export PUB_CACHE="$TOOLS/pub-cache"
cd "$ROOT/server"
run "$SDK/bin/dart" --disable-analytics
run "$SDK/bin/dart" pub get --enforce-lockfile
run "$SDK/bin/dart" build cli -o "$out"

say "4/4 · Installo e avvio"
if ! id palinsestra >/dev/null 2>&1; then
  run useradd --system --home-dir "$DATA" --shell /usr/sbin/nologin palinsestra
fi
if [ -f "$UNIT" ]; then run systemctl stop palinsestra; fi
run rm -rf "$DEST"
run mv "$out/bundle" "$DEST"
run cp "$ROOT/LICENSE" "$DEST/"
run install -m 644 "$ROOT/server/palinsestra.service" "$UNIT"
run systemctl daemon-reload
run systemctl enable --now palinsestra
[ "$DRY" = 0 ] || { say "Era solo una prova: non ho cambiato nulla."; exit 0; }

read_port # solo ora il servizio è caricato con le sue modifiche
ok=0
for _ in $(seq 1 30); do
  # Il servizio deve essere proprio il nostro: sulla stessa porta potrebbe rispondere qualcun altro.
  if systemctl is-active --quiet palinsestra && curl -fsS --noproxy '*' -o /dev/null "http://127.0.0.1:$port/health" 2>/dev/null; then ok=1; break; fi
  sleep 1
done
if [ "$ok" = 0 ]; then
  journalctl -u palinsestra -n 20 --no-pager >&2 || true
  die "Il server non risponde: qui sopra ci sono le sue ultime righe. Vedi docs/guide/problemi.md"
fi
ip="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
say "✓ Palinsestra Server è acceso"
echo "  Apri dal browser:  http://${ip:-indirizzo-di-questa-macchina}:$port"
if [ -r "$DATA/server-token" ]; then echo "  Token per entrare: $(cat "$DATA/server-token")"; fi
echo "  Il token è una password: non condividerlo, e non aprire la porta $port sul router."
echo "  Adesso: docs/guide/usare-server.md"
