#!/bin/bash
# intercom-for-session.test.sh — a letter for one session that is no answer
# (docs/tasks/intercom-send-for-session): `send --for-session <id>`, what it refuses and
# what it only warns of; and a letter continuing the sender's own letter, which goes to
# the session that one was for.
#
# The refusals cost the sender the letter, so each path one project may have — a folder
# moved away, a sub-directory, a worktree, a folder nobody knows — is a case that must NOT
# be refused.
#
# No commit anywhere: the worktree is made of an unborn branch (`--orphan`), or skipped.
# Run: bash tests/intercom-for-session.test.sh   (exit 0 = all pass)
# On another copy of the plugin: INTERCOM_SCRIPTS=<dir>/scripts
set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ VDX_HOST CLAUDE_CODE_SESSION_ID CLAUDE_PROJECT_DIR TMUX TMUX_PANE \
      EVAL_VDX_FOCUSED EVAL_VDX_INTERCOM EVAL_VDX_HQ 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPTS="${INTERCOM_SCRIPTS:-$REPO_ROOT/plugins/vdm/scripts}"
IC="$SCRIPTS/intercom.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "did not mention: $3"$'\n'"      got: $2" ;; esac; }
says_not() {
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there; assert silence instead"; return; }
  case "$2" in *"$3"*) bad "$1" "should not mention: $3"$'\n'"      got: $2" ;; *) ok "$1" ;; esac
}
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
command -v jq >/dev/null 2>&1 || { echo "intercom-for-session: jq is required" >&2; exit 1; }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t forsess)"; TMP="$(cd "$TMP" && pwd -P)"
SOCK="$(mktemp -d /tmp/icfs.XXXXXX)"
sleep 3600 & LIVE=$!; disown "$LIVE" 2>/dev/null || true
trap 'kill "$LIVE" 2>/dev/null; rm -rf "${TMP:?}" "${SOCK:?}"' EXIT
export HOME="$TMP/home" TMPDIR="$TMP/tmpdir" VDM_INTERCOM_ROOT="$TMP/store" CLAUDE_CONFIG_DIR="$TMP/cfg"
export VDM_INTERCOM_SYNC_CHECK=off   # nor this machine's Syncthing
SESS="$CLAUDE_CONFIG_DIR/sessions"; PROJ="$CLAUDE_CONFIG_DIR/projects"
mkdir -p "$HOME" "$TMPDIR" "$VDM_INTERCOM_ROOT/_registry" "$SESS" "$PROJ" "$TMP/bin"
printf '#!/bin/sh\necho "vdx 0.85.0"\n' > "$TMP/bin/vdx"
printf '#!/bin/sh\nprintf "mac-one\\n"\n' > "$TMP/bin/scutil"
chmod +x "$TMP/bin/vdx" "$TMP/bin/scutil"
export PATH="$TMP/bin:$PATH"
python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$SOCK/s"
printf 'the work\n' > "$TMP/body.md"
NOW="$(date +%s)"
utc() { date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }

repo() {  # repo <dir> <remote name or ->
  mkdir -p "$1"; git -C "$1" init -q
  [ "$2" = - ] || git -C "$1" remote add origin "git@example.com:acme/$2.git"
}
for p in fa fb fc; do   # fa writes, fb receives, fc is another project
  repo "$TMP/$p" "$p"
  ( cd "$TMP/$p" && bash "$IC" register --name "$p" --describe "fixture $p" >/dev/null 2>&1 )
done
A="$VDM_INTERCOM_ROOT/fa"; B="$VDM_INTERCOM_ROOT/fb"; mkdir -p "$A/_done" "$B/_done"

# as <project> <session id or -> <command…>
as() { local p="$1" s="$2"; shift 2
  if [ "$s" = - ]; then ( cd "$TMP/$p" && VDM_INTERCOM_NOW="$NOW" bash "$IC" "$@" 2>&1 )
  else ( cd "$TMP/$p" && CLAUDE_CODE_SESSION_ID="$s" VDM_INTERCOM_NOW="$NOW" bash "$IC" "$@" 2>&1 ); fi; }
