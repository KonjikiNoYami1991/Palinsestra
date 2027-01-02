#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Tries the commands that install the ready-made server, with the packages of a folder served as if they were the
# latest release. It really installs and removes the server: only on a computer made for trials (workflow `server`).
#
#   tools/try_server.sh <linux|docker> FOLDER
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
[ "${CI:-}" = true ] || { echo "only on a computer made for trials: CI=true tools/try_server.sh …" >&2; exit 1; }
kind="$1"
release="$(cd "$2" && pwd)"
SUDO=()
[ "$(id -u)" = 0 ] || SUDO=(sudo --preserve-env=PALINSESTRA_RELEASE_URL,PALINSESTRA_LANG)
export PALINSESTRA_LANG=en PALINSESTRA_RELEASE_URL=http://127.0.0.1:8123
cp "$ROOT/install/server.sh" "$release/"
(cd "$release" && sha256sum palinsestra-server-*.tar.gz >SHA256SUMS.txt)
python3 -m http.server 8123 --bind 127.0.0.1 --directory "$release" >/dev/null 2>&1 &
web=$!
trap 'kill $web 2>/dev/null || true' EXIT
sleep 1

step() { printf '\n\033[1;34m== %s\033[0m\n' "$*"; }
bad() { echo "✗ $*" >&2; exit 1; }
health() { curl -fsS --noproxy '*' -o /dev/null "http://127.0.0.1:$1/health" || bad "the server does not answer on port $1"; }
ready() { curl -fsSL --noproxy '*' "$PALINSESTRA_RELEASE_URL/server.sh" | "${SUDO[@]}" bash -s -- "$@"; }

if [ "$kind" = linux ]; then
  data=/var/lib/palinsestra origin=/opt/palinsestra/install.json
  package() { grep -q '"version"' "$origin" || bad "it is not the ready-made server: $(cat "$origin")"; }
  token() { "${SUDO[@]}" cat "$data/server-token"; }

  step "Built from the code, as until 0.10.1"
  "${SUDO[@]}" "$ROOT/install/server-linux.sh" --build --port 8760
  health 8760
  grep -q '"source": "build"' "$origin" || bad "--build was not remembered"
  before="$(token)"
  echo kept | "${SUDO[@]}" tee "$data/db/trial.txt" >/dev/null

  step "The same copy moves to the ready-made server"
  "${SUDO[@]}" sed -i 's/, "source": "build"//' "$origin"
  "${SUDO[@]}" "$ROOT/install/server-linux.sh"
  health 8760 && package
  [ "$(token)" = "$before" ] && [ "$("${SUDO[@]}" cat "$data/db/trial.txt")" = kept ] || bad "the data changed"
  [ ! -e /opt/palinsestra-build ] || bad "the build tools are still there"
  [ -x /opt/palinsestra/bin/palinsestra-vpn ] || bad "the VPN component is missing"

  step "The one-line command, with new options"
  ready --port 8761 --recordings /srv/recordings
  health 8761

  step "Update from the page"
  "${SUDO[@]}" systemctl set-environment "PALINSESTRA_RELEASE_URL=$PALINSESTRA_RELEASE_URL"
  "${SUDO[@]}" runuser -u palinsestra -- touch "$data/update-request"
  for _ in $(seq 60); do
    sleep 2
    state="$("${SUDO[@]}" cat /var/lib/palinsestra-update/state 2>/dev/null || true)"
    case "$state" in done | failed) break ;; esac
  done
  [ "$state" = "done" ] || { "${SUDO[@]}" cat /var/lib/palinsestra-update/log.txt; bad "the update from the page: $state"; }
  health 8761 && package

  step "A server newer than the release is left alone"
  "${SUDO[@]}" sed -i 's/"date": "20/"date": "21/' "$origin"
  if ready; then bad "it went back to an older version"; fi
  "${SUDO[@]}" /opt/palinsestra-server/install/server-linux.sh --update
  grep -q '"date": "21' "$origin" || bad "it went back to an older version"
  health 8761

  step "A release without a server"
  : >"$release/SHA256SUMS.txt"
  if ready; then bad "it should have said that there is none"; fi
  health 8761

  step "Uninstalling keeps the data"
  ready --uninstall --yes
  [ ! -e /opt/palinsestra ] && [ ! -e /opt/palinsestra-server ] || bad "something is still there"
  [ "$(token)" = "$before" ] || bad "the data are gone"
