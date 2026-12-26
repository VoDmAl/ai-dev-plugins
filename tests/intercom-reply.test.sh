#!/bin/bash
# intercom-reply.test.sh — a brief is closed with its outcome: what the answer
# carries, what a cut-short output leaves behind, what it refuses.
# A part of the intercom suite; the fixture is tests/intercom-setup.sh.

set -u

# Scrub git's per-invocation environment before anything else. A test harness
# run from inside a live `git commit` (which is what a pre-commit gate is)
# inherits GIT_INDEX_FILE / GIT_DIR pointing at THAT commit — and every `git`
# call against a throwaway fixture then writes into the user's real commit
# instead. Measured 2026-09-22 on this file's sibling: one `git add -A` in a
# fixture replaced all 158 entries of the pending commit's index with 9
# fixture paths. The commit survived only because the objects were missing.
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ VDX_HOST CLAUDE_CODE_SESSION_ID TMUX TMUX_PANE \
      EVAL_VDX_FOCUSED EVAL_VDX_INTERCOM EVAL_VDX_HQ 2>/dev/null || true

# Nor the machine's git config: git 2.54 runs a hook declared there
# (`hook.<name>.command`) on every commit, a fixture's included — the case is
# in tests/gates.test.sh.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

. "$(dirname "${BASH_SOURCE[0]}")/intercom-setup.sh" || exit 1

ic_hops
ic_sessions
# Someone else's letter, for the refusal to answer it.
( cd "$TMP/hop-b" && bash "$IC" send hop-c relay-two --title "What B adds" >/dev/null 2>&1 )
ic_need "hop-c/relay-two is there" [ -s "$VDM_INTERCOM_ROOT/hop-c/relay-two.md" ]

echo ""
echo "== reply: a brief is closed with its outcome, not with a receipt =="
# Field case (product, 2026-09-29): a brief's item was closed by a comment in a
# ticket, and the sender learned of it hours later from a collector, if at all —
# its track still showed the obligation on the owner. `pickup` could only say
# "picked up". The rule "close an item → tell the sender what, where, whose ball"
# lived in one agent's memory. And the outcome often comes AFTER pickup: a brief
# promoted into a crystal is archived before the work starts.
R="$VDM_INTERCOM_ROOT"
printf 'Please ship X.\n' > "$B/ask.md"
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-one --title "Ship X" --body "$B/ask.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" reply ask-one --done "Shipped X" --link https://t.example/X-1 \
          --ball "hop-a — review the rollout ⏰ 2026-10-01" 2>&1 )"; rc=$?
eq "reply sends" "$rc" "0"
L="$R/hop-a/ask-one-outcome.md"
[ -f "$L" ] && ok "the outcome goes to the brief's sender, named after the brief" || bad "no outcome letter at $L" "$out"
eq "…as a link in the chain: reply-to is the brief" "$(grep '^reply-to:' "$L" 2>/dev/null)" "reply-to: hop-b/ask-one"
says "…titled as the brief's outcome" "$(cat "$L" 2>/dev/null)" "# Outcome: Ship X"
says "…with what was done" "$(cat "$L" 2>/dev/null)" "- Shipped X"
says "…the link" "$(cat "$L" 2>/dev/null)" "https://t.example/X-1"
says "…and whose ball it is now, as an open item" "$(cat "$L" 2>/dev/null)" "- [ ] hop-a — review the rollout ⏰ 2026-10-01"
[ -f "$R/hop-b/_done/ask-one.md" ] && [ ! -f "$R/hop-b/ask-one.md" ] \
  && ok "a brief still in the inbox is archived by the same command" || bad "the brief was not archived"
says "…and the reply says so" "$out" "archived"
says_not "the output does not name the temporary body, gone by the time it is read" "$out" "intercom-reply."
# Field case (2026-10-19): `reply … 2>&1 | head -2` delivered the outcome, and
# the next line of output killed the script with SIGPIPE before it archived the
# brief — answered, yet pending for every later session. With SIGPIPE ignored
# (a commit run from `!`, 2026-10-20) the script lived on, and the unwritten
# output came back inside the next `$(…)`: the archive path began with it.
for m in dfl ign; do
  ( cd "$TMP/hop-a" && bash "$IC" send hop-b "ask-cut-$m" --title "Cut short" --body "$B/ask.md" >/dev/null 2>&1 )
  ( cd "$TMP/hop-b" && cut_short "$m" bash "$IC" reply "ask-cut-$m" --done "x" --ball "nobody — closed" )
  [ -f "$R/hop-a/ask-cut-$m-outcome.md" ] && [ -f "$R/hop-b/_done/ask-cut-$m.md" ] && [ ! -f "$R/hop-b/ask-cut-$m.md" ] \
    && ok "RED: a reply whose output is cut short still archives the brief ($m)" \
    || bad "RED: a reply whose output is cut short still archives the brief ($m)" "$(ls "$R/hop-b" "$R/hop-a" 2>&1 | tr '\n' ' ')"
