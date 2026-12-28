#!/bin/bash
# intercom-live.test.sh — whom a letter wakes: live sessions, where the owner
# typed last, focused and intercom sessions, the other machine; what the sender sees.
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
# What hop-b has sent and nobody has picked up, for its outbox.
( cd "$TMP/hop-b" && bash "$IC" send hop-c relay-two --title "What B adds" >/dev/null 2>&1 )
ic_need "hop-c/relay-two is there" [ -s "$VDM_INTERCOM_ROOT/hop-c/relay-two.md" ]

echo ""
echo "== delivery is not receipt: live sessions, the sender's view, the receipt =="
# Field case (hq → product, 2026-09-14): a reply lay unread while the
# recipient's session was alive and working; a brief beside it lay for three
# days; the sender counted both as delivered. Measured on the whole store
# 2026-09-24: ~110 letters unpicked, 20 of them from one sender, the oldest 19
# days — and `check` shows only what came IN.

out="$( cd "$TMP/hop-a" && CLAUDE_CODE_SESSION_ID=self-sid bash "$IC" send hop-b body-live --waits "the fixture waits" --title "Wake up" --body "$B/live.md" 2>&1 )"; rc=$?
eq "send still succeeds with live sessions around" "$rc" "0"
says "a live session of the recipient is named" "$out" "hop-b-11 (idle)"
says "…a busy one is listed too" "$out" "hop-b-22 (busy)"
says "…and the tool that wakes it" "$out" "SendMessage"
says "the pointer's first line names the slug and the sender" "$out" '📬 intercom: `body-live` from `hop-a` — Wake up'
says "…and says the mail waits behind the user's steps (a woken session may be mid-handoff)" "$out" "the user's pending steps come first"
says_not "a dead pid is not a live session" "$out" "hop-b-dead"
says_not "a session without its socket is not live" "$out" "hop-b-nosock"
says_not "a sync-conflict copy from another machine is not live" "$out" "hop-b-conflict"
says_not "the caller's own session is never woken" "$out" "hop-b-self"
says_not "a sibling directory sharing the prefix is someone else" "$out" "hop-b2-sibling"

out="$( cd "$TMP/hop-a" && bash "$IC" send hop-b body-scaffold --waits "the fixture waits" --title "Later" 2>&1 )"
says "a scaffold is woken only after its body is written" "$out" "once the body is written"

out="$( cd "$TMP/hop-a" && bash "$IC" send hop-c body-nolive --waits "the fixture waits" --body "$B/live.md" 2>&1 )"
says_not "no live session of the recipient ⇒ no wake line, as before" "$out" "SendMessage"

mv "$SESS" "$SESS.off"
out="$( cd "$TMP/hop-a" && bash "$IC" send hop-b body-nosess --waits "the fixture waits" --body "$B/live.md" 2>&1 )"; rc=$?
eq "a harness that keeps no session files ⇒ send works as before" "$rc" "0"
says_not "…and says nothing about waking" "$out" "SendMessage"
mv "$SESS.off" "$SESS"

# A session opened in a separate repo NESTED inside another belongs to the
# inner one: the longest registered checkout wins.
mkrepo "$TMP/hop-b/nested" "git@example.com:acme/nested.git"
( cd "$TMP/hop-b/nested" && bash "$IC" register --name "nested" --describe "a repo inside hop-b" >/dev/null 2>&1 )
mksession nested.json "$LIVE_PID" "$TMP/hop-b/nested" nested-44 idle "$SOCKS/c.sock"
out="$( cd "$TMP/hop-a" && bash "$IC" send hop-b body-nest --waits "the fixture waits" --body "$B/live.md" 2>&1 )"
says_not "a session in a nested repo is not the outer repo's" "$out" "nested-44"
out="$( cd "$TMP/hop-a" && bash "$IC" send nested body-nest2 --waits "the fixture waits" --body "$B/live.md" 2>&1 )"
says "…it is the nested repo's" "$out" "nested-44"
rm -f "$SESS/nested.json"

