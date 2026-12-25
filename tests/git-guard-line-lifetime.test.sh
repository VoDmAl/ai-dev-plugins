#!/bin/bash
# git-guard-line-lifetime.test.sh — a prepared commit line lives until it is run
# or replaced, and when it dies it says why (docs/tasks/git-guard-line-lifetime).
#
# Field case (a project's agent, 2026-10-31): a line the owner held for five days
# died overnight. Its files lay under $TMPDIR and /tmp, which macOS cleans by
# itself after three days; the short call was gone, and the full line said
# "void", which reads as "replaced". So the files moved to the state directory
# (DL #1), every death the helper causes leaves its reason (DL #2), the helper
# does the cleaning the OS did (DL #3), and a line lost outside git-guard is
# named by --pending (DL #4).
#
# Nothing here commits: every fixture is a repository with an unborn HEAD, where
# the helper prepares lines from the index alone. A dead line is checked by
# running only its opening check, cut off before `git commit`.
#
# Run: bash tests/git-guard-line-lifetime.test.sh   (exit 0 = all pass)

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      CLAUDE_CODE_SESSION_ID XDG_STATE_HOME GIT_GUARD_STATE_DIR GIT_GUARD_SHORT_DIR \
      GIT_GUARD_EXPIRE_DAYS VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_GUARD_SYNC_CHECK=off

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PREP="${GIT_GUARD_PREPARE:-$REPO_ROOT/plugins/vdm-git/bin/git-guard-prepare}"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3"$'\n'"      got: ${2:0:300}" ;; esac; }
says_not() {
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there"; return; }
  case "$2" in *"$3"*) bad "$1" "output should not mention: $3" ;; *) ok "$1" ;; esac
}
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t gglife)
trap 'rm -rf "$TMP"' EXIT
TMP="$(cd "$TMP" && pwd -P)"
export HOME="$TMP/home" TMPDIR="$TMP/tmp"
mkdir -p "$HOME" "$TMPDIR"
STATE="$HOME/.local/state/vdm-git"

