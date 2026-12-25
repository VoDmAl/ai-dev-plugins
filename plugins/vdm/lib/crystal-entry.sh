#!/bin/bash
# crystal-entry.sh — the block «С чего браться» of a crystal, read in one place.
#
# MIRRORED FILE — must stay byte-identical with plugins/vdm-git/lib/crystal-entry.sh.
# Drift is caught by scripts/check-lib-sync.sh in .githooks/pre-commit. Two readers need
# one answer to "is this the block": the session start of vdm, which prints its first
# step, and the commit helper of vdm-git, which says that it was left untouched. A
# plugin cannot read another one's files.
#
# The block, in one form (templates/workitem-template.md), in `## Текущая модель`:
#
#   **С чего браться (YYYY-MM-DD):**
#
#   1. the first step
#   2. …
#
# The words in a fence, a quote, a comment or another section are no block, nor is one
# left as the template has it, `{{…}}`.
# After the date the brackets may say more, «(2026-01-10, by decision #2)»: agents write
# it so — 6 of 10 rewrites in an eval — and the stricter reading took such a block for none.
#
# @see docs/tasks/crystal-entry-point/workitem.md — DL #4, #5, #9

# Runs in front of _VDM_UNCHECKED_AWK (crystal-path.sh), in the same process: `fence` and
# `cur` are its state, as they stood before this line. What it finds goes out on lines
# that start with \002, which no line of the program behind it does, for that one starts
# with a path:
#   \002<path>\tB\t<the first step>
# and with -v whole=1, for a reader that compares two versions of the block,
#   \002<path>\tT\t<the line with the date>
#   \002<path>\tS\t<a step>            each of them, the first included
_VDM_ENTRY_AWK='
  function told(kind, text) { gsub(/[\t\037]/, " ", text); print "\002" cur "\t" kind "\t" text }
  function step_end() {
    if (step != "") {
      if (++steps == 1 && step !~ /[{][{]/) told("B", step)
      if (whole) told("S", step)
    }
    step = ""
    if (!whole) block = 0
  }
  function entry_end() { if (block) step_end(); block = 0 }
  FNR == 1 { entry_end(); model = 0; comment = 0 }
  FNR > 1 && !fence && /^##[ \t]/ { entry_end(); model = ($0 ~ /^##[ \t]+Текущая модель/) }
  model && !fence {
    line = $0; sub(/\r$/, "", line)
    if (!comment && line ~ /^\*\*С чего браться \([0-9][^()]*\):\*\*[ \t]*$/) { entry_end(); steps = 0; block = 1; if (whole) told("T", line) }
    else if (block) {
      if (line ~ /^[ \t]*$/) { if (step != "") step_end() }
      else if ((whole || step == "") && match(line, /^ ? ? ?[0-9]+[.)][ \t]+/)) {
        rest = substr(line, RLENGTH + 1)
        if (step != "") step_end()
        step = rest
      }
      else if (step != "" && line ~ /^[ \t]/ && line !~ /^[ \t]*([0-9]+[.)]|[-*])[ \t]/) { sub(/^[ \t]+/, "", line); step = step " " line }
      else entry_end()
    }
    if (index(line, "<!--")) comment = 1
    if (index(line, "-->")) comment = 0
  }
  END { entry_end() }
'
