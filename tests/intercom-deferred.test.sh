#!/bin/bash
# intercom-deferred.test.sh — a letter nobody waits on is deferred: what the sender
# is told, the work list of an intercom session, letters for a time.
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

echo "== a letter nobody waits on is deferred, and its sender is told (intercom-start-only-for-orchestration) =="
# The owner (2026-11-28): an intercom session started for one incoming letter that
# blocked nobody's work is not frugal — orchestration starts one, "отложка" does
# not. Measured the same day: 714 intercom sessions in twelve days, 46 to 120 of
# them for such letters alone (DL #2). A letter with no `waits:` wakes nobody and
# starts nothing, and `send` says so with the command that changes it, because
# "the agent that sent it has to understand it is deferred" (DL #3).
dsend() { ( cd "$TMP/hop-a" && PATH="$VX:$PATH" CLAUDE_CODE_SESSION_ID=self-sid bash "$IC" send "$@" 2>&1 ); }
: > "$TMP/vdx.log"
out="$(dsend hop-b df-plain --body "$B/live.md")"; rc=$?
eq "a letter with no --waits is sent" "$rc" "0"
says "RED: …and called deferred" "$out" "⏸ deferred: nothing in its envelope says your work waits on this letter"
says_not "RED: …with no intercom session started, though vdx could start one" "$out" "start it with your shell tool"
says_not "RED: …and nobody woken" "$out" "→ wake one:"
says "RED: …with the one command that reaches the recipient now" "$out" "intercom waits hop-b/df-plain '<what of yours waits on it>'"
says "…and when it is offered a wake anyway" "$out" "\`sent\` offers to wake it once it is 3 days old"
eq "…no waits: in its envelope" "$(grep -c '^waits:' "$VDM_INTERCOM_ROOT/hop-b/df-plain.md")" "0"
[ ! -s "$TMP/vdx.log" ] && ok "…and send ran no vdx" || bad "send ran vdx" "$(cat "$TMP/vdx.log")"
out="$(dsend hop-b df-scaffold)"
says "after a scaffold the move waits for the body" "$out" "say so once the body is written"
out="$(dsend hop-b df-waits --waits "my deploy waits on the answer" --body "$B/live.md")"
says_not "control: a letter sent with --waits is not deferred" "$out" "⏸ deferred"
eq "…and carries what waits on it" "$(grep '^waits:' "$VDM_INTERCOM_ROOT/hop-b/df-waits.md")" 'waits: "my deploy waits on the answer"'
out="$(dsend hop-b df-empty --waits "  " --body "$B/live.md")"; rc=$?
eq "RED: an empty --waits is refused" "$rc" "2"
[ ! -e "$VDM_INTERCOM_ROOT/hop-b/df-empty.md" ] && ok "…and writes no letter" || bad "an empty --waits wrote a letter"
out="$(dsend hop-a df-self --body "$B/live.md")"
says_not "a note to one's own project keeps its own rules: not called deferred" "$out" "⏸ deferred"

out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" bash "$IC" waits hop-b/df-plain "my release waits on it after all" 2>&1 )"; rc=$?
eq "RED: waits on a deferred letter of yours → 0" "$rc" "0"
says "…saying it is waited on now" "$out" "⏩ intercom: hop-b/df-plain — waited on: my release waits on it after all."
eq "…written into its envelope" "$(grep '^waits:' "$VDM_INTERCOM_ROOT/hop-b/df-plain.md")" 'waits: "my release waits on it after all"'
if printf '%s\n' "$out" | grep -qE 'start it with your shell tool|→ wake one:|do not wake here|waits for its next check'; then
  ok "RED: …and routed as a waited-on letter: started, woken, or said why not"
else bad "RED: …and routed as a waited-on letter: started, woken, or said why not" "$out"; fi
says_not "…not deferred again" "$out" "⏸ deferred"
out="$( cd "$TMP/hop-b" && bash "$IC" waits hop-b/df-scaffold "x" 2>&1 )"; rc=$?
eq "waits on a letter that is not yours is refused" "$rc" "1"
says "RED: …saying whose word it is" "$out" "said by its sender"

today="$(date -u +%Y-%m-%d)"
later="$(python3 -c 'import datetime; print((datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=4)).strftime("%Y-%m-%d"))')"
( cd "$TMP/hop-a" && bash "$IC" send hop-b df-old --body "$B/live.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" VDM_INTERCOM_TODAY="$today" bash "$IC" sent 2>&1 )"
says "RED: sent wakes nobody for a deferred letter under 3 days old" "$(printf '%s\n' "$out" | grep -m1 'hop-b/df-old' -A1)" "deferred — nothing says your work waits on it, so nobody is woken"
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" VDM_INTERCOM_TODAY="$later" bash "$IC" sent 2>&1 )"
says_not "RED: …and past 3 days offers it as before" "$(printf '%s\n' "$out" | grep -m1 'hop-b/df-old' -A1)" "deferred —"

