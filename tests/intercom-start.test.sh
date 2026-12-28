#!/bin/bash
# intercom-start.test.sh — the life of an intercom session: a chain that stops,
# its start by the sender, its close; a wake that waits while the owner is there.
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
hq_sleeper VDX_INTERCOM=1; MAIL_PID="$HQ_SLEEPER"
trap 'kill "$LIVE_PID" "$MAIL_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT

echo "-- a chain between intercom sessions stops (intercom-session-wake, item 4)"
# The owner accepted it as a condition of the mode: agents answering each other
# fast may agree on what is the owner's to decide. A link written in a mail
# session is marked `session: mail`; past 3 such links in a row the next one is
# refused and goes to the owner instead. A link from any other session ends the run.
msend() { ( cd "$TMP/$1" && shift && VDX_INTERCOM=1 bash "$IC" send "$@" --waits "the fixture waits" --body "$B/live.md" 2>&1 ); }
( cd "$TMP/hop-a" && bash "$IC" send hop-b ch-0 --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 )
says_not "a letter from an ordinary session carries no session mark" "$(cat "$VDM_INTERCOM_ROOT/hop-b/ch-0.md")" "session:"
out="$(msend hop-b hop-a ch-1 --reply-to hop-b/ch-0)"; rc=$?
eq "an intercom session answers a brief" "$rc" "0"
eq "RED: …and its letter is marked as written in an intercom session" "$(grep '^session:' "$VDM_INTERCOM_ROOT/hop-a/ch-1.md")" "session: mail"
msend hop-a hop-b ch-2 --reply-to hop-a/ch-1 >/dev/null
out="$(msend hop-b hop-a ch-3 --reply-to hop-b/ch-2)"; rc=$?
eq "the third link in a row between intercom sessions still goes" "$rc" "0"
out="$(msend hop-a hop-b ch-4 --reply-to hop-a/ch-3)"; rc=$?
eq "RED: the fourth is refused" "$rc" "4"
says "…naming the run and the chain" "$out" "the last 3 links of this chain were written by intercom sessions"
says "…and where the question goes instead" "$out" "one line on their list at HQ"
[ ! -e "$VDM_INTERCOM_ROOT/hop-b/ch-4.md" ] && ok "…and writes no letter" || bad "a refused link was written"
out="$( cd "$TMP/hop-a" && VDX_INTERCOM=1 bash "$IC" reply ch-3 --done "agreed" --ball "nobody — closed" 2>&1 )"; rc=$?
eq "RED: reply in an intercom session is held by the same limit" "$rc" "4"
[ -f "$VDM_INTERCOM_ROOT/hop-a/ch-3.md" ] && ok "…and the letter stays in the inbox, not archived" || bad "a refused reply archived its letter"
out="$( cd "$TMP/hop-a" && bash "$IC" send hop-b ch-4 --waits "the fixture waits" --reply-to hop-a/ch-3 --body "$B/live.md" 2>&1 )"; rc=$?
eq "a session the owner works in continues the chain" "$rc" "0"
out="$(msend hop-b hop-a ch-5 --reply-to hop-b/ch-4)"; rc=$?
eq "…and after that move the intercom sessions may answer again" "$rc" "0"
rm -f "$VDM_INTERCOM_ROOT"/hop-a/ch-*.md "$VDM_INTERCOM_ROOT"/hop-b/ch-*.md