echo "-- the receipt"
out="$( cd "$TMP/hop-b" && bash "$IC" pickup body-live 2>&1 )"
says "pickup offers a receipt to the sender's live session" "$out" "hop-a-33"
says "…with a text that names the letter and who took it" "$out" '✅ intercom: `body-live` picked up by `hop-b`'
# A receipt starts a turn in the sender's session. Measured 2026-12-27 over 23 days of
# transcripts: 35 of the 43 sent told it of a letter nobody's work waited on
# (intercom-wake-bypasses-send, DL #3). The sender sees the outcome in `sent`.
( cd "$TMP/hop-a" && bash "$IC" send hop-b quiet-one --body "$B/live.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" pickup quiet-one 2>&1 )"
says "control: a letter nobody waits on is archived" "$out" "archived"
says_not "RED: …and offers no receipt" "$out" "receipt"
says_not "RED: …nor names a session of the sender to write to" "$out" "hop-a-33"
( cd "$TMP/hop-c" && bash "$IC" send hop-b from-c --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-b" && bash "$IC" pickup from-c 2>&1 )"
says_not "a sender with no live session gets no receipt line" "$out" "SendMessage"

echo "-- the sender's view"
# A letter from hop-a written two weeks ago, still lying in hop-c's inbox.
mkdir -p "$VDM_INTERCOM_ROOT/hop-c"
printf -- '---\nintercom: v1\nfrom: hop-a\nto: hop-c\ncreated: 2026-09-10T08:00:00Z\nslug: old-one\nstatus: new\n---\n\n# An old one\n' \
  > "$VDM_INTERCOM_ROOT/hop-c/old-one.md"
# A note to self is counted by check, not by sent.
mkdir -p "$VDM_INTERCOM_ROOT/hop-a"
printf -- '---\nfrom: hop-a\ncreated: 2026-09-01T08:00:00Z\n---\n\n# Note to self\n' > "$VDM_INTERCOM_ROOT/hop-a/self-note.md"
out="$( cd "$TMP/hop-a" && VDM_INTERCOM_TODAY=2026-09-24 bash "$IC" sent 2>&1 )"
says "sent lists a letter still lying in someone's inbox" "$out" "hop-c/old-one"
says "…with its age in days" "$out" "14d  hop-c/old-one"
says "…whatever its status value says (new is not picked up)" "$out" "An old one"
says "…and a recipient who can be woken now" "$(printf '%s\n' "$out" | grep 'live now:' | head -1)" "hop-b-11"
says "…with the same pointer as send, user's steps first" "$(printf '%s\n' "$out" | grep 'live now:' | head -1)" "the user's pending steps come first"
says "…or that nobody can be" "$out" "no live session"
says_not "a picked-up letter is not listed" "$out" "hop-b/body-live"
says_not "a note to self is not listed" "$out" "self-note"
first="$(printf '%s\n' "$out" | grep -m1 '•')"
says "oldest first" "$first" "old-one"
out="$( cd "$TMP/hop-b" && bash "$IC" outbox 2>&1 )"
says "outbox is the same command" "$out" "📤 intercom"

# A letter archived between the listing and the read (vorobyev.name,
# 2026-10-23): macOS awk stops at a file it cannot open, and every letter after
# it dropped out of the list, which reads as picked up. An unreadable file takes
# the same path with no race to win.
GONE="$VDM_INTERCOM_ROOT/hop-b/aaa-gone.md"
printf -- '---\nfrom: hop-a\ncreated: 2026-09-20T08:00:00Z\n---\n\n# Gone mid-pass\n' > "$GONE"
chmod 000 "$GONE"
if [ -r "$GONE" ]; then
  bad "control: an unreadable letter cannot be read here" "readable after chmod 000 — the test below proves nothing"
else
  out="$( cd "$TMP/hop-a" && VDM_INTERCOM_TODAY=2026-09-24 bash "$IC" sent 2>&1 )"
  says "RED: a letter that cannot be opened does not cut the list short" "$out" "hop-c/old-one"
  says_not "…and is not listed itself" "$out" "aaa-gone"
fi
chmod 600 "$GONE"; rm -f "$GONE"

echo "-- one session wakes: where the owner typed last (wake-one-machine DL #3)"
# A project lives in sessions on two machines, and cross-session messages reach
# only this one. Waking every live session here sent the work wherever the
# SENDER happened to sit. The harness writes `turnOrigin: "human"` on every turn
# the owner typed — through a terminal from another machine too, which keyboard
# idle time cannot tell — and `projects/` travels between the machines.
out="$(wake_out one-nodata)"
says "RED: with no turn of the owner's anywhere, one session is woken, not each" "$out" "→ wake one:"
eq "…exactly one" "$(printf '%s\n' "$out" | grep -c '→ wake one:')" "1"
says "…and the line says why" "$out" "no turn of yours"
turn hb "sid-hop-b-11" "$TMP/hop-b" "2026-10-04T09:00:00Z"
turn hb "sid-hop-b-22" "$TMP/hop-b/sub" "2026-10-04T08:00:00Z"
out="$(wake_out one-latest)"
says "RED: the live session the owner typed into last is the one woken" "$out" "→ wake one: hop-b-11"
says "…named as where the owner's last turn was" "$out" "your last turn in \`hop-b\`"
turn hb "sid-hop-b-22" "$TMP/hop-b/sub" "2026-10-04T10:30:00Z" peer
out="$(wake_out one-peer)"
says "RED: a turn another session started is not the owner's" "$out" "→ wake one: hop-b-11"
turn hb-2 "sid-sibling" "$TMP/hop-b-2" "2026-10-04T10:40:00Z"
out="$(wake_out one-sibling)"
says "RED: a sibling directory's transcript is someone else's" "$out" "→ wake one: hop-b-11"
turn hb "sid-elsewhere" "$TMP/hop-b" "2026-10-03T20:00:00Z"
out="$(wake_out one-stale)"
says "RED: a turn elsewhere older than the window is not presence" "$out" "→ wake one: hop-b-11"
turn hb "sid-elsewhere" "$TMP/hop-b" "2026-10-04T10:00:00Z"
out="$(wake_out one-elsewhere)"; rc=$?
eq "send succeeds when the owner is elsewhere" "$rc" "0"
says "RED: the owner's last turn in a session not on this machine — nobody is woken here" "$out" "do not wake here"
says_not "…no wake line" "$out" "→ wake one:"
says "…and the letter is said to wait for that session" "$out" "waits for it"
out="$( cd "$TMP/hop-a" && VDM_INTERCOM_NOW="$NOW_EPOCH" VDM_INTERCOM_TODAY=2026-10-04 bash "$IC" sent 2>&1 )"
says "RED: sent follows the same rule" "$out" "do not wake here"
rm -f "$PROJ/hb/sid-elsewhere.jsonl"
# One conversation open on BOTH machines (measured 2026-10-04: one agent's two
# sessions shared a sessionId and its transcript, written from both sides, and
# each machine read "your last turn was here"). The session file is the one
# thing each machine keeps to itself: a turn typed here moves this session's
# statusUpdatedAt. A live session whose status last moved before the turn did
# not take it — it was typed into the same conversation elsewhere.
jq '.statusUpdatedAt = 1759568400000' "$SESS/live-b.json" > "$SESS/live-b.tmp" && mv "$SESS/live-b.tmp" "$SESS/live-b.json"  # 2025-10-04T09:00:00Z — before the turn
turn hb "sid-hop-b-11" "$TMP/hop-b" "2026-10-04T10:20:00Z"
out="$(wake_out one-shared)"
says "RED: the same conversation, its status older than the last turn — typed elsewhere, nobody woken here" "$out" "do not wake here"
jq '.statusUpdatedAt = 1791109205000' "$SESS/live-b.json" > "$SESS/live-b.tmp" && mv "$SESS/live-b.tmp" "$SESS/live-b.json"  # 2026-10-04T10:20:05Z — just after
out="$(wake_out one-shared-here)"
says "…and with its status moved at the turn, it is this machine's" "$out" "→ wake one: hop-b-11"
# A Syncthing copy of a transcript is not a session: its newer turn must not
# send the letter waiting for a session that does not exist.
turn hb "sid-hop-b-11.sync-conflict-20261004-161533-ABCDEFG" "$TMP/hop-b" "2026-10-04T10:50:00Z"
out="$(wake_out one-conflict)"
says "RED: a sync-conflict copy of a transcript is not where the owner is" "$out" "→ wake one: hop-b-11"
rm -f "$PROJ/hb/sid-hop-b-11.sync-conflict-20261004-161533-ABCDEFG.jsonl"
# The owner moves the transcripts to an encrypted volume and leaves a link at the
# old path (intercom-find-symlinked-projects, 2026-11-16). find does not follow a
# link that is itself the starting point: both walks that start at projects/ came
# back empty, with no error. The same transcripts, read through a link and
# directly, must give the same answer; the direct read is the control.
LINKCFG="$TMP/linkcfg"; mkdir -p "$LINKCFG"; ln -s "$PROJ" "$LINKCFG/projects"
icfn() { ( export VDM_INTERCOM_NOW="$NOW_EPOCH"; . "$(dirname "$IC")/intercom-common.sh" 2>/dev/null; "$@" ); }
direct="$(icfn intercom_owner_turns hop-b)"
[ -n "$direct" ] && ok "control: the owner's turns are found in projects/ itself" || bad "control: the owner's turns are found in projects/ itself" "empty"
eq "RED: …and the same through a link at projects/" "$(CLAUDE_CONFIG_DIR="$LINKCFG" icfn intercom_owner_turns hop-b)" "$direct"
# Its fixture directory `hb` is not the name the harness derives from hop-b's
# path, so this is the walk that starts at projects/ itself.
direct="$(icfn intercom_seen_elsewhere hop-b)"
[ -n "$direct" ] && ok "control: a session not of this machine is seen in projects/ itself" || bad "control: a session not of this machine is seen in projects/ itself" "empty"
eq "RED: …and the same through a link at projects/" "$(CLAUDE_CONFIG_DIR="$LINKCFG" icfn intercom_seen_elsewhere hop-b)" "$direct"
rm -rf "$LINKCFG"
mksession live-a2.json "$LIVE_PID" "$TMP/hop-a" hop-a-34 idle "$SOCKS/a.sock"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-x VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" pickup one-latest 2>&1 )"
eq "RED: the receipt goes to one session of the sender, not each" "$(printf '%s\n' "$out" | grep -c '→ send a receipt to one:')" "1"
rm -f "$SESS/live-a2.json"

echo "-- a focused session is off the radar (focused-session-quiet)"
# The owner, 2026-10-08: a session started with `vdx ai --focused` is not woken
# and not called to its inbox. Field case the same day: a session opened as
# "isolated, without intercom" was woken twice, being where the owner typed
# last. The flag is read from the session's process environment — a python
# sleeper here, because macOS hides a platform binary's environment (`sleep`).
env VDX_FOCUSED=1 python3 -c 'import time; time.sleep(1800)' & FOC_PID=$!; disown "$FOC_PID" 2>/dev/null || true
trap 'kill "$LIVE_PID" "$FOC_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
for _ in 1 2 3 4 5 6 7 8 9 10; do   # until the process has exec'd with its environment
  { [ -r "/proc/$FOC_PID/environ" ] || ps -wwE -p "$FOC_PID" -o command= 2>/dev/null | grep -q 'VDX_FOCUSED=1'; } && break
  python3 -c 'import time; time.sleep(0.2)'
done
mksession foc-b.json "$FOC_PID" "$TMP/hop-b" hop-b-focus idle "$SOCKS/b.sock"
out="$(wake_out foc-hidden)"
says_not "RED: a focused session is not listed among the live ones" "$out" "hop-b-focus"
turn hb "sid-hop-b-focus" "$TMP/hop-b" "2026-10-04T10:55:00Z"
out="$(wake_out foc-last-turn)"
says_not "RED: the owner's last turn in a focused session here does not make the letter wait" "$out" "do not wake here"
says "…the turn before it decides" "$out" "→ wake one: hop-b-11"
out="$( cd "$TMP/hop-a" && VDM_INTERCOM_NOW="$NOW_EPOCH" VDM_INTERCOM_TODAY=2026-10-04 bash "$IC" sent 2>&1 )"
says_not "RED: sent does not offer a focused session either" "$out" "hop-b-focus"
mkdir -p "$TMP/hop-c"
mksession foc-c.json "$FOC_PID" "$TMP/hop-c" hop-c-focus idle "$SOCKS/c.sock"
out="$( cd "$TMP/hop-a" && bash "$IC" send hop-c foc-only --waits "the fixture waits" --body "$B/live.md" 2>&1 )"
says_not "RED: a recipient whose only live session is focused — no live list" "$out" "live session(s)"
says_not "…and nothing to wake" "$out" "SendMessage"
rm -f "$SESS/foc-b.json" "$SESS/foc-c.json" "$PROJ/hb/sid-hop-b-focus.jsonl" "$VDM_INTERCOM_ROOT"/hop-c/foc-only.md
kill "$FOC_PID" 2>/dev/null

echo "-- none live here is not none anywhere (intercom-session-wake DL #1, #2)"
# Field case 2026-10-20: `sent` said "no live session — it waits for their next
# check" for a recipient whose session had been open on the owner's other
# machine for two days, its transcript written that minute. The session-start
# line names the machine, the harness keeps that line in the transcript as a
# hook record, and the transcript travels. The record is made from the real
# hook's output, with this machine swapped for the other one.
hookrec() {  # hookrec <dir> <sessionId> <cwd> <timestamp> <machine> [focused] — the session-start record
  local o
  o="$( cd "$3" && printf '{}' | env ${6:+VDX_FOCUSED=1} bash "$HOOK" )"
  o="${o//on \`$machine\`/on \`$5\`}"
  mkdir -p "$PROJ/$1"
  jq -cn --arg ts "$4" --arg sid "$2" --arg cwd "$3" --arg out "$o" \
    '{type:"attachment", timestamp:$ts, sessionId:$sid, cwd:$cwd,
      attachment:{type:"hook_success", hookName:"SessionStart:startup", hookEvent:"SessionStart", stdout:$out}}' \
    >> "$PROJ/$1/$2.jsonl"
}
sent_c() { ( cd "$TMP/hop-a" && VDM_INTERCOM_NOW="$NOW_EPOCH" VDM_INTERCOM_TODAY=2026-10-04 bash "$IC" sent 2>&1 ) | grep -A1 'hop-c/old-one' | tail -1; }
out="$(sent_c)"
says "with no transcript anywhere, nobody is said to be live — on this machine or another" "$out" "none active on another in the last 12 h"
hookrec hc "sid-c-far" "$TMP/hop-c" "2026-10-04T08:00:00Z" m-other
turn hc "sid-c-far" "$TMP/hop-c" "2026-10-04T10:57:00Z"
out="$(sent_c)"
says "RED: a session on the other machine is named with how long ago it was active" "$out" "on \`m-other\` one was active 3 min ago"
says "…as one that cannot be woken from here" "$out" "cannot be woken from here"
says_not "…not as 'no live session — it waits for their next check'" "$out" "no live session — it waits"
out="$( cd "$TMP/hop-a" && VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-c far-one --waits "the fixture waits" --body "$B/live.md" 2>&1 )"
says "RED: send says the same, where it used to say nothing" "$out" "📣 no live session on this machine — on \`m-other\`"
rm -f "$VDM_INTERCOM_ROOT/hop-c/far-one.md"
hookrec hc "sid-c-far" "$TMP/hop-c" "2026-10-04T10:58:00Z" m-other focused
turn hc "sid-c-far" "$TMP/hop-c" "2026-10-04T10:58:30Z"
out="$(sent_c)"
says "RED: the last start of that session decides — a focused one is named as focused" "$out" "a focused one was active 1 min ago"
rm -f "$PROJ/hc/sid-c-far.jsonl"
hookrec hc "sid-c-here" "$TMP/hop-c" "2026-10-04T10:00:00Z" "$machine"
turn hc "sid-c-here" "$TMP/hop-c" "2026-10-04T10:59:00Z"
out="$(sent_c)"
says "a transcript from this machine whose session is not live is a closed one — not named" "$out" "none active on another"
rm -f "$PROJ/hc/sid-c-here.jsonl"
# A quote of the start line in a conversation is not a start of the session:
# the record sits inside an escaped string there.
rec="$(hookrec hc q "$TMP/hop-c" "2026-10-04T10:00:00Z" m-other && cat "$PROJ/hc/q.jsonl")"; rm -f "$PROJ/hc/q.jsonl"
jq -cn --arg c "$rec" --arg cwd "$TMP/hop-c" '{type:"user", timestamp:"2026-10-04T10:56:00Z", sessionId:"sid-c-quote", cwd:$cwd, message:{role:"user", content:$c}}' \
  > "$PROJ/hc/sid-c-quote.jsonl"