# script <slug> <id> [flags] — as the access layer calls it: no session of its own.
script() { local slug="$1" id="$2"; shift 2; as fa - send fb "$slug" --title "T $slug" --body "$TMP/body.md" --for-session "$id" "$@"; }
# live <id> <name> <dir> [<status> [<idle s>]]
live() { jq -n --argjson pid "$LIVE" --arg id "$1" --arg n "$2" --arg d "$3" --arg st "${4:-idle}" --arg k "$SOCK/s" \
  --argjson u "$(( (NOW - ${5:-3600}) * 1000 ))" \
  '{pid:$pid, sessionId:$id, cwd:$d, name:$n, status:$st, messagingSocketPath:$k, statusUpdatedAt:$u}' > "$SESS/$1.json"; }
# ran <folder> <id> <cwd>… — a transcript whose turns ran in those directories.
ran() { local d="$1" id="$2" c; shift 2; mkdir -p "$PROJ/$d"
  for c in "$@"; do printf '{"type":"user","timestamp":"%s","sessionId":"%s","cwd":"%s"}\n' "$(utc $((NOW - 90000)))" "$id" "$c" >> "$PROJ/$d/$id.jsonl"; done; }
field() { grep "^$2:" "$1" 2>/dev/null; }
wrote() {  # wrote <what> <slug> <id> — the letter lies there, with the field
  eq "$1" "$(field "$B/$2.md" for-session)" "for-session: $3"; }
refused() {  # refused <what> <rc> <slug> <output> <text>
  eq "$1: exit 6" "$2" 6
  if [ -e "$B/$3.md" ]; then bad "…nothing written" "$3.md is there"; else ok "…nothing written"; fi
  says "…saying why" "$4" "$5"; }

echo "== the key writes the field =="
ran b1 s-live "$TMP/fb"; live s-live fb-live "$TMP/fb"
out="$(script k-live s-live)"; rc=$?
eq "RED: send --for-session goes out" "$rc" 0
wrote "RED: …with the field" k-live s-live
eq "…once, inside the envelope" "$(awk 'NR>1 && /^---$/ {exit} /^for-session:/ {n++} END {print n+0}' "$B/k-live.md")" 1
eq "…and no session of the sender's" "$(field "$B/k-live.md" from-session)" ""
says "the staged line is there for a script to read" "$out" "staged message → $B/k-live.md"
says "RED: a live session is the one woken, no --waits needed" "$out" "→ wake one: fb-live — the session the letter is for"
says "…as a letter for it" "$out" "↩ for the session fb-live of \`fb\` — the letter is that session's alone."
says_not "…not called an answer: it answers nothing" "$out" "answer"
says_not "…nor deferred" "$out" "deferred"
says_not "…and checked, so no warning" "$out" "⚠️"
out="$(script k-eq s-live --waits 'the fixture waits')"
wrote "with --waits as well" k-eq s-live
says "RED: …the same session, and no intercom session started" "$out" "→ wake one: fb-live"
says_not "…none" "$out" "start it with your shell tool"
( cd "$TMP/fa" && bash "$IC" send fb k-form --body "$TMP/body.md" --for-session=s-live >/dev/null 2>&1 )
wrote "RED: --for-session=<id> is the same key" k-form s-live
out="$(as fa - send fb k-plain --body "$TMP/body.md")"
eq "control: an ordinary letter has no field" "$(field "$B/k-plain.md" for-session)" ""
says "…and is deferred as before" "$out" "⏸ deferred"

