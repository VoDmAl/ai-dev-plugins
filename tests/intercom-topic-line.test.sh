#!/bin/bash
# intercom-topic-line.test.sh — a focused session's topic, where agents copy it from and
# hand it to (docs/tasks/wrap-focused-start):
#   - a topic copied with the session's name in front, as `topics` prints it, is read as
#     that topic; a topic that merely stands inside another text is not;
#   - the line that opens a focused session is written by the script: by `open-line` for a
#     session leaving for a clean one, by `send` for a deferred letter with a topic;
#   - end to end: the note left with the topic is counted by the start line of the session
#     that very line opens, an apostrophe and quotes in the topic included.
#
# No commit anywhere, nobody woken: sessions are files, tmux and vdx are stubs.
# Run: bash tests/intercom-topic-line.test.sh   (exit 0 = all pass)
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

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "did not mention: $3"$'\n'"      got: $2" ;; esac; }
says_not() {
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there"; return; }
  case "$2" in *"$3"*) bad "$1" "should not mention: $3"$'\n'"      got: $2" ;; *) ok "$1" ;; esac
}
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
command -v jq >/dev/null 2>&1 || { echo "intercom-topic-line: jq is required" >&2; exit 1; }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t topicline)"; TMP="$(cd "$TMP" && pwd -P)"
SOCK="$(mktemp -d /tmp/ictl.XXXXXX)"
PIDS=""
trap 'kill $PIDS 2>/dev/null; rm -rf "${TMP:?}" "${SOCK:?}"' EXIT
export HOME="$TMP/home" TMPDIR="$TMP/tmpdir" VDM_INTERCOM_ROOT="$TMP/store" CLAUDE_CONFIG_DIR="$TMP/cfg"
export VDM_INTERCOM_SYNC_CHECK=off   # nor this machine's Syncthing
SESS="$CLAUDE_CONFIG_DIR/sessions"; PROJ="$CLAUDE_CONFIG_DIR/projects"
mkdir -p "$HOME" "$TMPDIR" "$VDM_INTERCOM_ROOT/_registry" "$SESS" "$PROJ" "$TMP/bin" "$TMP/panes"
# Too old to start an intercom session, so nothing is started; any other call is written down.
printf '#!/bin/sh\n[ "$1" = --version ] && { echo "vdx 0.10.0"; exit 0; }\nfor a in "$@"; do printf "%%s\\n" "$a"; done > "%s"\n' "$TMP/vdx.args" > "$TMP/bin/vdx"
printf '#!/bin/sh\nprintf "mac-one\\n"\n' > "$TMP/bin/scutil"
cat > "$TMP/bin/tmux" <<'STUB'
#!/bin/bash
pane="" fmt=""
while [ $# -gt 0 ]; do
  case "$1" in -S) shift 2 ;; -t) pane="$2"; shift 2 ;; -*|display-message) shift ;; *) fmt="$1"; shift ;; esac
done
case "$fmt" in *vdx_topic*) f="$TL_PANES/${pane#%}"; [ -f "$f" ] && cat "$f" ;; esac
exit 0
STUB
chmod +x "$TMP/bin/vdx" "$TMP/bin/scutil" "$TMP/bin/tmux"
export TL_PANES="$TMP/panes" PATH="$TMP/bin:$PATH"
[ "$(command -v vdx)" = "$TMP/bin/vdx" ] || { echo "intercom-topic-line: the vdx stub is not first on PATH" >&2; exit 1; }
python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$SOCK/s"
printf 'The task itself: remove the debug page.\n' > "$TMP/body.md"
NOW="$(date +%s)"
settopic() { printf '%s\n' "$2" > "$TMP/panes/$1"; }

# sleeper <pane> — a live focused process in that pane, in SLEEPER.
sleeper() {
  env VDX_FOCUSED=1 "TMUX=$SOCK/t,1,0" "TMUX_PANE=%$1" python3 -c 'import time; time.sleep(900)' & SLEEPER=$!
  disown "$SLEEPER" 2>/dev/null || true; PIDS="$PIDS $SLEEPER"
  local i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    { [ -r "/proc/$SLEEPER/environ" ] || ps -wwE -p "$SLEEPER" -o command= 2>/dev/null | grep -q "TMUX_PANE=%$1"; } && break
    python3 -c 'import time; time.sleep(0.2)'
  done
}
sleeper 7; P7="$SLEEPER"
sleeper 8; P8="$SLEEPER"

