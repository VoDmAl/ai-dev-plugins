#!/bin/bash
# owner-facts.sh — SessionStart hook: standing facts about the owner.
#
# The file ~/.claude/vdm/owner.md holds facts about the person the sessions on
# this machine work for — how to reach them, how they read a kind of figure, in
# which zone to give them a time — that are true in every project. This hook
# loads it into every session, whatever the project, beside the rules layer.
#
# Why a file of its own (owner's decision 2026-11-04, crystal hq-lessons-core,
# DL #1): the access layer's collection of HQ lessons found three such facts
# kept in the memory of three projects, unseen by every other session. They are
# facts about a person, not rules of conduct, so they do not belong in rules.md
# and do not spend its budget: a fact is kept as a line, not folded into a rule.
# Its memory records say `scope: owner` (/vdm:learn → "Memory records name their
# scope"), and their home is this file.
#
# Why a hook of its own and not a third output of shared-rules.sh: the layer has
# its own budget and its own failure modes; a tail on its second output would
# share both. The harness's threshold is per output (~10 000 characters — see
# shared-rules.sh), so a short output of its own costs nothing there.
#
# The file is short by design, and the design is a number: MAX_BYTES for the
# whole output, header included. It rides by whole lines; a line that does not
# fit is not cut — the lines left out are counted in a closing line naming the
# file, so the session knows there is more and the writer knows to merge. Blank
# lines, `#` headings and one-line <!-- comments --> do not ride: a title and a
# note on what goes in are for whoever edits the file.
#
# `--measure [FILE]` prints what the output would carry against the budget and
# exits 1 when something does not fit. FILE stands in for the live file (a
# candidate), measured under the live header. `--facts FILE` prints the lines of
# FILE that ride, whatever the budget: what counts as a fact is said here once.
# A FILE that is not there or is no readable file ⇒ exit 2 in both. Their caller is
# owner-write.py, the only way into the file (hq-lessons-core, DL #20).
#
# Plain stdout, no JSON, no jq: for SessionStart the harness adds it to the
# context as is. Never blocks. A file that exists but cannot be read is SAID:
# "the facts did not load" and "there are no facts" must not look the same.
# A harness that runs no plugin hooks (Qwen Code) does not get it.
#
# @see plugins/vdm/skills/learn/SKILL.md — "→ Facts about the owner"
# @see docs/tasks/hq-lessons-core/workitem.md — DL #1

set -u

MODE="${1:-}"
case "$MODE" in --measure|--facts) ;; *) MODE="" ;; esac
[ -n "$MODE" ] || { cat >/dev/null 2>&1 || true; }   # drain the hook payload

LIVE="$HOME/.claude/vdm/owner.md"
FACTS="$LIVE"
[ -n "$MODE" ] && [ -n "${2:-}" ] && FACTS="$2"
MAX_BYTES=2000

if [ ! -e "$FACTS" ]; then
  # Not there because its volume is not: said, as for the rules (lib/path-down.sh).
  # shellcheck disable=SC1091
  . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/path-down.sh" 2>/dev/null
  if command -v vdm_path_down >/dev/null 2>&1 && down="$(vdm_path_down "$FACTS" existing)"; then
    [ -n "$MODE" ] && { printf 'owner-facts: the facts are unavailable: %s\n' "$down" >&2; exit 1; }
    printf '[vdm] ⚠ Facts about the owner NOT loaded, the file is unavailable: %s. Read %s once it can be reached.\n' "$down" "$FACTS"
    exit 0
  fi
fi
if [ -n "$MODE" ] && [ -n "${2:-}" ] && { [ ! -f "$FACTS" ] || [ ! -r "$FACTS" ]; }; then
  printf 'owner-facts: no readable file at %s\n' "$FACTS" >&2
  exit 2
fi
[ -e "$FACTS" ] || { [ -n "$MODE" ] && echo "owner-facts: no facts file at $FACTS"; exit 0; }
if [ ! -f "$FACTS" ] || [ ! -r "$FACTS" ]; then
  printf '[vdm] ⚠ Facts about the owner NOT loaded: %s exists but cannot be read.\n' "$FACTS"
  exit 0
fi

header="$(printf '[vdm] About the owner (%s): standing facts about the person these sessions work for, true in every project. Go by them whenever you write to the owner or in their name; a fact that proves wrong — correct it there, by /vdm:learn → Facts about the owner, not by an edit and not in a project'"'"'s memory.' "$LIVE")"
hbytes="$(printf '%s\n\n' "$header" | LC_ALL=C wc -c | tr -d ' ')"

# body — the lines that ride, then the notice for those that did not; exit 3 when
# something was left out. Bytes, under LC_ALL=C: never fewer than the characters
# the harness counts, and a line is never split, so no letter is.
body() {
  LC_ALL=C awk -v facts="$([ "$MODE" = "--facts" ] && echo 1)" -v room="$((MAX_BYTES - hbytes))" -v path="$LIVE" '
    /^[ \t]*$/ { next }
    /^#/ { next }
    /^[ \t]*<!--.*-->[ \t]*$/ { next }
    { L[++n] = $0 }
    END {
      if (n == 0) exit 0
      if (facts) { for (i = 1; i <= n; i++) print L[i]; exit 0 }
      notice = 220; used = 0; cut = 0; all = 0
      for (i = 1; i <= n; i++) all += length(L[i]) + 1
      limit = (all <= room) ? room : room - notice
      for (i = 1; i <= n; i++) {
        if (!cut && used + length(L[i]) + 1 <= limit) { print L[i]; used += length(L[i]) + 1 }
        else cut++
      }
      if (cut) printf "[vdm] ⚠ %d line(s) of the facts file did not fit (%d bytes) — read them in %s, and merge: the file is short by design.\n", cut, room + 0, path
      exit (cut ? 3 : 4)
    }' "$FACTS"
}

[ "$MODE" = "--facts" ] && { body; exit 0; }

out="$(body; printf 'x%s' "$?")"; rc="${out##*x}"; out="${out%x*}"
# rc 0: nothing rides (blank, or a title and comments only); 4: all rides; 3: cut.

if [ "$MODE" = "--measure" ]; then
  bytes=0
  [ "$rc" != 0 ] && bytes=$(( hbytes + $(printf '%s' "$out" | LC_ALL=C wc -c | tr -d ' ') ))
  lines="$(printf '%s' "$out" | grep -vc '^\[vdm\] ⚠')"
  [ "$rc" = 0 ] && lines=0
  printf 'owner-facts: the output carries %s of %s bytes — %s line(s); file %s bytes.\n' \
    "$bytes" "$MAX_BYTES" "$lines" "$(LC_ALL=C wc -c < "$FACTS" | tr -d ' ')"
  [ "$rc" = 3 ] && { printf '%s' "$out" | grep '^\[vdm\] ⚠'; exit 1; }
  exit 0
fi

[ "$rc" = 0 ] && exit 0
printf '%s\n\n%s' "$header" "$out"
exit 0
