#!/bin/bash
# intercom-main-ball.test.sh — an intercom session does not send an outcome whose ball
# lies with its own project's main session until the user, or their list at HQ, has been
# told (docs/tasks/intercom-main-session-ball-unseen, DL #2, #3).
#
# Three projects: hop-w does the work, hop-s sends the briefs, hop-hq is the HQ of hop-w.
# The access layer is hop-acc, whose `bin/echelon hq` answers from $TMP/hq.
#
# Run: bash tests/intercom-main-ball.test.sh   (exit 0 = all pass)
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
command -v jq >/dev/null 2>&1 || { echo "intercom-main-ball: jq is required" >&2; exit 1; }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t mainball)"; TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "${TMP:?}"' EXIT
export HOME="$TMP/home" TMPDIR="$TMP/tmpdir" VDM_INTERCOM_ROOT="$TMP/store" CLAUDE_CONFIG_DIR="$TMP/cfg"
export VDM_INTERCOM_SYNC_CHECK=off   # nor this machine's Syncthing
PROJ="$CLAUDE_CONFIG_DIR/projects/p"
mkdir -p "$HOME" "$TMPDIR" "$VDM_INTERCOM_ROOT/_registry" "$PROJ" "$TMP/bin"
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/vdx"; chmod +x "$TMP/bin/vdx"
export PATH="$TMP/bin:$PATH"

# The checkout of hop-w has an apostrophe in its path: the printed lines are run below.
W="$TMP/it's hop-w"
mk() { mkdir -p "$1"; git -C "$1" init -q; git -C "$1" remote add origin "git@example.com:acme/$2.git"
       ( cd "$1" && bash "$IC" register --name "$2" --describe "fixture $2" "${@:3}" >/dev/null 2>&1 ); }
mk "$W" hop-w --name "Сайт"; mk "$TMP/hop-s" hop-s; mk "$TMP/hop-hq" hop-hq
mk "$TMP/hop-acc" hop-acc --role access-layer
mkdir -p "$TMP/hop-acc/bin" "$W/docs/tasks/job"
printf '#!/bin/sh\n[ "$1" = hq ] && [ "$3" = --obligations ] && [ -d "$2" ] && cat "%s"\n' "$TMP/hq" > "$TMP/hop-acc/bin/echelon"
chmod +x "$TMP/hop-acc/bin/echelon"
echo hop-hq > "$TMP/hq"
IN="$VDM_INTERCOM_ROOT/hop-w"; SI="$VDM_INTERCOM_ROOT/hop-s"; HI="$VDM_INTERCOM_ROOT/hop-hq"
mkdir -p "$IN" "$SI" "$HI"
NOW="$(date -u +%Y-%m-%dT%H:%M:%S)"
# The session that wrote a brief, still there: its transcript on another machine.
printf '{"hookEvent":"SessionStart","type":"hook_success","content":"[intercom] 🪪 You are `hop-s` on `m-other`"}\n{"type":"assistant","timestamp":"%s.000Z"}\n' "$NOW" > "$PROJ/sid-author.jsonl"
crystal() { printf -- '---\ntitle: job\nslug: job\nstatus: in-progress\n---\n\n## Next actions\n\n%s\n' "$1" > "$W/docs/tasks/job/workitem.md"; }
crystal '- [ ] something else'
brief() {  # brief <slug> [<sender> [<envelope line>]]
  printf -- '---\nintercom: v1\nfrom: %s\nto: hop-w\ncreated: 2026-10-04T09:00:00Z\nslug: %s\n%s\nstatus: pending\n---\n\n# Brief %s\n\nDo it.\n' \
    "${2:-hop-s}" "$1" "${3:-session: mail}" "$1" > "$IN/$1.md"
}
mail()  { ( cd "$W" && VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sid-m bash "$IC" "$@" 2>&1 ); }
plain() { ( cd "$W" && CLAUDE_CODE_SESSION_ID=sid-p bash "$IC" "$@" 2>&1 ); }
sent()  { [ -f "$SI/$1.md" ] || [ -f "$HI/$1.md" ]; }
# stops <case> <ball> / passes <case> <ball> — a fresh brief answered with that ball.
n=0
SAYS="the user has not been told"
stops()  { n=$((n+1)); brief "st-$n"; out="$(mail reply "st-$n" --done 'part one' --ball "$2")"; says "$1" "$out" "$SAYS"
           if sent "st-$n-outcome"; then bad "…nothing sent" "the outcome is there"; fi; }
passes() { n=$((n+1)); brief "st-$n"; out="$(mail reply "st-$n" --done 'part one' --ball "$2")"; says_not "$1" "$out" "$SAYS"
           sent "st-$n-outcome" || bad "…and it goes" "$out"; }
