#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
"""Versioni degli strumenti che gli script d'installazione scaricano (Flutter, Dart, Go).

  tools/versions.py            dice se sono le ultime stabili (esce con 1 se qualcuna è vecchia)
  tools/versions.py aggiorna   scrive le ultime, con gli sha256 nuovi, ovunque compaiano

Negli script le versioni restano fisse, con la loro impronta: chi installa usa così solo versioni già
provate. Dopo "aggiorna" vanno quindi rifatti i controlli (tools/check.sh) prima di pubblicare.
"""

import base64
import hashlib
import json
import re
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FLUTTER = "https://storage.googleapis.com/flutter_infra_release/releases"
DART = "https://storage.googleapis.com/dart-archive/channels/stable/release"
GO = "https://proxy.golang.org/golang.org/toolchain/@v"
SUMDB = "https://sum.golang.org/lookup/golang.org/toolchain@"

# Per ogni strumento: dove si legge la versione in uso e i file che la nominano.
TOOLS = {
    "Flutter": (
        "install/app.sh",
        r"^FLUTTER_VERSION=(\S+)",
        [
            "install/app.sh",
            "install/app.ps1",
            "tools/bootstrap.sh",
            ".github/workflows/app.yml",
            "docs/MASTER.md",
            "docs/guide/installare-app.md",
        ],
    ),
    "Dart": ("install/server-linux.sh", r"^DART_VERSION=(\S+)", ["install/server-linux.sh"]),
    "Go": (
        "install/app.sh",
        r"^GO_VERSION=(\S+)",
        ["install/app.sh", "install/app.ps1", "docs/guide/installare-app.md"],
    ),
}


def get(url):
    with urllib.request.urlopen(url, timeout=60) as reply:
        return reply.read().decode()


def current(tool):
    path, pattern, _ = TOOLS[tool]
    return re.search(pattern, (ROOT / path).read_text(encoding="utf-8"), re.M).group(1)


def latest(tool):
    if tool == "Flutter":
        data = json.loads(get(f"{FLUTTER}/releases_linux.json"))
        stable = data["current_release"]["stable"]
        return next(r["version"] for r in data["releases"] if r["hash"] == stable and r["channel"] == "stable")
    if tool == "Dart":
        return json.loads(get(f"{DART}/latest/VERSION"))["version"]
    # Solo le versioni finali: "go1.28rc1" resta fuori.
    found = re.findall(r"^v0\.0\.1-go(\d+\.\d+\.\d+)\.linux-amd64$", get(f"{GO}/list"), re.M)
    return max(found, key=lambda v: [int(n) for n in v.split(".")])


def flutter_hashes(old, new):
    """Coppie (sha256 vecchio, sha256 nuovo) dagli elenchi ufficiali."""
    for system in "linux", "macos", "windows":
        by_file = {
            (r["version"], Path(r["archive"]).name.replace(r["version"], "*")): r["sha256"]
            for r in json.loads(get(f"{FLUTTER}/releases_{system}.json"))["releases"]
            if r["channel"] == "stable"
        }
        for (version, name), sha in by_file.items():
            if version == old and (new, name) in by_file:
                yield sha, by_file[new, name]


def dart_hashes(old, new):
    for arch in "x64", "arm64":
        yield tuple(
            get(f"{DART}/{v}/sdk/dartsdk-linux-{arch}-release.zip.sha256sum").split()[0] for v in (old, new)
        )


def go_archive_hash(version, target):
    """Scarica l'archivio, lo confronta col registro pubblico di Go e ne calcola lo sha256."""
    name = f"v0.0.1-go{version}.{target}"
    with tempfile.TemporaryFile() as file:
        digest = hashlib.sha256()
        with urllib.request.urlopen(f"{GO}/{name}.zip", timeout=60) as reply:
            while chunk := reply.read(1 << 20):
                file.write(chunk)
                digest.update(chunk)
        # Il registro usa un'impronta sua ("h1"): lo sha256 dell'elenco ordinato dei file.
        lines = hashlib.sha256()
        with zipfile.ZipFile(file) as archive:
            for entry in sorted(archive.namelist()):
                lines.update(f"{hashlib.sha256(archive.read(entry)).hexdigest()}  {entry}\n".encode())
    expected = f"golang.org/toolchain {name} h1:{base64.b64encode(lines.digest()).decode()}"
    if expected not in get(SUMDB + name).splitlines():
        sys.exit(f"✗ {name} non corrisponde a sum.golang.org: non cambio nulla.")
    return digest.hexdigest()


def go_hashes(_old, new):
    script = (ROOT / "install/app.sh").read_text(encoding="utf-8")
    pairs = re.findall(r"goarch=(\S+) gohash=(\w+)", script)
    windows = (ROOT / "install/app.ps1").read_text(encoding="utf-8")
    pairs.append(("windows-amd64", re.search(r"^\$GoHash = '(\w+)'", windows, re.M).group(1)))
    for target, sha in pairs:
        yield sha, go_archive_hash(new, target)


def update(tool, old, new):
    # Prima si raccoglie tutto, poi si scrive: un errore di rete non lascia file a metà.
    hashes = list({"Flutter": flutter_hashes, "Dart": dart_hashes, "Go": go_hashes}[tool](old, new))
    version = re.compile(rf"(?<![\d.]){re.escape(old)}(?![\d]|\.\d)")
    changed = {}
    for path in TOOLS[tool][2]:
        # Byte e non testo: app.ps1 ha il BOM e i fine riga vanno lasciati come sono.
        text = (ROOT / path).read_bytes().decode()
        result = version.sub(new, text)
        for before, after in hashes:
            result = result.replace(before, after)
        changed[path] = result
    missing = [b for b, a in hashes if a != b and not any(a in text for text in changed.values())]
    expected = {"Flutter": 4, "Dart": 2, "Go": 5}[tool]
    if missing or len(hashes) != expected:
        sys.exit(f"✗ {tool}: non trovo tutti gli sha256 negli script. Non cambio nulla.")
    for path, text in changed.items():
        (ROOT / path).write_bytes(text.encode())


def main():
    if sys.argv[1:] not in ([], ["aggiorna"]):
        sys.exit(__doc__)
    outdated = False
    for tool in TOOLS:
        old, new = current(tool), latest(tool)
        if old == new:
            print(f"✓ {tool} {old}: è l'ultima stabile")
        elif sys.argv[1:]:
            update(tool, old, new)
            print(f"✓ {tool}: {old} → {new}")
        else:
            outdated = True
            print(f"! {tool} {old}: è uscita la {new}")
    if outdated:
        print("Per aggiornare: tools/versions.py aggiorna, poi tools/check.sh")
        sys.exit(1)


if __name__ == "__main__":
    main()
