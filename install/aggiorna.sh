# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
# shellcheck shell=bash
#
# Usato dagli altri script con `--update`: non si lancia da solo.
# Chi lo carica ha già caricato comune.sh. Compatibile con la bash 3.2 di macOS.

# pull_source CARTELLA: scarica la versione nuova del repository.
pull_source() {
  local dir="$1" owner home as=""
  # shellcheck disable=SC2012
  # `stat` ha opzioni diverse su Linux e macOS.
  owner="$(ls -ld "$dir/.git" | awk '{print $3}')"
  if [ "$(id -u)" = 0 ] && [ "$owner" != root ]; then
    # Con sudo: git usa l'utente e le impostazioni del proprietario della cartella.
    as="$owner"
    home="$(eval "printf '%s' ~$owner")"
  fi
  info "\$ git -C $dir pull --ff-only"
  [ "$DRY" = 1 ] || as_owner "$as" "${home:-}" git -C "$dir" pull --ff-only
}

# as_owner UTENTE HOME COMANDO...: con UTENTE vuoto lo esegue così com'è.
as_owner() {
  local user="$1" home="$2"
  shift 2
  if [ -z "$user" ]; then "$@"
  elif command -v sudo >/dev/null 2>&1; then sudo -u "$user" env HOME="$home" "$@"
  else runuser -u "$user" -- env HOME="$home" "$@"; fi
}