# printed <output> <word> — the one printed line that holds the command, run as it stands.
printed() { printf '%s\n' "$1" | grep -F -- "$2" | head -1 | sed 's/^ *//'; }
runline() { ( cd "$W" && VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sid-m bash -c "$1" 2>&1 ); }

echo "== the refusal comes before anything is sent =="
brief b-live hop-s "from-session: sid-author"
mail take b-live >/dev/null
out="$(mail reply b-live --done 'frames are in' --ball 'hop-w main session — the photo report, no date')"; rc=$?
says "RED: an outcome that leaves the ball to the main session is refused" "$out" "$SAYS"
says "RED: …naming the ball" "$out" "- [ ] hop-w main session — the photo report, no date"
eq "RED: …with a code that says so" "$rc" "5"
sent b-live-outcome && bad "RED: …nothing sent" "it went" || ok "RED: …nothing sent"
[ -f "$IN/b-live.md" ] && ok "RED: …nothing archived" || bad "RED: …nothing archived" "it moved"
says "…the letter is still this session's" "$(cat "$IN/b-live.md" 2>/dev/null)" "taken: "

echo "== the printed line works as printed, and then the same reply goes =="
line="$(printed "$out" ' step ')"
says "RED: with the author's session there, the line is step" "$line" "step 'b-live' --work 'b-live: the photo report, no date'"
out="$(runline "$line")"
says "RED: …it runs as it stands" "$out" "waits for the user's step"
says "RED: …and carries the line that opens the session" "$(cat "$SI/b-live-step.md" 2>/dev/null)" "--focused 'b-live: the photo report, no date'"
out="$(mail reply b-live --done 'frames are in' --ball 'hop-w main session — the photo report, no date')"
sent b-live-outcome && ok "after the step the same reply goes" || bad "after the step the same reply goes" "$out"
[ -f "$IN/_done/b-live.md" ] && ok "…and archives the brief" || bad "…and archives the brief" "$out"

echo "== no session to go through: the list at HQ =="
brief b-mail
out="$(mail reply b-mail --done x --ball 'hop-w (main session) — Ждёт кода & «вёрстки» $5')"
line="$(printed "$out" ' send ')"
says "RED: a brief written by an intercom session: the line is a letter to the HQ" "$line" "send 'hop-hq' 'b-mail-step'"
out="$(runline "$line")"
sent b-mail-step && ok "RED: …it runs as it stands" || bad "RED: …it runs as it stands" "$line :: $out"
says "RED: …the letter names the brief" "$(cat "$HI/b-mail-step.md" 2>/dev/null)" "hop-w/b-mail"
says "RED: …and the line that opens the session, its quotes whole" "$(cat "$HI/b-mail-step.md" 2>/dev/null)" "vdx ai '$TMP/it'\\''s hop-w' --focused 'b-mail: Ждёт кода & «вёрстки» \$5'"
out="$(mail reply b-mail --done x --ball 'hop-w (main session) — Ждёт кода & «вёрстки» $5')"
sent b-mail-outcome && ok "after it the same reply goes" || bad "after it the same reply goes" "$out"

