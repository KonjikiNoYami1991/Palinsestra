#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The ready-made server of the releases: compiled program, install scripts, WorldLiveTV component and the files for
# Docker. install/server.sh downloads it.
#
#   tools/server_package.sh [FOLDER]     writes palinsestra-server-linux-<x64|arm64>.tar.gz in FOLDER (dist)
#
# It needs Dart, Go, clang, lld, llvm and python3, and prepares the package for the processor it runs on. The program
# asks for a system at least as recent as the one it is built on: the releases use Ubuntu 22.04 (workflow `server`).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "${1:-$ROOT/dist}"
dist="$(cd "${1:-$ROOT/dist}" && pwd)"
case "$(uname -m)" in x86_64) arch=x64 ;; aarch64) arch=arm64 ;; *) echo "processor not supported" >&2; exit 1 ;; esac
# The same versions as the script that builds.
for tool in dart go; do
  want="$(sed -n "s/^${tool^^}_VERSION=\([0-9.]*\).*/\1/p" "$ROOT/install/server-linux.sh")"
  have="$(if [ "$tool" = go ]; then go version; else dart --version; fi | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  [ "$want" = "$have" ] || { echo "$tool $want is needed, here there is $have" >&2; exit 1; }
done
version="$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' "$ROOT/server/pubspec.yaml")"
commit="$(git -C "$ROOT" rev-parse HEAD)"
date="$(git -C "$ROOT" log -1 --format=%cI)"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
out="$work/palinsestra-server"
mkdir -p "$out/server" "$out/sidecar/wltv_resolver"
(cd "$ROOT/server" && dart pub get --enforce-lockfile && dart build cli -o "$work/build") >&2
mv "$work/build/bundle" "$out/bundle"
(cd "$ROOT/vpn" && CGO_ENABLED=0 GOFLAGS=-mod=readonly go build -trimpath -ldflags '-s -w' -o "$out/bundle/bin/palinsestra-vpn" .) >&2

cp "$ROOT/LICENSE" "$out/"
cp "$ROOT/LICENSE" "$out/bundle/"
cp "$ROOT/third_party/mpegts/LICENSE" "$out/bundle/LICENSE.mpegts"
cp "$ROOT/third_party/hls/LICENSE" "$out/bundle/LICENSE.hls"
cp "$ROOT/app/assets/licenses/shaka-player.LICENSE.txt" "$out/bundle/LICENSE.shaka-player"
# The licences of what is compiled inside the two programs, read from the packages that really end up there.
(cd "$ROOT/server" && dart pub deps --json) >"$work/dart.json"
(cd "$ROOT/vpn" && go list -deps -f '{{with .Module}}{{if not .Main}}{{.Path}}	{{.Version}}	{{.Dir}}{{end}}{{end}}' . | sort -u) >"$work/go.tsv"
python3 - "$work" "$ROOT" "$(dirname "$(dirname "$(readlink -f "$(command -v dart)")")")" "$(go env GOROOT)" >"$out/bundle/THIRD_PARTY_NOTICES.txt" <<'PY'
import json, pathlib, sys, urllib.parse
work, root, dart, go = map(pathlib.Path, sys.argv[1:])
def texts(folder):
    found = sorted(p for p in folder.iterdir() if p.is_file() and p.name.upper().split('.')[0].split('-')[0] in ('LICENSE', 'LICENCE', 'COPYING', 'NOTICE', 'PATENTS'))
    return '\n\n'.join(p.read_text('utf-8', 'replace').strip() for p in found)
parts = [('Dart runtime', texts(dart)), ('Go runtime', texts(go)), ('SQLite', (root / 'app/assets/licenses/sqlite.NOTICE.txt').read_text('utf-8').strip())]
config = root / 'server/.dart_tool/package_config.json'
where = {p['name']: p['rootUri'] for p in json.loads(config.read_text())['packages']}
packages = {p['name']: p for p in json.loads((work / 'dart.json').read_text())['packages']}
main = next(p for p in packages.values() if p['source'] == 'root')
used, todo = set(), [n for n in main['dependencies'] if n not in main.get('devDependencies', [])]
while todo:
    if (n := todo.pop()) not in used:
        used.add(n)
        todo += packages[n]['dependencies']
for p in (packages[n] for n in sorted(used)):
    if p['source'] in ('root', 'path', 'sdk'): continue
    parts.append((f"{p['name']} {p['version']}", texts(pathlib.Path(urllib.parse.unquote(urllib.parse.urlparse(where[p['name']]).path)))))
for line in (work / 'go.tsv').read_text().splitlines():
    if line.strip():
        path, version, folder = line.split('\t')
        parts.append((f'{path} {version}', texts(pathlib.Path(folder))))
missing = [name for name, text in parts if not text]
if missing: sys.exit(f'licence not found: {", ".join(missing)}')
print('Palinsestra Server is free software, GPL-3.0-or-later: see LICENSE.\nSource: https://github.com/KonjikiNoYami1991/Palinsestra\n\nIt contains these components, with their licences.')
for name, text in parts: print(f'\n{"=" * 80}\n{name}\n{"=" * 80}\n\n{text}')
PY

mkdir "$out/install"
for f in comune.sh aggiorna.sh wizard.sh server.sh server-linux.sh server-docker.sh; do cp -p "$ROOT/install/$f" "$out/install/"; done
for f in palinsestra.service palinsestra-wltv.service docker-compose.yml .env.example; do cp "$ROOT/server/$f" "$out/server/"; done
cp "$ROOT/server/Dockerfile.package" "$out/server/Dockerfile"
# Never in the image: data, recordings and credentials, which are in server/.
printf '*\n!bundle\n!docker.json\n' >"$out/server/Dockerfile.dockerignore"
cp -R "$ROOT/sidecar/wltv_resolver/Dockerfile" "$ROOT/sidecar/wltv_resolver/wltv_resolver" "$out/sidecar/wltv_resolver/"
find "$out/sidecar" -name __pycache__ -prune -exec rm -rf {} +
printf '{"version": "%s", "commit": "%s", "date": "%s"}\n' "$version" "$commit" "$date" >"$out/release.json"
# What the image says of itself when it comes from a compose file of one's own (command page), without the script.
printf '{"version": "%s", "commit": "%s", "date": "%s", "kind": "docker", "command": "docker compose build --pull && docker compose up -d"}\n' \
  "$version" "$commit" "$date" >"$out/docker.json"
chmod -R u=rwX,go=rX "$out"
name="palinsestra-server-linux-$arch.tar.gz"
# No folder on top: the compose file of the command page takes `bundle` and `sidecar` out of it.
tar -C "$out" --sort=name --mtime="$date" --owner=0 --group=0 --numeric-owner \
  -czf "$dist/$name" $(ls "$out")
echo "OK: $dist/$name ($(du -h "$dist/$name" | cut -f1))"