# repo <dir> — a fresh repository with one staged file and no commit.
repo() {
  mkdir -p "$1"
  git -C "$1" init -q
  printf 'x\n' > "$1/a.txt"
  git -C "$1" add a.txt
}
# prep <dir> <session> <args…> — the printed line, stderr discarded.
prep() { local d="$1" s="$2"; shift 2; ( cd "$d" && CLAUDE_CODE_SESSION_ID="$s" "$PREP" "$@" 2>/dev/null ); }
# opening <line> — the line's opening check alone, cut before the rest; run, it
# prints what a dead line prints and fails, or succeeds for a live one.
opening() {
  local l="$1" cut="${1%%false; \} &&*}" close=""
  # A line the pattern does not cut would run whole, `git commit` included.
  [ "$cut" != "$l" ] && [ -n "$cut" ] || { echo "opening: the check was not cut off — nothing run"; return 99; }
  # The line runs in a subshell that changes into its directory (vdm-git 2.28.0).
  case "$cut" in "( "*) close=" )" ;; esac
  sh -c "${cut}false; }$close" 2>&1
}
# backdate <days> <file>… — move mtime and atime into the past.
backdate() { local d="$1"; shift; python3 -c 'import os,sys,time
t = time.time() - int(sys.argv[1]) * 86400
for f in sys.argv[2:]: os.utime(f, (t, t))' "$d" "$@"; }
mode_of() { python3 -c 'import os,stat,sys; print(oct(stat.S_IMODE(os.stat(sys.argv[1]).st_mode))[2:])' "$1"; }

echo "== where the files live (DL #1) =="
R="$TMP/r1"; repo "$R"
line="$(prep "$R" s1 "[*] first")"
says "a prep still prints its line" "$line" "git commit -F"
eq "RED: the message file is under the state directory, in the session's scope" \
  "$(ls "$STATE/s1/"*.txt 2>/dev/null | grep -c .)" "1"
says "RED: …and the line points there" "$line" "$STATE/s1/"
eq "RED: nothing goes to TMPDIR" "$(find "$TMPDIR" -type f | grep -c .)" "0"
eq "RED: the state directory is the user's alone (700)" "$(mode_of "$STATE")" "700"
eq "…and so is the session's scope" "$(mode_of "$STATE/s1")" "700"
short="$(cd "$R" && CLAUDE_CODE_SESSION_ID=s1 "$PREP" --pending 2>/dev/null | head -n 1)"
says "RED: the short call lives beside the scopes" "$short" "sh $STATE/sh/"
out="$(opening "$line")"; rc=$?
eq "a live line's opening check passes" "$rc" "0"

R2="$TMP/r2"; repo "$R2"
line2="$( cd "$R2" && XDG_STATE_HOME="$TMP/xdg" CLAUDE_CODE_SESSION_ID=s9 "$PREP" "[*] xdg" 2>/dev/null )"
says "XDG_STATE_HOME moves it" "$line2" "$TMP/xdg/vdm-git/s9/"
line3="$( cd "$R2" && GIT_GUARD_STATE_DIR="$TMP/own" CLAUDE_CODE_SESSION_ID=s9 "$PREP" "[*] own" 2>/dev/null )"
says "GIT_GUARD_STATE_DIR moves it" "$line3" "$TMP/own/s9/"
line4="$( cd "$R2" && GIT_GUARD_STATE_DIR="$TMP/nosess" "$PREP" "[*] no session" 2>/dev/null )"
says "without a session id the scope is the state directory itself" "$line4" "-F '$TMP/nosess/r2-"

echo "== a line that dies says why (DL #2) =="
old_short="${short#sh }"
new="$(prep "$R" s1 --supersede "[*] second")"
says "a superseding prep prints the new line" "$new" "git commit -F"
out="$(opening "$line")"; rc=$?
eq "the replaced line fails at its opening check" "$rc" "1"
says "RED: …saying it was replaced" "$out" "this line is void — replaced by a newer line"
out="$(sh "$old_short" 2>&1)"; rc=$?
eq "RED: its short call fails too, not with 'No such file'" "$rc" "1"
says "RED: …with the same reason" "$out" "replaced by a newer line"
eq "…and runs nothing else: no git command, no cd in the stub" "$(grep -cE 'git (commit|diff)|^cd ' "$old_short")" "0"
out="$(opening "$new")"; rc=$?
eq "the new line is live" "$rc" "0"

echo "== deleted outside git-guard (DL #2, #4) =="
rm -f "$STATE/s1/"*.txt
out="$(opening "$new")"; rc=$?
eq "a line whose message file someone deleted fails" "$rc" "1"
says "RED: …and says the file went outside git-guard" "$out" "its message file was deleted outside git-guard"
out="$(cd "$R" && CLAUDE_CODE_SESSION_ID=s1 "$PREP" --pending 2>/dev/null)"; rc=$?
eq "RED: --pending names the lost line with exit 4" "$rc" "4"
says "…and why it is lost" "$out" "deleted outside git-guard"
third="$(prep "$R" s1 "[*] third")"; rc=$?
says "RED: a new prep needs no --supersede over a lost line" "$third" "git commit -F"
out="$(opening "$new")"
says "…and the lost line keeps saying why" "$out" "deleted outside git-guard"
out="$(cd "$R" && CLAUDE_CODE_SESSION_ID=s1 "$PREP" --pending 2>/dev/null)"; rc=$?
eq "…while --pending is back to the waiting line" "$rc" "0"

echo "== the helper cleans what the OS cleaned (DL #3) =="
RO="$TMP/r-old"; repo "$RO"
oline="$(prep "$RO" s-old "[*] long forgotten")"
oshort="$(cd "$RO" && CLAUDE_CODE_SESSION_ID=s-old "$PREP" --pending 2>/dev/null | head -n 1)"; oshort="${oshort#sh }"
backdate 40 "$STATE/s-old/"* "$oshort"
mkdir -p "$STATE/s-gone"; printf 'old\n' > "$STATE/s-gone/r-commit-1-2.gone"; backdate 40 "$STATE/s-gone/r-commit-1-2.gone"
RF="$TMP/r-fresh"; repo "$RF"
fline="$(prep "$RF" s-fresh "[*] fresh, another session")"
prep "$R" s1 --supersede "[*] fourth" >/dev/null
out="$(opening "$oline")"; rc=$?
eq "RED: another session's line unused for 40 days is retired" "$rc" "1"
says "RED: …and says it expired" "$out" "expired: unused for 30 days"
says "…its short call says the same" "$(sh "$oshort" 2>&1)" "expired"
out="$(opening "$fline")"; rc=$?
eq "RED: another session's fresh line is not touched" "$rc" "0"
eq "RED: an old record of a death goes" "$(ls "$STATE/s-gone" 2>/dev/null | grep -c .)" "0"
# Its scope became empty just now, by this very prep: from the outside that is a
# neighbour's fresh one, so it goes with a later prep, an hour on.
[ -d "$STATE/s-gone" ] && ok "…its scope, emptied a moment ago, waits its hour" \
  || bad "…its scope, emptied a moment ago, waits its hour" "deleted at once"
backdate 1 "$STATE/s-gone"
backdate 40 "$STATE/s1/"*.meta "$STATE/s1/"*.txt
( cd "$RF" && CLAUDE_CODE_SESSION_ID=s-fresh "$PREP" --supersede "[*] fresh again" >/dev/null 2>&1 )
out="$(cd "$R" && CLAUDE_CODE_SESSION_ID=s1 "$PREP" --pending 2>/dev/null)"; rc=$?
eq "…a session's own old line is retired only by another session's prep" "$rc" "1"

echo "== a neighbour's scope, made a moment ago and still empty =="
# docs/tasks/git-guard-prepare-scope-race. A prep makes its scope, then audits
# the previous commit, and only then writes into it; a neighbour's housekeep in
# that window deleted the empty directory, and the prep died on its message file
# ("No such file or directory", five field cases, 2026-11-27 to 12-18). The
# window is made here, not raced for: the directory is simply there.
mkdir -p "$STATE/s-window" "$STATE/s-long-empty"
python3 -c 'import os,sys,time
for f, m in ((sys.argv[1], 30), (sys.argv[2], 120)):
    t = time.time() - m * 60; os.utime(f, (t, t))' "$STATE/s-window" "$STATE/s-long-empty"
prep "$R" s1 --supersede "[*] beside a neighbour" >/dev/null
[ -d "$STATE/s-window" ] && ok "RED: a neighbour's empty scope half an hour old stays" \
  || bad "RED: a neighbour's empty scope half an hour old stays" "deleted"
[ -d "$STATE/s-gone" ] && bad "…and a scope emptied by an earlier prep goes too" "still there" \
  || ok "…and a scope emptied by an earlier prep goes too"
[ -d "$STATE/s-long-empty" ] && bad "an empty scope two hours old goes" "still there" \
  || ok "an empty scope two hours old goes"

# The other half: a session on an older version still deletes without asking the
# age, so the scope is made again right before the write. `find` is the last
# thing a prep runs before it; the shim deletes the empty scope after it, as
# such a neighbour would.
RW="$TMP/r-window"; repo "$RW"
SHIM="$TMP/shim"; mkdir -p "$SHIM"; REAL_FIND="$(type -P find)"
printf '#!/bin/bash\n"%s" "$@"; rc=$?\nrmdir "%s" 2>/dev/null && echo x >> "%s"\nexit $rc\n' \
  "$REAL_FIND" "$STATE/s-robbed" "$TMP/robbed" > "$SHIM/find"; chmod +x "$SHIM/find"
line="$(cd "$RW" && PATH="$SHIM:$PATH" CLAUDE_CODE_SESSION_ID=s-robbed "$PREP" "[*] robbed" 2>&1)"; rc=$?
[ -s "$TMP/robbed" ] && ok "canary: the scope was deleted under the prep" || bad "canary: the scope was deleted under the prep" "it was not"
eq "RED: a prep whose empty scope was deleted under it still ends well" "$rc" "0"
says "RED: …and prints its line" "$line" "git commit -F"
eq "…its scope is the user's alone (700)" "$(mode_of "$STATE/s-robbed" 2>/dev/null)" "700"

echo "== a flag is no commit subject (git-guard-withdraw-waiting-line, Sidetrack #1) =="
RU="$TMP/r-flag"; repo "$RU"
for f in --no-such-flag -x --; do
  out="$(cd "$RU" && CLAUDE_CODE_SESSION_ID=s-flag "$PREP" "$f" 2>&1)"; rc=$?
  says "RED: \`$f\` alone is refused by name" "$out" "'$f' stands where the commit message does"
  says_not "RED: …and no commit line is printed" "$out" "git commit -F"
  eq "RED: …exit 1" "$rc" "1"
done
out="$(cd "$RU" && CLAUDE_CODE_SESSION_ID=s-flag "$PREP" --supersede --no-such-flag 2>&1)"
says "RED: …after a known flag too" "$out" "'--no-such-flag' stands where the commit message does"
out="$(cd "$RU" && CLAUDE_CODE_SESSION_ID=s-flag "$PREP" --check --no-such-flag 2>&1)"
says "RED: …and in a look" "$out" "'--no-such-flag' stands where the commit message does"
says "RED: …which names its version" "$out" "vdm-git $(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$(dirname "$PREP")/../.claude-plugin/plugin.json")"
eq "RED: nothing was prepared by any of them" "$(find "$STATE/s-flag" -name '*.txt' 2>/dev/null | grep -c .)" "0"
line="$(cd "$RU" && printf -- '- a dash first\n' | CLAUDE_CODE_SESSION_ID=s-flag "$PREP" - 2>/dev/null)"
says "a message that starts with a dash passes on stdin" "$line" "git commit -F"
line="$(prep "$RU" s-flag --supersede "[-] a bugfix")"
says "a subject in the project's own form passes" "$line" "git commit -F"

