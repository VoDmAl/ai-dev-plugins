#!/bin/bash
# intercom-owner-left.test.sh — the owner left the session a letter is for
# (docs/tasks/intercom-hq-wakes-focused, DL #1, #4, #5): they typed in another session
# after its turn ended, so the quiet window does not hold its wake. And a letter the
# window did hold is offered a wake at the owner's next message in the session that
# sent it.
#
# Run: bash tests/intercom-owner-left.test.sh   (exit 0 = all pass)
# On another copy of the plugin: INTERCOM_BIN=<dir>/scripts/intercom.sh
set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ VDX_HOST CLAUDE_CODE_SESSION_ID CLAUDE_PROJECT_DIR TMUX TMUX_PANE \
      EVAL_VDX_FOCUSED EVAL_VDX_INTERCOM EVAL_VDX_HQ 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/intercom-setup.sh"

ic_hops
ic_sessions
export TMUX_STUB_DIR="$TX" TMPDIR="$TMP/arr-tmp"
T1="ревью архитектуры"
mkrepo "$TMP/hop-l" "git@example.com:acme/hop-l.git"
( cd "$TMP/hop-l" && bash "$IC" register --name "hop-l" --describe "the owner left it" >/dev/null 2>&1 )
ic_need "hop-l is registered" [ -s "$VDM_INTERCOM_ROOT/_registry/hop-l.json" ]
LI="$VDM_INTERCOM_ROOT/hop-l"; HI="$VDM_INTERCOM_ROOT/hop-a"
env VDX_FOCUSED=1 TMUX="$TX/sock,4242,0" TMUX_PANE=%7 python3 -c 'import time; time.sleep(1800)' & LF_PID=$!; disown "$LF_PID" 2>/dev/null || true
trap 'kill "$LIVE_PID" "$LF_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
for _ in 1 2 3 4 5 6 7 8 9 10; do   # until it has exec'd with its environment
  { [ -r "/proc/$LF_PID/environ" ] || ps -wwE -p "$LF_PID" -o command= 2>/dev/null | grep -q 'TMUX_PANE=%7'; } && break
  python3 -c 'import time; time.sleep(0.2)'
