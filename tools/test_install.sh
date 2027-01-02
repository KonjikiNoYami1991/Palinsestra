#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Tries the install scripts when things go wrong: full disk, an update cut halfway, a broken package list, a
# server that does not start. Packages, systemd, apt and Docker are fake, and each trial sees its own empty /opt,
# /etc and /var/lib, without a network: nothing of this computer changes. `tools/check.sh install` runs it.
# The real flows are in tools/try_server.sh and in the workflow `install`.
#
#   tools/test_install.sh [PATTERN]      only the trials whose name matches
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# ------------------------------------------------------------------ the trials
# In each one: $HOME is empty and has a space in its name, `release DATE` prepares the latest release, `run COMMAND`
# keeps what it says in $out and its outcome in $code.
server() { run bash "$ROOT/install/server.sh" "$@"; }
server_on() { [ -f "$FAKE/on-palinsestra" ] || bad "the server is off"; }
version_is() { [ "$(cat "$1")" = "$2" ] || bad "$1: $(cat "$1" 2>&1), not $2"; }
says() { grep -qi -- "$1" <<<"$out" || bad "it does not say «$1»"; }
PROGRAM=/opt/palinsestra/bin/palinsestra_server

trial_server_installs_updates_and_goes_away() {
  release 2026-01-01; server --port 8761
  ok; server_on; version_is "$PROGRAM" 2026-01-01
  echo kept >/var/lib/palinsestra/db/trial.txt
  release 2026-02-02; server --recordings /srv/recordings
  ok; server_on; version_is "$PROGRAM" 2026-02-02
  version_is /var/lib/palinsestra/db/trial.txt kept
  grep -rq 'PORT=8761' /etc/systemd/system/palinsestra.service.d || bad "the port was forgotten"
  # As left by a version of the script that stopped halfway.
  mkdir -p /opt/palinsestra.previous
  server --uninstall --yes
  ok
  left="$(ls -A /opt; find /etc/systemd/system -name 'palinsestra*'; ls /var/lib | sed '/^palinsestra$/d')"
  [ -z "$left" ] || bad "left behind: $left"
  version_is /var/lib/palinsestra/db/trial.txt kept
}
trial_server_full_disk_while_downloading() {
  disk /opt 3000
  release 2026-01-01; server; ok
  release 2026-02-02; fill /opt 500
  server
  failed; says "space"; says "nothing was changed"; server_on; version_is "$PROGRAM" 2026-01-01
  for part in bundle/bin/palinsestra_server install/server-linux.sh sidecar server/palinsestra.service; do
    [ -e "/opt/palinsestra-server/$part" ] || bad "$part is gone"
  done
  version_is /opt/palinsestra-server/bundle/bin/palinsestra_server 2026-01-01
  # Once there is room it goes on, and leaves nothing around.
  rm /opt/filler; server; ok; version_is "$PROGRAM" 2026-02-02
  [ "$(names /opt)" = "palinsestra palinsestra-server" ] || bad "left in /opt: $(names /opt)"
  [ "$(names /opt/palinsestra-server)" = "LICENSE bundle docker.json install release.json server sidecar" ] || bad "left: $(names /opt/palinsestra-server)"
}
trial_server_full_disk_while_installing() {
  disk /opt 3000
  release 2026-01-01; server; ok
  release 2026-02-02; bash "$ROOT/install/server.sh" --fetch linux /opt/palinsestra-server >/dev/null || bad "fetch"
  fill /opt 300
  run bash /opt/palinsestra-server/install/server-linux.sh
  failed; says "space"; server_on; version_is "$PROGRAM" 2026-01-01
  ! grep -q 'stop palinsestra$' <(tail -n 3 "$FAKE/systemctl.log") || bad "it was switched off for nothing"
}
trial_server_stays_on_if_something_fails_after_stopping_it() {
  release 2026-01-01; server; ok
  echo old >/var/lib/palinsestra/db/trial.txt
  release 2026-02-02; echo 1 >"$FAKE/fail-daemon-reload"
  server
  failed; server_on; version_is "$PROGRAM" 2026-01-01; says "previous version"
  version_is /var/lib/palinsestra/db/trial.txt old
  [ ! -e /var/lib/palinsestra/db.before-update ] || bad "the copy of the archives is still there"
}
trial_server_stays_on_if_the_connection_drops() {
  release 2026-01-01; server; ok
  release 2026-02-02; echo HUP >"$FAKE/signal-daemon-reload"
  server
  server_on; rm "$FAKE/signal-daemon-reload"
  # Ctrl+C too.
  echo INT >"$FAKE/signal-daemon-reload"
  server
  server_on
}
trial_server_recovers_an_update_cut_halfway() {
  release 2026-01-01; server; ok
  # The power went out: the version that worked is beside, the new one is incomplete or missing.
  mv /opt/palinsestra /opt/palinsestra.previous; mkdir -p /opt/palinsestra/lib; rm "$FAKE/on-palinsestra"
  release 2026-02-02; server
  ok; server_on; version_is "$PROGRAM" 2026-02-02
  mv /opt/palinsestra /opt/palinsestra.previous; rm "$FAKE/on-palinsestra"
  server --uninstall --yes; ok
  [ -z "$(ls -A /opt)" ] || bad "left behind: $(ls -A /opt)"
}
trial_server_new_version_that_does_not_start() {
  release 2026-01-01; server; ok
  echo old >/var/lib/palinsestra/db/trial.txt
  release 2026-02-02 broken; server
  failed; server_on; version_is "$PROGRAM" 2026-01-01; version_is /var/lib/palinsestra/db/trial.txt old
}
trial_server_without_worldlivetv_if_it_does_not_start() {
  release 2026-01-01; server --worldlivetv; ok
  release 2026-02-02; echo 1 >"$FAKE/fail-palinsestra-wltv"; rm -f "$FAKE/on-palinsestra-wltv"; server
  ok; server_on; version_is "$PROGRAM" 2026-02-02; says "WorldLiveTV component did not start"
}
trial_server_with_a_broken_package_list() {
  # Another program's repository that no longer exists makes `apt-get update` fail: what is needed is there all the same.
  echo 100 >"$FAKE/fail-apt-update"; release 2026-01-01; server
  ok; server_on
}

