#!/bin/bash
# intercom-ask-route.test.sh — a question or a step for the user does not go to a session
# nobody sits at (docs/tasks/intercom-ask-route-and-withdraw, DL #2, Sidetrack #5), and on
# a letter nobody's work waits on it goes to this project's own HQ session (DL #9 there).
# What closes a question is in intercom-question-closed.test.sh.
#
# hop-w receives the briefs, hop-s writes them from sessions of three kinds: one an agent
# started, one the owner started, one outside tmux. hop-hq keeps the user's list; the
# access layer is hop-acc, whose `bin/echelon hq` answers from $TMP/hq.
#
# Run: bash tests/intercom-ask-route.test.sh   (exit 0 = all pass)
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
IC="$SCRIPTS/intercom.sh"; REM="$SCRIPTS/intercom-reminder.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "did not mention: $3"$'\n'"      got: $2" ;; esac; }
says_not() {
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there; assert silence instead"; return; }
  case "$2" in *"$3"*) bad "$1" "should not mention: $3"$'\n'"      got: $2" ;; *) ok "$1" ;; esac
}
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
command -v jq >/dev/null 2>&1 || { echo "intercom-ask-route: jq is required" >&2; exit 1; }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t askroute)"; TMP="$(cd "$TMP" && pwd -P)"
PIDS=()
SOCK="$(mktemp -d /tmp/ic-route.XXXXXX)"   # a socket's path is at most 104 bytes
trap 'kill ${PIDS[@]+"${PIDS[@]}"} 2>/dev/null; rm -rf "${TMP:?}" "${SOCK:?}"' EXIT
python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$SOCK/s"
export HOME="$TMP/home" TMPDIR="$TMP/tmpdir" VDM_INTERCOM_ROOT="$TMP/store" CLAUDE_CONFIG_DIR="$TMP/cfg"
export VDM_INTERCOM_SYNC_CHECK=off   # nor this machine's Syncthing
PROJ="$CLAUDE_CONFIG_DIR/projects/p"; SESS="$CLAUDE_CONFIG_DIR/sessions"
mkdir -p "$HOME" "$TMPDIR" "$VDM_INTERCOM_ROOT/_registry" "$PROJ" "$SESS" "$TMP/bin" "$TMP/panes"
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/vdx"
# tmux answers @vdx_by and @vdx_stays from a file per pane; the machine's server is never asked.
cat > "$TMP/bin/tmux" <<STUB
#!/bin/bash
sock="" pane="" fmt=""
while [ \$# -gt 0 ]; do
  case "\$1" in -S) sock="\$2"; shift 2 ;; -t) pane="\$2"; shift 2 ;; -*|display-message) shift ;; *) fmt="\$1"; shift ;; esac
done
[ "\$sock" = "$TMP/sock" ] || exit 1
f="$TMP/panes/\${pane#%}"
case "\$fmt" in *vdx_stays*) f="\$f.stays" ;; *vdx_by*) f="\$f.by" ;; esac
[ -f "\$f" ] && cat "\$f"
exit 0
STUB
chmod +x "$TMP/bin/vdx" "$TMP/bin/tmux"
export PATH="$TMP/bin:$PATH"
[ "$(command -v tmux)" = "$TMP/bin/tmux" ] || { echo "intercom-ask-route: the tmux stub is not first on PATH" >&2; exit 1; }
# joined <pane> yes|no — the owner has joined that session (@vdx_stays), or not.
joined() { if [ "$2" = yes ]; then echo 1 > "$TMP/panes/$1.stays"; else : > "$TMP/panes/$1.stays"; fi; }

W="$TMP/hop-w"
mk() { mkdir -p "$1"; git -C "$1" init -q; git -C "$1" remote add origin "git@example.com:acme/$2.git"
       ( cd "$1" && bash "$IC" register --name "$2" --describe "fixture $2" "${@:3}" >/dev/null 2>&1 ); }
mk "$W" hop-w; mk "$TMP/hop-s" hop-s; mk "$TMP/hop-hq" hop-hq
mk "$TMP/hop-acc" hop-acc --role access-layer
mkdir -p "$TMP/hop-acc/bin"
printf '#!/bin/sh\n[ "$1" = hq ] && [ "$3" = --obligations ] && [ -d "$2" ] && cat "%s"\n' "$TMP/hq" > "$TMP/hop-acc/bin/echelon"
chmod +x "$TMP/hop-acc/bin/echelon"
echo hop-hq > "$TMP/hq"
IN="$VDM_INTERCOM_ROOT/hop-w"; SI="$VDM_INTERCOM_ROOT/hop-s"; HI="$VDM_INTERCOM_ROOT/hop-hq"
mkdir -p "$IN" "$SI" "$HI"

# live <sessionId> <pane|-> [<checkout> [<mode variable>]] — a live process standing for
# that session, of hop-s unless said otherwise.
live() {
  local pid
  if [ "$2" = - ]; then env "${4:-X=1}" python3 -c 'import time; time.sleep(1800)' &
  else env "${4:-X=1}" TMUX="$TMP/sock,1,0" TMUX_PANE="%$2" python3 -c 'import time; time.sleep(1800)' & fi
  pid=$!; disown "$pid" 2>/dev/null || true; PIDS+=("$pid"); LIVE_PID="$pid"
  jq -n --arg s "$1" --arg c "${3:-$TMP/hop-s}" --argjson p "$pid" --arg k "${3:+$SOCK/s}" \
    '{pid: $p, sessionId: $s, name: $s, cwd: $c, status: "idle", messagingSocketPath: $k, startedAt: 1000, statusUpdatedAt: 1000}' > "$SESS/$1.json"
  [ "$2" = - ] && return 0
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    { [ -r "/proc/$pid/environ" ] || ps -wwE -p "$pid" -o command= 2>/dev/null | grep -q "TMUX_PANE=%$2"; } && return 0
    python3 -c 'import time; time.sleep(0.2)'
  done
}
live sid-step 1; live sid-owner 2; live sid-bare -
echo agent > "$TMP/panes/1.by"
NOW="$(date -u +%Y-%m-%dT%H:%M)"
start_line() {  # start_line <sessionId> <mark> — a transcript started on the other machine
  printf '{"hookEvent":"SessionStart","type":"hook_success","content":"[intercom] 🪪 You are `hop-s` on `m-other`%s. Focused"}\n' "$2" > "$PROJ/$1.jsonl"
}
typed() { printf '{"type":"user","turnOrigin":"human","timestamp":"%s:%s.000Z",%s"message":{"content":"%s"}}\n' "$NOW" "$2" "${4:-}" "$3" >> "$PROJ/$1.jsonl"; }
BY=', started by an agent (`@vdx_by` agent)'
start_line sid-far "$BY";       typed sid-far 01 "Бриф: сделай шаг"; typed sid-far 02 "сводка" '"isCompactSummary":true,'
start_line sid-far-owner "$BY"; typed sid-far-owner 01 "Бриф: сделай шаг"; typed sid-far-owner 02 "а почему так?"
start_line sid-far-cmd "$BY";   typed sid-far-cmd 01 "<command-name>/x</command-name>"; typed sid-far-cmd 02 "а почему так?"
start_line sid-far-term "";     typed sid-far-term 01 "привет"

