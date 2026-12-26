#!/bin/bash
# intercom-ball.test.sh — a ball from a picked-up letter is named until it is
# written down at home or answered.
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

echo "-- a ball from a picked-up letter is named until it is written down (held-ball-after-pickup)"
# HQ, 2026-10-27: an outcome left the ball with its recipient, `pickup` moved the
# letter to `_done/`, and the next session knew nothing of it — of 19 such
# letters two had no item at home. The pair is on disk: the letter and the
# project's home (its crystals, its pending files). A ball is named at pickup and
# at session start while the home does not hold it, and stops by itself once it does.
# The "named no more" checks pass on code that names nothing; each is held by a
# mutant that drops its one guard (2026-11-01), not by a RED label.
mkrepo "$TMP/hold" "git@example.com:acme/hold.git"
( cd "$TMP/hold" && bash "$IC" register --name "hold" --name "the holder" --describe "a project that holds balls" >/dev/null 2>&1 )
mkdir -p "$TMP/hold/docs/tasks/demo"
printf -- '---\ntitle: demo\nslug: demo\nstatus: in-progress\n---\n\n## Next actions\n\n- [ ] something unrelated\n' > "$TMP/hold/docs/tasks/demo/workitem.md"
HI="$VDM_INTERCOM_ROOT/hold"
hl() {  # hl <slug> <reply-to or -> <body lines…> — a letter from hop-a in hold's inbox
  local slug="$1" rt="$2"; shift 2
  mkdir -p "$HI"
  { printf -- '---\nintercom: v1\nfrom: hop-a\nto: hold\ncreated: 2026-10-30T10:00:00Z\nslug: %s\n' "$slug"
    [ "$rt" = "-" ] || printf 'reply-to: %s\n' "$rt"
    printf 'status: pending\n---\n\n# %s\n\n' "$slug"
    printf '%s\n' "$@"; } > "$HI/$slug.md"
}
hl hb-out hop-a/ask-x "## Ball" "- [ ] hold — send the keys to the test host ⏰ 2026-11-10" "- [ ] hop-a — review it"
out="$( cd "$TMP/hold" && bash "$IC" pickup hb-out 2>&1 )"
says "RED: pickup names the ball this letter leaves here" "$out" "your ball in this letter — written in no crystal or pending file here"
says "…the item itself" "$out" "- [ ] send the keys to the test host ⏰ 2026-11-10"
says_not "…not another agent's ball" "$out" "review it"
hstart() { ( cd "$TMP/hold" && printf '{}' | "$@" bash "$HOOK" ); }
out="$(hstart env)"
says "RED: the next session's start names it too" "$out" "send the keys to the test host ⏰ 2026-11-10 (from hold/hb-out)"
says "…with what to do" "$out" "intercom ball-home"
printf -- '- [ ] send the keys to the test host (due: 2026-11-12)\n' >> "$TMP/hold/docs/tasks/demo/workitem.md"
says_not "written into a crystal — with another date — it is named no more" "$(hstart env)" "send the keys"
sed -i.bak 's/^- \[ \] send the keys/- [x] send the keys/' "$TMP/hold/docs/tasks/demo/workitem.md" && rm -f "$TMP/hold/docs/tasks/demo/workitem.md.bak"
says_not "…nor once it is done and ticked" "$(hstart env)" "send the keys"
hl hb-alias hop-a/ask-y "- [ ] the holder — rotate the token"
( cd "$TMP/hold" && bash "$IC" pickup hb-alias >/dev/null 2>&1 )
says "RED: a ball addressed by another of the agent's names is its ball" "$(hstart env)" "rotate the token"
says_not "…but outside the window (here: 0 days) nothing is read" "$(hstart env VDM_INTERCOM_HELD_DAYS=0)" "rotate the token"
( cd "$TMP/hold" && bash "$IC" ball-home hb-alias "the HQ's track on tokens" >/dev/null 2>&1 )
says_not "ball-home: it lives elsewhere, said in the letter — named no more" "$(hstart env)" "rotate the token"
says "…written into the letter's envelope" "$(grep '^ball-home:' "$HI/_done/hb-alias.md")" "the HQ's track on tokens"
hl hb-brief - "- [ ] hold — decide on 1–3"
( cd "$TMP/hold" && bash "$IC" pickup hb-brief >/dev/null 2>&1 )
says "a brief's ball is named while its outcome has not gone back" "$(hstart env)" "decide on 1–3"
( cd "$TMP/hold" && bash "$IC" reply hb-brief --done "decided" --ball "nobody — closed" >/dev/null 2>&1 )
says_not "…and no more once it has" "$(hstart env)" "decide on 1–3"
hl hb-grown hop-a/ask-z "- [ ] hold — migrate the cache"
( cd "$TMP/hold" && bash "$IC" pickup hb-grown >/dev/null 2>&1 )
printf -- '\n## References\n\n- grown from hb-grown\n' >> "$TMP/hold/docs/tasks/demo/workitem.md"
says_not "a crystal that names the letter holds its balls" "$(hstart env)" "migrate the cache"
says_not "an intercom session is not told: the owner's sessions keep the open items" "$(hstart env VDX_INTERCOM=1)" "Balls you hold"