for p in own far; do
  d="$TMP/$p"; [ "$p" = own ] || d="$TMP/the far's checkout"
  mkdir -p "$d"; git -C "$d" init -q; git -C "$d" remote add origin "git@example.com:acme/$p.git"
  ( cd "$d" && bash "$IC" register --name "$p" --describe "fixture $p" >/dev/null 2>&1 )
  mkdir -p "$VDM_INTERCOM_ROOT/$p/_done"
done
FAR="$TMP/the far's checkout"; FI="$VDM_INTERCOM_ROOT/far"; OI="$VDM_INTERCOM_ROOT/own"
# live <file> <pid> <name> — a session of `far`, idle an hour
live() { jq -n --argjson pid "$2" --arg id "s-$1" --arg n "$3" --arg d "$FAR" --arg k "$SOCK/s" --argjson u "$(( (NOW - 3600) * 1000 ))" \
  '{pid:$pid, sessionId:$id, cwd:$d, name:$n, status:"idle", messagingSocketPath:$k, startedAt:$u, statusUpdatedAt:$u}' > "$SESS/$1.json"; }
own() { ( cd "$TMP/own" && CLAUDE_CODE_SESSION_ID=s-own bash "$IC" "$@" 2>&1 ); }
far() { ( cd "$FAR" && CLAUDE_CODE_SESSION_ID=s-farw bash "$IC" "$@" 2>&1 ); }
topic_of() { sed -n 's/^topic: "\(.*\)"$/\1/p' "$1"; }
n=0
# sent <topic> [flags…] — a letter to `far` with it; the output in OUT, what was written in GOT.
sent() { n=$((n + 1)); local t="$1"; shift; OUT="$(own send far "l$n" --topic "$t" --body "$TMP/body.md" ${1+"$@"})"; GOT="$(topic_of "$FI/l$n.md")"; }

echo "== a topic copied with the session's name is that topic =="
A="Архив фото: список на 500, обновление"; B="почта"
settopic 7 "$A"; settopic 8 "$B"
live a "$P7" "Галерея 500 на NAS"; live b "$P8" "разбор ящика"
sent "Галерея 500 на NAS «${A}»" --waits 'the fixture waits'
eq "RED: name «topic» is written as the topic" "$GOT" "$A"
says "RED: …and said so" "$OUT" "written as «${A}»"
says "RED: …the focused session is the one woken" "$OUT" "→ wake one: Галерея 500 на NAS"
for v in "• Галерея 500 на NAS — «${A}»" "Галерея 500 на NAS — $A" "Галерея 500 на NAS: $A" "«${A}»"; do
  sent "$v"; eq "RED: $v" "$GOT" "$A"
done
sent "$A"
eq "the topic itself stays" "$GOT" "$A"
says_not "…with nothing said about it" "$OUT" "written as «"
own send far later --body "$TMP/body.md" >/dev/null
OUT="$(own topic far/later "Галерея 500 на NAS «${A}»")"
eq "RED: \`topic\` reads it the same" "$(topic_of "$FI/later.md")" "$A"
says "RED: …and says so" "$OUT" "written as «${A}»"
own send far past --body "$TMP/body.md" >/dev/null
own topic far/past --missed "Галерея 500 на NAS «${A}»" 'it was on it' >/dev/null
eq "RED: …and \`topic --missed\`" "$(topic_of "$FI/past.md")" "$A"