( cd "$TMP/hop-b" && bash "$IC" send hop-a df-brief --body "$B/live.md" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" bash "$IC" reply df-brief --done "done" --ball "hop-b — check it" --waits "hop-b's next step" 2>&1 )"; rc=$?
eq "reply takes --waits" "$rc" "0"
eq "RED: …and writes it into the outcome" "$(grep '^waits:' "$VDM_INTERCOM_ROOT/hop-b/df-brief-outcome.md")" "waits: \"hop-b's next step\""
rm -f "$VDM_INTERCOM_ROOT"/hop-b/df-*.md "$VDM_INTERCOM_ROOT"/hop-a/df-*.md "$VDM_INTERCOM_ROOT"/hop-a/_done/df-*.md

echo "== an intercom session's check is its work list; close, check and open-set share one open set (intercom-work-list-and-deferral) =="
# The owner (2026-12-01): «зачем мы раз за разом трогаем сообщения которые ждут
# чего-то». Measured that day: 119 intercom sessions since 11-28 were listed 1442
# letters by check and took up about 269. So in an intercom session check lists the
# waited-on letters first, then the open ones, and counts the rest in one line;
# --all lists every letter. The selection is close's, and open-set hands the same
# to the alarm that wakes an intercom session (DL #2, #3).
mkrepo "$TMP/hop-w" "git@example.com:acme/hop-w.git"
( cd "$TMP/hop-w" && bash "$IC" register --name "hop-w" --describe "work list fixture" >/dev/null 2>&1 )
WI="$VDM_INTERCOM_ROOT/hop-w"; mkdir -p "$WI"
export TMUX_STUB_DIR="$TX"
env VDX_FOCUSED=1 TMUX="$TX/sock,4242,0" TMUX_PANE=%31 python3 -c 'import time; time.sleep(1800)' & WF_PID=$!; disown "$WF_PID" 2>/dev/null || true
# A live session of its own: LIVE_PID sleeps 300 s from the start of the suite, gone by here.
python3 -c 'import time; time.sleep(1800)' & WL_PID=$!; disown "$WL_PID" 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  { [ -r "/proc/$WF_PID/environ" ] || ps -wwE -p "$WF_PID" -o command= 2>/dev/null | grep -q 'TMUX_PANE=%31'; } && break
  python3 -c 'import time; time.sleep(0.2)'
done
mksession wf.json "$WF_PID"   "$TMP/hop-w" hop-w-focus idle "$SOCKS/b.sock" sid-hop-w-focus
mksession wl.json "$WL_PID"   "$TMP/hop-w" hop-w-live  idle "$SOCKS/b.sock" sid-hop-w-live
settopic 31 "разбор очереди"
WM="$(bash -c ". '$REPO_ROOT/plugins/vdm/scripts/intercom-common.sh'; _intercom_machine_name")"
# wletter <slug> <from> <created> <extra envelope lines>
wletter() { printf -- '---\nintercom: v1\nfrom: %s\nto: hop-w\ncreated: %s\nslug: %s\n%bstatus: pending\n---\n\n# Letter %s\n\nBody.\n' \
              "$2" "$3" "$1" "$4" "$1" > "$WI/$1.md"; }
wletter wl-a-open       hop-a 2026-10-04T10:05:00Z ''
wletter wl-b-urgent     hop-a 2026-10-04T10:10:00Z 'waits: "my deploy waits on it"\n'
wletter wl-c-urgent-old hop-a 2026-10-04T10:01:00Z 'waits: "my release waits on it"\n'
wletter wl-d-deferred   hop-a 2026-10-04T09:00:00Z 'deferred: 2026-10-04T09:30:00Z ждёт деплоя\n'
wletter wl-e-step       hop-a 2026-10-04T09:01:00Z 'deferred: 2026-10-04T09:31:00Z for the user: open the working session\n'
wletter wl-f-note       hop-w 2026-10-04T09:02:00Z ''
wletter wl-g-answer     hop-a 2026-10-04T09:03:00Z 'for-session: sid-hop-w-live\n'
wletter wl-h-topic      hop-a 2026-10-04T09:04:00Z 'topic: "разбор очереди"\n'
wletter wl-i-taken      hop-a 2026-10-04T09:05:00Z 'taken: other-box/hop-w-x session:sid-elsewhere 2026-10-04T09:40:00Z\n'
wletter wl-j-gone       hop-a 2026-10-04T09:06:00Z "taken: $WM/hop-w-old session:sid-long-gone 2026-10-04T09:41:00Z\n"
wletter wl-k-mine       hop-a 2026-10-04T09:07:00Z "taken: $WM/hop-w-mail session:sid-hop-w-mail 2026-10-04T09:42:00Z\n"
# wmail <command…> — in the intercom session of hop-w. The vdx shim first.
wmail() { ( cd "$TMP/hop-w" && PATH="$VX:$TP" VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sid-hop-w-mail VDM_INTERCOM_NOW="$NOW_EPOCH" "$@" 2>&1 ); }
# wpos <haystack> <slug> — the line on which the slug's file is named
wpos() { printf '%s\n' "$1" | grep -n "/$2.md" | head -1 | cut -d: -f1; }

out="$(wmail bash "$IC" check)"
says "RED: check in an intercom session is its work list" "$out" "the work list of this intercom session — 3 open of 11 letter(s)"
says "RED: …the waited-on letters under their own head" "$out" "⏱ Waited on — its sender's work stops until it is answered"
says "RED: …each saying what waits on it" "$out" "⏱ waited on: my deploy waits on it"
p_c="$(wpos "$out" wl-c-urgent-old)"; p_b="$(wpos "$out" wl-b-urgent)"; p_a="$(wpos "$out" wl-a-open)"
if [ -n "$p_c" ] && [ -n "$p_b" ] && [ -n "$p_a" ] && [ "$p_c" -lt "$p_b" ] && [ "$p_b" -lt "$p_a" ]; then
  ok "RED: …waited on first, oldest first, then the open one, though it is older than one of them"
else bad "RED: …waited on first, oldest first, then the open one, though it is older than one of them" "c=$p_c b=$p_b a=$p_a"; fi
says "…with the command to take each" "$out" "take before work: /vdm:intercom take wl-c-urgent-old"
for s in wl-d-deferred wl-e-step wl-f-note wl-g-answer wl-h-topic wl-i-taken wl-j-gone; do
  says_not "RED: $s is not listed — only counted" "$out" "/$s.md"
done
says "RED: the rest is one count line" "$out" "⋯ Not for this session to take now (7):"
says "…released with a note" "$out" "1 released with a note"
says "…a step of the user's" "$out" "1 waiting on a step of the user's"
says "…an answer to a session still there" "$out" "1 answers to a session still there"
says "…a focused session's topic" "$out" "1 on the topic of a focused session"
says "…a note to itself" "$out" "1 notes this project left itself"
says "…taken by another session" "$out" "1 taken by another session"
says "…taken by a session that is gone" "$out" "1 taken by a session that is gone"
says "…and the way to every letter" "$out" "Every letter: /vdm:intercom check --all"
says "RED: its own taken letter is named in one line" "$out" "✋ Taken by this session: wl-k-mine"
says_not "…not listed in full" "$out" "/wl-k-mine.md"

out="$(wmail bash "$IC" check --all)"
missing=""
for s in wl-a-open wl-b-urgent wl-c-urgent-old wl-d-deferred wl-e-step wl-f-note wl-g-answer wl-h-topic wl-i-taken wl-j-gone wl-k-mine; do
  case "$out" in *"/$s.md"*) ;; *) missing="$missing $s" ;; esac