echo "== whose the letter is =="
out="$(as fb s-other check --all)"
says "RED: check elsewhere leaves it to that session" "$out" "for the session fb-live, live here — leave it to that session"
out="$(as fb s-other take k-live)"; rc=$?
eq "RED: take elsewhere is refused" "$rc" 1
says "…naming the session, not an answer" "$out" "'k-live' is for the session fb-live, live here"
out="$(as fb s-live check --all)"
says "RED: in that session it is its own" "$out" "for this session — yours"
out="$(as fa - sent)"
says "RED: sent wakes that session" "$(printf '%s\n' "$out" | grep -A1 'fb/k-live ' | tail -1)" "for the session fb-live → wake it with SendMessage"
says "…its text says whose it is" "$(printf '%s\n' "$out" | grep -A1 'fb/k-live ' | tail -1)" "For this session: /vdm:intercom check"
as fb s-live take k-live >/dev/null; eq "that session takes it" "$?" 0

live s-live fb-live "$TMP/fb" idle 300
out="$(script k-quiet s-live --waits 'the fixture waits')"
says "a session the user may be at is not woken" "$out" "do not wake here: fb-live is idle for 5 min"
live s-live fb-live "$TMP/fb"

echo "== refused where the mistake is known =="
out="$(script r-chars '../s-live')"; refused "RED: not an id" "$?" r-chars "$out" "takes a session id"
out="$(script r-empty '')"; refused "RED: an empty id" "$?" r-empty "$out" "takes a session id"
out="$(as fa s-me send fb r-self --body "$TMP/body.md" --for-session s-me)"
refused "RED: this very session" "$?" r-self "$out" "is this very session"
ran c1 s-foreign "$TMP/fc"
out="$(script r-foreign s-foreign)"
refused "RED: a session of another project, by its transcript" "$?" r-foreign "$out" "is a session of \`fc\`, not of \`fb\`"
live s-foreign2 fc-live "$TMP/fc"
out="$(script r-foreign2 s-foreign2)"
refused "RED: …by the directory of a live one" "$?" r-foreign2 "$out" "is a session of \`fc\`, not of \`fb\`"
if [ -d "$VDM_INTERCOM_ROOT/ghost" ]; then bad "no inbox before" ""; fi
out="$( cd "$TMP/fa" && bash "$IC" send ghost r-ghost --first-contact --body "$TMP/body.md" --for-session s-foreign 2>&1 )"
eq "RED: a first contact is refused the same" "$?" 6
if [ -e "$VDM_INTERCOM_ROOT/ghost" ]; then bad "…and makes no inbox" "it is there"; else ok "…and makes no inbox"; fi

echo "== never refused where it is one project under another path =="
# passes <what> <slug> <id> [warn] — goes out with the field; a warning only when asked for
passes() { local o r; o="$(script "$2" "$3")"; r=$?
  eq "$1" "$r:$(field "$B/$2.md" for-session)" "0:for-session: $3"
  if [ "${4:-}" = warn ]; then says "…with a warning" "$o" "⚠️"; else says_not "…and no warning" "$o" "⚠️"; fi; }
mkdir -p "$TMP/fb/docs/deep"; ran c1 s-sub "$TMP/fb/docs/deep"
passes "RED: a sub-directory — in a transcript folder named after another project" p-sub s-sub
jq --arg p "$TMP/old/fb" '.paths += [$p]' "$VDM_INTERCOM_ROOT/_registry/fb.json" > "$TMP/r" && cp "$TMP/r" "$VDM_INTERCOM_ROOT/_registry/fb.json"
ran old s-moved "$TMP/old/fb"
passes "RED: a folder since moved away, its old path in the registry" p-moved s-moved
for p in fa fc; do   # one before fb in the registry, one after: the first row is not the answer
  jq --arg p "$TMP/old/fb" '.paths += [$p]' "$VDM_INTERCOM_ROOT/_registry/$p.json" > "$TMP/r" && cp "$TMP/r" "$VDM_INTERCOM_ROOT/_registry/$p.json"
