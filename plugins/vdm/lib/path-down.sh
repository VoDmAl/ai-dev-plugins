#!/bin/bash
# path-down.sh — is a folder of this machine's own unavailable, as opposed to empty?
#
# ~/.claude/vdm may be a link to a folder on another volume, and the volume may not be
# there yet: about 30 s after a login, or for as long as a disk is unplugged. Until vdm
# 2.110.0 every reader took that for emptiness: `check` said «no pending messages», an
# intercom session closed itself with letters in its inbox, the start line asked to
# register anew, the shared rules did not load and nothing said so
# (docs/tasks/vdm-store-unreachable).
#
# One predicate for all of them: intercom_store_down (scripts/intercom-common.sh, and
# through it lib/crystal-waits.sh), scripts/shared-rules.sh, scripts/owner-facts.sh.
#
# What it cannot see: a read that hangs in the kernel (it would hang here as well — no
# timeouts, a hook would pay for one at every prompt), and a mount point left behind as
# an ordinary empty folder, which nothing on disk tells from a new store.
#
# Shell built-ins only while the folder is there: the reminder asks at every prompt.

# vdm_path_down <folder> [existing] — prints why the folder is unavailable, and fails
# when it is not. A folder that is simply not there yet is available — a new machine,
# whose first writer makes it — unless it cannot be made: a path into a volume that is
# not mounted ends in a folder nobody but root may write. With `existing` that last case
# is no fault either: for a reader of a file few machines have, not there is not there.
vdm_path_down() {
  local p="$1" a="$1"
  while [ ! -e "$a" ] && [ ! -L "$a" ]; do
    case "$a" in
      */*) a="${a%/*}"; [ -n "$a" ] || a=/ ;;
      *)   a=. ;;
    esac
  done
  if [ ! -e "$a" ]; then
    printf '%s is a link to %s, which cannot be reached' "$a" "$(readlink "$a" 2>/dev/null)"
  elif [ ! -d "$a" ]; then
    printf '%s is not a folder' "$a"
  elif [ ! -x "$a" ] || { [ "$a" = "$p" ] && [ ! -r "$a" ]; }; then
    printf '%s cannot be read by this user' "$a"
  elif [ "$a" != "$p" ] && [ "${2:-}" != existing ] && [ ! -w "$a" ]; then
    printf '%s is not there, and nothing can be created in %s' "$p" "$a"
  else
    return 1
  fi
}