echo "-- the sender starts the recipient's intercom session, no key (intercom-session-no-key)"
# A letter that arrives by sync starts nothing, so the sender starts the
# intercom session on its own machine — in any project with a working checkout
# here: the owner took the project key away (2026-11-17), and the brake on cost
# is vdx's limit per machine, from 0.63.0, which queues a start past it (exit 5).
# So an older vdx starts nothing. Started, it takes the letter on its first
# turn, so no other session is woken. A note to one's own project is not mail.
# The machine's own vdx must not decide a case: every send below names its shim.
vsend() { ( cd "$TMP/hop-a" && PATH="$VX:$PATH" CLAUDE_CODE_SESSION_ID=self-sid bash "$IC" send hop-b "$@" --waits "the fixture waits" 2>&1 ); }
rm -rf "$TMP/hop-b/.claude"
HB_PATH="$(jq -r '.paths[0]' "$VDM_INTERCOM_ROOT/_registry/hop-b.json")"
out="$(vsend ms-start --body "$B/live.md")"
says "RED: no key anywhere, none live here — the start is named" "$out" "no intercom session of \`hop-b\` is live here — start it with your shell tool now"
says "…as the command vdx takes, with the recipient's checkout here" "$out" "vdx ai --intercom --detach '$HB_PATH'"
says "…and the start replaces the wake" "$out" "no other session is woken"
says "RED: …and says exit 5 is a queue, not an error (vdx 0.63.0)" "$out" "Exit 5 is no error"
says "…naming vdx's queue line" "$out" "⏸ queued:"
says "…and that nothing more is to be done" "$out" "nothing more to do"
says "…and says what exit 4 means, whatever stopped the agent (vdx, 2026-11-03)" "$out" "Exit 4: the agent did not start, whatever stopped it"
says "…the letter meanwhile" "$out" "the letter waits"
says "…and names the one case with a move of its own: the trust prompt" "$out" "does not trust yet"
says "…and whose move it then is" "$out" "hand it to the user, who runs it once at a terminal"
says_not "…so no session is woken beside it" "$out" "→ wake one:"
# Under a filter (intercom-wake-bypasses-send, Sidetrack #3, #4, DL #2): the senders'
# own pipes — `| tail -N`, `| head -N`, `| grep <labels> | head -N` — cut the
# command off its 📮 label and the staged line off the end.
vfilt() { ( cd "$TMP/hop-a" && PATH="$VX:$PATH" CLAUDE_CODE_SESSION_ID=self-sid bash "$IC" send hop-b "$1" --waits "the fixture waits" --body "$B/live.md" 2>&1 | eval "$2" ); }
out="$(vfilt ms-f1 'tail -1')"
says "RED: send | tail -1 leaves the staged line" "$out" "✉️  intercom: staged message → "
says "…of this letter" "$out" "/hop-b/ms-f1.md"
out="$(vfilt ms-f2 'tail -2 | head -1')"
says "RED: send | tail -2 leaves the start of the intercom session, its command on the line" "$out" "📮 start the intercom session of \`hop-b\` now, with your shell tool, and wake no session (exit 5: queued, no error): vdx ai --intercom --detach '$HB_PATH'"
out="$(vfilt ms-f3 'head -2 | tail -1')"
says "RED: send | head -2 leaves it too" "$out" "📮 start the intercom session of \`hop-b\` now, with your shell tool, and wake no session (exit 5: queued, no error): vdx ai --intercom --detach '$HB_PATH'"
out="$(vfilt ms-f4 'grep -F 📮 | tail -1')"
says "RED: a filter by the 📮 label keeps the command, wherever the line" "$out" "vdx ai --intercom --detach '$HB_PATH'"
out="$(vfilt ms-f5 'cat')"
eq "…and the whole output names one start, three times at most" "$(printf '%s\n' "$out" | grep -c "vdx ai --intercom --detach '$HB_PATH'")" "3"
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" CLAUDE_CODE_SESSION_ID=self-sid bash "$IC" send hop-b ms-f6 --waits "the fixture waits" 2>&1 | tail -2 | head -1 )"
says "after a scaffold the line at the end waits for the body too" "$out" "📮 once the body is written, start the intercom session of \`hop-b\`"
rm -f "$VDM_INTERCOM_ROOT"/hop-b/ms-f[1-6].md
out="$( cd "$TMP/hop-a" && PATH="$VX:$PATH" VDM_INTERCOM_TODAY=2026-10-04 bash "$IC" sent 2>&1 )"
says "RED: sent names the same start for a letter still lying there" "$(printf '%s\n' "$out" | grep -m1 'hop-b/ms-start' -A1)" "start it with your shell tool (exit 5: queued, no error): vdx ai --intercom --detach '$HB_PATH'"
out="$(vsend ms-scaffold)"
says "after a scaffold the start waits for the body" "$out" "once the body is written — not before"
out="$(VDX_SHIM_VERSION=0.62.9 vsend ms-old --body "$B/live.md")"
says "RED: a vdx without the machine limit starts none, and says why" "$out" "vdx here is 0.62.9, and only 0.63 or later keeps them to a limit per machine"
says_not "…and no start is named" "$out" "vdx ai --intercom"
says "…the letter goes as before: the wake is chosen" "$out" "wake"
out="$(VDX_SHIM_VERSION=0.100.0 vsend ms-newer --body "$B/live.md")"
says "versions compare as numbers: 0.100 is past 0.63" "$out" "vdx ai --intercom --detach"
out="$(VDX_SHIM_VERSION= vsend ms-novdx --body "$B/live.md")"
# Not a RED against vdm 2.82.0: with no key that one said nothing either. It holds
# the no-vdx branch of intercom_mail_start, which a key no longer hides.
says_not "no vdx here — nothing about an intercom session: a project without vdx hears nothing of it" "$out" "📮"
says "…and the letter goes as before" "$out" "staged message"
# A key left in a project's settings decides nothing any more: the projects remove
# it themselves after the release, and until they do it must not stop a start.
mkdir -p "$TMP/hop-b/.claude"
printf '{"intercom":{"session":false,"mail-session":false}}\n' > "$TMP/hop-b/.claude/vdm-plugins.json"
out="$(vsend ms-off --body "$B/live.md")"
says "RED: a key set to false no longer stops the start" "$out" "vdx ai --intercom --detach '$HB_PATH'"
rm -rf "$TMP/hop-b/.claude"
mksession mail-b.json "$MAIL_PID" "$TMP/hop-b" hop-b-mail idle "$SOCKS/b.sock"
out="$(vsend ms-live --body "$B/live.md")"
says "an intercom session live here is woken, as before" "$out" "→ wake one: hop-b-mail"
says_not "…and none is started" "$out" "vdx ai --intercom"
out="$( cd "$TMP/hop-b" && PATH="$VX:$PATH" bash "$IC" send hop-b ms-self --waits "the fixture waits" --body "$B/live.md" 2>&1 )"
says_not "RED: a note to one's own project does not wake its intercom session" "$out" "wake one: hop-b-mail"
rm -f "$SESS/mail-b.json"
out="$( cd "$TMP/hop-b" && PATH="$VX:$PATH" bash "$IC" send hop-b ms-self2 --waits "the fixture waits" --body "$B/live.md" 2>&1 )"
says_not "RED: …nor starts one" "$out" "vdx ai --intercom"
[ ! -s "$TMP/vdx.log" ] && ok "send never runs vdx itself: it names the start" || bad "send ran vdx" "$(cat "$TMP/vdx.log")"
# The registry lists every checkout seen, the harness's copy of a plugin
# repository among them — listed first in this repository's own entry (vdx,
# 2026-10-27). Started there, the session would wait on a trust prompt (exit 4),
# or work in a copy nobody works in: the first working checkout is the one.
cp "$VDM_INTERCOM_ROOT/_registry/hop-b.json" "$TMP/hop-b.reg.keep"
MKT="$TMP/claude/plugins/marketplaces/hop-b"; mkdir -p "$MKT"
reg_b="$VDM_INTERCOM_ROOT/_registry/hop-b.json"
jq --arg m "$MKT" '.paths = [$m] + .paths' "$reg_b" > "$reg_b.tmp" && mv "$reg_b.tmp" "$reg_b"
out="$(vsend ms-market --body "$B/live.md")"
says "RED: the plugin copy listed first is passed over — the first working checkout is started" "$out" "--detach '$HB_PATH'"
mv -f "$TMP/hop-b.reg.keep" "$VDM_INTERCOM_ROOT/_registry/hop-b.json"
rm -rf "$VDM_INTERCOM_ROOT"/hop-b/ms-*.md