out="$(sent_c)"
says "RED: a session whose transcript only quotes the start line — its machine is not recorded" "$out" "its machine is not recorded"
says "…but it is still named as active 4 min ago" "$out" "transcript 4 min ago"
rm -f "$PROJ/hc/sid-c-quote.jsonl"
hookrec hc "sid-c-old" "$TMP/hop-c" "2026-10-03T20:00:00Z" m-other
out="$(sent_c)"
says "activity older than the window is not named" "$out" "none active on another"
rm -rf "$PROJ/hc"
# The owner's last turn in a session not on this machine: the wait line names it.
hookrec hb "sid-elsewhere" "$TMP/hop-b" "2026-10-04T09:00:00Z" m-other
turn hb "sid-elsewhere" "$TMP/hop-b" "2026-10-04T10:58:00Z"
out="$(wake_out far-wait)"
says "RED: the session the letter waits for is named by its machine" "$out" "was in a session on \`m-other\` — the letter waits for it"
rm -f "$PROJ/hb/sid-elsewhere.jsonl" "$VDM_INTERCOM_ROOT/hop-b/far-wait.md"
# An intercom session's first turn is its launch: vdx passes /vdm:intercom, and the
# harness marks it human (intercom-session-stays, Sidetrack #1; 59 of 59 intercom
# transcripts of three days, 2026-11-08).
mailrec() {  # mailrec <sessionId> <timestamp> <machine> — an intercom session's start record and its launch
  local o
  o="$( cd "$TMP/hop-b" && printf '{}' | VDX_INTERCOM=1 bash "$HOOK" )"
  o="${o//on \`$machine\`/on \`$3\`}"
  mkdir -p "$PROJ/hb"
  jq -cn --arg ts "$2" --arg sid "$1" --arg cwd "$TMP/hop-b" --arg out "$o" \
    '{type:"attachment", timestamp:$ts, sessionId:$sid, cwd:$cwd,
      attachment:{type:"hook_success", hookName:"SessionStart:startup", hookEvent:"SessionStart", stdout:$out}}' >> "$PROJ/hb/$1.jsonl"
  jq -cn --arg ts "$2" --arg sid "$1" --arg cwd "$TMP/hop-b" \
    '{type:"user", timestamp:$ts, sessionId:$sid, cwd:$cwd, turnOrigin:"human",
      message:{role:"user", content:"<command-message>vdm:intercom</command-message>\n<command-name>/vdm:intercom</command-name>\n<command-args>check</command-args>"}}' >> "$PROJ/hb/$1.jsonl"
}
mailrec sid-mail-gone "2026-10-04T10:59:00Z" "$machine"
out="$(wake_out launch-only)"
says_not "RED: an intercom session's launch is not where the owner is" "$out" "(2026-10-04T10:59:00Z)"
turn hb "sid-mail-gone" "$TMP/hop-b" "2026-10-04T10:59:30Z"
out="$(wake_out launch-joined)"
says "RED-guard: a turn the owner typed after joining it is theirs" "$out" "(2026-10-04T10:59:30Z)"
says "RED: …and a closed session of this machine is not called another machine's" "$out" "was in a session of this machine that is no longer live"
rm -f "$PROJ/hb/sid-mail-gone.jsonl" "$VDM_INTERCOM_ROOT/hop-b"/launch-*.md