done
passes "RED: …and that old path registered by other projects too" p-moved2 s-moved
repo "$TMP/clone2" fb; ran cl s-clone "$TMP/clone2"
passes "RED: a second clone the registry does not know, by its remote" p-clone s-clone
repo "$TMP/fc/inner" fb; ran in s-inner "$TMP/fc/inner"
passes "RED: …even inside another project's folder" p-inner s-inner
ran two s-two "$TMP/gone/away" "$TMP/fb"
passes "RED: one directory of the session is enough" p-two s-two
ran foo s-cd "$TMP/fc" "$TMP/fb"
passes "RED: …a later one too: doubt is no refusal" p-cd s-cd
ran far s-far "/nowhere/else/fb"
passes "RED: a path of another machine, unknown here" p-far s-far warn
mkdir -p "$TMP/plain"; ran pl s-plain "$TMP/plain"
passes "RED: a folder that is no project" p-plain s-plain warn
repo "$TMP/new-one" new-one; ran nw s-new "$TMP/new-one"
passes "RED: a project the directory does not know" p-new s-new warn
out="$( cd "$TMP/fa" && bash "$IC" send new-one p-first --first-contact --body "$TMP/body.md" --for-session s-new 2>&1 )"; rc=$?
eq "RED: …unless it is the very one written to, for the first time" "$rc:$(field "$VDM_INTERCOM_ROOT/new-one/p-first.md" for-session)" "0:for-session: s-new"
says_not "…known by its folder, so no warning" "$out" "⚠️  session"
ran gs s-gonein "$TMP/fc/was-here"
passes "RED: a vanished folder inside another project's" p-gonein s-gonein warn
mkdir -p "$PROJ/nc"; printf '{"type":"summary"}\n' > "$PROJ/nc/s-nocwd.jsonl"
passes "RED: a transcript with no directory in it" p-nocwd s-nocwd warn
passes "RED: no transcript here yet" p-absent s-absent warn
says "…saying it was not checked" "$(script p-absent2 s-absent)" "no transcript of session s-absent on this machine"
# A worktree of a repository with no remote: its folder's name is another identity.
repo "$TMP/lone" -; ( cd "$TMP/lone" && bash "$IC" register --name lone --describe "no remote" >/dev/null 2>&1 )
if git -C "$TMP/lone" worktree add -q --orphan -b side "$TMP/fc-side" >/dev/null 2>&1; then
  repo "$TMP/other" fc-side
  ( cd "$TMP/other" && bash "$IC" register --name fc-side --describe "namesake of the worktree" >/dev/null 2>&1 )
  ran wt s-wt "$TMP/fc-side"
  out="$( cd "$TMP/fa" && bash "$IC" send lone p-wt --body "$TMP/body.md" --for-session s-wt 2>&1 )"; rc=$?
  eq "RED: a worktree is its main checkout's project" "$rc:$(field "$VDM_INTERCOM_ROOT/lone/p-wt.md" for-session)" "0:for-session: s-wt"
else
  printf '  - skipped: this git has no `worktree add --orphan`\n'
fi
out="$( cd "$TMP/fa" && GIT_DIR="$TMP/fc/.git" CLAUDE_CODE_SESSION_ID= bash -c 'cd "$1" && unset X; exec bash "$2" send fb p-gitdir --body "$3" --for-session s-clone' _ "$TMP/fa" "$IC" "$TMP/body.md" 2>&1 )"
eq "a git hook's GIT_DIR does not speak for the session's folder" "$(field "$B/p-gitdir.md" for-session)" "for-session: s-clone"

echo "== a session that is gone =="
ran b1 s-gone "$TMP/fb"
out="$(script g-1 s-gone)"; rc=$?
eq "RED: written, not refused" "$rc:$(field "$B/g-1.md" for-session)" "0:for-session: s-gone"
says "…an ordinary letter" "$out" "the session the letter is for is gone — an ordinary letter"
says "…so without --waits it is deferred" "$out" "⏸ deferred"
out="$(as fb s-other check --all)"
says "…check says the same" "$out" "for a session that is gone — an ordinary letter"
as fb s-other take g-1 >/dev/null; eq "…and anybody takes it" "$?" 0
printf '{"hookEvent":"SessionStart","type":"hook_success","cwd":"%s","content":"[intercom] 🪪 You are `fb` on `mac-two`"}\n{"type":"assistant","timestamp":"%s"}\n' \
  "$TMP/fb" "$(utc $((NOW - 1800)))" > "$PROJ/b1/s-away.jsonl"