echo "-- an intercom session ends itself with close (intercom-session-wake, DL #13)"
# `vdx ai --close --waiting <n>`, n being the letters it took and leaves for the
# owner, read from `taken:`. A letter nobody took is a letter nobody handled.
mkrepo "$TMP/mail-x" "git@example.com:acme/mail-x.git"
( cd "$TMP/mail-x" && bash "$IC" register --name "mail-x" --describe "a project with an intercom session" >/dev/null 2>&1 )
for s in mx-1 mx-2 mx-3 mx-4 mx-5 mx-6; do ( cd "$TMP/hop-a" && bash "$IC" send mail-x "$s" --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 ); done
( cd "$TMP/mail-x" && bash "$IC" send mail-x mx-note --waits "the fixture waits" --body "$B/live.md" >/dev/null 2>&1 )
mclose() { ( cd "$TMP/mail-x" && PATH="$VX:$PATH" bash "$IC" close 2>&1 ); }
: > "$TMP/vdx.log"
out="$(mclose)"; rc=$?
eq "close outside an intercom session is refused" "$rc" "1"
says "…and says why" "$out" "this is not an intercom session"
out="$(VDX_INTERCOM=1 VDX_FOCUSED=1 mclose)"; rc=$?
eq "…a focused one is not an intercom session either" "$rc" "1"
( cd "$TMP/mail-x" && VDX_INTERCOM=1 bash "$IC" take mx-1 >/dev/null 2>&1 )
awk 'NR == 1 { print; print "taken: m-other/mail-x-mail 2026-10-04T10:00:00Z"; next } { print }' \
  "$VDM_INTERCOM_ROOT/mail-x/mx-2.md" > "$TMP/mx-2" && mv "$TMP/mx-2" "$VDM_INTERCOM_ROOT/mail-x/mx-2.md"
