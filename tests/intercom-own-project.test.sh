#!/bin/bash
# intercom-own-project.test.sh — a letter one session of a project writes to another
# session of the same project (docs/tasks/intercom-reply-own-project-session): it names
# its author, the answer goes back to that session, and an HQ session does not pass it
# over as a note the project left itself.
#
# The other half is what must NOT change: a note for the next session, an HQ session's
# note, a letter for a time and an intercom session's letter keep their fields, are seen
# by the same sessions, and refuse a reply.
#
# No commit anywhere, nobody woken: sessions are files, tmux and vdx are stubs.
# Run: bash tests/intercom-own-project.test.sh   (exit 0 = all pass)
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
IC="$SCRIPTS/intercom.sh"; HOOK="$SCRIPTS/intercom-identity-check.sh"
REM="$SCRIPTS/intercom-reminder.sh"; MID="$SCRIPTS/intercom-midturn.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "did not mention: $3"$'\n'"      got: $2" ;; esac; }
says_not() {
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there; assert silence instead"; return; }
  case "$2" in *"$3"*) bad "$1" "should not mention: $3"$'\n'"      got: $2" ;; *) ok "$1" ;; esac
}
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
command -v jq >/dev/null 2>&1 || { echo "intercom-own-project: jq is required" >&2; exit 1; }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t ownproj)"; TMP="$(cd "$TMP" && pwd -P)"
SOCK="$(mktemp -d /tmp/icop.XXXXXX)"
PIDS=""
trap 'kill $PIDS 2>/dev/null; rm -rf "${TMP:?}" "${SOCK:?}"' EXIT
export HOME="$TMP/home" TMPDIR="$TMP/tmpdir" VDM_INTERCOM_ROOT="$TMP/store" CLAUDE_CONFIG_DIR="$TMP/cfg"
export VDM_INTERCOM_SYNC_CHECK=off   # nor this machine's Syncthing
SESS="$CLAUDE_CONFIG_DIR/sessions"; PROJ="$CLAUDE_CONFIG_DIR/projects"
mkdir -p "$HOME" "$TMPDIR" "$VDM_INTERCOM_ROOT/_registry" "$SESS" "$PROJ/p" "$TMP/bin" "$TMP/panes"
# A vdx too old to start an intercom session: nothing here starts one.
printf '#!/bin/sh\necho "vdx 0.10.0"\n' > "$TMP/bin/vdx"
printf '#!/bin/sh\nprintf "mac-one\\n"\n' > "$TMP/bin/scutil"
cat > "$TMP/bin/tmux" <<'STUB'
#!/bin/bash
pane="" fmt=""
while [ $# -gt 0 ]; do
  case "$1" in -S) shift 2 ;; -t) pane="$2"; shift 2 ;; -*|display-message) shift ;; *) fmt="$1"; shift ;; esac
done
f="$OWN_PANES/${pane#%}"
case "$fmt" in *vdx_stays*) f="$f.stays" ;; *vdx_by*) f="$f.by" ;; esac
[ -f "$f" ] && cat "$f"
exit 0
STUB
chmod +x "$TMP/bin/vdx" "$TMP/bin/scutil" "$TMP/bin/tmux"
export OWN_PANES="$TMP/panes" PATH="$TMP/bin:$PATH"
python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$SOCK/s"
printf 'the work\n' > "$TMP/body.md"
NOW="$(date +%s)"
TOPIC="разбор очереди"; printf '%s\n' "$TOPIC" > "$TMP/panes/7"; printf 'agent\n' > "$TMP/panes/7.by"
printf '1\n' > "$TMP/panes/9.stays"

# sleeper [VAR=1]… — a live process with that environment, in SLEEPER.
sleeper() {
  env "$@" python3 -c 'import time; time.sleep(900)' & SLEEPER=$!
  disown "$SLEEPER" 2>/dev/null || true; PIDS="$PIDS $SLEEPER"
  local i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    { [ -r "/proc/$SLEEPER/environ" ] || ps -wwE -p "$SLEEPER" -o command= 2>/dev/null | grep -q 'time.sleep'; } && break
    python3 -c 'import time; time.sleep(0.2)'
  done
}
sleeper VDX_HQ=1; P_HQ="$SLEEPER"
sleeper VDX_FOCUSED=1 "TMUX=$SOCK/t,1,0" TMUX_PANE=%7; P_F="$SLEEPER"
sleeper; P_W="$SLEEPER"

