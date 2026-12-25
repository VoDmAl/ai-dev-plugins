#!/bin/bash
# git-guard-two-machines.test.sh — one repository worked on from two machines,
# its .git carried between them by Syncthing.
#
# Two defects, one cause. A commit drops out of the branch minutes after it was
# made: both machines committed on one parent, one branch ref stayed, the other
# went to `refs/heads/<branch>.sync-conflict-*` (the access layer, 2026-11-03 and
# 11-05: 8.5 and 17 minutes later). git-guard then said the line "was never run",
# and a line prepared before the copy came committed on top. And a line prepared
# on one machine and run on the other died on a bare "No such file", or said its
# message file "was deleted outside git-guard" (2026-11-11).
#
# The race is laid out by hand: a second commit on the same parent is written into
# the ref, the first one's id into a conflict copy. The other machine is another
# `uname -n`, another VDX_HOST and an absent state directory.
#
# Run: bash tests/git-guard-two-machines.test.sh          (exit 0 = all pass)
#      bash tests/git-guard-two-machines.test.sh <part>…   one part, or several
# The parts share nothing — each has its own temporary directory — so with no
# argument they run at the same time.
#
# @see plugins/vdm-git/bin/git-guard-prepare
# @see docs/tasks/git-guard-commit-off-branch/workitem.md — DL #4–#7
# @see docs/tasks/git-guard-line-other-machine/workitem.md — DL #2

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_GUARD_SYNC_CHECK=off
unset GIT_GUARD_SHORT_DIR XDG_STATE_HOME VDX_HOST 2>/dev/null || true

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN="${GIT_GUARD_PLUGIN:-$REPO_ROOT/plugins/vdm-git}"
PREP="$PLUGIN/bin/git-guard-prepare"
REMINDER="$PLUGIN/scripts/git-guard-reminder.sh"

PARTS="dropped atrun reminder machine"
if [ $# -eq 0 ]; then
  OUT=$(mktemp -d 2>/dev/null || mktemp -d -t twomachinesout); trap 'rm -rf "$OUT"' EXIT
  for part in $PARTS; do bash "${BASH_SOURCE[0]}" "$part" > "$OUT/$part" 2>&1 & done
  wait
  PASS=0; FAIL=0
  for part in $PARTS; do
    cat "$OUT/$part"
    # A part that died before its last line is a failure, not a zero.
    read -r p f < <(sed -n 's/^part [a-z]*: \([0-9]*\) passed, \([0-9]*\) failed$/\1 \2/p' "$OUT/$part")
    [ -n "${f:-}" ] || { echo "  ✗ part $part did not reach its end"; p=0 f=1; }
    PASS=$((PASS + p)); FAIL=$((FAIL + f)); p="" f=""
  done
  printf '\ngit-guard-two-machines: %d passed, %d failed\n' "$PASS" "$FAIL"
  [ "$FAIL" -eq 0 ]; exit
fi

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3"$'\n'"      got: ${2:0:400}" ;; esac; }
says_not() {
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there"; return; }
  case "$2" in *"$3"*) bad "$1" "output should not mention: $3" ;; *) ok "$1" ;; esac
}
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }
json_ok() {
  if printf '%s' "$2" | python3 -c 'import json, sys; json.load(sys.stdin)' 2>/dev/null; then ok "$1"
  else bad "$1" "not JSON: ${2:0:200}"; fi
}

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t twomachines)
trap 'rm -rf "$TMP"' EXIT
TMP="$(cd "$TMP" && pwd -P)"
export HOME="$TMP/home" TMPDIR="$TMP/tmp"; mkdir -p "$HOME" "$TMPDIR"
STAMP="sync-conflict-20261103-143329-N223K43"

# This machine is `imac-one`, which its owner calls `one`.
NAMES="$TMP/names"; mkdir -p "$NAMES"
printf '#!/bin/sh\necho "${FAKE_NODE:-imac-one.local}"\n' > "$NAMES/uname"; chmod +x "$NAMES/uname"
export PATH="$NAMES:$PATH" VDX_HOST=one

