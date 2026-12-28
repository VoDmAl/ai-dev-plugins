#!/bin/bash
# intercom-taken.test.sh — a letter arrives with the owner's next message, and a
# session marks what it takes: by its id, live, gone, renamed, and given back.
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
ic_owner_at_b11
# The letters the sections below take, archive and release.
for s in one-peer one-sibling one-stale one-latest; do
  wake_out "$s" >/dev/null
  ic_need "$s lies in the inbox" [ -s "$VDM_INTERCOM_ROOT/hop-b/$s.md" ]
done

echo "-- a letter that was not woken arrives with the owner's next message"
# The owner's choice (DL #3): the letter reaches that session as context of the
# owner's next message, with no turn of its own — on by default, each letter
# once per session, only those that came in after the session started.
mkrepo "$TMP/hop-r" "git@example.com:acme/hop-r.git"
( cd "$TMP/hop-r" && bash "$IC" register --name "hop-r" --describe "arrivals fixture" >/dev/null 2>&1 )
RI="$VDM_INTERCOM_ROOT/hop-r"; mkdir -p "$RI"
letter() {  # letter <file> <created> <title> [<extra envelope line>]
  printf -- '---\nintercom: v1\nfrom: hop-a\nto: hop-r\ncreated: %s\nslug: %s\nstatus: pending\n%s---\n\n# %s\n' \
    "$2" "$1" "${4:+$4
}" "$3" > "$RI/$1.md"
}
letter early "2026-10-04T09:00:00Z" "Before the session"
letter late  "2026-10-04T10:30:00Z" 'A late one, "quoted"'
letter held  "2026-10-04T10:31:00Z" "Taken already" "taken: m1/hop-r-1 2026-10-04T10:32:00Z"
STARTED_MS=$(( $(python3 -c 'import calendar,time; print(calendar.timegm(time.strptime("2026-10-04T10:00:00Z","%Y-%m-%dT%H:%M:%SZ")))') * 1000 ))
jq -n --argjson ms "$STARTED_MS" '{pid: 1, sessionId: "arr-sid", startedAt: $ms, status: "idle"}' > "$SESS/arr.json"
jq -n --argjson ms "$STARTED_MS" '{pid: 1, sessionId: "arr-sid-2", startedAt: $ms, status: "idle"}' > "$SESS/arr2.json"
arrive() { ( cd "$TMP/hop-r" && printf '{"session_id":"%s"}' "$1" | TMPDIR="$TMP/arr-tmp" bash "$REM" 2>&1 ); }
mkdir -p "$TMP/arr-tmp"
out="$(arrive arr-sid)"
says "RED: a letter that came in during the session is named, with no config at all" "$out" '`late` from `hop-a`'
says_not "…not one that was there before the session started" "$out" "early"
says_not "…nor one a session has taken" "$out" "held"
says "…with the receiver's rule: the user's message first, one line, no retelling" "$out" "do not retell the mail"
# Field case 2026-12-24: "retell nothing else — the user's open steps are still on their
# screen" ended an answer with no word of three open questions; the user's next message was
# "go on", and the session went on past them. What is on the screen no hook knows.
says "RED: …what the user has not answered or done stays in the answer" "$out" "What the user has not answered or done yet stays in your answer"
says "…short, not the table again (field case 2026-10-01)" "$out" "a line each"
says_not "RED: …with no claim of what is on the screen" "$out" "on their screen"
printf '%s' "$out" | jq -e . >/dev/null 2>&1 && ok "…as valid hook JSON, a quote in the title included" \
  || bad "…as valid hook JSON, a quote in the title included" "$out"
out="$(arrive arr-sid)"
eq "named once per session" "$out" ""
out="$(arrive arr-sid-2)"
says "…another session hears of it on its own" "$out" '`late` from `hop-a`'
out="$(arrive no-such-sid)"
eq "no session file, no verdict — silent" "$out" ""
out="$( cd "$TMP/hop-r" && printf '{"session_id":"arr-sid-3"}' | VDX_FOCUSED=1 TMPDIR="$TMP/arr-tmp" bash "$REM" 2>&1 )"
eq "a focused session hears nothing" "$out" ""
jq -n --argjson ms "$STARTED_MS" '{pid: 1, sessionId: "arr-sid-4", startedAt: $ms}' > "$SESS/arr4.json"
mkdir -p "$TMP/hop-r/.claude"
printf '{"intercom": {"arrival-line": false}}\n' > "$TMP/hop-r/.claude/vdm-plugins.json"
out="$(arrive arr-sid-4)"
eq "intercom.arrival-line: false turns it off" "$out" ""
rm -rf "$TMP/hop-r/.claude" "$SESS"/arr*.json "$RI"