docker_on() { [ -f "$FAKE/docker/on" ] || bad "the server is off"; version_is "$FAKE/docker/container" "$1"; }
DATA="/opt/my server"
docker_first() { # 1/1 already there, in a folder with a space in its name
  export PALINSESTRA_SERVER_DIR="$DATA"
  release 2026-01-01; server --docker --port 8761; ok; docker_on 2026-01-01
  echo old >"$DATA/server/data/db/trial.txt"
}
trial_docker_installs_updates_and_goes_away() {
  docker_first
  release 2026-02-02; server --docker; ok; docker_on 2026-02-02
  version_is "$DATA/server/data/db/trial.txt" old
  grep -qx 'PALINSESTRA_PORT=8761' "$DATA/server/.env" || bad "the port was forgotten"
  run bash "$DATA/install/server-docker.sh" --update; ok; docker_on 2026-02-02
  server --docker --uninstall; ok
  [ ! -e "$FAKE/docker/container" ] && [ -f "$DATA/server/data/db/trial.txt" ] || bad "not removed, or the data are gone"
}
trial_docker_with_sudo_the_first_time_only() {
  [ "$(wc -l </proc/self/uid_map) $(awk '{ print $3 }' /proc/self/uid_map)" != "1 1" ] || { echo "only root can try it"; exit 0; }
  export SUDO_UID=1000 SUDO_GID=1000; docker_first; unset SUDO_UID SUDO_GID
  chmod -R a+rwX "$FAKE" "$TMPDIR" "$HOME"
  release 2026-02-02; run setpriv --reuid 1000 --regid 1000 --clear-groups bash "$DATA/install/server-docker.sh" --update
  ok; docker_on 2026-02-02; [ "$(stat -c %u "$DATA" "$DATA/server" "$DATA/install" | sort -u)" = 1000 ] || bad "some folders are of root"
}
trial_docker_full_disk_while_downloading() {
  disk /opt 3000; docker_first
  release 2026-02-02; fill /opt 300; server --docker
  failed; says "space"; docker_on 2026-01-01
  [ -s "$DATA/server/.env" ] && [ -f "$DATA/install/server-docker.sh" ] && [ -f "$DATA/server/data/db/trial.txt" ] || bad "something is gone"
}
trial_docker_goes_back_at_once_if_it_cannot_start() {
  docker_first
  # Another program took the port: waiting ten minutes does not help.
  release 2026-02-02; echo 2026-02-02 >"$FAKE/fail-up"
  run timeout 25 bash "$ROOT/install/server.sh" --docker
  failed; says "port is already allocated"; says "previous version"; docker_on 2026-01-01
  version_is "$DATA/server/data/db/trial.txt" old
}
trial_docker_stays_on_if_it_is_interrupted() {
  docker_first
  for signal in INT TERM; do
    release 2026-02-02; echo "$signal" >"$FAKE/signal-stop"; server --docker
    failed; docker_on 2026-01-01; version_is "$DATA/server/data/db/trial.txt" old
  done
  release 2026-02-02; echo HUP >"$FAKE/signal-stop"; server --docker
  ok; docker_on 2026-02-02
}
trial_docker_without_worldlivetv_if_it_does_not_start() {
  docker_first
  release 2026-02-02; echo wltv >"$FAKE/fail-up"; server --docker --worldlivetv
  ok; docker_on 2026-02-02; says "WorldLiveTV component did not start"
}

