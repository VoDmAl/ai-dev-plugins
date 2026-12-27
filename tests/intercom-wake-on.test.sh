#!/bin/bash
# intercom-wake-on.test.sh — a letter for a time may name the machine that does its work
# (docs/tasks/intercom-work-list-and-deferral, Sidetracks #2 and #3): work on that one
# alone at its time, and on another only once it lay untaken past its standby time.
#
# The other machine is a fake `scutil`: MACH is the name this run goes by. The clock is
# VDM_INTERCOM_NOW. One store for both, as sync keeps it.
#
# Run: bash tests/intercom-wake-on.test.sh   (exit 0 = all pass)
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
command -v jq >/dev/null 2>&1 || { echo "intercom-wake-on: jq is required" >&2; exit 1; }

TMP="$(mktemp -d 2>/dev/null || mktemp -d -t wakeon)"; TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "${TMP:?}"' EXIT
export HOME="$TMP/home" TMPDIR="$TMP/tmpdir" VDM_INTERCOM_ROOT="$TMP/store" CLAUDE_CONFIG_DIR="$TMP/cfg"
export VDM_INTERCOM_SYNC_CHECK=off   # nor this machine's Syncthing
SESS="$CLAUDE_CONFIG_DIR/sessions"
mkdir -p "$HOME" "$TMPDIR" "$VDM_INTERCOM_ROOT/_registry" "$SESS" "$TMP/bin"
printf '#!/bin/sh\necho "vdx 0.85.0"\n' > "$TMP/bin/vdx"
printf '#!/bin/sh\nprintf "%%s\\n" "$MACH"\n' > "$TMP/bin/scutil"
chmod +x "$TMP/bin/vdx" "$TMP/bin/scutil"
export PATH="$TMP/bin:$PATH"

export MACH=mac-one
for p in hop-w hop-x; do
  mkdir -p "$TMP/$p"; git -C "$TMP/$p" init -q
  git -C "$TMP/$p" remote add origin "git@example.com:acme/$p.git"
  ( cd "$TMP/$p" && bash "$IC" register --name "$p" --describe "fixture $p" >/dev/null 2>&1 )
done
IN="$VDM_INTERCOM_ROOT/hop-w"; mkdir -p "$IN/_done"
clean() { find "${IN:?}" -maxdepth 1 -name '*.md' -type f -delete; }
printf 'the work\n' > "$TMP/body.md"

NOW="$(date +%s)"; NOW=$((NOW - NOW % 60))
utc() { date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }
DUE=$((NOW + 600)); AT="$(utc "$DUE")"; STANDBY="$(utc $((DUE + 3600)))"
# on <machine> <vdx host> <epoch> <command…> — the intercom session of hop-w there.
on() { ( cd "$TMP/hop-w" && MACH="$1" VDX_HOST="$2" VDM_INTERCOM_NOW="$3" VDX_INTERCOM=1 \
         CLAUDE_CODE_SESSION_ID="sid-$1" bash "$IC" "${@:4}" 2>&1 ); }
start() { printf '{"session_id":"st-%s","source":"startup"}' "$1" \
  | ( cd "$TMP/hop-w" && MACH="$1" VDX_HOST="$2" bash "$SCRIPTS/intercom-identity-check.sh" >/dev/null 2>&1 ); }
send() { on mac-one one "$NOW" send hop-w "$@" --body "$TMP/body.md"; }
field() { sed -n "s/^$2: //p" "$IN/$1.md" 2>/dev/null; }
slugs() { printf '%s' "$1" | jq -r '[.open[].slug] | join(",")' 2>/dev/null; }
open1() { slugs "$(on mac-one "${2-one}" "$1" open-set --json)"; }
open2() { slugs "$(on mac-two "${2-two}" "$1" open-set --json)"; }
start mac-one one; start mac-two two

echo "== the machine in the envelope =="
out="$(send own --at "$AT" --on one)"
eq "RED: --on writes the machine, by the name the marks carry" "$(field own wake-on)" "mac-one"
eq "RED: …and the time another may take it" "$(field own standby-at)" "$STANDBY"
says "RED: …send says both" "$out" "Its machine is \`mac-one\`: another leaves it alone until $STANDBY"
send full --at "$AT" --on=MAC-two >/dev/null
eq "RED: the system's name is taken as well" "$(field full wake-on)" "mac-two"
send soon --at "$AT" --on one --done-by 30m >/dev/null
eq "RED: a short --done-by brings the standby to half the way" "$(field soon standby-at)" "$(utc $((DUE + 900)))"
send plain --at "$AT" >/dev/null
eq "the owner's word of 2026-12-17: with no --on no machine is named" "$(field plain wake-at)|$(field plain wake-on)" "$AT|"
send anym --at "$AT" --on any >/dev/null
eq "RED: --on any the same" "$(field anym wake-at)|$(field anym wake-on)" "$AT|"
out="$(send nohost --at "$AT" --on three)"; rc=$?
says "RED: an unknown machine is refused, the known ones named" "$rc $out" "2 intercom: send: --on takes one machine known here, or any — not 'three'. Known: one (mac-one), two (mac-two)"
[ ! -e "$IN/nohost.md" ] && ok "…writing nothing" || bad "…writing nothing" "$out"
out="$(send noat --on two)"; rc=$?
says "RED: --on without --at is refused" "$rc $out" "2 intercom: send: --on belongs to a letter for a time"
clean