# Taken by a session of this machine that is gone: it waits for the owner too
# (intercom-taken-by-gone-session, DL #4).
awk -v m="$machine" 'NR == 1 { print; print "taken: " m "/mail-x-gone session:sid-mail-x-gone 2026-10-04T10:00:00Z"; next } { print }' \
  "$VDM_INTERCOM_ROOT/mail-x/mx-5.md" > "$TMP/mx-5" && mv "$TMP/mx-5" "$VDM_INTERCOM_ROOT/mail-x/mx-5.md"
# An old mark with no session id, no session by its name: not checked, and counted as
# gone was — a count shows the owner a letter, a miss hides one (intercom-session-by-id, DL #4).
awk -v m="$machine" 'NR == 1 { print; print "taken: " m "/mail-x-old 2026-10-04T10:00:00Z"; next } { print }' \
  "$VDM_INTERCOM_ROOT/mail-x/mx-6.md" > "$TMP/mx-6" && mv "$TMP/mx-6" "$VDM_INTERCOM_ROOT/mail-x/mx-6.md"
( cd "$TMP/mail-x" && VDX_INTERCOM=1 bash "$IC" release mx-4 --note "waits for the deploy" >/dev/null 2>&1 )
out="$(VDX_INTERCOM=1 mclose)"; rc=$?
eq "a letter nobody took keeps the session open" "$rc" "1"
says "RED: …and is named" "$out" "mx-3 — from hop-a"
says_not "…a note the project left for itself is not one of them" "$out" "mx-note"
says_not "…nor a letter taken by a session elsewhere" "$out" "mx-2"
says_not "RED: …nor a letter released with a note — it waits, and says for what" "$out" "mx-4"
[ ! -s "$TMP/vdx.log" ] && ok "…and vdx is not called" || bad "a refused close called vdx" "$(cat "$TMP/vdx.log")"
( cd "$TMP/mail-x" && VDX_INTERCOM=1 bash "$IC" pickup mx-3 >/dev/null 2>&1 )
out="$(VDX_INTERCOM=1 mclose)"; rc=$?
eq "inbox handled — close goes through" "$rc" "0"
eq "RED: …running vdx with the letters this session took, one a gone session of this machine took and one under an old mark nobody can check, left for the owner" "$(cat "$TMP/vdx.log")" "ai --close --waiting 3"
says "…and saying so first" "$out" "3 letter(s) left for the owner"
rm -rf "$VDM_INTERCOM_ROOT/mail-x" "$TMP/vdx.log"
kill "$MAIL_PID" 2>/dev/null