# The container on Proxmox that is already there, number 101, with /srv/films linked and protected from being deleted.
folders() { run bash "$ROOT/install/proxmox-lxc.sh" --id 101 "$@"; }
as_before() {
  [ -f "$FAKE/ct-on" ] || bad "the container is off"
  cmp -s "$CONF" "$FAKE/before.conf" || bad "the container has changed: $(diff "$FAKE/before.conf" "$CONF")"
}
trial_proxmox_changes_the_folders_or_leaves_them_as_they_were() {
  proxmox
  # Stopped from outside, and Ctrl+C: the real pct notices it too and ends with an error, its job already begun.
  for stop in "signal shutdown TERM" "signal start TERM" "fail shutdown after" "fail set after" "fail shutdown before" "fail start before"; do
    read -r what verb how <<<"$stop"
    echo "$how" >"$FAKE/$what-pct-$verb"; folders --unmount /mnt/films --mount /srv/music:/mnt/music
    failed; as_before; [ ! -e /srv/music ] || bad "/srv/music was left there"
  done
  says "folders were not changed"
  folders --unmount /mnt/films --mount /srv/music:/mnt/music
  ok; [ -f "$FAKE/ct-on" ] && grep -qx 'mp1: /srv/music,mp=/mnt/music' "$CONF" && grep -qx 'protection: 1' "$CONF" || bad "$(cat "$CONF")"
}

# The app of the releases, for one's own user. On a Mac the program is inside Palinsestra.app.
get() { run env -u DEBIAN_FRONTEND PALINSESTRA_ALLOW_ROOT=1 bash "$ROOT/install/get.sh" "$@"; }
app_is() { version_is "$1/version" "$2"; }
trial_app_installs_updates_and_goes_away() {
  app="$HOME/.local/opt/palinsestra"
  release_app 2026-01-01; get; ok; app_is "$app" 2026-01-01
  release_app 2026-02-02; get; ok; app_is "$app" 2026-02-02
  [ -L "$HOME/.local/bin/palinsestra" ] || bad "no command"
  get --uninstall; ok
  left="$(find "$HOME" -name '*alinsestra*')"; [ -z "$left" ] || bad "left behind: $left"
}
trial_app_full_disk() {
  app="$HOME/.local/opt/palinsestra"
  disk "$HOME" 9000; release_app 2026-01-01; get; ok
  release_app 2026-02-02; fill "$HOME" 300; get
  failed; says "space"; says "nothing was changed"; app_is "$app" 2026-01-01
  [ ! -e "$app.new" ] || bad "half a version was left there"
  rm "$HOME/filler"; get; ok; app_is "$app" 2026-02-02
  disk "$TMPDIR" 300; release_app 2026-03-03; get
  failed; says "space"; app_is "$app" 2026-02-02
}
trial_app_recovers_an_update_cut_halfway() {
  app="$HOME/.local/opt/palinsestra"
  release_app 2026-01-01; get; ok
  # The power went out between the two versions, and now there is no connection: the previous one is still good.
  mv "$app" "$app.old"; rm "$RELEASE"/*; get
  failed; app_is "$app" 2026-01-01
  mv "$app" "$app.old"; get --uninstall; ok; [ -z "$(ls -A "$(dirname "$app")")" ] || bad "left behind: $(ls -A "$(dirname "$app")")"
}
trial_app_with_a_broken_package_list() {
  touch "$FAKE/no-gles"; echo 'rm "$FAKE/no-gles"' >"$FAKE/installed"; chmod +x "$FAKE/installed"
  echo 100 >"$FAKE/fail-apt-update"; release_app 2026-01-01; get
  ok; app_is "$HOME/.local/opt/palinsestra" 2026-01-01
}
trial_app_on_a_mac() {
  mac; app="$HOME/Applications/Palinsestra.app/Contents/MacOS"
  release_app 2026-01-01; get; ok; app_is "$app" 2026-01-01
  mv "$HOME/Applications/Palinsestra.app" "$HOME/Applications/Palinsestra.app.old"
  release_app 2026-02-02; get; ok; app_is "$app" 2026-02-02
  disk "$HOME" 9000; get; ok; release_app 2026-03-03; fill "$HOME" 300; get
  failed; says "space"; app_is "$app" 2026-02-02; [ "$(ls "$HOME/Applications")" = Palinsestra.app ] || bad "left: $(ls "$HOME/Applications")"
  get --uninstall; ok; [ -z "$(ls -A "$HOME/Applications")" ] || bad "left: $(ls "$HOME/Applications")"
}
trial_built_app_goes_away_with_its_tools() {
  tools="$HOME/.cache/palinsestra-build"; app="$HOME/.local/opt/palinsestra"
  for d in flutter-3.50.4 flutter-3.41.0 go-1.27.5 go-1.26.0 go-modules/mod/x download/flutter download-go/golang.org; do mkdir -p "$tools/$d"; touch "$tools/$d/file"; done
  chmod -R a-w "$tools/go-modules"
  mkdir -p "$app" "$app.old" "$app.nuova"; cp /bin/true "$app/palinsestra"
  # Not ours: whoever put it there finds it again.
  touch "$tools/notes of mine"
  run bash "$ROOT/install/app.sh" --uninstall --yes; ok
  [ "$(ls -A "$tools")" = "notes of mine" ] || bad "left behind: $(names "$tools")"
  [ -z "$(ls -A "$HOME/.local/opt")" ] || bad "left behind: $(names "$HOME/.local/opt")"
}
trial_built_app_waits_for_the_copy_opened_again() {
  app="$HOME/.local/opt/palinsestra" src="$HOME/source" state="$HOME/state"
  mkdir -p "$app" "$state" "$src/app/linux" "$src/sidecar/wltv_resolver/wltv_resolver"
  cp -r "$ROOT/install" "$src/"; touch "$src/app/pubspec.yaml" "$src/app/linux/palinsestra.png"
  cp /bin/true "$app/palinsestra"; echo old >"$app/version"
  go="$HOME/.cache/palinsestra-build/go-$(sed -n 's/^GO_VERSION=\([^ ]*\).*/\1/p' "$src/install/app.sh")/bin/go"
  mkdir -p "${go%/*}"; cp /bin/false "$go"
  fake dart <<<'#!/usr/bin/env bash'
  fake flutter <<SH
#!/usr/bin/env bash
case "\$1" in
  --version) echo "Flutter $(sed -n 's/^FLUTTER_VERSION=//p' "$src/install/app.sh") • channel stable" ;;
  build) for a in x64 arm64; do d=build/linux/\$a/release/bundle; mkdir -p \$d; cp /bin/true \$d/palinsestra; echo new >\$d/version; done ;;
