#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
#
# Prepara e avvia Palinsestra Server con Docker (NAS, VM, mini PC).
# Guida passo per passo, anche senza script: docs/guide/installare-server.md
#
#   install/server-docker.sh                 installa
#   install/server-docker.sh --aggiorna      scarica la versione nuova e la avvia
#   install/server-docker.sh --worldlivetv   aggiunge i canali WorldLiveTV
#   install/server-docker.sh --porta 9000    usa un'altra porta (predefinita: 8750)
#   install/server-docker.sh --prova         mostra che cosa farebbe, senza fare nulla
#
# I dati stanno in server/data: lo script non li tocca mai. Nel file server/.env
# aggiunge solo ciò che manca; un valore cambia solo se lo chiedi con --porta.
set -euo pipefail

DIR="$(cd "$(dirname "$0")/../server" && pwd)"
WLTV=0 DRY=0 UPDATE=0 PORT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --worldlivetv) WLTV=1 ;;
    --aggiorna) UPDATE=1 ;;
    --porta) PORT="${2:-manca}"; shift || true ;;
    --prova) DRY=1 ;;
    -h|--aiuto|--help) sed -n '5,15p' "$0" | cut -c3-; exit 0 ;;
    *) echo "Opzione sconosciuta: $1 (vedi --aiuto)" >&2; exit 64 ;;
  esac
  shift || true
done

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }
die() { printf '\n✗ %s\n' "$*" >&2; exit 1; }
run() { printf '  $ %s\n' "$*"; [ "$DRY" = 1 ] || "$@"; }

if [ -n "$PORT" ]; then
  case "$PORT" in *[!0-9]*) die "--porta: serve un numero tra 1 e 65535" ;; esac
  { [ "$PORT" -ge 1 ] && [ "$PORT" -le 65535 ]; } || die "--porta: serve un numero tra 1 e 65535"
fi

# ------------------------------------------------------------------ controlli
command -v docker >/dev/null 2>&1 ||
  die "Docker non c'è. Installalo seguendo https://docs.docker.com/engine/install/ (sui NAS: dal loro centro applicazioni) e rilancia."
docker compose version >/dev/null 2>&1 ||
  die "Manca Docker Compose v2 (il comando «docker compose»): https://docs.docker.com/compose/install/"
docker info >/dev/null 2>&1 ||
  die "Docker non risponde: è spento, oppure il tuo utente non può usarlo. Prova con: sudo $0"

# ------------------------------------------------------------- aggiornamento
if [ "$UPDATE" = 1 ]; then
  say "Scarico la versione nuova"
  root="$(dirname "$DIR")"
  [ -e "$root/.git" ] ||
    die "Questa cartella viene da uno ZIP, che non si può aggiornare: vedi docs/guide/installare-server.md, «Aggiornare»."
  # shellcheck source=install/aggiorna.sh
  . "$root/install/aggiorna.sh"
  pull_source "$root" || die "Aggiornamento non riuscito: qui sopra c'è il motivo."
  # Riparte lo script appena scaricato, con le stesse opzioni.
  set --
  [ "$WLTV" = 0 ] || set -- "$@" --worldlivetv
  [ -z "$PORT" ] || set -- "$@" --porta "$PORT"
  [ "$DRY" = 0 ] || set -- "$@" --prova
  exec bash "$root/install/server-docker.sh" "$@"
fi

# Con sudo i dati devono restare dell'utente vero, non di root.
OWNER_UID="${SUDO_UID:-$(id -u)}"
OWNER_GID="${SUDO_GID:-$(id -g)}"
if [ "$OWNER_UID" = 0 ]; then OWNER_UID=1000 OWNER_GID=1000; fi

cd "$DIR"

