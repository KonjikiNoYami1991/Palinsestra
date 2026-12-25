#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
#
# Prepara e avvia Palinsestra Server con Docker (NAS, VM, mini PC).
# Guida passo per passo, anche senza script: docs/guide/installare-server.md
#
# Opzioni: install/server-docker.sh --aiuto
#
# I dati stanno in server/data: lo script non li tocca mai. Nel file server/.env
# aggiunge solo ciò che manca; un valore cambia solo se lo chiedi con --porta.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$ROOT/server"
# shellcheck source=install/comune.sh
. "$ROOT/install/comune.sh"

usage() {
  if [ "$UI_LANG" = it ]; then cat <<'EOF'
Prepara e avvia Palinsestra Server con Docker (NAS, VM, mini PC).
Guida passo per passo, anche senza script: docs/guide/installare-server.md

  install/server-docker.sh                 installa
  install/server-docker.sh --aggiorna      scarica la versione nuova e la avvia
  install/server-docker.sh --worldlivetv   aggiunge i canali WorldLiveTV
  install/server-docker.sh --porta 9000    usa un'altra porta (predefinita: 8750)
  install/server-docker.sh --prova         mostra che cosa farebbe, senza fare nulla
  install/server-docker.sh --lingua en     messaggi in inglese (it = italiano); senza, segue il sistema

I dati stanno in server/data: lo script non li tocca mai. Nel file server/.env
aggiunge solo ciò che manca; un valore cambia solo se lo chiedi con --porta.
EOF
  else cat <<'EOF'
Prepares and starts Palinsestra Server with Docker (NAS, VM, mini PC).
Step-by-step guide, also without the script (in Italian): docs/guide/installare-server.md

  install/server-docker.sh                 installs
  install/server-docker.sh --update        downloads the new version and starts it
  install/server-docker.sh --worldlivetv   adds the WorldLiveTV channels
  install/server-docker.sh --port 9000     uses another port (default: 8750)
  install/server-docker.sh --dry-run       shows what it would do, without doing anything
  install/server-docker.sh --lang it       messages in Italian (en = English); by default it follows the system

The data is in server/data: this script never touches it. In server/.env it only
adds what is missing; a value changes only if you ask for it with --port.
EOF
  fi
}

WLTV=0 UPDATE=0 PORT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --worldlivetv) WLTV=1 ;;
    --aggiorna | --update) UPDATE=1 ;;
    --porta | --port) PORT="${2:-manca}"; shift || true ;;
    --prova | --dry-run) DRY=1 ;;
    --lingua | --lang) shift ;; # già letta da comune.sh
    -h | --aiuto | --help) usage; exit 0 ;;
    *) unknown_option "$1" ;;
  esac
  shift || true
done

if [ -n "$PORT" ]; then
  case "$PORT" in *[!0-9]*) die "--porta: serve un numero tra 1 e 65535" \
    "--port: a number between 1 and 65535 is needed" ;; esac
  { [ "$PORT" -ge 1 ] && [ "$PORT" -le 65535 ]; } || die "--porta: serve un numero tra 1 e 65535" \
    "--port: a number between 1 and 65535 is needed"
fi

# ------------------------------------------------------------------ controlli
command -v docker >/dev/null 2>&1 ||
  die "Docker non c'è. Installalo seguendo https://docs.docker.com/engine/install/ (sui NAS: dal loro centro applicazioni) e rilancia." \
    "Docker is missing. Install it following https://docs.docker.com/engine/install/ (on a NAS: from its app centre) and run this again."
docker compose version >/dev/null 2>&1 ||
  die "Manca Docker Compose v2 (il comando «docker compose»): https://docs.docker.com/compose/install/" \
    "Docker Compose v2 (the «docker compose» command) is missing: https://docs.docker.com/compose/install/"
docker info >/dev/null 2>&1 ||
  die "Docker non risponde: è spento, oppure il tuo utente non può usarlo. Prova con: sudo $0" \
    "Docker is not responding: it is off, or your user is not allowed to use it. Try: sudo $0"