brief b-hq hop-hq
out="$(mail reply b-hq --done x --ball 'hop-w main session — the page')"
flag="$(printed "$out" '--ball ')"
says "RED: the brief is the HQ's own: the step is an item of the outcome itself" "$flag" "--ball 'the user — open a working session of hop-w: vdx ai "
out="$(runline "bash '$IC' reply b-hq --done x --ball 'hop-w main session — the page' $flag")"
sent b-hq-outcome && ok "RED: …the same reply with it goes" || bad "RED: …the same reply with it goes" "$out"
brief b-line
out="$(mail reply b-line --done x --ball 'hop-w main session — the page' --ball "the user — open it: vdx ai '$W' --focused 'the page'")"
says "RED: the same item sent to one who is not the HQ tells nobody" "$out" "$SAYS"
echo > "$TMP/hq"
brief b-nohq
out="$(mail reply b-nohq --done x --ball 'hop-w main session — the page')"
says "RED: no HQ named: the step goes in the outcome" "$out" "--ball 'the user — open a working session"
out="$(mail reply b-nohq --done x --ball 'hop-w main session — the page' --ball "the user — open it: vdx ai '$W' --focused 'the page'")"
sent b-nohq-outcome && ok "…and with it the reply goes" || bad "…and with it the reply goes" "$out"
brief b-nohq2; printf -- '---\nintercom: v1\nfrom: hop-w\nto: hop-s\ncreated: 2026-10-04T10:00:00Z\nslug: t7\n---\n\nb-nohq2 is taken\n' > "$SI/t7.md"
out="$(mail reply b-nohq2 --done x --ball 'hop-w main session — the page')"
says "RED: …and a letter that names the brief to its sender is not the telling" "$out" "$SAYS"
echo hop-hq > "$TMP/hq"
brief b-told; printf -- '---\nintercom: v1\nfrom: hop-w\nto: hop-hq\ncreated: 2026-10-04T10:00:00Z\nslug: t1\n---\n\nabout hop-w/b-told-2\n' > "$HI/t1.md"
out="$(mail reply b-told --done x --ball 'hop-w main session — the page')"
says "RED: a letter to the HQ about another brief does not count" "$out" "$SAYS"
brief b-chat; printf -- '---\nintercom: v1\nfrom: hop-w\nto: hop-s\ncreated: 2026-10-04T10:00:00Z\nslug: t4\n---\n\nb-chat is taken\n' > "$SI/t4.md"
out="$(mail reply b-chat --done x --ball 'hop-w main session — the page')"
says "RED: nor a letter that names it to one who is not the HQ" "$out" "$SAYS"
brief b-self hop-hq; printf -- '---\nintercom: v1\nfrom: hop-w\nto: hop-hq\ncreated: 2026-10-04T10:00:00Z\nslug: t2\nreply-to: hop-w/b-self\n---\n\npart one of b-self\n' > "$HI/t2.md"
out="$(mail reply b-self --done x --ball 'hop-w main session — the page')"
says "RED: nor an earlier outcome of this brief" "$out" "$SAYS"
brief b-relay-hq; printf -- '---\nintercom: v1\nfrom: hop-w\nto: hop-hq\ncreated: 2026-10-04T10:00:00Z\nslug: t5\nreply-to: hop-w/b-relay-hq\n---\n\nopen a session\n' > "$HI/t5.md"
out="$(mail reply b-relay-hq --done x --ball 'hop-w main session — the page')"
sent b-relay-hq-outcome && ok "RED: a letter to the HQ that continues another's brief is the telling (eval, 2026-12-25)" || bad "RED: a letter to the HQ that continues another's brief is the telling" "$out"
brief b-self-line hop-hq; printf -- '---\nintercom: v1\nfrom: hop-w\nto: hop-hq\ncreated: 2026-10-04T10:00:00Z\nslug: t6\nreply-to: hop-w/b-self-line\n---\n\n- [ ] the user: vdx ai /x --focused y\n' > "$HI/t6.md"
out="$(mail reply b-self-line --done x --ball 'hop-w main session — the page')"
sent b-self-line-outcome && ok "RED: an earlier outcome to the HQ that held the line is too" || bad "RED: an earlier outcome to the HQ that held the line is too" "$out"
brief b-ask hop-s "from-session: sid-author"; printf -- '---\nintercom: v1\nfrom: hop-w\nto: hop-s\ncreated: 2026-10-04T10:00:00Z\nslug: t3\nreply-to: hop-w/b-ask\nask: owner\n---\n\nquestion\n' > "$SI/t3.md"
out="$(mail reply b-ask --done x --ball 'hop-w main session — the page')"
says "RED: nor a question to the user" "$out" "$SAYS"

echo "== a second outcome: the brief is in the archive =="
brief b-arch hop-s "from-session: sid-author"; mkdir -p "$IN/_done"; mv "$IN/b-arch.md" "$IN/_done/"
out="$(mail reply b-arch --done x --ball 'hop-w main session — the page')"
says "RED: refused as well" "$out" "$SAYS"
out="$(runline "$(printed "$out" ' step ')")"
[ -f "$SI/b-arch-step.md" ] && ok "RED: step takes an archived letter" || bad "RED: step takes an archived letter" "$out"
says_not "…and does not say it waits here" "$out" "waits for the user's step"
says_not "…nor writes into its envelope" "$(cat "$IN/_done/b-arch.md")" "deferred:"