esac
SH
  fake id <<<'#!/usr/bin/env bash
echo 1000' # the script refuses root
  fake pgrep <<<'#!/usr/bin/env bash
[ "${*: -2}" = "-x palinsestra" ] && [ -f "$FAKE/app-open" ]'
  # Somebody stops everything right between the two moves.
  fake mv <<'SH'
#!/usr/bin/env bash
self="$(dirname "$0")"; PATH="${PATH//$self:/}" mv "$@" || exit
[ ! -f "$FAKE/app-closed" ] || kill -s TERM "$PPID"
SH
  sleep 100 & first=$!
  touch "$FAKE/app-open"
  PALINSESTRA_UPDATE_DIR="$state" PALINSESTRA_UPDATE_PID="$first" bash "$src/install/app.sh" >"$state/log.txt" 2>&1 </dev/null &
  for _ in $(seq 100); do [ "$(cat "$state/state" 2>/dev/null)" != ready ] || break; sleep 0.1; done
  cat "$state/log.txt"; version_is "$state/state" ready
  kill "$first"; sleep 2.5; app_is "$app" old
  touch "$FAKE/app-closed"; rm "$FAKE/app-open"; wait
  version_is "$state/state" "done"; app_is "$app" new; [ ! -e "$app.old" ] || bad "the previous version is still there"
}