echo "-- a path two agents hold: the folder says whose it is now"
# vdx, 2026-10-24, before the owner moves the projects' folders: a moved
# project's old path stays in its entry, and a project placed there later
# registers the same path. The longest match tied, and the first entry won.
mkrepo "$TMP/reused" "git@example.com:acme/new-proj.git"
RU="$(cd "$TMP/reused" && pwd -P)"
own() { ( . "$(dirname "$IC")/intercom-common.sh" 2>/dev/null; _intercom_owner_of "$RU/sub" "$1" ) ; }
eq "RED: the tie goes to the agent the folder resolves to" "$(own "$RU	old-proj
$RU	new-proj")" "new-proj"
eq "…in either order" "$(own "$RU	new-proj
$RU	old-proj")" "new-proj"
eq "an old path nobody else claims still names its agent (control)" "$(own "$RU	old-proj")" "old-proj"
eq "a tie the folder resolves to neither stays with the first, as before" "$(own "$RU	old-proj
$RU	other-proj")" "old-proj"
rm -rf "$TMP/reused"

echo "-- taken: a session that takes a letter marks it (wake-one-machine DL #3)"
# Two sessions that each find the same letter by themselves both start on it.
# `take` writes who took it into the envelope; the store carries it to the
# other machine, and pickup, reply and the wake respect it.
# The mark arrives about a minute after it is set, so a list read earlier can
# be stale; `take` is the check that holds, and check offers it beside every
# letter nobody has taken (field case, echelon, 2026-10-21: two works, six
# Syncthing conflicts, the second session told only at `reply`).
out="$( cd "$TMP/hop-b" && bash "$IC" check 2>&1 )"
says "RED: check offers take beside a letter nobody has taken" "$out" "take before work: /vdm:intercom take one-peer"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-11 bash "$IC" take one-peer 2>&1 )"; rc=$?
eq "RED: take succeeds" "$rc" "0"
tk="$(grep '^taken:' "$VDM_INTERCOM_ROOT/hop-b/one-peer.md")"
says "RED: …and writes who took it, machine/session" "$tk" "/hop-b-11 "
out="$( cd "$TMP/hop-b" && bash "$IC" check 2>&1 )"
says "RED: check shows who took a letter" "$out" "taken by"
says_not "…and no longer offers take for it" "$out" "take before work: /vdm:intercom take one-peer"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-22 bash "$IC" take one-peer 2>&1 )"; rc=$?
eq "RED: another session cannot take it" "$rc" "1"
says "…and is told whose it is" "$out" "/hop-b-11"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-22 bash "$IC" pickup one-peer 2>&1 )"; rc=$?
eq "RED: nor archive it" "$rc" "1"
[ -f "$VDM_INTERCOM_ROOT/hop-b/one-peer.md" ] && ok "…the letter stays in the inbox" || bad "…the letter stays in the inbox"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-22 bash "$IC" reply one-peer --done "x" --ball "nobody — closed" 2>&1 )"; rc=$?
eq "RED: nor reply to it" "$rc" "1"
out="$( cd "$TMP/hop-a" && VDM_INTERCOM_NOW="$NOW_EPOCH" VDM_INTERCOM_TODAY=2026-10-04 bash "$IC" sent 2>&1 )"
line="$(printf '%s\n' "$out" | grep -A1 'hop-b/one-peer' | tail -1)"
says "RED: sent says a taken letter is in work" "$line" "taken by"
says_not "…and offers no wake for it" "$line" "SendMessage"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-11 bash "$IC" pickup one-peer 2>&1 )"; rc=$?
eq "RED: the session that took it archives it" "$rc" "0"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-11 bash "$IC" take one-sibling 2>&1 )"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-22 bash "$IC" pickup one-sibling --force 2>&1 )"; rc=$?
eq "RED: --force takes over a letter whose session is gone" "$rc" "0"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-22 bash "$IC" pickup one-stale --grow 2>&1 )"
says "RED: pickup --grow marks the letter taken" "$(grep '^taken:' "$VDM_INTERCOM_ROOT/hop-b/one-stale.md")" "/hop-b-22 "