brief() {  # brief <slug> <sessionId> [<sender>]
  printf -- '---\nintercom: v1\nfrom: %s\nto: hop-w\ncreated: 2026-10-04T09:00:00Z\nslug: %s\nfrom-session: %s\nstatus: pending\n---\n\n# Brief %s\n\nDo it.\n' \
    "${3:-hop-s}" "$1" "$2" "$1" > "$IN/$1.md"
}
mail() { ( cd "$W" && VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sid-m bash "$IC" "$@" 2>&1 ); }
# route <case> <sessionId> <0|3> — ask and step on a letter of that session, each checked:
# they share the route, and a repair of one alone is half a repair.
n=0
route() {
  local v want="$3" out rc s
  for v in ask step; do
    n=$((n+1)); s="r-$n"; brief "$s" "$2"
    if [ "$v" = ask ]; then out="$(mail ask "$s" --question "Какой вариант?")"; rc=$?
    else out="$(mail step "$s" --work "Блок")"; rc=$?; fi
    eq "$1: $v exits $want" "$rc" "$want"
    if [ "$want" = 0 ]; then
      [ -f "$SI/$s-$v.md" ] && ok "…the letter is with that session" || bad "…the letter is with that session" "$out"
    else
      [ -f "$SI/$s-$v.md" ] && bad "…nothing sent" "it went" || ok "…nothing sent"
      says "…the way to the user's list" "$out" "one line on their list at HQ"
      says_not "…the letter does not claim to wait" "$(cat "$IN/$s.md")" "deferred:"
    fi
    OUT="$out"
  done
}

echo "== where a question and a step go, by who sits at the author's session =="
route "RED: an agent started it, the owner has not joined" sid-step 3
says "RED: …the reason in words" "$OUT" 'an agent started it (`@vdx_by` agent) and the owner has not joined it'
says "…a step's line is printed for the list" "$OUT" "--focused 'Блок'"
joined 1 yes
route "the owner joined it since (@vdx_stays)" sid-step 0
joined 1 no
route "started from a terminal" sid-owner 0
route "no tmux: who sits there is not known, as before" sid-bare 0
route "RED: on the other machine, an agent started it, nothing typed after its launch" sid-far 3
says "RED: …the reason names the machine" "$OUT" 'on `m-other`'
route "on the other machine, the owner typed there" sid-far-owner 0
route "…also after a launch that was a command" sid-far-cmd 0
route "on the other machine, started from a terminal" sid-far-term 0

echo "== the list at HQ is this project's own =="
echo hop-w > "$TMP/hq"
brief h-ask sid-step; out="$(mail ask h-ask --question "Какой?")"; rc=$?
eq "ask exits 3" "$rc" "3"
says "RED: the line goes into its own list" "$out" 'the HQ that keeps their list is this project'
says "…naming the letter" "$out" "hop-w/h-ask"
says_not "RED: …not as a letter to itself" "$out" "a new letter there"
brief h-step sid-step; out="$(mail step h-step --work "Блок")"
says "RED: a step the same way" "$out" 'the HQ that keeps their list is this project'
says "…its line below" "$out" "--focused 'Блок'"
echo hop-hq > "$TMP/hq"
brief h-other sid-step; out="$(mail ask h-other --question "Какой?")"
says "another project's HQ: a letter there" "$out" "a new letter there"
echo > "$TMP/hq"
brief h-none sid-step; out="$(mail ask h-none --question "Какой?")"
says "no HQ named: the way as it was" "$out" "a new letter there"
echo hop-hq > "$TMP/hq"
# The asker is an intercom session the owner joined: they are at hand.
echo letter > "$TMP/panes/9.by"; joined 9 yes
stays() { ( cd "$W" && TMUX="$TMP/sock,1,0" TMUX_PANE=%9 VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sid-m bash "$IC" "$@" 2>&1 ); }
brief h-here sid-step; out="$(stays ask h-here --question "Какой?")"
says "RED: the user sits at the asking session: put it to them there" "$out" "the user sits here"
says_not "…not by a list" "$out" "one line on their list at HQ"

echo "== an outcome held for the main session's ball: the hint changes its way too =="
printed() { printf '%s\n' "$1" | grep -F -- "$2" | head -1 | sed 's/^ *//'; }
runline() { ( cd "$W" && VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sid-m bash -c "$1" 2>&1 ); }
BALL='hop-w main session — the page'
brief m-1 sid-step; out="$(mail reply m-1 --done x --ball "$BALL")"; rc=$?
eq "the outcome is held" "$rc" "5"
line="$(printed "$out" ' send ')"
says "RED: a letter to the HQ, not a step to a session nobody sits at" "$line" "send 'hop-hq' 'm-1-step'"
out="$(runline "$line")"
[ -f "$HI/m-1-step.md" ] && ok "RED: …it runs as printed" || bad "RED: …it runs as printed" "$line :: $out"
out="$(mail reply m-1 --done x --ball "$BALL")"
[ -f "$SI/m-1-outcome.md" ] && ok "…and then the same reply goes" || bad "…and then the same reply goes" "$out"
joined 1 yes
brief m-2 sid-step; out="$(mail reply m-2 --done x --ball "$BALL")"
says "the owner joined it: step, as before" "$(printed "$out" ' step ')" "step 'm-2' --work"
joined 1 no
echo hop-w > "$TMP/hq"
brief m-3 sid-step; out="$(mail reply m-3 --done x --ball "$BALL")"
line="$(printed "$out" ' send ')"; runline "$line" >/dev/null
out="$(mail reply m-3 --done x --ball "$BALL")"
[ -f "$SI/m-3-outcome.md" ] && ok "this project is the HQ: the printed line frees the reply too" || bad "this project is the HQ: the printed line frees the reply too" "$line :: $out"
echo hop-hq > "$TMP/hq"