echo "== a topic that only stands inside another text is not =="
sent "почта Ivideon"
eq "a short live topic at the start of another" "$GOT" "почта Ivideon"
sent "разобрать: почта"
eq "…and at its end" "$GOT" "разобрать: почта"
sent "разбор ящикапочта"
eq "a name run into the topic is no name before it" "$GOT" "разбор ящикапочта"
sent "Правила раздела «почта» на сайте"
eq "a live topic quoted in a topic of its own" "$GOT" "Правила раздела «почта» на сайте"
says "RED: …with the call that names it" "$OUT" "intercom topic far/l$n 'почта'"
sent "Галерея 500 на NAS «${A}», разбор ящика «почта»"
eq "two live topics in one value: none is guessed" "$GOT" "Галерея 500 на NAS «${A}», разбор ящика «почта»"
says "RED: …both are named" "$OUT" "'$A'"
says "RED: …" "$OUT" "'почта'"
live a "$P7" "X"; live b "$P8" "X Y"; settopic 7 "Y: z"; settopic 8 "z"
sent "X Y: z"
eq "one value two sessions' lines answer to: none is guessed" "$GOT" "X Y: z"
settopic 8 "X «Y: z»"
sent "X «Y: z»"
eq "a live topic that reads like a line is that topic" "$GOT" "X «Y: z»"
sent "совсем другое"
eq "a topic nobody is on stays as written" "$GOT" "совсем другое"

echo "== a session on the other machine =="
rm -f "${SESS:?}/a.json" "${SESS:?}/b.json"
ts="$(date -u +%Y-%m-%dT%H:%M:%S).000Z"
FP="$PROJ/$(printf '%s' "$FAR" | LC_ALL=C sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$FP"
{ jq -c -n --arg ts "$ts" --arg cwd "$FAR" --arg out "[intercom] 🪪 You are \`far\` on \`mac-two\`. 🔇 Focused session on «${A}»: mail is not shown here" \
    '{type:"attachment", timestamp:$ts, cwd:$cwd, sessionId:"s-away", attachment:{type:"hook_success", hookName:"SessionStart:startup", hookEvent:"SessionStart", stdout:$out}}'
  jq -c -n --arg ts "$ts" --arg cwd "$FAR" --arg c "vdx ai: the topic of this focused session is «${A}»" \
    '{type:"attachment", timestamp:$ts, cwd:$cwd, sessionId:"s-away", attachment:{type:"hook_additional_context", hookEvent:"UserPromptSubmit", content:[$c]}}'
} > "$FP/s-away.jsonl"
out="$(own topics far)"
says "(control) topics names it" "$out" "on \`mac-two\`"
sent "$A"
says "(control) its topic is seen from here" "$OUT" "of a focused session of \`far\` on \`mac-two\`"
sent "$(printf '%s\n' "$out" | grep 'mac-two')"
eq "RED: its line copied whole is its topic" "$GOT" "$A"
sent "«${A}»"
eq "RED: …and the topic in its quotes" "$GOT" "$A"
sent "заметка про «${A}»"
eq "…quoted in another text it is not" "$GOT" "заметка про «${A}»"
rm -f "${FP:?}/s-away.jsonl"

echo "== topics prints what to copy apart from the name =="
Q="it's a \"draft\" of the plan"
settopic 7 "$Q"; live a "$P7" "Галерея"
out="$(own topics far)"
line="$(printf '%s\n' "$out" | grep -E '^ +--topic ')"
eq "RED: one line to copy" "$(printf '%s\n' "$line" | grep -c .)" 1
says_not "RED: …without the name" "$line" "Галерея"
eval "set -- $line"
eq "RED: …which the shell reads as the topic, quotes and all" "${2:-}" "$Q"
sent "${2:-x}"
says "…and it goes to that session" "$OUT" "is that session's alone"