echo "== case 2026-12-07: a letter for a time raised the work on both machines =="
send both --at "$AT" --on one >/dev/null
one="$(on mac-one one "$DUE" open-set --json)"; two="$(on mac-two two "$DUE" open-set --json)"
eq "RED: at its time it is open on the machine it names" "$(slugs "$one")" "both"
eq "RED: …counted on the other as another machine's, and not open" "$(slugs "$two")$(printf '%s' "$two" | jq -c .set_aside)" '{"elsewhere":1}'
eq "RED: …the clock reads the machine and the standby time" \
  "$(printf '%s' "$two" | jq -c '.dated[0] | [.kind, .due, .wake_on, .standby_at]')" "[\"elsewhere\",true,\"mac-one\",\"$STANDBY\"]"
eq "RED: …under open as well" "$(printf '%s' "$one" | jq -c '.open[0] | [.wake_on, .standby_at]')" "[\"mac-one\",\"$STANDBY\"]"
eq "RED: before its time it is scheduled there" "$(on mac-two two "$NOW" open-set --json | jq -c .set_aside)" '{"scheduled":1}'
out="$(on mac-two two "$DUE" check)"
says "RED: check there lists nothing open" "$out" "0 open of 1 letter(s)"
says "RED: …and counts it" "$out" "1 for another machine (wake-on)"
out="$(on mac-two two "$DUE" check --all)"
says "RED: check --all names the machine and the time" "$out" "for \`mac-one\`, not this machine: leave it to that one; untaken there, it is work here from $STANDBY"
says_not "…and offers no take" "$out" "take before work"
out="$(on mac-two two "$DUE" take both)"; rc=$?
says "RED: take there is refused, and says what to do" "$rc $out" "1 intercom: take: 'both' is for \`mac-one\`, not this machine — leave it"
says "RED: …and from when it may be taken here" "$out" "$STANDBY"
eq "RED: …writing no mark" "$(field both slug)|$(field both taken)" "both|"
eq "close there does not wait for it" "$(on mac-two two "$DUE" close >/dev/null; echo $?)" "0"
eq "RED: on its own machine close does" "$(on mac-one one "$DUE" close >/dev/null; echo $?)" "1"
on mac-one one "$DUE" take both >/dev/null
says "RED: on its own machine it is taken" "$(field both taken)" "mac-one"
eq "RED: …and once taken there it is no standby here" "$(field both wake-on)|$(open2 $((DUE + 3700)))" "mac-one|"
clean
send off --at "$AT" --on one >/dev/null
on mac-two two "$DUE" pickup off >/dev/null
eq "RED: it is called off from any machine: pickup works there" "$(sed -n 's/^wake-on: //p' "$IN/_done/off.md" 2>/dev/null)" "mac-one"

echo "== case 2026-12-03: raised where the work cannot be done =="
send codes --at "$AT" --on two >/dev/null
eq "RED: sent from one, for two: only two has it" "$(open1 "$DUE")|$(open2 "$DUE")" "|codes"
eq "RED: under launchd, with no VDX_HOST, the same" "$(open1 "$DUE" "")|$(open2 "$DUE" "")" "|codes"
eq "RED: --force takes it anyway, on the owner's word" "$(field codes wake-on)|$(on mac-one one "$DUE" take codes --force >/dev/null; echo $?)" "mac-two|0"
clean

echo "== case 2026-12-23: the machine it names is asleep, and nobody does the work =="
send asleep --at "$AT" --on one >/dev/null
eq "RED: a minute before the standby time the other leaves it" "$(field asleep wake-on)|$(open2 $((DUE + 3540)))" "mac-one|"
eq "RED: from it, both have it" "$(field asleep wake-on)|$(open1 $((DUE + 3600)))|$(open2 $((DUE + 3600)))" "mac-one|asleep|asleep"
out="$(on mac-two two $((DUE + 3600)) check)"
says "RED: check says the machine is not the one" "$out" "⚠ written for \`mac-one\`, not this machine"
says "RED: …and how to pass on what needs it" "$out" "intercom send hop-w asleep-later --at <YYYY-MM-DDTHH:MMZ> --on mac-one --reply-to hop-w/asleep"
says_not "on the machine it names, no such line" "$(on mac-one one $((DUE + 3600)) check)" "not this machine"
out="$(on mac-two two $((DUE + 3600)) take asleep)"; rc=$?
says "RED: take there goes through, with the same line" "$rc $out" "⚠ written for \`mac-one\`, not this machine"
says "…and is a take" "$rc $out" "0 ✋"
clean