# fresh <name> — a repository on `main` with one commit; D, BASE.
fresh() {
  D="$TMP/$1"; mkdir -p "$D"
  export GIT_GUARD_STATE_DIR="$TMP/state-$1"
  cd "$D" || exit 1
  git init -q .; git symbolic-ref HEAD refs/heads/main
  git config user.email t@t; git config user.name t
  printf 'old\n' > a.txt; printf 'old\n' > b.txt; git add .; git commit -qm base
  BASE=$(git rev-parse HEAD)
}
mine() { CLAUDE_CODE_SESSION_ID=mine "$PREP" "$@"; }
# prepare <message> <path>… — stages and prepares; LINE and CALL (the script).
prepare() {
  local m="$1" out; shift
  git add -- "$@"
  out=$(mine "$m" -- "$@" 2>/dev/null)
  LINE=${out%%$'\n'*}; CALL=$(printf '%s\n' "$out" | sed -n 's/^# short call: sh //p')
}
remind() { printf '{"session_id":"%s"}' "${1:-mine}" | bash "$REMINDER" 2>/dev/null; }
# other_commit [<parent>] — the other machine's commit: a new file c.txt on it.
other_commit() {
  ( export GIT_INDEX_FILE="$TMP/other-index"; git read-tree "${1:-$BASE}"
    blob=$(printf 'theirs\n' | git hash-object -w --stdin)
    git update-index --add --cacheinfo "100644,$blob,c.txt"
    git commit-tree -p "${1:-$BASE}" -m "theirs" "$(git write-tree)" )
}
# race — what Syncthing leaves: main is the other machine's commit, ours is in
# the copy. LOST, SHORT_LOST, COPY.
race() {
  LOST=$(git rev-parse HEAD); SHORT_LOST=$(git rev-parse --short HEAD)
  local b; b=$(git symbolic-ref HEAD)
  COPY=".git/$b.$STAMP"
  other_commit > ".git/$b.new"
  printf '%s\n' "$LOST" > "$COPY"
  mv -f ".git/$b.new" ".git/$b"
}