# On Windows, with PowerShell 7 if there is (`pwsh`, or its path in PWSH). "in-use" in the folder of the app stands for a
# program Windows does not let go of.
trial_windows_installs_updates_and_goes_away() {
  windows; release_app 2026-01-01; get_ps1; ok; app_is "$WIN" 2026-01-01
  release_app 2026-02-02; get_ps1 -Lang it; ok; app_is "$WIN" 2026-02-02
  get_ps1 -Uninstall; ok; left="$(find "$HOME" -name 'Palinsestra*')"; [ -z "$left" ] || bad "left behind: $left"
}
trial_windows_full_disk() {
  windows; disk "$HOME" 9000; release_app 2026-01-01; get_ps1; ok
  release_app 2026-02-02; fill "$HOME" 300; get_ps1
  failed; says "space"; says "nothing was changed"; app_is "$WIN" 2026-01-01; [ "$(names "$HOME/Programs")" = Palinsestra ] || bad "left: $(names "$HOME/Programs")"
}
trial_windows_recovers_an_update_cut_halfway() {
  windows; release_app 2026-01-01; get_ps1; ok
  mv "$WIN" "$WIN.old"; rm "$RELEASE"/*; get_ps1
  failed; app_is "$WIN" 2026-01-01
}
trial_windows_files_in_use() {
  windows; release_app 2026-01-01; get_ps1; ok; touch "$WIN/in-use"
  get_ps1 -Uninstall; failed; says "in use"; app_is "$WIN" 2026-01-01
  release_app 2026-02-02; get_ps1; failed; app_is "$WIN" 2026-01-01
  mkdir -p "$HOME/palinsestra-build/go-1.27.5"; app_ps1 -Uninstall -Yes; failed; says "in use"; app_is "$WIN" 2026-01-01
  rm "$WIN/in-use"; mkdir "$WIN.nuova"; app_ps1 -Uninstall -Yes; ok; [ -z "$(names "$HOME/Programs")" ] || bad "left: $(names "$HOME/Programs")"
}

# ----------------------------------------------------------- the fake computer
if [ "${1:-}" != --inside ]; then
  own=(); [ "$(id -u)" = 0 ] || own=(-r)
  if ! unshare ${own[@]+"${own[@]}"} -mn true 2>/dev/null; then echo "• separate trials are not possible here (unshare): skipped"; exit 0; fi
  passed=0 wrong=0 results="$(mktemp -d)"
  trap 'rm -rf "$results"' EXIT
  # All together: each one has its own namespace.
  for t in $(declare -F | sed -n 's/^declare -f trial_//p'); do
    [[ "$t" =~ ${1:-.} ]] || continue
    (if unshare ${own[@]+"${own[@]}"} -mn "$0" --inside "$t" >"$results/$t" 2>&1 </dev/null; then echo >>"$results/$t.ok"; fi) &
  done
  wait
  for t in "$results"/*; do
    case "$t" in *.ok) continue ;; esac
    if [ -e "$t.ok" ]; then passed=$((passed + 1)); [ -z "${VERBOSE:-}" ] || cat "$t"
    else wrong=$((wrong + 1)); name="${t##*/}"; printf '✗ %s\n%s\n' "${name//_/ }" "$(tail -n "${LINES_SHOWN:-25}" "$t")"; fi
  done
  [ "$wrong" = 0 ] || { echo "$passed passed, $wrong failed"; exit 1; }
  echo "$passed passed"
  exit 0
fi

work="$(mktemp -d)"
trap 'cd /; umount -l "$work" 2>/dev/null; rmdir "$work" 2>/dev/null' EXIT
mount --make-rprivate / 2>/dev/null
mount -t tmpfs tmpfs "$work"
chmod 755 "$work"
WIN="$work/home with spaces/Programs/Palinsestra"
export HOME="$work/home with spaces" FAKE="$work/fake" TMPDIR="$work/tmp"
RELEASE="$work/release"
mkdir -p "$HOME" "$FAKE/bin" "$RELEASE" "$TMPDIR" "$work/etc" "$work/etc-work"
mount -t overlay overlay -o "lowerdir=/etc,upperdir=$work/etc,workdir=$work/etc-work" /etc
for d in /opt /srv /var/lib /var/log /run; do mount -t tmpfs tmpfs "$d"; done
mkdir -p /run/systemd/system
export PALINSESTRA_RELEASE_URL="file://$RELEASE" PALINSESTRA_LANG=en PATH="$FAKE/bin:$PATH" DEBIAN_FRONTEND=noninteractive
unset XDG_DATA_HOME PALINSESTRA_APP_DIR PALINSESTRA_DATA_DIR PALINSESTRA_LOG SUDO_USER SUDO_UID SUDO_GID CI

out="" code=0
run() { out="$("$@" 2>&1 </dev/null)"; code=$?; printf '\n$ %s\n%s\n(%s)\n' "$*" "$out" "$code"; }
bad() { echo "✗ $*"; exit 1; }
ok() { [ "$code" = 0 ] || bad "it ended with $code"; }
failed() { [ "$code" != 0 ] || bad "it says that all went well"; }
names() { ls -A "$1" | paste -sd ' ' -; }
disk() { mount -t tmpfs -o "size=$2k" tmpfs "$1"; } # disk FOLDER KB: a small disk there
fill() { # fill FOLDER KB: leaves only that much room
  local free; free="$(df -k --output=avail "$1" | tail -1)"
  head -c "$(((free - $2) * 1024))" /dev/zero >"$1/filler"
}
# release DATE [broken]: the server of the latest release, with a program that only says its date and 500 KB beside it.
release() {
  local p="$work/package"
  rm -rf "$p"; mkdir -p "$p/bundle/bin" "$p/bundle/lib" "$p/server" "$p/sidecar/wltv_resolver"
  echo "$1" >"$p/bundle/bin/palinsestra_server"; chmod +x "$p/bundle/bin/palinsestra_server"
  [ -z "${2:-}" ] || touch "$p/bundle/broken"
  head -c 512000 /dev/urandom >"$p/bundle/lib/ballast"
  cp -r "$ROOT/install" "$p/"; cp "$ROOT/LICENSE" "$p/"
  cp "$ROOT"/server/{palinsestra.service,palinsestra-wltv.service,docker-compose.yml,.env.example} "$p/server/"
  cp "$ROOT/server/Dockerfile.package" "$p/server/Dockerfile"
  cp -r "$ROOT/sidecar/wltv_resolver/wltv_resolver" "$p/sidecar/wltv_resolver/"
  printf '{"version": "%s", "commit": "%s", "date": "%sT12:00:00+00:00"}\n' "${1//-/.}" "$1" "$1" >"$p/release.json"
  cp "$p/release.json" "$p/docker.json"
  (cd "$p" && for a in x64 arm64; do tar -czf "$RELEASE/palinsestra-server-linux-$a.tar.gz" *; done)
  (cd "$RELEASE" && sha256sum -- * | grep -v SHA256SUMS >"$work/sums"; cp "$work/sums" SHA256SUMS.txt)
}

# release_app DATE: the same for the app. A true program, because its libraries are looked for.
release_app() {
  local p="$work/package"
  rm -rf "$p" "$RELEASE"/palinsestra-{linux,macos,windows}*; mkdir -p "$p/Palinsestra/lib" "$p/mac/Palinsestra/Palinsestra.app/Contents/MacOS"
  cp /bin/true "$p/Palinsestra/palinsestra"; echo "$1" >"$p/Palinsestra/version"
  head -c 512000 /dev/urandom >"$p/Palinsestra/lib/ballast"; cp "$(ldd /bin/true | sed -n 's/.*=> \(.*libc.so[^ ]*\).*/\1/p')" "$p/Palinsestra/lib/libc.so"
  cp "$p/Palinsestra/palinsestra" "$p/mac/Palinsestra/Palinsestra.app/Contents/MacOS/Palinsestra"
  cp "$p/Palinsestra/version" "$p/Palinsestra/lib/ballast" "$p/mac/Palinsestra/Palinsestra.app/Contents/MacOS/"
  tar -czf "$RELEASE/palinsestra-linux-x64.tar.gz" -C "$p" Palinsestra
  tar -czf "$RELEASE/palinsestra-macos.zip" -C "$p/mac" Palinsestra # the fake ditto knows
  cp "$p/Palinsestra/palinsestra" "$p/Palinsestra/palinsestra.exe"
  (cd "$p" && python3 -m zipfile -c "$RELEASE/palinsestra-windows-x64.zip" Palinsestra)
  (cd "$RELEASE" && sha256sum palinsestra-* >"$work/sums"; cp "$work/sums" SHA256SUMS.txt)
}
# mac: from here on this computer says that it is a Mac.
mac() {
  fake uname <<'SH'
#!/usr/bin/env bash
case "$1" in -m) echo arm64 ;; *) echo Darwin ;; esac
SH
  fake sw_vers <<<'#!/usr/bin/env bash