out="$(script g-away s-away)"
says "RED: on the other machine: named, not woken" "$out" "↩ for a session of \`fb\` on \`mac-two\`, active 30 min ago"
says "…from here" "$out" "it cannot be woken from here"
says "…sent as well" "$(as fa - sent | grep -A1 'fb/g-away ' | tail -1)" "for a session on \`mac-two\`, active 30 min ago"

echo "== with --reply-to =="
as fb s-live send fa q-1 --body "$TMP/body.md" >/dev/null
eq "control: the brief names its session" "$(field "$A/q-1.md" from-session)" "from-session: s-live"
out="$(as fa s-me send fb x-same --reply-to fa/q-1 --body "$TMP/body.md" --for-session s-live)"
wrote "RED: the id --reply-to gives anyway is no conflict" x-same s-live
says "…and it is an answer" "$out" "the answer to a letter of the session fb-live"
out="$(as fa s-me send fb x-diff --reply-to fa/q-1 --body "$TMP/body.md" --for-session s-gone)"
refused "RED: another id" "$?" x-diff "$out" "--for-session s-gone, but --reply-to fa/q-1 takes the letter to the session s-live"
as fc s-foreign send fa q-c --body "$TMP/body.md" >/dev/null
as fa s-me send fb x-relay --reply-to fa/q-c --body "$TMP/body.md" --for-session s-live >/dev/null
wrote "RED: a relay of a third party's letter takes the key" x-relay s-live

echo "== a chain of three: the sender continues its own letter (Sidetrack #4) =="
as fa s-me reply q-1 --slug t-2 --done done --ball "nobody — closed" >/dev/null
wrote "control: the outcome goes to the session that asked" t-2 s-live
out="$(as fa s-me send fb t-3 --reply-to fb/t-2 --body "$TMP/body.md")"
wrote "RED: the letter that continues it goes there too" t-3 s-live
says "RED: …that session alone is woken" "$out" "→ wake one: fb-live"
says "…and it is no answer to its letter" "$out" "↩ for the session fb-live of"
out="$(as fa s-me send fb t-4 --reply-to fb/t-3 --topic 'a neighbour guessed' --body "$TMP/body.md")"
wrote "RED: the fourth link as well" t-4 s-live
says "…a guessed --topic does not take it elsewhere" "$out" "→ wake one: fb-live"
as fb s-live pickup t-2 >/dev/null
as fa s-me send fb t-5 --reply-to fb/t-2 --body "$TMP/body.md" >/dev/null
wrote "RED: …also once that letter is archived" t-5 s-live
out="$(as fa s-me send fb t-6 --reply-to fb/t-2 --for-session s-gone --body "$TMP/body.md")"
refused "RED: the key against the inherited id" "$?" t-6 "$out" "takes the letter to the session s-live"
as fa s-me send fc t-other --reply-to fb/t-2 --body "$TMP/body.md" >/dev/null
eq "RED-guard: a letter to another agent inherits nothing" "$(field "$VDM_INTERCOM_ROOT/fc/t-other.md" for-session)" ""
as fc s-foreign send fb t-third --reply-to fb/t-2 --body "$TMP/body.md" >/dev/null
eq "RED-guard: nor does another agent continuing it" "$(field "$B/t-third.md" for-session)" ""
as fa s-me send fb t-p2 --reply-to fb/k-plain --body "$TMP/body.md" >/dev/null
eq "control: a letter for no session gives none" "$(field "$B/t-p2.md" for-session)" ""
live s-live fb-live "$TMP/fb" idle 300
as fa s-me send fb t-w --reply-to fb/t-3 --waits "ours waits" --body "$TMP/body.md" >/dev/null
out="$(as fa s-me send fb t-w2 --reply-to fb/t-w --body "$TMP/body.md")"
says "RED: our own wait on the letter before does not lift that session's quiet window" "$out" "do not wake here: fb-live is idle for 5 min"
says "RED: …in sent either" "$(as fa s-me sent | grep -A1 'fb/t-w2 ' | tail -1)" "do not wake here: it is idle for 5 min"
rm -f "$SESS/s-live.json"
out="$(as fa s-me send fb t-7 --reply-to fb/t-3 --body "$TMP/body.md")"
wrote "RED: its session gone, the field is still written" t-7 s-live
says "…and the letter is ordinary" "$out" "is gone — an ordinary letter"

