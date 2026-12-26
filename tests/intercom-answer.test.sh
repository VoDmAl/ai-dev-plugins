#!/bin/bash
# intercom-answer.test.sh — an answer finds the session that wrote the letter: on
# this machine, after a restart, on another one; once it is gone it goes on as mail.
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

echo "-- the answer finds the session that wrote the letter (intercom-hitl-via-initiator)"
# Field case (echelon, 2026-10-30): a focused session sent two briefs and waited
# for the answers; both `reply` started the intercom session, which took them, and
# the `pickup` of the session that asked was refused. A reply is addressed to a
# project; the id of the session that wrote the letter travels in the envelope.
mkrepo "$TMP/hop-r" "git@example.com:acme/hop-r.git"
( cd "$TMP/hop-r" && bash "$IC" register --name "hop-r" --describe "answers fixture" >/dev/null 2>&1 )
RI="$VDM_INTERCOM_ROOT/hop-r"; HI="$VDM_INTERCOM_ROOT/hop-a"
env VDX_FOCUSED=1 python3 -c 'import time; time.sleep(1800)' & RF_PID=$!; disown "$RF_PID" 2>/dev/null || true
env VDX_INTERCOM=1 python3 -c 'import time; time.sleep(1800)' & RM_PID=$!; disown "$RM_PID" 2>/dev/null || true
trap 'kill "$LIVE_PID" "$RF_PID" "$RM_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
for _ in 1 2 3 4 5 6 7 8 9 10; do   # until both have exec'd with their environment
  { [ -r "/proc/$RF_PID/environ" ] || ps -wwE -p "$RF_PID" -o command= 2>/dev/null | grep -q 'VDX_FOCUSED=1'; } \
    && { [ -r "/proc/$RM_PID/environ" ] || ps -wwE -p "$RM_PID" -o command= 2>/dev/null | grep -q 'VDX_INTERCOM=1'; } && break
  python3 -c 'import time; time.sleep(0.2)'