echo "== a question already in the inbox of a session nobody sits at =="
STARTED="$(python3 -c 'import time; print(int((time.time() - 3600) * 1000))')"
jq --argjson ms "$STARTED" '.startedAt = $ms' "$SESS/sid-step.json" > "$TMP/s.json" && mv "$TMP/s.json" "$SESS/sid-step.json"
put() { printf -- '---\nintercom: v1\nfrom: hop-w\nto: hop-s\ncreated: %s\nslug: %s\nfor-session: sid-step\nask: %s\nstatus: pending\n---\n\n# %s\n\nWhich?\n' \
          "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "$1" > "$SI/$1.md"; }
put q-here owner; put s-here step
author() { ( cd "$TMP/hop-s" && TMUX="$TMP/sock,1,0" TMUX_PANE=%1 VDX_FOCUSED=1 CLAUDE_CODE_SESSION_ID=sid-step "$@" 2>&1 ); }
entry() { printf '%s\n' "$1" | awk -v f="/$2.md" 'index($0, f) { on = 1 } on && NF == 0 { exit } on'; }
out="$(author bash "$IC" check)"
says "RED: check there sends the question to the list at HQ" "$(entry "$out" q-here)" "one line on their list at HQ"
says_not "RED: …not to a user who is not there" "$(entry "$out" q-here)" "put it to them now"
says_not "…nor calls the author gone" "$(entry "$out" q-here)" "is gone"
says "RED: a step the same" "$(entry "$out" s-here)" "one line on their list at HQ"
arrive() { author env TMPDIR="$TMP/tmpdir/$1" bash -c "printf '{\"session_id\":\"sid-step\"}' | bash '$REM'" | jq -r '.hookSpecificOutput.additionalContext' 2>/dev/null; }
mkdir -p "$TMP/tmpdir/a1" "$TMP/tmpdir/a2"
ctx="$(arrive a1)"
says "the arrival line names both" "$ctx" '`q-here` from `hop-w`'
says "RED: …and says nobody sits here" "$ctx" "Nobody sits at this session"
says_not "RED: …asking nobody" "$ctx" "put it to them as written"
joined 1 yes
out="$(author bash "$IC" check)"
says "the owner joined: put to them" "$(entry "$out" q-here)" "put it to them now"
says "…a step told to them" "$(entry "$out" s-here)" "tell them now"
ctx="$(arrive a2)"
says "…by the arrival line as well" "$ctx" "put it to them as written"
says_not "…with no word of an empty seat" "$ctx" "Nobody sits at this session"

echo "== a second word is refused, not dropped =="
# `answer --word A --word B` sent B, and A was gone without a trace (Sidetrack #4). The
# refusal names a way out; the commands are taken from its text and run.
put q-two owner
sed 's/^created: .*/created: 2026-10-04T09:00:00Z/' "$SI/q-two.md" > "$TMP/q" && cat "$TMP/q" > "$SI/q-two.md"
typed sid-step 10 "первое: берём вариант а"; typed sid-step 11 "второе: срок пятница"
out="$(author bash "$IC" answer q-two --word "берём вариант а" --word "срок пятница")"; rc=$?
eq "RED: two words: refused" "$rc" 1
says "RED: …saying what happened" "$out" "--word is given 2 times, and an answer carries one — nothing sent, the question stays open"
[ -f "$SI/q-two.md" ] && ok "RED: …the question is still there" || bad "RED: …the question is still there" "archived"
[ -e "$IN/q-two-answer.md" ] && bad "RED: …and no answer went" "it went" || ok "RED: …and no answer went"
author bash "$IC" answer q-two --word "берём вариант а" --word "" >/dev/null; eq "an empty second word is refused too" "$?" 1
[ -e "$IN/q-two-answer.md" ] && bad "…nothing went" "it went" || ok "…nothing went"
printf 'Дословно, второе сообщение: «срок пятница». check этого не сверяет.\n' > "$TMP/more.md"
way1="$(printf '%s\n' "$out" | sed -n 's/^ *intercom \(send .*\)$/\1/p')"; way2="$(printf '%s\n' "$out" | sed -n 's/^ *intercom \(answer .*\)$/\1/p')"
way1="${way1/<file>/$TMP/more.md}"; way2="${way2/<that one>/берём вариант а}"
wayrun() { author bash -c 'eval "bash \"\$0\" $1"' "$IC" "$1"; }
wayrun "$way1" >/dev/null; eq "RED: the letter it names goes" "$?" 0
says "…with the other word" "$(cat "$IN/q-two-more.md" 2>/dev/null)" "срок пятница"
eq "…continuing the question" "$(grep '^reply-to:' "$IN/q-two-more.md" 2>/dev/null)" "reply-to: hop-s/q-two"
[ -f "$SI/q-two.md" ] && ok "…which stays open for the answer" || bad "…which stays open for the answer" "archived"
wayrun "$way2" >/dev/null; eq "RED: then the answer goes" "$?" 0
eq "…with its word" "$(grep '^owner-word:' "$IN/q-two-answer.md" 2>/dev/null)" 'owner-word: "берём вариант а"'
got="$(mail check --all)"
says "RED: the asker finds both" "$got" "q-two-more"
says "…the answer's word verified" "$got" "🗣 the user's word «берём вариант а»"
put q-one owner; sed 's/^created: .*/created: 2026-10-04T09:00:00Z/' "$SI/q-one.md" > "$TMP/q" && cat "$TMP/q" > "$SI/q-one.md"
out="$(author bash "$IC" answer q-one --word "срок пятница")"; eq "one word goes as before" "$?" 0
typed sid-step 12 "а: да. б: нет"
put q-whole owner; sed 's/^created: .*/created: 2026-10-04T09:00:00Z/' "$SI/q-whole.md" > "$TMP/q" && cat "$TMP/q" > "$SI/q-whole.md"
author bash "$IC" answer q-whole --word "а: да. б: нет" >/dev/null; eq "…and a whole message with both answers in it" "$?" 0

echo "== a note of the project's own, its time come: the owner's part has a way out (intercom-own-note-step) =="
# The field case, 2026-12-27: a working session left its project a note for a time, its body
# a change of code; the intercom session it raised had only `step`, and `step` refused.
note() {  # note <slug> [<extra envelope line>]
  printf -- '---\nintercom: v1\nfrom: hop-w\nto: hop-w\ncreated: 2026-10-04T09:00:00Z\nslug: %s\nwake-at: 2026-10-04T09:20:00Z\n%sstatus: pending\n---\n\n# Влить архив\n\nКод: скрипт слияния, проба, весь прогон.\n' \
    "$1" "${2:-}" > "$IN/$1.md"
}
HI="$VDM_INTERCOM_ROOT/hop-hq"; mkdir -p "$HI"
left() { mail close | sed -n 's/^.*inbox handled — \([0-9]*\) letter.*$/\1/p'; }
for f in "$IN"/*.md; do mv "$f" "$IN/_done/"; done
runs() { printf '%s\n' "$1" | grep -F -- "$2" | sed -n '1s/^ *//p'; }
fire() { ( cd "$W" && VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sid-m bash -c "$1" 2>&1 ); }
note d-code; mail take d-code >/dev/null
out="$(mail step d-code --work "Влить архив: it's код")"; rc=$?
eq "RED: step on it goes the way of exit 3" "$rc" 3
says "RED: …the reason in words" "$out" "it is a note from yourself, with no other session behind it"
says_not "…nothing is claimed yet" "$(cat "$IN/d-code.md")" "deferred:"
line="$(runs "$out" ' send ')"
says "RED: …and a line to run, to the HQ that keeps the list" "$line" "send 'hop-hq' 'd-code-step'"
fire "$line" >/dev/null; eq "RED: the line runs as printed" "$?" 0
says "RED: …the owner's list has the step" "$(cat "$HI/d-code-step.md" 2>/dev/null)" "- [ ] the user — open a working session of \`hop-w\`"
says "RED: …with the line that opens the session, quotes whole" "$(cat "$HI/d-code-step.md" 2>/dev/null)" "vdx ai '$W' --focused 'Влить архив: it'\\''s код'"
says "RED: …the note says whose it is and where the step lies" "$(grep '^deferred:' "$IN/d-code.md")" "for the user: open a working session"
says "RED: …in that letter" "$(grep '^deferred:' "$IN/d-code.md")" "hop-hq/d-code-step"
eq "…and close counts it as left for the owner" "$(left)" 1
note d-ask; mail take d-ask >/dev/null
out="$(mail ask d-ask --question "Чинить?" --option "да" --option "нет")"; eq "RED: ask the same way" "$?" 3
fire "$(runs "$out" ' send ')" >/dev/null
says "RED: …the question and its options reach the list" "$(cat "$HI/d-ask-ask.md" 2>/dev/null)" "- [ ] the user — answer: Чинить? · да · нет"
eq "…counted too" "$(left)" 2
# The release rides on the send: one that failed leaves the letter with this session.
note d-fail; mail take d-fail >/dev/null
line="$(runs "$(mail step d-fail --do "Войди в сервис")" ' send ')"
fire "${line/send \'hop-hq\'/send \'hop-nobody\'}" >/dev/null
says_not "RED-guard: the send failed: the note is not released" "$(cat "$IN/d-fail.md")" "deferred:"
mail step d-fail --do "Войди в сервис" >/dev/null; fire "$line" >/dev/null
note d-fail; rm -f "$IN/_done/d-fail.md"
says "…a slug taken at HQ gets the next one" "$(runs "$(mail step d-fail --do "Войди в сервис")" ' send ')" "'d-fail-step-2'"
rm -f "$IN/d-fail.md"
echo hop-w > "$TMP/hq"
note d-own; mail take d-own >/dev/null
out="$(mail step d-own --work "Блок")"
says_not "its own HQ: no letter to itself" "$out" " send "
fire "$(runs "$out" "release 'd-own'")" >/dev/null
says "RED: …the note is released by the line printed" "$(cat "$IN/d-own.md")" "for the user: open a working session"
echo > "$TMP/hq"
note d-none; out="$(mail step d-none --work "Блок")"
says_not "no HQ known: no letter to nobody" "$out" " send "
says "RED: …the release is still named" "$out" "release 'd-none' --note 'for the user: "
echo hop-hq > "$TMP/hq"
# What the intercom session does itself is not touched: an HQ's note that starts a step of a hand.
note d-hq; mail take d-hq >/dev/null; out="$(mail pickup d-hq)"; eq "control: a note done here is archived as before" "$?" 0
note d-rep; out="$(mail reply d-rep --done x --ball "nobody — closed")"; eq "control: reply on it is refused" "$?" 1
says "RED: …with the way out" "$out" "intercom pickup d-rep"
brief d-brief sid-gone; mail take d-brief >/dev/null; out="$(mail step d-brief --work "Блок")"
fire "$(runs "$out" ' send ')" >/dev/null
says "RED: another agent's letter with nobody behind it: the same line" "$(cat "$IN/d-brief.md")" "for the user: open a working session"
mv "$IN/d-brief.md" "$IN/_done/"; out="$(mail step d-brief --work "Блок")"
says_not "RED-guard: archived: nothing to release" "$out" "release '"
says "RED: …the line to the list alone" "$out" "send 'hop-hq' 'd-brief-step-2'"

echo "== a letter nobody's work waits on: the question goes to this project's own HQ session =="
# sid-owner wrote every letter here, live and the owner's: the old way was always open, so
# what goes elsewhere went there by the rule and not for want of an author.
shelve() { local f; for f in "$IN"/*.md "$SI"/*.md; do [ -f "$f" ] && mv "$f" "${f%/*}/_done/"; done; }
shelve
waited() { brief "$1" "${2:-sid-owner}" "${3:-hop-s}"; sed 's/^status: /waits: "the release"\nstatus: /' "$IN/$1.md" > "$TMP/w" && cat "$TMP/w" > "$IN/$1.md"; }
where() { if [ -f "$SI/$1.md" ]; then echo author; elif [ -f "$IN/$1.md" ]; then echo hq; else echo nobody; fi; }
brief b-none sid-owner; mail ask b-none --question "Какой?" >/dev/null
eq "no HQ session: to the author, as before" "$(where b-none-ask)" author
live sid-hq 5 "$W" VDX_HQ=1; HQ_PID="$LIVE_PID"
out="$(printf 'x\n' | mail send hop-w seen --body /dev/stdin)"
says "control: the HQ session is seen here" "$out" 'sid-hq (idle, hq)'
mv "$IN/seen.md" "$IN/_done/"
brief b-ask sid-owner; out="$(mail ask b-ask --question "Какой вариант?" --option "а" --option "б")"; rc=$?
eq "ask goes" "$rc" 0
eq "RED: …to this project's own HQ session" "$(where b-ask-ask)" hq
Q="$IN/b-ask-ask.md"
eq "RED: …named in the envelope" "$(grep '^for-session:' "$Q" 2>/dev/null)" "for-session: sid-hq"
eq "RED: …a question still" "$(grep '^ask:' "$Q" 2>/dev/null)" "ask: owner"
says "RED: …and ask says so, with the reason" "$out" "in this project's own HQ session, sid-hq, live here — not to \`hop-s\`"
says "RED: …whom to wake" "$out" "wake one: sid-hq"
says_not "RED: …and not the author" "$out" "sid-owner"
says "RED: the letter names where it came from" "$(cat "$Q" 2>/dev/null)" "It is on the letter \`hop-w/b-ask\` from \`hop-s\`"
says "RED: the letter here waits on that question" "$(cat "$IN/b-ask.md")" "the user's answer to hop-w/b-ask-ask"
brief b-step sid-owner; mail step b-step --work "Блок" >/dev/null
eq "RED: a step the same way" "$(where b-step-step)" hq
waited w-ask; out="$(mail ask w-ask --question "Какой?")"
eq "its sender's work waits (\`waits:\`): to the author, as before" "$(where w-ask-ask)" author
says "…who is woken" "$out" "wake one: sid-owner"
waited w-step; mail step w-step --work "Блок" >/dev/null; eq "…a step too" "$(where w-step-step)" author
waited w-gone sid-gone; mail ask w-gone --question "Какой?" >/dev/null; eq "…its author gone: exit 3, as before" "$?" 3
brief b-gone sid-gone; mail ask b-gone --question "Какой?" >/dev/null
eq "RED: nobody waits and the author is gone: the HQ session, not the list" "$(where b-gone-ask)" hq
printf -- '---\nintercom: v1\nfrom: hop-w\nto: hop-w\ncreated: 2026-10-04T09:00:00Z\nslug: b-own\nfrom-session: sid-own\nfor-session: sid-m\nstatus: pending\n---\n\n# Own\n\nDo.\n' > "$IN/b-own.md"
live sid-own - "$W"
mail ask b-own --question "Какой?" >/dev/null
eq "a letter one session of this project wrote another: to its author" "$(grep '^for-session:' "$IN/b-own-ask.md" 2>/dev/null)" "for-session: sid-own"
hq() { ( cd "$W" && TMUX="$TMP/sock,1,0" TMUX_PANE=%5 VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-hq "$@" 2>&1 ); }
brief b-here sid-owner; out="$(hq bash "$IC" ask b-here --question "Какой?")"; rc=$?
eq "RED: asked from the HQ session itself: exit 3" "$rc" 3
says "RED: …put it to them here" "$out" "You are the HQ session and the user sits here"
eq "RED: …nothing sent" "$(where b-here-ask)" nobody
echo agent > "$TMP/panes/5.by"; joined 5 no
brief b-empty sid-owner; mail ask b-empty --question "Какой?" >/dev/null
eq "an HQ session an agent started and nobody joined: to the author" "$(where b-empty-ask)" author
joined 5 yes

echo "== a ball for the main session: the step it prints goes there too =="
brief m-hq sid-owner; out="$(mail reply m-hq --done x --ball "$BALL")"
line="$(printed "$out" ' step ')"; runline "$line" >/dev/null
eq "RED: the printed step goes to the HQ session" "$(where m-hq-step)" hq
out="$(mail reply m-hq --done x --ball "$BALL")"
[ -f "$SI/m-hq-outcome.md" ] && ok "RED-guard: …and then the same reply goes" || bad "RED-guard: …and then the same reply goes" "$out"

echo "== the answer comes back to the session that asked =="
older() { sed 's/^created: .*/created: 2026-10-04T09:00:00Z/' "$1" > "$TMP/q" && cat "$TMP/q" > "$1"; }
start_line sid-hq ""; typed sid-hq 20 "берём а, до пятницы"
[ ! -f "$Q" ] || older "$Q"
out="$(hq bash "$IC" check)"
says "RED: check in the HQ session: put it to them" "$(entry "$out" b-ask-ask)" "put it to them now"
printf '#!/bin/sh\n[ "$1" = --version ] && { echo 0.90.0; exit 0; }\nexit 1\n' > "$TMP/bin/vdx"
out="$(hq bash "$IC" answer b-ask-ask --word "берём а")"; rc=$?
eq "RED: answer in the HQ session passes" "$rc" 0
A="$IN/b-ask-ask-answer.md"
says "RED: …and starts this project's intercom session, as for a letter waited on" "$out" "vdx ai --intercom --detach"
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/vdx"
eq "RED: the word, its form as before" "$(grep -cE '^(owner-word: "берём а"|owner-session: sid-hq|owner-machine: .+)$' "$A" 2>/dev/null)" 3
out="$(mail check)"
says "RED: the intercom session has it in its work list" "$(entry "$out" b-ask-ask-answer)" "take before work"
says "RED: …the word found" "$(entry "$out" b-ask-ask-answer)" "🗣 the user's word «берём а»"
says "RED: the HQ session that sent it leaves it" "$(entry "$(hq bash "$IC" check)" b-ask-ask-answer)" "leave it untaken"
out="$(mail take b-ask)"
says_not "RED-guard: the letter taken again: its question is no rival's work" "$out" "settle with that session"
says "RED: …it is named as this project's own, answered" "$out" "answered — \`hop-w/b-ask-ask-answer\`"

echo "== a letter its sender's work waits on: to the HQ session when the owner types there and not at the author =="
# DL #15. The hour is asked of both: silent for an hour at the author, typed within one in
# the HQ session — here too, where for any other letter an open session is enough.
shelve
ago() { python3 -c 'import datetime,sys; print((datetime.datetime.now(datetime.timezone.utc)-datetime.timedelta(minutes=int(sys.argv[1]))).strftime("%Y-%m-%dT%H:%M:%S.000Z"))' "$1"; }
# sat <sessionId> <minutes since the owner typed there | never> [<text>] — its transcript.
sat() {
  start_line "$1" ""
  [ "$2" = never ] || printf '{"type":"user","turnOrigin":"human","timestamp":"%s","message":{"content":"%s"}}\n' "$(ago "$2")" "${3:-дальше}" >> "$PROJ/$1.jsonl"
}
wask() { waited "$1" "${2:-sid-owner}" "${3:-hop-s}"; mail ask "$1" --question "Какой?" > "$TMP/w.out"; W_RC=$?; W_TO="$(where "$1-ask")"; W_SAYS="$(cat "$TMP/w.out")"; }
sat sid-owner 90; sat sid-hq 5
wask x-ask
eq "RED: silent at the author for 90 min, typed at the HQ session 5 min ago: there" "$W_TO" hq
eq "RED: …in the envelope" "$(grep '^for-session:' "$IN/x-ask-ask.md" 2>/dev/null)" "for-session: sid-hq"
says "RED: …the line names the seat" "$W_SAYS" "in this project's own HQ session, sid-hq, live here, where the user typed 5 min ago"
says "RED: …and why not the author" "$W_SAYS" "The work of \`hop-s\` waits on the letter, but the user last typed in the session that wrote it 90 min ago"
says "RED: …whom to wake" "$W_SAYS" "wake one: sid-hq"
says "RED: the letter here waits on that question" "$(cat "$IN/x-ask.md")" "the user's answer to hop-w/x-ask-ask"
waited x-step; mail step x-step --work "Блок" >/dev/null; eq "RED: a step the same way" "$(where x-step-step)" hq
sat sid-owner 58; wask x-58; eq "typed at the author 58 min ago: to the author" "$W_TO" author
says_not "…with no line of another seat" "$W_SAYS" "👑"
sat sid-owner 62; wask x-62; eq "RED: 62 min ago: to the HQ session" "$W_TO" hq
sat sid-owner 1; sat sid-hq 0; wask x-both; eq "typed at both: to the author, whose work waits" "$W_TO" author
sat sid-owner 90
sat sid-hq 70; wask x-hq70; eq "RED-guard: the HQ session open, typed there 70 min ago: to the author" "$W_TO" author
sat sid-hq never; wask x-hq0; eq "RED-guard: …open and never typed in: to the author" "$W_TO" author
brief x-plain sid-owner; mail ask x-plain --question "Какой?" >/dev/null
eq "…where a letter without waits goes to it as before" "$(where x-plain-ask)" hq
sat sid-hq 5
rm "$PROJ/sid-owner.jsonl"; wask x-unknown; eq "no transcript of the author: not known, to the author" "$W_TO" author
sat sid-owner 90; mkdir -p "$CLAUDE_CONFIG_DIR/projects/a"; sat sid-hq2 5; mv "$PROJ/sid-hq2.jsonl" "$CLAUDE_CONFIG_DIR/projects/a/sid-owner.jsonl"
wask x-two; eq "a session gone on from another directory has two transcripts: the later turn counts" "$W_TO" author
rm "$CLAUDE_CONFIG_DIR/projects/a/sid-owner.jsonl"
sat sid-owner never; wask x-never; eq "RED: the owner never typed at the author" "$W_TO" hq
says "RED: …said so" "$W_SAYS" "but the user never typed in the session that wrote it"
joined 1 no; wask x-agent sid-step; eq "RED: an agent started the author and the owner has not joined: the HQ session, not the list" "$W_TO" hq
says "RED: …the reason in words" "$W_SAYS" "but nobody sits at the session that wrote it: an agent started it"
wask x-gone sid-gone; eq "RED: the author gone: the HQ session" "$W_TO" hq
sat sid-hq 70; wask x-agent2 sid-step; eq "…the owner not at the HQ session either: exit 3 and the list, as before" "$W_RC:$W_TO" 3:nobody
wask x-gone2 sid-gone; eq "…the author gone the same" "$W_RC:$W_TO" 3:nobody
sat sid-hq 5; sat sid-owner 90; joined 1 yes; joined 5 no
wask x-empty; eq "an HQ session an agent started and nobody joined: to the author" "$W_TO" author
joined 5 yes
live sid-own2 6 "$W"; echo agent > "$TMP/panes/6.by"; joined 6 no
brief x-self sid-own2 hop-w; out="$(mail ask x-self --question "Какой?")"
eq "RED: a letter of this project's own, nobody at its author, nobody's work waits: the HQ session" "$(grep '^for-session:' "$IN/x-self-ask.md" 2>/dev/null)" "for-session: sid-hq"
brief x-self2 sid-own2 hop-w; mail step x-self2 --work "Блок" >/dev/null
eq "RED: …a step too" "$(grep '^for-session:' "$IN/x-self2-step.md" 2>/dev/null)" "for-session: sid-hq"
sat sid-own 90; waited x-own sid-own hop-w; mail ask x-own --question "Какой?" >/dev/null
eq "RED: a session of this project waits, the owner is not at it: the HQ session" "$(grep '^for-session:' "$IN/x-own-ask.md" 2>/dev/null)" "for-session: sid-hq"
sat sid-own 5; waited x-own2 sid-own hop-w; mail ask x-own2 --question "Какой?" >/dev/null
eq "…the owner at it: to it" "$(grep '^for-session:' "$IN/x-own2-ask.md" 2>/dev/null)" "for-session: sid-own"
waited x-here; out="$(hq bash "$IC" ask x-here --question "Какой?")"; rc=$?
eq "RED: asked from the HQ session itself: exit 3, nothing sent" "$rc:$(where x-here-ask)" 3:nobody
says "RED: …the reason" "$out" "the user last typed in the session that wrote it 90 min ago, and types here"
says "RED: …put it to them here" "$out" "You are the HQ session and the user sits here"
sat sid-hq 70; waited x-here2; hq bash "$IC" ask x-here2 --question "Какой?" >/dev/null
eq "…not typed here for an hour: to the author" "$(where x-here2-ask)" author
sat sid-hq 5; sat sid-owner 5; waited x-here3; hq bash "$IC" ask x-here3 --question "Какой?" >/dev/null
eq "…the owner at the author: to the author" "$(where x-here3-ask)" author
sat sid-owner 90
waited x-ball; out="$(mail reply x-ball --done x --ball "$BALL")"; runline "$(printed "$out" ' step ')" >/dev/null
eq "RED: the step a held outcome prints goes to the HQ session" "$(where x-ball-step)" hq
mail reply x-ball --done x --ball "$BALL" >/dev/null
[ -f "$SI/x-ball-outcome.md" ] && ok "RED-guard: …and then the same reply goes" || bad "RED-guard: …and then the same reply goes"

echo "== …and the road back, to its end: the word, the brief, the outcome to the author =="
# Its sender's work stands: an answer lost on the way costs more here than anywhere.
shelve
wask z-1; older "$IN/z-1-ask.md"
says "RED: the HQ session puts it to the owner" "$(entry "$(hq bash "$IC" check)" z-1-ask)" "put it to them now"
says_not "the brief is nobody's open work until then" "$(mail close)" "z-1"
sat sid-hq 0 "второй вариант"
hq bash "$IC" answer z-1-ask --word "второй вариант" >/dev/null; eq "RED: the answer goes" "$?" 0
out="$(mail close)"
says "RED: the intercom session cannot close past the answer" "$out" "z-1-ask-answer"
says "RED: …the brief says its question is answered" "$(mail check --all)" '❓ that question: answered — `hop-w/z-1-ask-answer`'
says "RED: …the word found where it was put" "$(entry "$(mail check --all)" z-1-ask-answer)" "🗣 the user's word «второй вариант»"
mail take z-1-ask-answer >/dev/null; mail take z-1 >/dev/null; eq "RED: the released brief is taken again" "$?" 0
says_not "RED-guard: …and waits on nothing" "$(cat "$IN/z-1.md")" "deferred:"
mail pickup z-1-ask-answer >/dev/null
out="$(mail reply z-1 --done "взят второй вариант" --ball "nobody — closed")"; eq "RED-guard: an ordinary reply closes it" "$?" 0
eq "RED-guard: …to the session that wrote the brief" "$(grep '^for-session:' "$SI/z-1-outcome.md" 2>/dev/null)" "for-session: sid-owner"
says "…which is the one to wake" "$out" "sid-owner"
[ -z "$(ls "$IN"/z-1*.md 2>/dev/null)" ] && ok "RED-guard: …and nothing of it is left in the inbox" || bad "RED-guard: …and nothing of it is left in the inbox" "$(ls "$IN")"
rm -f "$PROJ/sid-owner.jsonl" "$PROJ/sid-own.jsonl" "$PROJ/sid-hq.jsonl" "$SESS/sid-own2.json"

echo "== an HQ session on the other machine: only where the owner typed within the hour =="
kill "$HQ_PID" 2>/dev/null; mv "$SESS/sid-hq.json" "$TMP/sid-hq.json.off"
WP="$CLAUDE_CONFIG_DIR/projects/$(printf '%s' "$W" | LC_ALL=C sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$WP"
FAR="$WP/sid-far-hq.jsonl"
# far <minutes since the owner typed> <what its start says> [<machine>]
far() {
  { printf '{"hookEvent":"SessionStart","type":"hook_success","cwd":"%s","content":"[intercom] 🪪 You are `hop-w` on `%s`."}\n' "$W" "${3:-m-other}"
    printf '{"hookEvent":"SessionStart","type":"hook_success","content":"%s"}\n' "$2"
    printf '{"type":"user","turnOrigin":"human","timestamp":"%s","message":{"content":"первое"}}\n' "$(ago $(($1 + 5)))"
    printf '{"type":"user","turnOrigin":"human","timestamp":"%s","message":{"content":"дальше"}}\n' "$(ago "$1")"; } > "$FAR"
}
VDXHQ="· this is the project's HQ session (\`vdx ai --hq\`): what comes from outside"
OURS="🧷 This HQ session may break off at any moment"
fara() { brief "$1" sid-owner; mail ask "$1" --question "Какой?" > "$TMP/far.out"; where "$1-ask"; }
far 10 "$VDXHQ"; eq "RED: typed there 10 min ago: to that session" "$(fara f-10)" hq
says "RED: …the machine named" "$(cat "$TMP/far.out")" 'on `m-other`, where the user typed 10 min ago'
eq "RED: …in the envelope" "$(grep '^for-session:' "$IN/f-10-ask.md" 2>/dev/null)" "for-session: sid-far-hq"
far 10 "$OURS"; eq "RED: known by this plugin's own line as well" "$(fara f-ours)" hq
far 70 "$VDXHQ"; eq "typed 70 min ago: to the author" "$(fara f-70)" author
far 10 "an ordinary session"; eq "no HQ session: to the author" "$(fara f-plain)" author
far 10 "$VDXHQ" "$( . "$SCRIPTS/intercom-common.sh" 2>/dev/null; _intercom_machine_name)"
eq "of this machine and not live: to the author" "$(fara f-here)" author
far 10 "$VDXHQ"; printf '{"type":"user","message":{"content":[{"type":"tool_result","content":"✓ p %%1: the HQ session closes in 5 s"}]}}\n' >> "$FAR"
eq "it closed itself: to the author" "$(fara f-closed)" author
far 10 "$VDXHQ"; printf '{"type":"user","message":{"content":"<command-name>/exit</command-name>"}}\n' >> "$FAR"
eq "the owner left it: to the author" "$(fara f-exit)" author
far 10 "$VDXHQ"; sat sid-owner 5; wask f-wait
eq "a letter with waits, the owner at the author: to the author" "$W_TO" author
sat sid-owner 90; wask f-wait2; eq "RED: …silent there for 90 min: to the HQ session on the other machine" "$W_TO" hq
says "RED: …the machine named" "$W_SAYS" 'on `m-other`, where the user typed 10 min ago'
says "RED: …and the author's silence" "$W_SAYS" "but the user last typed in the session that wrote it 90 min ago"
far 70 "$VDXHQ"; wask f-wait3; eq "…typed there 70 min ago: to the author" "$W_TO" author
rm -f "$PROJ/sid-owner.jsonl"
mv "$FAR" "$TMP/far.off"

echo "== put and answered in another session than it was addressed to (Sidetrack #2) =="
# Addressed to sid-owner; the HQ session of hop-s took it, put it and was answered.
live sid-seathq - "$TMP/hop-s" VDX_HQ=1
seathq() { ( cd "$TMP/hop-s" && VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-seathq bash "$IC" "$@" 2>&1 ); }
start_line sid-seathq ""; typed sid-seathq 30 "да, закрывай"
asked() { printf -- '---\nintercom: v1\nfrom: hop-w\nto: hop-s\ncreated: 2026-10-04T09:00:00Z\nslug: %s\nfor-session: sid-owner\nask: owner\nstatus: pending\n---\n\n# %s\n\nWhich?\n' "$1" "$1" > "$SI/$1.md"; }
asked t-q; out="$(seathq answer t-q --word "да, закрывай")"; rc=$?
eq "not taken here: refused" "$rc" 1
says "RED: …the way out" "$out" "intercom take t-q --force"
seathq take t-q --force >/dev/null
says_not "RED: check there does not send it away" "$(entry "$(seathq check)" t-q)" "no longer yours"
out="$(seathq answer t-q --word "да, закрывай")"; rc=$?
eq "RED: taken by this session: answer passes with no --force" "$rc" 0
got="$(entry "$(mail check --all)" t-q-answer)"
says "RED: the asker finds the word where the question was put" "$got" "🗣 the user's word «да, закрывай» — said in session sid-seathq"
case "$got" in *"⚠"*|"") bad "RED: …with no warning" "$got" ;; *) ok "RED: …with no warning" ;; esac
asked t-w; seathq take t-w --force >/dev/null; seathq answer t-w --word "нет, оставь" >/dev/null; eq "words not typed there: refused all the same" "$?" 2
asked t-f; seathq answer t-f --word "да, закрывай" --force >/dev/null
says "forced past the mark: the asker is warned, as before" "$(entry "$(mail check --all)" t-f-answer)" "but the question went to session sid-owner"

