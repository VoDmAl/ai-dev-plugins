#!/bin/bash
# intercom-own-ball.test.sh — an outcome that leaves the ball on the agent who
# sends it says so, unless an open item holds it; pickup reminds of an outcome due.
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
R="$VDM_INTERCOM_ROOT"
printf 'Please ship X.\n' > "$B/ask.md"

# The brief the first pickup below takes, never answered.
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-four --body "$B/ask.md" >/dev/null 2>&1 )
ic_need "ask-four lies in the inbox" [ -s "$R/hop-b/ask-four.md" ]

# Your own ball (the machine agent, 2026-10-23): a reply named its sender as the
# holder, the promise was written nowhere else, and it was found undone two
# weeks later when the fault came back. The letter leaves this repository; the
# reply is the moment to say so, and an open item of a crystal is the pair.
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-own --body "$B/ask.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" reply ask-own --done "Half of it" \
          --ball "hop-b — finish the rest ⏰ 2026-11-01" --ball "hop-a — review ⏰ 2026-11-02" 2>&1 )"
says "RED: a ball the replying agent holds is named as its own" "$out" "your own ball"
says "…as the open item to write down" "$out" "- [ ] finish the rest ⏰ 2026-11-01"
says_not "…and the sender's ball is not" "$out" "- [ ] review"
( cd "$TMP/hop-b" && bash "$IC" names add bee-two >/dev/null 2>&1 )
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-own2 --body "$B/ask.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" reply ask-own2 --done "x" --ball "Bee Two — tidy up" 2>&1 )"
says "RED: …by any name the directory knows it by" "$out" "- [ ] tidy up"
( cd "$TMP/hop-b" && bash "$IC" names rm bee-two >/dev/null 2>&1 )
mkdir -p "$TMP/hop-b/docs/tasks/own-ball"
printf -- '---\nstatus: in-progress\n---\n\n## Next actions\n\n- [ ] finish the rest ⏰ 2026-11-01\n' \
  > "$TMP/hop-b/docs/tasks/own-ball/workitem.md"
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-own3 --body "$B/ask.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" reply ask-own3 --done "x" --ball "hop-b — finish the rest ⏰ 2026-11-01" 2>&1 )"
says_not "RED: a ball already an open item of a crystal here is not named" "$out" "your own ball"
# "<who> — nothing" asks nobody for anything (the machine agent, 2026-11-13: "ничего" was
# looked for among the open items, and found there by luck). Closed forms only: a word
# more and it may be work.
i=0
while IFS='|' read -r want what; do
  i=$((i+1)); ( cd "$TMP/hop-a" && bash "$IC" send hop-b "nothing-$i" --body "$B/ask.md" >/dev/null 2>&1 )
  out="$( cd "$TMP/hop-b" && bash "$IC" reply "nothing-$i" --done "x" --ball "hop-b — $what" 2>&1 )"
  [ -f "$R/hop-b/_done/nothing-$i.md" ] || bad "nothing-$i was replied to" "$out"
  case "$out" in *"your own ball"*) got=ball ;; *) got=none ;; esac
  eq "RED: reply, own ball «${what}»" "$got" "$want"
done <<'FORMS'
none|ничего
none|**Ничего.**
none|nothing
none|ничего ⏰ 2027-01-05
none|ничего от вас
none|ничего не ждёт от echelon
none|nothing open on this brief
none|ничего; пункт закрыт
none|ничего, моя часть закрыта
ball|ничего не трогать до 05.01
ball|ничего, пока не придёт бланк
ball|ничего до вашего итога
ball|ничего; снять ключ после выпуска
ball|ничего, пока вопрос не закрыт
ball|ничего по ключу не менять
ball|nothing until then
ball|nothingness check
ball|ничего по ключу; ключ снимаю
ball|проверить, что там ничего
FORMS
# Field case 2026-12-17: 31 briefs closed with the ball on the replying agent, 22 of them
# held by an open item that names the brief by its slug; all 31 were warned of, and the 9
# real ones were found by hand (intercom-reply-own-ball-by-slug). The same shape, smaller.
cat > "$TMP/hop-b/docs/tasks/own-ball/workitem.md" <<'ITEMS'
---
status: in-progress
---

Prose that names ball-prose holds nothing.

## Next actions

- [ ] Outcome to the sender (`--reply-to hop-b/ball-held`)
- [ ] A long item whose second
      line names the letter: ball-wrapped.
- [ ] Outcome to the sender of `<the letter>`
- [ ] Another brief: `ball-longer-extra`
- [ ] By its path: hop-b/_done/ball-path.md
- [ ] Another file: ball-dotted.1790000000
- [x] Outcome to the sender: ball-ticked
ITEMS
warned=""
for s in held wrapped path generic longer dotted ticked prose; do
  ( cd "$TMP/hop-a" && bash "$IC" send hop-b "ball-$s" --body "$B/ask.md" >/dev/null 2>&1 )
  out="$( cd "$TMP/hop-b" && bash "$IC" reply "ball-$s" --done "x" --ball "hop-b — by the queue" 2>&1 )"
  [ -f "$R/hop-b/_done/ball-$s.md" ] || bad "ball-$s was replied to" "$out"
  case "$out" in *"your own ball"*) warned="$warned $s" ;; esac