echo "== a written-out body, and send --reply-to =="
printf '## Done\n\n- x\n\n## Ball\n\n- [ ] hop-s — the slide; hop-w main session — the page report, no date\n' > "$TMP/body.md"
brief b-body
out="$(mail reply b-body --body "$TMP/body.md")"
says "RED: --body is read the same, the ball second in its item" "$out" "$SAYS"
says "RED: …the topic is that ball's" "$out" "b-body: the page report, no date"
out="$(mail reply b-body --body /dev/stdin < <(cat "$TMP/body.md"))"
says "RED: …a stream too" "$out" "$SAYS"
printf 'All done, first line.\n\n- [ ] hop-s — the slide\n' > "$TMP/clean.md"
out="$(mail reply b-body --body /dev/stdin < <(cat "$TMP/clean.md"))"
says "a clean stream arrives whole after the check" "$(cat "$SI/b-body-outcome.md" 2>/dev/null)" "All done, first line."
brief b-send
out="$(mail send hop-s b-send-out --reply-to hop-w/b-send --body "$TMP/body.md")"; rc=$?
says "RED: an answer by send --reply-to is held too" "$out" "$SAYS"
sent b-send-out && bad "RED: …nothing sent" "it went" || ok "RED: …nothing sent"
out="$(mail send hop-hq b-relay --reply-to hop-w/b-send --body "$TMP/body.md")"
sent b-relay && ok "a relay to a third agent is not an answer" || bad "a relay to a third agent is not an answer" "$out"

echo "== whose ball it is =="
passes "RED: nothing is no ball"                      'hop-w (main session) — ничего'
passes "RED: …nor with a closing clause"              'hop-w main session — nothing; closed'
stops  "nothing in one part, a job in the next"       'hop-s — ничего; hop-w main session — the page report'
stops  "nothing, then a job"                          'hop-w main session — ничего; снять ключ'
stops  "a prohibition is a ball"                      'hop-w main session — ничего не трогать до 05.01'
stops  "RED: a comma before the session"              'hop-w, основная сессия — отчёт'
stops  "RED: another name of the project, in Russian" 'Сайт (рабочая сессия владельца) — отчёт'
stops  "RED: the session in the text"                 'hop-w — правка в основной сессии, срока нет'
stops  "RED: a colon, the owner's session"            "hop-w: the fix in the owner's session"
stops  "RED: a session of the owner in Russian"       'hop-w — правка в сессии владельца'
stops  "RED: the main session alone"                  'Основная сессия — отчёт'
stops  "RED: whoever holds it, the session is ours"   'владелец — открыть рабочую сессию `hop-w` под отчёт'
passes "another project's session"                    'владелец — открыть рабочую сессию hop-s'
passes "…or one whose name begins like ours"          'владелец — открыть рабочую сессию hop-w-2'
passes "another project's main session"               'hop-s, основная сессия — отчёт'
passes "the project itself, no session named"         'hop-w — отчёт'
passes "nobody"                                       'nobody — closed'
passes "an item of the owner's"                       'владелец — слово о кадрах'

echo "== held by something that comes up by itself =="
passes "a queue is the project's own to raise"        'hop-w — правка по очереди основной сессии'
passes "…in English"                                  'hop-w main session — the fix, by its code queue'
brief c-date; crystal '- [ ] the report from `c-date`,
      for the page (due: 2026-12-30)'
out="$(mail reply c-date --done x --ball 'hop-w main session — the report')"
sent c-date-outcome && ok "a dated open item that names the letter: the session start raises it" || bad "a dated open item that names the letter" "$out"
brief c-nodate; crystal '- [ ] the report from `c-nodate` — when: the main session'
out="$(mail reply c-nodate --done x --ball 'hop-w main session — the report')"
says "RED: an item without a date raises nothing — the field case" "$out" "$SAYS"
brief c-closed; crystal '- [x] the report from `c-closed` (due: 2026-12-30)'
out="$(mail reply c-closed --done x --ball 'hop-w main session — the report')"
says "RED: nor a ticked one" "$out" "$SAYS"
brief c-other; crystal '- [ ] the report from `c-other-2` (due: 2026-12-30)'
out="$(mail reply c-other --done x --ball 'hop-w main session — the report')"
says "RED: nor a dated one on another letter" "$out" "$SAYS"

echo "== sessions somebody sits at =="
brief p-1
out="$(plain reply p-1 --done x --ball 'hop-w main session — the report')"
sent p-1-outcome && ok "an ordinary session is not refused" || bad "an ordinary session is not refused" "$out"
brief p-2
printf '#!/bin/sh\ncase "$*" in *@vdx_stays*) echo 1 ;; *) echo "%s" ;; esac\n' stays > "$TMP/bin/tmux"; chmod +x "$TMP/bin/tmux"
out="$( cd "$W" && TMUX=x TMUX_PANE=%1 VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sid-m bash "$IC" reply p-2 --done x --ball 'hop-w main session — the report' 2>&1 )"
sent p-2-outcome && ok "nor an intercom session the user joined" || bad "nor an intercom session the user joined" "$out"
rm -f "$TMP/bin/tmux"

printf '\nintercom-main-ball: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