part_dropped() {
echo "== the line ran, and its commit dropped out of the branch =="
for how in short full; do
  fresh "dropped-$how"
  printf 'mine\n' > a.txt; prepare "[*] mine" a.txt
  if [ "$how" = short ]; then sh "$CALL" >/dev/null 2>&1; else sh -c "$LINE" >/dev/null 2>&1; fi
  eq "canary ($how): the line committed" "$(git log -1 --format=%s)" "[*] mine"
  race
  out=$(mine --pending 2>/dev/null); rc=$?
  eq "RED ($how): --pending does not call it waiting: exit 6" "$rc" "6"
  says "RED ($how): …it names the commit outside the branch" "$out" "commit $SHORT_LOST is not in main"
  says "RED ($how): …and the way back" "$out" "git cherry-pick $SHORT_LOST"
  says_not "RED ($how): …and prints no call to run" "$out" "sh $GIT_GUARD_STATE_DIR"
  out=$(remind)
  json_ok "($how) the reminder answers in JSON" "$out"
  says "RED ($how): the reminder names the commit" "$out" "$SHORT_LOST"
  says "RED ($how): …and git cherry-pick" "$out" "git cherry-pick $SHORT_LOST"
  says_not "RED ($how): …and does not say it is waiting to be run" "$out" "still waiting to be run"
  out=$(mine --verify-last 2>&1)
  says "RED ($how): --verify-last names it" "$out" "git cherry-pick $SHORT_LOST"
  says_not "RED ($how): …not 'has not been committed yet'" "$out" "has not been committed yet"
  mine --pending >/dev/null 2>&1; rc=$?
  eq "($how) …and leaves the record: asked again, the answer is the same" "$rc" "6"
done

echo "== the copy removed by hand: what the short call recorded still tells =="
fresh gone-copy
printf 'mine\n' > a.txt; prepare "[*] mine" a.txt; sh "$CALL" >/dev/null 2>&1; race
rm -f "$COPY"
out=$(mine --pending 2>/dev/null); rc=$?
eq "RED: no copy any more, and it is still not 'waiting': exit 6" "$rc" "6"
says "RED: …the commit is named" "$out" "git cherry-pick $SHORT_LOST"
says "RED: …undone on purpose is allowed for" "$out" "unless it was undone on purpose"
says "RED: the reminder says so too" "$(remind)" "git cherry-pick $SHORT_LOST"
git reset -q --hard; git cherry-pick "$LOST" >/dev/null 2>&1
eq "canary: brought back" "$(git log -1 --format=%s)" "[*] mine"
mine --pending >/dev/null 2>&1; rc=$?
eq "brought back ⇒ nothing waits, nothing is outside" "$rc" "1"
says "…and --verify-last audits the commit that is in the branch" "$(mine --verify-last 2>&1)" "matches what was prepared"

fresh gone-prep
printf 'mine\n' > a.txt; prepare "[*] mine" a.txt; sh "$CALL" >/dev/null 2>&1; race; rm -f "$COPY"
git reset -q --hard; printf 'next\n' > b.txt; git add b.txt
out=$(mine "[*] next" -- b.txt 2>&1 >/dev/null); rc=$?
eq "a new prep is not refused over it" "$rc" "0"
says "RED: …and says the previous commit is outside the branch" "$out" "git cherry-pick $SHORT_LOST"

echo "== what is not a dropped commit =="
fresh waiting
printf 'mine\n' > a.txt; prepare "[*] mine" a.txt
mine --pending >/dev/null 2>&1; rc=$?
eq "a line nobody ran still waits" "$rc" "0"
fresh reworded
printf 'mine\n' > a.txt; prepare "[*] mine" a.txt; sh "$CALL" >/dev/null 2>&1
git commit -q --amend -m "[*] reworded"
out=$(mine --pending 2>/dev/null); rc=$?
eq "RED guard: the commit reworded by an amend is in HEAD: void once, as before" "$rc" "5"
fresh rebased
printf 'mine\n' > a.txt; prepare "[*] mine" a.txt; sh "$CALL" >/dev/null 2>&1
was=$(git rev-parse HEAD); git update-ref refs/heads/main "$(other_commit)"; git reset -q --hard; git cherry-pick "$was" >/dev/null 2>&1
eq "canary: replayed" "$(git log -1 --format=%s) $(git rev-parse HEAD^)" "[*] mine $(git rev-list --max-count=1 --grep=theirs HEAD)"
mine --pending >/dev/null 2>&1; rc=$?
[ "$rc" -ne 6 ] && ok "a commit replayed on another parent is not 'outside'" || bad "a commit replayed on another parent is not 'outside'" "exit 6"

# The line stood on a local commit; both were replayed on the other machine's, and
# the file changed again since — so neither its parent nor its content is in HEAD,
# and only the message tells.
fresh rebased-two
printf 'one\n' > b.txt; git commit -qam "local"; printf 'mine\n' > a.txt; prepare "[*] mine" a.txt; sh "$CALL" >/dev/null 2>&1
was=$(git rev-parse HEAD); git update-ref refs/heads/main "$(other_commit)"; git reset -q --hard
git cherry-pick "$was^" "$was" >/dev/null 2>&1; printf 'later\n' > a.txt; git commit -qam "later"
eq "canary: two replayed, one on top" "$(git log --format=%s | tr '\n' ' ')" "later [*] mine local theirs base "
mine --pending >/dev/null 2>&1; rc=$?
[ "$rc" -ne 6 ] && ok "a line's commit replayed with its parent is not 'outside'" || bad "a line's commit replayed with its parent is not 'outside'" "exit 6"
fresh carried
printf 'mine\n' > a.txt; prepare "[*] mine" a.txt; git switch -q -c other; sh "$CALL" >/dev/null 2>&1; git switch -q main
mine --pending >/dev/null 2>&1; rc=$?
eq "a commit another branch holds is not 'outside': void once, as before" "$rc" "5"

# A commit-msg hook rewrites the message, so only the recorded commit can tell. The
# copy, which git lists as one more branch, does not make the commit "held".
fresh hooked; mkdir -p .git/hooks
printf '#!/bin/sh\necho "Ticket: PROJ-123" >> "$1"\n' > .git/hooks/commit-msg; chmod +x .git/hooks/commit-msg
printf 'mine\n' > a.txt; prepare "[*] mine" a.txt; sh "$CALL" >/dev/null 2>&1; race
mine --pending >/dev/null 2>&1; rc=$?
eq "RED: a message rewritten by a hook, the copy still there ⇒ exit 6" "$rc" "6"
}