echo "-- an answer to an outcome closes its ball, as to a brief (ball-answered-on-outcome-letter)"
# Another project, 2026-11-21: an outcome left a ball, the answer went back by `reply`,
# and every start went on naming it — "the answer went back" was asked of briefs alone.
hcrystal() { printf -- '---\ntitle: demo\nslug: demo\nstatus: in-progress\n---\n\n## Next actions\n\n- [ ] something unrelated\n%s\n' "$1" > "$TMP/hold/docs/tasks/demo/workitem.md"; }
hcrystal ""
# hback <slug> <created> <extra envelope line or -> <body lines…> — a letter from hold to hop-a
hback() {
  local slug="$1" created="$2" extra="$3"; shift 3
  { printf -- '---\nintercom: v1\nfrom: hold\nto: hop-a\ncreated: %s\nslug: %s\n' "$created" "$slug"
    [ "$extra" = "-" ] || printf '%s\n' "$extra"
    printf 'status: pending\n---\n\n# %s\n\n' "$slug"
    printf '%s\n' "$@"; } > "$VDM_INTERCOM_ROOT/hop-a/$slug.md"
}
hl hb-ans hop-a/ask-r "- [ ] hold — say which port"
( cd "$TMP/hold" && bash "$IC" pickup hb-ans >/dev/null 2>&1 )
says "an outcome's ball is named while nothing has gone back" "$(hstart env)" "say which port"
( cd "$TMP/hold" && bash "$IC" reply hb-ans --done "8080" --ball "nobody — closed" >/dev/null 2>&1 )
says_not "RED: …and no more once it is answered" "$(hstart env)" "say which port"
hl hb-ans2 hop-a/ask-r "- [ ] hold — say which host"
hback hb-both 2026-10-31T10:00:00Z - "This closes hb-ans2 and one more."
( cd "$TMP/hold" && bash "$IC" pickup hb-ans2 > "$TMP/hold.out" 2>&1 )
says "a letter answered before its pickup is picked up" "$(cat "$TMP/hold.out")" "hb-ans2"
says_not "RED: …and pickup names no ball: one letter closing several names it" "$(cat "$TMP/hold.out")" "say which host"
# What names the letter and is no answer: 3 letters written before it (each a request that
# named its answer in advance), 1 with a step for the user, 25 answers that left a ball on
# their author, at home nowhere (the store, 2026-12-25).
hl hb-early hop-a/ask-r "- [ ] hold — count the rows"
hback hb-request 2026-10-29T10:00:00Z - "Answer under the slug hb-early."
( cd "$TMP/hold" && bash "$IC" pickup hb-early >/dev/null 2>&1 )
says "GUARD: a letter written before it is no answer to it" "$(hstart env)" "count the rows"
hl hb-asked hop-a/ask-r "- [ ] hold — drop the table"
hback hb-asked-ask 2026-10-31T10:00:00Z "ask: s-1" "reply-to: hold/hb-asked"
( cd "$TMP/hold" && bash "$IC" pickup hb-asked >/dev/null 2>&1 )
says "GUARD: a question for the user on it is no answer" "$(hstart env)" "drop the table"
hl hb-kept hop-a/ask-r "- [ ] hold — run the three chains"
hback hb-kept-outcome 2026-10-31T10:00:00Z "reply-to: hold/hb-kept" "- [ ] hold — run the chains when the number comes"
( cd "$TMP/hold" && bash "$IC" pickup hb-kept >/dev/null 2>&1 )
says "GUARD: an answer that leaves a ball here, written nowhere, closes nothing" "$(hstart env)" "run the three chains"
hcrystal "- [ ] run the chains when the number comes (due: 2026-11-20)"
says_not "RED: …and closes it once that ball is written at home" "$(hstart env)" "run the three chains"
hcrystal ""
says "…and is named again if it goes from there: nothing is recorded" "$(hstart env)" "run the three chains"
# A letter whose ball is "nothing" leaves none, and an answer that says so closes the ball.
hl hb-none hop-a/ask-r "- [ ] hold — ничего" "- [ ] hold — ничего не трогать до 05.01"
( cd "$TMP/hold" && bash "$IC" pickup hb-none > "$TMP/hold.out" 2>&1 )
says "RED: pickup names the ball that forbids" "$(cat "$TMP/hold.out")" "- [ ] ничего не трогать до 05.01"
eq "RED: …and not the one that is nothing" "$(grep -c '\- \[ \] ничего$' "$TMP/hold.out")" "0"
eq "RED: …nor does the session start" "$(hstart env | grep -o 'ничего' | grep -c .)" "1"
hl hb-shut hop-a/ask-r "- [ ] hold — weigh the parcel"
hback hb-shut-outcome 2026-10-31T10:00:00Z "reply-to: hold/hb-shut" "- [ ] hold — ничего"
( cd "$TMP/hold" && bash "$IC" pickup hb-shut >/dev/null 2>&1 )
says_not "RED: an answer whose own ball is nothing closes the outcome" "$(hstart env)" "weigh the parcel"
# Listed after the first one, which still leaves its ball.
hback hb-kept-ready 2026-11-01T10:00:00Z "reply-to: hold/hb-kept" "All three ran."
says_not "RED: a later answer that leaves nothing closes it" "$(hstart env)" "run the three chains"
# A brief is held to less, as before: its outcome may leave a ball, which `reply` names then.
hl hb-loose - "- [ ] hold — fold the maps"
hback hb-loose-outcome 2026-10-31T10:00:00Z "reply-to: hold/hb-loose" "- [ ] hold — the last map"
( cd "$TMP/hold" && bash "$IC" pickup hb-loose >/dev/null 2>&1 )
says "a start line with something to name" "$(hstart env)" "drop the table"
says_not "GUARD: a brief's outcome closes it, a ball of its own or not" "$(hstart env)" "fold the maps"
# The archive stamps a file whose name was taken; an answer may name either.
hl hb-stamp hop-a/ask-r "- [ ] hold — label the shelves"
( cd "$TMP/hold" && bash "$IC" pickup hb-stamp >/dev/null 2>&1 )
mv "$HI/_done/hb-stamp.md" "$HI/_done/hb-stamp.1793580599.md"
hback hb-stamp-back 2026-10-31T10:00:00Z - "Done, see hold/_done/hb-stamp.1793580599.md"
says_not "RED: an answer that names the letter by its file closes it" "$(hstart env)" "label the shelves"

