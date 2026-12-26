#!/bin/bash
# intercom-hq.test.sh — a live HQ session: the ordinary sessions are quiet, the wakes
# go there, and letters are its work.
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
ic_no_sessions

echo ""
echo "== a live HQ session: the ordinary sessions are quiet, the wakes go there (hq-session-quiet, DL #2, #4) =="
# Sleepers of its own: the suite's LIVE_PID may be past its 300 s by here, and macOS
# hides a platform binary's environment (`sleep`), so python.
rm -f "$SESS"/*.json; rm -rf "${PROJ:?}"/*
hq_sleeper VDX_HQ=1; HQS_PID="$HQ_SLEEPER"
hq_sleeper; HQW_PID="$HQ_SLEEPER"
hq_sleeper VDX_INTERCOM=1; HQM_PID="$HQ_SLEEPER"
trap 'kill "$LIVE_PID" "$HQS_PID" "$HQW_PID" "$HQM_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
mksock "$SOCKS/hq1.sock"; mksock "$SOCKS/hq2.sock"; mksock "$SOCKS/hq3.sock"
# The physical path: the harness writes that, and this suite's TMP is not one
# (18 of 18 live session files and 26 of 26 transcript directories, 2026-11-03).
HOPB="$(cd "$TMP/hop-b" && pwd -P)"
mksession hq-work.json "$HQW_PID" "$HOPB" hop-b-work idle "$SOCKS/hq1.sock" sid-work
mksession hq-hq.json   "$HQS_PID" "$HOPB" hop-b-hq   idle "$SOCKS/hq2.sock" sid-hq
stamp hq-work.json idle 60; stamp hq-hq.json idle 60

out="$(wake_out hq-wake)"
says "RED: the live list marks it" "$out" "hop-b-hq (idle, hq)"
says "…and only it" "$out" "hop-b-work (idle)"
says "RED: an HQ session idle for 60 min is the one woken" "$out" "→ wake one: hop-b-hq"
says "…and the line says why" "$out" "the HQ session of \`hop-b\`"
says_not "RED: the ordinary session is not" "$out" "→ wake one: hop-b-work"
stamp hq-hq.json busy 60
out="$(wake_out hq-busy)"
says "RED: busy — the owner may be at it, the letter waits" "$out" "do not wake here"
says "…for that session" "$out" "the HQ session of \`hop-b\`, hop-b-hq"
says_not "RED: …and the ordinary one is not woken instead" "$out" "→ wake one"
stamp hq-hq.json idle 60
turn hq "sid-work" "$TMP/hop-b" "2026-10-04T10:59:00Z"
out="$(wake_out hq-turn)"
says "RED: the owner's last turn in an ordinary session does not take the wake back" "$out" "→ wake one: hop-b-hq"
rm -rf "${PROJ:?}"/hq
mksession hq-mail.json "$HQM_PID" "$HOPB" hop-b-mail idle "$SOCKS/hq3.sock" sid-mail
out="$(wake_out hq-mail)"
says "RED: a live intercom session still comes first" "$out" "→ wake one: hop-b-mail"
rm -f "$SESS/hq-mail.json"

out="$(note_out sid-work hq-note)"
says "RED: a note to the project itself wakes nobody: it is for its next session" "$out" "a letter to your own project is a note"
says_not "…neither the HQ session" "$out" "→ wake one"
out="$(VDX_HQ=1 note_out sid-hq hq-note-2)"
says "RED: nor the ordinary one, when the HQ session writes it" "$out" "a letter to your own project is a note"
says_not "…which it would wake by the turn before" "$out" "→ wake one"

( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-work bash "$IC" send hop-a hq-ask --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-a" && CLAUDE_CODE_SESSION_ID=self-sid VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" reply hq-ask --done "done" --ball "nobody — closed" 2>&1 )"
says "RED: an answer to a letter of the ordinary session stays its own" "$out" "the answer to a letter of the session hop-b-work"
says "…and wakes it" "$out" "→ wake one: hop-b-work"

start_of() { ( cd "$TMP/hop-b" && printf '{"session_id":"%s"}' "$1" | CLAUDE_CODE_SESSION_ID="$1" bash "$HOOK" 2>&1 ); }
out="$(start_of sid-work)"
says "RED: the ordinary session's start line says why it is quiet" "$out" "🔕 A live HQ session of this project"
says_not "RED-guard: …and is not told how a focused one ends (focused-close-verdict, DL #3)" "$out" "wrap --done"
says "…who it is, with the machine a sender on the other one reads" "$out" "You are \`hop-b\` on \`$machine\`"
says_not "RED: …no count of letters" "$out" "pending message"
says_not "…nothing it wrote that lies unread" "$out" "📤"
says "RED: an answer to its own letter is still named" "$out" "1 answer(s) to this session's letters"
out="$(VDX_HQ=1 start_of sid-hq)"
says "RED: the HQ session is told of its letters" "$out" "👑 HQ session of \`hop-b\`"
says_not "…and no such line" "$out" "🔕"
out="$(VDX_FOCUSED=1 start_of sid-f)"
says "a focused session keeps its own line" "$out" "🔇 Focused session"
says_not "…not this one" "$out" "🔕"
out="$(VDX_INTERCOM=1 start_of sid-m)"
says "an intercom session keeps its own" "$out" "📮 Intercom session"
says_not "…not this one" "$out" "🔕"

STARTED_MS=$(( $(python3 -c 'import calendar,time; print(calendar.timegm(time.strptime("2026-10-04T10:00:00Z","%Y-%m-%dT%H:%M:%SZ")))') * 1000 ))
jq --argjson ms "$STARTED_MS" '.startedAt = $ms' "$SESS/hq-work.json" > "$SESS/hq-work.tmp" && mv "$SESS/hq-work.tmp" "$SESS/hq-work.json"
mkdir -p "$TMP/hq-tmp"
hq_arrive() { ( cd "$TMP/hop-b" && printf '{"session_id":"sid-work"}' | CLAUDE_CODE_SESSION_ID=sid-work TMPDIR="$TMP/hq-tmp" bash "$REM" 2>&1 ); }
out="$(hq_arrive)"
says "RED: the arrival line names an answer to its own letter" "$out" "Arrived in answer to this session's letters"
says "…that one" "$out" "hq-ask-outcome"
says_not "RED: …no letter that is the HQ session's to read" "$out" "hq-wake"

kill "$HQS_PID" 2>/dev/null
for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$HQS_PID" 2>/dev/null || break; python3 -c 'import time; time.sleep(0.2)'; done
out="$(hq_arrive)"
says "RED: the HQ session closed: a letter it left unread reaches the ordinary one on the next message" "$out" "hq-wake"
out="$(start_of sid-work)"
says "RED: …and the next start line counts again" "$out" "pending message"
says_not "…no longer quiet" "$out" "🔕"
says "RED: …and the next letter wakes the ordinary session" "$(wake_out hq-gone)" "→ wake one: hop-b-work"
kill "$HQW_PID" "$HQM_PID" 2>/dev/null
rm -f "$SESS"/hq-*.json

echo ""
echo "== an active HQ session: letters are its work, its word only for a decision (hq-session-active) =="
# Field case 2026-11-03: two letters with questions for the owner came to a pilot
# project's HQ session, the hook told it «one line that it waits», and the owner got
# «/vdm:intercom check» in place of the questions.
rm -f "$SESS"/*.json; rm -rf "${PROJ:?}"/*
find "$VDM_INTERCOM_ROOT/hop-b" -maxdepth 1 -name '*.md' -delete
hq_sleeper VDX_HQ=1; HAS_PID="$HQ_SLEEPER"
hq_sleeper VDX_INTERCOM=1; HAM_PID="$HQ_SLEEPER"
# An ordinary session, for the holders below: one started as an intercom session
# takes the project's letters from other agents (hq-arrival-intercom-letters), and
# would change what the HQ session counts for a reason the case is not about.
hq_sleeper; HAO_PID="$HQ_SLEEPER"
trap 'kill "$LIVE_PID" "$HAS_PID" "$HAM_PID" "$HAO_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
mksock "$SOCKS/ha1.sock"; mksock "$SOCKS/ha2.sock"
mksession ha-hq.json "$HAS_PID" "$HOPB" hop-b-hq idle "$SOCKS/ha1.sock" sid-hq
stamp ha-hq.json idle 1

out="$(wake_out ha-fresh)"
says "RED: idle for a minute, the HQ session is woken at once" "$out" "→ wake one: hop-b-hq"
says "RED: …and told to handle it" "$out" "You are the HQ session: take it and handle it now"
says "…its word only for a decision" "$out" "only where the answer needs their decision"
says_not "…not that it can wait" "$out" "not urgent"
stamp ha-hq.json shell 1
says "RED: a finished turn with a background task is woken the same" "$(wake_out ha-shell)" "→ wake one: hop-b-hq"
stamp ha-hq.json busy 60
says "busy: the letter waits" "$(wake_out ha-busy)" "do not wake here"
stamp ha-hq.json waiting 60
says "waiting on the owner: the letter waits" "$(wake_out ha-waiting)" "do not wake here"
stamp ha-hq.json idle 1

out="$(note_out sid-work ha-note)"
says "a note from a working session still wakes nobody" "$out" "a letter to your own project is a note"
says_not "…the HQ session least of all" "$out" "→ wake one"
out="$(VDX_INTERCOM=1 note_out sid-mail ha-mail)"
says "RED: a letter the intercom session wrote to its project wakes the HQ session" "$out" "→ wake one: hop-b-hq"
says "…as its work" "$out" "You are the HQ session"
says "…and says who wrote it" "$(grep '^session:' "$VDM_INTERCOM_ROOT/hop-b/ha-mail.md")" "session: mail"
stamp ha-hq.json busy 60
out="$(VDX_INTERCOM=1 note_out sid-mail ha-mail-busy)"
says "…busy, it waits like any other" "$out" "do not wake here"
stamp ha-hq.json idle 1
mksession ha-mail.json "$HAM_PID" "$HOPB" hop-b-mail idle "$SOCKS/ha2.sock" sid-mail
out="$(VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sid-mail note_out sid-mail ha-mail-2)"
says "RED: …and not the intercom session itself, live beside it" "$out" "→ wake one: hop-b-hq"
rm -f "$SESS/ha-mail.json"

# The inbox now: wake_out ha-*, the note, ha-mail, ha-mail-busy, ha-mail-2.
hq_start() { ( cd "$TMP/hop-b" && printf '{"session_id":"sid-hq"}' | VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-hq bash "$HOOK" 2>&1 ); }
hq_count="$(find "$VDM_INTERCOM_ROOT/hop-b" -maxdepth 1 -name '*.md' | wc -l | tr -d ' ')"
out="$(hq_start)"
says "RED: the start line calls it to work" "$out" "/vdm:intercom check now"
says "…in the session itself, not on a list" "$out" "The user sits here. Ask them only where the answer needs their decision"
says "…counting all but the note" "$out" "$((hq_count - 1)) wait now"
says_not "RED: …not a count that calls the owner" "$out" "pending message"
says_not "…and not the rule of the intercom session" "$out" "is not asked in this"
says_not "…nor its name" "$out" "📮"
out="$( cd "$TMP/hop-b" && printf '{"session_id":"sid-f"}' | VDX_HQ=1 VDX_FOCUSED=1 CLAUDE_CODE_SESSION_ID=sid-f bash "$HOOK" 2>&1 )"
says_not "started focused as well, it is focused" "$out" "👑"
says_not "…with no 🧷 line of the HQ session" "$out" "🧷"
out="$( cd "$TMP/hop-b" && printf '{"session_id":"sid-mail"}' | VDX_HQ=1 VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sid-mail bash "$HOOK" 2>&1 )"
says "started intercom as well, it is intercom" "$out" "📮 Intercom session"
says "…with the rule that it does not ask in its pane" "$out" "is not asked in this pane"
says_not "…not this line" "$out" "👑"
says_not "…nor 🧷" "$out" "🧷"
# Ready to break off: said at every HQ start, letters or none (hq-wrap-always-ready, DL #3).
says "RED: an HQ session is told to write what it leaves open in the same turn" "$(hq_start)" "🧷 This HQ session may break off at any moment"
says_not "…an ordinary one is not" "$(start_of sid-work)" "🧷"
mv "$VDM_INTERCOM_ROOT/hop-b" "$VDM_INTERCOM_ROOT/hop-b.aside"; mkdir "$VDM_INTERCOM_ROOT/hop-b"
out="$(hq_start)"
says_not "with an empty inbox the letters line is silent" "$out" "👑"
says "RED: …and this one is not" "$out" "🧷 This HQ session may break off at any moment"
rmdir "$VDM_INTERCOM_ROOT/hop-b" && mv "$VDM_INTERCOM_ROOT/hop-b.aside" "$VDM_INTERCOM_ROOT/hop-b"

# What another session holds is not counted, and neither is a letter released to wait.
N="$VDM_INTERCOM_ROOT/hop-b"
mark_in() { awk -v l="$2" 'NR == 1 { print; print l; next } { print }' "$N/$1.md" > "$N/$1.tmp" && mv "$N/$1.tmp" "$N/$1.md"; }
mark_in ha-mail-busy "deferred: 2026-10-04T11:00:00Z waits for something"
mark_in ha-mail-2 "taken: other-machine/hop-b-x 2026-10-04T11:00:00Z"
mksession ha-holder.json "$HAO_PID" "$HOPB" hop-b-holder idle "$SOCKS/ha2.sock" sid-holder
mark_in ha-mail "taken: $machine/hop-b-holder session:sid-holder 2026-10-04T11:00:00Z"
says "RED: …one released, one held on another machine, one by a live session: not waiting for it" "$(hq_start)" "$((hq_count - 4)) wait now"
says "…a mark whose session is gone counts" "$(rm -f "$SESS/ha-holder.json"; hq_start)" "$((hq_count - 3)) wait now"
note_out sid-work ha-note-q >/dev/null
mark_in ha-note-q "ask: owner"
says "a question written here is no note: it counts" "$(hq_start)" "$((hq_count - 2)) wait now"
mark_in ha-shell "taken: $machine/hop-b-hq 2026-10-04T11:00:00Z"
says "…and so does what this session took itself" "$(hq_start)" "$((hq_count - 2)) wait now"
mksession ha-asker.json "$HAO_PID" "$HOPB" hop-b-asker idle "$SOCKS/ha2.sock" sid-asker
mark_in ha-busy "for-session: sid-asker"
says "the answer to a letter of a session still here: not waiting for it" "$(hq_start)" "$((hq_count - 3)) wait now"
env VDX_FOCUSED=1 TMUX="$TX/sock,4242,0" TMUX_PANE=%9 python3 -c 'import time; time.sleep(1800)' & HAF_PID=$!; disown "$HAF_PID" 2>/dev/null || true
trap 'kill "$LIVE_PID" "$HAS_PID" "$HAM_PID" "$HAO_PID" "$HAF_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
for _ in 1 2 3 4 5 6 7 8 9 10; do
  { [ -r "/proc/$HAF_PID/environ" ] || ps -wwE -p "$HAF_PID" -o command= 2>/dev/null | grep -q 'TMUX_PANE=%9'; } && break
  python3 -c 'import time; time.sleep(0.2)'
done
settopic 9 "ha topic"
mksession ha-focus.json "$HAF_PID" "$HOPB" hop-b-focus idle "$SOCKS/ha2.sock" sid-focus
mark_in ha-waiting 'topic: "ha topic"'
says "a letter on the topic of a live focused session: not waiting for it" "$(TMUX_STUB_DIR="$TX" PATH="$TP" hq_start)" "$((hq_count - 4)) wait now"
kill "$HAF_PID" 2>/dev/null
rm -f "$SESS/ha-asker.json" "$SESS/ha-focus.json"

hq_check() { ( cd "$TMP/hop-b" && VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-hq bash "$IC" check 2>&1 ); }
out="$(hq_check)"
says "RED: check marks the note" "$out" "a note this project left for its next working session"
says_not "RED: …and offers no pickup of it" "$out" "pickup: /vdm:intercom pickup ha-note"$'\n'
says "…a letter from another agent is taken as ever" "$out" "take before work: /vdm:intercom take ha-fresh"
says "the user sits here: a question is put to them in this session" "$out" "a question for the user: put it to them now"
out="$( cd "$TMP/hop-b" && VDX_HQ=1 VDX_FOCUSED=1 CLAUDE_CODE_SESSION_ID=sid-f bash "$IC" check 2>&1 )"
says_not "started focused as well, check is a focused session's" "$out" "a note this project left"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-work bash "$IC" check 2>&1 )"
says_not "an ordinary session sees no such mark" "$out" "a note this project left"
says "…and may pick the note up" "$out" "pickup: /vdm:intercom pickup ha-note"

# The arrival line: this session started before all these letters.
jq --argjson ms "$STARTED_MS" '.startedAt = $ms' "$SESS/ha-hq.json" > "$SESS/ha-hq.tmp" && mv "$SESS/ha-hq.tmp" "$SESS/ha-hq.json"
hq_arrive_hq() { ( cd "$TMP/hop-b" && printf '{"session_id":"sid-hq"}' | VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-hq TMPDIR="$TMP/ha-tmp" bash "$REM" 2>&1 ); }
mkdir -p "$TMP/ha-tmp" "$TMP/ha-tmp2"
VDX_INTERCOM=1 note_out sid-mail ha-mail-3 >/dev/null
out="$(hq_arrive_hq)"
says "RED: the arrival line says letters are its work" "$out" "letters are this HQ session's work"
says "RED: …take each in this same turn" "$out" "in this same turn take each one and handle it"
says "…the letter named" "$out" "ha-fresh"
says "…and one the intercom session wrote" "$out" "ha-mail-3"
says "…its word only for a decision" "$out" "only where the answer needs their decision"
says_not "RED: …not a line that it waits" "$out" "one line that it waits"
says_not "RED: …and not the note" "$out" "\`ha-note\`"
says "…a question written here it does name" "$out" "\`ha-note-q\`"
out="$( cd "$TMP/hop-b" && printf '{"session_id":"sid-hq"}' | CLAUDE_CODE_SESSION_ID=sid-hq TMPDIR="$TMP/ha-tmp2" bash "$REM" 2>&1 )"
says "a session that is not HQ keeps the old line" "$out" "one line that it waits"

# The intercom session's letters are its own (hq-arrival-intercom-letters). The
# owner's model (2026-11-17): a letter from another agent with no question for the
# owner is the intercom session's — live here, or started by the sender, which
# since vdm 2.83.0 needs no key, only a vdx holding the machine limit. The HQ
# session keeps questions for the owner, answers to its own letters and letters an
# intercom session wrote here. Same rule as send's, so the same vdx decides both.
hq_waits() { hq_start | sed -n 's/.* \([0-9][0-9]*\) wait now.*/\1/p'; }
w_novdx="$(hq_waits)"; w_vdx="$(PATH="$VX:$PATH" hq_waits)"
[ -n "$w_novdx" ] && [ -n "$w_vdx" ] && [ "$w_vdx" -lt "$w_novdx" ] \
  && ok "RED: a vdx that would start the intercom session — 👑 counts fewer ($w_vdx of $w_novdx)" \
  || bad "RED: a vdx that would start the intercom session — 👑 counts fewer" "no vdx: [$w_novdx], with vdx: [$w_vdx]"