part_atrun() {
echo "== a copy that came between the prep and the run =="
# refuses <what> [<branch>] — LINE is run with a copy in place: nothing committed, copy named;
# the copy gone, the same line commits.
refuses() {
  local before out rc
  git rev-parse HEAD > ".git/refs/heads/${2:-main}.$STAMP"
  before=$(git rev-parse HEAD)
  out=$(sh -c "$LINE" 2>&1); rc=$?
  eq "RED ($1): the line fails" "$rc" "1"
  says "RED ($1): …naming the copy" "$out" "refs/heads/${2:-main}.$STAMP"
  says "RED ($1): …and that nothing was committed" "$out" "nothing committed"
  eq "RED ($1): …and nothing was" "$(git rev-parse HEAD)" "$before"
  rm -f ".git/refs/heads/${2:-main}.$STAMP"
  sh -c "$LINE" >/dev/null 2>&1; rc=$?
  eq "($1) the copy gone, the same line commits" "$rc" "0"
}
fresh run-inline; printf 'mine\n' > a.txt; prepare "[*] mine" a.txt; refuses "path list"
fresh run-long; printf 'mine\n' > a.txt; printf 'mine\n' > b.txt
export GIT_GUARD_PATHSPEC_INLINE_MAX=1; prepare "[*] mine" a.txt b.txt; unset GIT_GUARD_PATHSPEC_INLINE_MAX
says "canary: the long form" "$LINE" "--pathspec-from-file"
refuses "paths in a file"
fresh run-whole; printf 'a.txt\n' > .gitignore; git add .gitignore; git rm -q --cached a.txt
LINE=$(mine "[*] untrack" 2>/dev/null | head -n 1)
says_not "canary: the whole-index form" "$LINE" " -- 'a.txt'"
refuses "whole index"
fresh run-nested; printf 'mine\n' > a.txt; prepare "[*] mine" a.txt; mkdir -p .git/refs/heads/feature/deep
refuses "another branch, with slashes" feature/deep/x
fresh run-short; printf 'mine\n' > a.txt; prepare "[*] mine" a.txt
printf '%s\n' "$BASE" > ".git/refs/heads/main.$STAMP"
out=$(sh "$CALL" 2>&1)
says "RED: the short call refuses too" "$out" "main.$STAMP"
rm -f ".git/refs/heads/main.$STAMP"
sh "$CALL" >/dev/null 2>&1; eq "…and stays, to run once the copy is gone" "$(git log -1 --format=%s)" "[*] mine"
fresh run-worktree; git worktree add -q -b side "$TMP/run-worktree-side"; cd "$TMP/run-worktree-side" || exit 1
printf 'mine\n' > a.txt; prepare "[*] mine" a.txt
printf '%s\n' "$BASE" > "$D/.git/refs/heads/main.$STAMP"
says "RED: from a linked worktree the copy is seen in the common .git" "$(sh -c "$LINE" 2>&1)" "main.$STAMP"

}