echo "-- close commits this session's notes first where the project grants commit (notes-ride-unnamed-commit, DL #3)"
# Field case (the machines agent, 2026-12-17): intercom sessions ended on «the main
# session will commit», and the main session's next commit named its own paths.
# Under the grant, close keeps the session open while notes it wrote — by its
# transcript — have no commit, and prints the call. The grant is the helper's to
# read: a stub answers --grant here, and no fixture commits.
mkrepo "$TMP/mail-n" "git@example.com:acme/mail-n.git"
( cd "$TMP/mail-n" && bash "$IC" register --name "mail-n" --describe "a project whose intercom session writes notes" >/dev/null 2>&1 )
MN="$TMP/mail-n"
mkdir -p "$MN/docs/tasks/demo" "$MN/docs/tasks/other" "$MN/.claude/memory" "$MN/src"
printf 'x\n' > "$MN/docs/tasks/demo/workitem.md"     # Edit by this session
printf 'x\n' > "$MN/.claude/memory/lesson.md"        # python through Bash, by this session
printf 'x\n' > "$MN/docs/tasks/other/workitem.md"    # only read by this session: another session's
printf 'x\n' > "$MN/src/app.js"                      # written by this session, but code, not a note
GPS="$TMP/gp-shim"; mkdir -p "$GPS"
printf '#!/bin/sh\n[ "$1" = --grant ] && { [ -n "${GP_SHIM_GRANT-}" ] && echo "$GP_SHIM_GRANT"; exit 0; }\nexit 1\n' > "$GPS/git-guard-prepare"
chmod +x "$GPS/git-guard-prepare"
NCFG="$TMP/notes-cfg"; mkdir -p "$NCFG/projects/mail-n"
{
  jq -cn --arg f "$MN/docs/tasks/demo/workitem.md" '{type:"assistant", message:{content:[{type:"tool_use", name:"Edit", input:{file_path:$f, old_string:"a", new_string:"b"}}]}}'
  jq -cn --arg c "python3 - <<'PY'
open('.claude/memory/lesson.md', 'a').write('y')
PY" '{type:"assistant", message:{content:[{type:"tool_use", name:"Bash", input:{command:$c}}]}}'
  jq -cn --arg c "cat docs/tasks/other/workitem.md 2>/dev/null | head" '{type:"assistant", message:{content:[{type:"tool_use", name:"Bash", input:{command:$c}}]}}'
  jq -cn --arg f "$MN/src/app.js" '{type:"assistant", message:{content:[{type:"tool_use", name:"Write", input:{file_path:$f, content:"x"}}]}}'
  printf 'not json at all\n'
} > "$NCFG/projects/mail-n/sid-mail-n.jsonl"
nclose() { ( cd "$MN" && PATH="$GPS:$VX:$PATH" CLAUDE_CONFIG_DIR="$NCFG" CLAUDE_CODE_SESSION_ID="${NSID:-sid-mail-n}" VDX_INTERCOM=1 bash "$IC" close "$@" 2>&1 ); }
: > "$TMP/vdx.log"
out="$(GP_SHIM_GRANT=commit nclose)"; rc=$?
eq "RED: commit granted, notes this session wrote have no commit ⇒ the session stays open" "$rc" "1"
says "RED: …the crystal file it edited is named" "$out" "• docs/tasks/demo/workitem.md"
says "RED: …and the memory it wrote through Bash" "$out" "• .claude/memory/lesson.md"
says "RED: …with the call that commits these paths alone" "$out" "git add -- '.claude/memory/lesson.md' 'docs/tasks/demo/workitem.md' && git-guard-prepare '<subject in the commit format of the project>' -- '.claude/memory/lesson.md'"
says "…and the way out when a check refuses" "$out" "close --leave-notes '<why>'"
says_not "a note it only read is another session's — not named" "$out" "docs/tasks/other"
says_not "…nor code it wrote: notes only" "$out" "src/app.js"
[ ! -s "$TMP/vdx.log" ] && ok "…and vdx is not called" || bad "close called vdx with notes uncommitted" "$(cat "$TMP/vdx.log")"
out="$(GP_SHIM_GRANT=commit nclose --leave-notes "the pre-commit refuses a name in it")"; rc=$?
eq "RED: --leave-notes ⇒ the session closes" "$rc" "0"
says "…naming the notes and why they stay" "$out" "stay without a commit — the pre-commit refuses a name in it"
eq "…through vdx" "$(cat "$TMP/vdx.log")" "ai --close --waiting 0"
: > "$TMP/vdx.log"
out="$(GP_SHIM_GRANT="" nclose)"; rc=$?
eq "no grant ⇒ close goes through as before" "$rc" "0"
says_not "…and says nothing of notes: the session start names them later" "$out" "docs/tasks/demo"
: > "$TMP/vdx.log"
out="$(GP_SHIM_GRANT=push nclose)"; rc=$?
eq "push alone granted ⇒ not a commit grant: close goes through" "$rc" "0"
: > "$TMP/vdx.log"
out="$(GP_SHIM_GRANT=commit NSID=sid-nowhere nclose)"; rc=$?
eq "no transcript of this session ⇒ close goes through" "$rc" "0"
says "…saying the notes were not checked" "$out" "no transcript of this session here"
: > "$TMP/vdx.log"
rm -f "$MN/docs/tasks/demo/workitem.md" "$MN/.claude/memory/lesson.md"
out="$(GP_SHIM_GRANT=commit nclose)"; rc=$?
eq "its notes gone from the changes (committed) ⇒ close goes through, another session's left alone" "$rc" "0"