echo "== who is woken for every other letter: as before =="
live sid-hq2 - "$W" VDX_HQ=1
shelve
hq2() { ( cd "$W" && VDX_HQ=1 CLAUDE_CODE_SESSION_ID=sid-hq2 bash "$IC" "$@" 2>&1 ); }
plain() { local who="$1"; shift; printf 'x\n' | "$who" send "$@" --body /dev/stdin; }
others() {   # others <prefix> — the same letters each time, under names of their own
  waited "$1-w"; brief "$1-b" sid-owner
  plain mail hop-s "$1-plain"; plain mail hop-s "$1-waits" --waits "сборка"; plain mail hop-s "$1-for" --for-session sid-owner
  plain mail hop-w "$1-note"; plain hq2 hop-w "$1-hqnote"; plain hq2 hop-s "$1-hq" --waits "лист"
  mail reply "$1-w" --done x --ball "nobody — closed"; mail reply "$1-b" --done x --ball "nobody — closed"
  mail sent
  shelve
}
# putall <prefix> — a question and a step on every letter DL #15 leaves where it went:
# nobody's work waits; it waits and the owner is at the author, or was at neither for an
# hour, or nothing here says; its author is gone.
putall() {
  local k v
  sat sid-owner 5; sat sid-step 90; sat sid-hq2 70; joined 1 yes
  brief "$1-none" sid-owner; brief "$1-ngone" sid-gone; waited "$1-near"; waited "$1-far" sid-step; waited "$1-bare" sid-bare; waited "$1-gone" sid-gone
  for k in none ngone near far bare gone; do
    mail ask "$1-$k" --question "Какой?" --option "а"; echo "rc=$?"; mail release "$1-$k" >/dev/null
    mail step "$1-$k" --work "Блок"; echo "rc=$?"
  done
  grep -h '^for-session:' "$IN/$1-"*-ask.md "$SI/$1-"*-ask.md "$IN/$1-"*-step.md "$SI/$1-"*-step.md
  rm -f "$PROJ/sid-owner.jsonl" "$PROJ/sid-hq2.jsonl"
  shelve
}
# On the previous release and on this one, word for word: INTERCOM_PREV=<dir>/scripts.
if [ -n "${INTERCOM_PREV:-}" ]; then
  now="$(others o)"; put="$(putall o)"; new="$IC"; IC="$INTERCOM_PREV/intercom.sh"; was="$(others p)"; putwas="$(putall p)"; IC="$new"
  same() { sed -e "s#$INTERCOM_PREV#S#g; s#$SCRIPTS#S#g; s#\([/ \`']\)p-#\1o-#g"; }
  if [ "$(printf '%s\n' "$now" | wc -l)" -gt 40 ]; then ok "control: there is something to compare"; else bad "control: there is something to compare" "$now"; fi
  eq "send, reply and sent print what the previous release prints" "$(printf '%s\n' "$now" | same)" "$(printf '%s\n' "$was" | same)"
  if [ "$(printf '%s\n' "$put" | grep -c '^rc=0')" -eq 10 ] && [ "$(printf '%s\n' "$put" | grep -c '^rc=3')" -eq 2 ]; then ok "control: ten questions and steps went, two were refused"; else bad "control: ten questions and steps went, two were refused" "$put"; fi
  says "control: …some of them to the HQ session" "$put" "👑"
  eq "ask and step print and address what the previous release does" "$(printf '%s\n' "$put" | same)" "$(printf '%s\n' "$putwas" | same)"
fi
out="$(others q)"
part() { printf '%s\n' "$out" | awk -v s="/$1.md" 'index($0, "staged message") { on = index($0, s) } on'; }
says "nobody waits: deferred, nobody woken" "$(part q-plain)" "⏸ deferred"
says "waited on: the recipient's HQ session" "$(part q-waits)" "wake one: sid-seathq"
says "for a session: that one" "$(part q-for)" "wake one: sid-owner"
says "a note an intercom session wrote its project: the HQ session" "$(part q-note)" "wake one: sid-hq2"
says "an HQ session's note: nobody" "$(part q-hqnote)" "do not wake here"
says "an outcome waited on: the session that wrote the brief" "$(part q-w-outcome)" "wake one: sid-owner"

printf '\nintercom-ask-route: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
