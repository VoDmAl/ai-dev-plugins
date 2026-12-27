#!/bin/bash
# intercom-program.test.sh — a letter a program wrote, with no agent session behind it
# (`send --from-program`, `session: program`): work in the project it is for, and not the
# note a session left there (docs/tasks/intercom-work-list-and-deferral, DL #12).
# A part of the intercom suite; the fixture is tests/intercom-setup.sh.

set -u

# The caller's git session (tests/intercom.test.sh says why), and the harness's own names.
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ VDX_HOST CLAUDE_CODE_SESSION_ID TMUX TMUX_PANE \
      EVAL_VDX_FOCUSED EVAL_VDX_INTERCOM EVAL_VDX_HQ 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

. "$(dirname "${BASH_SOURCE[0]}")/intercom-setup.sh" || exit 1

ic_hops
ic_no_sessions
IN="$VDM_INTERCOM_ROOT/hop-b"
HOPB="$(cd "$TMP/hop-b" && pwd -P)"
prog() { ( cd "$TMP/hop-b" && VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send "$@" --body "$B/live.md" 2>&1 ); }
in_b() { ( cd "$TMP/hop-b" && VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" "$@" 2>&1 ); }
sess_of() { grep '^session:' "$1"; }
clear_b() { find "$IN" -maxdepth 1 -name '*.md' -delete; }

echo "== the mark, and who may set it =="
prog hop-b pg-plain >/dev/null
eq "no flag: the envelope is a note's, as before" "$(sess_of "$IN/pg-plain.md")" ""
out="$(prog hop-b pg-own --from-program)"
says "RED: the flag is taken" "$out" "staged message"
eq "RED: …and the envelope says a program wrote it" "$(sess_of "$IN/pg-own.md")" "session: program"
out="$( VDX_HQ=1 prog hop-b pg-hqenv --from-program )"
eq "RED: a pass an HQ session's environment leaked into is still a program" "$(sess_of "$IN/pg-hqenv.md")" "session: program"
for v in CLAUDE_CODE_SESSION_ID VDX_INTERCOM; do
  out="$( export "$v=1"; prog hop-b "pg-no-$v" --from-program )"; rc=$?
  eq "RED: from an agent session it is refused ($v)" "$rc" "6"
  says "RED: …saying why" "$out" "an agent session runs this"
  [ ! -e "$IN/pg-no-$(printf '%s' "$v" | tr 'A-Z' 'a-z').md" ] && ok "…and nothing is written ($v)" || bad "…and nothing is written ($v)"
done

echo ""
echo "== it is work: check, close, open-set =="
clear_b
prog hop-b pg-note >/dev/null; prog hop-b pg-alarm --from-program >/dev/null
out="$( VDX_INTERCOM=1 in_b check )"
says "RED: the intercom session's work list has it" "$out" "pg-alarm.md"
says_not "…and not the note" "$out" "pg-note.md"
says "…which it counts aside" "$out" "1 notes this project left itself"
says "RED: check says whose it is" "$out" "a program of this project wrote it"
out="$( VDX_HQ=1 in_b check )"
says "an HQ session leaves the note" "$(printf '%s\n' "$out" | grep -A4 'pg-note.md')" "leave it untaken"
says "RED: …and takes the program's letter" "$(printf '%s\n' "$out" | grep -A4 'pg-alarm.md')" "take before work"
eq "RED: open-set names it, and it alone" "$(in_b open-set)" "pg-alarm"
eq "RED: …not urgent" "$(in_b open-set --json | jq -r '.open[0].urgent')" "false"
out="$( export PATH="$VX:$PATH"; VDX_INTERCOM=1 in_b close )"; rc=$?
eq "RED: close does not leave it" "$rc" "1"
says "…by its name" "$out" "pg-alarm — from hop-b"
says_not "…and is not held by the note" "$out" "pg-note"
prog hop-b pg-urgent --from-program --waits "the nightly pass" >/dev/null
eq "RED: with --waits it comes first, waited on" "$(in_b open-set --json | jq -r '.open[0] | "\(.slug) \(.urgent)"')" "pg-urgent true"

echo ""
echo "== the HQ session: counted and named, unless an intercom session is live =="
rm -f "$SESS"/*.json
hq_sleeper VDX_HQ=1; P_HQ="$HQ_SLEEPER"
hq_sleeper VDX_INTERCOM=1; P_M="$HQ_SLEEPER"
trap 'kill "$LIVE_PID" "$P_HQ" "$P_M" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
mksock "$SOCKS/p1.sock"; mksock "$SOCKS/p2.sock"
live_hq() {
  mksession p-hq.json "$P_HQ" "$HOPB" hop-b-hq idle "$SOCKS/p1.sock" sid-hq; stamp p-hq.json idle 1
  jq --argjson ms "$(( (NOW_EPOCH - 3600) * 1000 ))" '.startedAt = $ms' "$SESS/p-hq.json" > "$SESS/x" && mv "$SESS/x" "$SESS/p-hq.json"
}
live_mail() { mksession p-m.json "$P_M" "$HOPB" hop-b-mail idle "$SOCKS/p2.sock" sid-m; stamp p-m.json idle 1; }
hq_start() { ( cd "$TMP/hop-b" && printf '{"session_id":"sid-hq"}' | VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-hq PATH="$VX:$PATH" bash "$HOOK" 2>&1 ); }
hq_arrive() { ( cd "$TMP/hop-b" && printf '{"session_id":"sid-hq"}' | VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-hq PATH="$VX:$PATH" TMPDIR="$TMP/arr-$1" bash "$REM" 2>&1 ); }
mkdir -p "$TMP/arr-1" "$TMP/arr-2"
clear_b; live_hq
prog hop-b ph-note >/dev/null; prog hop-b ph-alarm --from-program >/dev/null
says "RED: 👑 counts the program's letter and not the note, a vdx that could start a session or no" "$(hq_start)" "1 wait"
out="$(hq_arrive 1)"
says "RED: the arrival line names it" "$out" "ph-alarm"
says_not "…and not the note" "$out" "ph-note"
live_mail
says_not "RED: an intercom session live here takes it: 👑 does not count it" "$(hq_start)" "1 wait"
out="$(hq_arrive 2)"
case "$out" in *ph-alarm*) bad "RED: …nor does the arrival line name it" "$out" ;; *) ok "RED: …nor does the arrival line name it" ;; esac

echo ""
echo "== send: an ordinary letter's rules, own project or not =="
clear_b; rm -f "$SESS"/*.json; live_hq
out="$(prog hop-b ps-def --from-program)"
says "RED: nobody waits on it: deferred, as any letter" "$out" "⏸ deferred"
says_not "RED: …and not called a note" "$out" "a letter to your own project is a note"
out="$(prog hop-b ps-w --from-program --waits "the nightly pass")"
says "RED: waited on: the HQ session is woken" "$out" "→ wake one: hop-b-hq"
out="$( export PATH="$VX:$PATH"; prog hop-b ps-s --from-program --waits "the nightly pass" )"
says "RED: …or the intercom session is started, a vdx here" "$out" "vdx ai --intercom --detach"
out="$( export PATH="$VX:$PATH"; prog hop-b ps-n --waits "the nightly pass" )"
says_not "no flag: a note starts nothing, as before" "$out" "vdx ai --intercom --detach"
out="$(in_b waits hop-b/ps-def "the nightly pass")"
says "RED: waits on it later routes it" "$out" "waited on: the nightly pass"
says "RED: …to the HQ session" "$out" "→ wake one: hop-b-hq"
prog hop-b ps-def2 --from-program >/dev/null
out="$( export PATH="$VX:$PATH"; in_b waits hop-b/ps-def2 "the nightly pass" )"
says "RED: …or names the start of the intercom session, a vdx here" "$out" "vdx ai --intercom --detach"
rm -f "$SESS"/*.json
D="$PROJ/$(printf '%s' "$HOPB" | LC_ALL=C sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$D"
jq -cn --arg cwd "$HOPB" '{type:"attachment", timestamp:"2026-10-04T10:40:00Z", sessionId:"sid-far", cwd:$cwd,
  attachment:{type:"hook_success", hookName:"SessionStart:startup", hookEvent:"SessionStart",
  stdout:"[intercom] 🪪 You are `hop-b` on `m-other` (vdx `far`) — aka: hop-b."}}' > "$D/sid-far.jsonl"
turn "${D##*/}" sid-far "$HOPB" "2026-10-04T10:57:00Z"
out="$(prog hop-b ps-far --from-program --waits "the nightly pass")"
says "RED: nobody here and nothing to start: the line for the other machine, as for any letter" "$out" "vdx ai@far"
rm -rf "$D"
out="$(prog hop-b ps-at --from-program --at 2026-10-05T09:00Z)"
says "for a time: nobody's until then" "$out" "⏰ for 2026-10-05"
says_not "RED: …and no session is told it may be closed" "$out" "🚪"
prog hop-a ps-other --from-program >/dev/null
says_not "…and check there does not call it that project's own" "$(cd "$TMP/hop-a" && bash "$IC" check 2>&1)" "a program of this project"
eq "RED: to another project the mark is the same" "$(sess_of "$VDM_INTERCOM_ROOT/hop-a/ps-other.md")" "session: program"

echo ""
echo "== nobody to answer =="
clear_b; rm -f "$SESS"/*.json
prog hop-b pr-own --from-program >/dev/null
out="$( CLAUDE_CODE_SESSION_ID=sid-x in_b reply pr-own --done d --ball "nobody — closed" )"; rc=$?
eq "reply is refused" "$rc" "1"
says "RED: …it was a program, not a note" "$out" "a program of this project wrote 'pr-own'"
says "…with the way on" "$out" "intercom pickup pr-own"
out="$( CLAUDE_CODE_SESSION_ID=sid-x in_b ask pr-own --question "Which one?" )"; rc=$?
eq "ask goes to the list at HQ" "$rc" "3"
says "RED: …for that reason" "$out" "a program wrote it"
out="$( CLAUDE_CODE_SESSION_ID=sid-x in_b step pr-own --do "log in" )"; rc=$?
eq "step too" "$rc" "3"
says "RED: …for that reason" "$out" "a program wrote it"
out="$( CLAUDE_CODE_SESSION_ID=sid-x in_b pickup pr-own )"
says "pickup closes it" "$out" "archived"
says_not "RED: …without what is said of a note's moves" "$out" "a move this note binds"
out="$( cd "$TMP/hop-a" && CLAUDE_CODE_SESSION_ID=sid-y bash "$IC" step ps-other --do "log in" 2>&1 )"
says "RED: another project's program: step says so" "$out" "a program wrote it"
out="$( cd "$TMP/hop-a" && CLAUDE_CODE_SESSION_ID=sid-y bash "$IC" reply ps-other --done d --ball "nobody — closed" 2>&1 )"
says "its outcome goes to that project's inbox" "$out" "hop-b/ps-other-outcome.md"

echo ""
echo "== the chain: no link of agents, and no end of their run =="
link() { # link <to-dir's inbox> <slug> <session line> <reply-to>
  printf -- '---\nintercom: v1\nfrom: hop-a\nto: %s\ncreated: 2026-10-04T10:00:00Z\nslug: %s\n%sreply-to: %s\nstatus: pending\n---\n\n# x\n\nx\n' "$1" "$2" "$3" "$4" > "$VDM_INTERCOM_ROOT/$1/$2.md"
}
clear_b
link hop-b c1 $'session: mail\n' hop-b/none; link hop-b c2 $'session: mail\n' hop-b/c1
link hop-b c3 $'session: program\n' hop-b/c2; link hop-b c4 $'session: mail\n' hop-b/c3
out="$( VDX_INTERCOM=1 prog hop-a ch-over --reply-to hop-b/c4 )"; rc=$?
eq "RED: a program's letter in the middle does not start the count again" "$rc" "4"
out="$( VDX_INTERCOM=1 prog hop-a ch-under --reply-to hop-b/c3 )"; rc=$?
eq "…nor is it counted itself" "$rc" "0"
link hop-b c5 "" hop-b/c2; link hop-b c6 $'session: mail\n' hop-b/c5
out="$( VDX_INTERCOM=1 prog hop-a ch-human --reply-to hop-b/c6 )"; rc=$?
eq "a session the owner works in ends the run, as before" "$rc" "0"

ic_done
