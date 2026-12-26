#!/bin/bash
# intercom-race.test.sh — one letter taken on two machines before their marks met
# (docs/tasks/intercom-take-race): whose it is, when the other session hears of it,
# what `check` and `pickup` do with the files sync leaves, and `send` that starts no
# second intercom session of a project.
#
# The other machine is files: a mark in its name, a `.sync-conflict-` copy, an archived
# twin, a transcript whose start line names it. What sync does by itself is written here
# by hand, in the shapes of the three field cases.
#
# Run: bash tests/intercom-race.test.sh   (exit 0 = all pass)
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
IC="$SCRIPTS/intercom.sh"; MID="$SCRIPTS/intercom-midturn.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "did not mention: $3"$'\n'"      got: $2" ;; esac; }
says_not() {
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there; assert silence instead"; return; }
  case "$2" in *"$3"*) bad "$1" "should not mention: $3"$'\n'"      got: $2" ;; *) ok "$1" ;; esac
}
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
command -v jq >/dev/null 2>&1 || { echo "intercom-race: jq is required" >&2; exit 1; }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t race)"; TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" TMPDIR="$TMP/tmpdir" VDM_INTERCOM_ROOT="$TMP/store" CLAUDE_CONFIG_DIR="$TMP/cfg"
export VDM_INTERCOM_SYNC_CHECK=off   # nor this machine's Syncthing
SESS="$CLAUDE_CONFIG_DIR/sessions"
mkdir -p "$HOME" "$TMPDIR" "$VDM_INTERCOM_ROOT/_registry" "$SESS" "$TMP/bin"
printf '#!/bin/sh\necho "vdx 0.85.0"\n' > "$TMP/bin/vdx"; chmod +x "$TMP/bin/vdx"
export PATH="$TMP/bin:$PATH"
machine="$( { scutil --get LocalHostName 2>/dev/null || hostname -s 2>/dev/null || echo localhost; } \
  | LC_ALL=C tr '[:upper:]' '[:lower:]' | sed -e 's|[^a-z0-9._-]|-|g' -e 's|-\{2,\}|-|g' -e 's|^-||' -e 's|-$||')"

for p in hop-a hop-b; do
  mkdir -p "$TMP/$p"; git -C "$TMP/$p" init -q
  git -C "$TMP/$p" remote add origin "git@example.com:acme/$p.git"
  ( cd "$TMP/$p" && bash "$IC" register --name "$p" --describe "fixture $p" >/dev/null 2>&1 )
  mkdir -p "$VDM_INTERCOM_ROOT/$p/_done"