echo "-- taken by a session that is gone (intercom-taken-by-gone-session)"
# Nobody removes the mark when its session ends, and read as if that session
# were alive it held the letter for good (hq, 2026-10-29): `check` said leave
# it, `sent` said in work. The mark is checked against the sessions live here:
# a named session of this machine that is not live is gone, and the way past
# it is named; another machine is not checked from here; a focused session is
# alive, though nobody wakes it.
markit() { awk -v m="$2" 'NR == 1 { print; print "taken: " m " 2026-10-29T20:19:00Z"; next } { print }' \
  "$VDM_INTERCOM_ROOT/hop-b/$1.md" > "$TMP/mark.tmp" && mv "$TMP/mark.tmp" "$VDM_INTERCOM_ROOT/hop-b/$1.md"; }
for s in tg-gone tg-live tg-nosock tg-other tg-self tg-focus tg-old; do
  ( cd "$TMP/hop-a" && bash "$IC" send hop-b "$s" --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 )
done
env VDX_FOCUSED=1 python3 -c 'import time; time.sleep(1800)' & TGF_PID=$!; disown "$TGF_PID" 2>/dev/null || true
mksession tg-foc.json "$TGF_PID" "$TMP/hop-b" hop-b-tgfocus idle "$SOCKS/b.sock"
markit tg-gone   "$machine/hop-b-dead session:sid-hop-b-dead"
markit tg-live   "$machine/hop-b-11"
markit tg-nosock "$machine/hop-b-nosock session:sid-hop-b-nosock"
markit tg-other  "m-other/hop-b-7"
markit tg-self   "$machine/hop-b-22"
markit tg-focus  "$machine/hop-b-tgfocus"
# A mark written before marks carried an id, and no live session by its name: a
# session resumed since goes by another name (intercom-session-by-id, DL #3).
markit tg-old    "$machine/hop-b-renamed"
tgline() { printf '%s\n' "$1" | grep -A1 "/$2.md" | tail -1; }
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-22 bash "$IC" check 2>&1 )"
says "RED: check names a letter whose session is gone, and the way to take it over" "$(tgline "$out" tg-gone)" "that session is gone: take it over with /vdm:intercom take tg-gone --force"
says "…a live one is left to it, as before" "$(tgline "$out" tg-live)" "leave it to that session"
says_not "…and is not called gone" "$(tgline "$out" tg-live)" "gone"
says "RED: a live pid without its socket is not the session — gone" "$(tgline "$out" tg-nosock)" "that session is gone"
says "RED: another machine is not checked from here, and says so" "$(tgline "$out" tg-other)" "not checked from here"
says "…this session's own mark says so" "$(tgline "$out" tg-self)" "— this session"
says "RED: a focused session is alive, though nobody wakes it" "$(tgline "$out" tg-focus)" "leave it to that session"
says_not "…and is not called gone" "$(tgline "$out" tg-focus)" "gone"
says_not "RED: an old mark with no live session by its name is not called gone" "$(tgline "$out" tg-old)" "gone"
says "…it is not checked, and check says where to look" "$(tgline "$out" tg-old)" "look at its transcript before taking the letter over"
says_not "…offering no ready --force" "$(tgline "$out" tg-old)" "--force"
out="$( cd "$TMP/hop-a" && VDM_INTERCOM_NOW="$NOW_EPOCH" VDM_INTERCOM_TODAY=2026-10-04 bash "$IC" sent 2>&1 )"
gl="$(printf '%s\n' "$out" | grep -A1 'hop-b/tg-gone' | tail -1)"
says "RED: sent does not call a letter of a gone session in work" "$gl" "that session is gone: the session there takes it over with take --force"
says "RED: …and goes on to the wake, since nobody holds the letter" "$(printf '%s\n' "$out" | grep -A2 'hop-b/tg-gone' | tail -1)" "wake"
says "…another machine: not checked from here, nobody to wake" "$(printf '%s\n' "$out" | grep -A1 'hop-b/tg-other' | tail -1)" "not checked from here, nobody to wake"
says "…a live one: in work, as before" "$(printf '%s\n' "$out" | grep -A1 'hop-b/tg-live' | tail -1)" "in work, nobody to wake"
says "RED: …an old mark nobody can check: nobody to wake, not gone" "$(printf '%s\n' "$out" | grep -A1 'hop-b/tg-old' | tail -1)" "not checked from here, nobody to wake"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-22 bash "$IC" take tg-gone 2>&1 )"; rc=$?
eq "take still refuses a letter of a gone session without --force" "$rc" "1"
says "RED: …and says the session is gone, naming the way past it" "$out" "that session is gone — it is not live here. Take it over: intercom take tg-gone --force"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-22 bash "$IC" take tg-old 2>&1 )"; rc=$?
eq "an old mark nobody can check is refused" "$rc" "1"
says "RED: …the refusal says where to look" "$out" "Look at its transcript; --force only once it shows that session ended."
says_not "…and gives no ready --force" "$out" "take tg-old --force"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-22 bash "$IC" take tg-live 2>&1 )"; rc=$?
eq "a letter of a live session is refused" "$rc" "1"
says "RED: …and the refusal says that session is live" "$out" "that session is live here"
says_not "…offering no way past it" "$out" "--force"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-22 bash "$IC" take tg-other 2>&1 )"
says "…another machine: the old words, with the way past it if that session is gone" "$out" "If that session is gone: intercom take tg-other --force"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-22 bash "$IC" take tg-gone --force 2>&1 )"; rc=$?
eq "take --force takes it over" "$rc" "0"
kill "$TGF_PID" 2>/dev/null
rm -f "$SESS/tg-foc.json" "$VDM_INTERCOM_ROOT"/hop-b/tg-*.md

