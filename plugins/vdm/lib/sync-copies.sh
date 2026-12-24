#!/bin/bash
# sync-copies.sh — the conflict copies Syncthing leaves beside files.
#
# MIRRORED FILE: every plugins/*/lib/sync-copies.sh is byte-identical, modulo this
# path; the other one is plugins/vdm-git/lib/sync-copies.sh (scripts/check-lib-sync.sh).
#
# Two machines change one file; one version stays, the other is laid beside it, and
# nobody is told. The name is Syncthing's own, lib/model/folder_sendrecv.go,
# conflictName (read 2026-12-24): the file's name up to its last dot — a leading one
# included — then `.sync-conflict-<date>-<time>-<device>`, then the rest:
#   workitem.md → workitem.sync-conflict-20261103-143329-N223K43.md
#   Makefile    → Makefile.sync-conflict-…        a.tar.gz → a.tar.sync-conflict-….gz
#   .gitignore  → .sync-conflict-….gitignore
# <device> is empty where Syncthing does not know who wrote last.
#
# @see docs/tasks/git-guard-worktree-sync-conflict/workitem.md — DL #3
# @see tests/sync-copies.test.sh

_SYNC_COPY_RE='^(.*)\.sync-conflict-[0-9]{8}-[0-9]{6}(-[0-9A-Z]*)?(\.[^.]*)?$'

# sync_copies_in <dir> — sets SYNC_COPIES to the names of the copies in <dir> and
# SYNC_OF, in the same order, to the name of the file each is a copy of. Two globs and
# no process: hooks ask it at every edit.
SYNC_COPIES=() SYNC_OF=()
sync_copies_in() {
  local f n
  SYNC_COPIES=() SYNC_OF=()
  for f in "$1"/*.sync-conflict-* "$1"/.*sync-conflict-*; do
    { [ -e "$f" ] || [ -L "$f" ]; } || continue
    n=${f##*/}
    [[ $n =~ $_SYNC_COPY_RE ]] || continue
    SYNC_COPIES+=("$n"); SYNC_OF+=("${BASH_REMATCH[1]}${BASH_REMATCH[3]}")
  done
  return 0
}

# sync_copy_is_of <dir> <original> <name> — the copy's original is that file: by its
# name, or by being the same file on disk, since macOS lets the sync tool write a name
# decomposed that git keeps composed. Not through a link: a link beside the file it
# points to is another file.
sync_copy_is_of() {
  [ "$2" = "$3" ] && return 0
  [ ! -L "$1/$2" ] && [ ! -L "$1/$3" ] && [ "$1/$2" -ef "$1/$3" ]
}

# sync_copies_of <file> — prints the names of its copies, one a line.
sync_copies_of() {
  local d="${1%/*}" i
  case "$1" in */*) ;; *) d=. ;; esac
  sync_copies_in "$d"
  for i in ${SYNC_COPIES[@]+"${!SYNC_COPIES[@]}"}; do
    sync_copy_is_of "$d" "${SYNC_OF[$i]}" "${1##*/}" && printf '%s\n' "${SYNC_COPIES[$i]}"
  done
  return 0
}