done
eq "check --all lists every letter, as check did before" "${missing:-none}" "none"
says_not "…with no work list" "$out" "the work list"
out="$( cd "$TMP/hop-w" && PATH="$TP" CLAUDE_CODE_SESSION_ID=sid-hop-w-plain VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" check 2>&1 )"
says "control: outside an intercom session check lists every letter" "$out" "/wl-f-note.md"
says_not "…with no work list" "$out" "the work list"

out="$(wmail bash "$IC" open-set)"
eq "RED: open-set — the open letters, waited on first, oldest first" "$out" "wl-c-urgent-old"$'\n'"wl-b-urgent"$'\n'"wl-a-open"
out="$(wmail bash "$IC" open-set --json)"
eq "RED: open-set --json — the same letters in the same order" "$(printf '%s' "$out" | jq -c '[.open[].slug]')" '["wl-c-urgent-old","wl-b-urgent","wl-a-open"]'
eq "…waited-on ones marked so" "$(printf '%s' "$out" | jq -c '[.open[].urgent]')" '[true,true,false]'
eq "…with what waits on them" "$(printf '%s' "$out" | jq -r '.open[0].waits')" "my release waits on it"
eq "…an absent field is null" "$(printf '%s' "$out" | jq -r '.open[2].waits')" "null"
eq "…and the rest counted by kind" "$(printf '%s' "$out" | jq -c '.set_aside')" '{"answer":1,"deferred":1,"left":1,"mine":1,"note":1,"step":1,"taken":1,"topic":1}'
eq "…naming the inbox" "$(printf '%s' "$out" | jq -r '.identity')" "hop-w"
out="$( cd "$TMP/hop-a" && PATH="$TP" bash "$IC" open-set hop-w 2>&1 )"
eq "open-set of another agent by its name" "$out" "wl-c-urgent-old"$'\n'"wl-b-urgent"$'\n'"wl-a-open"
out="$( cd "$TMP/hop-a" && bash "$IC" open-set nobody-such 2>&1 )"; rc=$?
eq "…an unknown one is refused" "$rc" "2"

: > "$TMP/vdx.log"
out="$(wmail bash "$IC" close)"; rc=$?
eq "close refuses while letters are open" "$rc" "1"
says "…naming the open ones" "$out" "• wl-c-urgent-old — from hop-a"
says_not "…and none of the rest: one open set" "$out" "wl-d-deferred"
for s in wl-a-open wl-b-urgent wl-c-urgent-old; do wmail bash "$IC" pickup "$s" >/dev/null; done
out="$(wmail bash "$IC" check)"
says "with nothing open, check says so and names close" "$out" "Nothing open here. Once what you took is handled: /vdm:intercom close"
out="$(wmail bash "$IC" close)"; rc=$?
eq "close runs once nothing is open" "$rc" "0"
says "…counting what waits for the owner: its own, the gone session's and the step" "$(cat "$TMP/vdx.log")" "ai --close --waiting 3"

out="$( cd "$TMP/hop-w" && PATH="$TP" VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sid-hop-w-mail bash "$IC" take wl-d-deferred 2>&1 )"
says "RED: take names the letter's file" "$out" "file: $WI/wl-d-deferred.md"
out="$(wmail bash -c "printf '{}' | bash '$HOOK'")"
says "RED: the start line of an intercom session says what check lists first" "$out" "check lists first the ones waited on, then the open ones"
kill "$WF_PID" "$WL_PID" 2>/dev/null
rm -f "$SESS/wf.json" "$SESS/wl.json" "$TX/panes/31"
unset TMUX_STUB_DIR

echo "== the price of a deferral, said for this letter; the start on the other machine (intercom-work-list-and-deferral, part B) =="
# The owner (2026-11-30): what matters is whether the agent knows --waits and the
# price of leaving it out (Q2); a sender raises the recipient itself when an urgent
# letter is not taken, here or with `vdx ai@<machine>` (Q3). vdx knows a machine by
# another name than the system does, so the start line names vdx's host too.
out="$( cd "$TMP/hop-a" && printf '{}' | VDX_HOST=far bash "$HOOK" )"
says "RED: under vdx the start line names its host beside the machine" "$out" "on \`$machine\` (vdx \`far\`)"
out="$( cd "$TMP/hop-a" && printf '{}' | VDX_HOST='far away' bash "$HOOK" )"
says_not "…and nothing that is not a plain host name" "$out" "(vdx"
out="$( cd "$TMP/hop-a" && printf '{}' | bash "$HOOK" )"
says_not "…nor without vdx" "$out" "(vdx"
out="$(bash "$IC" --help)"
says "RED: send's help names --waits" "$(printf '%s\n' "$out" | grep -A24 '^  intercom send ')" "--waits '<what of yours waits on it>'"