echo "-- two live sessions of one name, and one renamed by --resume: the mark knows them by id (intercom-session-by-id)"
# The harness derives a session's name, and two live sessions of one project here may
# share it (echelon, 2026-11-04; an HQ and an intercom session of another project,
# 2026-11-14: check called the other one's letter "this session", and the letter was
# worked twice). A session resumed with --resume keeps its id under a new name
# (2026-11-09: its own letters read "gone", with --force offered). The mark carries
# the id, between the name and the time (DL #4).
for s in sb-twin sb-gone sb-resume sb-plain; do
  ( cd "$TMP/hop-a" && bash "$IC" send hop-b "$s" --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 )
done
mksession sb-t1.json "$LIVE_PID" "$TMP/hop-b" hop-b-twin idle "$SOCKS/b.sock" sid-twin-1
mksession sb-t2.json "$LIVE_PID" "$TMP/hop-b" hop-b-twin idle "$SOCKS/b.sock" sid-twin-2
sbin()   { ( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID="$1" bash "$IC" "${@:2}" 2>&1 ); }
sbline() { printf '%s\n' "$1" | grep -A1 "/$2.md" | tail -1; }
out="$(sbin sid-twin-1 take sb-twin)"; rc=$?
eq "one of two namesakes takes a letter" "$rc" "0"
says "RED: the mark carries the session's id, between its name and the time" \
  "$(grep '^taken:' "$VDM_INTERCOM_ROOT/hop-b/sb-twin.md")" "taken: $machine/hop-b-twin session:sid-twin-1 20"