part_reminder() {
echo "== the reminder: every prompt, a line on record or not =="
fresh nobody
printf 'mine\n' > a.txt; git add a.txt; git commit -qm "[*] by nobody's line"; race
git reset -q --hard
out=$(remind stranger)
json_ok "a JSON answer" "$out"
says "RED: a dropped commit with no line of ours, the tree clean ⇒ named" "$out" "commit $SHORT_LOST"
# The subject is someone's text, and this goes to the assistant among directives
# (automated security review of 48aa6df): the id is enough, git show has the rest.
says_not "RED: …without its subject" "$out" "by nobody"
says "RED: …with git cherry-pick" "$out" "git cherry-pick $SHORT_LOST"
says "RED: …and the copy to delete" "$out" "refs/heads/main.$STAMP"
says "RED: --verify-last names it with no line on record" "$(mine --verify-last 2>&1)" "git cherry-pick $SHORT_LOST"
mkdir sub-dir; out=$(cd sub-dir && remind stranger)
says "RED: …asked from a subdirectory" "$out" "git cherry-pick $SHORT_LOST"
git cherry-pick "$LOST" >/dev/null 2>&1
out=$(remind stranger)
says "RED: brought back, the copy still there ⇒ delete the copy" "$out" "already back in main"
says_not "RED: …no second cherry-pick" "$out" "git cherry-pick"
rm -f "$COPY"
says_not "the copy gone ⇒ nothing about it" "$(remind stranger)x" "sync-conflict"

fresh two-lost
printf 'one\n' > a.txt; git add a.txt; git commit -qm one; first=$(git rev-parse --short HEAD)
printf 'two\n' > b.txt; git add b.txt; git commit -qm two; race; git reset -q --hard
says "RED: two commits dropped ⇒ both, the older first" "$(remind)" "git cherry-pick $first $SHORT_LOST"
printf 'x\n' > d.txt; git add d.txt
says "RED: …and in the refusal of a prep" "$(mine "[*] on top" -- d.txt 2>&1)" "git cherry-pick $first $SHORT_LOST"

fresh nested-branch; git switch -q -c feature/deep/x
printf 'mine\n' > a.txt; git add a.txt; git commit -qm "deep"; race; git reset -q --hard
says "RED: a branch with slashes" "$(remind)" "not in feature/deep/x"
git switch -q main
says "RED: …and from another branch, where to bring it back" "$(remind)" "on feature/deep/x"

fresh odd-branch; git switch -q -c 'x;$(id)`id`"y'
printf 'mine\n' > a.txt; git add a.txt; git commit -qm "odd"; race; git reset -q --hard
out=$(remind)
json_ok "a branch with shell characters in its name: a JSON answer" "$out"
says "RED: …the characters are masked" "$out" "not in x???id??id??y"
says_not "RED: …in the copy's name too" "$out" '$(id)'

fresh with-waiting; printf 'mine\n' > a.txt; prepare "[*] mine" a.txt
printf '%s\n' "$BASE" > ".git/refs/heads/main.$STAMP"
out=$(remind)
says "RED: a line waits and a copy lies ⇒ the copy" "$out" "nothing lost"
says_not "RED: …and no call that would refuse" "$out" "$CALL"
says "RED: …saying the line waits for the copy to go" "$out" "a commit line that is waiting refuses until then"
mkdir -p .claude; printf '{"git-guard":{"mode":"silent"}}\n' > .claude/vdm-plugins.json
eq "silent stays silent" "$(remind)" ""

echo "== without copies: not one process more =="
# Every external command of the reminder and the helper goes through a shim that
# counts it. The numbers are those of vdm-git 2.37.2, before this check, less the
# `dirname` calls the reminder stopped making in 2.41.0: 4 with a line waiting, 3 without.
SHIMS="$TMP/shims"; mkdir -p "$SHIMS"; COUNT="$TMP/launches"
for c in git find grep sed awk cat cut tr head sort date basename dirname jq python3 uname ls wc paste xargs mkdir mv rm touch stat; do
  real=$(PATH="${PATH#"$NAMES:"}" type -aP "$c" | grep -v /rm-guard/ | head -n 1); [ -n "$real" ] || continue
  printf '#!/bin/sh\necho %s >> "%s"\nexec "%s" "$@"\n' "$c" "$COUNT" "$real" > "$SHIMS/$c"; chmod +x "$SHIMS/$c"
done
launches() { : > "$COUNT"; PATH="$SHIMS:$PATH" remind "$1" >/dev/null; grep -c . "$COUNT"; }
fresh count; printf 'mine\n' > a.txt; prepare "[*] mine" a.txt
n_wait=$(launches mine); n_wait_git=$(grep -c '^git$' "$COUNT")
eq "a line waiting: git launches" "$n_wait_git" "${EXPECT_WAIT_GIT:-6}"
eq "a line waiting: all launches" "$n_wait" "${EXPECT_WAIT:-21}"
fresh count-clean
n_clean=$(launches mine); n_clean_git=$(grep -c '^git$' "$COUNT")
eq "a clean tree, no line: git launches" "$n_clean_git" "${EXPECT_CLEAN_GIT:-3}"
eq "a clean tree, no line: all launches" "$n_clean" "${EXPECT_CLEAN:-10}"

}