for p in own far; do
  mkdir -p "$TMP/$p"; git -C "$TMP/$p" init -q; git -C "$TMP/$p" remote add origin "git@example.com:acme/$p.git"
  ( cd "$TMP/$p" && bash "$IC" register --name "$p" --describe "fixture $p" >/dev/null 2>&1 )
  mkdir -p "$VDM_INTERCOM_ROOT/$p/_done"
done
IN="$VDM_INTERCOM_ROOT/own"
empty() { rm -f "${IN:?}"/*.md; }

# live <id> <pid> — that session, open since an hour before now, idle an hour
live() { jq -n --argjson pid "$2" --arg id "$1" --arg d "$TMP/own" --arg k "$SOCK/s" --argjson u "$(( (NOW - 3600) * 1000 ))" \
  '{pid:$pid, sessionId:$id, cwd:$d, name:$id, status:"idle", messagingSocketPath:$k, startedAt:$u, statusUpdatedAt:$u}' > "$SESS/$1.json"; }
gone() { rm -f "${SESS:?}/$1.json"; }
# <who> <cmd…> — a command as that session of `own`: hq, its successor, focused, plain
hq()  { ( cd "$TMP/own" && VDX_HQ=1 CLAUDE_CODE_SESSION_ID=s-hq bash "$IC" "$@" 2>&1 ); }
hq2() { ( cd "$TMP/own" && VDX_HQ=1 CLAUDE_CODE_SESSION_ID=s-hq2 bash "$IC" "$@" 2>&1 ); }
foc() { ( cd "$TMP/own" && VDX_FOCUSED=1 TMUX="$SOCK/t,1,0" TMUX_PANE=%7 CLAUDE_CODE_SESSION_ID=s-f bash "$IC" "$@" 2>&1 ); }
w1()  { ( cd "$TMP/own" && CLAUDE_CODE_SESSION_ID=s-w1 bash "$IC" "$@" 2>&1 ); }
w2()  { ( cd "$TMP/own" && CLAUDE_CODE_SESSION_ID=s-w2 bash "$IC" "$@" 2>&1 ); }
mail(){ ( cd "$TMP/own" && VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=s-m bash "$IC" "$@" 2>&1 ); }
hook() { local h="$1" s="$2"; shift 2; ( cd "$TMP/own" && printf '{"session_id":"%s","source":"startup"}' "$s" | env ${1+"$@"} CLAUDE_CODE_SESSION_ID="$s" bash "$h" 2>&1 ); }
waits_hq() { local n; n="$(hook "$HOOK" "$1" VDX_HQ=1 | sed -n 's/.* \([0-9][0-9]*\) wait now.*/\1/p')"; printf '%s' "${n:-0}"; }
field() { grep "^$2:" "$1" 2>/dev/null; }
# entry <check output> <slug> — what check says of that one letter
entry() { printf '%s\n' "$1" | awk -v f="/$2.md" 'index($0, "  • ") == 1 { if (hit) exit; buf = "" } { buf = buf $0 "\n" } index($0, f) { hit = 1 } END { if (hit) printf "%s", buf }'; }
D=(--done "готово" --ball "nobody — closed")

echo "== the HQ session writes to a focused session of its project =="
live s-hq "$P_HQ"; live s-f "$P_F"
hook "$REM" s-hq VDX_HQ=1 >/dev/null
out="$(hq send own brief --title "Бриф" --topic "$TOPIC" --body "$TMP/body.md")"
eq "RED: the letter names the session that wrote it" "$(field "$IN/brief.md" from-session)" "from-session: s-hq"
eq "RED: …and is not one for the next HQ session" "$(field "$IN/brief.md" session)" ""
says "the focused session is the one woken" "$out" "→ wake one: s-f"
eq "it is not work of the HQ session that wrote it" "$(waits_hq s-hq)" 0
eq "…and no arrival there" "$(hook "$REM" s-hq VDX_HQ=1)" ""
says_not "RED: …check there does not call it a note" "$(entry "$(hq check)" brief)" "a note"
says "…but the focused session's" "$(entry "$(hq check)" brief)" "leave it to that session"
says "check in the focused session: its own" "$(entry "$(foc check)" brief)" "yours"
foc take brief >/dev/null
out="$(foc reply brief "${D[@]}")"; rc=$?
eq "RED: reply is not refused" "$rc" 0
eq "RED: the outcome goes to the HQ session" "$(field "$IN/brief-outcome.md" for-session)" "for-session: s-hq"
eq "RED: …names its own author" "$(field "$IN/brief-outcome.md" from-session)" "from-session: s-f"
eq "RED: …continues the brief" "$(field "$IN/brief-outcome.md" reply-to)" "reply-to: own/brief"
[ -f "$IN/_done/brief.md" ] && ok "RED: …and the brief is archived" || bad "RED: …and the brief is archived"
says "RED: …the HQ session is the one woken" "$out" "→ wake one: s-hq"
eq "RED: the HQ session's start line counts it" "$(waits_hq s-hq)" 1
says "RED: the arrival line names it" "$(hook "$REM" s-hq VDX_HQ=1)" "brief-outcome"
out="$(entry "$(hq check)" brief-outcome)"
says "RED: check calls it its own" "$out" "the answer to a letter of this session — yours"
says_not "RED: …not a note to leave" "$out" "leave it untaken"
midturn() { printf '{"session_id":"s-f","hook_event_name":"PostToolBatch"}' \
  | ( cd "$TMP/own" && VDX_FOCUSED=1 TMUX="$SOCK/t,1,0" TMUX_PANE=%7 bash "$MID" 2>&1 ); }
hq send own again --topic "$TOPIC" --body "$TMP/body.md" >/dev/null
foc take again >/dev/null; foc send own again-word --reply-to own/again --body "$TMP/body.md" >/dev/null
eq "RED-guard: the hook of a running turn does not hand the author its own answer" "$(midturn)" ""
hq send own again-more --reply-to own/again --body "$TMP/body.md" >/dev/null
rm -f "${TMPDIR:?}/vdm-intercom-midturn-$UID/s-f"
says "control: …a letter of the other session it does" "$(midturn)" "again-more"
out="$(w2 take brief-outcome)"; rc=$?
eq "RED: another session may not take it" "$rc:${out##*is that session}" "1:'s. Past it only on the owner's word: intercom take brief-outcome --force"
out="$(foc reply brief-outcome "${D[@]}" --force)"; rc=$?
eq "RED: replying to one's own letter is refused" "$rc" 1
says "RED: …as a note is" "$out" "is a note from yourself"
hq take brief-outcome >/dev/null
hq reply brief-outcome --done "принято" --ball "nobody — closed" >/dev/null
eq "RED: and the HQ session answers back to the focused one" "$(field "$IN/brief-outcome-outcome.md" for-session)" "for-session: s-f"
empty

echo "== a question and a step go the same way =="
hq send own b-ask --topic "$TOPIC" --body "$TMP/body.md" >/dev/null
foc ask b-ask --question "Да или нет?" >/dev/null; rc=$?
eq "RED: ask is not refused" "$rc" 0
eq "RED: …the question goes to the HQ session" "$(field "$IN/b-ask-ask.md" for-session)" "for-session: s-hq"
says "RED: …which puts it to the user" "$(entry "$(hq check)" b-ask-ask)" "a question for the user"
hq send own b-step --topic "$TOPIC" --body "$TMP/body.md" >/dev/null
foc step b-step --do "войти в систему" >/dev/null; rc=$?
eq "RED: step is not refused" "$rc" 0
eq "RED: …and goes to the HQ session" "$(field "$IN/b-step-step.md" for-session)" "for-session: s-hq"
empty

echo "== the topic named afterwards, as send offers =="
says "send offers it" "$(hq send own late --body "$TMP/body.md")" "intercom topic own/late"
hq topic own/late "$TOPIC" >/dev/null
eq "RED: the author is written then" "$(field "$IN/late.md" from-session)" "from-session: s-hq"
eq "RED: …and the HQ mark goes" "$(field "$IN/late.md" session)" ""
foc take late >/dev/null; foc reply late "${D[@]}" >/dev/null
eq "RED: …so its answer comes back" "$(field "$IN/late-outcome.md" for-session)" "for-session: s-hq"
hq send own late2 --body "$TMP/body.md" >/dev/null
w2 topic own/late2 "$TOPIC" >/dev/null
eq "RED-guard: another session naming the topic is not its author" "$(field "$IN/late2.md" from-session)" ""
empty

echo "== two ordinary sessions =="
live s-w1 "$P_W"; gone s-hq
w2 send own pair --for-session s-w1 --body "$TMP/body.md" >/dev/null
eq "RED: a letter to one session by its id names its author" "$(field "$IN/pair.md" from-session)" "from-session: s-w2"
w1 reply pair "${D[@]}" >/dev/null
eq "RED: the answer goes back" "$(field "$IN/pair-outcome.md" for-session)" "for-session: s-w2"
w2 reply pair-outcome "${D[@]}" >/dev/null
eq "RED: …the second round as well" "$(field "$IN/pair-outcome-outcome.md" for-session)" "for-session: s-w1"
live s-hq "$P_HQ"
says "RED: …and its start line names an answer to it" "$(hook "$HOOK" s-w1)" "1 answer(s) to this session's letters"
gone s-hq
w2 send own first --for-session s-w1 --body "$TMP/body.md" >/dev/null
w2 send own more --reply-to own/first --body "$TMP/body.md" >/dev/null
eq "RED: continuing one's own letter goes to the session that one was for" "$(field "$IN/more.md" for-session)" "for-session: s-w1"
w1 send own back --reply-to own/first --body "$TMP/body.md" >/dev/null
eq "RED: send --reply-to on it is an answer too" "$(field "$IN/back.md" for-session)" "for-session: s-w2"
sed 's/^for-session: .*/for-session: s-w2/' "$IN/first.md" > "$TMP/first" && cp "$TMP/first" "$IN/first.md"
w2 send own selfish --reply-to own/first --body "$TMP/body.md" >/dev/null
[ -f "$IN/selfish.md" ] && ok "the canary: that letter went" || bad "the canary: that letter went"
eq "RED-guard: never a letter to the very session that writes it" "$(field "$IN/selfish.md" for-session)" ""
( cd "$TMP/own" && bash "$IC" send own script-1 --for-session s-w1 --body "$TMP/body.md" >/dev/null 2>&1
  bash "$IC" send own script-2 --reply-to own/script-1 --body "$TMP/body.md" >/dev/null 2>&1
  VDX_HQ=1 bash "$IC" send own script-3 --for-session s-w1 --body "$TMP/body.md" >/dev/null 2>&1 )
eq "RED: a script with no session continues its own the same" "$(field "$IN/script-2.md" for-session)" "for-session: s-w1"
eq "…and names no author" "$(field "$IN/script-2.md" from-session)" ""
eq "RED: …nor is it one for the next HQ session, called from this one" "$(field "$IN/script-3.md" session)" ""
empty

echo "== a script of the project writes to its HQ session by id =="
live s-hq "$P_HQ"; hook "$REM" s-hq VDX_HQ=1 >/dev/null
( cd "$TMP/own" && bash "$IC" send own went-out --for-session s-hq --body "$TMP/body.md" >/dev/null 2>&1 )
eq "it names no author" "$(field "$IN/went-out.md" from-session)" ""
eq "RED: the HQ session counts it all the same" "$(waits_hq s-hq)" 1
says "RED: …hears of it" "$(hook "$REM" s-hq VDX_HQ=1)" "went-out"
says "RED: …check calls it its own" "$(entry "$(hq check)" went-out)" "for this session — yours"
empty

echo "== the author is gone: who takes the answer =="
hq send own orphan --topic "$TOPIC" --body "$TMP/body.md" >/dev/null
gone s-hq; live s-hq2 "$P_HQ"
foc take orphan >/dev/null
hook "$REM" s-hq2 VDX_HQ=1 >/dev/null
out="$(foc reply orphan "${D[@]}")"
eq "RED: the answer still names it" "$(field "$IN/orphan-outcome.md" for-session)" "for-session: s-hq"
says "RED: the live HQ session is woken for it" "$out" "→ wake one: s-hq2"
eq "RED: the next HQ session counts it" "$(waits_hq s-hq2)" 1
says "RED: …hears of it" "$(hook "$REM" s-hq2 VDX_HQ=1)" "orphan-outcome"
says "RED: …may take it" "$(entry "$(hq2 check)" orphan-outcome)" "take before work"
hq2 take orphan-outcome >/dev/null; rc=$?
eq "RED: …and does" "$rc" 0
empty; gone s-hq2; gone s-w1
foc send own orphan-2 --for-session s-hq --body "$TMP/body.md" >/dev/null
eq "the intercom session leaves it to the project's own" "$(mail open-set)" ""
says "with no HQ session an ordinary one counts it" "$(hook "$HOOK" s-w1)" "1 pending message(s)"
says "…and may take it" "$(entry "$(w1 check)" orphan-2)" "take before work"
empty

echo "== the focused session has not opened yet =="
gone s-f; live s-w1 "$P_W"
says_not "RED: no other session is woken for it: it would take the letter" "$(w2 send own early-1 --topic "$TOPIC" --body "$TMP/body.md")" "→ wake one"
w2 send own early-2 --body "$TMP/body.md" >/dev/null
out="$(w2 topic own/early-2 "$TOPIC")"
says_not "RED: …nor with the topic named afterwards" "$out" "→ wake one"
says "RED: …send says whom it waits for" "$out" "the letter waits for one"
says "control: a note does wake it, as before" "$(w2 send own early-3 --body "$TMP/body.md")" "→ wake one: s-w1"
says "RED-guard: another project's session still is" \
  "$( cd "$TMP/far" && CLAUDE_CODE_SESSION_ID=s-far bash "$IC" send own early-4 --topic "$TOPIC" --waits "ждём" --body "$TMP/body.md" 2>&1 )" "→ wake one: s-w1"
rm -f "${IN:?}/early-1.md" "${IN:?}/early-2.md" "${IN:?}/early-3.md" "${IN:?}/early-4.md"
gone s-w1; live s-hq "$P_HQ"
hq send own early --topic "$TOPIC" --body "$TMP/body.md" >/dev/null
eq "the author's own start line leaves it" "$(waits_hq s-hq)" 0
eq "…and its arrival line" "$(hook "$REM" s-hq VDX_HQ=1)" ""
out="$(entry "$(hq check)" early)"
says "RED: check there: its own letter, not work" "$out" "this session wrote it"
says_not "…no take offered" "$out" "/vdm:intercom take early"
says "RED: another HQ session leaves it while the author is there" "$(entry "$(hq2 check)" early)" "is still there"
eq "…and does not count it" "$(waits_hq s-hq2)" 0
gone s-hq
eq "RED: author and addressee both gone: the next HQ session has it" "$(waits_hq s-hq2)" 1
says "RED: …to take" "$(entry "$(hq2 check)" early)" "/vdm:intercom take early"
empty

echo "== control: what is a note stays one =="
live s-hq "$P_HQ"; live s-f "$P_F"
keys() { awk '/^---$/ { if (n++) exit; next } { sub(/:.*/, ""); printf "%s ", $0 }' "$1"; }
w1 send own n-wrap --body "$TMP/body.md" >/dev/null
base="$(keys "$IN/n-wrap.md")"
eq "a note from an ordinary session: no field added" "$base" "intercom from from_agent to to_input created slug status "
hq send own n-hq --body "$TMP/body.md" >/dev/null
eq "…from an HQ session: its mark alone" "$(keys "$IN/n-hq.md")" "${base%status }session status "
eq "…for the next one" "$(field "$IN/n-hq.md" session)" "session: hq"
at="$(date -u -r $((NOW + 86400)) +%Y-%m-%dT%H:%MZ 2>/dev/null || date -u -d "@$((NOW + 86400))" +%Y-%m-%dT%H:%MZ)"
w1 send own n-at --at "$at" --body "$TMP/body.md" >/dev/null
eq "…a letter for a time: its time alone" "$(keys "$IN/n-at.md")" "${base%status }wake-at status "
hq send own n-at-t --at "$at" --topic "$TOPIC" --body "$TMP/body.md" >/dev/null
eq "…one with a topic too: its author will not be there" "$(field "$IN/n-at-t.md" from-session):$(field "$IN/n-at-t.md" session)" ":session: hq"
mail send own n-mail --topic "$TOPIC" --body "$TMP/body.md" >/dev/null
eq "…an intercom session's" "$(field "$IN/n-mail.md" from-session):$(field "$IN/n-mail.md" session)" ":session: mail"
( cd "$TMP/own" && VDX_INTERCOM=1 TMUX="$SOCK/t,1,0" TMUX_PANE=%9 CLAUDE_CODE_SESSION_ID=s-st bash "$IC" send own n-stays --topic "$TOPIC" --body "$TMP/body.md" >/dev/null 2>&1 )
eq "RED: one the user sits at names itself, as to other projects" "$(field "$IN/n-stays.md" from-session):$(field "$IN/n-stays.md" session)" "from-session: s-st:session: mail"
rm -f "${IN:?}/n-stays.md"
# refuses <what> <who> <slug> — nobody behind it: reply has no one to answer, ask and step
# go the way to the owner's list (exit 3, intercom-own-note-step)
refuses() {
  local c a out rc want
  for c in reply ask step; do
    case "$c" in reply) a=("${D[@]}") ;; ask) a=(--question "x?") ;; step) a=(--do "x") ;; esac
    out="$("$2" "$c" "$3" "${a[@]}" --force)"; rc=$?
    case "$out" in *"is a note from yourself"*) out=note ;; esac
    want=3; [ "$c" != reply ] || want=1
    eq "$1: $c refused" "$rc:$out" "$want:note"
  done
}
gone s-hq
for n in n-wrap n-hq n-at n-mail; do refuses "$n" w2 "$n"; done
live s-hq "$P_HQ"
# With an HQ session of the project live, the user sits there: a note is this project's
# own matter (intercom-ask-route-and-withdraw, DL #9).
w2 ask n-wrap --question "x?" >/dev/null
eq "RED: a question on a note goes to the live HQ session" "$?:$(field "$IN/n-wrap-ask.md" for-session)" "0:for-session: s-hq"
rm -f "${IN:?}/n-wrap-ask.md"; w2 release n-wrap >/dev/null
hq send own mine --topic "$TOPIC" --body "$TMP/body.md" >/dev/null
refuses "RED-guard: a letter of this very session" hq mine
rm -f "${IN:?}/mine.md" "${IN:?}/n-at-t.md" "${IN:?}/n-mail.md"
says "an HQ session leaves the ordinary note" "$(entry "$(hq2 check)" n-wrap)" "a note this project left for its next working session"
says "…and has the HQ one" "$(entry "$(hq2 check)" n-hq)" "yours"
eq "…counting that one alone" "$(waits_hq s-hq2)" 1

echo "== control: letters between projects =="
F="$VDM_INTERCOM_ROOT/far"
w1 send far x-1 --topic "$TOPIC" --body "$TMP/body.md" >/dev/null
eq "the author, as before" "$(field "$F/x-1.md" from-session)" "from-session: s-w1"
( cd "$TMP/far" && VDX_HQ=1 CLAUDE_CODE_SESSION_ID=s-far bash "$IC" reply x-1 "${D[@]}" >/dev/null 2>&1 )
eq "…the answer to it" "$(field "$IN/x-1-outcome.md" for-session)" "for-session: s-w1"
( cd "$TMP/far" && CLAUDE_CODE_SESSION_ID=s-hq bash "$IC" send own x-2 --topic "нет такой" --body "$TMP/body.md" >/dev/null 2>&1 )
eq "…and another agent's letter is work, its author live or not" "$(waits_hq s-hq2)" 3

printf '\nintercom-own-project: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
