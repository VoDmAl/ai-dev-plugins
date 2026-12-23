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
EARLY="$(utc $((NOW - 60)))"; LATE="$(utc $((NOW + 60)))"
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
transcript() {  # transcript <minutes ago> [<last record>] [<vdx mark>]
  { printf '{"type":"attachment","cwd":"%s","timestamp":"%s","attachment":{"type":"hook_success","hookEvent":"SessionStart","stdout":"[intercom] 🪪 You are `hop-b` on `farbox`%s. 📮 Intercom session"}}\n' "$TMP/hop-b" "$(utc $((NOW - $1 * 60)))" "${3- (vdx \`far\`)}"
    printf '{"type":"user","cwd":"%s","timestamp":"%s","text":"%s"}\n' "$TMP/hop-b" "$(utc $((NOW - $1 * 60)))" "${2:-working}"; } > "$PROJ/s-far.jsonl"
}
send() { local n; n="$(ls "$IN" | wc -l | tr -d ' ')"; printf 'body\n' > "$TMP/body.md"; ( cd "$TMP/hop-a" && bash "$IC" send hop-b "s$n" --title t --body "$TMP/body.md" --waits "my work" 2>&1 ); }
HERE="vdx ai --intercom --detach '$TMP/hop-b'"
transcript 3; out="$(send)"
says "RED: it is named" "$out" "the intercom session of \`hop-b\` was active 3 min ago on \`farbox\`"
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

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