echo 15.1'
  fake codesign <<<'#!/usr/bin/env bash'
  fake defaults <<<'#!/usr/bin/env bash
echo "(en-US)"'
  fake ditto <<'SH'
#!/usr/bin/env bash
if [ "$1" = -x ]; then mkdir -p "$4"; exec tar -xzf "$3" -C "$4"; fi
exec cp -R "$1" "$2"
SH
}

# proxmox: a host with our container, whose configuration is a file as on the real one. What runs inside does nothing.
# fail-pct-VERB and signal-pct-VERB happen only once.
proxmox() {
  CONF="/etc/pve/nodes/$(hostname -s)/lxc/101.conf"
  mkdir -p "${CONF%/*}" /srv/films; ln -s "${CONF%/*}" /etc/pve/lxc
  printf '%s\n' '#palinsestra-lxc' 'hostname: palinsestra' 'mp0: /srv/films,mp=/mnt/films' 'protection: 1' >"$CONF"
  cp "$CONF" "$FAKE/before.conf"; touch "$FAKE/ct-on"
  for tool in pveam pvesm pvesh; do fake "$tool" <<<'#!/usr/bin/env bash'; done
  fake pveversion <<<'#!/usr/bin/env bash
echo pve-manager/9.3.1/x'
  fake sleep <<<'#!/usr/bin/env bash'
  fake pct <<'SH'
#!/usr/bin/env bash
echo "$*" >>"$FAKE/pct.log"
verb="$1" id="$2" conf="/etc/pve/lxc/$2.conf"; shift 2
fail="$(cat "$FAKE/fail-pct-$verb" 2>/dev/null)"; rm -f "$FAKE/fail-pct-$verb"
[ "$fail" != before ] || { echo "command failed" >&2; exit 255; }
case "$verb" in
  status) [ -f "$FAKE/ct-on" ] && echo "status: running" || echo "status: stopped" ;;
  start) [ ! -f "$FAKE/ct-on" ] || { echo "CT $id already running" >&2; exit 1; }; touch "$FAKE/ct-on" ;;
  stop | shutdown) [ -f "$FAKE/ct-on" ] || { echo "CT $id not running" >&2; exit 1; }; rm "$FAKE/ct-on" ;;
  config) sed 1d "$conf" ;;
  exec) [ -f "$FAKE/ct-on" ] ;;
  set)
    while [ $# -gt 0 ]; do
      key="${1#--}"; [ "$key" != delete ] || { key="$2"; set -- "" ""; }
      sed -i "/^$key: /d" "$conf"; [ -z "${2:-}" ] || echo "$key: $2" >>"$conf"; shift 2
    done
    { sed -n 1p "$conf"; sed 1d "$conf" | sort; } >"$FAKE/sorted"; cat "$FAKE/sorted" >"$conf" ;;
esac
code=$?
[ -z "$fail" ] || { echo "interrupted" >&2; exit 255; }
if [ -f "$FAKE/signal-pct-$verb" ]; then signal="$(cat "$FAKE/signal-pct-$verb")"; rm "$FAKE/signal-pct-$verb"; kill -s "$signal" "$PPID"; fi
exit "$code"
SH
}