done
eq "RED: a ball held by an open item that names the brief is not warned of, the others are" "$warned" " generic longer dotted ticked prose"
# The file is stamped, the crystal names the envelope's slug, and the other way round.
for s in env file; do
  ( cd "$TMP/hop-a" && bash "$IC" send hop-b "stamp-$s" --body "$B/ask.md" >/dev/null 2>&1 )
  mv "$R/hop-b/stamp-$s.md" "$R/hop-b/stamp-$s.1790000000.md"
done
printf -- '---\nstatus: in-progress\n---\n\n- [ ] see stamp-env\n- [ ] see stamp-file.1790000000\n' > "$TMP/hop-b/docs/tasks/own-ball/workitem.md"
for s in env file; do
  out="$( cd "$TMP/hop-b" && bash "$IC" reply "stamp-$s.1790000000" --done "x" --ball "hop-b — by the queue" 2>&1 )"
  says "a stamped letter is replied to ($s)" "$out" "archived"
  says_not "RED: …its ball is held by the slug of its $s" "$out" "your own ball"
done
rm -rf "$TMP/hop-b/docs/tasks/own-ball"

echo "-- pickup reminds that the outcome has not gone back"
out="$( cd "$TMP/hop-b" && bash "$IC" pickup ask-four 2>&1 )"
says "a bare pickup of a brief names the command that closes it" "$out" "intercom reply ask-four --done"
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-five --body "$B/ask.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" pickup ask-five 2>&1 )"
says "…every time until an outcome exists" "$out" "intercom reply ask-five"
# A bundled answer names one brief in reply-to and the others in its text
# (measured 2026-09-29: 22 of 60 "unanswered" briefs were answered this way).
printf 'Closes `ask-six` and more.\n' > "$B/bundle.md"
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-six --body "$B/ask.md" >/dev/null 2>&1 )
( cd "$TMP/hop-b" && bash "$IC" send hop-a bundle-one --body "$B/bundle.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" pickup ask-six 2>&1 )"
says_not "a brief named in a letter back to its sender is answered" "$out" "intercom reply"
# The differing fixtures: a longer slug that CONTAINS the brief's, and the
# brief's slug in a letter to somebody else. Neither is an answer.
printf 'About `ask-seven-extra` only.\n' > "$B/near.md"
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-seven --body "$B/ask.md" >/dev/null 2>&1 )
( cd "$TMP/hop-b" && bash "$IC" send hop-a near-one --body "$B/near.md" >/dev/null 2>&1 )
printf 'Told C about `ask-seven`.\n' > "$B/elsewhere.md"
( cd "$TMP/hop-b" && bash "$IC" send hop-c elsewhere-one --body "$B/elsewhere.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" pickup ask-seven 2>&1 )"
says "a longer slug containing the brief's, or a letter to someone else, is not an answer" "$out" "intercom reply ask-seven"
# …and a letter in the sender's inbox that names the brief but comes from a
# third agent is not our answer either.
printf 'C heard about `ask-ten`.\n' > "$B/third.md"
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-ten --body "$B/ask.md" >/dev/null 2>&1 )
( cd "$TMP/hop-c" && bash "$IC" send hop-a third-one --body "$B/third.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" pickup ask-ten 2>&1 )"
says "a third agent's letter naming the brief is not the answer" "$out" "intercom reply ask-ten"
( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-eight --reply-to hop-a/bundle-one --body "$B/ask.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" pickup ask-eight 2>&1 )"
says_not "a letter that is itself a reply is not asked for an outcome" "$out" "intercom reply"
# No `slug:` in the envelope (older letters have none): otherwise the archived
# note itself — a letter from me, in my inbox, naming the slug — would pass for
# an answer, and the explicit self check would go untested.
printf -- '---\nintercom: v1\nfrom: hop-b\nto: hop-b\nstatus: pending\n---\n\n# Note\n' > "$R/hop-b/note-self2.md"
out="$( cd "$TMP/hop-b" && bash "$IC" pickup note-self2 2>&1 )"
says_not "a note to self is not asked for an outcome" "$out" "intercom reply"

( cd "$TMP/hop-a" && bash "$IC" send hop-b ask-nine --body "$B/ask.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" pickup ask-nine --grow 2>&1 )"
says "pickup --grow hands the crystal a Next action for the outcome" "$out" '- [ ] Outcome to `hop-a`'
says "…with the command that discharges it" "$out" "intercom reply ask-nine"
[ -f "$R/hop-b/ask-nine.md" ] && ok "…and still archives nothing" || bad "pickup --grow archived the brief"

ic_done
