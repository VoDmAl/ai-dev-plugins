#!/bin/bash
# crystal-entry-check.sh — did a version of a crystal change what its block «С чего
# браться» rests on, and leave the block as it was? Sourced by bin/git-guard-prepare
# after crystal-path.sh and crystal-entry.sh; vdm-git only.
#
# Two versions of one file are compared, nothing is remembered. A block rests on:
#   - the Decision Log: an entry with a number the old version had not;
#   - its own steps: an item open in the old version, closed or gone in the new one,
#     that speaks of a step.
# A closed item that is no step of the block does not count: on the measured history of
# an HQ's repository every seventh commit closed one, and the order stood (DL #9). A new
# item or a new sidetrack does not count either, so /vdm:crystal-bud stays silent.
#
# "Speaks of" is by words, because the step and its item are one thing told twice, never
# word for word: at least half the words of the shorter of the two, by their first
# letters, are in the other. The same measure tells an item reworded from one gone.
# It runs in the C locale: awk counts bytes on one system and letters on another.
#
# @see docs/tasks/crystal-entry-point/workitem.md — DL #8, #9

# In front of the entry and item programs, for the four versions of the file.
_VDM_LOG_AWK='
  FNR == 1 { dl = 0 }
  FNR > 1 && !fence && /^##[ \t]/ { dl = ($0 ~ /^##[ \t]+Decision Log/) }
  dl && !fence && /^###[ \t]+#[0-9]/ { line = $0; sub(/^###[ \t]+/, "", line); sub(/\r$/, "", line); told("D", line) }
'

_VDM_ENTRY_MOVED_AWK='
  # words(text, set) — the words of four letters and more, cut to their first five; a
  # number with its name, "Sidetrack #1", is one word. Returns how many.
  function words(text, set,   a, i, n, k, w) {
    split("", set); k = 0
    gsub(/ #/, "#", text)
    n = split(text, a, /[^A-Za-z0-9#_\200-\377]+/)
    for (i = 1; i <= n; i++) {
      w = a[i]
      if (w ~ /#[0-9]+$/) w = w
      else if (w ~ /[\200-\377]/) { if (length(w) < 8) continue; w = substr(w, 1, 10) }
      else { if (length(w) < 4) continue; w = substr(tolower(w), 1, 5) }
      if (!(w in set)) { set[w] = 1; k++ }
    }
    return k
  }
  function same(x, y,   sx, sy, nx, ny, least, both, w) {
    nx = words(x, sx); ny = words(y, sy); least = nx < ny ? nx : ny
    if (!least) return 0
    for (w in sx) if (w in sy) both++
    return both * 2 >= least && (both > 1 || least == 1)
  }
  function short(s) {
    if (length(s) <= 200) return s
    s = substr(s, 1, 200); sub(/[\300-\377][\200-\277]*$/, "", s)
    return s "…"
  }
  {
    kind = "I"; v = $1; text = $2
    if (substr($0, 1, 1) == "\002") { v = substr($1, 2); kind = $2; text = $3 }
    sub(/^.*\//, "", v)
    sub(/^[ \t]*-[ \t]*\[[ \t]\][ \t]*/, "", text)
  }
  kind == "B" && v == "old" && !(v in first) { first[v] = text }
  kind == "T" || kind == "S" { block[v] = block[v] "\n" text }
  kind == "S" && v == "old" { step[++steps] = text }
  kind == "D" { no = text; sub(/^#/, "", no); no += 0; if (v == "old") had[no] = 1; else if (v == "new") { entry[++entries] = no; title[entries] = text } }
  kind == "I" { n[v]++; item[v, n[v]] = text; is[v, text]++ }
  END {
    if (!("old" in first) || block["old"] != block["new"]) exit
    for (i = 1; i <= entries; i++) if (!(entry[i] in had)) out = out "entry\t" short(title[i]) "\n"
    for (i = 1; i <= n["old"]; i++) {
      t = item["old", i]
      if (is["new", t]) continue
      gone = 0
      for (j = 1; !gone && j <= n["newshut"]; j++) {
        u = item["newshut", j]
        if (!is["oldshut", u] && same(t, u)) gone = 1
      }
      if (!gone) {
        gone = 1
        for (j = 1; gone && j <= n["new"]; j++) {
          u = item["new", j]
          if (!is["old", u] && same(t, u)) gone = 0
        }
      }
      for (j = 1; gone && j <= steps; j++) if (same(t, step[j])) { out = out "step\t" j "\t" short(t) "\n"; break }
    }
    if (out != "") printf "first\t%s\n%s", short(first["old"]), out
  }
'

# crystal_entry_moved <dir> — in <dir>, `old` and `new`, two versions of a crystal.
# Prints nothing when the block was touched, is not there, or nothing it rests on
# changed; else, tab-separated:
#   first\t<the first step of the block>
#   entry\t<a new Decision Log entry, from its number>
#   step\t<number of the step>\t<the item closed or dropped>
crystal_entry_moved() {
  local v
  # The item program knows open items only; the closed ones are read by the same
  # program from a copy with the two marks exchanged.
  for v in old new; do
    LC_ALL=C sed -E -e 's/^([[:space:]]*-[[:space:]]*)\[[[:space:]]\]/\1[-]/' \
      -e 's/^([[:space:]]*-[[:space:]]*)\[[xX]\]/\1[ ]/' \
      -e 's/^([[:space:]]*-[[:space:]]*)\[-\]/\1[x]/' "$1/$v" > "$1/${v}shut" || return 0
  done
  LC_ALL=C awk -v keyed=1 -v whole=1 "$_VDM_ENTRY_AWK$_VDM_LOG_AWK$_VDM_UNCHECKED_AWK" \
      "$1/old" "$1/new" "$1/oldshut" "$1/newshut" 2>/dev/null \
    | LC_ALL=C awk -F '\t' "$_VDM_ENTRY_MOVED_AWK" 2>/dev/null
}