done
# Nothing leaves the script before its work is done (field case, 2026-10-22,
# vdm 2.54.0): `reply … 2>&1 | head -8`. The trap 2.52.1 used kept the script
# alive, but the line that failed stayed in bash's stdout buffer, and the
# archive's `$(…)` gave it back inside the path — the brief was "archived" into
# a directory named after a wake line. Which line fails depends on timing, so
# the test holds the property that makes any cut harmless: when the first line
# reaches the reader, the brief is already in its archive.
first_line_then_where() {  # first_line_then_where <archived path>
  IFS= read -r _line
  if [ -f "$1" ]; then echo archived; else echo pending; fi
  cat >/dev/null
}
for m in dfl ign; do
  ( cd "$TMP/hop-a" && bash "$IC" send hop-b "ask-order-$m" --title "Order" --body "$B/ask.md" >/dev/null 2>&1 )
  if [ "$m" = ign ]; then
    where=$( (cd "$TMP/hop-b" && bash -c "trap '' PIPE; exec \"\$@\"" _ bash "$IC" reply "ask-order-$m" --done "x" --ball "nobody — closed") 2>/dev/null \
             | first_line_then_where "$R/hop-b/_done/ask-order-$m.md" )
  else
    where=$( (cd "$TMP/hop-b" && bash "$IC" reply "ask-order-$m" --done "x" --ball "nobody — closed") 2>/dev/null \
             | first_line_then_where "$R/hop-b/_done/ask-order-$m.md" )
  fi
  eq "RED: when the first line arrives, the brief is already archived ($m)" "archived" "$where"
done
junk=$(find "$R" -maxdepth 3 -name "*"$'\n'"*" -print0 2>/dev/null | tr -cd '\0' | wc -c | tr -d ' ')
eq "no path in the store is made of output" "0" "$junk"

# A note to yourself is read against the clock (field case, 2026-10-21): "first
# — the sheet for 22.10" was written at 22:11 for the morning, picked up four
# minutes later, and the next day's sheet was proposed on the evening before.
( cd "$TMP/hop-a" && bash "$IC" send hop-a clock-note --title "Morning" --body "$B/ask.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-a" && bash "$IC" pickup clock-note 2>&1 )"
says "RED: pickup of a note to yourself prints the local time" "$out" "🕐 local time: $(date '+%Y-%m-%d')"
says "…and names a move bound to a later time deferred" "$out" "deferred, not proposed"
# echelon, 2026-10-24: every dated item read as deferred, "nothing today".
says "RED: …but a due date as a deadline, not a start" "$out" "a due date is a deadline, not a start"
says "RED: …and an event as something to check" "$out" "a move bound to an event — check whether it has happened"
( cd "$TMP/hop-b" && bash "$IC" send hop-a clock-letter --title "From b" --body "$B/ask.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-a" && bash "$IC" pickup clock-letter 2>&1 )"
says_not "…a letter from another agent carries no clock line" "$out" "local time:"

