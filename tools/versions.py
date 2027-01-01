#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
"""Versions of the tools the install scripts download (Flutter, Dart, Go).

  tools/versions.py            says whether they are the latest stable ones (exits with 1 if any is
  old)
  tools/versions.py update     writes the latest, with the new sha256s, wherever they appear

In the scripts the versions stay fixed, with their fingerprint: whoever installs thus uses only
versions already tested. After "update" the checks (tools/check.sh) must therefore be run again
before publishing.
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

# For each tool: where the version in use is read and the files that name it.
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
            "docs/guide/en/install-app.md",
        ],
    ),
    "Dart": ("install/server-linux.sh", r"^DART_VERSION=(\S+)", ["install/server-linux.sh"]),
    "Go": (
        "install/app.sh",
        r"^GO_VERSION=(\S+)",
        ["install/app.sh", "install/app.ps1", "docs/guide/installare-app.md", "docs/guide/en/install-app.md"],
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
    # Only final versions: "go1.28rc1" stays out.
    found = re.findall(r"^v0\.0\.1-go(\d+\.\d+\.\d+)\.linux-amd64$", get(f"{GO}/list"), re.M)
    return max(found, key=lambda v: [int(n) for n in v.split(".")])


def flutter_hashes(old, new):
    """Pairs (old sha256, new sha256) from the official lists."""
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
    """Downloads the archive, compares it with Go's public log and computes its sha256."""
    name = f"v0.0.1-go{version}.{target}"
    with tempfile.TemporaryFile() as file:
        digest = hashlib.sha256()
        with urllib.request.urlopen(f"{GO}/{name}.zip", timeout=60) as reply:
            while chunk := reply.read(1 << 20):
                file.write(chunk)
                digest.update(chunk)
        # The log uses a fingerprint of its own ("h1"): the sha256 of the sorted list of files.
        lines = hashlib.sha256()
        with zipfile.ZipFile(file) as archive:
            for entry in sorted(archive.namelist()):
                lines.update(f"{hashlib.sha256(archive.read(entry)).hexdigest()}  {entry}\n".encode())
    expected = f"golang.org/toolchain {name} h1:{base64.b64encode(lines.digest()).decode()}"
    if expected not in get(SUMDB + name).splitlines():
        sys.exit(f"✗ {name} does not match sum.golang.org: nothing changed.")
    return digest.hexdigest()


def go_hashes(_old, new):
    script = (ROOT / "install/app.sh").read_text(encoding="utf-8")
    pairs = re.findall(r"goarch=(\S+) gohash=(\w+)", script)
    windows = (ROOT / "install/app.ps1").read_text(encoding="utf-8")
    pairs.append(("windows-amd64", re.search(r"^\$GoHash = '(\w+)'", windows, re.M).group(1)))
    for target, sha in pairs:
        yield sha, go_archive_hash(new, target)


def update(tool, old, new):
    # First everything is gathered, then it is written: a network error leaves no half-written
    # files.
    hashes = list({"Flutter": flutter_hashes, "Dart": dart_hashes, "Go": go_hashes}[tool](old, new))
    version = re.compile(rf"(?<![\d.]){re.escape(old)}(?![\d]|\.\d)")
    changed = {}
    for path in TOOLS[tool][2]:
        # Bytes and not text: app.ps1 has the BOM and the line endings must be left as they are.
        text = (ROOT / path).read_bytes().decode()
        result = version.sub(new, text)
        for before, after in hashes:
            result = result.replace(before, after)
        changed[path] = result
    missing = [b for b, a in hashes if a != b and not any(a in text for text in changed.values())]
    expected = {"Flutter": 4, "Dart": 2, "Go": 5}[tool]
    if missing or len(hashes) != expected:
        sys.exit(f"✗ {tool}: not all the sha256s were found in the scripts. Nothing changed.")
    for path, text in changed.items():
        (ROOT / path).write_bytes(text.encode())


def main():
    if sys.argv[1:] not in ([], ["update"]):
        sys.exit(__doc__)
    outdated = False
    for tool in TOOLS:
        old, new = current(tool), latest(tool)
        if old == new:
            print(f"✓ {tool} {old}: it is the latest stable")
        elif sys.argv[1:]:
            update(tool, old, new)
            print(f"✓ {tool}: {old} → {new}")
        else:
            outdated = True
            print(f"! {tool} {old}: {new} is out")
    if outdated:
        print("To update: tools/versions.py update, then tools/check.sh")
        sys.exit(1)


if __name__ == "__main__":
    main()
