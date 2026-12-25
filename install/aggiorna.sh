# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
# shellcheck shell=bash
#
# Usato dagli altri script con `--aggiorna`: non si lancia da solo.
# Chi lo carica definisce DRY (1 = solo prova). Compatibile con la bash 3.2 di macOS.

# pull_source CARTELLA: scarica la versione nuova del repository privato.
# L'accesso è quello del programma di GitHub (gh), se c'è, altrimenti quello
# già impostato in git: nessun token finisce nei comandi o nei file.
pull_source() {
  local dir="$1" owner home as=""
  # shellcheck disable=SC2012
  # `stat` ha opzioni diverse su Linux e macOS.
  owner="$(ls -ld "$dir/.git" | awk '{print $3}')"
  if [ "$(id -u)" = 0 ] && [ "$owner" != root ]; then
    # Con sudo: git e l'accesso a GitHub sono quelli del proprietario della cartella.
    as="$owner"
    home="$(eval "printf '%s' ~$owner")"
  fi
  set -- git -C "$dir"
  if as_owner "$as" "${home:-}" gh auth status --hostname github.com >/dev/null 2>&1; then
    set -- "$@" -c credential.https://github.com.helper= \
      -c 'credential.https://github.com.helper=!gh auth git-credential'
  fi
  echo "  \$ git -C $dir pull --ff-only"
  [ "$DRY" = 1 ] || as_owner "$as" "${home:-}" "$@" pull --ff-only
}

# as_owner UTENTE HOME COMANDO...: con UTENTE vuoto lo esegue così com'è.
as_owner() {
  local user="$1" home="$2"
  shift 2
  if [ -z "$user" ]; then "$@"
  elif command -v sudo >/dev/null 2>&1; then sudo -u "$user" env HOME="$home" "$@"
  else runuser -u "$user" -- env HOME="$home" "$@"; fi
}