echo "-- an intercom session is woken at once (intercom-session-wake, DL #4)"
# The owner, 2026-10-20: `vdx ai --intercom` starts a session of the project for
# mail, so the letters and wakes go there and the owner's own session stays
# quiet. Nobody sits at it, so neither the owner's last turn nor the quiet
# window holds it back. The mode is read from the process, as focused is.
env VDX_INTERCOM=1 python3 -c 'import time; time.sleep(1800)' & MAIL_PID=$!; disown "$MAIL_PID" 2>/dev/null || true
env VDX_INTERCOM=1 VDX_FOCUSED=1 python3 -c 'import time; time.sleep(1800)' & BOTH_PID=$!; disown "$BOTH_PID" 2>/dev/null || true
trap 'kill "$LIVE_PID" "$MAIL_PID" "$BOTH_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
for _ in 1 2 3 4 5 6 7 8 9 10; do
  { [ -r "/proc/$BOTH_PID/environ" ] || ps -wwE -p "$BOTH_PID" -o command= 2>/dev/null | grep -q 'VDX_INTERCOM=1'; } \
    && { [ -r "/proc/$MAIL_PID/environ" ] || ps -wwE -p "$MAIL_PID" -o command= 2>/dev/null | grep -q 'VDX_INTERCOM=1'; } && break
  python3 -c 'import time; time.sleep(0.2)'
