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
  set_builds_aside "$as" "${home:-}" "$dir" || return 1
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

# set_builds_aside USER HOME FOLDER: building the app makes Xcode and Flutter rewrite some project files. When the
# new version changes them too git would stop: they go to the stash, where they can still be found. Any other
# modified file is left alone.
set_builds_aside() {
  local as="$1" home="$2" dir="$3" file incoming
  local files=()
  incoming="$(as_owner "$as" "$home" git -C "$dir" diff --name-only HEAD '@{upstream}')" || return 1
  while IFS= read -r file; do
    [ -n "$file" ] && grep -Fxq -- "$file" <<<"$incoming" && files+=("$file")
  done < <(as_owner "$as" "$home" git -C "$dir" diff --name-only HEAD -- \
    app/macos app/ios app/linux app/windows app/android app/pubspec.lock)
  [ "${#files[@]}" -gt 0 ] || return 0
  info "Metto da parte i file cambiati dalla compilazione (si ritrovano con: git stash list)" \
    "Setting aside the files changed by the build (find them with: git stash list)"
  as_owner "$as" "$home" git -C "$dir" stash push --quiet -m "palinsestra update" -- "${files[@]}"
}

# as_owner USER HOME COMMAND...: with an empty USER it runs it as is.
as_owner() {
  local user="$1" home="$2"
  shift 2
  if [ -z "$user" ]; then "$@"
  elif command -v sudo >/dev/null 2>&1; then sudo -u "$user" env HOME="$home" "$@"
  else runuser -u "$user" -- env HOME="$home" "$@"; fi
}