done
mksession rf.json "$RF_PID" "$TMP/hop-r" hop-r-focus idle "$SOCKS/b.sock"
mksession rm.json "$RM_PID" "$TMP/hop-r" hop-r-mail  idle "$SOCKS/b.sock"
rfoc()  { ( cd "$TMP/hop-r" && VDX_FOCUSED=1 CLAUDE_CODE_SESSION_ID=sid-hop-r-focus VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" "$@" 2>&1 ); }
rmail() { ( cd "$TMP/hop-r" && VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sid-hop-r-mail VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" "$@" 2>&1 ); }
hopa()  { ( cd "$TMP/hop-a" && CLAUDE_CODE_SESSION_ID=sid-hop-a VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" "$@" 2>&1 ); }
# rbrief <slug>: the focused session of hop-r writes to hop-a, and hop-a answers.
rbrief() { rfoc send hop-a "$1" --title "Brief $1" --body "$B/live.md" >/dev/null; }
ranswer() { hopa reply "$1" --done "done" --ball "nobody — closed"; }

rbrief ra-1
eq "RED: a letter carries the session that wrote it" "$(grep '^from-session:' "$HI/ra-1.md")" "from-session: sid-hop-r-focus"
( cd "$TMP/hop-r" && bash "$IC" send hop-a ra-nosid --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 )
grep -q '^from-session:' "$HI/ra-nosid.md" && bad "a harness that names no session writes no field" "$(grep '^from-session:' "$HI/ra-nosid.md")" || ok "a harness that names no session writes no field"
rmail send hop-a ra-mail --body "$B/live.md" >/dev/null
grep -q '^from-session:' "$HI/ra-mail.md" && bad "an intercom session's letter names no session: the project's intercom session answers for it" "$(grep '^from-session:' "$HI/ra-mail.md")" || ok "an intercom session's letter names no session: the project's intercom session answers for it"
eq "…it still says it came from an intercom session" "$(grep '^session:' "$HI/ra-mail.md")" "session: mail"
rfoc send hop-r ra-note --body "$B/live.md" >/dev/null
grep -q '^from-session:' "$RI/ra-note.md" && bad "a note to the project itself names no session" "$(grep '^from-session:' "$RI/ra-note.md")" || ok "a note to the project itself names no session"
rm -f "$RI/ra-note.md"

out="$(ranswer ra-1)"
eq "RED: the answer carries the session it answers" "$(grep '^for-session:' "$RI/ra-1-outcome.md")" "for-session: sid-hop-r-focus"
eq "…and the session that wrote it, for the way back" "$(grep '^from-session:' "$RI/ra-1-outcome.md")" "from-session: sid-hop-a"
says "RED: the answer is that session's alone" "$out" "the answer to a letter of the session hop-r-focus of \`hop-r\`"
says "RED: …it is the one woken, focused or not" "$out" "→ wake one: hop-r-focus"
eq "…and the only one" "$(printf '%s\n' "$out" | grep -c '→ wake one:')" "1"
says "…with a pointer that says whose it is" "$out" "The answer to a letter of this session"
says_not "RED: …not the intercom session, which is woken first otherwise" "$out" "hop-r-mail"

kill "$RM_PID" 2>/dev/null; rm -f "$SESS/rm.json"
rbrief ra-2
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" CLAUDE_CODE_SESSION_ID=sid-hop-a VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" reply ra-2 --done "done" --ball "nobody — closed" 2>&1 )"
says_not "RED: no intercom session is started for it, though none is live and vdx could start one" "$out" "start it with your shell tool"
says "…the session that wrote the letter is woken" "$out" "→ wake one: hop-r-focus"

jq --argjson ms "$(( (NOW_EPOCH - 300) * 1000 ))" '.statusUpdatedAt = $ms' "$SESS/rf.json" > "$TMP/rf.json" && mv "$TMP/rf.json" "$SESS/rf.json"
rbrief ra-3
out="$(ranswer ra-3)"
says "RED: a session the owner may be at is not woken" "$out" "do not wake here: hop-r-focus is idle for 5 min"
says_not "…nor anybody else in its place" "$out" "→ wake one:"
# The answer to a letter with `waits:` (intercom-hq-wakes-focused, Sidetrack #3, DL #2):
# the session ended its turn on the wait, so the next move is its own. Field case
# 2026-12-04: two answers lay 56 and 15 min, the session idle 4 min when they came.
rfoc send hop-a ra-w --title "Brief ra-w" --body "$B/live.md" --waits "the step waits on it" >/dev/null
out="$(ranswer ra-w)"
says "RED: the answer to a letter with waits: wakes its session, idle 5 min or not" "$out" "→ wake one: hop-r-focus"
says "…saying why the quiet window does not hold it" "$out" "it waits on this answer (\`waits:\` on its letter), so the quiet window does not hold it"
out="$(hopa sent)"
says "RED: sent wakes it too" "$(printf '%s\n' "$out" | grep -A1 'hop-r/ra-w-outcome' | tail -1)" "(it waits on this answer"
says "…and holds the answer to a letter nobody waits on (control)" "$(printf '%s\n' "$out" | grep -A1 'hop-r/ra-3-outcome' | tail -1)" "do not wake here: it is idle for 5 min"
# Under a filter the staged line is the last one, after reply's own lines
# (intercom-wake-bypasses-send, Sidetrack #3, DL #2).
rbrief ra-tail
out="$(hopa reply ra-tail --done "done" --ball "nobody — closed" | tail -1)"
says "RED: reply | tail -1 leaves the staged line, after reply's own" "$out" "✉️  intercom: staged message → "
says "…of this letter" "$out" "/hop-r/ra-tail-outcome.md"
# A session an agent started, which the owner has not joined (Sidetrack #4, DL #2):
# vdx's @vdx_by on its pane, no @vdx_stays. Field case 2026-11-22: a focused session
# started with --detach was pushed by hand with tmux send-keys.
export TMUX_STUB_DIR="$TX"
env VDX_FOCUSED=1 TMUX="$TX/sock,4242,0" TMUX_PANE=%43 python3 -c 'import time; time.sleep(1800)' & RAG_PID=$!; disown "$RAG_PID" 2>/dev/null || true
trap 'kill "$LIVE_PID" "$RF_PID" "$RM_PID" "$RAG_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
for _ in 1 2 3 4 5 6 7 8 9 10; do
  { [ -r "/proc/$RAG_PID/environ" ] || ps -wwE -p "$RAG_PID" -o command= 2>/dev/null | grep -q 'TMUX_PANE=%43'; } && break
  python3 -c 'import time; time.sleep(0.2)'
done
mksession rag.json "$RAG_PID" "$TMP/hop-r" hop-r-agent idle "$SOCKS/b.sock" sid-hop-r-agent
jq --argjson ms "$(( (NOW_EPOCH - 300) * 1000 ))" '.statusUpdatedAt = $ms' "$SESS/rag.json" > "$TMP/rag.json" && mv "$TMP/rag.json" "$SESS/rag.json"
ragent() { ( cd "$TMP/hop-r" && VDX_FOCUSED=1 CLAUDE_CODE_SESSION_ID=sid-hop-r-agent VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" "$@" 2>&1 ); }
hopat() { ( cd "$TMP/hop-a" && PATH="$TP" CLAUDE_CODE_SESSION_ID=sid-hop-a VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" "$@" 2>&1 ); }
printf 'agent\n' > "$TX/panes/43.by"
ragent send hop-a ra-ag1 --title "Brief ra-ag1" --body "$B/live.md" >/dev/null
out="$(hopat reply ra-ag1 --done "done" --ball "nobody — closed")"
says "RED: the answer wakes a session an agent started, idle 5 min or not" "$out" "→ wake one: hop-r-agent"
says "…saying who started it and that nobody sits at it" "$out" "an agent started it (\`@vdx_by\` agent) and the owner has not joined it — nobody sits at it"
out="$(hopat sent)"
says "RED: sent wakes it too" "$(printf '%s\n' "$out" | grep -A1 'hop-r/ra-ag1-outcome' | tail -1)" "(an agent started it"
settopic 43 "шаг очереди"
out="$( cd "$TMP/hop-a" && PATH="$TP" CLAUDE_CODE_SESSION_ID=sid-hop-a VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-r ra-tp1 --topic "шаг очереди" --waits "the fixture waits" --body "$B/live.md" 2>&1 )"
says "RED: a letter on its topic wakes it too" "$out" "→ wake one: hop-r-agent — the focused session on «шаг очереди» — an agent started it"
out="$(hopat sent)"
says "RED: …and sent says the same" "$(printf '%s\n' "$out" | grep -A1 'hop-r/ra-tp1' | tail -1)" "→ wake it with SendMessage"
printf '1\n' > "$TX/panes/43.stays"
ragent send hop-a ra-ag2 --title "Brief ra-ag2" --body "$B/live.md" >/dev/null
out="$(hopat reply ra-ag2 --done "done" --ball "nobody — closed")"
says "RED-guard: one the owner joined (@vdx_stays) is held by the window" "$out" "do not wake here: hop-r-agent is idle for 5 min"
out="$( cd "$TMP/hop-a" && PATH="$TP" CLAUDE_CODE_SESSION_ID=sid-hop-a VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-r ra-tp2 --topic "шаг очереди" --waits "the fixture waits" --body "$B/live.md" 2>&1 )"
says "…a letter on its topic as well" "$out" "do not wake here: hop-r-agent is idle for 5 min"
rm -f "$TX/panes/43.stays" "$TX/panes/43.by"
ragent send hop-a ra-ag3 --title "Brief ra-ag3" --body "$B/live.md" >/dev/null
out="$(hopat reply ra-ag3 --done "done" --ball "nobody — closed")"
says "RED-guard: one started from a terminal (no @vdx_by) is held by the window" "$out" "do not wake here: hop-r-agent is idle for 5 min"
jq '.status = "busy"' "$SESS/rag.json" > "$TMP/rag.json" && mv "$TMP/rag.json" "$SESS/rag.json"
printf 'agent\n' > "$TX/panes/43.by"
ragent send hop-a ra-ag4 --title "Brief ra-ag4" --body "$B/live.md" --waits "the step waits on it" >/dev/null
out="$(hopat reply ra-ag4 --done "done" --ball "nobody — closed")"
# Nobody sits at it, and it shows no sign of the mid-turn hook: told now (Sidetrack #6,
# DL #3; the session that has the hook is in tests/intercom-midturn.test.sh).
says "RED: busy, an agent started it, no mid-turn hook seen there: told now" "$out" "→ wake one: hop-r-agent"
printf '1\n' > "$TX/panes/43.stays"
ragent send hop-a ra-ag5 --title "Brief ra-ag5" --body "$B/live.md" --waits "the step waits on it" >/dev/null
out="$(hopat reply ra-ag5 --done "done" --ball "nobody — closed")"
says "RED-guard: busy holds one the owner joined, waits: or not" "$out" "do not wake here: hop-r-agent is busy: a turn is running"
rm -f "$TX/panes/43.stays"
kill "$RAG_PID" 2>/dev/null; rm -f "$SESS/rag.json" "$TX/panes/43" "$TX/panes/43.by"
rm -f "$RI"/ra-ag*-outcome.md "$RI"/ra-tp*.md "$RI"/ra-w-outcome.md "$RI"/ra-tail-outcome.md "$HI"/ra-ag*.md
# Its launch is not the owner's turn (intercom-session-start-counts-as-user-turn,
# DL #3). The harness marks the prompt of an agent's start human and typed; the
# start line says who started the session, and it stays in the transcript after
# the session closed — as a step of a queue an HQ runs closes itself.
mkrepo "$TMP/hop-w" "git@example.com:acme/hop-w.git"
( cd "$TMP/hop-w" && bash "$IC" register --name "hop-w" --describe "agent-start fixture" >/dev/null 2>&1 )
wstart() { ( cd "$TMP/hop-w" && printf '%s' "$1" | env PATH="$TP" VDX_FOCUSED=1 TMUX="$TX/sock,4242,0" TMUX_PANE=%44 bash "$HOOK" ); }
printf 'agent\n' > "$TX/panes/44.by"
says "RED: the start line of a session an agent started says so" "$(wstart '{"source":"startup"}')" ", started by an agent (\`@vdx_by\` agent)"
says_not "…not at a resume: no prompt of an agent's comes with it" "$(wstart '{"source":"resume"}')" "started by an agent"
wrec() {  # wrec <sessionId> <timestamp> — a closed focused session an agent started: its start line and its launch
  local o
  o="$(wstart '{"source":"startup"}')"
  mkdir -p "$PROJ/hw"
  jq -cn --arg ts "$2" --arg sid "$1" --arg cwd "$TMP/hop-w" --arg out "$o" \
    '{type:"attachment", timestamp:$ts, sessionId:$sid, cwd:$cwd,
      attachment:{type:"hook_success", hookName:"SessionStart:startup", hookEvent:"SessionStart", stdout:$out}}' >> "$PROJ/hw/$1.jsonl"
  turn hw "$1" "$TMP/hop-w" "$2"
}
mksession wpl.json "$LIVE_PID" "$TMP/hop-w" hop-w-plain idle "$SOCKS/b.sock" sid-hop-w-plain
turn hw "sid-hop-w-plain" "$TMP/hop-w" "2026-10-04T10:00:00Z"
wrec sid-hop-w-step "2026-10-04T10:50:00Z"
wsend() { ( cd "$TMP/hop-a" && CLAUDE_CODE_SESSION_ID=self-sid VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-w "$1" --waits "the fixture waits" --body "$B/live.md" 2>&1 ); }
out="$(wsend wl-1)"
says "RED: the launch of a closed session an agent started is not where the owner is" "$out" "→ wake one: hop-w-plain — your last turn in \`hop-w\` was there (2026-10-04T10:00:00Z)"
says_not "…not 'the letter waits for a session no longer live'" "$out" "no longer live"
turn hw "sid-hop-w-step" "$TMP/hop-w" "2026-10-04T10:55:00Z"
out="$(wsend wl-2)"
says "RED-guard: a turn typed there after the launch is the owner's" "$out" "your last turn in \`hop-w\` (2026-10-04T10:55:00Z) was in a session of this machine that is no longer live"
rm -f "$TX/panes/44.by" "$PROJ/hw/sid-hop-w-step.jsonl"
o="$(wstart '{"source":"startup"}')"
says_not "…and a start from a terminal (no @vdx_by) says nothing of it" "$o" "started by an agent"
mkdir -p "$PROJ/hw"
jq -cn --arg cwd "$TMP/hop-w" --arg out "$o" \
  '{type:"attachment", timestamp:"2026-10-04T10:50:00Z", sessionId:"sid-hop-w-own", cwd:$cwd,
    attachment:{type:"hook_success", hookName:"SessionStart:startup", hookEvent:"SessionStart", stdout:$out}}' > "$PROJ/hw/sid-hop-w-own.jsonl"
turn hw "sid-hop-w-own" "$TMP/hop-w" "2026-10-04T10:50:00Z"
out="$(wsend wl-3)"
says "RED-guard: the first turn of a session the owner started is theirs" "$out" "your last turn in \`hop-w\` (2026-10-04T10:50:00Z) was in a session of this machine that is no longer live"
rm -rf "$PROJ/hw" "$VDM_INTERCOM_ROOT/hop-w"; rm -f "$SESS/wpl.json"
unset TMUX_STUB_DIR
jq 'del(.statusUpdatedAt)' "$SESS/rf.json" > "$TMP/rf.json" && mv "$TMP/rf.json" "$SESS/rf.json"

out="$(rmail check)"
says_not "RED: an intercom session's work list leaves the answer out (intercom-work-list-and-deferral)" "$out" "/ra-1-outcome.md"
says "…counting it as an answer to a session still there" "$out" "answers to a session still there"
out="$(rmail check --all)"
says "RED: check --all in another session leaves the answer to its session" "$(tl "$out" ra-1-outcome)" "the answer to a letter of the session hop-r-focus, live here — leave it to that session"
says_not "…offering no take" "$(tl "$out" ra-1-outcome)" "take before work"
out="$(rmail take ra-1-outcome)"; rc=$?
eq "RED: take in another session is refused" "$rc" "1"
says "…naming the live session" "$out" "answers a letter of the session hop-r-focus, live here"
out="$(rmail pickup ra-1-outcome)"; rc=$?
eq "…pickup too" "$rc" "1"
[ -f "$RI/ra-1-outcome.md" ] && ok "…which archives nothing" || bad "…which archives nothing" "archived"
: > "$TMP/vdx.log"
out="$( cd "$TMP/hop-r" && PATH="$VX:$PATH" VDX_INTERCOM=1 bash "$IC" close 2>&1 )"; rc=$?
eq "RED: close does not count it as open" "$rc" "0"
out="$(rfoc check)"
says "RED: in the session it answers it is its own" "$(tl "$out" ra-1-outcome)" "the answer to a letter of this session — yours"
out="$(rfoc take ra-1-outcome)"; rc=$?
eq "RED: …and that session takes it" "$rc" "0"
out="$(hopa sent)"
says "RED: sent wakes that session" "$(printf '%s\n' "$out" | grep -A1 'hop-r/ra-2-outcome' | tail -1)" "the answer to a letter of the session hop-r-focus → wake it with SendMessage"

# The way back: an answer to the answer goes to the session that wrote it.
rfoc reply ra-1-outcome --done "thanks" --ball "nobody — closed" >/dev/null
eq "RED: both ways: the answer to the answer carries hop-a's session" "$(grep '^for-session:' "$HI/ra-1-outcome-outcome.md")" "for-session: sid-hop-a"
mkrepo "$TMP/hop-q" "git@example.com:acme/hop-q.git"
( cd "$TMP/hop-q" && bash "$IC" register --name "hop-q" --describe "a third party" >/dev/null 2>&1 )
rfoc send hop-a ra-4 --body "$B/live.md" >/dev/null
hopa send hop-q ra-relay2 --reply-to hop-a/ra-4 --body "$B/live.md" >/dev/null
grep -q '^for-session:' "$VDM_INTERCOM_ROOT/hop-q/ra-relay2.md" && bad "a relay to a third party carries no session" "$(grep '^for-session:' "$VDM_INTERCOM_ROOT/hop-q/ra-relay2.md")" || ok "a relay to a third party carries no session"
hopa send hop-r ra-4-back --reply-to hop-a/ra-4 --body "$B/live.md" >/dev/null
eq "RED: send --reply-to back to the sender carries it, as reply does" "$(grep '^for-session:' "$RI/ra-4-back.md")" "for-session: sid-hop-r-focus"

# A restart keeps the id: another process and another name are the same holder.
env VDX_FOCUSED=1 python3 -c 'import time; time.sleep(1800)' & RF2_PID=$!; disown "$RF2_PID" 2>/dev/null || true
trap 'kill "$LIVE_PID" "$RF_PID" "$RM_PID" "$RF2_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
kill "$RF_PID" 2>/dev/null; rm -f "$SESS/rf.json"
mksession rf2.json "$RF2_PID" "$TMP/hop-r" hop-r-restarted idle "$SOCKS/b.sock" sid-hop-r-focus
out="$(rmail check --all)"
says "RED: after a restart the same id holds the letter, under its new name" "$(tl "$out" ra-4-back)" "the answer to a letter of the session hop-r-restarted, live here"

# Gone: the letter is ordinary again, no mark to remove.
kill "$RF2_PID" 2>/dev/null; rm -f "$SESS/rf2.json"
python3 -c 'import time; time.sleep(0.2)'
out="$(rmail check)"
says "RED: once its session is gone the answer is an ordinary letter" "$(tl "$out" ra-4-back)" "a session that is gone — an ordinary letter"
says "…and take is offered" "$(tl "$out" ra-4-back)" "take before work"
out="$(rmail take ra-4-back)"; rc=$?
eq "…and works" "$rc" "0"
rmail release ra-4-back >/dev/null
rbrief ra-5
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" CLAUDE_CODE_SESSION_ID=sid-hop-a VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" reply ra-5 --done "done" --ball "nobody — closed" --waits "the fixture waits" 2>&1 )"
says "RED: …and send says so" "$out" "the session that wrote the letter this answers is gone — an ordinary letter"
says "…and goes on as before: the intercom session is started" "$out" "start it with your shell tool"

# On another machine: named from its transcript, like any session elsewhere.
RPROJ="$HOME/.claude/projects/-hop-r"; mkdir -p "$RPROJ"
rtranscript() {  # rtranscript <id> <machine> <timestamp>
  printf '{"hookEvent":"SessionStart","type":"hook_success","content":"[intercom] 🪪 You are `hop-r` on `%s`"}\n{"type":"assistant","timestamp":"%s"}\n' "$2" "$3" > "$RPROJ/$1.jsonl"
}
rtranscript sid-far m-other "2026-10-04T10:30:00.000Z"
printf -- '---\nintercom: v1\nfrom: hop-a\nto: hop-r\ncreated: 2026-10-04T10:40:00Z\nslug: ra-far\nreply-to: hop-a/ra-far-asked\nfor-session: sid-far\nstatus: pending\n---\n\n# Far\n' > "$RI/ra-far.md"
out="$(rmail check --all)"
says "RED: an answer for a session on another machine stays that session's" "$(tl "$out" ra-far)" "a session on \`m-other\`, active 30 min ago — not checked from here; leave it to that session"
out="$(rmail take ra-far)"; rc=$?
eq "…take is refused" "$rc" "1"
says "…naming the machine" "$out" "answers a letter of a session on \`m-other\`"
rtranscript sid-far m-other "2026-10-03T10:30:00.000Z"
out="$(rmail check)"
says "RED: quiet past the presence window it counts as gone" "$(tl "$out" ra-far)" "a session that is gone — an ordinary letter"
rm -f "$RI/ra-far.md" "$RPROJ/sid-far.jsonl"; rmdir "$RPROJ" 2>/dev/null

# Hearing of it, in the session it answers and in the others.
env VDX_FOCUSED=1 python3 -c 'import time; time.sleep(1800)' & RF3_PID=$!; disown "$RF3_PID" 2>/dev/null || true
trap 'kill "$LIVE_PID" "$RF_PID" "$RM_PID" "$RF2_PID" "$RF3_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
mksession rf3.json "$RF3_PID" "$TMP/hop-r" hop-r-focus3 idle "$SOCKS/b.sock" sid-rarr-focus
jq --argjson ms "$(( ($(date -u +%s) - 3600) * 1000 ))" '.startedAt = $ms' "$SESS/rf3.json" > "$TMP/rf3.json" && mv "$TMP/rf3.json" "$SESS/rf3.json"
jq -n --argjson ms "$(( ($(date -u +%s) - 3600) * 1000 ))" '{pid: 1, sessionId: "rarr-plain", startedAt: $ms}' > "$SESS/rarr.json"
rfresh() { printf -- '---\nintercom: v1\nfrom: hop-a\nto: hop-r\ncreated: %s\nslug: %s\nreply-to: hop-a/asked\nfor-session: %s\nstatus: pending\n---\n\n# %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "$1" > "$RI/$1.md"; }
rfresh ra-arr sid-rarr-focus
printf -- '---\nintercom: v1\nfrom: hop-a\nto: hop-r\ncreated: %s\nslug: ra-other\nstatus: pending\n---\n\n# ra-other\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$RI/ra-other.md"
out="$( cd "$TMP/hop-r" && printf '{"session_id":"sid-rarr-focus"}' | VDX_FOCUSED=1 TMPDIR="$TMP/arr-tmp" bash "$REM" 2>&1 )"
says "RED: a focused session with no topic hears of the answer to its letter" "$out" '`ra-arr` from `hop-a`'
says "…named as such" "$out" "in answer to this session's letters"
says "RED: …as this session's work, in this same turn" "$out" "this same turn"
says_not "RED: …not as mail that waits" "$out" "not urgent"
says_not "…and of nothing else" "$out" "ra-other"
out="$( cd "$TMP/hop-r" && printf '{"session_id":"sid-rarr-focus"}' | VDX_FOCUSED=1 TMPDIR="$TMP/arr-tmp" bash "$REM" 2>&1 )"
eq "once, and a focused session hears of nothing else on the next message" "$out" ""
rfresh ra-own rarr-plain
out="$( cd "$TMP/hop-r" && printf '{"session_id":"rarr-plain"}' | TMPDIR="$TMP/arr-tmp" bash "$REM" 2>&1 )"
says "an ordinary session hears of an ordinary letter" "$out" '`ra-other` from `hop-a`'
ctx="$(printf '%s' "$out" | jq -r .hookSpecificOutput.additionalContext 2>/dev/null)"
says "RED: …and of the answer to its own letter, as its work" "$(arrblk "$ctx" "this session's own work")" '`ra-own` from `hop-a`'
says_not "…the ordinary letter not with it" "$(arrblk "$ctx" "this session's own work")" "ra-other"
says "…which stays mail that waits" "$(arrblk "$ctx" "not urgent, and no turn of its own")" '`ra-other` from `hop-a`'
says_not "…without the answer" "$(arrblk "$ctx" "not urgent, and no turn of its own")" "ra-own"
says_not "RED: …not of the answer to another live session's letter" "$out" "ra-arr"

out="$( cd "$TMP/hop-r" && printf '{"session_id":"sid-rarr-focus"}' | VDX_FOCUSED=1 bash "$HOOK" )"
says "RED: a focused session's start line counts the answers to its letters" "$out" "📬 1 answer(s) to this session's letters"
says_not "…and nothing else of the inbox" "$out" "pending message"
out="$( cd "$TMP/hop-r" && printf '{"session_id":"sid-nobody"}' | VDX_FOCUSED=1 bash "$HOOK" )"
says "…with none, it says what wakes it" "$out" "except with an answer to a letter it wrote"
says_not "…and does not call it to the inbox" "$out" "/vdm:intercom check"

kill "$RF3_PID" 2>/dev/null
trap 'kill "$LIVE_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
rm -f "$SESS"/rf*.json "$SESS"/rm.json "$SESS"/rarr.json "$TMP/vdx.log"
rm -rf "$RI" "$VDM_INTERCOM_ROOT/hop-q"
find "$HI" -maxdepth 2 -name 'ra-*' -delete 2>/dev/null

ic_done