# The crystal path: picked up first, the outcome comes later.
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-two --title "Build Y" --body "$B/ask.md" >/dev/null 2>&1 )
( cd "$TMP/hop-b" && bash "$IC" pickup ask-two >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" reply ask-two --done "Built Y" --ball "nobody — closed" 2>&1 )"; rc=$?
eq "reply works on a brief already archived" "$rc" "0"
eq "…and chains to it" "$(grep '^reply-to:' "$R/hop-a/ask-two-outcome.md" 2>/dev/null)" "reply-to: hop-b/ask-two"
( cd "$TMP/hop-a" && bash "$IC" pickup ask-two-outcome >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" reply ask-two --done "Y, part two" --ball "nobody — closed" 2>&1 )"; rc=$?
eq "a second outcome for the same brief is sent too" "$rc" "0"
[ -f "$R/hop-a/ask-two-outcome-2.md" ] && ok "…under a slug that is free in the recipient's inbox and archive" \
  || bad "…under a slug that is free in the recipient's inbox and archive" "$(ls "$R/hop-a" "$R/hop-a/_done")"

printf '## Done\n\n- Z, as agreed\n' > "$B/outcome.md"
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-three --body "$B/ask.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" reply ask-three --body "$B/outcome.md" 2>&1 )"; rc=$?
eq "reply --body sends a written outcome" "$rc" "0"
eq "…under one heading — the body's section heading is not a title, the template's stays" \
   "$(grep -c '^# ' "$R/hop-a/ask-three-outcome.md")" "1"
if tail -c "$(wc -c < "$B/outcome.md")" "$R/hop-a/ask-three-outcome.md" 2>/dev/null | cmp -s - "$B/outcome.md"; then
  ok "…byte for byte"
else
  bad "…byte for byte"
fi

# The body stated in flags is rendered into a temporary file; it must not
# outlive the call, whether the letter went out or `send` refused it.
mkdir -p "$TMP/tmpdir"
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-tmp --body "$B/ask.md" >/dev/null 2>&1 )
( cd "$TMP/hop-b" && TMPDIR="$TMP/tmpdir" bash "$IC" reply ask-tmp --done "x" --ball "y" --slug ask-one-outcome >/dev/null 2>&1 ); rc=$?
[ "$rc" -ne 0 ] && ok "a slug already taken in the recipient's inbox refuses" || bad "a taken --slug was accepted" "rc=$rc"
( cd "$TMP/hop-b" && TMPDIR="$TMP/tmpdir" bash "$IC" reply ask-tmp --done "x" --ball "y" >/dev/null 2>&1 )
eq "reply leaves no temporary body behind — sent or refused" "$(ls -A "$TMP/tmpdir")" ""

# Every refusal writes nothing and archives nothing.
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-four --body "$B/ask.md" >/dev/null 2>&1 )
rrefuses() {  # rrefuses <desc> <expect-in-output> <reply args…>
  local desc="$1" want="$2"; shift 2
  local o r
  o="$( cd "$TMP/hop-b" && bash "$IC" reply "$@" 2>&1 )"; r=$?
  if [ "$r" -ne 0 ] && [ ! -e "$R/hop-a/ask-four-outcome.md" ] && [ -f "$R/hop-b/ask-four.md" ]; then
    ok "$desc — refused, nothing sent, nothing archived"
  else
    bad "$desc — refused, nothing sent, nothing archived" "rc=$r"
  fi
  says "$desc — says why" "$o" "$want"
}
rrefuses "no outcome at all"               "--done"      ask-four
rrefuses "--done without whose ball it is" "--ball"      ask-four --done "half of it"
rrefuses "--ball without --done"           "--done"      ask-four --ball "hop-a"
rrefuses "--body together with --done"     "not both"    ask-four --done "x" --ball "y" --body "$B/outcome.md"
rrefuses "an unknown flag"                 "--dnoe"      ask-four --dnoe "x"
rrefuses "a dangling value flag"           "--done needs a value" ask-four --done
rrefuses "a letter that does not exist"    "no letter"   no-such-brief --done "x" --ball "y"
rrefuses "someone else's letter"           "send"        hop-c/relay-two --done "x" --ball "y"
printf -- '---\nintercom: v1\nfrom: hop-b\nto: hop-b\nslug: note-self\nstatus: pending\n---\n\n# Note\n' > "$R/hop-b/note-self.md"
rrefuses "a note to self"                  "yourself"    note-self --done "x" --ball "y"
rm -f "$R/hop-b/note-self.md"
# A letter whose envelope names a sender no agent answers to (the echelon case:
# `from: letters`). The refusal is reply's own — send's advice about --to and
# --first-contact does not apply to an answer.
printf -- '---\nintercom: v1\nfrom: letters\nto: hop-b\nslug: from-nobody\nstatus: pending\n---\n\n# From nobody\n' > "$R/hop-b/from-nobody.md"
out="$( cd "$TMP/hop-b" && bash "$IC" reply from-nobody --done "x" --ball "y" 2>&1 )"; rc=$?
if [ "$rc" -ne 0 ] && [ -f "$R/hop-b/from-nobody.md" ]; then ok "reply to a letter whose sender answers to nothing refuses, archives nothing"; else bad "reply to a letter whose sender answers to nothing refuses, archives nothing" "rc=$rc"; fi
says "…says the envelope's sender is the problem" "$out" "no agent answers to"
says "…and how to answer once the writer is known" "$out" "--reply-to hop-b/from-nobody"
says_not "…without send's advice for a recipient" "$out" "--first-contact"
rm -f "$R/hop-b/from-nobody.md"

ic_done