echo "== a line taken back: --withdraw (git-guard-withdraw-waiting-line, DL #2, #4) =="
REMIND="${GIT_GUARD_REMINDER:-$(cd "$(dirname "$PREP")/.." && pwd)/scripts/git-guard-reminder.sh}"
remind() { ( cd "$1" && printf '{"session_id":"%s"}' "$2" | bash "$REMIND" 2>/dev/null ); }
as() { local d="$1" s="$2"; shift 2; ( cd "$d" && CLAUDE_CODE_SESSION_ID="$s" "$PREP" "$@" ); }
index_of() { git -C "$1" ls-files -s; git -C "$1" diff --name-status; }
RT="$TMP/r-back"; repo "$RT"
mine="$(prep "$RT" s-back "[*] taken back")"; short="$(as "$RT" s-back --pending 2>/dev/null | head -n 1)"; short="${short#sh }"
theirs="$(prep "$RT" s-near "[*] a neighbour's")"
before="$(index_of "$RT")"
says "canary: the reminder asks for the line" "$(remind "$RT" s-back)" "still waiting to be run: [*] taken back"
says "RED: …and names the way out with its condition" "$(remind "$RT" s-back)" "Only if the user said not to run it, or another session leads this step: \`git-guard-prepare --withdraw '<reason>'\`"
says "RED: the refusal of a second prep names it too" "$(as "$RT" s-back "[*] another" 2>&1)" "git-guard-prepare --withdraw '<reason>'"
for why in "" "   " "--force"; do
  out="$(as "$RT" s-back --withdraw "$why" 2>&1)"; rc=$?
  says "RED: a reason of [$why] is refused" "$out" "--withdraw needs one reason"
  eq "…exit 1" "$rc" "1"