echo "== the line that opens a session on the letter's topic =="
rm -f "${SESS:?}/a.json"
T="убрать отладочную страницу"
hands() { printf '%s\n' "$1" | grep -E '^ +vdx ai .*--focused'; }
sent "$T"
eq "RED: a deferred letter with a topic: one line" "$(hands "$OUT" | grep -c .)" 1
rm -f "$TMP/vdx.args"; eval "$(hands "$OUT")"
eq "RED: …it opens the recipient's checkout on that topic, and carries nothing else" "$(paste -sd'|' "$TMP/vdx.args" 2>/dev/null)" "ai|$FAR|--focused|$T"
says "RED: …only where the user is to open one" "$OUT" "not otherwise"
NOVDX="$TMP/bin:/usr/bin:/bin:$(dirname "$(command -v jq)")"
mv "$TMP/bin/vdx" "$TMP/bin/vdx.off"
eq "(control) that PATH has no vdx" "$(PATH="$NOVDX" bash -c 'command -v vdx')" ""
OUT="$(PATH="$NOVDX" own send far novdx --topic "$T" --body "$TMP/body.md")"
mv "$TMP/bin/vdx.off" "$TMP/bin/vdx"
eq "RED: no vdx on the agent's PATH: the same line, it is for the user's shell" "$(hands "$OUT" | grep -c .)" 1
own send far plain --body "$TMP/body.md" >/dev/null; OUT="$(own topic far/plain "$T")"
eq "RED: named afterwards by the sender: the same line" "$(hands "$OUT" | grep -c .)" 1
OUT="$(own send far notopic --body "$TMP/body.md")"
eq "no topic: no line" "$(hands "$OUT")" ""
sent "$T" --waits 'the fixture waits'
eq "waited on: no line" "$(hands "$OUT")" ""
sent "$T" --at 2999-01-01T00:00Z
eq "a letter for a time: no line" "$(hands "$OUT")" ""
OUT="$(own send own note --topic "$T" --body "$TMP/body.md")"
eq "a letter to one's own project: no line" "$(hands "$OUT")" ""
OUT="$(own topic own/note "$T, дальше")"
eq "…nor when its topic is named" "$(hands "$OUT")" ""
own send far handed --body "$TMP/body.md" >/dev/null; OUT="$(far topic handed "$T")"
eq "the recipient naming the topic is no sender: no line" "$(hands "$OUT")" ""
settopic 7 "$T"; live a "$P7" "Галерея"
sent "$T"
eq "a live session on the topic: no line" "$(hands "$OUT")" ""
says "…the letter is that session's" "$OUT" "is that session's alone"
rm -f "${SESS:?}/a.json"

echo "== leaving for a focused session: one topic, one line, and the note is there =="
topic_in="  $Q:   кристалл  \`x\`, \$HOME "
topic="$Q: кристалл \`x\`, \$HOME"
rm -f "${OI:?}"/*.md
own send own resume --title 'Продолжить' --topic "$topic_in" --body "$TMP/body.md" >/dev/null
line="$(own open-line "$topic_in")"; rc=$?
eq "RED: open-line prints the line alone" "$rc $(printf '%s\n' "$line" | grep -c .)" "0 1"
rm -f "$TMP/vdx.args"; case "$line" in "vdx ai "*) eval "$line" ;; esac
eq "RED: …which a shell reads whole: this checkout, the topic, no more" "$(paste -sd'|' "$TMP/vdx.args" 2>/dev/null)" "ai|$TMP/own|--focused|$topic"
eq "RED: the note's topic is the argument, byte for byte" "$(topic_of "$OI/resume.md")" "$(sed -n 4p "$TMP/vdx.args" 2>/dev/null)"
start() { ( cd "$TMP/own" && printf '{"session_id":"s-new","source":"startup"}' \
  | VDX_FOCUSED=1 TMUX="$SOCK/t,1,0" TMUX_PANE=%7 CLAUDE_CODE_SESSION_ID=s-new bash "$HOOK" 2>&1 ); }
settopic 7 "$(sed -n 4p "$TMP/vdx.args" 2>/dev/null)"
says "RED: the session that line opens counts the note at its start" "$(start)" "📬 1 on this topic in the inbox"
settopic 7 "другое"
says_not "…one on another topic does not" "$(start)" "on this topic in the inbox"
own send own older --body "$TMP/body.md" >/dev/null; own topic own/older "$topic_in" >/dev/null
settopic 7 "$topic"
says "a note left earlier without a topic is given one, and is counted too" "$(start)" "📬 2 on this topic in the inbox"
out="$(own open-line '  ')"; rc=$?
eq "RED: an empty topic is refused" "$rc" 2
out="$(own open-line one two)"; rc=$?
eq "RED: …and an unquoted one" "$rc" 2

printf '\nintercom-topic-line: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
