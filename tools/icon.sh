#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
# Disegna l'icona dell'app (un palinsesto a righe con il tasto play) in tutte le
# misure richieste dai sistemi. Serve ImageMagick; i file prodotti stanno nel repository.
set -euo pipefail
cd "$(dirname "$0")/../app"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

bars="fill #86d6c0 roundrectangle 172,236 540,356 40,40 fill #3f8f7c roundrectangle 580,236 852,356 40,40
fill #3f8f7c roundrectangle 172,452 372,572 40,40 fill #86d6c0 roundrectangle 412,452 852,572 40,40
fill #86d6c0 roundrectangle 172,668 468,788 40,40 fill #3f8f7c roundrectangle 508,668 852,788 40,40"
play="fill #0f1d1a circle 512,512 512,268 fill #ffffff stroke #ffffff stroke-width 28 stroke-linejoin round polygon 446,398 446,626 640,512"
# Quadrata piena (iOS vuole gli angoli vivi, senza trasparenza) e arrotondata.
convert -size 1024x1024 xc:'#0f1d1a' -draw "$bars" -draw "$play" -alpha off "$tmp/full.png"
convert "$tmp/full.png" \( -size 1024x1024 xc:black -fill white -draw 'roundrectangle 0,0 1023,1023 200,200' \) \
  -alpha off -compose CopyOpacity -composite "$tmp/round.png"

png() { convert "$1" -resize "$2x$2" -strip "$3"; }
for s in 16 32 64 128 256 512 1024; do
  png "$tmp/round.png" $s "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$s.png"
done
for f in ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png; do
  png "$tmp/full.png" "$(identify -format %w "$f")" "$f"
done
for d in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  png "$tmp/round.png" "${d#*:}" "android/app/src/main/res/mipmap-${d%:*}/ic_launcher.png"
done
convert "$tmp/round.png" -define icon:auto-resize=256,128,64,48,32,16 windows/runner/resources/app_icon.ico
png "$tmp/round.png" 256 linux/palinsestra.png
# Schermata delle app di Android TV: 320x180, con il nome.
mkdir -p android/app/src/main/res/drawable-xhdpi
convert -size 320x180 xc:'#0f1d1a' \( "$tmp/round.png" -resize 84x84 \) -geometry +18+48 -composite \
  -font DejaVu-Sans-Bold -pointsize 28 -fill white -gravity West -annotate +112+0 'Palinsestra' \
  -strip android/app/src/main/res/drawable-xhdpi/tv_banner.png