part_machine() {
echo "== a line prepared on another machine =="
fresh machine; printf 'mine\n' > a.txt; prepare "[*] mine" a.txt
says "RED: the short call names the machine in its own path" "$CALL" ".run-on-one.sh"
says "…so the shell's own error names it" "$(sh "$CALL.gone-elsewhere" 2>&1)" "run-on-one"
eq "…--pending prints the same call" "$(mine --pending 2>/dev/null | head -n 1)" "sh $CALL"
printf 'Run `sh %s`.' "$CALL" | mine --check-handoff >/dev/null 2>&1; rc=$?
eq "RED: …the end-of-turn check knows it for the waiting line" "$rc" "0"
printf 'Run `sh %s`.' "${CALL%.run-on-*}7.run-on-one.sh" | mine --check-handoff >/dev/null 2>&1; rc=$?
eq "RED: …and another one, named so, for a wrong one" "$rc" "1"
mv "$GIT_GUARD_STATE_DIR" "$GIT_GUARD_STATE_DIR.away"      # the state stays on the machine of the prep
before=$(git rev-parse HEAD)
out=$(GIT_GUARD_STATE_DIR="$TMP/state-two" VDX_HOST=two FAKE_NODE=imac-two.local sh -c "$LINE" 2>&1); rc=$?
eq "the full line on the other machine fails" "$rc" "1"
says "RED: …naming the machine it was prepared on" "$out" "prepared on the machine one"
says "RED: …and that nothing was committed" "$out" "nothing committed"
says_not "RED: …not 'deleted outside git-guard'" "$out" "deleted outside"
says_not "…and no bare 'No such file'" "$out" "No such file"
eq "…and commits nothing" "$(git rev-parse HEAD)" "$before"
out=$(env -u VDX_HOST FAKE_NODE=imac-two sh -c "$LINE" 2>&1)
says "RED: …with no vdx name there either" "$out" "prepared on the machine one"
out=$(sh -c "$LINE" 2>&1)
says "on its own machine a file gone is still 'deleted outside'" "$out" "deleted outside git-guard"
out=$(env -u VDX_HOST FAKE_NODE=imac-one.lan sh -c "$LINE" 2>&1)
says "…and with no vdx name in that shell, on another network" "$out" "deleted outside git-guard"
if command -v zsh >/dev/null 2>&1; then
  out=$(VDX_HOST=two FAKE_NODE=imac-two zsh -fc "$LINE" 2>&1)
  says "…in zsh, the owner's shell, too" "$out" "prepared on the machine one"
fi
mv "$GIT_GUARD_STATE_DIR.away" "$GIT_GUARD_STATE_DIR"
sh -c "$LINE" >/dev/null 2>&1; rc=$?
eq "back where it was prepared, the line commits" "$rc" "0"

fresh machine-system; printf 'mine\n' > a.txt; unset VDX_HOST; prepare "[*] mine" a.txt
says "RED: no vdx name ⇒ the system's, without its domain" "$CALL" ".run-on-imac-one.sh"
fresh machine-odd; printf 'mine\n' > a.txt; export VDX_HOST="o'n e/../x"; prepare "[*] mine" a.txt
case "${CALL##*.run-on-}" in *[!A-Za-z0-9_.-]*|*..*|"") bad "RED: an odd name is made fit for a path" "$CALL" ;; *) ok "RED: an odd name is made fit for a path" ;; esac
sh "$CALL" >/dev/null 2>&1; eq "…and the call runs" "$(git log -1 --format=%s)" "[*] mine"
export VDX_HOST=one

fresh machine-old; printf 'mine\n' > a.txt; prepare "[*] mine" a.txt
old="${CALL%%.run-on-*}"; old="${old%.sh}.sh"; [ "$old" = "$CALL" ] || mv "$CALL" "$old"
eq "a call written before this version, under the bare name, is still found" "$(mine --pending 2>/dev/null | head -n 1)" "sh $old"
mine --supersede "[*] again" -- a.txt >/dev/null 2>&1
says "…and its stub takes its own place" "$(sh "$old" 2>&1)" "replaced by a newer line"

fresh machine-renamed; printf 'mine\n' > a.txt; prepare "[*] mine" a.txt
eq "RED: asked with no vdx name in the environment, the same call" "$(env -u VDX_HOST CLAUDE_CODE_SESSION_ID=mine "$PREP" --pending 2>/dev/null | head -n 1)" "sh $CALL"

}

for part in "$@"; do
  PASS=0; FAIL=0
  "part_$part"
  printf 'part %s: %d passed, %d failed\n' "$part" "$PASS" "$FAIL"
  TOTAL=$((${TOTAL:-0} + FAIL))
done
[ "$TOTAL" -eq 0 ]
