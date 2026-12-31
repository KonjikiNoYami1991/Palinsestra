# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
# Scarica Go e definisce `build_vpn FILE`. Si include da app.sh e
# server-linux.sh, che impostano ROOT, TOOLS, GO_VERSION, PLATFORM e ARCH.

# Go compila il componente della VPN. Archivio ufficiale (quello che Go stesso
# scarica per aggiornarsi), con lo sha256 verificato su sum.golang.org. Se
# qualcosa va storto manca solo la VPN: l'installazione continua.
case "$PLATFORM-$ARCH" in
  linux-x86_64) goarch=linux-amd64 gohash=4759eb3a2fe575e774414e1d470f4ba6306dabcd41721064d788ef09836a1476 ;;
  linux-aarch64) goarch=linux-arm64 gohash=925e6c32e83fc4081e5728484cfb43feefb530e39d38ee355a9753dba7d0993e ;;
  macos-arm64) goarch=darwin-arm64 gohash=1d2284c0d7ad8581c9013f112bbcf7d5d920bb1eaaf81c504acc11f0b9d536a0 ;;
  *) goarch=darwin-amd64 gohash=a81f9857a8c0b7894dea9881dadd966e6e30289f90d607138d4e6fe35d92eb8b ;;
esac
GO_DIR="$TOOLS/go-$GO_VERSION"
# Fino al 30/12/2026 queste cartelle di lavoro avevano nomi italiani.
if [ -d "$TOOLS/go-moduli" ] && [ ! -e "$TOOLS/go-modules" ]; then run mv "$TOOLS/go-moduli" "$TOOLS/go-modules"; fi
for old in "$TOOLS/scaricamento" "$TOOLS/scaricamento-go" "$TOOLS/uscita"; do
  if [ -d "$old" ]; then run chmod -R u+w "$old"; run rm -rf "$old"; fi
done
get_go() {
  local tmp="$TOOLS/download-go" name="v0.0.1-go$GO_VERSION.$goarch"
  run rm -rf "$tmp" && run mkdir -p "$tmp" &&
    run curl -fL --retry 3 --progress-bar -o "$tmp/go.zip" \
      "https://proxy.golang.org/golang.org/toolchain/@v/$name.zip" || return 1
  if [ "$DRY" = 0 ] && [ "$(sha256 "$tmp/go.zip")" != "$gohash" ]; then
    info "Il file scaricato non è quello atteso (sha256 diverso): l'ho buttato." \
      "The downloaded file is not the expected one (different sha256): it was discarded."
    rm -rf "$tmp"
    return 1
  fi
  work "Preparo Go" "Preparing Go" unzip -q "$tmp/go.zip" -d "$tmp" || return 1
  # Questo archivio non conserva i permessi di esecuzione.
  run chmod -R u+x "$tmp/golang.org/toolchain@$name/bin" "$tmp/golang.org/toolchain@$name/pkg/tool" || return 1
  run mv "$tmp/golang.org/toolchain@$name" "$GO_DIR" && run rm -rf "$tmp"
}
if [ -x "$GO_DIR/bin/go" ]; then
  info "✓ Go già scaricato in $TOOLS" "✓ Go already downloaded in $TOOLS"
else
  info "Per la VPN integrata serve Go (circa 80 MB, usato solo per compilare)." \
    "The built-in VPN needs Go (about 80 MB, only used for building)."
  get_go || info "! Go non scaricato: la VPN integrata non ci sarà, tutto il resto sì." \
    "! Go not downloaded: the built-in VPN will be missing, everything else will work."
fi
# build_vpn FILE: compila il componente della VPN.
build_vpn() {
  if [ "$DRY" = 0 ] && [ ! -x "$GO_DIR/bin/go" ]; then
    info "! Senza Go niente VPN integrata; tutto il resto sì." \
      "! No built-in VPN without Go; everything else will work."
    return 0
  fi
  if [ "$DRY" = 1 ]; then info "Componente della VPN: $1" "VPN component: $1"; return 0; fi
  work "Compilo il componente della VPN" "Building the VPN component" go_build "$1" || {
    info "! La VPN integrata non ci sarà, tutto il resto sì." \
      "! The built-in VPN will be missing, everything else will work."
    details
  }
}
go_build() {
  (cd "$ROOT/vpn" && env GOROOT="$GO_DIR" GOTOOLCHAIN=local GOWORK=off CGO_ENABLED=0 \
    GOFLAGS="-mod=readonly -modcacherw" GOMODCACHE="$TOOLS/go-modules" GOCACHE="$TOOLS/go-cache" \
    "$GO_DIR/bin/go" build -trimpath -ldflags '-s -w' -o "$1" .)
}