echo "-- the helper is not on PATH (git-guard-helper-path-unmounted, sidetrack #3)"
# The harness builds the PATH of a session once, and a build cut short leaves plugins' bin/
# out of it: 3 of the 439 sessions that closed in December. close took that for a project
# with no vdm-git, and the notes stayed without a commit unsaid.
printf 'x\n' > "$MN/docs/tasks/demo/workitem.md"; printf 'x\n' > "$MN/.claude/memory/lesson.md"
mkdir -p "$MN/docs/tasks/that's it"; printf 'x\n' > "$MN/docs/tasks/that's it/workitem.md"
PCFG="$TMP/the owner's cfg"; mkdir -p "$PCFG"; cp -R "$NCFG/projects" "$PCFG/"
jq -cn --arg f "$MN/docs/tasks/that's it/workitem.md" '{type:"assistant", message:{content:[{type:"tool_use", name:"Write", input:{file_path:$f, content:"x"}}]}}' >> "$PCFG/projects/mail-n/sid-mail-n.jsonl"
VG="$PCFG/plugins/cache/a market/vdm-git"
GG=git-guard-prepare   # stubs: written out after bin/, the name would make this suite run on every change of the helper
for v in 2.0.0 3.0.0; do
  mkdir -p "$VG/$v/bin" "$VG/$v/.in_use"
  printf '#!/bin/sh\n[ "$1" = --grant ] && { [ -n "${GP_SHIM_GRANT-}" ] && echo "$GP_SHIM_GRANT"; exit 0; }\nprintf "%%s\\n" "$0" "$@" > "$GP_LOG"\n' > "$VG/$v/bin/$GG"
  chmod +x "$VG/$v/bin/$GG"