done
cp "$PROJ/hb/sid-hop-b-11.jsonl" "$TMP/hb-11.keep"             # the blocks below read its turns as they are
turn hb "sid-hop-b-11" "$TMP/hop-b" "2026-10-04T10:59:00Z"   # the owner is at hop-b-11 this minute
mksession mail-b.json "$MAIL_PID" "$TMP/hop-b" hop-b-mail busy "$SOCKS/b.sock"
out="$(wake_out mail-wake)"
says "the intercom session is listed as one" "$out" "hop-b-mail (busy, mail)"
says "RED: it is the one woken — ahead of where the owner typed last, busy or not" "$out" "→ wake one: hop-b-mail"
says "…and the line says why" "$out" "the intercom session of \`hop-b\` — nobody sits at it"
says "RED: the pointer tells it to handle the letter" "$out" "You are the intercom session: take it and handle it"
says "RED: …by taking that letter, not by a check of the whole inbox (intercom-work-list-and-deferral, DL #2)" "$(printf '%s\n' "$out" | grep '📬')" "/vdm:intercom take mail-wake"
says_not "…not that the user's steps come first: there are none in it" "$(printf '%s\n' "$out" | grep '📬')" "pending steps"
out="$( cd "$TMP/hop-a" && VDM_INTERCOM_NOW="$NOW_EPOCH" VDM_INTERCOM_TODAY=2026-10-04 bash "$IC" sent 2>&1 )"
says "RED: sent offers the intercom session with the same pointer" "$(printf '%s\n' "$out" | grep -m1 'hop-b/mail-wake' -A1)" "You are the intercom session"
# Stalled (intercom-session-no-key, Sidetrack #1): nobody sits at an intercom
# session, so one that has stood `waiting` for half an hour — a prompt, a limit
# screen — answers no wake. Field case: five days on the weekly limit screen, every
# wake of the project into it, 27 letters piled up.
jq --argjson ms "$(( (NOW_EPOCH - 45 * 60) * 1000 ))" '.status = "waiting" | .statusUpdatedAt = $ms' \
  "$SESS/mail-b.json" > "$SESS/mail-b.tmp" && mv "$SESS/mail-b.tmp" "$SESS/mail-b.json"