done
says "RED: no reason at all is refused" "$(as "$RT" s-back --withdraw 2>&1)" "--withdraw needs one reason"
says "RED: two words without quotes are refused" "$(as "$RT" s-back --withdraw not now 2>&1)" "--withdraw needs one reason"
out="$(opening "$mine")"; eq "…and the line still lives after them" "$?" "0"
out="$(as "$RT" s-back --withdraw "it's not now: \$5 \`x\`"$'\n'"later" 2>&1)"; rc=$?
says "RED: the line is withdrawn, by its subject" "$out" "withdrawn, nothing prepared:"$'\n'"  [*] taken back"
eq "RED: …exit 0" "$rc" "0"
says_not "RED: …and no commit line is printed" "$out" "git commit -F"
says_not "…nor is it taken for a lost one" "$out" "already gone"
eq "the index is as it was" "$(index_of "$RT")" "$before"
as "$RT" s-back --pending >/dev/null 2>&1; eq "RED: --pending has nothing to name" "$?" "1"
says "the reminder is about work, not about the line" "$(remind "$RT" s-back; echo end)" "end"
says_not "RED: …no word of the line in it" "$(remind "$RT" s-back; echo end)" "handed off is"
out="$(opening "$mine")"; rc=$?
says "RED: the full line gives the reason, whole and on one line" "$out" "this line is void — withdrawn $(date '+%Y-%m-%d')"
says "RED: …with the caller's words" "$out" "it's not now: \$5 \`x\` later; ask for a new one when it is wanted"
eq "…and fails" "$rc" "1"
out="$(sh "$short" 2>&1)"; rc=$?
says "RED: the short call gives it too" "$out" "it's not now: \$5 \`x\` later"
eq "…and fails as well" "$rc" "1"
out="$(opening "$theirs")"; eq "a neighbour's line is untouched" "$?" "0"
out="$(as "$RT" s-back --withdraw "again" 2>&1)"; rc=$?
says "RED: with no line waiting it says so" "$out" "no line of this session waits in $RT — nothing was withdrawn"
eq "RED: …exit 1" "$rc" "1"
eq "RED: …and prepares nothing" "$(find "$STATE/s-back" -name '*.txt' | grep -c .)" "0"
out="$(as "$TMP/r1" s-near --withdraw "from the wrong place" 2>&1)"; rc=$?
says "RED: a line waiting in another repository is named with the way there" "$out" "cd '$RT' && git-guard-prepare --withdraw '<reason>'"
eq "…exit 1" "$rc" "1"
out="$(opening "$theirs")"; eq "…and that line lives" "$?" "0"
line="$(prep "$RT" s-back "[*] and again")"
says "a new prep needs no --supersede afterwards" "$line" "git commit -F"
rm -f "$STATE/s-back/"*.txt
as "$RT" s-back --pending >/dev/null 2>&1; eq "canary: the line is lost" "$?" "4"
out="$(as "$RT" s-back --withdraw "gone anyway" 2>&1)"; rc=$?
says "RED: a lost line is withdrawn too" "$out" "a line whose message file was already gone"
eq "RED: …and nothing is lost any more" "$(as "$RT" s-back --pending >/dev/null 2>&1; echo $?)" "1"
prep "$RT" s-back "[*] being committed" >/dev/null
for f in "$STATE/s-back/"*.meta; do printf '%s\n' "$$" > "${f%.meta}.running"; done
out="$(as "$RT" s-back --withdraw "too late" 2>&1)"; rc=$?
says "RED: a line being committed now is not withdrawn" "$out" "being committed right now — nothing was withdrawn"
eq "…exit 1, its message file in place" "$rc $(find "$STATE/s-back" -name '*.txt' | grep -c .)" "1 1"

printf '\ngit-guard-line-lifetime: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
