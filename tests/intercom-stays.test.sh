#!/bin/bash
# intercom-stays.test.sh — a letter taken elsewhere reaches the session whose last
# answer named it; an intercom session the owner started or joined stays.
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
HOPB="$(cd "$TMP/hop-b" && pwd -P)"   # as the harness writes it: the physical path

echo ""
echo "== a letter taken elsewhere: the session whose last answer named it hears (intercom-stale-mention) =="
# Field case 2026-11-03: «I wait for your word on X», X taken a minute later, and the
# sentence stayed on the owner's screen as a question nobody was asking any more.
rm -f "$SESS"/*.json; rm -rf "${PROJ:?}"/*
hq_sleeper; SMP_PID="$HQ_SLEEPER"
hq_sleeper VDX_FOCUSED=1; SMF_PID="$HQ_SLEEPER"
hq_sleeper VDX_INTERCOM=1; SMM_PID="$HQ_SLEEPER"
trap 'kill "$LIVE_PID" "$SMP_PID" "$SMF_PID" "$SMM_PID" 2>/dev/null; rm -rf "$TMP" "$SOCKS"' EXIT
for s in 1 2 3 4 5; do mksock "$SOCKS/sm$s.sock"; done
mksession sm-said.json  "$SMP_PID" "$HOPB" hop-b-said  idle "$SOCKS/sm1.sock" sid-said
mksession sm-taker.json "$SMP_PID" "$HOPB" hop-b-taker idle "$SOCKS/sm2.sock" sid-taker
mksession sm-other.json "$SMP_PID" "$HOPB" hop-b-other idle "$SOCKS/sm3.sock" sid-other
answer() {  # answer <sessionId> <timestamp> <text> — one answer in that session's transcript
  mkdir -p "$PROJ/sm"
  jq -cn --arg ts "$2" --arg sid "$1" --arg t "$3" \
    '{type:"assistant", timestamp:$ts, sessionId:$sid, message:{role:"assistant", content:[{type:"text", text:$t}]}}' >> "$PROJ/sm/$1.jsonl"
}
sm_letter() { ( cd "$TMP/hop-a" && CLAUDE_CODE_SESSION_ID=self-sid bash "$IC" send hop-b "$1" --body "$B/live.md" >/dev/null 2>&1 ); }
sm_take()   { ( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-taker VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" take "$1" 2>&1 ); }
sm_hear()   { ( cd "$TMP/hop-b" && printf '{"session_id":"%s","transcript_path":"%s"}' "$1" "$PROJ/sm/$1.jsonl" | CLAUDE_CODE_SESSION_ID="$1" TMPDIR="$TMP/hq-tmp" bash "$REM" 2>&1 ); }

stamp sm-said.json idle 1
sm_letter sm-one
answer sid-said "2026-10-04T10:00:00.123Z" "Жду твоего слова по \`sm-one\`."
answer sid-other "2026-10-04T10:00:00.123Z" "Про другое."
out="$(sm_take sm-one)"
says "RED: take names the session whose last answer named the letter" "$out" "the last answer of hop-b-said names \`sm-one\`"
says "RED: …and gives the pointer" "$out" "🗣 intercom: \`sm-one\`, named in your last answer, was taken by"
says "RED: …idle for a minute: the window keeps other letters off that screen, this sentence is on it" "$out" "tell it now"
says_not "…not a session whose last answer did not" "$out" "hop-b-other"
sm_letter sm-two
answer sid-said "2026-10-04T10:01:00Z" "Жду твоего слова по \`sm-two\`."
mkdir -p "$PROJ/sm"; printf '{"type":"user","timestamp":"2026-10-04T10:02:00Z","message":{"role":"user","content":[{"type":"tool_result","content":"x"}]}}\n' >> "$PROJ/sm/sid-said.jsonl"
says "RED: a tool's result is no new turn: the answer still stands" "$(sm_take sm-two)" "the last answer of hop-b-said names \`sm-two\`"
sm_letter sm-turn
answer sid-said "2026-10-04T10:02:10Z" "Жду твоего слова по \`sm-turn\`."
printf '{"type":"user","timestamp":"2026-10-04T10:02:20Z","message":{"role":"user","content":[{"type":"tool_result","content":"x"}]}}\n' >> "$PROJ/sm/sid-said.jsonl"
answer sid-said "2026-10-04T10:02:30Z" "Ещё смотрю."
says "RED: …and a text after it is the same turn: all of it stands on the screen" "$(sm_take sm-turn)" "the last answer of hop-b-said names \`sm-turn\`"
sm_letter sm-three
printf '{"type":"user","timestamp":"2026-10-04T10:03:00Z","turnOrigin":"human","message":{"role":"user","content":"дальше"}}\n' >> "$PROJ/sm/sid-said.jsonl"
answer sid-said "2026-10-04T10:04:00Z" "Про другое."
says_not "RED: a later turn that does not name it: nothing stands" "$(sm_take sm-three)" "hop-b-said"
sm_letter sm-four
answer sid-said "2026-10-04T10:05:00Z" "См. \`sm-four-long\`, и сессия \`hop-b-other\`."
says_not "RED: a longer slug does not name this one" "$(sm_take sm-four)" "🗣"
sm_letter sm-five
answer sid-said "2099-01-01T00:00:00Z" "Письмо \`sm-five\` уже взяли."
says_not "RED: an answer after the take is no stale sentence" "$(sm_take sm-five)" "🗣"
rm -f "$PROJ/sm/sid-said.jsonl"
mksession sm-foc.json  "$SMF_PID" "$HOPB" hop-b-foc  idle "$SOCKS/sm4.sock" sid-foc
mksession sm-mail.json "$SMM_PID" "$HOPB" hop-b-mail idle "$SOCKS/sm5.sock" sid-mail
sm_letter sm-six
answer sid-foc  "2026-10-04T10:06:00Z" "Жду слова по \`sm-six\`."
answer sid-mail "2026-10-04T10:06:00Z" "Жду слова по \`sm-six\`."
out="$(sm_take sm-six)"
says "RED: a focused session hears: the sentence on its screen is its own" "$out" "the last answer of hop-b-foc"
says_not "RED: an intercom session does not: nobody sits at it" "$out" "hop-b-mail"
rm -f "$SESS/sm-foc.json" "$SESS/sm-mail.json" "$PROJ/sm/sid-foc.jsonl" "$PROJ/sm/sid-mail.jsonl"

sm_letter sm-busy
answer sid-said "2026-10-04T10:07:00Z" "Жду слова по \`sm-busy\`."
stamp sm-said.json busy 1
out="$(sm_take sm-busy)"
says "RED: a busy session is not woken" "$out" "Do not wake it: busy"
says_not "…no pointer" "$out" "tell it now"
out="$(sm_hear sid-said)"
says "RED: it hears with the next message" "$out" "\`sm-busy\` — taken by"
says "…as its own sentence, in one line" "$out" "say in one line that it is no longer theirs"
printf '%s' "$out" | jq -e . >/dev/null 2>&1 && ok "…valid hook JSON" || bad "…valid hook JSON" "$out"
printf '{"type":"user","timestamp":"2026-10-04T10:08:00Z","turnOrigin":"human","message":{"role":"user","content":"ну"}}\n' >> "$PROJ/sm/sid-said.jsonl"
says "RED: the owner's message already in the file: the answer before it still counts" "$(sm_hear sid-said)" "\`sm-busy\` — taken by"
answer sid-said "2099-01-01T00:00:00Z" "Письмо \`sm-busy\` взяла другая сессия."
eq "RED: answered since: nothing more, and nothing stored" "$(sm_hear sid-said)" ""
stamp sm-said.json idle 60

sm_letter sm-own
answer sid-taker "2026-10-04T10:09:00Z" "Беру \`sm-own\`."
sm_take sm-own >/dev/null
eq "RED: a letter this session took itself is not stale to it" "$(sm_hear sid-taker)" ""
mksession sm-twin.json "$SMP_PID" "$HOPB" hop-b-taker idle "$SOCKS/sm4.sock" sid-twin
sm_letter sm-twin
answer sid-twin "2026-10-04T10:09:30Z" "Жду слова по \`sm-twin\`."
sm_take sm-twin >/dev/null
says "RED: a namesake of the session that took it hears: one name, two sessions (intercom-session-by-id)" "$(sm_hear sid-twin)" "\`sm-twin\` — taken by"
rm -f "$SESS/sm-twin.json" "$PROJ/sm/sid-twin.jsonl"

rm -f "$PROJ/sm/sid-said.jsonl"
sm_letter sm-note
answer sid-said "2026-10-04T10:10:00Z" "В ящике ждёт \`sm-note\`."
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-taker bash "$IC" pickup sm-note 2>&1 )"
says "RED: archived with no take: the same sentence goes stale" "$out" "the last answer of hop-b-said names \`sm-note\`"
says "…and the archive carries who and when" "$(cat "$VDM_INTERCOM_ROOT/hop-b/_done/sm-note.md")" "taken: "
says "RED: …which a session elsewhere reads, the letter gone from the inbox" "$(sm_hear sid-said)" "\`sm-note\` — taken by"
sm_letter sm-brief
answer sid-said "2026-10-04T10:11:00Z" "Жду слова по \`sm-brief\`."
out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-taker bash "$IC" reply sm-brief --done "готово" --ball "nobody — closed" 2>&1 )"
says "RED: closed by reply with no take: the same" "$out" "the last answer of hop-b-said names \`sm-brief\`"
sm_letter sm-grow
answer sid-said "2026-10-04T10:12:00Z" "Жду слова по \`sm-grow\`."
says "RED: …and promoted with pickup --grow" "$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sid-taker bash "$IC" pickup sm-grow --grow 2>&1 )" "the last answer of hop-b-said names \`sm-grow\`"

mkdir -p "$TMP/hop-b/.claude"
printf '{"intercom": {"arrival-line": false}}\n' > "$TMP/hop-b/.claude/vdm-plugins.json"
eq "intercom.arrival-line: false turns it off" "$(sm_hear sid-said)" ""
rm -rf "$TMP/hop-b/.claude"
kill "$SMP_PID" "$SMF_PID" "$SMM_PID" 2>/dev/null
rm -f "$SESS"/sm-*.json

echo ""
echo "== an intercom session the owner started or joined stays (intercom-session-stays) =="
# vdx 0.48.0: `vdx ai --intercom` from a terminal, or `vdx ai` joining one, marks
# the agent's tmux session with @vdx_stays; one a letter started is not marked. The
# tmux stub answers @vdx_stays from <pane>.stays. DL #4: woken like an HQ session;
# DL #5: the owner sits there, so nothing says nobody does.
mkrepo "$TMP/hop-s" "git@example.com:acme/hop-s.git"
( cd "$TMP/hop-s" && bash "$IC" register --name "hop-s" --describe "stays fixture" >/dev/null 2>&1 )
SI="$VDM_INTERCOM_ROOT/hop-s"
export TMUX_STUB_DIR="$TX"   # unset after the topics section; the stub answers again here
env VDX_INTERCOM=1 TMUX="$TX/sock,4242,0" TMUX_PANE=%21 python3 -c 'import time; time.sleep(1800)' & SS_PID=$!; disown "$SS_PID" 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  { [ -r "/proc/$SS_PID/environ" ] || ps -wwE -p "$SS_PID" -o command= 2>/dev/null | grep -q 'TMUX_PANE=%21'; } && break
  python3 -c 'import time; time.sleep(0.2)'
done
mksession ss.json "$SS_PID" "$TMP/hop-s" hop-s-mail idle "$SOCKS/b.sock" sid-hop-s-mail
jq '.startedAt = 1000' "$SESS/ss.json" > "$TMP/ss.json" && mv "$TMP/ss.json" "$SESS/ss.json"   # for the arrival line
ssend() { ( cd "$TMP/hop-a" && PATH="$TP" CLAUDE_CODE_SESSION_ID=self-sid VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" send hop-s "$@" --waits "the fixture waits" 2>&1 ); }
# sown <pane> <command...> — a command in an intercom session of hop-s, on that pane
# The vdx shim first: a real vdx must never be reached from a fixture.
sown() { local pane="$1"; shift; ( cd "$TMP/hop-s" && PATH="$VX:$TP" VDX_INTERCOM=1 TMUX="$TX/sock,4242,0" TMUX_PANE="%$pane" \
           CLAUDE_CODE_SESSION_ID=sid-hop-s-mail VDM_INTERCOM_NOW="$NOW_EPOCH" "$@" 2>&1 ); }

out="$(ssend ss-plain --body "$B/live.md")"
says "control: unmarked, the intercom session is woken at once, nobody at it" "$out" "nobody sits at it, so it is woken at once"
printf '1\n' > "$TX/panes/21.stays"
out="$(ssend ss-mark --body "$B/live.md")"
says "RED: marked, it is listed as one the owner started or joined" "$out" "hop-s-mail (idle, mail, stays)"
says "RED: …woken at once while idle: its letters are its work" "$out" "→ wake one: hop-s-mail — the intercom session of \`hop-s\`, which the owner started or joined"
says "RED: …with a pointer that says the user is there" "$out" "and the user started or joined it: take it and handle it now"
says_not "…not as one nobody sits at" "$out" "nobody sits at it"
jq '.status = "busy"' "$SESS/ss.json" > "$TMP/ss.json" && mv "$TMP/ss.json" "$SESS/ss.json"
out="$(ssend ss-busy --body "$B/live.md")"
says "RED: busy, it is not woken: the owner is at it" "$out" "do not wake here: the intercom session of \`hop-s\`, hop-s-mail, which the owner started or joined, is busy"
says_not "…nor anybody in its place" "$out" "→ wake one:"
says_not "…nor started again: it is the project's intercom session" "$out" "start it with your shell tool"
jq '.status = "idle"' "$SESS/ss.json" > "$TMP/ss.json" && mv "$TMP/ss.json" "$SESS/ss.json"

printf '1\n' > "$TX/panes/22.stays"
out="$(sown 22 bash -c "printf '{}' | bash '$HOOK'")"
says "RED: the start line keeps its mark for senders elsewhere" "$out" "📮 Intercom session of \`hop-s\`"
says "RED: …and says the user is here" "$out" "the user started or joined this session (@vdx_stays)"
says_not "RED: …not that nobody sits" "$out" "nobody sits at this session"
says_not "RED: …nor to end the session" "$out" "end this session"
says "…a question goes to the user here" "$out" "A question for the user is asked here"
out="$(sown 23 bash -c "printf '{}' | bash '$HOOK'")"
says "control: unmarked, the start line as before" "$out" "nobody sits at this session"

out="$(sown 22 bash "$IC" check)"
says "RED: check says the user is here — the mark may come after the start line" "$out" "👤 The user started or joined this intercom session"
out="$(sown 23 bash "$IC" check)"
says_not "control: unmarked, check says nothing of it" "$out" "👤"

printf -- '---\nintercom: v1\nfrom: hop-a\nto: hop-s\ncreated: 2026-10-04T10:00:00Z\nslug: ss-q\nreply-to: hop-s/ss-gone\nfor-session: sid-long-gone\nask: owner\nstatus: pending\n---\n\n# Question for the user: ставить?\n\nСтавить?\n' > "$SI/ss-q.md"
out="$(sown 22 bash "$IC" check)"
says "RED: a question whose session went is put to the user here" "$out" "❓ a question for the user: put it to them now"
says_not "…not to their list at HQ" "$out" "Nobody sits here"
out="$(sown 23 bash "$IC" check)"
says "control: unmarked, it goes to the list at HQ" "$out" "Nobody sits here"
out="$(sown 22 bash -c "printf '{}' | bash '$HOOK'")"
says "RED: the start line counts the questions for the user" "$out" "❓ 1 of them: question(s) for the user"
rm -f "$SI/ss-q.md"

out="$(sown 22 bash "$IC" send hop-a ss-out --waits "the fixture waits" --body "$B/live.md")"
eq "RED: its letter still counts as a link between agents" "$(grep -c '^session: mail$' "$VDM_INTERCOM_ROOT/hop-a/ss-out.md")" "1"
eq "RED: …and names its session, so an answer finds it" "$(grep '^from-session:' "$VDM_INTERCOM_ROOT/hop-a/ss-out.md")" "from-session: sid-hop-s-mail"
out="$(sown 23 bash "$IC" send hop-a ss-out2 --waits "the fixture waits" --body "$B/live.md")"
eq "control: unmarked, no session named" "$(grep -c '^from-session:' "$VDM_INTERCOM_ROOT/hop-a/ss-out2.md")" "0"
out="$( cd "$TMP/hop-a" && PATH="$TP" CLAUDE_CODE_SESSION_ID=self-sid VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" ask ss-out --question "Ставить?" 2>&1 )"; rc=$?
eq "RED: a question on its letter goes back to it" "$rc" "0"
[ -f "$SI/ss-out-ask.md" ] && ok "…as a letter in its inbox" || bad "…as a letter in its inbox" "$out"
out="$( cd "$TMP/hop-a" && PATH="$TP" CLAUDE_CODE_SESSION_ID=self-sid VDM_INTERCOM_NOW="$NOW_EPOCH" bash "$IC" ask ss-out2 --question "Ставить?" 2>&1 )"; rc=$?
eq "control: on an unmarked one's letter, the way to the list at HQ" "$rc" "3"

out="$( cd "$TMP/hop-s" && printf '{"session_id":"sid-hop-s-mail"}' | PATH="$TP" VDX_INTERCOM=1 TMUX="$TX/sock,4242,0" TMUX_PANE=%22 \
        CLAUDE_CODE_SESSION_ID=sid-hop-s-mail TMPDIR="$TMP/arr-tmp" bash "$REM" 2>&1 )"
says "RED: a letter that waited for the user reaches them in the arrival line" "$out" "ss-out-ask"

for s in ss-plain ss-mark ss-busy; do sown 22 bash "$IC" pickup "$s" >/dev/null; done
sown 22 bash "$IC" pickup ss-out-ask --forwarded "the fixture's list" >/dev/null   # a question with no answer
: > "$TMP/vdx.log"
out="$(sown 22 bash "$IC" close)"; rc=$?
eq "close in a marked session runs" "$rc" "0"
says "RED: …and promises no end: the session stays" "$out" "this session stays, the user started or joined it"
says "…while vdx still gets the count" "$(cat "$TMP/vdx.log")" "ai --close --waiting 0"
out="$(sown 23 bash "$IC" close)"
says_not "control: unmarked, close as before" "$out" "this session stays"
kill "$SS_PID" 2>/dev/null
rm -f "$SESS/ss.json" "$TX/panes/21.stays" "$TX/panes/22.stays"
unset TMUX_STUB_DIR

ic_done