out="$(wake_out mail-stalled)"
says "RED: an intercom session waiting for 45 min is not woken" "$out" "do not wake here"
says "…said to be stalled, and for how long" "$out" "has stood waiting for 45 min"
says "…with the move that frees it" "$out" "closing that session lets the next send start a fresh one"
says_not "…and no wake goes into it" "$out" "→ wake one: hop-b-mail"
jq --argjson ms "$(( (NOW_EPOCH - 5 * 60) * 1000 ))" '.statusUpdatedAt = $ms' \
  "$SESS/mail-b.json" > "$SESS/mail-b.tmp" && mv "$SESS/mail-b.tmp" "$SESS/mail-b.json"
says "waiting for 5 min — under the threshold, still woken, as before" "$(wake_out mail-waiting-fresh)" "→ wake one: hop-b-mail"
rm -f "$SESS/mail-b.json"
mksession both-b.json "$BOTH_PID" "$TMP/hop-b" hop-b-both idle "$SOCKS/b.sock"
out="$(wake_out mail-both)"
says_not "a session started both focused and for mail is focused: deaf wins" "$out" "hop-b-both"
rm -f "$SESS/both-b.json" "$VDM_INTERCOM_ROOT"/hop-b/mail-*.md
mv -f "$TMP/hb-11.keep" "$PROJ/hb/sid-hop-b-11.jsonl"
kill "$BOTH_PID" 2>/dev/null