else
  copy="$(mktemp -d)/Palinsestra"
  git clone -q "$ROOT" "$copy"
  origin() { docker run --rm --entrypoint cat palinsestra-server /opt/palinsestra/install.json; }

  step "Built from the code, as until 0.10.1"
  "$copy/install/server-docker.sh" --build --port 8762
  health 8762
  before="$(cat "$copy/server/data/server-token")"

  step "The same copy moves to the ready-made server, with the data where they are"
  sed -i '/^PALINSESTRA_BUILD=/d' "$copy/server/.env"
  "$copy/install/server-docker.sh" --update
  health 8762
  origin | grep -q '"version"' || bad "it is not the ready-made server"
  [ "$(cat "$copy/server/data/server-token")" = "$before" ] || bad "the data changed"

  step "The one-line command finds it"
  ready --docker
  [ "$(cat "$copy/server/data/server-token")" = "$before" ] && [ ! -e "$HOME/palinsestra-server" ] || bad "it made another server"
  (cd "$copy/server" && docker compose down)

  step "From nothing"
  ready --docker --port 8763
  health 8763
  home="$HOME/palinsestra-server"
  before="$("${SUDO[@]}" cat "$home/server/data/server-token")"

  step "Again: it updates"
  "$home/install/server-docker.sh" --update
  ready --docker
  health 8763
  [ "$("${SUDO[@]}" cat "$home/server/data/server-token")" = "$before" ] || bad "the data changed"
  ready --docker --uninstall
  [ -z "$(docker ps -aq --filter ancestor=palinsestra-server)" ] && [ -e "$home/server/data/server-token" ] || bad "not removed, or the data are gone"

  step "A compose file of one's own, from the command page"
  mkdir -p /tmp/own/data
  chmod 777 /tmp/own/data
  file="$(cd "$release" && ls palinsestra-server-*.tar.gz)"
  cat >/tmp/own/docker-compose.yml <<YAML
services:
  palinsestra:
    build:
      dockerfile_inline: | # as in site/index.html
        FROM debian:stable-slim
        RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates ffmpeg
        ADD $PALINSESTRA_RELEASE_URL/$file /tmp/server.tar.gz
        RUN tar -xzf /tmp/server.tar.gz -C /tmp bundle docker.json && mv /tmp/bundle /opt/palinsestra && mv /tmp/docker.json /opt/palinsestra/install.json && rm /tmp/server.tar.gz
        ENV PALINSESTRA_DATA_DIR=/data
        HEALTHCHECK --interval=30s --timeout=8s --start-period=20s CMD ["/opt/palinsestra/bin/palinsestra_server", "healthcheck"]
        ENTRYPOINT ["/opt/palinsestra/bin/palinsestra_server"]
    ports: ["8764:8750"]
    volumes: ["/tmp/own/data:/data"]
  wltv:
    build:
      dockerfile_inline: |
        FROM python:3-slim
        RUN pip install --no-cache-dir "requests>=2.25"
        ADD $PALINSESTRA_RELEASE_URL/$file /tmp/server.tar.gz
        RUN tar -xzf /tmp/server.tar.gz -C /tmp sidecar && mv /tmp/sidecar/wltv_resolver /app && rm /tmp/server.tar.gz
        WORKDIR /app
        ENV PALINSESTRA_DATA_DIR=/data PYTHONUNBUFFERED=1
        ENTRYPOINT ["python", "-m", "wltv_resolver", "serve", "--host", "0.0.0.0", "--port", "8765"]
    environment: { PALINSESTRA_WLTV_TOKEN: trial-trial-trial-trial-trial-trial }
YAML
  (cd /tmp/own && docker compose up -d --build --wait --wait-timeout 60)
  health 8764
  docker run --rm --entrypoint cat own-palinsestra /opt/palinsestra/install.json | grep -q '"version"' || bad "it does not know its version"
  (cd /tmp/own && docker compose down)
fi
step "OK: $kind"