( cd "$TMP/hop-a" && env -u CLAUDE_CODE_SESSION_ID bash "$IC" send hop-b ha-agent-late --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 )
( cd "$TMP/hop-a" && env -u CLAUDE_CODE_SESSION_ID bash "$IC" send hop-b ha-ask-late --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 )
mark_in ha-ask-late "ask: owner"
VDX_INTERCOM=1 note_out sid-mail ha-mail-late >/dev/null
out="$(PATH="$VX:$PATH" hq_arrive_hq)"
says_not "RED: a letter from another agent goes to the intercom session — the HQ arrival line does not name it" "$out" "ha-agent-late"
says "…a question for the owner it does" "$out" "ha-ask-late"
says "…and a letter an intercom session wrote to this project" "$out" "ha-mail-late"
( cd "$TMP/hop-a" && env -u CLAUDE_CODE_SESSION_ID bash "$IC" send hop-b ha-agent-novdx --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 )
says "with no vdx to start one, such a letter is the HQ session's, as before" "$(hq_arrive_hq)" "ha-agent-novdx"
mksession ha-mail.json "$HAM_PID" "$HOPB" hop-b-mail idle "$SOCKS/ha2.sock" sid-mail
( cd "$TMP/hop-a" && env -u CLAUDE_CODE_SESSION_ID bash "$IC" send hop-b ha-agent-live --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 )
( cd "$TMP/hop-a" && env -u CLAUDE_CODE_SESSION_ID bash "$IC" send hop-b ha-ask-live --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 )
mark_in ha-ask-live "ask: owner"
out="$(hq_arrive_hq)"
says "the canary: the question beside it is named" "$out" "ha-ask-live"
says_not "RED: …nor while an intercom session lives here, vdx or not" "$out" "ha-agent-live"
rm -f "$SESS/ha-mail.json"