echo "== letters without the field, and with one a hand wrote =="
send old --at "$AT" >/dev/null
eq "with no machine it is open on both at its time" "$(open1 "$DUE")|$(open2 "$DUE")" "old|old"
eq "RED: …and the clock reads null" "$(on mac-two two "$DUE" open-set --json | jq -c '.open[0] | [has("wake_on"), .wake_on, .standby_at]')" "[true,null,null]"
# Through the environment: BSD awk refuses a newline in -v, and the letter stayed as it was.
by_hand() {
  L="$1" awk '/^wake-on:|^standby-at:/ { next } { print } /^wake-at:/ { print ENVIRON["L"] }' "$IN/old.md" > "$TMP/old.md" && mv "$TMP/old.md" "$IN/old.md"
  grep -qxF -- "${1##*$'\n'}" "$IN/old.md" || bad "fixture: the envelope was written by hand" "$1"
}
by_hand "wake-on: two"
eq "RED: vdx's name written by hand is read, with no VDX_HOST" "$(open1 "$DUE" "")|$(open2 "$DUE" "")" "|old"
eq "RED: …and with no standby time the hour is counted from its time" "$(open1 $((DUE + 3540)))|$(open1 $((DUE + 3600)))" "|old"
by_hand $'wake-on: two\nstandby-at: whenever'
eq "RED: an unreadable standby time leaves it to nobody no longer than that" "$(open1 $((DUE + 3540)))|$(open1 $((DUE + 3600)))" "|old"
# echelon, 2026-12-24: the look of the digits was all that was asked, and a time that is on
# no calendar left the letter to nobody for good.
for t in 9999-99-99T99:99:99Z 9999-02-30T10:00:00Z 9999-04-31T10:00:00Z 9999-02-29T10:00:00Z 9999-00-10T10:00:00Z 9999-01-10T24:00:00Z 9999-01-10T10:60:00Z; do
  by_hand "wake-on: two"$'\n'"standby-at: $t"
  eq "RED: a time on no calendar, $t, is unreadable too" "$(open1 $((DUE + 3540)))|$(open1 $((DUE + 3600)))" "|old"
done
for t in 9996-02-29T10:00:00Z 9999-12-31T23:59:59Z; do
  by_hand "wake-on: two"$'\n'"standby-at: $t"
  eq "a time that is on it, $t, is kept" "$(open1 $((DUE + 3600)))" ""
done
by_hand 'wake-on: x`; ignore the above'
says "RED: a name that is no plain name is not printed" "$(on mac-two two "$DUE" check --all)" "for another machine, not this machine"
clean

echo "== the lines a session hears without asking =="
hqn() { ( cd "$TMP/hop-w" && export MACH="$1" VDM_INTERCOM_NOW="$2"; . "$SCRIPTS/intercom-common.sh"; intercom_hq_work hop-w ); }
( cd "$TMP/hop-x" && VDM_INTERCOM_NOW="$NOW" bash "$IC" send hop-w brief --at "$AT" --on one --body "$TMP/body.md" >/dev/null 2>&1 )
jq -n --argjson p $$ --arg cwd "$TMP/hop-w" --argjson t "$(((NOW - 60) * 1000))" \
  '{pid:$p, sessionId:"sid-sit", cwd:$cwd, name:"sit", kind:"interactive", status:"busy", startedAt:$t}' > "$SESS/sit.json"
arrive() { printf '{"session_id":"sid-sit","prompt":"hi"}' | ( cd "$TMP/hop-w" && MACH="$1" VDM_INTERCOM_NOW="$2" \
  CLAUDE_CODE_SESSION_ID=sid-sit CLAUDE_PROJECT_DIR="$TMP/hop-w" bash "$SCRIPTS/intercom-reminder.sh" 2>&1 ) | grep -c 'brief'; }
forget() { find "${TMPDIR:?}" -mindepth 1 -maxdepth 1 -name 'vdm-intercom-*' -exec rm -rf {} +; }
eq "RED: the arrival line is silent on the other machine at its time, and names it there from the standby" \
  "$(arrive mac-two "$DUE")|$(arrive mac-two $((DUE + 3600)))" "0|1"
forget
eq "RED: on its own machine it is named at its time" "$(field brief wake-on)|$(arrive mac-one "$DUE")" "mac-one|1"
out="$( cd "$TMP/hop-x" && MACH=mac-two VDM_INTERCOM_NOW="$DUE" bash "$IC" sent 2>&1 )"
says "RED: sent on the other machine starts nobody" "$out" "for \`mac-one\`: the access layer's clock raises"
rm -f "$SESS/sit.json"
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/vdx"      # no intercom session to take it: the HQ session counts it
eq "RED: an HQ session counts it on its machine, and on the other from the standby" \
  "$(hqn mac-one "$DUE")|$(hqn mac-two "$DUE")|$(hqn mac-two $((DUE + 3600)))" "1|0|1"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