# windows: what the scripts need of it, for PowerShell on Linux.
windows() {
  PWSH="${PWSH:-$(command -v pwsh)}" || { echo "PowerShell 7 is missing: not tried"; exit 0; }
  export LOCALAPPDATA="$HOME" APPDATA="$HOME/Roaming" windir="$work/windows" DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1 POWERSHELL_TELEMETRY_OPTOUT=1
  mkdir -p "$windir/System32" "$work/clone/install"; touch "$windir/System32/"{msvcp140,vcruntime140,vcruntime140_1}.dll
  cat >"$work/windows.ps1" <<'PS'
function Start-Sleep {}
function Invoke-WebRequest { param([switch]$UseBasicParsing, $Uri, $OutFile) Copy-Item ($Uri -replace '^file://', '') $OutFile }
function New-Object {
    if ($args -notcontains 'WScript.Shell') { return Microsoft.PowerShell.Utility\New-Object @args }
    $Shell = [pscustomobject]@{}
    $Shell | Add-Member ScriptMethod CreateShortcut { param($Path)
        $Link = [pscustomobject]@{ Path = $Path; TargetPath = ''; WorkingDirectory = ''; Description = '' }
        $Link | Add-Member ScriptMethod Save { [IO.File]::WriteAllText($this.Path, $this.TargetPath) } -PassThru }
    $Shell
}
$Busy = 'The process cannot access the file because it is being used by another process.'
function Move-Item { if (Test-Path (Join-Path $args[0] 'in-use')) { throw $Busy }; Microsoft.PowerShell.Management\Move-Item @args }
function Remove-Item {
    foreach ($Path in @($args | ForEach-Object { $_ }) -notlike '-*') {
        if (($Path -is [string]) -and (Test-Path (Join-Path $Path 'in-use'))) {
            Get-ChildItem $Path -Exclude 'in-use' | Microsoft.PowerShell.Management\Remove-Item -Recurse -Force
            throw $Busy
        }
    }
    Microsoft.PowerShell.Management\Remove-Item @args
}
PS
  for f in get app; do sed "s/\[Environment\]::GetFolderPath('Programs')/\$env:LOCALAPPDATA/" "$ROOT/install/$f.ps1" >"$work/clone/install/$f.ps1"; done
}
# Read from the network and run at once, as in the guides.
get_ps1() { run "$PWSH" -NoProfile -Command ". '$work/windows.ps1'; & ([scriptblock]::Create((Get-Content -Raw '$work/clone/install/get.ps1'))) $*"; }
app_ps1() { run "$PWSH" -NoProfile -Command ". '$work/windows.ps1'; & '$work/clone/install/app.ps1' $*; exit \$LASTEXITCODE"; }

# The commands of the system, as far as the scripts use them. fail-NAME makes one fail, signal-NAME sends a signal to
# the script that called it.
fake() { cat >"$FAKE/bin/$1"; chmod +x "$FAKE/bin/$1"; }
fake systemctl <<'SH'
#!/usr/bin/env bash
echo "$*" >>"$FAKE/systemctl.log"
verb="$1"; shift
unit=""; now=0; for a in "$@"; do case "$a" in --now) now=1 ;; -*) ;; *) [ -n "$unit" ] || unit="${a%.service}" ;; esac; done
[ ! -f "$FAKE/signal-$verb" ] || kill -s "$(cat "$FAKE/signal-$verb")" "$PPID"
[ ! -f "$FAKE/fail-$verb" ] || { echo "$verb: no space left on device" >&2; exit 1; }
start() {
  [ ! -f "$FAKE/fail-$unit" ] || exit 1
  [ -f "/etc/systemd/system/$unit.service" ] || [ -f "/etc/systemd/system/$unit" ] || { echo "no unit $unit" >&2; exit 5; }
  if [ "$unit" = palinsestra ]; then
    if [ ! -x /opt/palinsestra/bin/palinsestra_server ] || [ -e /opt/palinsestra/broken ]; then touch "$FAKE/failed-$unit"; exit 1; fi
    mkdir -p /var/lib/palinsestra/db; echo token >/var/lib/palinsestra/server-token
    date >>/var/lib/palinsestra/db/opened
  fi
  touch "$FAKE/on-$unit"
}
case "$verb" in
  start) start ;;
  enable) [ "$now" = 0 ] || start ;;
  stop) rm -f "$FAKE/on-$unit" ;;
  disable) [ "$now" = 0 ] || rm -f "$FAKE/on-$unit" ;;
  reset-failed) rm -f "$FAKE/failed-$unit" ;;
  is-active) [ -f "$FAKE/on-$unit" ] ;;
  is-failed) [ -f "$FAKE/failed-$unit" ] ;;
  show)
    case "$*" in
      *Environment*) cat "/etc/systemd/system/$unit.service" "/etc/systemd/system/$unit.service.d/"*.conf 2>/dev/null | sed -n 's/^Environment=//p' | paste -sd ' ' - | sed "s/^/$(case "$*" in *--value*) ;; *) printf Environment= ;; esac)/" ;;
      *NRestarts*) echo 0 ;;
      *) echo exit-code ;;
    esac ;;