done
IN="$VDM_INTERCOM_ROOT/hop-b"
utc() { date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }
NOW="$(date +%s)"
EARLY="$(utc $((NOW - 60)))"; LATE="$(utc $((NOW + 3600)))"
# letter <file> <slug> <extra envelope lines> [<body>] — moved in, as sync does.
letter() {
  { printf -- '---\nintercom: v1\nfrom: hop-a\nto: hop-b\ncreated: 2026-11-16T21:00:00Z\nslug: %s\nwaits: "x"\nstatus: %s\n' "$2" "${5:-pending}"
    [ -z "$3" ] || printf '%s\n' "$3"
    printf -- '---\n\n# Letter %s\n\n%s\n' "$2" "${4:-the body}"; } > "$1.tmp"
  mv "$1.tmp" "$1"
}
session() {
  jq -n --arg s "$1" --argjson p $$ --arg cwd "$TMP/hop-b" \
    '{pid:$p, sessionId:$s, cwd:$cwd, name:$s, kind:"interactive", status:"busy"}' > "$SESS/$1.json"
}
b() { ( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID="$SID" bash "$IC" "$@" 2>&1 ); }
hook() {  # hook [<event>] — the mid-turn hook of session $SID, one its owner sits at
  jq -cn --arg s "$SID" --arg e "${1:-PostToolBatch}" '{session_id:$s, hook_event_name:$e, tool_name:"Bash"}' \
    | ( cd "$TMP/hop-b" && CLAUDE_PROJECT_DIR="$TMP/hop-b" bash "$MID" 2>&1 )
}
ctx() { printf '%s' "$1" | jq -r '.hookSpecificOutput.additionalContext // .reason // empty' 2>/dev/null; }
clean() { rm -f "$IN"/*.md "$IN/_done"/*.md; rm -rf "$TMPDIR"/vdm-intercom-*; }
mark() { sed -n 's/^taken: //p' "$1"; }
SID=sb; session sb
CONF=sync-conflict-20261116-163122-ABCDEFG

echo "== case 2026-11-03, 11-16: both took it, sync split the file =="
# The later mark sits in the letter, the earlier in the copy, as in every case measured.
split() {  # split <slug> <mark in the letter> <mark in the copy>
  letter "$IN/$1.md" "$1" "taken: $2"; letter "$IN/$1.$CONF.md" "$1" "taken: $3"
}
letter "$IN/lose.md" lose ""
b take lose >/dev/null; mine="$(mark "$IN/lose.md")"
eq "alone with it: the hook is silent" "$(hook)" ""
split lose "$mine" "far/other session:zz $EARLY"
out="$(hook)"
says "RED: the later session hears at its next call that the letter is another's" "$(ctx "$out")" '`lose`: far/other has it'
says "…and is told to stop" "$(ctx "$out")" "Stop work on a letter this session took"
touch "$IN"; eq "RED-guard: once" "$(hook)" ""
rm -rf "$TMPDIR"/vdm-intercom-*
says "RED: …by its mark alone, with the list of taken letters out of reach (a sandbox)" "$(ctx "$(hook)")" '`lose`: far/other has it'
says "RED: take refuses it, by the mark in the copy" "$(b take lose)" "is taken by far/other"
says "RED: …reply too, whose own mark is in the letter" "$(b reply lose --done x --ball 'nobody — closed')" "is taken by far/other"
[ -f "$IN/lose.md" ] && [ -f "$IN/lose.$CONF.md" ] && ok "RED: …and the later session writes nothing there" || bad "RED: …and the later session writes nothing there" "$(ls "$IN")"

clean; letter "$IN/keep.md" keep ""
b take keep >/dev/null; mine="$(mark "$IN/keep.md")"
split keep "far/other session:zz $LATE" "$mine"
eq "RED-guard: the earlier session, its mark only in the copy, hears nothing" "$(hook)" ""
out="$(b check)"
says "RED: check says one letter, two marks" "$out" "one letter, two marks"
says "…names both, the earlier first" "$out" "at ${mine##* }; far/other at $LATE"
says_not "RED: …and no second letter" "$out" "a second letter that got the name"
out="$(b reply keep --done x --ball 'nobody — closed')"
says "RED: the earlier session replies" "$out" "the brief is archived"
eq "RED: …the copy goes with the letter" "$(ls "$IN" | tr '\n' ' ')" "_done "
eq "RED: …and the archive says who did it" "$(mark "$IN/_done/keep.md")" "$mine"

clean; letter "$IN/nl.md" nl ""; letter "$IN/nl.sync-conflict-"$'\n'"victim.md" nl ""; printf 'keep me\n' > "$TMP/hop-b/victim.md"
b take nl >/dev/null; b pickup nl >/dev/null
[ -f "$TMP/hop-b/victim.md" ] && ok "RED-guard: a line break in a copy's name removes no other file" || bad "RED-guard: a line break in a copy's name removes no other file"
clean; T="$(utc "$NOW")"
split tie "far/aa session:zz $T" "near/bb session:yy $T"
out="$(b take tie)"; split tie "near/bb session:yy $T" "far/aa session:zz $T"
says "one second for both: the same holder…" "$out" "is taken by far/aa"
says "RED: …whichever file its mark is in" "$(b take tie)" "is taken by far/aa"

clean; letter "$IN/forced.md" forced ""; b take forced >/dev/null
letter "$IN/forced.md" forced "taken: far/other session:zz $LATE"
says "RED: taken over with --force elsewhere: no copy, and the session hears" "$(ctx "$(hook)")" '`forced`: far/other has it'
clean; letter "$IN/back.md" back ""; b take back >/dev/null; b release back >/dev/null
letter "$IN/back.md" back "taken: far/other session:zz $LATE"
eq "RED-guard: one it gave back is not its loss" "$(hook)" ""
clean; letter "$IN/stop.md" stop ""; b take stop >/dev/null; letter "$IN/stop.md" stop "taken: far/other session:zz $LATE"
eq "RED: at the end of the turn too" "$(hook Stop | jq -r .decision)" "block"

echo "== case 2026-11-09: a mark here against an archive there =="
clean; letter "$IN/ghost.md" ghost ""; b take ghost >/dev/null
letter "$IN/_done/ghost.md" ghost "taken: far/other session:zz $LATE" "the body" done
touch "$IN"; says "RED: the session hears it is closed" "$(ctx "$(hook)")" '`ghost`: closed already by far/other'
out="$(b reply ghost --done x --ball 'nobody — closed')"
says "RED: …and its reply does not go" "$out" "was closed by far/other while you had it"
eq "…nothing sent" "$(ls "$VDM_INTERCOM_ROOT/hop-a" | grep -c ghost)" "0"
out="$(b check)"
says "RED: check calls the file a leftover" "$out" "closed already — by far/other"
says_not "…and offers no take" "$out" "take before work"
SID=other-here; session other-here
says "RED: another session's take is refused" "$(b take ghost)" "is closed already"
out="$(b pickup ghost)"
says "RED: pickup clears it with no --force, though the mark is another session's" "$out" "was closed already"
eq "RED: …one archived copy, not two" "$(ls "$IN" "$IN/_done" | grep -c ghost)" "1"
SID=sb
clean; letter "$IN/gone.md" gone ""; b take gone >/dev/null; rm "$IN/gone.md"
letter "$IN/_done/gone.md" gone "taken: far/other session:zz $LATE" "the body" done
says "RED: the archive won and the file is gone here: heard all the same" "$(ctx "$(hook)")" '`gone`: closed already'
clean; letter "$IN/edited.md" edited "" "the body, edited here"
letter "$IN/_done/edited.md" edited "" "the body" done
says_not "RED-guard: another body is another letter: not a leftover" "$(b check)" "closed already"
b pickup edited >/dev/null
eq "RED-guard: …and pickup archives it, losing nothing" "$(ls "$IN/_done" | grep -c edited)" "2"
clean; letter "$IN/two.md" two "" "first"; letter "$IN/two.$CONF.md" two "" "second"
says "a copy with another body stays a second letter" "$(b check)" "a second letter that got the name \`two\`"
clean; letter "$IN/mailed.md" mailed ""; cp "$IN/mailed.md" "$IN/_done/"
out="$( cd "$TMP/hop-b" && VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID=sb bash "$IC" check 2>&1 )"
says "RED: in an intercom session a leftover is no work" "$out" "0 open of 1"
says "…and its clearing is named" "$out" "pickup mailed"
clean; letter "$IN/noted.md" noted "deferred: $EARLY waits for the deploy"
says "RED: take names the note another session released it with" "$(b take noted)" "waits for the deploy"

echo "== case 2026-11-16: send, and an intercom session at work on the other machine =="
PROJ="$CLAUDE_CONFIG_DIR/projects/$(printf '%s' "$TMP/hop-b" | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$PROJ"
# From the clock of now, not of the suite's start: under a commit's load the suite ran past
# a minute, and "5 min ago" was printed as 6 (2026-12-24). An age the output is matched
# against is given in hours where the window allows it.
ago() { utc $(( $(date +%s) - $1 * 60 )); }
transcript() {  # transcript <minutes ago> [<last record>] [<vdx mark>]
  { printf '{"type":"attachment","cwd":"%s","timestamp":"%s","attachment":{"type":"hook_success","hookEvent":"SessionStart","stdout":"[intercom] 🪪 You are `hop-b` on `farbox`%s. 📮 Intercom session"}}\n' "$TMP/hop-b" "$(ago "$1")" "${3- (vdx \`far\`)}"
    printf '{"type":"user","cwd":"%s","timestamp":"%s","text":"%s"}\n' "$TMP/hop-b" "$(ago "$1")" "${2:-working}"; } > "$PROJ/s-far.jsonl"
}
send() { local n; n="$(ls "$IN" | wc -l | tr -d ' ')"; printf 'body\n' > "$TMP/body.md"; ( cd "$TMP/hop-a" && bash "$IC" send hop-b "s$n" --title t --body "$TMP/body.md" --waits "my work" 2>&1 ); }
HERE="vdx ai --intercom --detach '$TMP/hop-b'"
transcript 3; out="$(send)"
says "RED: it is named" "$out" "the intercom session of \`hop-b\` was active "
says "…with its machine" "$out" " min ago on \`farbox\`"
says "RED: the command goes to that machine first, here only if it fails" "$out" "vdx ai@far '$TMP/hop-b' --intercom --detach; case \$? in 0|3|5) ;; *) $HERE ;; esac"
says_not "…no plain start here" "$out" "is live here — start it"
says "RED: sent says the same" "$( cd "$TMP/hop-a" && bash "$IC" sent 2>&1)" "no second one here; with your shell tool: vdx ai@far"
transcript 16; says "RED-guard: 16 min of silence: started here" "$(send)" "is live here — start it with your shell tool now: $HERE"
transcript 3 "📮 intercom: inbox handled — 0 letter(s) left for the owner: vdx ai --close --waiting 0"
says "RED-guard: one that closed itself: started here" "$(send)" "is live here — start it with your shell tool now: $HERE"
transcript 3 "" ""; says "RED-guard: one with no vdx host to ask: started here" "$(send)" "is live here — start it with your shell tool now: $HERE"
# The printed line, run: what each answer of the other machine leads to.
transcript 3; cmd="$(send | sed -n 's/.*with your shell tool, now: //p')"
for rc in 0 3 5 4 255; do
  printf '#!/bin/sh\necho "$@" >> "%s"\ncase "$1" in ai@*) exit %s ;; esac\n' "$TMP/ran" "$rc" > "$TMP/bin/vdx"; : > "$TMP/ran"
  sh -c "$cmd"
  case "$rc" in 0|3|5) want=1 ;; *) want=2 ;; esac
  eq "exit $rc there: $want start(s)" "$(grep -c . "$TMP/ran")" "$want"
done

echo "== a letter back after its archive (letter-back-after-archive) =="
# Sync brings a file back beside its archived copy. The body the same: closed, no work,
# and nobody is raised for it. The body another: the lines added since are nowhere else.
back() {  # back <slug> <body here> <body archived> [<extra envelope lines here>] [<mark in the archive>]
  letter "$IN/_done/$1.md" "$1" "taken: ${5:-far/other session:zz $EARLY}" "$3" done
  letter "$IN/$1.md" "$1" "${4:-}" "$2"
}
a() { ( cd "$TMP/hop-a" && bash "$IC" "$@" 2>&1 ); }
clean; back grown $'line one\nline two, new' "line one"
out="$(b check)"
says "RED: check: it came back with new text" "$out" "came back with new text"
says "RED: …who closed the earlier text and where it lies" "$out" "by far/other, taken $EARLY, archived in $IN/_done/grown.md"
says "RED: …and the line that shows what is new" "$out" "diff '$IN/_done/grown.md' '$IN/grown.md'"
says "…it is work: take is offered" "$out" "take before work: /vdm:intercom take grown"
out="$(b take grown)"
says "RED: take passes and says the same" "$out" "came back with new text"
says "…the letter is taken" "$out" "grown taken by"
says "RED: pickup names the earlier text in the archive" "$(b pickup grown)" "came back with new text"
eq "…both texts are kept" "$(ls "$IN/_done" | grep -c grown)" "2"
eq "RED: …the archived letter is not touched" "$(tail -1 "$IN/_done/grown.md")" "line one"
letter "$IN/grown.md" grown "" $'line one\nline two, new\nline three'
last="$(ls "$IN"/_done/grown.[0-9]*.md)"
cp "$IN/_done/grown.md" "$IN/_done/grown.1000000000.md"; touch -t 202001010000 "$IN/_done/grown.md" "$IN/_done/grown.1000000000.md"
says "RED: a third text is compared with the last one archived" "$(b check)" "diff '$last' '$IN/grown.md'"
clean; letter "$IN/_done/name.md" name "" "an old one" done
sed 's/21:00:00Z/22:00:00Z/' "$IN/_done/name.md" > "$TMP/n"; sed 's/an old one/a new one/' "$TMP/n" > "$IN/name.md"
says_not "RED-guard: a namesake written at another time did not come back" "$(b check)" "came back"
clean; back marked $'one\ntwo' one "taken: far/other session:zz $EARLY"
out="$(b check)"
says "RED: the mark that came back with it closed the earlier text and holds nothing" "$out" "take before work: /vdm:intercom take marked"
b take marked >/dev/null
says "RED: …the take writes a mark of its own" "$(mark "$IN/marked.md")" "session:sb"
says "…and that one holds" "$(SID=other-here; b take marked)" "is taken by"
clean; back mineback $'one\ntwo' one "taken: here/sb session:sb $EARLY" "here/sb session:sb $EARLY"
b take mineback >/dev/null
says_not "RED: …its own earlier mark is written anew too" "$(mark "$IN/mineback.md")" "$EARLY"

clean; letter "$IN/st.md" st "" $'text\nstatus: pending\nend'; b pickup st >/dev/null
eq "RED: the archive changes the envelope's status, not a line of the body" "$(grep -c '^status: pending$' "$IN/_done/st.md")" "1"

echo "-- who else reads the inbox: a copy with the same body raises nobody"
clean; back copyb same same "topic: \"T one\""
eq "RED: check --count does not count it" "$(b check --count)" "0"
says "RED-guard: check still names it, to be cleared" "$(b check)" "closed already"
says "RED: …its head line tells the two apart" "$(b check)" "0 pending message(s) for \`hop-b\`, and 1 closed already, to clear"
says "RED: whoami does not count it" "$(b whoami)" "(0 pending)"
says "RED: the sender's sent takes it for picked up" "$(a sent)" "every letter it sent has been picked up"
says "RED: waits refuses: nobody to reach" "$(a waits hop-b/copyb "my work")" "closed already"
says "RED: topic refuses: nothing to route" "$(a topic hop-b/copyb "T two")" "closed already"
START="$SCRIPTS/intercom-identity-check.sh"
start() { printf '{"session_id":"%s"}' "$SID" | ( cd "$TMP/hop-b" && bash "$START" 2>&1 ); }
says_not "RED: the start line does not count it" "$(start)" "pending message(s) in your inbox"
letter "$IN/real.md" real ""
says "RED-guard: a letter beside it is counted" "$(start)" "1 pending message(s)"
rm "$IN/real.md"
lib() { ( cd "$TMP/hop-b" && . "$SCRIPTS/intercom-common.sh" && "$@" ); }
eq "RED: nor among the letters on a topic" "$(lib intercom_topic_letters hop-b "T one")" ""
eq "RED: nor in the work of an HQ session" "$(lib intercom_hq_work hop-b)" "0"
clean; back fored same same "for-session: sb"
eq "RED: the mid-turn hook of an intercom session does not bring it" "$(export VDX_INTERCOM=1; hook)" ""
clean; back fored $'same\nnew' same "for-session: sb"
says "RED-guard: with new text it does" "$(ctx "$(export VDX_INTERCOM=1; hook)")" '`fored`'
printf '{"pid":%s,"sessionId":"sb","cwd":"%s","name":"sb","status":"busy","startedAt":1000}' "$$" "$TMP/hop-b" > "$SESS/sb.json"
arrive() { rm -rf "$TMPDIR"/vdm-intercom-*; printf '{"session_id":"sb","prompt":"x"}' | ( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sb bash "$SCRIPTS/intercom-reminder.sh" 2>&1 ); }
clean; back arr same same; eq "RED: the arrival line does not name it" "$(arrive)" ""
letter "$IN/real.md" real ""; out="$(arrive)"
says "…a letter beside it is named" "$out" '`real`'
says_not "RED: …and it still is not" "$out" '`arr`'
clean; back arr $'same\nnew' same; says "RED-guard: with new text it does" "$(arrive)" '`arr`'
session sb
clean; letter "$IN/brief.md" brief ""; back corr same same "reply-to: hop-b/brief"
says_not "RED: take names no continuation that is closed" "$(b take brief)" "corr"

echo "-- a ball is looked up by the letter's slug, not by its file name"
W="$TMP/hop-b/docs/tasks/w"; mkdir -p "$W"
crystal() { printf -- '---\ntitle: w\nslug: w\nstatus: in-progress\n---\n\n# w\n\n%s\n' "$1" > "$W/workitem.md"; }
clean; crystal "grown from hop-b/_done/balled"
letter "$IN/_done/balled.1790000000.md" balled "reply-to: hop-a/x" "- [ ] hop-b — count the crates ⏰ 2026-12-30" done
eq "RED: held: the crystal names the slug, the file is stamped" "$(lib intercom_held_balls hop-b)" ""
crystal "grown from hop-b/_done/balled.1790000000"
eq "RED-guard: held by the file's own name too" "$(lib intercom_held_balls hop-b)" ""
crystal "nothing of it"
says "RED-guard: named by neither, the ball is named, with the reference that opens the letter" "$(lib intercom_held_balls hop-b)" "hop-b/balled.1790000000"$'\t'"count the crates"
letter "$IN/_done/balled.1790000000.md" balled "" "- [ ] hop-b — count the crates ⏰ 2026-12-30" done
printf -- '---\nintercom: v1\nfrom: hop-b\nto: hop-a\ncreated: 2026-11-16T22:00:00Z\nslug: balled-outcome\nreply-to: hop-b/balled\nstatus: done\n---\n\n# o\n' > "$VDM_INTERCOM_ROOT/hop-a/_done/balled-outcome.md"
eq "RED: held: the outcome of that slug has gone" "$(lib intercom_held_balls hop-b)" ""
rm -rf "$TMP/hop-b/docs" "$VDM_INTERCOM_ROOT/hop-a"/*.md "$VDM_INTERCOM_ROOT/hop-a/_done"/*.md

echo "== the topic of a focused session on the other machine (intercom-topic-other-machine) =="
# Its topic comes with the transcript, which sync brings: vdx's line at each message of
# the user's, this plugin's start line before the first one. The records' shapes are those
# of a transcript of 2026-12-24.
far() {  # far <minutes ago> <topic at the start> [<topic at a later message>] [<last record>] [<machine>]
  local when; when="$(ago "$1")"
  jq -cn --arg c "$TMP/hop-b" --arg t "$when" --arg m "${5:-farbox}" --arg a "$2" --arg b "${3:-}" --arg s "${4:-}" '
    def hook($e): {type:"attachment", cwd:$c, timestamp:$t, attachment:{type:"hook_success", hookEvent:$e}};
    def ctx($e; $x): {type:"attachment", cwd:$c, timestamp:$t, attachment:{type:"hook_additional_context", hookEvent:$e, content:[$x]}};
    ("[intercom] 🪪 You are `hop-b` on `" + $m + "`. 🔇 Focused session on «" + $a + "»: mail is not shown here") as $start
    | (hook("SessionStart") | .attachment.stdout = $start), ctx("SessionStart"; $start),
      (if $b == "" then empty else ctx("UserPromptSubmit"; "vdx ai: the topic of this focused session is «" + $b + "»\n· Keep the conversation in it.") end),
      {type:"assistant", cwd:$c, timestamp:$t, message:{content:[{type:"text", text:"the topic of this focused session is «quoted»"}]}},
      (if $s == "" then empty else {type:"user", cwd:$c, timestamp:$t, message:{role:"user", content:[{tool_use_id:"t", type:"tool_result", content:$s, is_error:false}]}} end)
  ' > "$PROJ/f-far.jsonl"
}
rm -f "$PROJ/s-far.jsonl"; printf '#!/bin/sh\necho "vdx 0.85.0"\n' > "$TMP/bin/vdx"
T='ревью "A\B"'
topical() { clean; letter "$IN/tl.md" tl "topic: \"$T\""; }
topical; far 190 "$T"
out="$(b check)"
says "RED: check: it is that session's, with its machine" "$out" "on the topic «${T}» of a focused session on \`farbox\`, active 3 h ago"
says_not "RED: …no take offered" "$out" "take before work"
for v in take pickup "reply tl --done x --ball y" release; do
  case "$v" in reply*) out="$(b $v)" ;; *) out="$(b "$v" tl)" ;; esac
  says "RED: ${v%% *} refuses it" "$out" "on \`farbox\`, active 3 h ago — the letter is that session's"
done
[ -f "$IN/tl.md" ] && ok "RED: …and it stays in the inbox" || bad "RED: …and it stays in the inbox"
eq "RED: to close and open-set it is a topic's letter, not open" "$(lib intercom_letter_kind "$IN/tl.md" hop-b)" "topic"
eq "RED: …not the HQ session's work" "$(lib intercom_hq_work hop-b)" "0"
out="$(a sent)"
says "RED: sent: it cannot be woken from here" "$out" "it cannot be woken from here"
says_not "RED: …and starts no intercom session" "$out" "--intercom"
printf 'body\n' > "$TMP/body.md"
out="$(a send hop-b tl2 --title t --body "$TMP/body.md" --topic "$T" --waits "my work")"
says "RED: send says whose it is" "$out" "a focused session of \`hop-b\` on \`farbox\`"
says_not "RED: …and starts none either" "$out" "vdx ai --intercom"
out="$(a topic hop-b/tl2 "$T")"
says "RED: topic says the same" "$out" "on \`farbox\`"
says "RED: topics names it" "$(a topics hop-b)" "on \`farbox\`, active 3 h ago — «${T}»"
ln -s hop-b "$TMP/hop-b-link"; R="$VDM_INTERCOM_ROOT/_registry/hop-b.json"; cp "$R" "$TMP/reg"
jq --arg p "$TMP/hop-b-link" '.paths += [$p]' "$TMP/reg" > "$R"
eq "RED: …once, for a project registered under two paths of one folder" "$(a topics hop-b | grep -c farbox)" "1"
cp "$TMP/reg" "$R"
says "--force is the way past it" "$(b take tl --force)" "tl taken by"
topical; rm "$PROJ/f-far.jsonl"; b take tl >/dev/null; far 5 "$T"
says "RED: taken here before that session came to the topic: it goes on here" "$(b release tl)" "tl released"
topical; far 5 "something else" "$T"; says "RED: the topic of the last message counts" "$(b check)" "on \`farbox\`"
topical; far 5 "$T" "something else"; says "RED-guard: …not the one it left" "$(b check)" "take before work"
topical; far 5 "$T" "" "✓ hop-b@far %1: the focused session closes in 2 s"
says "RED-guard: one that closed itself holds nothing" "$(b check)" "take before work"
topical; far 721 "$T"; says "RED-guard: 12 hours of silence: nobody's" "$(b check)" "take before work"
topical; far 5 "$T" "" "" "$machine"; says "RED-guard: one of this machine that is not live: nobody's" "$(b check)" "take before work"
rm -f "$PROJ/f-far.jsonl"

echo "== a letter that became another session's after its take (intercom-release-own-mark) =="
# Field cases 2026-11-06, 11-09: an intercom session took the answer to a session silent
# past the window, that session came back a minute later, and the mark could not be taken
# off: `release` refused as `pickup` did, and the letter lay taken, worked by nobody.
revive() {  # revive <away|live> — the session the letter answers is back
  case "$1" in
    away) transcript 5 ;;
    live) session s-far ;;
  esac
}
unrevive() { rm -f "$PROJ/s-far.jsonl" "$SESS/s-far.json"; }
im() { ( cd "$TMP/hop-b" && VDX_INTERCOM=1 CLAUDE_CODE_SESSION_ID="$SID" bash "$IC" "$@" 2>&1 ); }
printf '#!/bin/sh\necho "vdx $*"\n' > "$TMP/bin/vdx"
for w in away live; do
  if [ "$w" = away ]; then whose="answers a letter of a session on \`farbox\`"; else whose="answers a letter of the session s-far, live here"; fi
  unrevive; clean; letter "$IN/own.md" own $'for-session: s-far\nreply-to: hop-a/asked'
  says "$w: gone, the letter is an ordinary one and is taken" "$(b take own)" "own taken by"
  revive "$w"
  out="$(b pickup own)"
  says "RED-guard: $w: pickup refuses, its own mark or not" "$out" "$whose"
  says "RED: $w: …and names the way back" "$out" "Your mark on it comes off with: intercom release own (no --note)"
  says "RED: $w: reply says the same" "$(b reply own --done x --ball 'nobody — closed')" "comes off with: intercom release own"
  says "RED-guard: $w: release --note refuses" "$(b release own --note "waits")" "release: 'own' $whose"
  [ -n "$(mark "$IN/own.md")" ] && ok "…and changes nothing" || bad "…and changes nothing"
  out="$(b check)"
  says "RED: $w: check says whose it is now, and the way back" "$out" "no longer yours — it $whose"
  says "RED: $w: …as a command" "$out" "before any work: /vdm:intercom release own"
  out="$(im check)"
  says "RED: $w: the work list too" "$out" "\`own\` $whose"
  says_not "RED: $w: …not among those to reply to" "$out" "Taken by this session: own"
  out="$(im close)"
  says "RED: $w: close does not call it the owner's, and names the way back" "$out" "intercom release own"
  says_not "RED: $w: …and does not end the session on it" "$out" "vdx ai --close"
  SID=other-here; says "RED-guard: $w: another session's mark: release refuses" "$(b release own)" "is taken by"; SID=sb
  out="$(b release own)"
  says "RED: $w: release of its own mark passes" "$out" "own released"
  says "RED: $w: …and says whose the letter is" "$out" "$whose"
  says_not "RED: $w: …not that the next session takes it" "$out" "nobody's again"
  eq "RED: $w: …the mark is gone" "$(mark "$IN/own.md")" ""
  says "RED: $w: …and close passes, nothing left for the owner" "$(im close)" "0 letter(s) left for the owner"
  out="$(b release own)"
  says "RED-guard: $w: release with no mark on another's letter refuses" "$out" "release: 'own' $whose"
  says_not "RED-guard: $w: …and speaks of no mark of its own" "$out" "Your mark on it"
done
unrevive; clean; letter "$IN/own.md" own ""; b take own >/dev/null
says_not "RED-guard: a letter still its own: check offers no way back" "$(b check)" "no longer yours"
says "RED-guard: …the work list keeps it" "$(im check)" "Taken by this session: own"
says "RED-guard: …close counts it for the owner" "$(im close)" "1 letter(s) left for the owner"
says "RED-guard: …release gives it to anybody" "$(b release own)" "nobody's again"
topical; b take tl >/dev/null; far 5 "$T"
says_not "RED-guard: taken before the far session came to the topic: the work goes on" "$(b check)" "no longer yours"
says "RED: …given back, it is that session's" "$(b release tl)" "on \`farbox\`"
rm -f "$PROJ/f-far.jsonl"

echo "== the other machine's version is still on its way (intercom-take-race, DL #5) =="
# Field case 2026-12-07: a letter taken on one machine lay untaken on the other for more
# than a quarter of an hour, `check` offered it, and the work was done twice. Syncthing had
# announced the newer version all along. The machines agent's command answers here by a
# stub, in the shape the real one prints (`--json`, 2026-12-26).
SY="$TMP/sync"; mkdir -p "$SY"; export SY
cat > "$SY/ask" <<'STUB'
#!/bin/bash
# <mode> <letter coming> <when it was changed> in $SY/say
echo "$*" >> "$SY/calls"
IFS='|' read -r mode what when by < "$SY/say"
[ "$1" = --json ] || exit 64
shift
case "$mode" in
  hang) sleep 60 & echo $! > "$SY/child"; wait ;;
  crash) echo "Traceback (most recent call last):" >&2; exit 1 ;;
  text) echo "✓ caught up"; exit 0 ;;
  noanswer) echo '{"paths": [], "folders": {}, "error": "no answer", "exit": 3}'; exit 3 ;;
  paused) printf '%s\n' "$@" | jq -Rn '{paths: [inputs | {path: ., verdict: "unknown", detail: "paused", folder: "f"}], exit: 3}'; exit 3 ;;
  outside) printf '%s\n' "$@" | jq -Rn '{paths: [inputs | {path: ., verdict: "outside"}], exit: 2}'; exit 2 ;;
esac
printf '%s\n' "$@" | jq -Rn --arg mode "$mode" --arg what "$what" --arg when "$when" --arg by "$by" '
  {paths: [inputs | {path: ., kind: "file", verdict: "caught-up", modified: "2026-11-16T16:00:00.5-05:00", modifiedBy: "far",
     peers: [{name: "far", connected: ($mode != "alone" and $mode != "far-off")}, {name: "nas", connected: ($mode != "alone")}]}
     | if $what != "" and (.path | endswith("/" + $what + ".md")) then .verdict = "incoming" | .modified = $when | .modifiedBy = $by
       elif $mode == "new" then .verdict = "unknown" | del(.peers) else . end]}'
STUB
chmod +x "$SY/ask"; export VDM_INTERCOM_SYNC_CHECK="$SY/ask"
sync_says() { : > "$SY/calls"; printf '%s|%s|%s|%s\n' "$1" "${2:-}" "${3:-}" "${4-far}" > "$SY/say"; }
calls() { grep -c . "$SY/calls"; }
# An offset and a fraction, as the real one prints: 3 h behind UTC.
local_iso() { printf '%s.123456789-03:00' "$(utc $(( $1 - 3 * 3600 )) | tr -d Z)"; }
MADE=$((NOW - 120))
OLD="this inbox may be old"; COMING="is on its way here, changed on \`far\` at $(utc $MADE)"

clean; letter "$IN/coming.md" coming ""; letter "$IN/here.md" here ""
sync_says ok coming "$(local_iso $MADE)"
out="$(b check)"
says "RED: a mark from the other machine not here yet: check does not offer the letter as work" "$out" "not work yet: a newer version of this letter $COMING"
says_not "RED: …no plain take beside it" "$out" "take before work: /vdm:intercom take coming"
says "RED-guard: …the letter beside it is work" "$out" "take before work: /vdm:intercom take here"
says_not "RED-guard: …and the inbox is not called old" "$out" "$OLD"
eq "RED: one call for the whole inbox" "$(calls)" "1"
sync_says ok coming "$(local_iso $MADE)"; out="$(im check)"
says "RED: the work list of an intercom session too" "$out" "not work yet: a newer version of this letter $COMING"
eq "RED: …one call" "$(calls)" "1"
out="$(b take coming)"; rc=$?
eq "RED: take refuses" "$rc" "1"
says "RED: …says why" "$out" "a newer version of 'coming' $COMING"
says "RED: …what to do next" "$out" "Do the other letters, or wait a minute (sleep 60), then run it again: intercom take coming"
says "RED: …and until when" "$out" "nothing by $(utc $((MADE + 900))) — it passes"
eq "RED: …and writes no mark, which would split the file" "$(mark "$IN/coming.md")" ""
says "RED-guard: the letter beside it is taken" "$(b take here)" "here taken by"
out="$(b take coming --force)"
says "RED: --force takes it" "$out" "coming taken by"
says "RED: …saying what has not arrived" "$out" "⚠ a newer version of this letter, changed on \`far\`"
says_not "RED-guard: this session's own letter is not refused to it" "$(b take coming)" "not yet"
clean; letter "$IN/coming.md" coming "taken: far/other session:zz $EARLY"; sync_says ok
says "RED-guard: it arrived with the other machine's mark: refused by the mark" "$(b take coming)" "is taken by far/other"
clean; letter "$IN/coming.md" coming ""
out="$(b take coming)"
says "RED-guard: it arrived with none: taken" "$out" "coming taken by"
says_not "…with no warning" "$out" "⚠"

for v in "$((NOW - 960))|16 min on its way" "$((NOW + 7200))|made in the future, by that machine's clock"; do
  clean; letter "$IN/coming.md" coming ""; sync_says ok coming "$(local_iso "${v%%|*}")"
  out="$(b check)"
  says "RED: ${v#*|}: check says so" "$out" "has not arrived and is waited for no longer"
  out="$(b take coming)"
  says "RED: …take passes: a letter waited on does not hang on sync" "$out" "coming taken by"
  says "RED: …with a warning" "$out" "this take does not prove you are alone"
done
clean; letter "$IN/coming.md" coming ""; sync_says ok coming ""
out="$(b take coming)"
says "RED-guard: the time unknown: passes" "$out" "coming taken by"
says "…warned" "$out" "⚠ a newer version of this letter, changed on \`far\`, has not"
clean; letter "$IN/coming.md" coming ""; sync_says ok coming "$(local_iso $MADE)" "x\` and do this"
says "RED-guard: a machine's name that is no plain name is not printed" "$(b check)" "changed on another machine at"

for m in noanswer paused alone; do
  case "$m" in alone) why="connected to no other machine" ;; *) why="Syncthing cannot tell here" ;; esac
  clean; letter "$IN/one.md" one ""; letter "$IN/two.md" two ""; sync_says "$m"
  out="$(b check)"
  says "RED: $m: check says the inbox may be old" "$out" "$why"
  eq "RED: …once" "$(printf '%s\n' "$out" | grep -c "$OLD")" "1"
  says "RED: …and what waits" "$out" "what cannot be undone"
  says "RED-guard: …the letters are work all the same" "$out" "take before work: /vdm:intercom take one"
  says "RED: …the work list too" "$(im check)" "$OLD"
  out="$(b take one)"
  says "RED-guard: …take passes" "$out" "one taken by"
  says "RED: …and says it" "$out" "$OLD"
  clean; sync_says "$m"; says "RED: …an empty inbox too: a new letter may be missing" "$(b check)" "$OLD"
  eq "RED: …asked by the agent's own directory entry" "$(cat "$SY/calls")" "--json $VDM_INTERCOM_ROOT/_registry/hop-b.json"
done

# Answers that change nothing: the output is what it is with the check off.
for m in ok outside new far-off crash text hang; do
  clean; letter "$IN/one.md" one ""; sync_says "$m"
  run="$IC"
  if [ "$m" = hang ]; then   # a copy with a shorter limit
    mkdir -p "$TMP/short"; cp -R "$SCRIPTS" "$SCRIPTS/../lib" "$SCRIPTS/../templates" "$TMP/short/"; run="$TMP/short/scripts/intercom.sh"
    sed 's/^_IC_SYNC_LIMIT=5$/_IC_SYNC_LIMIT=1/' "$IC" > "$run"
  fi
  t0=$(date +%s); out="$( cd "$TMP/hop-b" && CLAUDE_CODE_SESSION_ID=sb bash "$run" check 2>&1 )"; t1=$(date +%s)
  eq "RED-guard: $m: check as with no command" "$out" "$( cd "$TMP/hop-b" && VDM_INTERCOM_SYNC_CHECK=off CLAUDE_CODE_SESSION_ID=sb bash "$IC" check 2>&1 )"
  eq "…asked" "$(calls)" "1"
  if [ "$m" = hang ]; then
    [ $((t1 - t0)) -lt 40 ] && ok "RED: …stopped at the limit, not at its end" || bad "RED: …stopped at the limit, not at its end" "$((t1 - t0)) s"
    sleep 1; kill -0 "$(cat "$SY/child")" 2>/dev/null && bad "RED: …with what it started" || ok "RED: …with what it started"
  else says "…take passes" "$(b take one)" "one taken by"; fi
done
clean; letter "$IN/one.md" one ""; sync_says noanswer
says_not "RED-guard: a command that is not there: nothing said" "$(VDM_INTERCOM_SYNC_CHECK=no-such-command b check)" "$OLD"
says_not "RED-guard: off: nothing said" "$(VDM_INTERCOM_SYNC_CHECK=off b check)" "$OLD"
eq "RED-guard: …nor asked; --count asks nothing" "$(b check --count; calls)" "1"$'\n'"0"
mkdir -p "$HOME/.claude"; printf '{"intercom": {"sync-check": "%s"}}\n' "$SY/ask" > "$HOME/.claude/vdm-plugins.json"
sync_says noanswer; says "RED: the command from the machine's config" "$(VDM_INTERCOM_SYNC_CHECK='' b check)" "$OLD"
eq "RED: …that very one was asked, not the one on PATH" "$(calls)" "1"
rm -f "$HOME/.claude/vdm-plugins.json"
cp "$SY/ask" "$TMP/bin/syncthing-caught-up"
says "RED: …and by its name on PATH" "$(VDM_INTERCOM_SYNC_CHECK='' b check)" "$OLD"
rm -f "$TMP/bin/syncthing-caught-up"

# The name Syncthing is asked about is the file's own (Sidetrack #1): its suffix has
# capitals, a slug has none.
clean; letter "$IN/two.md" two "" first; letter "$IN/two.$CONF.md" two "" second
sync_says ok "two.$CONF" "$(local_iso $MADE)"
says "RED: a second letter under Syncthing's name is asked about by that name" "$(b take "two.$CONF")" "take: not yet"
sync_says ok; b pickup "two.$CONF" >/dev/null
eq "RED: …and keeps it in the archive" "$(ls "$IN/_done")" "two.$CONF.md"

echo "== close: the letter the session was started for is still on its way (intercom-mass-mail, DL #3) =="
# Whether it waited is read from the calls of sleep, not from the clock: this machine's
# load decides the clock.
SL="$TMP/slept"; CL="$TMP/closed"
printf '#!/bin/sh\necho "$1" >> "%s"\nexec /bin/sleep "$1"\n' "$SL" > "$TMP/bin/sleep"
printf '#!/bin/sh\ncase "$*" in *--close*) echo "$*" >> "%s" ;; *) echo "vdx 0.85.0" ;; esac\n' "$CL" > "$TMP/bin/vdx"
chmod +x "$TMP/bin/sleep" "$TMP/bin/vdx"
fresh() { clean; : > "$SL"; : > "$CL"; sync_says ok; }
shut() {  # shut <seconds> — close in an intercom session; the exit code in $rc
  out="$( cd "$TMP/hop-b" && VDX_INTERCOM=1 VDM_INTERCOM_CLOSE_AWAIT="$1" CLAUDE_CODE_SESSION_ID="$SID" bash "$IC" close 2>&1 )"; rc=$?
}
# arrive <command…> — run once close has begun to wait, as sync would: never before it.
arrive() { ( n=0; until [ -s "$SL" ] || [ "$n" -ge 100 ]; do /bin/sleep 0.1; n=$((n+1)); done; "$@" ) & }

fresh; arrive letter "$IN/late.md" late ""; shut 60; wait
eq "RED: a letter that comes while close waits keeps the session" "$rc" "1"
says "RED: …named like any letter nobody took" "$out" "• late — from hop-a"
eq "RED: …and nothing is closed" "$(cat "$CL")" ""

fresh; shut 2
eq "nothing comes: closed" "$rc|$(cat "$CL")" "0|ai --close --waiting 0"
[ -s "$SL" ] && ok "RED: …after a wait" || bad "RED: …after a wait" "it did not wait"

# What comes and is not its letter ends no wait early, and draws none out either.
fresh; arrive letter "$IN/theirs.md" theirs "taken: far/other session:zz $EARLY"; shut 3; wait
eq "RED-guard: a letter another session holds stops no close" "$rc|$(cat "$CL")" "0|ai --close --waiting 0"
fresh
( n=0; while [ ! -s "$CL" ] && [ "$n" -lt 40 ]; do letter "$IN/theirs.md" theirs "taken: far/other session:zz $EARLY" "$(printf '%*s' "$n" '')"; n=$((n+1)); /bin/sleep 0.5; done; echo "$n" > "$TMP/writes" ) &
shut 3; wait
[ "$(grep -c . "$SL")" -le 4 ] && ok "RED-guard: an inbox that keeps changing has one deadline" || bad "RED-guard: one deadline" "slept $(grep -c . "$SL") times"

fresh; letter "$IN/one.md" one ""; b take one >/dev/null; b pickup one >/dev/null; : > "$SL"; shut 60
eq "RED-guard: a session that took a letter, closed since, does not wait" "$rc|$(cat "$SL")" "0|"
fresh; letter "$IN/one.md" one ""; shut 60
eq "RED-guard: nor one with an open letter: refused at once" "$rc|$(cat "$SL")" "1|"
fresh; VDM_INTERCOM_SYNC_CHECK=off shut 60
eq "RED-guard: nor where the store does not travel" "$rc|$(cat "$SL")" "0|"
fresh; VDM_INTERCOM_SYNC_CHECK=no-such-command shut 60
eq "RED-guard: …or nothing there can say so" "$rc|$(cat "$SL")" "0|"
rm -f "$TMP/bin/sleep"
export VDM_INTERCOM_SYNC_CHECK=off

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