echo "-- an intercom session's start line: the inbox is its work"
out="$( cd "$TMP/hop-b" && printf '{}' | VDX_INTERCOM=1 bash "$HOOK" )"
says "RED: the intercom session is told what it is" "$out" "📮 Intercom session of \`hop-b\`"
says "…that the inbox is its work" "$out" "the inbox is your work, not a reminder"
says "…to check now and at every wake" "$out" "Now and at every wake: /vdm:intercom check"
says "RED: …to leave work that changes the code to the main session" "$out" "Work that changes the code is left for the owner's main session as a crystal"
says "RED: …to send a question for the owner to their list at HQ" "$out" "Put one line on their list at HQ"
says "RED: …and that a chain stops" "$out" "stops after 3 links in a row"
says "RED: …to leave a note the project left for itself" "$out" "is a note for the owner's next session, not mail: leave it untaken"
says "RED: …but to do one whose time has come (intercom-own-note-step)" "$out" "One for a time that has come (⏰ due) is yours: do what it says"
says "RED: …and to end itself with close once the inbox is handled" "$out" "end this session with /vdm:intercom close"
says "RED: …and to release with a note a letter that waits" "$out" "waits for something outside the inbox goes back with release --note"
says_not "…with no 'pending → check' reminder line of its own" "$out" "pending message(s) in your inbox"
out="$( cd "$TMP/hop-b" && printf '{}' | VDX_INTERCOM=1 VDX_FOCUSED=1 bash "$HOOK" )"
says_not "a focused session started for mail too is focused" "$out" "📮"
out="$( cd "$TMP/hop-b" && printf '{}' | bash "$HOOK" )"
says_not "an ordinary session is not called an intercom session" "$out" "📮"
# The 📮 line is the mark a sender on the other machine reads.
hookrec hc "sid-c-mail" "$TMP/hop-c" "2026-10-04T10:50:00Z" m-other
o="$(tail -1 "$PROJ/hc/sid-c-mail.jsonl")"; rm -f "$PROJ/hc/sid-c-mail.jsonl"
mo="$( cd "$TMP/hop-c" && printf '{}' | VDX_INTERCOM=1 bash "$HOOK" )"; mo="${mo//on \`$machine\`/on \`m-other\`}"
jq -cn --arg ts "2026-10-04T10:50:00Z" --arg cwd "$TMP/hop-c" --arg out "$mo" \
  '{type:"attachment", timestamp:$ts, sessionId:"sid-c-mail", cwd:$cwd,
    attachment:{type:"hook_success", hookName:"SessionStart:startup", hookEvent:"SessionStart", stdout:$out}}' > "$PROJ/hc/sid-c-mail.jsonl"
turn hc "sid-c-mail" "$TMP/hop-c" "2026-10-04T10:58:00Z"
out="$(sent_c)"
says "RED: an intercom session on the other machine is named as the intercom session" "$out" "on \`m-other\` its intercom session was active 2 min ago"
# Transcripts travel between machines, and those started before the rename
# carry the old wording of the 📮 line; it still marks the session.
mo_old="${mo//📮 Intercom session/📮 Mail session}"
jq -cn --arg ts "2026-10-04T10:50:00Z" --arg cwd "$TMP/hop-c" --arg out "$mo_old" \
  '{type:"attachment", timestamp:$ts, sessionId:"sid-c-mail", cwd:$cwd,
    attachment:{type:"hook_success", hookName:"SessionStart:startup", hookEvent:"SessionStart", stdout:$out}}' > "$PROJ/hc/sid-c-mail.jsonl"