out="$(sbin sid-twin-2 check)"
says_not "RED: check in the namesake does not call the letter its own" "$(sbline "$out" sb-twin)" "this session"
says "…it is the other session's, live here" "$(sbline "$out" sb-twin)" "leave it to that session"
says "…shown with the time of the take, the id kept out of it" "$(sbline "$out" sb-twin)" "taken by $machine/hop-b-twin at 20"
out="$(sbin sid-twin-2 take sb-twin)"; rc=$?
eq "RED: the namesake's take is refused" "$rc" "1"
says "…as a live session's letter" "$out" "that session is live here, and the letter is its"
out="$(sbin sid-twin-2 pickup sb-twin)"; rc=$?
eq "RED: …and its pickup" "$rc" "1"
out="$(sbin sid-twin-2 reply sb-twin --done x --ball "nobody — closed")"; rc=$?
eq "RED: …and its reply" "$rc" "1"
out="$(sbin sid-twin-1 check)"
says "…the session that took it reads it as its own (control)" "$(sbline "$out" sb-twin)" "— this session"
# A session leaving with its mark on a letter tells the next one nothing (wrap-skill,
# Sidetrack #5): what it took stands apart from a list that may be long, at its end.
mine() { printf '%s\n' "$1" | grep '^✋' ; }
says "RED: check names what this session took and has not closed" "$(mine "$out")" "✋ Taken by this session: sb-twin — reply or pickup each, or release it with a note."
eq "RED: …below the whole list" "$(printf '%s\n' "$out" | grep -v '^$' | tail -1)" "$(mine "$out")"
eq "…another session's letters are not in it" "$(mine "$(sbin sid-twin-2 check)")" ""
sbin sid-twin-1 take sb-plain >/dev/null
says "RED: …every one of them" "$(mine "$(sbin sid-twin-1 check)")" "session: sb-plain, sb-twin —"
sbin sid-twin-1 release sb-plain --note "waits until the page is up" >/dev/null
says_not "RED-guard: …none given back" "$(mine "$(sbin sid-twin-1 check)")" "sb-plain"
sbin sid-twin-1 take sb-plain >/dev/null; sbin sid-twin-1 release sb-plain >/dev/null
# Waking one of the two: the bare name does not say which (Sidetrack #1). The ref the
# message tool wants for it is in no file here; the tmux pane its listing shows is.
for f in 1 2; do
  jq --arg t "hop-b@m:@$f.%$f" '.tmux = $t' "$SESS/sb-t$f.json" > "$SESS/sb-t$f.tmp" && mv "$SESS/sb-t$f.tmp" "$SESS/sb-t$f.json"
done
for s in sb-addr sb-addr-one; do ( cd "$TMP/hop-a" && bash "$IC" send hop-b "$s" --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 ); done
forsid() { awk -v l="for-session: $2" 'NR == 1 { print; print l; print "reply-to: hop-a/asked"; next } { print }' "$VDM_INTERCOM_ROOT/hop-b/$1.md" > "$TMP/fs.tmp" \
  && mv "$TMP/fs.tmp" "$VDM_INTERCOM_ROOT/hop-b/$1.md"; }
forsid sb-addr sid-twin-2
forsid sb-addr-one sid-hop-b-11
out="$( cd "$TMP/hop-a" && VDM_INTERCOM_NOW="$NOW_EPOCH" VDM_INTERCOM_TODAY=2026-10-04 bash "$IC" sent 2>&1 )"
al="$(printf '%s\n' "$out" | grep -A1 'hop-b/sb-addr ' | tail -1)"
says "RED: waking one of two namesakes asks for the row's ref" "$al" "the answer to a letter of the session hop-b-twin [ref] (2 live sessions here go by hop-b-twin"
says "…and names the row by that session's tmux pane" "$al" "the row with tmux hop-b@m:@2.%2"
ol="$(printf '%s\n' "$out" | grep -A1 'hop-b/sb-addr-one' | tail -1)"
says "…a name no other live session carries stays the address (control)" "$ol" "the answer to a letter of the session hop-b-11 → wake it with SendMessage: "
says_not "…with no ref asked" "$ol" "[ref]"

sbin sid-twin-1 take sb-gone >/dev/null
rm -f "$SESS/sb-t1.json"                      # that session ended; its namesake lives on
out="$(sbin sid-twin-2 check)"
says "RED: a session that ended is gone, though a namesake lives" "$(sbline "$out" sb-gone)" "that session is gone: take it over with /vdm:intercom take sb-gone --force"
out="$(sbin sid-twin-2 take sb-gone)"; rc=$?
eq "…take still asks for --force" "$rc" "1"
says "…and names the way past it" "$out" "Take it over: intercom take sb-gone --force"

