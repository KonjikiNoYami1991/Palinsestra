# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
# shellcheck shell=bash
#
# Used by the other scripts with `--update`: it is not run by itself.
# Whoever loads it has already loaded comune.sh. Compatible with macOS's bash 3.2.

# pull_source FOLDER: downloads the new version of the repository.
pull_source() {
  local dir="$1" owner home as=""
  # shellcheck disable=SC2012
  # `stat` has different options on Linux and macOS.
  owner="$(ls -ld "$dir/.git" | awk '{print $3}')"
  if [ "$(id -u)" = 0 ] && [ "$owner" != root ]; then
    # With sudo: git uses the user and the settings of the folder's owner.
    as="$owner"
    home="$(eval "printf '%s' ~$owner")"
  fi
  if [ "$DRY" = 1 ]; then info "\$ git -C $dir pull --ff-only"; return 0; fi
  work "Cerco le novità" "Looking for news" as_owner "$as" "${home:-}" git -C "$dir" fetch --quiet || return 1
  if ! as_owner "$as" "${home:-}" git -C "$dir" merge-base --is-ancestor HEAD '@{upstream}' &&
    ! as_owner "$as" "${home:-}" git -C "$dir" merge-base --is-ancestor '@{upstream}' HEAD; then
    # The published history was rewritten: realign to it, setting the previous point aside. `--keep`
    # stops if there are conflicting modified files.
    info "La cronologia del progetto è cambiata: mi riallineo (il punto di prima resta nel ramo before-*)" \
      "The project history has changed: realigning (the previous point stays in the before-* branch)"
    as_owner "$as" "${home:-}" git -C "$dir" branch "before-$(date +%Y%m%d-%H%M%S)" || return 1
    # Without this, identical files with a changed date look modified and `--keep` stops.
    as_owner "$as" "${home:-}" git -C "$dir" update-index -q --refresh >/dev/null || true
    work "Mi riallineo" "Realigning" as_owner "$as" "${home:-}" git -C "$dir" reset --quiet --keep '@{upstream}'
    return
  fi
  work "Scarico le modifiche" "Downloading the changes" as_owner "$as" "${home:-}" git -C "$dir" pull --quiet --ff-only
}

# as_owner USER HOME COMMAND...: with an empty USER it runs it as is.
as_owner() {
  local user="$1" home="$2"
  shift 2
  if [ -z "$user" ]; then "$@"
  elif command -v sudo >/dev/null 2>&1; then sudo -u "$user" env HOME="$home" "$@"
  else runuser -u "$user" -- env HOME="$home" "$@"; fi
}