# ------------------------------------------------------------- configurazione
# Valore di una riga attiva di .env (vuoto se manca o è commentata).
value() { if [ -f .env ]; then sed -n "s/^$1=//p" .env | tail -1; fi; }
# Scrive una variabile solo dove serve: riga attiva, riga commentata o in fondo.
put() {
  if [ "$DRY" = 1 ]; then echo "  .env: $1"; return; fi
  local tmp; tmp="$(mktemp ./.env.XXXXXX)"
  awk -v k="$1" -v v="$2" '
    { line[NR] = $0; if (index($0, k "=") == 1) on = NR
      if (index($0, "# " k "=") == 1) off = NR }
    END { at = on ? on : off
      for (i = 1; i <= NR; i++) print (i == at ? k "=" v : line[i])
      if (!at) print k "=" v }' .env > "$tmp"
  # `cat` e non `mv`: restano proprietario e permessi del file.
  cat "$tmp" > .env
  rm -f "$tmp"
  echo "  .env: $1"
}

say "1/3 · Configurazione in $DIR"
if [ -f .env ]; then
  echo "  .env c'è già: lo tengo"
  first=0
else
  echo "  Creo .env (dati dell'utente $OWNER_UID:$OWNER_GID)"
  first=1
  if [ "$DRY" = 0 ]; then
    cp .env.example .env
    chmod 600 .env
    if [ "$(id -u)" = 0 ]; then chown "$OWNER_UID:$OWNER_GID" .env; fi
  fi
  put PUID "$OWNER_UID"
  put PGID "$OWNER_GID"
fi
if [ -n "$PORT" ]; then put PALINSESTRA_PORT "$PORT"; fi
PORT="${PORT:-$(value PALINSESTRA_PORT)}"
PORT="${PORT:-8750}"

if [ "$WLTV" = 1 ]; then
  if [ -z "$(value PALINSESTRA_WLTV_URL)" ]; then put PALINSESTRA_WLTV_URL http://wltv:8765; fi
  if [ -z "$(value PALINSESTRA_WLTV_TOKEN)" ]; then
    put PALINSESTRA_WLTV_TOKEN "$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')"
  fi
elif [ -n "$(value PALINSESTRA_WLTV_URL)" ]; then
  WLTV=1 # scelto in passato: un aggiornamento non lo spegne
fi

RUN_UID="$(value PUID)"; RUN_UID="${RUN_UID:-$OWNER_UID}"
RUN_GID="$(value PGID)"; RUN_GID="${RUN_GID:-$OWNER_GID}"
for d in data secrets data-wltv; do
  if [ -d "$d" ]; then echo "  $d/ c'è già: la tengo"; continue; fi
  run mkdir "$d"
  if [ "$(id -u)" = 0 ]; then run chown "$RUN_UID:$RUN_GID" "$d"; fi
done
[ "$DRY" = 1 ] || chmod 700 secrets 2>/dev/null || true

# ---------------------------------------------------------------------- avvio
say "2/3 · Costruisco e avvio (la prima volta possono volerci diversi minuti)"
if [ "$WLTV" = 1 ]; then set -- --profile wltv; else set --; fi
# --pull: anche le immagini di base (Dart, Debian) sono quelle aggiornate.
run docker compose "$@" build --pull
run docker compose "$@" up -d
[ "$DRY" = 0 ] || { say "Era solo una prova: non ho cambiato nulla."; exit 0; }

say "3/3 · Controllo che risponda"
ok=0
for _ in $(seq 1 30); do
  if docker compose exec -T palinsestra /opt/palinsestra/bin/palinsestra_server healthcheck >/dev/null 2>&1; then ok=1; break; fi
  sleep 2
done
if [ "$ok" = 0 ]; then
  docker compose logs --tail 20 palinsestra >&2 || true
  die "Il server non risponde: qui sopra ci sono le sue ultime righe. Vedi docs/guide/problemi.md"
fi

ip="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
say "✓ Palinsestra Server è acceso"
echo "  Apri dal browser:  http://${ip:-indirizzo-di-questo-computer}:$PORT"
if [ -s data/server-token ] && [ -r data/server-token ]; then
  echo "  Token per entrare: $(cat data/server-token)"
else
  echo "  Token per entrare: sudo cat $DIR/data/server-token"
fi
echo "  Il token è una password: non condividerlo, e non aprire la porta $PORT sul router."
if [ "$first" = 0 ]; then echo "  Impostazioni e dati di prima sono rimasti al loro posto."; fi
echo "  Adesso: docs/guide/usare-server.md"