mksession sb-r.json "$LIVE_PID" "$TMP/hop-b" hop-b-before idle "$SOCKS/b.sock" sid-resumed
sbin sid-resumed take sb-resume >/dev/null
mksession sb-r.json "$LIVE_PID" "$TMP/hop-b" hop-b-after idle "$SOCKS/b.sock" sid-resumed   # --resume: the id stays, the name goes
out="$(sbin sid-resumed check)"
says "RED: a session resumed under a new name reads its mark as its own" "$(sbline "$out" sb-resume)" "— this session"
out="$(sbin sid-twin-2 check)"
says "RED: …to another session it is live, under its new name" "$(sbline "$out" sb-resume)" "live here as hop-b-after; leave it to that session"
says_not "…not gone, no --force offered" "$(sbline "$out" sb-resume)" "--force"
out="$(sbin sid-resumed pickup sb-resume)"; rc=$?
eq "RED: …and it archives the letter with no --force" "$rc" "0"

out="$(sbin sid-no-file take sb-plain)"
says_not "RED: an id no session file carries is not written: it would read gone at once" \
  "$(grep '^taken:' "$VDM_INTERCOM_ROOT/hop-b/sb-plain.md")" "session:"
says "…the mark names the machine, as before" "$(sbin sid-twin-2 check | grep -A1 '/sb-plain.md' | tail -1)" "not checked from here"
rm -f "$SESS"/sb-*.json "$VDM_INTERCOM_ROOT"/hop-b/sb-*.md "$VDM_INTERCOM_ROOT"/hop-b/_done/sb-*.md

# release — the reverse of take (a demo project's agent, 2026-10-24): a letter taken, looked at
# and found waiting for another agent's move. With no way back, the mark of a
# closed session stayed on it and the next session was refused; it was removed
# by hand with `sed`, past the scripts.
OS="$VDM_INTERCOM_ROOT/hop-b/one-stale.md"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-11 bash "$IC" release one-stale --note "x" 2>&1 )"; rc=$?
eq "RED: another session cannot release a letter it did not take" "$rc" "1"
says "…and is told whose it is" "$out" "/hop-b-22"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-22 bash "$IC" release one-stale --note "  " 2>&1 )"; rc=$?
eq "an empty --note is refused" "$rc" "1"
grep -q '^taken:' "$OS" && ok "…and changes nothing" || bad "…and changes nothing" "the mark is gone"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-22 bash "$IC" release one-stale --note "waits until the
directory moves to the new host" 2>&1 )"; rc=$?
eq "RED: the session that took it releases it, with a note" "$rc" "0"
grep -q '^taken:' "$OS" && bad "RED: …the mark is gone" "$(grep '^taken:' "$OS")" || ok "RED: …the mark is gone"
says "RED: …the note is written, on one line" "$(grep '^deferred:' "$OS")" "Z waits until the directory moves to the new host"
out="$( cd "$TMP/hop-b" && bash "$IC" check 2>&1 )"
says "RED: check shows what the letter waits for" "$out" "— waits until the directory moves to the new host"
says "…and how to pick it up again" "$out" "when the wait is over: /vdm:intercom take one-stale"
says_not "…not as a letter nobody looked at" "$out" "take before work: /vdm:intercom take one-stale"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-11 bash "$IC" take one-stale 2>&1 )"; rc=$?
eq "RED: any session takes a deferred letter" "$rc" "0"
grep -q '^deferred:' "$OS" && bad "…and the note goes with it" "$(grep '^deferred:' "$OS")" || ok "…and the note goes with it"
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-hop-b-11 bash "$IC" release one-stale 2>&1 )"; rc=$?
eq "without a note, release gives the letter back" "$rc" "0"
grep -q '^taken:\|^deferred:' "$OS" && bad "…with no mark at all" "$(grep '^taken:\|^deferred:' "$OS")" || ok "…with no mark at all"
says "…and check offers take for it again" "$( cd "$TMP/hop-b" && bash "$IC" check 2>&1 )" "take before work: /vdm:intercom take one-stale"
out="$( cd "$TMP/hop-b" && bash "$IC" release one-stale 2>&1 )"; rc=$?
eq "a letter nobody took has nothing to release" "$rc" "0"
says "…and says so" "$out" "is not taken — nothing to release"
rm -rf "$PROJ"; rm -f "$VDM_INTERCOM_ROOT"/hop-b/one-*.md

ic_done