# ------------------------------------------------------------- aggiornamento
if [ "$UPDATE" = 1 ]; then
  say "Scarico la versione nuova" "Downloading the new version"
  [ -e "$ROOT/.git" ] ||
    die "Questa cartella viene da uno ZIP, che non si può aggiornare: vedi docs/guide/installare-server.md, «Aggiornare»." \
      "This folder comes from a ZIP, which cannot be updated: see docs/guide/installare-server.md, «Aggiornare» (in Italian)."
  # shellcheck source=install/aggiorna.sh
  . "$ROOT/install/aggiorna.sh"
  pull_source "$ROOT" || die "Aggiornamento non riuscito: qui sopra c'è il motivo." \
    "Update failed: the reason is shown above."
  # Riparte lo script appena scaricato, con le stesse opzioni.
  set --
  [ "$WLTV" = 0 ] || set -- "$@" --worldlivetv
  [ -z "$PORT" ] || set -- "$@" --porta "$PORT"
  [ "$DRY" = 0 ] || set -- "$@" --prova
  exec bash "$ROOT/install/server-docker.sh" "$@"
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
  if [ "$DRY" = 1 ]; then info ".env: $1"; return; fi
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
  info ".env: $1"
}

say "1/3 · Configurazione in $DIR" "1/3 · Configuration in $DIR"
if [ -f .env ]; then
  info ".env c'è già: lo tengo" ".env is already there: keeping it"
  first=0
else
  info "Creo .env (dati dell'utente $OWNER_UID:$OWNER_GID)" "Creating .env (data owned by user $OWNER_UID:$OWNER_GID)"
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
  if [ -d "$d" ]; then info "$d/ c'è già: la tengo" "$d/ is already there: keeping it"; continue; fi
  run mkdir "$d"
  if [ "$(id -u)" = 0 ]; then run chown "$RUN_UID:$RUN_GID" "$d"; fi
done
[ "$DRY" = 1 ] || chmod 700 secrets 2>/dev/null || true

# ---------------------------------------------------------------------- avvio
say "2/3 · Costruisco e avvio (la prima volta possono volerci diversi minuti)" \
  "2/3 · Building and starting (the first time this can take several minutes)"
if [ "$WLTV" = 1 ]; then set -- --profile wltv; else set --; fi
# --pull: anche le immagini di base (Dart, Debian) sono quelle aggiornate.
run docker compose "$@" build --pull
run docker compose "$@" up -d
[ "$DRY" = 0 ] || { say "Era solo una prova: non ho cambiato nulla." \
  "This was only a dry run: nothing was changed."; exit 0; }

say "3/3 · Controllo che risponda" "3/3 · Checking that it responds"
ok=0
for _ in $(seq 1 30); do
  if docker compose exec -T palinsestra /opt/palinsestra/bin/palinsestra_server healthcheck >/dev/null 2>&1; then ok=1; break; fi
  sleep 2
done
if [ "$ok" = 0 ]; then
  docker compose logs --tail 20 palinsestra >&2 || true
  die "Il server non risponde: qui sopra ci sono le sue ultime righe. Vedi docs/guide/problemi.md" \
    "The server is not responding: its last lines are shown above. See docs/guide/problemi.md (in Italian)"
fi

ip="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
say "✓ Palinsestra Server è acceso" "✓ Palinsestra Server is running"
info "Apri dal browser:  http://${ip:-indirizzo-di-questo-computer}:$PORT" \
  "Open in your browser:  http://${ip:-address-of-this-computer}:$PORT"
if [ -s data/server-token ] && [ -r data/server-token ]; then
  info "Token per entrare: $(cat data/server-token)" "Sign-in token: $(cat data/server-token)"
else
  info "Token per entrare: sudo cat $DIR/data/server-token" "Sign-in token: sudo cat $DIR/data/server-token"
fi
info "Il token è una password: non condividerlo, e non aprire la porta $PORT sul router." \
  "The token is a password: do not share it, and do not open port $PORT on your router."
if [ "$first" = 0 ]; then info "Impostazioni e dati di prima sono rimasti al loro posto." \
  "Your previous settings and data are still in place."; fi
info "Adesso: docs/guide/usare-server.md" "Next: docs/guide/usare-server.md (in Italian)"