# A letter for a time arrives at its time (intercom-work-list-and-deferral, DL #10).
# Field case 2026-12-04, the vault's HQ: a note to itself for six days ahead was named
# by the arrival line as this turn's work, while the start line and open-set passed
# it over — two copies of one rule that had parted.
w_before="$(hq_waits)"
at_iso="$(python3 -c 'import datetime; print((datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=1)).strftime("%Y-%m-%dT%H:%MZ"))')"
due_epoch="$(python3 -c 'import time; print(int(time.time()) + 2 * 86400)')"
( cd "$TMP/hop-b" && VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-hq bash "$IC" send hop-b ha-dated --at "$at_iso" --body "$B/live.md" >/dev/null 2>&1 )
eq "the canary: the HQ session's letter for a time is there" "$(grep -c '^wake-at: ' "$VDM_INTERCOM_ROOT/hop-b/ha-dated.md" 2>/dev/null)" "1"
eq "…and the start line does not count it" "$(hq_waits)" "$w_before"
eq "RED: before its time the HQ arrival line is silent — nothing else came" "$(hq_arrive_hq)" ""
out="$(VDM_INTERCOM_NOW="$due_epoch" hq_arrive_hq)"
says "RED: …from its time it does, as this session's work" "$out" "ha-dated"
says "…in the HQ block" "$out" "letters are this HQ session's work"
eq "…once" "$(VDM_INTERCOM_NOW="$due_epoch" hq_arrive_hq)" ""
rm -f "$VDM_INTERCOM_ROOT/hop-b/ha-dated.md"

# `ask` with nobody to ask through: the owner sits here.
( cd "$TMP/hop-a" && env -u CLAUDE_CODE_SESSION_ID bash "$IC" send hop-b ha-orphan --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-hq bash "$IC" ask ha-orphan --question "What now?" 2>&1 )"; rc=$?
eq "ask in an HQ session with nobody to ask through: nothing sent" "$rc" "3"
says "RED: …it asks the user here" "$out" "You are the HQ session and the user sits here"
says_not "RED: …not by a list at its own HQ" "$out" "one line on their list at HQ"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-work bash "$IC" ask ha-orphan --question "What now?" 2>&1 )"
says "elsewhere the list at HQ stays" "$out" "one line on their list at HQ"

kill "$HAS_PID" "$HAM_PID" "$HAO_PID" 2>/dev/null
rm -f "$SESS"/ha-*.json

ic_done
