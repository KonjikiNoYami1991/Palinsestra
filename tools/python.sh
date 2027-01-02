#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The Python of the ready-made packages for computers, with what the WorldLiveTV add-on needs, next to the component:
#
#   tools/python.sh <linux|windows|macos> FOLDER     (FOLDER: the package's `sidecar`)
#
# Creates FOLDER/python and FOLDER/wltv_resolver. To be run on the system it prepares for (on Windows from Git Bash).
# The archives are python-build-standalone's and PyPI's, with the hashes in third_party/deps.tsv. The add-on is not
# included: the component downloads it from its authors. Compatible with macOS's bash 3.2.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TP="$ROOT/third_party"
plat="${1:-}"
case "$plat" in linux | windows | macos) ;; *) echo "use: tools/python.sh <linux|windows|macos> FOLDER" >&2; exit 64 ;; esac
[ -n "${2:-}" ] || { echo "the folder is missing" >&2; exit 64; }
mkdir -p "$2"
out="$(cd "$2" && pwd)"
py="$out/python"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$ROOT/tools/deps.sh" fetch python >&2
"$ROOT/tools/deps.sh" fetch "python-$plat" >&2
files() { awk -F '\t' -v p="$1" '$1 == p { print $2 }' "$TP/deps.tsv"; }

# What a program without a terminal or windows never uses. Without _decimal and _uuid Python uses its own versions, and
# three libraries fewer are included (as in tv/webos/python.js).
lean() { # lean LIBRARY MODULES
  (cd "$1" && rm -rf test tkinter idlelib turtledemo turtle.py lib2to3 pydoc_data ensurepip site-packages config-3.*)
  (cd "$2" && rm -rf _test* _xx* xx* _tkinter* _dbm* _gdbm* _curses* readline* _crypt* _decimal* _uuid* _lsprof* \
    nis* ossaudiodev* spwd* _msi* _ctypes_test* winsound* tcl86t.dll tk86t.dll)
  find "$1" -name __pycache__ -prune -exec rm -rf {} +
}

rm -rf "$py" "$out/wltv_resolver"
n=0
for archive in $(files "python-$plat"); do
  n=$((n + 1))
  mkdir -p "$tmp/$n"
  tar -xzf "$TP/$archive" -C "$tmp/$n"
  from="$tmp/$n/python"
  if [ "$plat" = windows ]; then
    lean "$from/Lib" "$from/DLLs"
  else
    lean "$from/lib/python3.12" "$from/lib/python3.12/lib-dynload"
  fi
done

if [ "$plat" = windows ]; then
  # Without Microsoft's vcruntime140*.dll: the app needs the system's too.
  mkdir -p "$py"
  cp "$tmp/1/python/python.exe" "$tmp/1/python/python3.dll" "$tmp/1/python/python312.dll" "$py/"
  cp -R "$tmp/1/python/Lib" "$tmp/1/python/DLLs" "$py/"
  exe="$py/python.exe" lib="$py/Lib"
else
  mkdir -p "$py/bin" "$py/lib"
  cp "$tmp/1/python/bin/python3.12" "$py/bin/python3"
  cp -R "$tmp/1/python/lib/python3.12" "$py/lib/"
  exe="$py/bin/python3" lib="$py/lib/python3.12"
  if [ "$plat" = macos ]; then
    # Apple chips and Intel in one: the two archives hold the same files.
    lipo -create -output "$exe" "$tmp/1/python/bin/python3.12" "$tmp/2/python/bin/python3.12"
    for one in "$lib"/lib-dynload/*.so; do
      lipo -create -output "$one" "$tmp/1/python/lib/python3.12/lib-dynload/${one##*/}" \
        "$tmp/2/python/lib/python3.12/lib-dynload/${one##*/}"
      codesign --force --sign - "$one"
    done
    codesign --force --sign - "$exe"
  fi
fi

mkdir -p "$lib/site-packages" "$out/wltv_resolver"
# With Python itself: Git Bash has no unzip.
for wheel in $(files python); do "$exe" -I -B -m zipfile -e "$TP/$wheel" "$lib/site-packages"; done
cp -R "$ROOT/sidecar/wltv_resolver/wltv_resolver" "$out/wltv_resolver/"
find "$out/wltv_resolver" -name __pycache__ -prune -exec rm -rf {} +
rm -f "$out/wltv_resolver/wltv_resolver/android.py"

# Already compiled: it starts sooner, and Python never writes inside the app (on macOS that would spoil its signature).
(cd "$out" && "$exe" -I -B -m compileall -q -f --invalidation-mode unchecked-hash \
  "python${lib#"$py"}" wltv_resolver >&2)
"$exe" -I -B -c 'import requests, ssl, sqlite3, ctypes, lzma, bz2, sys; print("OK: Python", sys.version.split()[0], "with requests", requests.__version__)' ||
  { echo "the Python just prepared does not work" >&2; exit 1; }