done
: > "$VG/2.0.0/.in_use/4242"
jq -n --arg r "$VG/3.0.0" '{version: 2, plugins: {"other@a market": [{installPath: "/nowhere"}], "vdm-git@a market": [{scope: "user", installPath: $r}]}}' > "$PCFG/plugins/installed_plugins.json"
# The PATH of such a session: everything but a directory that holds the helper.
NOGP="$(printf '%s\n' "$PATH" | tr ':' '\n' | while IFS= read -r d; do [ -x "$d/git-guard-prepare" ] || printf '%s:' "$d"; done)"; NOGP="${NOGP%:}"
eq "fixture: no helper on that PATH" "$(PATH="$NOGP" bash -c 'command -v git-guard-prepare')" ""
pclose() { ( cd "$MN" && PATH="$VX:$NOGP" CLAUDE_CONFIG_DIR="$PCFG" CLAUDE_PID="${harness_pid-4242}" CLAUDE_CODE_SESSION_ID=sid-mail-n VDX_INTERCOM=1 bash "$IC" close "$@" 2>&1 ); }
: > "$TMP/vdx.log"
out="$(GP_SHIM_GRANT=commit pclose)"; rc=$?
eq "RED: not on PATH, but loaded: commit granted ⇒ the session stays open, as on PATH" "$rc" "1"
says "RED: …the notes are named" "$out" "• docs/tasks/demo/workitem.md"
says "RED: …and the helper of the version this session loaded, by its path" "$out" "/vdm-git/2.0.0/bin/$GG"
says_not "…not the one installed since" "$out" "3.0.0"
[ ! -s "$TMP/vdx.log" ] && ok "…and vdx is not called" || bad "close called vdx with notes uncommitted" "$(cat "$TMP/vdx.log")"
line="$(printf '%s\n' "$out" | grep 'git add --')"
for sh in bash zsh; do
  command -v "$sh" >/dev/null 2>&1 || continue
  rm -f "$TMP/gp.log"; ( cd "$MN" && PATH="$NOGP" GP_LOG="$TMP/gp.log" "$sh" -c "$line" ) >/dev/null 2>&1
  eq "RED: …the printed line runs in $sh, a space and an apostrophe in the helper's path and a note's" "$(sed '2,3d' "$TMP/gp.log" 2>/dev/null)" "$VG/2.0.0/bin/$GG
.claude/memory/lesson.md
docs/tasks/demo/workitem.md
docs/tasks/that's it/workitem.md"
done
eq "RED: …and stages those notes alone" "$(git -C "$MN" diff --cached --name-only | grep -c .)" "3"
git -C "$MN" rm -rq --cached . >/dev/null 2>&1
out="$(harness_pid="" GP_SHIM_GRANT=commit pclose)"; rc=$?
eq "RED: the harness names no process ⇒ the installed version" "$rc" "1"
says "…by its path" "$out" "/vdm-git/3.0.0/bin/$GG"
out="$(GP_SHIM_GRANT="" pclose)"; rc=$?
eq "found by its path, no grant ⇒ close goes through" "$rc" "0"
says_not "…and says nothing of notes" "$out" "docs/tasks/demo"
# Installed, and its files are gone: nothing to commit with, so nothing to refuse for.
mkdir -p "$TMP/gone"; mv "$VG" "$TMP/gone/"
: > "$TMP/vdx.log"
out="$(GP_SHIM_GRANT=commit pclose)"; rc=$?
eq "RED: installed, the helper nowhere, and the project's committed config names no grant ⇒ closes" "$rc" "0"
says_not "…in silence" "$out" "without a commit"
mkdir -p "$MN/.claude"; printf '{"git-guard": {"assistant": ["commit"]}}\n' > "$MN/.claude/vdm-plugins.json"
out="$(pclose)"
says_not "a grant nobody committed is not the project's word" "$out" "without a commit"
( cd "$MN" && git add -f .claude/vdm-plugins.json && git update-ref HEAD "$(git commit-tree -m config "$(git write-tree)")" ) >/dev/null 2>&1
eq "fixture: the grant is in the commit" "$(git -C "$MN" show HEAD:.claude/vdm-plugins.json | jq -r '."git-guard".assistant[0]')" "commit"
: > "$TMP/vdx.log"
out="$(pclose)"; rc=$?
eq "RED: …the committed config grants commit ⇒ still closes: there is nothing to commit with" "$rc" "0"
says "RED: …and says which notes stay, in one line" "$(printf '%s\n' "$out" | grep 'without a commit')" ".claude/memory/lesson.md, docs/tasks/demo/workitem.md, docs/tasks/that's it/workitem.md"
says "…and why" "$out" "git-guard-prepare was not found"
eq "…through vdx" "$(cat "$TMP/vdx.log")" "ai --close --waiting 0"
out="$(pclose --leave-notes "the user takes them")"
says "…with --leave-notes, by the reason given" "$out" "stay without a commit — the user takes them"
rm -f "$PCFG/plugins/installed_plugins.json"
out="$(pclose)"; rc=$?
eq "RED: vdm-git not installed ⇒ close goes through" "$rc" "0"
says_not "…and says nothing: this project has nothing to commit with" "$out" "without a commit"
rm -rf "$VDM_INTERCOM_ROOT/mail-n" "$TMP/vdx.log"