turn hc "sid-c-mail" "$TMP/hop-c" "2026-10-04T10:58:00Z"
eq "…the hook's line carries the new wording, so the old one is a real difference" "$([ "$mo_old" != "$mo" ] && echo differs)" "differs"
out="$(sent_c)"
says "RED: an old transcript's 📮 Mail session line still names the session" "$out" "on \`m-other\` its intercom session was active 2 min ago"
rm -rf "$PROJ/hc"

echo "-- session start, the sender's side"
out="$( cd "$TMP/hop-a" && printf '{}' | VDM_INTERCOM_TODAY=2026-09-24 bash "$HOOK" )"
says "session start counts letters unpicked for 3+ days" "$out" "1 of your letters lie unpicked for 3+ days"
says "…and names the oldest" "$out" "14d, hop-c/old-one"
out="$( cd "$TMP/hop-a" && printf '{}' | VDM_INTERCOM_TODAY=2026-09-11 bash "$HOOK" )"
says_not "a letter younger than three days is not shouted about" "$out" "unpicked for 3+ days"
out="$( cd "$TMP/hop-a" && printf '{}' | VDX_FOCUSED=1 VDM_INTERCOM_TODAY=2026-09-24 bash "$HOOK" )"
says "RED: a focused session is told it is focused" "$out" "Focused session"
says "…and still who it is" "$out" "You are \`hop-a\`"
says_not "RED: …with no count of its inbox" "$out" "pending message"
says_not "…no call to read it" "$out" "/vdm:intercom check"
says_not "…and no letters of its own to chase" "$out" "unpicked for 3+ days"

echo "-- mail piling up: no key is offered any more (intercom-session-no-key)"
# The owner (2026-11-17, through the infrastructure HQ): the project key goes —
# a letter is routed by its kind, and the sender starts the recipient's intercom
# session wherever vdx holds it to a machine limit. So the offer to switch the
# key on (the start line's 📨, `sent`'s 📨, the machine view `mail-candidates`
# and the owner's recorded no) went with it: an offer of a key that no longer
# decides anything would send the user to set it. The fixture is the one that
# made all three speak before vdm 2.82.0: five letters from others, the oldest
# nine days old, no key.
mkrepo "$TMP/pile" "git@example.com:acme/pile.git"
( cd "$TMP/pile" && bash "$IC" register --name "pile" --describe "a project whose mail piles up" >/dev/null 2>&1 )
for s in pl-1 pl-2 pl-3 pl-4 pl-5; do ( cd "$TMP/hop-a" && bash "$IC" send pile "$s" --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 ); done
d0="$(sed -n 's/^created: \([0-9-]*\)T.*/\1/p' "$VDM_INTERCOM_ROOT/pile/pl-1.md")"
later="$(date -j -v+9d -f %Y-%m-%d "$d0" +%Y-%m-%d 2>/dev/null || date -u -d "$d0 +9 days" +%Y-%m-%d)"
eq "the canary: five letters from others lie in the inbox" "$(ls "$VDM_INTERCOM_ROOT/pile/" | grep -c '^pl-[0-9].md$')" "5"
out="$( cd "$TMP/pile" && printf '{}' | VDM_INTERCOM_TODAY="$later" bash "$HOOK" )"
says "…and the start line counts them, as for any inbox" "$out" "pending message"
says_not "RED: five from others, the oldest 9 days, no key → no intercom session offered at start" "$out" "📨"
says_not "RED: …and no key named" "$out" '{\"session\": true}'
out="$( cd "$TMP/hop-a" && VDM_INTERCOM_TODAY="$later" bash "$IC" sent 2>&1 )"
says "…the sender's sent still lists the letters" "$out" "pile/pl-1"
says_not "RED: …with no line offering the recipient an intercom session" "$out" "📨"
out="$( cd "$TMP/hop-a" && bash "$IC" mail-candidates 2>&1 )"; rc=$?
[ "$rc" -ne 0 ] && ok "RED: mail-candidates is gone — an unknown subcommand" || bad "RED: mail-candidates is gone — an unknown subcommand" "rc=$rc: $out"
says "…said as such" "$out" "unknown subcommand"
rm -rf "$TMP/pile" "$VDM_INTERCOM_ROOT/pile" "$VDM_INTERCOM_ROOT/_registry/pile.json"

ic_done
