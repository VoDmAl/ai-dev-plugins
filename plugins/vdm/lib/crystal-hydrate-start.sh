#!/bin/bash
# crystal-hydrate-start.sh — where to start on a crystal, read from the crystal itself.
# Sourced by crystal-hydrate.sh after crystal-path.sh; vdm only.
#
# The block, in one form (templates/workitem-template.md), in `## Текущая модель`:
#
#   **С чего браться (YYYY-MM-DD):**
#
#   1. the first step
#   2. …
#
# It is optional, so no old crystal owes it. Without it the first open item of
# `## Next actions` that waits for no event stands in, then any other such item: the
# cards of `## Sidetracks` stand higher in the file, and a checkbox there is not the
# step. The words in a fence, a quote, a comment or another section are no block, nor
# is one left as the template has it, `{{…}}`.
#
# @see docs/tasks/crystal-entry-point/workitem.md — DL #4–#7

# Runs in front of _VDM_UNCHECKED_AWK, in the same process: `fence` is its state, as it
# stood before this line. What it finds goes out on lines that start with \002, which no
# line of the program behind it does, for that one starts with a path.
_VDM_START_AWK='
  function told(kind, text) { gsub(/[\t\037]/, " ", text); print "\002" cur "\t" kind "\t" text }
  function step_end() { if (step != "" && step !~ /[{][{]/) told("B", step); step = ""; block = 0 }
  FNR == 1 { if (block) step_end(); model = 0; comment = 0; front = ($0 ~ /^---[ \t\r]*$/) }
  FNR > 1 && front {
    if ($0 ~ /^---[ \t\r]*$/) front = 0
    else if ($0 ~ /^last-updated:/ && match($0, /[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) told("U", substr($0, RSTART, RLENGTH))
  }
  FNR > 1 && !fence && /^##[ \t]/ {
    if (block) step_end()
    flush(); model = ($0 ~ /^##[ \t]+Текущая модель/)
    told("N", ($0 ~ /^##[ \t]+Next actions/) ? 1 : 0)
  }
  model && !fence {
    line = $0; sub(/\r$/, "", line)
    if (!comment && line ~ /^\*\*С чего браться \([0-9][0-9.-]*\):\*\*[ \t]*$/) { step = ""; block = 1 }
    else if (block) {
      if (line ~ /^[ \t]*$/) { if (step != "") step_end() }
      else if (step == "" && match(line, /^ ? ? ?[0-9]+[.)][ \t]+/)) step = substr(line, RLENGTH + 1)
      else if (step != "" && line ~ /^[ \t]/ && line !~ /^[ \t]*([0-9]+[.)]|[-*])[ \t]/) { sub(/^[ \t]+/, "", line); step = step " " line }
      else step_end()
    }
    if (index(line, "<!--")) comment = 1
    if (index(line, "-->")) comment = 0
  }
  END { if (block) step_end() }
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
  awk -v keyed=1 "$_VDM_START_AWK$_VDM_UNCHECKED_AWK" "${args[@]}" 2>/dev/null
}