esac
SH
fake apt-get <<'SH'
#!/usr/bin/env bash
echo "$*" >>"$FAKE/apt.log"
case " $* " in *" update "*) [ ! -f "$FAKE/fail-apt-update" ] || { echo "E: The repository does not have a Release file." >&2; exit "$(cat "$FAKE/fail-apt-update")"; } ;; esac
[ ! -x "$FAKE/installed" ] || case " $* " in *" install "*) "$FAKE/installed" ;; esac
exit 0
SH
fake curl <<'SH'
#!/usr/bin/env bash
case " $* " in *"/health "*) [ -f "$FAKE/on-palinsestra" ]; exit ;; esac
self="$(dirname "$0")"; PATH="${PATH//$self:/}" exec curl "$@"
SH
fake ldconfig <<<'#!/usr/bin/env bash
[ -f "$FAKE/no-gles" ] || echo "	libGLESv2.so.2 (libc6,x86-64) => /usr/lib/libGLESv2.so.2"'
fake install <<'SH'
#!/usr/bin/env bash
# The user of the server does not exist here.
args=(); while [ $# -gt 0 ]; do case "$1" in -g | -o) shift ;; *) args+=("$1") ;; esac; shift; done
self="$(dirname "$0")"; PATH="${PATH//$self:/}" exec install "${args[@]}"
SH
fake id <<'SH'
#!/usr/bin/env bash
case " $* " in *" palinsestra "*) echo 8750; exit ;; esac
self="$(dirname "$0")"; PATH="${PATH//$self:/}" exec id "$@"
SH
fake runuser <<'SH'
#!/usr/bin/env bash
while [ "$1" != -- ]; do shift; done; shift; exec "$@"
SH
# Docker, with one image and one container: each is only the date of the program inside.
mkdir "$FAKE/docker"
fake docker <<'SH'
#!/usr/bin/env bash
echo "$*" >>"$FAKE/docker.log"
d="$FAKE/docker"
up() {
  [ -f "$d/container" ] && cmp -s "$d/container" "$d/image" || { rm -f "$d/on"; cp "$d/image" "$d/container"; }
  pwd >"$d/folder"
  grep -qsx "$(cat "$d/container")" "$FAKE/fail-up" && { echo "Error response from daemon: Bind for 0.0.0.0:8750 failed: port is already allocated" >&2; exit 1; }
  touch "$d/on"; mkdir -p data/db; echo token >data/server-token
  case "$1" in *wltv*) ! grep -qsx wltv "$FAKE/fail-up" || { echo "Error: wltv" >&2; exit 1; } ;; esac
}
case "$1" in
  info | rmi | update) ;;
  tag) case "$3" in *:previous) cp "$d/image" "$d/previous" ;; *) cp "$d/previous" "$d/image" ;; esac ;;
  image) [ -f "$d/image" ] ;;
  run) [ ! -f "$d/image" ] || echo "{\"date\": \"$(cat "$d/image")T12:00:00+00:00\"}" ;;
  ps) [ ! -f "$d/container" ] || echo c1 ;;
  inspect)
    case "$*" in
      *State.Running*) [ -f "$d/on" ] && echo true || echo false ;;
      *RestartCount*) echo 0 ;;
      *Config.Image*) echo palinsestra-server ;;
      *working_dir*) cat "$d/folder" ;;
    esac ;;
  compose)
    shift; profile=""; [ "${1:-}" != --profile ] || { profile="$2"; shift 2; }
    case "$1" in
      build) cat "$(sed -n 's/^PALINSESTRA_BUILD=\(..*\)/\1/p' .env | grep . || echo ..)/bundle/bin/palinsestra_server" >"$d/image" ;;
      up) up "$profile" ;;
      stop)
        rm -f "$d/on"
        if [ -f "$FAKE/signal-stop" ]; then
          signal="$(cat "$FAKE/signal-stop")"; rm "$FAKE/signal-stop"; kill -s "$signal" "$PPID"
        fi ;;
      down) rm -f "$d/on" "$d/container" ;;
      ps) [ ! -f "$d/container" ] || echo c1 ;;
      exec) [ -f "$d/on" ] ;;
    esac ;;
esac
SH
fake chown <<'SH'
#!/usr/bin/env bash
# The user of the server does not exist here.
case " $* " in *" palinsestra: "*) exit ;; esac
self="$(dirname "$0")"; PATH="${PATH//$self:/}" exec chown "$@"
SH
for f in journalctl sudo; do fake "$f" <<'SH'
#!/usr/bin/env bash
[ "${0##*/}" != sudo ] || { while :; do case "$1" in -*) shift ;; *) break ;; esac; done; exec "$@"; }
SH
done

"trial_$2"
echo OK
