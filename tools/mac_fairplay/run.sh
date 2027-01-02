#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# One minute on a Mac: does La7 play inside an app with Apple's official module? Everything stays in
# a temporary folder, deleted at the end; Palinsestra, its data and the keychain are not touched.
set -euo pipefail
it=no; case "$(defaults read -g AppleLocale 2>/dev/null || true)" in it*) it=yes;; esac
say() { if [ $it = yes ]; then echo "$2"; else echo "$1"; fi; }
T="$(mktemp -d)"; server=
trap '[ -z "$server" ] || kill "$server" 2>/dev/null || true; rm -rf "$T"' EXIT
raw="https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/${PALINSESTRA_REF:-main}"
mkdir -p "$T/tools/mac_fairplay" "$T/app/assets/drm"
for f in tools/mac_fairplay/probe.swift tools/mac_fairplay/serve.py app/assets/drm/shaka-player.js; do
  curl -fsSL "$raw/$f" -o "$T/$f"
done
say "Preparing the test…" "Preparo la prova…"
swiftc -o "$T/probe" "$T/tools/mac_fairplay/probe.swift"
# The system's Python (from Xcode) has working certificates.
/usr/bin/python3 "$T/tools/mac_fairplay/serve.py" 8799 > "$T/log" 2>&1 & server=$!
sleep 5
say "La7 should appear in a small window, without sound, for 45 seconds." \
  "La7 dovrebbe comparire in una finestrella, senza audio, per 45 secondi."
"$T/probe" http://127.0.0.1:8799/ 2>/dev/null || true
echo "---"; sw_vers; cat "$T/log"; echo "---"