mkrepo "$TMP/hop-x" "git@example.com:acme/hop-x.git"
( cd "$TMP/hop-x" && bash "$IC" register --name "hop-x" --describe "nobody anywhere" >/dev/null 2>&1 )
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-x pb-none --body "$B/live.md" 2>&1 )"
says "RED: no session anywhere — said so" "$out" "No intercom session of \`hop-x\` is live here or seen elsewhere; no session of it was active here or elsewhere in the last 12 h"
says "RED: …with the price: it lies until the next session" "$out" "Without --waits the letter lies until its next session"
says "…and the command that changes it" "$out" "intercom waits hop-x/pb-none"

mkrepo "$TMP/hop-y" "git@example.com:acme/hop-y.git"
( cd "$TMP/hop-y" && bash "$IC" register --name "hop-y" --describe "intercom session here" >/dev/null 2>&1 )
env VDX_INTERCOM=1 python3 -c 'import time; time.sleep(1800)' & PY_PID=$!; disown "$PY_PID" 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  { [ -r "/proc/$PY_PID/environ" ] || ps -wwE -p "$PY_PID" -o command= 2>/dev/null | grep -q 'VDX_INTERCOM=1'; } && break
  python3 -c 'import time; time.sleep(0.2)'
done
mksession py.json "$PY_PID" "$TMP/hop-y" hop-y-mail idle "$SOCKS/b.sock" sid-hop-y-mail
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-y pb-live --body "$B/live.md" 2>&1 )"
says "RED: its intercom session live here — named, with what it does with the letter" "$out" "Its intercom session hop-y-mail is live on this machine (idle): the letter is its work"
says_not "…not the price of a recipient with no session" "$out" "lies until its next session"
says_not "…and still nobody woken by you" "$out" "→ wake one:"
kill "$PY_PID" 2>/dev/null; rm -f "$SESS/py.json"