done
mksession lf.json "$LF_PID" "$TMP/hop-l" hop-l-focus idle "$SOCKS/b.sock"
settopic 7 "$T1"
BEFORE="2026-10-04T10:50:00Z"; AFTER="2026-10-04T10:57:00Z"      # its turn ended at 10:55
quiet() { stamp lf.json "${1:-idle}" 5; }
forget() { rm -rf "${PROJ:?}" "${TMPDIR:?}"/vdm-intercom-*; quiet; }
hopa() { ( cd "$TMP/hop-a" && PATH="$TP" CLAUDE_CODE_SESSION_ID=sid-hop-a VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" "$@" 2>&1 ); }
lfoc() { ( cd "$TMP/hop-l" && PATH="$TP" VDX_FOCUSED=1 TMUX="$TX/sock,4242,0" TMUX_PANE=%7 CLAUDE_CODE_SESSION_ID=sid-hop-l-focus \
           VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" "$@" 2>&1 ); }
on_topic() { hopa send hop-l "$1" --topic "$T1" --waits "the fixture waits" --body "$B/live.md"; }
answer()   { lfoc send hop-a "$1" --title "Brief $1" --body "$B/live.md" >/dev/null; hopa reply "$1" --done "done" --ball "nobody — closed"; }
in_sent()  { hopa sent | grep -A1 "hop-l/$1" | tail -1; }
LEFT="the owner typed in another session of \`hop-l\` after its turn ended"
HELD="do not wake here: hop-l-focus is"

echo "== the owner typed in another session of the project after its turn (DL #1) =="
quiet; turn hl sid-hq "$TMP/hop-l" "$AFTER"
out="$(on_topic ol-1)"
says "RED: send --topic wakes it, idle 5 min or not" "$out" "→ wake one: hop-l-focus"
says "RED: …saying why" "$out" "$LEFT"
says "RED: sent says the same" "$(in_sent ol-1)" "→ wake it with SendMessage"
hopa send hop-l ol-2 --waits "the fixture waits" --body "$B/live.md" >/dev/null
says "RED: topic says the same" "$(hopa topic hop-l/ol-2 "$T1")" "→ wake one: hop-l-focus"
says "RED: the answer to its letter wakes it" "$(answer ol-3)" "→ wake one: hop-l-focus"
says "RED: …and sent says the same" "$(in_sent ol-3-outcome)" "→ wake it with SendMessage"
quiet shell
says "RED: \`shell\` is a finished turn too" "$(on_topic ol-4)" "→ wake one: hop-l-focus"
quiet busy
says "busy is held as before" "$(on_topic ol-5)" "$HELD busy"
quiet waiting
says "waiting is held as before" "$(on_topic ol-6)" "$HELD waiting"

echo "== what does not say that the owner left =="
forget; turn hl sid-hq "$TMP/hop-l" "$BEFORE"
says "control: a turn before its stamp — send" "$(on_topic oc-1)" "$HELD idle for 5 min"
says "…sent" "$(in_sent oc-1)" "do not wake here: it is idle for 5 min"
hopa send hop-l oc-2 --waits "the fixture waits" --body "$B/live.md" >/dev/null
says "…topic" "$(hopa topic hop-l/oc-2 "$T1")" "$HELD idle for 5 min"
says "…an answer" "$(answer oc-3)" "$HELD idle for 5 min"
forget
says "nobody typed anywhere" "$(on_topic oc-4)" "$HELD idle for 5 min"
turn hl sid-hq "$TMP/hop-l" "$AFTER" peer
says "a turn another session started is not the owner's" "$(on_topic oc-5)" "$HELD idle for 5 min"
forget; turn hl sid-hop-l-focus "$TMP/hop-l" "$AFTER"
says "a turn in that very session is no leaving" "$(on_topic oc-6)" "$HELD idle for 5 min"
forget; turn hc sid-hop-c "$TMP/hop-c" "$AFTER"
says "a turn in a third project, neither side of the letter" "$(on_topic oc-7)" "$HELD idle for 5 min"
forget; turn hl "sid-hq.sync-conflict-20261004-105700-ABCDEFG" "$TMP/hop-l" "$AFTER"
says "a sync copy of a transcript is no session" "$(on_topic oc-8)" "$HELD idle for 5 min"

echo "== the sender's own session, in another project (field case 2026-11-30) =="
forget; turn ha sid-hop-a "$TMP/hop-a" "$AFTER"
out="$(answer os-1)"
says "RED: the owner types here, so not there" "$out" "→ wake one: hop-l-focus"
says "RED: …and it is said so" "$out" "the owner typed in the session that sends this after its turn ended"
forget; turn ha sid-hop-a "$TMP/hop-a" "$BEFORE"
says "control: they typed here before its turn ended" "$(answer os-2)" "$HELD idle for 5 min"

echo "== a letter the window held, at the owner's next message in the sender's session (Sidetrack #2) =="
# says_here <prompt> [VAR=1…] — the arrival hook of hop-a's session on that message.
says_here() { ( cd "$TMP/hop-a" && jq -nc --arg p "$1" '{session_id: "sid-hop-a", prompt: $p}' \
  | env PATH="$TP" CLAUDE_CODE_SESSION_ID=sid-hop-a VDM_INTERCOM_NOW="$NOW_EPOCH" "${@:2}" bash "$REM" 2>&1 ); }
silent() { if [ -z "$2" ]; then ok "$1"; else bad "$1" "expected silence, got: $2"; fi; }
fresh() { forget; rm -rf "${LI:?}" "${HI:?}"; }
fresh; out="$(answer oh-1)"
says "the window holds it" "$out" "$HELD idle for 5 min"
says "RED: …and send says what comes next" "$out" "the user's next message here"
out="$(says_here "как дела?")"
says "RED: the next message here names the letter, an empty inbox or not" "$out" "\`hop-l/oh-1-outcome\`"
says "RED: …with the move" "$out" "/vdm:intercom sent"
silent "RED-guard: once, not on every message" "$(says_here "а теперь?")"
fresh; on_topic oh-2 >/dev/null
says "RED: a letter on its topic the same" "$(says_here "ок")" "\`hop-l/oh-2\`"
fresh; answer oh-3 >/dev/null
silent "another session's message is not the owner's" "$(says_here "Another Claude session sent a message: hi")"
silent "…nor a channel's" "$(says_here '<channel source="x">hi</channel>')"
silent "…nor a background task's notice" "$(says_here $'<task-notification>\n<task-id>1</task-id>')"
says "RED: …and the letter is still named at the owner's" "$(says_here "ок")" "\`hop-l/oh-3-outcome\`"
fresh; answer oh-4 >/dev/null; mkdir -p "$TMPDIR/vdm-intercom-arrivals-$UID"
printf 'oh-4-outcome\n' > "$TMPDIR/vdm-intercom-arrivals-$UID/sid-hop-l-focus"
silent "a session that heard of the letter is not woken again" "$(says_here "ок")"
fresh; answer oh-5 >/dev/null; lfoc take oh-5-outcome >/dev/null
ic_need "oh-5 is taken" grep -q '^taken:' "$LI/oh-5-outcome.md"
silent "a letter taken there is not" "$(says_here "ок")"
fresh; answer oh-6 >/dev/null; lfoc pickup oh-6-outcome >/dev/null
silent "nor one closed" "$(says_here "ок")"
fresh; quiet busy; answer oh-7 >/dev/null
silent "a session at work is left alone" "$(says_here "ок")"
quiet; says "RED: …and named at the first message after its turn" "$(says_here "ок")" "\`hop-l/oh-7-outcome\`"
fresh; answer oh-8 >/dev/null; mv "$SESS/lf.json" "$TMP/lf.aside"
silent "a session that is gone has nobody to wake" "$(says_here "ок")"
mv "$TMP/lf.aside" "$SESS/lf.json"
fresh; answer oh-9 >/dev/null; printf 'agent\n' > "$TX/panes/9.by"
silent "in a session an agent started, no message is the owner's" "$(says_here "ок" TMUX="$TX/sock,4242,0" TMUX_PANE=%9)"
rm -f "$TX/panes/9.by"
fresh; answer oh-10 >/dev/null; turn ha sid-hop-a "$TMP/hop-a" "2026-10-04T10:59:00Z"
says "RED: the \`sent\` it points at wakes it then" "$(in_sent oh-10-outcome)" "→ wake it with SendMessage"

ic_done