echo "== the owner's last turn is in the session that runs the command =="
# It is in no list of live sessions — nobody wakes itself — and was called closed
# (intercom-session-start-counts-as-user-turn, Sidetrack #1). No intercom session can be
# started here, or `sent` prints its start instead of a choice: vdx is not on this PATH.
mkdir -p "$TMP/novdx"
for t in jq git python3; do ln -sf "$(type -P "$t")" "$TMP/novdx/$t"; done
ln -sf "$TMP/bin/scutil" "$TMP/novdx/scutil"
own() { ( PATH="$TMP/novdx:/usr/bin:/bin:/usr/sbin:/sbin"; hash -r; as "$@" ); }
if ( PATH="$TMP/novdx:/usr/bin:/bin:/usr/sbin:/sbin"; hash -r; command -v vdx >/dev/null 2>&1 ); then bad "control: no vdx on that PATH"; else ok "control: no vdx on that PATH"; fi
SELF="was in this very session, the one running this command — it needs no wake, and no other is woken in its place"
live s-live fb-live "$TMP/fb"; live s-self fb-self "$TMP/fb"
mkdir -p "$PROJ/bs"
printf '{"type":"attachment","sessionId":"s-self","cwd":"%s","attachment":{"type":"hook_success","hookEvent":"SessionStart","stdout":"[intercom] 🪪 You are `fb` on `mac-one`"}}\n' "$TMP/fb" \
  | sed 's/"type":"hook_success","hookEvent":"SessionStart"/"type":"hook_success","hookName":"SessionStart:startup","hookEvent":"SessionStart"/' > "$PROJ/bs/s-self.jsonl"
printf '{"type":"user","timestamp":"%s","sessionId":"s-self","cwd":"%s","turnOrigin":"human","message":{"content":"x"}}\n' "$(utc $((NOW - 120)))" "$TMP/fb" >> "$PROJ/bs/s-self.jsonl"
out="$(own fb s-self send fb own-1 --waits "the fixture waits" --body "$TMP/body.md")"
says "RED: send to its own project names the session that sends" "$out" "$SELF"
says_not "RED: …not a closed one" "$out" "no longer live"
says_not "…and wakes no other, as before" "$out" "→ wake one"
own fa s-self send fb own-2 --waits "the fixture waits" --body "$TMP/body.md" >/dev/null
says "RED: sent, from another checkout, the same" "$(own fa s-self sent | grep -A1 'fb/own-2 ' | tail -1)" "$SELF"
own fb s-self send fa own-3 --waits "the fixture waits" --body "$TMP/body.md" >/dev/null
out="$(own fa s-self pickup own-3)"
says "RED: the receipt after pickup the same" "$out" "→ no receipt here: your last turn in \`fb\`"
says "…word for word" "$out" "$SELF"
rm -f "$SESS/s-self.json"
out="$(own fb s-other send fb own-4 --waits "the fixture waits" --body "$TMP/body.md")"
says "RED-guard: run by another session, one that closed is called closed" "$out" "was in a session of this machine that is no longer live"
says_not "…not this one" "$out" "this very session"

printf '\nintercom-for-session: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