echo "-- the owner may be at it: the wake waits (intercom-wake-timing DL #3)"
# Field case (echelon, 2026-10-01): the owner was answering a round of
# questions; a wake made a turn in that session, and the turn retold what
# already stood on the screen. Measured 2026-10-13: half of the owner's replies
# come within 3.3 min of the turn before, 78% within 15. A session is woken
# only after 15 min idle (or shell); busy and waiting are never woken.
stamp live-b.json idle 5
out="$(wake_out eng-idle-fresh)"
says "RED: idle for 5 min where the owner typed last — not woken" "$out" "do not wake here"
says_not "…no wake line" "$out" "→ wake one:"
says "…the line says why" "$out" "idle for 5 min, and most replies come within 15"
says "…and how the letter gets there" "$out" "with your next message there"
stamp live-b.json busy 40
out="$(wake_out eng-busy)"
says "RED: busy — not woken, however long ago it started" "$out" "busy: a turn is running"
# 30 min, not more: a stamp older than the owner's last turn there (10:20)
# means that turn went into the same conversation elsewhere — another verdict.
stamp live-b.json waiting 30
out="$(wake_out eng-waiting)"
says "RED: waiting on a question — not woken" "$out" "waiting: a question or a permission is on its screen"
# `shell`: the turn is over, a background task of the session still runs — the
# owner's move, as idle (observed 2026-10-13, DL #4).
stamp live-b.json shell 5
out="$(wake_out eng-shell)"
says "RED: shell for 5 min — not woken, named as it is" "$out" "which is shell for 5 min"
stamp live-b.json shell 20
out="$(wake_out eng-shell-quiet)"
says "…shell for 20 min — woken, as idle" "$out" "→ wake one: hop-b-11"
stamp live-b.json idle 20
out="$(wake_out eng-idle-quiet)"
says "idle for 20 min — woken, as before" "$out" "→ wake one: hop-b-11"
stamp live-b.json busy 1
out="$( cd "$TMP/hop-a" && VDM_INTERCOM_NOW="$NOW_EPOCH" VDM_INTERCOM_TODAY=2026-10-04 bash "$IC" sent 2>&1 )"
says "RED: sent follows the same rule" "$(printf '%s\n' "$out" | grep -m1 'eng-busy' -A1)" "do not wake here"
# No turn of the owner's: the most recently active session nobody is at.
mv "$PROJ" "$PROJ.off"
out="$(wake_out eng-all)"
says "RED: with no turn of the owner's, every session engaged — nobody woken" "$out" "do not wake here"
says "…each named with its state" "$out" "hop-b-22 is busy"
stamp live-b.json idle 20
stamp busy-b.json busy 1        # the most recently active one — and busy
out="$(wake_out eng-pass)"
says "RED: …and with one idle long enough, that one — the busy one passed over" "$out" "→ wake one: hop-b-11"
says "…named as passed over" "$out" "passed over: hop-b-22 is busy"
stamp live-a.json busy 1
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-x VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" pickup eng-pass 2>&1 )"
says "RED: no receipt into a session the sender may be at" "$out" "no receipt here"
mv "$PROJ.off" "$PROJ"
jq 'del(.statusUpdatedAt) | .status = "idle"' "$SESS/live-a.json" > "$SESS/live-a.tmp" && mv "$SESS/live-a.tmp" "$SESS/live-a.json"
jq '.status = "idle" | .statusUpdatedAt = 1791109205000' "$SESS/live-b.json" > "$SESS/live-b.tmp" && mv "$SESS/live-b.tmp" "$SESS/live-b.json"
jq 'del(.statusUpdatedAt) | .status = "busy"' "$SESS/busy-b.json" > "$SESS/busy-b.tmp" && mv "$SESS/busy-b.tmp" "$SESS/busy-b.json"
rm -f "$VDM_INTERCOM_ROOT"/hop-b/eng-*.md

ic_done
