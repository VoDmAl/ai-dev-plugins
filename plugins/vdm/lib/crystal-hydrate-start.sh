#!/bin/bash
# crystal-hydrate-start.sh — where to start on a crystal, read from the crystal itself.
# Sourced by crystal-hydrate.sh after crystal-path.sh; vdm only.
#
# Its block «С чего браться» is read by crystal-entry.sh, which vdm-git carries too. The
# block is optional, so no old crystal owes it. Without it the first open item of
# `## Next actions` that waits for no event stands in, then any other such item: the
# cards of `## Sidetracks` stand higher in the file, and a checkbox there is not the
# step.
#
# @see docs/tasks/crystal-entry-point/workitem.md — DL #4–#7

# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/crystal-entry.sh"

# Between the two programs it is run with, and in their process: `told` is of the one
# before it, `fence` and `flush` of the one behind.
_VDM_START_AWK='
  FNR == 1 { front = ($0 ~ /^---[ \t\r]*$/) }
  FNR > 1 && front {
    if ($0 ~ /^---[ \t\r]*$/) front = 0
    else if ($0 ~ /^last-updated:/ && match($0, /[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) told("U", substr($0, RSTART, RLENGTH))
  }
  FNR > 1 && !fence && /^##[ \t]/ { flush(); told("N", ($0 ~ /^##[ \t]+Next actions/) ? 1 : 0) }
'

# crystal_start_batch — workitem paths on stdin. The lines of _unchecked_lines_batch,
# and among them, a line each:
#   \002<path>\tU\t<last-updated>
#   \002<path>\tN\t<1 when the items below stand under Next actions, else 0>
#   \002<path>\tB\t<the first step of its block>
# One awk for the whole list, the one that read the items before; paths go to it as
# _unchecked_lines_batch says.
crystal_start_batch() {
  local f
  local args=()
  while IFS= read -r f; do
    [ -n "$f" ] && [ -f "$f" ] && [ -r "$f" ] || continue
    case "$f" in /*) args+=("$f") ;; *) args+=("./$f") ;; esac
  done
  [ "${#args[@]}" -gt 0 ] || return 0
  awk -v keyed=1 "$_VDM_ENTRY_AWK$_VDM_START_AWK$_VDM_UNCHECKED_AWK" "${args[@]}" 2>/dev/null
}