# hop-z works only on the other machine: registered, its checkout here gone, and a
# transcript of its intercom session there, under vdx host `far`.
mkrepo "$TMP/hop-z" "git@example.com:acme/hop-z.git"
( cd "$TMP/hop-z" && bash "$IC" register --name "hop-z" --describe "the other machine only" >/dev/null 2>&1 )
ZP="$(jq -r '.paths[0]' "$VDM_INTERCOM_ROOT/_registry/hop-z.json")"
rm -rf "$TMP/hop-z"
ZD="$PROJ/$(printf '%s' "$ZP" | LC_ALL=C sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$ZD"
zrec() {  # zrec <stdout of the start line> — a start record of hop-z's session on m-other, then a turn
  jq -cn --arg cwd "$ZP" --arg out "$1" \
    '{type:"attachment", timestamp:"2026-10-04T10:40:00Z", sessionId:"sid-z-far", cwd:$cwd,
      attachment:{type:"hook_success", hookName:"SessionStart:startup", hookEvent:"SessionStart", stdout:$out}}' > "$ZD/sid-z-far.jsonl"
  printf '{"type":"user","timestamp":"2026-10-04T10:57:00Z","sessionId":"sid-z-far","cwd":"%s","turnOrigin":"human","message":{"role":"user","content":"x"}}\n' "$ZP" >> "$ZD/sid-z-far.jsonl"
}
zrec "[intercom] 🪪 You are \`hop-z\` on \`m-other\` — aka: hop-z. Other agents address you by any of these."
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-z pb-old --waits "my release" --body "$B/live.md" 2>&1 )"
says_not "control: a start line that names no vdx host gives no start there" "$out" "vdx ai@"
rm -f "$VDM_INTERCOM_ROOT/hop-z/pb-old.md"
zrec "[intercom] 🪪 You are \`hop-z\` on \`m-other\` (vdx \`far\`) — aka: hop-z. Other agents address you by any of these."
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-z pb-far --waits "my release" --body "$B/live.md" 2>&1 )"
says "RED: waited on, nothing to start here — the move on the other machine" "$out" "⏱ waited on: if nobody takes it within 15 min, start its intercom session on \`m-other\`"
says "RED: …as the line vdx takes there, with the checkout of that session" "$out" "vdx ai@far '$ZP' --intercom --detach"
says "…and when the user gets it" "$out" "Exit 4 (it did not start) or 5 (that machine is full"
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-z pb-far-def --body "$B/live.md" 2>&1 )"
says "RED: deferred, the price names where it was last active" "$out" "it was last active 3 min ago on \`m-other\`"
says_not "…and gives no start: nobody waits on it" "$out" "vdx ai@"
python3 - "$VDM_INTERCOM_ROOT/hop-z/pb-far.md" "$NOW_EPOCH" <<'PYZ'
import sys, re, time
f, now = sys.argv[1], int(sys.argv[2])
t = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now - 20 * 60))
s = open(f, encoding="utf-8").read()
open(f, "w", encoding="utf-8").write(re.sub(r"(?m)^created: .*$", "created: " + t, s, count=1))
PYZ
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" VDM_INTERCOM_NOW="$NOW_EPOCH" VDM_INTERCOM_TODAY=2026-10-04 bash "$IC" sent 2>&1 | grep -A6 'hop-z/pb-far ' )"
says "RED: sent — untaken 20 min, the start there" "$out" "⏱ waited on and untaken for 20 min: start its intercom session on \`m-other\`"
says "…the same line" "$out" "vdx ai@far '$ZP' --intercom --detach"
zrec "[intercom] 🪪 You are \`hop-z\` on \`m-other\` (vdx \`far\`) — aka: hop-z.
📮 Intercom session of \`hop-z\`: the inbox is your work, not a reminder — nobody sits at this session."
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-z pb-far-mail --body "$B/live.md" 2>&1 )"
says "RED: deferred, its intercom session active on the other machine is named" "$out" "On \`m-other\` its intercom session was active 3 min ago: open there, it takes the letter"
says_not "…not as a recipient with no session" "$out" "lies until its next session"
rm -rf "$ZD" "$VDM_INTERCOM_ROOT"/hop-z/pb-*.md "$VDM_INTERCOM_ROOT"/hop-x/pb-*.md "$VDM_INTERCOM_ROOT"/hop-y/pb-*.md

echo "== a note an HQ session leaves its project is for the next HQ session (intercom-work-list-and-deferral, part C) =="
# Measured 2026-12-01 by the infrastructure HQ: notes /vdm:wrap left in HQ sessions
# lay up to 26 days in HQ projects' inboxes — check in an HQ session called each «a
# note … for its next working session: leave it untaken», and in an HQ project the
# next session is an HQ session. send from an HQ session marks the note `session: hq`.
mkrepo "$TMP/hop-h" "git@example.com:acme/hop-h.git"
( cd "$TMP/hop-h" && bash "$IC" register --name "hop-h" --describe "an HQ project" >/dev/null 2>&1 )
HI2="$VDM_INTERCOM_ROOT/hop-h"
( cd "$TMP/hop-h" && PATH="$VX:$PATH" VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-hh-hq bash "$IC" send hop-h hh-note --title "Куда вернуться в HQ" --body "$B/live.md" >/dev/null 2>&1 )
( cd "$TMP/hop-h" && PATH="$VX:$PATH" CLAUDE_CODE_SESSION_ID=sid-hh-work bash "$IC" send hop-h hh-work --title "Рабочей сессии" --body "$B/live.md" >/dev/null 2>&1 )
eq "RED: a note from an HQ session is marked for the next HQ session" "$(grep '^session:' "$HI2/hh-note.md")" "session: hq"
eq "…one from a working session is not" "$(grep -c '^session:' "$HI2/hh-work.md")" "0"
out="$( cd "$TMP/hop-h" && PATH="$VX:$PATH" VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-hh-hq2 bash "$IC" check 2>&1 )"
says "RED: the next HQ session's check calls it its own" "$(printf '%s\n' "$out" | grep -A4 '/hh-note.md')" "a note the last HQ session of this project left for the next one — yours"
says "RED: …and offers to take it" "$(printf '%s\n' "$out" | grep -A6 '/hh-note.md')" "take before work: /vdm:intercom take hh-note"
says "…while the working session's note is still left alone" "$(printf '%s\n' "$out" | grep -A2 '/hh-work.md')" "not for this HQ session: leave it untaken"
out="$( cd "$TMP/hop-h" && printf '{}' | PATH="$VX:$PATH" VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-hh-hq2 bash "$HOOK" 2>&1 )"
says "RED: its start line counts it as waiting for it" "$out" "👑 HQ session of \`hop-h\`: letters are your work, not a reminder. 1 wait now."
rm -f "$HI2"/hh-*.md

echo "== a letter for a time: nobody's until then, waited on from then (intercom-work-list-and-deferral, part D) =="
# The owner (2026-11-30, Q4/Q5): an intercom session holds no wait longer than an
# hour, and the access layer's clock raises the hand on the date. The form agreed
# with it 2026-12-01: `send … --at <time>` writes `wake-at:`; before it the letter is
# `scheduled`, from it `urgent` — the envelope against the clock, nothing rewritten.
mkrepo "$TMP/hop-d" "git@example.com:acme/hop-d.git"
( cd "$TMP/hop-d" && bash "$IC" register --name "hop-d" --describe "a hand with a date" >/dev/null 2>&1 )
DI="$VDM_INTERCOM_ROOT/hop-d"
dsendat() { ( cd "$TMP/hop-d" && PATH="$VX:$PATH" VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-d "$@" 2>&1 ); }
out="$(dsendat dd-later --at 2026-10-05T09:30Z --body "$B/live.md")"; rc=$?
eq "RED: a letter for a time is sent" "$rc" "0"
eq "RED: …its time in the envelope, with seconds" "$(grep '^wake-at:' "$DI/dd-later.md")" "wake-at: 2026-10-05T09:30:00Z"
says "RED: …and send says what happens when" "$out" "⏰ for 2026-10-05T09:30:00Z: until then nobody's"
# wrap-skill DL #18: two sessions gave their last step to such a letter and stayed open for it.
says "RED: a dated note to itself: this session is not the one it wakes, and can be closed" "$out" "never wakes this one. Nothing else left here: offer /vdm:wrap, and tell the user this session can be closed"
says "RED: …and the crystal item names the letter" "$out" "letter: dd-later"
out="$( cd "$TMP/hop-d" && PATH="$VX:$PATH" VDX_INTERCOM=1 VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-d dd-mail --at 2026-10-05T09:30Z --body "$B/live.md" 2>&1 )"
says "an intercom session is told when, as before" "$out" "⏰ for 2026-10-05T09:30:00Z"
says_not "…and not to offer /vdm:wrap: it ends with close" "$out" "/vdm:wrap"
rm -f "$DI/dd-mail.md"
out="$(dsendat dd-past --at 2026-10-04T10:00Z --body "$B/live.md")"; rc=$?
eq "RED: a time already past is refused" "$rc" "2"
[ ! -e "$DI/dd-past.md" ] && ok "…writing nothing" || bad "…writing nothing" "$out"
out="$(dsendat dd-bad --at tomorrow --body "$B/live.md")"; rc=$?
eq "RED: …and one that is not a UTC time" "$rc" "2"
out="$(dsendat dd-both --at 2026-10-05T09:30Z --waits "x" --body "$B/live.md")"; rc=$?
eq "RED: --at with --waits is refused: the time makes it waited on" "$rc" "2"
dmail() { ( cd "$TMP/hop-d" && PATH="$VX:$PATH" VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sid-hop-d-mail VDM_INTERCOM_NOW="$1" bash "$IC" "${@:2}" 2>&1 ); }
out="$(dmail "$NOW_EPOCH" check)"
says "RED: before its time the work list counts it, and lists nothing open" "$out" "1 for a time not come yet (wake-at)"
says_not "…not listed in full" "$out" "/dd-later.md"
eq "…and open-set passes it over" "$(dmail "$NOW_EPOCH" open-set)" ""
eq "…counting it as scheduled" "$(dmail "$NOW_EPOCH" open-set --json | jq -c '.set_aside')" '{"scheduled":1}'
out="$(dmail "$NOW_EPOCH" check --all)"
says "…check --all says when it is due" "$out" "⏰ for 2026-10-05T09:30:00Z — nobody's until then"
LATER_EPOCH=$((NOW_EPOCH + 86400))
out="$(dmail "$LATER_EPOCH" open-set --json)"
eq "RED: from its time it is open and waited on, though a note to itself" "$(printf '%s' "$out" | jq -c '[.open[] | {slug, urgent, wake_at}]')" '[{"slug":"dd-later","urgent":true,"wake_at":"2026-10-05T09:30:00Z"}]'
out="$(dmail "$LATER_EPOCH" check)"
says "RED: …first in the work list, under waited on" "$out" "⏱ Waited on — its sender's work stops until it is answered"
says "…saying since when" "$out" "⏰ due since 2026-10-05T09:30:00Z — waited on"
: > "$TMP/vdx.log"
out="$(dmail "$NOW_EPOCH" close)"; rc=$?
eq "before its time close does not wait for it" "$rc" "0"
out="$(dmail "$LATER_EPOCH" close)"; rc=$?
eq "RED: from its time close refuses while it is untaken" "$rc" "1"
rm -f "$DI"/dd-*.md

echo "== a letter for a time says what its deed is owed: done-by, if-missed (intercom-dated-letter-if-missed) =="
# The owner, 2026-12-04, before ten days away: whether they are woken when the deed
# of a letter for a time is not done, and by when it is to be done, the author of
# the letter decides — a week's wait harms 142 notes, not a payment. The access
# layer's clock reads both from open-set; a typo is refused, never read as "no".
out="$(dsendat dm-pay --at 2026-10-05T09:30Z --done-by 4h --if-missed owner --body "$B/live.md")"; rc=$?
eq "RED: a letter for a time with done-by and if-missed is sent" "$rc" "0"
eq "RED: …done-by in the envelope, a span counted from its time" "$(grep '^done-by:' "$DI/dm-pay.md")" "done-by: 2026-10-05T13:30:00Z"
eq "RED: …if-missed in the envelope" "$(grep '^if-missed:' "$DI/dm-pay.md")" "if-missed: owner"
says "RED: …and send tells its author what the deed is owed" "$out" "to be closed by 2026-10-05T13:30:00Z"
says "…the owner woken" "$out" "the owner is woken (if-missed: owner)"
out="$(dsendat dm-abs --at 2026-10-05T09:30Z --done-by 2026-10-05T11:00Z --body "$B/live.md")"; rc=$?
eq "a done-by as a UTC time is taken too" "$(grep '^done-by:' "$DI/dm-abs.md")" "done-by: 2026-10-05T11:00:00Z"
eq "…and without --if-missed the envelope carries none" "$(grep -c '^if-missed:' "$DI/dm-abs.md")" "0"
says "…send says nobody is woken" "$out" "nobody is woken (no --if-missed)"
out="$(dsendat dm-plain --at 2026-10-05T09:30Z --body "$B/live.md")"
eq "control: a letter for a time without them carries neither" "$(grep -c '^done-by:\|^if-missed:' "$DI/dm-plain.md")" "0"
says_not "…and send says nothing of a deed" "$out" "⌛"
for r in "dm-r1|--at 2026-10-05T09:30Z --if-missed hq|an if-missed value other than owner" \
         "dm-r2|--if-missed owner|--if-missed without --at" \
         "dm-r3|--done-by 4h|--done-by without --at" \
         "dm-r4|--at 2026-10-05T09:30Z --done-by 2026-10-05T09:30Z|a done-by not after its time" \
         "dm-r5|--at 2026-10-05T09:30Z --done-by 0h|a span of nothing" \
         "dm-r6|--at 2026-10-05T09:30Z --done-by soon|a done-by it cannot read"; do
  rs="${r%%|*}"; ra="${r#*|}"; rl="${ra#*|}"; ra="${ra%%|*}"
  # shellcheck disable=SC2086 — the flags split on purpose
  out="$(dsendat "$rs" $ra --body "$B/live.md")"; rc=$?
  if [ "$rc" = 2 ] && [ ! -e "$DI/$rs.md" ]; then ok "RED: refused, writing nothing — $rl"
  else bad "RED: refused, writing nothing — $rl" "rc=$rc; $out"; fi
done
take_as() { ( cd "$TMP/hop-d" && CLAUDE_CODE_SESSION_ID="$1" VDM_INTERCOM_NOW="$LATER_EPOCH" bash "$IC" "${@:2}" >/dev/null 2>&1 ); }
out="$(dmail "$NOW_EPOCH" open-set --json)"
eq "RED: before their time open-set lists each under dated, not due" "$(printf '%s' "$out" | jq -c '[.dated[] | {slug, kind, due}] | sort_by(.slug)')" \
  '[{"slug":"dm-abs","kind":"scheduled","due":false},{"slug":"dm-pay","kind":"scheduled","due":false},{"slug":"dm-plain","kind":"scheduled","due":false}]'
# Taken by a session of this machine that is gone: its mark as `take` writes it.
awk -v m="taken: $WM/hop-d-old session:sid-dm-gone 2026-10-05T09:40:00Z" '/^status:/ && !d { print m; d = 1 } { print }' \
  "$DI/dm-pay.md" > "$DI/dm-pay.tmp" && mv "$DI/dm-pay.tmp" "$DI/dm-pay.md"
take_as sid-dm-2 take dm-abs && take_as sid-dm-2 release dm-abs --note "waits for the bank's answer"
out="$(dmail "$LATER_EPOCH" open-set --json)"
eq "RED: from their time open gives if_missed and done_by" "$(printf '%s' "$out" | jq -c '[.open[] | {slug, if_missed, done_by}]')" \
  '[{"slug":"dm-plain","if_missed":null,"done_by":null}]'
eq "RED: …and dated lists every letter for a time whatever its kind" "$(printf '%s' "$out" | jq -c '[.dated[] | {slug, kind, due, if_missed, done_by}] | sort_by(.slug)')" \
  '[{"slug":"dm-abs","kind":"deferred","due":true,"if_missed":null,"done_by":"2026-10-05T11:00:00Z"},{"slug":"dm-pay","kind":"left","due":true,"if_missed":"owner","done_by":"2026-10-05T13:30:00Z"},{"slug":"dm-plain","kind":"urgent","due":true,"if_missed":null,"done_by":null}]'
says "…a taken one with its mark" "$(printf '%s' "$out" | jq -r '.dated[] | select(.slug == "dm-pay") | .taken')" "session:sid-dm-gone"
says_not "RED: one taken by a session that is gone is not open again: no deed done twice" "$(printf '%s' "$out" | jq -c '.open')" "dm-pay"
out="$(dmail "$LATER_EPOCH" check --all)"
# blk <slug> — that letter's lines in check's output, from its file line to the next letter.
blk() { printf '%s\n' "$out" | awk -v f="/$1.md" '/^  • /{p=0} index($0, f){p=1} p'; }
says "RED: check tells the session that does it by when, and what a miss costs" "$(blk dm-pay)" "⌛ to be closed by 2026-10-05T13:30:00Z"
says "control: …the block is read" "$(blk dm-plain)" "⏰ due since"
says_not "control: nothing of the kind beside a letter for a time without the fields" "$(blk dm-plain)" "⌛"
rm -f "$DI"/dm-*.md

echo "== the eval harness names a session's kind as EVAL_VDX_* (intercom-skill-weight, DL #3) =="
# `claude plugin eval` passes a run only EVAL_* variables, so a case cannot say
# VDX_INTERCOM=1. The kind it names stands in for vdx's own only where vdx set none.
mkrepo "$TMP/hop-e" "git@example.com:acme/hop-e.git"
( cd "$TMP/hop-e" && bash "$IC" register --name "hop-e" --describe "eval seam fixture" >/dev/null 2>&1 )
mkdir -p "$VDM_INTERCOM_ROOT/hop-e"
printf -- '---\nintercom: v1\nfrom: hop-a\nto: hop-e\ncreated: 2026-10-04T10:00:00Z\nslug: ev-one\nstatus: pending\n---\n\n# One\n' > "$VDM_INTERCOM_ROOT/hop-e/ev-one.md"
out="$( cd "$TMP/hop-e" && EVAL_VDX_INTERCOM=1 bash "$IC" check 2>&1 )"
says "RED: EVAL_VDX_INTERCOM=1 makes an intercom session — its check is the work list" "$out" "the work list of this intercom session"
out="$( cd "$TMP/hop-e" && VDX_INTERCOM=0 EVAL_VDX_INTERCOM=1 bash "$IC" check 2>&1 )"
says_not "…but never over a kind vdx set" "$out" "the work list"
out="$( cd "$TMP/hop-e" && printf '{}' | EVAL_VDX_FOCUSED=1 bash "$HOOK" 2>&1 )"
says "RED: EVAL_VDX_FOCUSED=1 makes a focused session at the start line" "$out" "🔇 Focused session"
out="$( cd "$TMP/hop-e" && printf '{}' | VDX_FOCUSED= EVAL_VDX_FOCUSED=1 bash "$HOOK" 2>&1 )"
says_not "…not when vdx set it empty" "$out" "🔇 Focused session"
out="$( cd "$TMP/hop-e" && PATH="$VX:$PATH" EVAL_VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-ev-hq bash "$IC" send hop-e ev-note --body "$B/live.md" 2>&1 )"
eq "RED: EVAL_VDX_HQ=1 makes an HQ session — its note to itself is marked" "$(grep '^session:' "$VDM_INTERCOM_ROOT/hop-e/ev-note.md")" "session: hq"
rm -f "$VDM_INTERCOM_ROOT"/hop-e/ev-*.md

echo "== the sender's side reads deferred: (intercom-sent-ignores-deferred) =="
# Field cases (2026-10-28 … 11-27, four senders): a recipient read its letters and
# released them with `release --note`; `sent` and the start line's 📤 went on
# calling them unpicked, offered a wake, and from vdm 2.83.0 a whole intercom
# session — started three times in one day, each closing with «0 letter(s)
# left», then handed to the owner as a task. The envelope's `status:` stays
# `pending` meanwhile, so `sent` is where the sender learns it (DL #4).
mkrepo "$TMP/hop-sd" "git@example.com:acme/hop-sd.git"
mkrepo "$TMP/hop-sr" "git@example.com:acme/hop-sr.git"
( cd "$TMP/hop-sd" && bash "$IC" register --name "hop-sd" --describe "a sender" >/dev/null 2>&1 )
( cd "$TMP/hop-sr" && bash "$IC" register --name "hop-sr" --describe "a recipient that defers" >/dev/null 2>&1 )
for s in sd-held sd-step sd-open; do ( cd "$TMP/hop-sd" && bash "$IC" send hop-sr "$s" --body "$B/live.md" >/dev/null 2>&1 ); done
( cd "$TMP/hop-sr" && CLAUDE_CODE_SESSION_ID=sid-sr-1 bash "$IC" take sd-held >/dev/null 2>&1 \
  && CLAUDE_CODE_SESSION_ID=sid-sr-1 bash "$IC" release sd-held --note "filed into crystal docs/tasks/footer-year; outcome after the commit" >/dev/null 2>&1 )
( cd "$TMP/hop-sr" && CLAUDE_CODE_SESSION_ID=sid-sr-1 bash "$IC" take sd-step >/dev/null 2>&1 \
  && CLAUDE_CODE_SESSION_ID=sid-sr-1 bash "$IC" release sd-step --note "for the user: rotate the footer key" >/dev/null 2>&1 )
eq "the canary: two of the three letters carry deferred:" "$(grep -l '^deferred: ' "$VDM_INTERCOM_ROOT"/hop-sr/sd-*.md | wc -l | tr -d ' ')" "2"
later="$(python3 -c 'import datetime; print((datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=5)).strftime("%Y-%m-%d"))')"
out="$( cd "$TMP/hop-sd" && PATH="$VX:$PATH" VDM_INTERCOM_TODAY="$later" bash "$IC" sent 2>&1 )"
held="$(printf '%s\n' "$out" | grep -A1 'hop-sr/sd-held ' | tail -1)"
says "RED: sent says a letter released with a note is read and deferred" "$held" "read, and deferred by the recipient at"
says "…with the recipient's note" "$held" "filed into crystal docs/tasks/footer-year; outcome after the commit"
says "…and that nobody is woken or started for it" "$held" "nobody is woken or started"
says_not "RED: …no intercom session started for it" "$held" "vdx ai --intercom"
says_not "…and no wake offered" "$held" "wake one"
stepl="$(printf '%s\n' "$out" | grep -A1 'hop-sr/sd-step ' | tail -1)"
says "RED: a letter released for its user's step says so" "$stepl" "until its user takes a step — rotate the footer key"
says_not "…and is not woken either" "$stepl" "vdx ai --intercom"
openl="$(printf '%s\n' "$out" | grep -A1 'hop-sr/sd-open ' | tail -1)"
says_not "control: the letter nobody released is not called deferred by the recipient" "$openl" "deferred by the recipient"
says "…and is still routed past 3 days" "$openl" "hop-sr"
says "RED: the head line counts the deferred apart" "$out" "3 letter(s) from \`hop-sd\` not picked up yet (oldest first); 2 of them read and deferred by the recipient"
# `waits` routes a letter now — for one the recipient deferred, that was a
# started intercom session finding it deferred, by another door.
: > "$TMP/vdx.log"
out="$( cd "$TMP/hop-sd" && PATH="$VX:$PATH" bash "$IC" waits hop-sr/sd-held "my release waits on it" 2>&1 )"; rc=$?
eq "RED: waits on a letter the recipient deferred is refused" "$rc" "1"
says "…saying why, with the recipient's note" "$out" "was read by its recipient and deferred at"
says "…the note itself" "$out" "filed into crystal docs/tasks/footer-year"
eq "…and writes no waits: into it" "$(grep -c '^waits:' "$VDM_INTERCOM_ROOT/hop-sr/sd-held.md")" "0"
[ ! -s "$TMP/vdx.log" ] && ok "…and runs no vdx" || bad "waits ran vdx for a deferred letter" "$(cat "$TMP/vdx.log")"
out="$( cd "$TMP/hop-sd" && PATH="$VX:$PATH" bash "$IC" waits hop-sr/sd-open "my release waits on it" 2>&1 )"; rc=$?
eq "…control: on a letter nobody released it is taken" "$rc" "0"
out="$( cd "$TMP/hop-sd" && printf '{}' | VDM_INTERCOM_TODAY="$later" bash "$HOOK" )"
says "RED: the start line's 📤 does not count letters the recipient deferred" "$out" "📤 1 of your letters lie unpicked for 3+ days"
rm -f "$VDM_INTERCOM_ROOT/hop-sr/sd-open.md"
out="$( cd "$TMP/hop-sd" && printf '{}' | VDM_INTERCOM_TODAY="$later" bash "$HOOK" )"
says_not "RED: …and with only deferred letters out, says nothing" "$out" "📤"
says "…control: the start line itself ran" "$out" "hop-sd"
# A letter for a time not come yet is nobody's, however old (crystal
# intercom-dated-letter-if-missed): the access layer's clock raises the recipient
# at its time. Offered a wake at three days old, it would be raised before.
at_far="$(python3 -c 'import datetime; print((datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=10)).strftime("%Y-%m-%dT%H:%MZ"))')"
( cd "$TMP/hop-sd" && bash "$IC" send hop-sr sd-dated --at "$at_far" --body "$B/live.md" >/dev/null 2>&1 )
eq "the canary: the letter for a time is there" "$(grep -c '^wake-at: ' "$VDM_INTERCOM_ROOT/hop-sr/sd-dated.md" 2>/dev/null)" "1"
out="$( cd "$TMP/hop-sd" && PATH="$VX:$PATH" VDM_INTERCOM_TODAY="$later" bash "$IC" sent 2>&1 )"
dl="$(printf '%s\n' "$out" | grep -A1 'hop-sr/sd-dated ' | tail -1)"
says "RED: sent says a letter for a time not come yet is nobody's until then" "$dl" "nobody's until then"
says_not "…offers no wake at 5 days old" "$dl" "wake one"
says_not "RED: …nor starts its intercom session" "$dl" "vdx ai --intercom"
says "…the letters released with a note still read as such" "$(printf '%s\n' "$out" | grep -A1 'hop-sr/sd-held ' | tail -1)" "read, and deferred by the recipient at"
out="$( cd "$TMP/hop-sd" && printf '{}' | VDM_INTERCOM_TODAY="$later" bash "$HOOK" )"
says_not "RED: the start line's 📤 does not count it" "$out" "📤"
says "…control: the start line itself ran" "$out" "hop-sd"
rm -rf "$TMP/hop-sd" "$TMP/hop-sr" "$VDM_INTERCOM_ROOT/hop-sr" "$VDM_INTERCOM_ROOT/hop-sd" \
  "$VDM_INTERCOM_ROOT/_registry/hop-sd.json" "$VDM_INTERCOM_ROOT/_registry/hop-sr.json"

ic_done