echo "-- a letter named by its path is named (letter-named-by-path)"
# An HQ names every letter as <project>/_done/<slug>.md; 12 balls named at one start,
# three of them written at home in just that form (2026-12-24).
hl hb-path hop-a/ask-p "- [ ] hold — order the disks"
hcrystal "- [ ] disks, see (\`hold/_done/hb-path.md\`)"
( cd "$TMP/hold" && bash "$IC" pickup hb-path > "$TMP/hold.out" 2>&1 )
says "the letter is picked up" "$(cat "$TMP/hold.out")" "hb-path"
says_not "RED: pickup: the home names it by its path" "$(cat "$TMP/hold.out")" "order the disks"
says_not "RED: …the start line too" "$(hstart env)" "order the disks"
hcrystal "Source: hold/_done/hb-path.md."
says_not "RED: …at the end of a sentence" "$(hstart env)" "order the disks"
hcrystal "Source: hold/_done/hb-path.md"
says_not "RED: …at the end of the line" "$(hstart env)" "order the disks"
for other in hb-path.1793580599.md hb-path-outcome.md hb-path.md5 hb-path.md.bak x-hb-path.md; do
  hcrystal "Source: hold/_done/$other"
  says "GUARD: $other is another name" "$(hstart env)" "order the disks"
done
hcrystal ""
# The same edge where a letter back is searched for the brief's name.
for form in "hold/_done/%s.md" "Done: %s." "see hold/_done/%s.md."; do
  hl hb-bp - "- [ ] hold — sign the act"
  # shellcheck disable=SC2059
  hback hb-bp-back 2026-10-31T10:00:00Z - "$(printf "$form" hb-bp)"
  out="$( cd "$TMP/hold" && bash "$IC" pickup hb-bp 2>&1 )"
  says "a brief is picked up ($form)" "$out" "hb-bp"
  says_not "RED: …the letter back names it: its outcome went" "$out" "no outcome has gone back"
  says_not "RED: …and its ball is held" "$(hstart env)" "sign the act"
  rm -f "$HI/_done/hb-bp.md"
done
for other in hb-bp.1793580599.md hb-bp-outcome.md hb-bp.2; do
  hl hb-bp - "- [ ] hold — sign the act"
  hback hb-bp-back 2026-10-31T10:00:00Z - "see $other"
  out="$( cd "$TMP/hold" && bash "$IC" pickup hb-bp 2>&1 )"
  says "GUARD: a letter back that names $other is no outcome" "$out" "no outcome has gone back"
  says "GUARD: …nor holds the ball" "$(hstart env)" "sign the act"
  rm -f "$HI/_done/hb-bp.md"
done
rm -f "$VDM_INTERCOM_ROOT/hop-a"/hb-*.md
rm -rf "$TMP/hold" "$HI" "$VDM_INTERCOM_ROOT/_registry/hold.json" "$VDM_INTERCOM_ROOT/hop-a/hb-brief-outcome.md"

ic_done
