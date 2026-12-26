#!/bin/bash
# git-guard-prepare.test.sh — RED TESTS for the commit-command emitter.
#
# A gate does not exist until you have watched it FAIL (docs/model/suite.md).
# This helper is not a gate but it makes the same kind of promise: the command
# it prints commits EXACTLY the paths it names and nothing else. Green output
# proves nothing on its own — a command that prints is not a command that
# commits the right thing. So the assertions below check what git actually
# receives after the emitted line goes through a shell, and every refusal path
# is exercised in the direction where it must refuse.
#
# The whole reason this file exists: `git commit -- <paths>` commits the
# WORKING TREE version of those paths, not the staged one. That is a silent
# wrong-content failure, which is exactly the class a test suite has to own
# because no human notices it in review.
#
# Run: bash tests/git-guard-prepare.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm-git/bin/git-guard-prepare
# @see docs/tasks/git-guard-explicit-file-list/workitem.md — DL #4, #5, #6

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
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true

# Nor the machine's git config: git 2.54 runs a hook declared there
# (`hook.<name>.command`) on every commit, a fixture's included — the case is
# in tests/gates.test.sh.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# The helper scopes its files by the harness's session id. This suite is run
# from inside a live session as often as from a terminal, so the variable is
# cleared here and set only by the tests that are about sessions — otherwise
# every other assertion would silently test whichever scope the runner is in.
unset CLAUDE_CODE_SESSION_ID 2>/dev/null || true

# The helper asks Syncthing about the commit's files when the machine has the
# command. Every test but the ones about it runs with the check off: they are
# about other refusals, and a real Syncthing answer would make them depend on
# the machine and cost a launch each.
export GIT_GUARD_SYNC_CHECK=off

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PREP="$REPO_ROOT/plugins/vdm-git/bin/git-guard-prepare"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }

expect_exit() {
  # expect_exit <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected exit $2, got $3"; fi
}
expect_says() {
  case "$2" in
    *"$3"*) ok "$1" ;;
    *)      bad "$1" "output did not mention: $3" ;;
  esac
}
expect_not_says() {
  # An empty haystack contains nothing, so absence there proves nothing
  # (tests/harness-asserts.test.sh). Silence is asserted as silence.
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there; assert silence instead"; return; }
  case "$2" in
    *"$3"*) bad "$1" "output should NOT mention: $3" ;;
    *)      ok "$1" ;;
  esac
}
expect_silent() {
  # expect_silent <desc> <output>
  if [ -z "$2" ]; then ok "$1"; else bad "$1" "expected no output, got: $2"; fi
}
expect_eq() {
  # expect_eq <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$2], got [$3]"; fi
}

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t ggprep)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT
# The helper keeps its files in the user's state directory
# (~/.local/state/vdm-git); a suite keeps them in its own. Each fixture points
# the state directory at its own tmp/ beside TMPDIR, and this default catches a
# prep run before any fixture does.
export GIT_GUARD_SHORT_DIR="$TMP/short" GIT_GUARD_STATE_DIR="$TMP/state"

# Fresh repo with one base commit. Each test gets its own so state cannot leak.
new_repo() {
  local d="$TMP/$1"
  rm -rf "$d"; mkdir -p "$d/tmp"
  (
    cd "$d" || exit 1
    git init -q .
    git config user.email t@t
    git config user.name t
    git config commit.gpgsign false
    printf 'base\n' > .keep
    git add .keep
    git commit -qm base
  )
  printf '%s' "$d"
}

# Run the emitted command through a shell, as the user would.
run_emitted() { eval "$1"; }

printf '\n=== path list ===\n'

d=$(new_repo basic); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; printf 'b\n' > b.txt
git add a.txt b.txt
out=$("$PREP" "[*] two files" 2>&1); rc=$?
expect_exit "two staged files → exit 0" 0 "$rc"
expect_says "emits pathspec separator" "$out" " -- "
expect_says "names a.txt" "$out" "'a.txt'"
expect_says "names b.txt" "$out" "'b.txt'"

printf '\n=== the defect from the brief: a parallel session stages its own ===\n'

d=$(new_repo parallel); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'mine\n' > mine.txt
git add mine.txt
cmd=$("$PREP" "[*] mine only")
printf 'theirs\n' > theirs.txt
git add theirs.txt              # neighbouring agent, after prep, before run
run_emitted "$cmd" >/dev/null 2>&1
if git cat-file -e HEAD:theirs.txt 2>/dev/null; then
  bad "foreign staged file kept out of the commit" "theirs.txt leaked into HEAD"
else
  ok "foreign staged file kept out of the commit"
fi
expect_eq "foreign file still staged afterwards" "theirs.txt" "$(git diff --cached --name-only)"

printf '\n=== refusals ===\n'

d=$(new_repo empty); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
out=$("$PREP" "[*] nothing" 2>&1); rc=$?
expect_exit "empty index → exit 1" 1 "$rc"
expect_says "empty index names the fix" "$out" "git add"
expect_not_says "empty index emits no command" "$out" "git commit -F"

d=$(new_repo diverge); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'staged\n' > a.txt
git add a.txt
printf 'worktree\n' > a.txt      # edited after `git add`
out=$("$PREP" "[*] diverged" 2>&1); rc=$?
expect_exit "index≠worktree → exit 1" 1 "$rc"
expect_says "divergence names the offending path" "$out" "a.txt"
expect_says "divergence explains the loss" "$out" "discard what is staged"
expect_not_says "divergence emits no command" "$out" "git commit -F"

# The refusal must be scoped to the listed paths, not the whole tree — a stray
# dirty file elsewhere is not a reason to block a commit that never names it.
printf 'staged\n' > b.txt
git add b.txt
printf 'dirty\n' > b.txt
git checkout -q -- a.txt 2>/dev/null || true
git reset -q a.txt
printf 'clean-staged\n' > c.txt
git add c.txt
out=$("$PREP" "[*] scoped" -- c.txt 2>&1); rc=$?
expect_exit "divergence outside the named paths does not block" 0 "$rc"
expect_says "scoped emit names only c.txt" "$out" "'c.txt'"
expect_not_says "scoped emit omits b.txt" "$out" "'b.txt'"

printf '\n=== explicit subset ===\n'

d=$(new_repo subset); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; printf 'b\n' > b.txt
git add a.txt b.txt
cmd=$("$PREP" "[*] subset" -- a.txt)
expect_not_says "explicit subset omits the unlisted path" "$cmd" "'b.txt'"
run_emitted "$cmd" >/dev/null 2>&1
if git cat-file -e HEAD:b.txt 2>/dev/null; then
  bad "unlisted staged file stays out of the commit" "b.txt leaked into HEAD"
else
  ok "unlisted staged file stays out of the commit"
fi

out=$("$PREP" "[*] bad args" a.txt 2>&1); rc=$?
expect_exit "paths without the -- separator → exit 1" 1 "$rc"
expect_says "bad args explain the separator" "$out" "--"

printf '\n=== renames (the trap the brief got backwards) ===\n'
# git reports `git mv` as ONE rename entry naming only the destination. A
# commit built from that list records the addition without the deletion and
# leaves the old path in the tree. --no-renames is what prevents it.

d=$(new_repo rename); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'x\n' > old.txt
git add old.txt
git commit -qm "add old.txt"
git mv old.txt new.txt
cmd=$("$PREP" "[*] rename")
expect_says "rename lists the destination" "$cmd" "'new.txt'"
expect_says "rename ALSO lists the source" "$cmd" "'old.txt'"
run_emitted "$cmd" >/dev/null 2>&1
if git cat-file -e HEAD:old.txt 2>/dev/null; then
  bad "old path removed from the commit tree" "old.txt survived the rename commit"
else
  ok "old path removed from the commit tree"
fi
expect_eq "new path present in the commit tree" "x" "$(git show HEAD:new.txt)"

printf '\n=== deletions ===\n'

d=$(new_repo delete); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'x\n' > gone.txt
git add gone.txt
git commit -qm "add gone.txt"
git rm -q gone.txt
cmd=$("$PREP" "[*] delete")
run_emitted "$cmd" >/dev/null 2>&1
if git cat-file -e HEAD:gone.txt 2>/dev/null; then
  bad "deletion recorded in the commit" "gone.txt still in HEAD"
else
  ok "deletion recorded in the commit"
fi

printf '\n=== nested paths ===\n'
# Every other fixture in this file sits at the repo root. That gap was found the
# hard way: a real commit naming only paths under `tests/` produced an empty
# commit, and the suite could not say whether the pathspec form was to blame
# because it had never once exercised a nested path. The diagnostic
# (references/verify-pathspec-subdir.sh) exonerated the form — but the coverage
# hole was real either way, and a suite that cannot answer "was it us?" is not
# doing its job.

d=$(new_repo nested); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p sub/deeper
printf 'x\n' > sub/a.sh
printf 'y\n' > sub/deeper/b.sh
git add sub
cmd=$("$PREP" "[*] nested")
expect_says "nested path is named in full" "$cmd" "'sub/a.sh'"
expect_says "doubly-nested path is named in full" "$cmd" "'sub/deeper/b.sh'"
run_emitted "$cmd" >/dev/null 2>&1
for p in sub/a.sh sub/deeper/b.sh; do
  if git cat-file -e "HEAD:$p" 2>/dev/null; then
    ok "committed from a directory absent in HEAD: $p"
  else
    bad "committed from a directory absent in HEAD: $p" "not in HEAD"
  fi
done

# A sibling left unnamed must survive untouched — the scoping property, checked
# where it is least obvious: inside a directory the commit does create.
d=$(new_repo nested_sibling); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p sub
printf 'x\n' > sub/named.sh
printf 'y\n' > sub/unnamed.sh
git add sub
cmd=$("$PREP" "[*] nested subset" -- sub/named.sh)
run_emitted "$cmd" >/dev/null 2>&1
git cat-file -e HEAD:sub/named.sh 2>/dev/null \
  && ok "named sibling committed" || bad "named sibling committed" "missing"
git cat-file -e HEAD:sub/unnamed.sh 2>/dev/null \
  && bad "unnamed sibling stays out" "sub/unnamed.sh leaked" || ok "unnamed sibling stays out"

printf '\n=== path quoting ===\n'
# Non-ASCII, spaces and an embedded single quote must survive the round trip
# through the shell. `-z` is what keeps git from C-quoting the first class.

d=$(new_repo quoting); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'x\n' > 'кириллица.md'
printf 'x\n' > 'с пробелом.md'
printf 'x\n' > "it's.md"
git add 'кириллица.md' 'с пробелом.md' "it's.md"
cmd=$("$PREP" "[*] quoting")
expect_not_says "no C-quoted octal escapes" "$cmd" '\3'
run_emitted "$cmd" >/dev/null 2>&1
for p in 'кириллица.md' 'с пробелом.md' "it's.md"; do
  if git cat-file -e "HEAD:$p" 2>/dev/null; then
    ok "committed intact: $p"
  else
    bad "committed intact: $p" "not found in HEAD"
  fi
done

printf '\n=== long lists switch to --pathspec-from-file ===\n'

d=$(new_repo longlist); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
i=1; while [ $i -le 25 ]; do printf '%s\n' "$i" > "f$i.txt"; i=$((i+1)); done
git add .
cmd=$("$PREP" "[*] many")
expect_says "over threshold uses --pathspec-from-file" "$cmd" "--pathspec-from-file="
expect_says "over threshold uses NUL separation" "$cmd" "--pathspec-file-nul"
run_emitted "$cmd" >/dev/null 2>&1
expect_eq "all 25 paths committed" "25" "$(git show --name-only --format= HEAD | grep -c .)"

# Under the threshold the inline form must be kept — the companion file is an
# escape hatch for unreadable lines, not the default.
d=$(new_repo shortlist); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt
git add a.txt
cmd=$("$PREP" "[*] few")
expect_not_says "under threshold stays inline" "$cmd" "--pathspec-from-file"

printf '\n=== superseding a prepared line ===\n'
# The incident this section exists for: a line was prepared, the owner sent
# corrections instead of running it, a second line was prepared — and the FIRST
# one, still in the scrollback and still perfectly valid, was the one that ran.
# The commit went out carrying the superseded message, and nothing said so.
#
# So the contract is not "two preps must not overwrite each other" — that was
# the old one, and it is what kept the stale line alive. It is the opposite:
# superseding must KILL the earlier line, loudly enough that running it fails
# rather than committing something that has moved on. Superseding is asked for
# with --supersede; without it a waiting line is left alone (next section).

# msg_path <emitted command> — the -F argument, unquoted. shell_quote always
# single-quotes, so the first quoted field after `-F` is the message path.
# The line is the first line of a prep's stdout; the second names its short call.
msg_path() { printf '%s\n' "$1" | sed -n -e "1{s/.*git commit -F '//" -e "s/'.*$//" -e "p;}"; }

d=$(new_repo supersede); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt
git add a.txt
stale=$("$PREP" "[*] first wording")
fresh=$("$PREP" --supersede "[*] corrected wording" 2>/dev/null)

if [ "$(msg_path "$stale")" = "$(msg_path "$fresh")" ]; then
  bad "the second prep gets its own message file" "both preps point at $(msg_path "$fresh")"
else
  ok "the second prep gets its own message file"
fi
if [ -e "$(msg_path "$stale")" ]; then
  bad "the superseded message file is deleted" "$(msg_path "$stale") survived"
else
  ok "the superseded message file is deleted"
fi

out=$(run_emitted "$stale" 2>&1); rc=$?
expect_exit "the superseded line refuses to run" 1 "$rc"
expect_says "…and says it is void" "$out" "this line is void"
expect_says "RED: …and why: replaced by a newer line (git-guard-line-lifetime, DL #2)" "$out" "replaced by a newer line"
expect_eq "the superseded line commits nothing" "base" "$(git log -1 --format=%s)"
run_emitted "$fresh" >/dev/null 2>&1
expect_eq "the current line commits the corrected message" "[*] corrected wording" "$(git log -1 --format=%s)"
# The next prep sweeps the committed line away, and leaves its reason behind.
printf 'c\n' > c.txt; git add c.txt
"$PREP" "[*] next" >/dev/null 2>&1
out=$(run_emitted "$fresh" 2>&1); rc=$?
expect_exit "a line run once and swept refuses to run again" 1 "$rc"
expect_says "RED: …saying it was already committed, and as what" "$out" "already committed as $(git rev-parse --short=7 HEAD)"
expect_eq "…and commits nothing" "[*] corrected wording" "$(git log -1 --format=%s)"

# Deleting is not enough on its own: a freed name can be handed out again, and
# then an older scrollback line is silently re-pointed at a newer message. So a
# path is never issued twice, not even after its prep was properly consumed.
d=$(new_repo no_reuse); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
c1=$("$PREP" "[*] one")
run_emitted "$c1" >/dev/null 2>&1
printf 'b\n' > b.txt; git add b.txt
c2=$("$PREP" "[*] two")
if [ "$(msg_path "$c1")" = "$(msg_path "$c2")" ]; then
  bad "a consumed prep's path is not issued again" "reused $(msg_path "$c1")"
else
  ok "a consumed prep's path is not issued again"
fi

# Whatever the history, at most one trio survives. Nineteen live message files
# in one session's TMPDIR is what the previous scheme left behind, and every one
# of them was a runnable command.
d=$(new_repo one_trio); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
i=1
while [ $i -le 4 ]; do
  printf '%s\n' "$i" > "f$i.txt"; git add "f$i.txt"
  "$PREP" --supersede "[*] prep $i" >/dev/null 2>&1
  i=$((i+1))
done
expect_eq "one message file survives four preps" "1" "$(ls -1 "$TMPDIR"/*.txt   2>/dev/null | grep -c .)"
expect_eq "one paths file survives four preps"   "1" "$(ls -1 "$TMPDIR"/*.paths 2>/dev/null | grep -c .)"
expect_eq "one meta file survives four preps"    "1" "$(ls -1 "$TMPDIR"/*.meta  2>/dev/null | grep -c .)"
# The survivor must be a matched set — a message paired with someone else's path
# list would commit one prep's wording over the other's files.
surv=$(ls -1 "$TMPDIR"/*.txt); surv="${surv%.txt}"
if [ -f "$surv.paths" ] && [ -f "$surv.meta" ]; then
  ok "the surviving message file has its own companions"
else
  bad "the surviving message file has its own companions" "incomplete trio: $surv"
fi

# Files from the pre-token scheme carry no .meta. They are precisely what
# accumulated, and they go without comment: HEAD moved past them long ago, so
# there is nothing to report — only litter to clear.
d=$(new_repo legacy); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
br=$(git symbolic-ref --quiet --short HEAD)
legacy="$TMPDIR/$(basename "$d")-${br}-commit"
printf 'stale message\n' > "$legacy.txt"
: > "$legacy.paths"
printf 'x\n' > a.txt; git add a.txt
out=$("$PREP" "[*] fresh" 2>&1 >/dev/null)
if [ -e "$legacy.txt" ] || [ -e "$legacy.paths" ]; then
  bad "a pre-token leftover is swept" "$legacy.txt survived"
else
  ok "a pre-token leftover is swept"
fi
expect_silent "sweeping an already-audited leftover says nothing" "$out"

# Unborn HEAD: no commits at all, so every prep's recorded HEAD is empty. The
# empty value must not read as "this prep was consumed" — nor make each prep
# take a fresh name and leak the ones before it.
d="$TMP/unborn"; rm -rf "$d"; mkdir -p "$d/tmp"
cd "$d" || exit 1
git init -q .; git config user.email t@t; git config user.name t
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
"$PREP" "[*] one" > /dev/null 2>&1
out=$("$PREP" --supersede "[*] two" 2>&1 >/dev/null)
expect_eq "unborn HEAD leaves one message file" "1" "$(ls -1 "$TMPDIR"/*.txt 2>/dev/null | grep -c .)"
expect_says "unborn HEAD still reports the superseded line" "$out" "never run"

printf '\n=== a dead line stops before the hooks ===\n'
# Git runs pre-commit before it reads -F. A line whose message file is gone ran
# the project's whole pre-commit first, on whatever its paths held by then, and
# could be stopped by a gate complaining about someone else's work (2026-10-06:
# a line from the day before, run again from the scrollback). The line now
# checks its own message file first. The live line is the control: the same
# hook DOES run for it, so "the hook did not run" is not a hook that never could.

d=$(new_repo dead_before_hooks); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf '#!/bin/sh\necho ran >> "$(git rev-parse --git-dir)/hook-ran"\n' > .git/hooks/pre-commit
chmod +x .git/hooks/pre-commit
git config core.hooksPath .git/hooks     # a global hooksPath would bypass the fixture's hook
printf 'a\n' > a.txt; git add a.txt
dead=$("$PREP" "[*] dead")
printf 'b\n' > b.txt; git add b.txt
live=$("$PREP" --supersede "[*] live" 2>/dev/null)
case "$dead" in
  "( cd '"*"' || exit 1; [ -f "*) ok "the line opens with its message-file check, once in its directory" ;;
  *)        bad "the line opens with its message-file check" "${dead:0:80}" ;;
esac
out=$(run_emitted "$dead" 2>&1); rc=$?
expect_exit "RED: a dead line → exit 1" 1 "$rc"
expect_says "…saying it is void" "$out" "this line is void"
if [ -e .git/hook-ran ]; then
  bad "RED: …before the pre-commit hook runs" "the hook ran for a dead line"
else
  ok "RED: …before the pre-commit hook runs"
fi
run_emitted "$live" >/dev/null 2>&1; rc=$?
expect_exit "the live line still commits" 0 "$rc"
if [ -e .git/hook-ran ]; then
  ok "…and the same hook does run for it (control)"
else
  bad "…and the same hook does run for it (control)" "no marker: the fixture's hook never runs"
fi

printf '\n=== a line still waiting is not replaced without --supersede ===\n'
# Field cases (executor 2026-10-03, echelon 2026-10-06): a line was prepared
# again after every note added to a crystal, while the owner was still talking
# or still sending a letter — four lines with none run, sixteen with seven run.
# The "never run" notice came after the deletion, so it reported each dead line
# and prevented none. A waiting line usually means the user is not done.

d=$(new_repo waiting); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
first=$("$PREP" "[*] the block")
printf 'b\n' > b.txt; git add b.txt
out=$("$PREP" "[*] the block, again" 2>&1); rc=$?
expect_exit "RED: a second prep while the line waits → refused" 1 "$rc"
expect_not_says "…and hands off no new line" "$out" "git commit -F"
expect_says "…names what is waiting" "$out" "[*] the block"
expect_says "…and the way to replace it on purpose" "$out" "--supersede"
if [ -e "$(msg_path "$first")" ]; then
  ok "RED: …and deletes nothing — the waiting line still has its message file"
else
  bad "RED: …and deletes nothing — the waiting line still has its message file" "$(msg_path "$first") was deleted"
fi
expect_eq "…and leaves one message file" "1" "$(ls -1 "$TMPDIR"/*.txt 2>/dev/null | grep -c .)"

# The refusal promises that edits to the waiting line's paths ride with it
# once staged — an unstaged one stops the line (next section).
printf 'a, edited after the prep\n' > a.txt
git add a.txt
run_emitted "$first" >/dev/null 2>&1; rc=$?
expect_exit "the waiting line runs after the refusal" 0 "$rc"
expect_eq "…with its own message" "[*] the block" "$(git log -1 --format=%s)"
expect_eq "…and an edit made after the prep rides with it" "a, edited after the prep" "$(git show HEAD:a.txt)"

out=$("$PREP" "[*] next block" 2>&1 >/dev/null); rc=$?
expect_exit "once the line has run, the next prep is not refused" 0 "$rc"
expect_not_says "…and says nothing about a waiting line" "${out:-(silent)}" "still waiting"

printf '\n=== a path changed after it was staged stops the line ===\n'
# Field case (the machines agent, 2026-10-24): a parallel session appended to two files a
# waiting line named; the line took them from the worktree and the commit was
# pushed, push being the deploy there. The prep refuses that divergence; the
# line now refuses it too, where it happens. The clean run and the staged edit
# are the controls: the same line commits, so "refused" is not a line that never
# could commit.

d=$(new_repo drift_run); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf '#!/bin/sh\necho ran >> "$(git rev-parse --git-dir)/hook-ran"\n' > .git/hooks/pre-commit
chmod +x .git/hooks/pre-commit
git config core.hooksPath .git/hooks
printf 'a\n' > a.txt; printf 'b\n' > 'b c.txt'; git add a.txt 'b c.txt'
line=$("$PREP" "[*] drift" -- a.txt 'b c.txt')
base=$(git rev-parse HEAD)
printf "a neighbour's line\n" >> 'b c.txt'
out=$(run_emitted "$line" 2>&1); rc=$?
expect_exit "RED: an unstaged edit to a listed path → the line exits 1" 1 "$rc"
expect_says "…naming the path" "$out" "b c.txt"
expect_says "…and saying nothing was committed" "$out" "changed after they were staged; nothing committed"
expect_eq "…and HEAD has not moved" "$base" "$(git rev-parse HEAD)"
if [ -e .git/hook-ran ]; then
  bad "RED: …before the pre-commit hook runs" "the hook ran for a drifted line"
else
  ok "RED: …before the pre-commit hook runs"
fi
git add 'b c.txt'
run_emitted "$line" >/dev/null 2>&1; rc=$?
expect_exit "staged, the same line commits (control)" 0 "$rc"
expect_eq "…with the staged edit in it" "b
a neighbour's line" "$(git show HEAD:'b c.txt')"

d=$(new_repo drift_long); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; printf 'b\n' > b.txt; git add a.txt b.txt
line=$(GIT_GUARD_PATHSPEC_INLINE_MAX=1 "$PREP" "[*] drift, long")
expect_says "the long form is in use" "$line" "--pathspec-from-file="
base=$(git rev-parse HEAD)
printf 'edited\n' >> a.txt
out=$(run_emitted "$line" 2>&1); rc=$?
expect_exit "RED: the long form refuses an unstaged edit too" 1 "$rc"
expect_says "…naming the path" "$out" "a.txt"
expect_eq "…and HEAD has not moved" "$base" "$(git rev-parse HEAD)"
git add a.txt
run_emitted "$line" >/dev/null 2>&1; rc=$?
expect_exit "staged, the long line commits (control)" 0 "$rc"

d=$(new_repo waiting_flag_after); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
"$PREP" "[*] one" >/dev/null 2>&1
out=$("$PREP" "[*] two" --supersede 2>&1); rc=$?
expect_exit "--supersede is accepted after the message too" 0 "$rc"
expect_says "…and supersedes" "$out" "never run"

printf '\n=== during a merge: no pathspec, and the index checked when the line runs ===\n'
# Field case (vorobyev.name, 2026-10-24): `merge --no-ff --no-commit`, two files
# of its own staged, and the prep printed a pathspec line over the whole index.
# Git refuses a partial commit during a merge ("cannot do a partial commit
# during a merge"); a commit then takes the whole index. The controls: the
# same line commits once the neighbour's file is gone from the index, and the
# result is a merge commit.

d=$(new_repo merging); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
base_branch=$(git symbolic-ref --short HEAD)
git checkout -q -b side
printf 'side\n' > side.txt; git add side.txt; git commit -qm side
git checkout -q "$base_branch"
printf 'main\n' > main.txt; git add main.txt; git commit -qm main
git merge -q --no-ff --no-commit side >/dev/null 2>&1
printf 'mine\n' > mine.txt; git add mine.txt
out=$("$PREP" "[*] merge, mine only" -- mine.txt 2>&1); rc=$?
expect_exit "RED: a list that leaves part of a merge's index out is refused" 1 "$rc"
expect_says "…naming what the merge commit would take" "$out" "side.txt"
expect_not_says "…and emitting no line" "$out" "git commit -F"
line=$("$PREP" "[*] merge side" 2>/dev/null); rc=$?
expect_exit "a prep during a merge, no list → exit 0" 0 "$rc"
expect_not_says "RED: …and the line has no pathspec" "$line" " -- "
expect_says "…but checks the index when it runs" "$line" "diff --cached --stat --exit-code"
base=$(git rev-parse HEAD)
printf 'theirs\n' > theirs.txt; git add theirs.txt
out=$(run_emitted "$line" 2>&1); rc=$?
expect_exit "RED: a file staged after the prep stops the line" 1 "$rc"
expect_says "…named" "$out" "theirs.txt"
expect_eq "…and HEAD has not moved" "$base" "$(git rev-parse HEAD)"
git rm -q --cached theirs.txt
run_emitted "$line" >/dev/null 2>&1; rc=$?
expect_exit "the same line commits once the index is back (control)" 0 "$rc"
expect_eq "…and the commit is the merge — two parents" "3" "$(git rev-list --parents -n1 HEAD | wc -w | tr -d ' ')"
expect_eq "…with the merge and its own file in it" "main.txt
mine.txt
side.txt" "$(git ls-tree --name-only HEAD | grep -v '^\.keep$')"

printf '\n=== the short call: the same line, a short name ===\n'
# Field case (echelon, 2026-10-23): a ~900-character line handed off, then a
# new task, and when it was due the owner would have had to scroll back
# hundreds of lines. The owner: past a hundred lines or so, a short call,
# repeated. The prep keeps the line in a script named by its own token; the
# script changes into the directory the paths are named from, so the call works
# from anywhere, and it dies with the prep.

d=$(new_repo short_call); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p sub; printf 'a\n' > sub/a.txt; git add sub/a.txt
printed=$(cd sub && "$PREP" "[*] short" -- a.txt 2>"$d/prep.err")
out=$(cat "$d/prep.err")
# Not on stderr: a clean prep's silent stderr is the detector's "the previous
# commit matched".
expect_silent "the prep itself stays silent on stderr" "$out"
# On stdout, after the line: the short call, as a shell comment. Field cases
# (2026-11-17): one session built the script's name itself and the owner got
# "No such file"; another took the newest file of the shared sh/ directory and
# handed over another project's commit (docs/tasks/git-guard-line-handoff, DL #1).
printed_call=$(printf '%s\n' "$printed" | sed -n 's/^# short call: //p')
expect_says "RED: the prep prints its short call, as a comment line after the line" "$printed_call" "sh $GIT_GUARD_SHORT_DIR/"
if [ -f "${printed_call#sh }" ]; then ok "RED: …naming a script that exists"; else bad "RED: …naming a script that exists" "[$printed_call]"; fi
expect_eq "…and the line comes first" "( cd " "$(printf '%s\n' "$printed" | head -1 | cut -c1-5)"
pend=$("$PREP" --pending 2>/dev/null); rc=$?
expect_exit "RED: --pending while it waits → 0" 0 "$rc"
call=${pend%%$'\n'*}
expect_says "RED: …and its first line is a short call" "$call" "sh $GIT_GUARD_SHORT_DIR/"
expect_says "…its second, the subject" "$pend" "[*] short — prepared"
expect_eq "…the same call the prep printed" "$printed_call" "$call"
script="${call#sh }"
if [ -f "$script" ]; then ok "RED: …whose script exists"; else bad "RED: …whose script exists" "call: [$call]"; fi
expect_says "…holding the full line" "$(cat "$script" 2>/dev/null)" "git commit -F"
expect_says "…run from the directory the paths are named from" "$(cat "$script" 2>/dev/null)" "cd '$d/sub'"
printf 'b\n' > b.txt; git add b.txt
out=$("$PREP" "[*] next" 2>&1); rc=$?
expect_exit "a second prep while it waits is refused, as before" 1 "$rc"
expect_says "RED: …and the refusal gives the short call to hand off again" "$out" "$call"
(cd / && sh "$script") >/dev/null 2>&1; rc=$?
expect_exit "the short call commits, run from another directory" 0 "$rc"
expect_eq "…with the prepared message" "[*] short" "$(git log -1 --format=%s)"
expect_eq "…and only its path" "sub/a.txt" "$(git show --format= --name-only HEAD)"
# The owner, 23.10: a script unique by name that removes itself once run. It
# leaves a stub saying what became of it, so a second run is no bare "No such
# file" (docs/tasks/git-guard-short-call-tombstone). Read before it is run.
if [ -f "$script" ] && ! grep -qE 'git (commit|diff)|^cd ' "$script"; then
  ok "RED: …and the script no longer runs its commit — a stub took its place"
  out=$(sh "$script" 2>&1); rc=$?
  expect_exit "RED: …a second run fails" 1 "$rc"
  expect_says "RED: …saying it was already committed, and as what" "$out" "already committed as $(git rev-parse --short=7 HEAD)"
else
  bad "RED: …and the script no longer runs its commit — a stub took its place" "[$script] $( [ -f "$script" ] && head -3 "$script")"
fi
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "--pending once it has run → 1" 1 "$rc"
"$PREP" "[*] b" -- b.txt >/dev/null 2>&1
old=$("$PREP" --pending 2>/dev/null | head -1); old="${old#sh }"
"$PREP" --supersede "[*] b, reworded" -- b.txt >/dev/null 2>&1
# The script does not vanish: a stub takes its place that prints why the line
# died and runs nothing else (git-guard-line-lifetime, DL #2). Read before it
# is run, so a script still holding the commit is never run here.
if [ -n "$old" ] && [ -f "$old" ] && ! grep -qE 'git (commit|diff)|^cd ' "$old"; then
  ok "RED: a superseded line's script no longer runs its commit — a stub took its place"
  out=$(sh "$old" 2>&1); rc=$?
  expect_exit "…which fails" 1 "$rc"
  expect_says "…saying the line was replaced" "$out" "replaced by a newer line"
else
  bad "RED: a superseded line's script no longer runs its commit — a stub took its place" "[$old] $( [ -f "$old" ] && head -3 "$old")"
fi
# /tmp is shared: a short call is printed only for a directory and a script
# that are the user's own — the reader checks, not only the writer.
chmod 770 "$GIT_GUARD_SHORT_DIR"
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "RED: a directory others can write to gives no short call (exit 3)" 3 "$rc"
chmod 700 "$GIT_GUARD_SHORT_DIR"
cur=$("$PREP" --pending 2>/dev/null | head -1); cur="${cur#sh }"
mv "$cur" "$cur.real" && ln -s "$cur.real" "$cur"
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "RED: a script that is a symlink gives no short call (exit 3)" 3 "$rc"
rm -f "$cur"; mv "$cur.real" "$cur"

printf '\n=== a short call whose check refused stays, as the full line does ===\n'
# Field case (a project, 2026-11-13): the owner ran the short call, the drift
# check stopped it on a neighbour's edit, the session staged the path, and the
# second run of the same call found no file — while the drift check's own words
# say to run it again after a check (docs/tasks/git-guard-short-call-tombstone).

d=$(new_repo short_call_refused); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
"$PREP" "[*] refused, then run" -- a.txt >/dev/null 2>&1
call=$("$PREP" --pending 2>/dev/null | head -1); script="${call#sh }"
printf 'a, edited after the prep\n' > a.txt
out=$(sh "$script" 2>&1); rc=$?
expect_exit "the drift check refuses the short call" 1 "$rc"
expect_says "…saying nothing was committed" "$out" "nothing committed"
if [ -f "$script" ] && grep -q 'git commit' "$script"; then
  ok "RED: …and the script stays, still holding the commit"
else
  bad "RED: …and the script stays, still holding the commit" "[$script] $( [ -f "$script" ] && head -3 "$script")"
fi
git add a.txt
(cd / && sh "$script") >/dev/null 2>&1; rc=$?
expect_exit "RED: …so after the check the same call commits" 0 "$rc"
expect_eq "…with the prepared message" "[*] refused, then run" "$(git log -1 --format=%s)"

printf '\n=== the full line runs from any directory ===\n'
# Field case (a project's agent, 2026-11-17): prepared in a worktree, run after
# /compact from the main checkout — the pathspec matched no file, and the drift
# check had passed there in silence (docs/tasks/git-guard-line-handoff, DL #2).

d=$(new_repo full_line_elsewhere); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
other=$(new_repo full_line_other)
printf 'a\n' > a.txt; git add a.txt
other_head=$(git -C "$other" rev-parse HEAD)
line=$("$PREP" "[*] from elsewhere" -- a.txt 2>/dev/null | head -1)
out=$(cd "$other" && run_emitted "$line" 2>&1); rc=$?
expect_exit "RED: the full line, run from another repository, commits" 0 "$rc"
expect_eq "…into its own" "[*] from elsewhere" "$(git log -1 --format=%s 2>/dev/null)"
expect_eq "RED: …and the other repository gains no commit" "$other_head" "$(git -C "$other" rev-parse HEAD)"
# Run again (it has nothing left to commit): only where the shell stands after it matters.
after=$(cd "$other" && run_emitted "$line" >/dev/null 2>&1; pwd -P)
expect_eq "…and leaves the shell where it stood" "$(cd "$other" && pwd -P)" "$after"

printf '\n=== a step before the commit: pre-commit-line ===\n'
# Brief from the access layer (2026-11-08) and vdx's mechanism (2026-11-14),
# crystal git-guard-line-wait-step, DL #2 and #3: where the machine assigns a
# hook to the event `pre-commit-line`, the line runs it after the message-file
# check and before the drift check and the commit, in every form; where none is
# assigned, the line is the old one. The step may move index entries, so a check
# made before it would pass a commit nobody checked — the whole-index form must
# refuse after a step that changed the index.

step='git hook run --allow-unknown-hook-name --ignore-missing pre-commit-line &&'
# before <line> <a> <b> — 0 when <a> occurs in the line, and before <b>.
before() { awk -v a="$2" -v b="$3" '{i=index($0,a); j=index($0,b); exit !(i>0 && j>0 && i<j)}' <<<"$1"; }

d=$(new_repo step_none); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
line=$("$PREP" "[*] no step" 2>/dev/null)
expect_not_says "no hook on pre-commit-line → no step in the line" "$line" "pre-commit-line"
expect_says "…the message-file check is followed by the look for a conflict copy, with nothing in between" "$line" "false; } && { c="

d=$(new_repo step_hook); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
git config hook.wait.event pre-commit-line
git config hook.wait.command "printf ran > '$d/tmp/step-ran'"
printf 'a\n' > a.txt; git add a.txt
line=$("$PREP" "[*] with step" 2>/dev/null)
expect_says "RED: a hook on pre-commit-line → the step is in the line" "$line" "$step"
if before "$line" "$step" "diff --stat --exit-code"; then ok "RED: …before the drift check"; else bad "RED: …before the drift check" "$line"; fi
if before "$line" "] || {" "$step"; then ok "…and after the message-file check"; else bad "…and after the message-file check" "$line"; fi
call=$("$PREP" --pending 2>/dev/null | head -1); script="${call#sh }"
expect_says "RED: …and in the short call" "$(cat "$script" 2>/dev/null)" "$step"
run_emitted "$line" >/dev/null 2>&1; rc=$?
expect_exit "the line runs" 0 "$rc"
if [ -f "$d/tmp/step-ran" ]; then ok "RED: …running the hook"; else bad "RED: …running the hook" "no $d/tmp/step-ran"; fi
expect_eq "…and commits its path" "a.txt" "$(git show --format= --name-only HEAD)"

git config hook.wait.command "echo 'the other machine has not arrived' >&2; exit 1"
printf 'b\n' > b.txt; git add b.txt
line=$("$PREP" "[*] step refuses" 2>/dev/null)
base=$(git rev-parse HEAD)
out=$(run_emitted "$line" 2>&1); rc=$?
expect_exit "RED: a step that exits 1 stops the line" 1 "$rc"
expect_says "…with the hook's own words" "$out" "the other machine has not arrived"
expect_eq "…and nothing is committed" "$base" "$(git rev-parse HEAD)"
git config hook.wait.command true

for i in $(seq 1 25); do printf '%s\n' "$i" > "many$i.txt"; done
git add many*.txt
line=$("$PREP" --supersede "[*] many, with step" 2>/dev/null)
expect_says "the long form uses --pathspec-from-file" "$line" "--pathspec-from-file"
if before "$line" "$step" "xargs -0"; then ok "RED: …with the step before its drift check"; else bad "RED: …with the step before its drift check" "$line"; fi

d=$(new_repo step_merge); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
base_branch=$(git symbolic-ref --short HEAD)
git checkout -q -b side
printf 'side\n' > side.txt; git add side.txt; git commit -qm side
git checkout -q "$base_branch"
printf 'main\n' > main.txt; git add main.txt; git commit -qm main
git merge -q --no-ff --no-commit side >/dev/null 2>&1
git config hook.wait.event pre-commit-line
# A step that moves the index, as the access layer's does for paths the other
# machine changed: the line was made on the old index and must be made again.
git config hook.wait.command "printf 'arrived\n' > arrived.txt && git add arrived.txt"
line=$("$PREP" "[*] merge, with step" 2>/dev/null)
expect_says "the whole-index form during a merge" "$line" "diff --cached --stat --exit-code"
if before "$line" "$step" "diff --cached"; then ok "RED: …with the step before its index check"; else bad "RED: …with the step before its index check" "$line"; fi
base=$(git rev-parse HEAD)
out=$(run_emitted "$line" 2>&1); rc=$?
expect_exit "RED: a step that changed the index stops the whole-index line" 1 "$rc"
expect_says "…naming what changed" "$out" "arrived.txt"
expect_eq "…and nothing is committed" "$base" "$(git rev-parse HEAD)"

printf '\n=== detector: did the commit match what was prepared? ===\n'
# The reason this exists: a commit lost six files and gained one that was never
# named, and nothing noticed for two days. Three hypotheses about the cause were
# raised and all three refuted. A detector needs no theory of the cause — which
# is why it is the right answer to a defect that resists diagnosis.
#
# It must be silent on ordinary git usage. A detector that cries wolf gets
# ignored, and an ignored detector is worse than an absent one, so the
# false-positive cases below carry as much weight as the true-positive ones.

# TRUE POSITIVE: a neighbour stages an extra file; the bare form sweeps it in.
d=$(new_repo detect_extra); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'mine\n' > mine.txt
git add mine.txt
"$PREP" "[*] only mine" > /dev/null          # declares: mine.txt
printf 'theirs\n' > theirs.txt
git add theirs.txt                            # the neighbour
git commit -qm "[*] only mine"                # bare form — sweeps both
printf 'next\n' > next.txt; git add next.txt
out=$("$PREP" "[*] next" 2>&1 >/dev/null)
expect_says "detector reports the swept-in path" "$out" "theirs.txt"
expect_says "detector labels it SWEPT IN" "$out" "SWEPT IN"
expect_not_says "detector does not accuse the intended path" "$out" "  mine.txt"

# TRUE POSITIVE: an empty commit against a non-empty declaration — the exact
# shape of 32f91ee.
d=$(new_repo detect_empty); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'x\n' > a.txt
git add a.txt
"$PREP" "[*] declares a.txt" > /dev/null
git reset -q a.txt                            # something unstages it
git commit -q --allow-empty -m "[*] declares a.txt"
printf 'n\n' > n.txt; git add n.txt
out=$("$PREP" "[*] next" 2>&1 >/dev/null)
expect_says "detector catches the empty commit" "$out" "EMPTY COMMIT"
expect_says "detector names what was expected" "$out" "a.txt"

# TRUE POSITIVE: a non-empty commit that dropped one of the declared paths.
# Distinct branch from the empty case above, with its own wording — and the
# wording matters, because a declared path whose content already matched HEAD
# drops out legitimately, so this report has to stay a warning rather than an
# accusation.
d=$(new_repo detect_dropped); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'x\n' > a.txt; printf 'y\n' > b.txt
git add a.txt b.txt
"$PREP" "[*] declares both" > /dev/null      # declares: a.txt, b.txt
git reset -q b.txt                            # b.txt falls out of the index
git commit -qm "[*] declares both"
printf 'n\n' > n.txt; git add n.txt
out=$("$PREP" "[*] next" 2>&1 >/dev/null)
expect_says "detector reports the dropped path" "$out" "b.txt"
expect_says "dropped path uses the NOT COMMITTED wording" "$out" "NOT COMMITTED"
expect_not_says "non-empty commit is not called empty" "$out" "EMPTY COMMIT"

# FALSE POSITIVE 1: the commit matches the declaration exactly ⇒ silence.
d=$(new_repo detect_clean); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'x\n' > a.txt; printf 'y\n' > b.txt
git add a.txt b.txt
cmd=$("$PREP" "[*] clean")
run_emitted "$cmd" >/dev/null 2>&1
printf 'n\n' > n.txt; git add n.txt
out=$("$PREP" "[*] next" 2>&1 >/dev/null)
expect_silent "exact match ⇒ detector silent" "$out"

# FALSE POSITIVE 2: HEAD moved by a commit that is not this prep's. The detector
# has nothing to accuse. What the unrelated commit must NOT do any more is hide
# that this prep's own line never ran: until 2026-09-24 a moved HEAD read as
# "consumed", so a neighbour's commit swept the earlier line away in silence and
# nobody was told it was void.
d=$(new_repo detect_unrelated); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'x\n' > a.txt
git add a.txt
"$PREP" "[*] declares a.txt" > /dev/null
printf 'z\n' > z.txt; git add z.txt
git commit -qm "a completely different commit" -- z.txt   # a.txt stays staged
printf 'n\n' > n.txt; git add n.txt
out=$("$PREP" --supersede "[*] next" 2>&1 >/dev/null)
expect_not_says "unrelated commit ⇒ no accusation" "$out" "does not match what was prepared"
expect_says "unrelated commit ⇒ the earlier, never-run line is still declared void" "$out" "never run"

# FALSE POSITIVE 2b: an amend rewrites the commit the prep produced. The record
# can no longer be matched to anything in history, and that is silence — not an
# accusation, and not a claim that the line never ran.
d=$(new_repo detect_amend); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'x\n' > a.txt; git add a.txt
cmd=$("$PREP" "[*] amended later")
run_emitted "$cmd" >/dev/null 2>&1
printf 'y\n' > b.txt; git add b.txt
cmd=$("$PREP" "[*] amended later" 2>/dev/null)
eval "${cmd/git commit /git commit --amend }" >/dev/null 2>&1
printf 'n\n' > n.txt; git add n.txt
out=$("$PREP" "[*] next" 2>&1 >/dev/null)
expect_silent "amended commit ⇒ detector silent" "$out"

# FALSE POSITIVE 3: nothing committed yet — the prep is still pending. The
# detector must not accuse a commit that never happened. The supersession notice
# on the same stderr is a different statement about a different thing, and it is
# required here, so this asserts the absence of the accusation rather than
# silence.
d=$(new_repo detect_pending); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'x\n' > a.txt
git add a.txt
"$PREP" "[*] pending" > /dev/null
printf 'y\n' > b.txt; git add b.txt
out=$("$PREP" --supersede "[*] second" 2>&1 >/dev/null)
expect_not_says "unconsumed prep ⇒ no accusation about a commit" "$out" "does not match what was prepared"
expect_not_says "unconsumed prep ⇒ nothing labelled SWEPT IN" "$out" "SWEPT IN"
expect_says "unconsumed prep ⇒ the earlier line is declared void" "$out" "never run"

# FALSE POSITIVE 4: the command named a DIRECTORY. A pathspec directory commits
# every staged file below it, and the record must read it that way. Field case
# (echelon, 2026-10-07): a line ending in `-- docs/tasks/<slug>/` committed four
# files under it and one beside it, correctly; the next prep called the four
# SWEPT IN and the directory NOT COMMITTED.
d=$(new_repo detect_dir); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p docs/task
printf 'a\n' > docs/task/a.md; printf 'b\n' > docs/task/b.md; printf 'm\n' > mcp.yaml
git add docs/task mcp.yaml
line=$("$PREP" "[*] a directory" -- docs/task/ mcp.yaml 2>/dev/null)
run_emitted "$line" >/dev/null 2>&1; rc=$?
expect_exit "a line naming a directory commits" 0 "$rc"
expect_eq "…every file under it, and the one beside it" "3" "$(git show --name-only --format= HEAD | grep -c .)"
out=$("$PREP" --verify-last 2>&1)
expect_says "RED: the commit of a line naming a directory matches what was prepared" "$out" "matches"
expect_not_says "RED: …files under the directory are not SWEPT IN" "$out" "SWEPT IN"
expect_not_says "RED: …and the directory is not NOT COMMITTED" "$out" "NOT COMMITTED"
# …while a file outside the directory, staged by a neighbour, still is.
d=$(new_repo detect_dir_extra); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p docs/task
printf 'a\n' > docs/task/a.md; git add docs/task
"$PREP" "[*] a directory" -- docs/task > /dev/null 2>&1
printf 't\n' > docs/taskless.md; git add docs/taskless.md      # the neighbour; shares the prefix
git commit -qm "[*] a directory"                               # bare form — sweeps it in
printf 'n\n' > n.txt; git add n.txt
out=$("$PREP" "[*] next" 2>&1 >/dev/null)
expect_says "a file beside the named directory, sharing its prefix, is still SWEPT IN" "$out" "docs/taskless.md"
expect_not_says "…and the files under it are not" "$out" "docs/task/a.md"

# The audit must run ONCE. A record left behind would re-accuse the same commit
# on every later prep, which is how a real signal becomes background noise.
d=$(new_repo detect_once); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'mine\n' > mine.txt
git add mine.txt
"$PREP" "[*] once" > /dev/null
printf 'theirs\n' > theirs.txt; git add theirs.txt
git commit -qm "[*] once"
printf 'n\n' > n.txt; git add n.txt
out1=$("$PREP" "[*] n1" 2>&1 >/dev/null)
printf 'm\n' > m.txt; git add m.txt
out2=$("$PREP" --supersede "[*] n2" 2>&1 >/dev/null)
expect_says "first prep after the bad commit reports it" "$out1" "theirs.txt"
expect_not_says "second prep does not repeat the accusation" "$out2" "theirs.txt"
expect_not_says "second prep does not repeat the SWEPT IN label" "$out2" "SWEPT IN"

# Standalone mode, for a post-commit hook or a by-hand check.
d=$(new_repo detect_standalone); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'mine\n' > mine.txt
git add mine.txt
"$PREP" "[*] standalone" > /dev/null
printf 'theirs\n' > theirs.txt; git add theirs.txt
git commit -qm "[*] standalone"
out=$("$PREP" --verify-last 2>&1 >/dev/null); rc=$?
expect_exit "--verify-last exits 0 even when it complains" 0 "$rc"
expect_says "--verify-last reports the swept-in path" "$out" "theirs.txt"

# Paths with spaces and non-ASCII must survive the round trip through the
# sidecar and be reported readably, not as octal escapes.
d=$(new_repo detect_quoting); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p sub
printf 'x\n' > "sub/имя с пробелом.txt"
git add "sub/имя с пробелом.txt"
"$PREP" "[*] quoted" > /dev/null
printf 'theirs\n' > theirs.txt; git add theirs.txt
git commit -qm "[*] quoted"
printf 'n\n' > n.txt; git add n.txt
out=$("$PREP" "[*] next" 2>&1 >/dev/null)
expect_not_says "detector does not print octal escapes" "$out" '\3'

printf '\n=== parallel sessions on one branch ===\n'
# Field case (executor, 2026-09-12; again here 2026-09-24): two sessions on
# the same repo and branch, one TMPDIR. Session B's prep deleted session A's
# pending trio, so A's user pasted a line that died on "could not read log
# file" — twice in one hour — and only B's session was told anything, which is
# the wrong human. The unit a prep supersedes is one session's line of prepared
# commits, not everything on the branch.

as_a() { CLAUDE_CODE_SESSION_ID=sess-A "$@"; }
as_b() { CLAUDE_CODE_SESSION_ID=sess-B "$@"; }

d=$(new_repo two_sessions); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
line_a=$(as_a "$PREP" "[*] from A")
printf 'b\n' > b.txt; git add b.txt
out_b=$(as_b "$PREP" "[*] from B" -- b.txt 2>&1 >/dev/null)
if [ -e "$(msg_path "$line_a")" ]; then
  ok "a neighbour's prep leaves this session's message file alone"
else
  bad "a neighbour's prep leaves this session's message file alone" "$(msg_path "$line_a") was deleted"
fi
expect_silent "the neighbour is told nothing — not that our line is void" "$out_b"
run_emitted "$line_a" >/dev/null 2>&1; rc=$?
expect_exit "this session's line still runs after a neighbour's prep" 0 "$rc"
expect_eq "… and commits this session's message" "[*] from A" "$(git log -1 --format=%s)"
expect_eq "… and only this session's path" "a.txt" "$(git show --name-only --format= HEAD)"

# Scoping must not cost the half of the contract it was not aimed at: within
# one session, superseding still kills the earlier line, loudly.
d=$(new_repo same_session); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
first=$(as_a "$PREP" "[*] first")
out=$(as_a "$PREP" --supersede "[*] second" 2>&1 >/dev/null)
if [ -e "$(msg_path "$first")" ]; then
  bad "within one session the superseded message file is still deleted" "$(msg_path "$first") survived"
else
  ok "within one session the superseded message file is still deleted"
fi
expect_says "within one session the earlier line is still declared void" "$out" "never run"

# A neighbour COMMITTING (not preparing) moves HEAD. That says nothing about our
# line, which is still unrun — and the next prep of ours has to say so.
d=$(new_repo neighbour_commit); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
first=$(as_a "$PREP" "[*] ours" -- a.txt)
printf 'b\n' > b.txt; git add b.txt
git commit -qm "[*] the neighbour's" -- b.txt
out=$(as_a "$PREP" --supersede "[*] ours, reworded" -- a.txt 2>&1 >/dev/null)
expect_says "a neighbour's commit does not hide that our line never ran" "$out" "never run"

# The detector finds OUR commit even with a neighbour's landed in between —
# prep at H0, neighbour commits H1, ours becomes H2 on top of H1. Comparing
# against "HEAD's parent == the prep's HEAD" lost exactly this case.
d=$(new_repo neighbour_between); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'mine\n' > mine.txt; git add mine.txt
as_a "$PREP" "[*] only mine" > /dev/null          # declares: mine.txt
printf 'b\n' > b.txt; git add b.txt
git commit -qm "[*] the neighbour's" -- b.txt       # H1
printf 'theirs\n' > theirs.txt; git add theirs.txt
git commit -qm "[*] only mine"                      # bare form — sweeps theirs.txt
printf 'n\n' > n.txt; git add n.txt
out=$(as_a "$PREP" "[*] next" 2>&1 >/dev/null)
expect_says "a neighbour's commit in between does not hide a swept-in path" "$out" "theirs.txt"
expect_says "… and it is labelled SWEPT IN" "$out" "SWEPT IN"
expect_not_says "… and the neighbour's own path is not blamed on us" "$out" "      b.txt"

# … and stays silent when our commit is clean. The neighbour's commit is not
# ours and must not be audited against our intent.
d=$(new_repo neighbour_clean); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
line=$(as_a "$PREP" "[*] ours" -- a.txt)
printf 'b\n' > b.txt; git add b.txt
git commit -qm "[*] the neighbour's" -- b.txt
run_emitted "$line" >/dev/null 2>&1
printf 'n\n' > n.txt; git add n.txt
out=$(as_a "$PREP" "[*] next" -- n.txt 2>&1 >/dev/null)
expect_silent "our clean commit on top of a neighbour's ⇒ silent" "$out"

# A human at a terminal, or a harness that exports no session id, keeps the
# per-branch scope. Neither scope reaches into the other.
d=$(new_repo scopes_apart); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; printf 'b\n' > b.txt; git add a.txt b.txt
line_s=$(as_a "$PREP" "[*] session" -- a.txt)
out=$("$PREP" "[*] terminal" -- b.txt 2>&1 >/dev/null)
if [ -e "$(msg_path "$line_s")" ]; then
  ok "a prep without a session id leaves a session's line alone"
else
  bad "a prep without a session id leaves a session's line alone" "$(msg_path "$line_s") was deleted"
fi
expect_silent "… and says nothing about it" "$out"
line_t=$("$PREP" --supersede "[*] terminal again" -- b.txt 2>/dev/null)
as_b "$PREP" "[*] other session" -- a.txt >/dev/null 2>&1
if [ -e "$(msg_path "$line_t")" ]; then
  ok "a session's prep leaves the terminal's line alone"
else
  bad "a session's prep leaves the terminal's line alone" "$(msg_path "$line_t") was deleted"
fi

# The one-trio invariant holds inside a session's scope exactly as it does in
# the per-branch one — and the trio lands in that scope, not beside it.
d=$(new_repo session_one_trio); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
i=1
while [ $i -le 4 ]; do
  printf '%s\n' "$i" > "f$i.txt"; git add "f$i.txt"
  as_a "$PREP" --supersede "[*] prep $i" >/dev/null 2>&1
  i=$((i+1))
done
expect_eq "one message file survives four preps in a session" "1" \
  "$(find "$TMPDIR" -name '*.txt' -type f | grep -c .)"
expect_eq "… and it lives in the session's own directory" "1" \
  "$(find "$TMPDIR" -path '*/sess-A/*.txt' -type f | grep -c .)"

# The session id comes from the environment and ends up in a path. Whatever it
# contains, the files stay under TMPDIR.
d=$(new_repo hostile_session); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
line=$(CLAUDE_CODE_SESSION_ID='../../x y' "$PREP" "[*] odd id")
case "$(msg_path "$line")" in
  "$TMPDIR"/*/*..*|*/../*) bad "an odd session id cannot lead out of TMPDIR" "$(msg_path "$line")" ;;
  "$TMPDIR"/*)             ok  "an odd session id cannot lead out of TMPDIR" ;;
  *)                       bad "an odd session id cannot lead out of TMPDIR" "$(msg_path "$line")" ;;
esac

printf '\n=== --verify-last says which of three things happened ===\n'
# Called by hand or from a post-commit hook, silence is ambiguous: it reads the
# same whether the commit matched, whether there was nothing of ours to check,
# and whether the check never ran. The mismatch report already exists; the two
# other outcomes are stated on stdout, so `>/dev/null` still quiets a hook.

d=$(new_repo verify_outcomes); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
out=$(as_a "$PREP" --verify-last 2>/dev/null)
expect_says "nothing on record ⇒ says there is nothing to verify" "$out" "nothing to verify"
printf 'a\n' > a.txt; git add a.txt
line=$(as_a "$PREP" "[*] verify me")
out=$(as_a "$PREP" --verify-last 2>/dev/null)
expect_says "prepared, not yet run ⇒ says so" "$out" "not been committed yet"
printf 'b\n' > b.txt; git add b.txt
git commit -qm "[*] the neighbour's" -- b.txt
out=$(as_a "$PREP" --verify-last 2>/dev/null)
expect_says "a neighbour's commit on HEAD ⇒ still not ours, still pending" "$out" "not been committed yet"
run_emitted "$line" >/dev/null 2>&1
out=$(as_a "$PREP" --verify-last 2>/dev/null)
expect_says "our clean commit ⇒ says it matches" "$out" "matches"

printf '\n=== documentation agreement ===\n'
# The emitted form is described in three places that reach the assistant. When
# any of them still says the old bare form, agents describe the old form to the
# user regardless of what the script does.

for f in \
  "$REPO_ROOT/plugins/vdm-git/skills/guard/SKILL.md" \
  "$REPO_ROOT/plugins/vdm-git/scripts/git-guard-reminder.sh" \
  "$REPO_ROOT/plugins/vdm-git/scripts/git-guard-hook.py" \
  "$REPO_ROOT/plugins/vdm-git/bin/git-guard-prepare"
do
  name=$(basename "$f")
  if grep -q -- "-- <paths>" "$f"; then
    ok "$name documents the pathspec form"
  else
    bad "$name documents the pathspec form" "no '-- <paths>' found"
  fi
done

printf '\n=== Syncthing conflict copies inside .git ===\n'
# vdx, 2026-09-30 (owner's decision, vdx DL #17): Syncthing syncs the working
# folders WITH .git, and the owner works in one repo from two machines at once.
# When both write one file in .git, one version stays and the other is laid
# beside it as `*.sync-conflict-*`. Field cases: hq 11.09 — a copy of
# refs/heads/main held commit b15fb45, which had dropped out of main; vdx 30.09
# — a copy of the index, and the live index kept a stale entry. Nobody saw
# either. A new commit on top of a dropped one is the harm, so the prep refuses.
nothing_prepared() { [ -z "$(find "$1/tmp" -name '*-commit-*' 2>/dev/null)" ]; }

d=$(new_repo syncref); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
br=$(git symbolic-ref --short HEAD)
printf 'x\n' > lost.txt; git add lost.txt; git commit -qm "the lost one"
lost=$(git rev-parse HEAD)
git reset -q --hard HEAD~1          # what a lost race leaves: the branch no longer has it
printf '%s\n' "$lost" > ".git/refs/heads/$br.sync-conflict-20260911-095658-N223K43"
printf 'c\n' > c.txt; git add c.txt
out=$("$PREP" "[*] on top" 2>&1); rc=$?
expect_exit "a conflict copy of a branch ref → refused" 1 "$rc"
nothing_prepared "$d" && ok "…and nothing is prepared" || bad "…and nothing is prepared" "$(find "$d/tmp" -name '*-commit-*')"
expect_says "…the copy is named" "$out" "$br.sync-conflict-20260911-095658-N223K43"
expect_says "…with the commit it holds" "$out" "$(git rev-parse --short "$lost")"
expect_says "…and its subject" "$out" "the lost one"
expect_says "…which is not in the branch" "$out" "not in $br"
expect_says "…and how to bring it back before a new commit lands on top" "$out" "cherry-pick"

d=$(new_repo syncrefin); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
br=$(git symbolic-ref --short HEAD)
git rev-parse HEAD > ".git/refs/heads/$br.sync-conflict-20260930-100000-N223K43"
printf 'c\n' > c.txt; git add c.txt
out=$("$PREP" "[*] on top" 2>&1); rc=$?
expect_exit "a copy whose commit IS in the branch is still refused — the copy has to go" 1 "$rc"
expect_says "…and says the commit is in the branch" "$out" "in $br"
expect_not_says "…without calling it lost" "$out" "not in $br"

d=$(new_repo syncindex); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
cp .git/index ".git/index.sync-conflict-20260930-120918-N223K43"
printf 'c\n' > c.txt; git add c.txt
out=$("$PREP" "[*] on top" 2>&1); rc=$?
expect_exit "a conflict copy of the index → refused" 1 "$rc"
expect_says "…named" "$out" "index.sync-conflict-20260930-120918-N223K43"
expect_says "…with how to check the live index" "$out" "git status"
nothing_prepared "$d" && ok "…and nothing is prepared" || bad "…and nothing is prepared"
rm -f .git/index.sync-conflict-*
out=$("$PREP" "[*] on top" 2>&1); rc=$?
expect_exit "the copy removed → the prep works as before" 0 "$rc"
expect_says "…and emits the command" "$out" "git commit -F"

d=$(new_repo syncobj); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p .git/objects/aa && : > ".git/objects/aa/bb.sync-conflict-20260930-100000-N223K43"
printf 'c\n' > c.txt; git add c.txt
out=$("$PREP" "[*] on top" 2>&1); rc=$?
expect_exit "objects/ is not walked — immutable, and thousands of files" 0 "$rc"

d=$(new_repo syncwt); cd "$d" || exit 1
br=$(git symbolic-ref --short HEAD)
git worktree add -q -b side "$TMP/syncwt-side" 2>/dev/null
git rev-parse HEAD > ".git/refs/heads/$br.sync-conflict-20260930-100000-N223K43"
cd "$TMP/syncwt-side" || exit 1
mkdir -p tmp; export TMPDIR="$TMP/syncwt-side/tmp" GIT_GUARD_STATE_DIR="$TMP/syncwt-side/tmp"
printf 'c\n' > c.txt; git add c.txt
out=$("$PREP" "[*] on top" 2>&1); rc=$?
expect_exit "from a linked worktree, a copy in the common .git is seen too" 1 "$rc"

printf '\n=== A branch ref that arrived before its commit ===\n'
# executor, 2026-10-01: the other machine's commit reached refs/heads/<br>
# about fifteen minutes before its object did. The prep listed the conflict copy
# beside it, but called the branch gone — "recover it: git branch <name> …" —
# with `fatal: git show-ref: bad ref` leaking through; and with no copy at all
# it handed out a commit line on top of a parent the repository did not have.
missing=c31f4703c31f4703c31f4703c31f4703c31f4703

d=$(new_repo synclag); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
br=$(git symbolic-ref --short HEAD)
git rev-parse HEAD > ".git/refs/heads/$br.sync-conflict-20261001-184527-N223K43"
printf '%s\n' "$missing" > ".git/refs/heads/$br"
printf 'c\n' > c.txt; git add c.txt
out=$("$PREP" "[*] on top" 2>&1); rc=$?
expect_exit "the field shape: HEAD's commit not here, a copy beside it → refused" 1 "$rc"
nothing_prepared "$d" && ok "…and nothing is prepared" || bad "…and nothing is prepared"
expect_says "…it says the commit has not arrived" "$out" "not in this repository yet"
expect_says "…and how to see it arrive" "$out" "git cat-file -e $missing"
expect_says "…and that a copy waits for the next run" "$out" "1 Syncthing conflict copy also lies"
expect_not_says "RED: the branch is not called gone" "$out" "no longer exists"
expect_not_says "RED: no fatal leaks into the advice" "$out" "fatal:"
rm -f ".git/refs/heads/$br.sync-conflict-"*
out=$("$PREP" "[*] on top" 2>&1); rc=$?
expect_exit "RED: no copy at all — still refused, no commit line on a parent that is not here" 1 "$rc"
expect_not_says "…the line is not handed out" "$out" "git commit -F"

d=$(new_repo synclagother); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
git rev-parse HEAD > ".git/refs/heads/other.sync-conflict-20261001-184527-N223K43"
printf '%s\n' "$missing" > ".git/refs/heads/other"
printf 'c\n' > c.txt; git add c.txt
out=$("$PREP" "[*] on top" 2>&1); rc=$?
expect_exit "a copy of another branch whose commit has not arrived → refused" 1 "$rc"
expect_says "…the live branch is named as waiting for its commit" "$out" "branch other points to c31f470, which has not arrived yet"
expect_not_says "RED: …not as gone" "$out" "no longer exists"
expect_not_says "RED: …and no fatal leaks" "$out" "fatal:"

printf '\n=== git rm --cached: a pathspec commit puts the file back ===\n'
# Field case (executor, 2026-10-04, vdm-git 2.16.6): a directory went into
# .gitignore, four tracked files were `git rm --cached`, and the prepared
# `git commit -F … -- <paths>` committed them back as modifications. For a
# listed path a pathspec commit takes the working tree, and the files were
# still there. The worktree check did not see it: `git diff` lists no file the
# index no longer holds.
d=$(new_repo untrack); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p cfg; printf 'one\n' > cfg/app.json
git add cfg/app.json; git commit -qm "track cfg"
printf 'cfg/\n' > .gitignore; printf 'two\n' > cfg/app.json   # changed on disk too, as in the field
git add .gitignore; git rm -q --cached cfg/app.json
out=$("$PREP" "[*] untrack cfg" -- .gitignore cfg/app.json 2>/dev/null); rc=$?
expect_exit "RED: untracking with nothing else staged → exit 0" 0 "$rc"
expect_not_says "RED: …the command carries no pathspec" "$out" " -- "
run_emitted "$out" >/dev/null 2>&1
if git cat-file -e HEAD:cfg/app.json 2>/dev/null; then
  bad "RED: …and the file leaves git" "cfg/app.json is still in HEAD"
else
  ok "RED: …and the file leaves git"
fi
[ -f cfg/app.json ] && ok "…while it stays on disk" || bad "…while it stays on disk"
expect_eq "…and .gitignore is committed with it" "cfg/" "$(git show HEAD:.gitignore 2>/dev/null)"

# Something else is staged: a pathspec commit would put the file back, a
# whole-index commit would take the other path. Neither — refuse.
d=$(new_repo untrack_other); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'one\n' > app.json; git add app.json; git commit -qm "track app"
git rm -q --cached app.json
printf 'theirs\n' > theirs.txt; git add theirs.txt
out=$("$PREP" "[*] untrack app" -- app.json 2>&1); rc=$?
expect_exit "RED: untracking while another path is staged → refused" 1 "$rc"
expect_says "…names the untracked file" "$out" "app.json"
expect_says "RED: …and the staged path a whole-index commit would take" "$out" "theirs.txt"
expect_not_says "…and prints no command" "$out" "git commit -F"

# A prep with no explicit list IS the whole index.
d=$(new_repo untrack_snapshot); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'one\n' > app.json; git add app.json; git commit -qm "track app"
git rm -q --cached app.json
out=$("$PREP" "[*] untrack snapshot" 2>/dev/null); rc=$?
expect_exit "untracking in a snapshot prep → exit 0" 0 "$rc"
expect_not_says "RED: …no pathspec" "$out" " -- "

# A plain `git rm` — the file gone from disk — keeps the pathspec form.
d=$(new_repo rm_plain); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'one\n' > gone.txt; git add gone.txt; git commit -qm "track gone"
git rm -q gone.txt
out=$("$PREP" "[*] remove gone" -- gone.txt 2>/dev/null)
expect_says "a deletion whose file is gone keeps the pathspec" "$out" " -- 'gone.txt'"

# The detector: an untracking the commit did not record. Here the file is
# staged back between prep and commit — the commit carries it as a change.
d=$(new_repo untrack_verify); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'one\n' > app.json; git add app.json; git commit -qm "track app"
printf 'two\n' > app.json; git rm -q --cached app.json
"$PREP" "[*] untrack verify" >/dev/null 2>&1
git add app.json
git commit -qm "[*] untrack verify"
out=$("$PREP" --verify-last 2>&1 >/dev/null)
expect_says "RED: --verify-last reports an untracking the commit did not record" "$out" "NOT UNTRACKED"
expect_says "…naming the file" "$out" "app.json"

printf '\n=== a line run late takes the paths from disk as they are THEN ===\n'
# This repository, 2026-10-05: a line prepared one evening ran the next. In
# between, a session on the other machine committed (HEAD moved) and rewrote the
# same files with its own work; the late line committed that work under its own
# message. The names matched, so the name check called it clean.
d=$(new_repo late_line); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'mine\n' > a.txt; git add a.txt
cmd=$("$PREP" "[*] mine" 2>/dev/null)
printf 'other\n' > b.txt; git add b.txt; git commit -qm "neighbour" -- b.txt   # HEAD moves
printf 'theirs\n' > a.txt; git add a.txt                                    # same path, rewritten
run_emitted "$cmd" >/dev/null 2>&1
out=$("$PREP" --verify-last 2>&1 >/dev/null)
expect_says "RED: a late line that committed other content is reported" "$out" "CHANGED SINCE PREP"
expect_says "…naming the path" "$out" "a.txt"
expect_says "…and that HEAD moved between prep and the run" "$out" "prepared on"

# A neighbour's commit on other paths is ordinary: our content is what we staged.
d=$(new_repo late_line_clean); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'mine\n' > a.txt; git add a.txt
cmd=$("$PREP" "[*] mine" 2>/dev/null)
printf 'other\n' > b.txt; git add b.txt; git commit -qm "neighbour" -- b.txt
run_emitted "$cmd" >/dev/null 2>&1
out=$("$PREP" --verify-last 2>&1 >/dev/null)
expect_not_says "a neighbour's commit on other paths is not a change of ours" "${out:-(silent)}" "CHANGED SINCE PREP"

# Content rewritten with HEAD unchanged is what a formatting pre-commit hook
# does: not reported, or every commit in such a project would carry a warning.
d=$(new_repo late_line_samehead); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'mine\n' > a.txt; git add a.txt
cmd=$("$PREP" "[*] mine" 2>/dev/null)
printf 'reformatted\n' > a.txt; git add a.txt
run_emitted "$cmd" >/dev/null 2>&1
out=$("$PREP" --verify-last 2>&1 >/dev/null)
expect_not_says "a rewrite with HEAD unchanged (a formatting hook) is not reported" "${out:-(silent)}" "CHANGED SINCE PREP"

printf '\n=== the subject has a ceiling ===\n'
# Measured 2026-10-08: median first lines of 741 characters in one project and
# 90 here, against a CLAUDE.md that says "<= 80". A ceiling in words did not
# hold; the helper holds a number. No commit is needed for any of this.
d=$(new_repo subject_max); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'x\n' > a.txt; git add a.txt
s72=$(printf 'a%.0s' $(seq 1 72)); s73=$(printf 'a%.0s' $(seq 1 73)); scyr=$(printf 'ж%.0s' $(seq 1 70))
out=$("$PREP" "$s72" -- a.txt 2>&1); rc=$?
expect_exit "a 72-character subject is prepared" 0 "$rc"
out=$("$PREP" "$s73" --supersede -- a.txt 2>&1); rc=$?
expect_exit "RED: a 73-character subject is refused" 1 "$rc"
expect_says "…naming its length and the ceiling" "$out" "73 characters — over this project's ceiling of 72"
expect_not_says "…and preparing nothing" "$out" "git commit -F"
out=$("$PREP" "$scyr" --supersede -- a.txt 2>&1); rc=$?
expect_exit "RED: 70 Cyrillic letters (140 bytes) count as 70" 0 "$rc"
out=$(printf '%s\n\n%s\n' "[*] short" "$(printf 'body %.0s' $(seq 1 60))" | "$PREP" - --supersede -- a.txt 2>&1); rc=$?
expect_exit "a short subject with a long body is prepared — only the first line is capped" 0 "$rc"
mkdir -p .claude; printf '{"git-guard": {"subject-max": 80}}\n' > .claude/vdm-plugins.json
s80=$(printf 'b%.0s' $(seq 1 80)); s81=$(printf 'b%.0s' $(seq 1 81))
out=$("$PREP" "$s80" --supersede -- a.txt 2>&1); rc=$?
expect_exit "RED: the project's own ceiling is read — 80 passes under subject-max 80" 0 "$rc"
printf '# Log\n' > PROJECT_CHANGELOG.md
out=$("$PREP" "$s81" --supersede -- a.txt 2>&1); rc=$?
expect_exit "…and 81 is refused" 1 "$rc"
expect_says "…sending the detail to the project's changelog" "$out" "go to PROJECT_CHANGELOG.md"

printf '\n=== documents this commit may leave behind ===\n'
# Field case (echelon, 2026-10-08): a reminder printed the same ten documents on
# 94 turns and the stale one went unread. The helper names the pair at the one
# moment a fix still joins the commit — and never refuses over it.
d=$(new_repo docs_pairs); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p src docs
printf 'cfg = load(old_option=True)\n' > src/app.py
printf '# Setup\nThe app reads `old_option`.\n' > docs/setup.md
for i in 1 2 3 4 5 6 7 8 9; do printf 'filler\n' > "docs/f$i.md"; done
git add -A && git commit -qm docs
printf 'cfg = load()\n' > src/app.py; git add src/app.py
out=$("$PREP" "[-] drop old_option" 2>&1); rc=$?
expect_exit "code that drops what a document names is still prepared" 0 "$rc"
expect_says "RED: …and the helper names the document with the name" "$out" "docs/setup.md — \`old_option\`"
expect_says "…and what to do about it" "$out" "prepare again"
printf 'The app reads nothing.\n' > docs/setup.md; git add docs/setup.md
out=$("$PREP" --supersede "[-] drop old_option" 2>&1); rc=$?
expect_exit "the document fixed in the same commit…" 0 "$rc"
expect_not_says "…is not named again" "$out" "leave behind"
git reset -q -- docs/setup.md; git checkout -q -- docs/setup.md
# The search has a deadline (docs/tasks/docs-pairs-runaway): a commit of one
# rewritten journal line waited minutes on it. Past it the commit is prepared,
# and the silence is not left to read as "no pairs".
out=$(GIT_GUARD_DOCS_PAIRS_TIMEOUT=0.000001 "$PREP" --supersede "[-] drop old_option" -- src/app.py 2>&1); rc=$?
expect_exit "a search for pairs past its deadline still prepares the commit" 0 "$rc"
expect_says "RED: …and says the documents were not checked" "$out" "documents not checked"
expect_not_says "…naming no pair it did not finish looking for" "$out" "docs/setup.md — "
out=$("$PREP" --supersede "[-] drop old_option" -- src/app.py 2>&1); rc=$?
expect_says "…control: under the default deadline the pair is named" "$out" "docs/setup.md — \`old_option\`"
mkdir -p .claude; printf '{"docs-sync": {"enabled": false}}\n' > .claude/vdm-plugins.json
out=$("$PREP" --supersede "[-] drop old_option" -- src/app.py 2>&1); rc=$?
expect_exit "docs-sync switched off in the project…" 0 "$rc"
expect_not_says "…switches the note off too" "$out" "leave behind"

printf '\n=== Syncthing still bringing files of the commit ===\n'

# A stand-in for the machines agent's command: answers with the code in
# $STUB_RC and one row per path, and records what it was asked.
stub_dir="$TMP/stub"; mkdir -p "$stub_dir"
stub="$stub_dir/syncthing-caught-up"
cat > "$stub" <<'STUB'
#!/bin/bash
printf '%s\n' "$@" > "${STUB_LOG:-/dev/null}"
rc="${STUB_RC:-0}"
case "$rc" in 1) v=incoming; t="едут изменения" ;; 3) v=unknown; t="Syncthing не отвечает" ;;
              4) v=unscanned; t="ещё не просканировано" ;; 5) v=outgoing; t="ещё не уехало" ;;
              2) v=outside; t="не в папке Syncthing" ;; *) v=caught-up; t="здесь та же версия" ;; esac
printf '{"paths": ['
sep=""
for a in "$@"; do
  case "$a" in --*) continue ;; esac
  w=$v d=$t                                  # $STUB_ODD: "<file name>=<verdict> …"
  for o in ${STUB_ODD:-}; do [ "${a##*/}" = "${o%%=*}" ] && w=${o#*=} d="odd ${o#*=}"; done
  printf '%s{"path": "%s", "verdict": "%s", "detail": "%s"}' "$sep" "$a" "$w" "$d"; sep=", "
done
printf '], "exit": %s}\n' "$rc"
exit "$rc"
STUB
chmod +x "$stub"

d=$(new_repo sync-incoming); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp" STUB_LOG="$d/stub.log"
printf 'x\n' > x.md; git add x.md
out=$(GIT_GUARD_SYNC_CHECK="$stub" STUB_RC=1 "$PREP" "[*] x" 2>&1); rc=$?
expect_exit "RED: Syncthing still bringing a file of the commit → nothing prepared" 1 "$rc"
expect_says "…and says what is happening" "$out" "still bringing changes"
expect_says "…names the file, with the command's own words" "$out" "$d/x.md — едут изменения"
expect_says "…and how to ask again" "$out" "syncthing-caught-up --fast"
expect_not_says "…and hands out no line" "$out" "git commit -F"
expect_says "the command is asked in its cheap form" "$(cat "$STUB_LOG")" "--fast"
expect_says "…about the commit's file, by its full path" "$(cat "$STUB_LOG")" "$d/x.md"

out=$(GIT_GUARD_SYNC_CHECK="$stub" STUB_RC=0 "$PREP" "[*] x" 2>&1 >/dev/null); rc=$?
expect_exit "nothing coming → prepared" 0 "$rc"
expect_silent "…without a word" "$out"

out=$(GIT_GUARD_SYNC_CHECK="$stub" STUB_RC=2 "$PREP" --supersede "[*] x" 2>&1); rc=$?
expect_exit "not in Syncthing → prepared" 0 "$rc"
# The line itself names Syncthing, where it looks for a conflict copy.
expect_not_says "…without a word about Syncthing" "$(printf '%s\n' "$out" | grep -v 'git commit -F')" "Syncthing"

out=$(GIT_GUARD_SYNC_CHECK="$stub" STUB_RC=3 "$PREP" --supersede "[*] x" 2>&1); rc=$?
expect_exit "Syncthing cannot tell → still prepared" 0 "$rc"
expect_says "…but says it is not counted as caught up" "$out" "not counted as caught up"
expect_says "…names the file" "$out" "$d/x.md — Syncthing не отвечает"
expect_says "…and the line is there" "$out" "git commit -F"

# 4 and 5 (the machines agent, 2026-12-21): an edit of this machine not scanned yet,
# or scanned and with no peer yet. Nothing is coming here — the question asked.
for code in 4 5; do
  out=$(GIT_GUARD_SYNC_CHECK="$stub" STUB_RC=$code "$PREP" --supersede "[*] x" 2>&1); rc=$?
  expect_exit "code $code, this machine's own edit → prepared" 0 "$rc"
  expect_not_says "RED: …without a word about Syncthing" "$(printf '%s\n' "$out" | grep -v 'git commit -F')" "Syncthing"
done
printf 'y\n' > y.md; printf 'z\n' > z.md; git add y.md z.md
for code in 4 5; do
  out=$(GIT_GUARD_SYNC_CHECK="$stub" STUB_RC=$code STUB_ODD="y.md=unknown" "$PREP" --supersede "[*] x" 2>&1); rc=$?
  expect_exit "code $code hides a file it cannot tell about → prepared" 0 "$rc"
  expect_says "…and that file is still named" "$out" "$d/y.md — odd unknown"
  expect_not_says "RED: …without the own edits" "$out" "$d/x.md — "
done
out=$(GIT_GUARD_SYNC_CHECK="$stub" STUB_RC=4 STUB_ODD="y.md=brand-new" "$PREP" --supersede "[*] x" 2>&1)
expect_says "a verdict nobody knows is 'cannot tell'" "$out" "$d/y.md — odd brand-new"
out=$(GIT_GUARD_SYNC_CHECK="$stub" STUB_RC=1 STUB_ODD="y.md=unscanned z.md=outgoing" "$PREP" --supersede "[*] x" 2>&1); rc=$?
expect_exit "one file coming among own edits → nothing prepared" 1 "$rc"
expect_says "…the coming one is named" "$out" "$d/x.md — едут изменения"
expect_not_says "RED: …an unscanned one is not" "$out" "$d/y.md — "
expect_not_says "RED: …an outgoing one is not" "$out" "$d/z.md — "
out=$(GIT_GUARD_SYNC_CHECK="$stub" STUB_RC=6 "$PREP" --supersede "[*] x" 2>&1); rc=$?
expect_exit "a code nobody knows → prepared" 0 "$rc"
expect_says "…and said" "$out" "not counted as caught up"
mute="$stub_dir/mute"; printf '#!/bin/bash\nexit 4\n' > "$mute"; chmod +x "$mute"
out=$(GIT_GUARD_SYNC_CHECK="$mute" "$PREP" --supersede "[*] x" 2>&1)
expect_says "code 4 with no verdicts to read → said, not taken for 'nothing coming'" "$out" "not counted as caught up"

rm -f "$STUB_LOG"
out=$(GIT_GUARD_SYNC_CHECK=off STUB_RC=1 "$PREP" --supersede "[*] x" 2>&1); rc=$?
expect_exit "the check off → prepared" 0 "$rc"
[ -e "$STUB_LOG" ] && bad "…and nothing is asked" "the command was called" || ok "…and nothing is asked"

# Found by name on PATH — the machine's own install, nothing to configure.
out=$(env -u GIT_GUARD_SYNC_CHECK PATH="$stub_dir:$PATH" STUB_RC=1 "$PREP" --supersede "[*] x" 2>&1); rc=$?
expect_exit "RED: the command found on PATH is asked" 1 "$rc"
bare_path=$(printf '%s' "$PATH" | tr ':' '\n' | while IFS= read -r e; do
  [ -x "$e/syncthing-caught-up" ] || printf '%s:' "$e"; done)
out=$(env -u GIT_GUARD_SYNC_CHECK PATH="${bare_path%:}" STUB_RC=1 "$PREP" --supersede "[*] x" 2>&1); rc=$?
expect_exit "no command on PATH → no check, prepared" 0 "$rc"
unset STUB_LOG

printf '\n=== the assistant%ss grant: git-guard.assistant in the committed config ===\n' "'"
# docs/tasks/git-commit-privilege, DL #2, #3. Where HEAD's vdm-plugins.json names
# `commit`, the prep commits itself and leaves no line. A grant only in the
# working tree grants nothing; a commit that changes the grant goes to the user;
# a commit that fails retires its line instead of leaving it waiting.
grant_repo() {
  local d; d=$(new_repo "$1")
  ( cd "$d" && mkdir -p .claude && printf '%s\n' "$2" > .claude/vdm-plugins.json \
      && git add .claude/vdm-plugins.json && git commit -qm config ) >/dev/null 2>&1
  printf '%s' "$d"
}
changed_in_head() { git diff-tree --no-commit-id --name-only -r HEAD; }

d=$(grant_repo grant_commit '{"git-guard":{"assistant":["commit","push"]}}'); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
out=$("$PREP" --grant 2>&1); rc=$?
expect_exit "--grant → exit 0" 0 "$rc"
expect_eq "RED: --grant names both, one per line" "commit
push" "$out"
before=$(git rev-parse HEAD)
printf 'a\n' > a.txt; git add a.txt
out=$("$PREP" "[*] granted" -- a.txt 2>&1); rc=$?
expect_exit "RED: a granted prep → exit 0" 0 "$rc"
expect_says "RED: …says it commits now" "$out" "committing now"
expect_says "RED: …and prints what it committed" "$out" "committed $(git rev-parse --short=7 HEAD) [*] granted"
if [ "$(git rev-parse HEAD)" != "$before" ]; then ok "RED: …HEAD moved"; else bad "RED: …HEAD moved" "HEAD stayed at $before"; fi
expect_eq "…the commit holds the staged file and only it" "a.txt" "$(changed_in_head)"
expect_not_says "…no short call is handed off" "$out" "# short call:"
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "…and no line waits" 1 "$rc"

d=$(new_repo grant_tree); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p .claude; printf '{"git-guard":{"assistant":["commit"]}}\n' > .claude/vdm-plugins.json
out=$("$PREP" --grant 2>&1); rc=$?
expect_eq "RED: a grant only in the working tree → --grant prints nothing" "" "$out"
before=$(git rev-parse HEAD)
printf 'a\n' > a.txt; git add a.txt
out=$("$PREP" "[*] not granted" -- a.txt 2>&1); rc=$?
expect_exit "…the prep → exit 0" 0 "$rc"
expect_says "RED: …hands off the line" "$out" "git commit -F"
expect_eq "RED: …and commits nothing itself" "$before" "$(git rev-parse HEAD)"

d=$(grant_repo grant_change '{"git-guard":{"assistant":["commit"]}}'); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf '{"git-guard":{"assistant":["commit","push"]}}\n' > .claude/vdm-plugins.json
git add .claude/vdm-plugins.json
before=$(git rev-parse HEAD)
out=$("$PREP" "[*] widen the grant" -- .claude/vdm-plugins.json 2>&1); rc=$?
expect_exit "a commit that changes the grant → exit 0" 0 "$rc"
expect_says "RED: …says the grant changes only by the user's run" "$out" "the grant changes only by the user"
expect_says "RED: …hands off the line" "$out" "git commit -F"
expect_eq "RED: …and commits nothing itself" "$before" "$(git rev-parse HEAD)"

d=$(grant_repo grant_other_key '{"git-guard":{"assistant":["commit"]}}'); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf '{"git-guard":{"assistant":["commit"],"subject-max":60}}\n' > .claude/vdm-plugins.json
git add .claude/vdm-plugins.json
before=$(git rev-parse HEAD)
out=$("$PREP" "[*] another key of the config" -- .claude/vdm-plugins.json 2>&1); rc=$?
expect_exit "a commit that changes another key of the config → exit 0" 0 "$rc"
expect_says "RED: …goes to the user too: the whole file is where the grant lives" "$out" "the grant changes only by the user"
expect_eq "RED: …and commits nothing itself" "$before" "$(git rev-parse HEAD)"

d=$(grant_repo grant_fail '{"git-guard":{"assistant":["commit"]}}'); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p .git/hooks
printf '#!/bin/sh\necho "fixture hook refuses" >&2\nexit 1\n' > .git/hooks/pre-commit
chmod +x .git/hooks/pre-commit
before=$(git rev-parse HEAD)
printf 'a\n' > a.txt; git add a.txt
out=$("$PREP" "[*] refused" -- a.txt 2>&1); rc=$?
expect_exit "RED: a granted commit the hook refuses → exit 1" 1 "$rc"
expect_says "…git's refusal is shown" "$out" "fixture hook refuses"
expect_says "RED: …and it says nothing was committed" "$out" "nothing committed"
expect_eq "…HEAD stayed" "$before" "$(git rev-parse HEAD)"
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "RED: …and its line is retired, not left waiting" 1 "$rc"

printf '\n=== a line with nothing left to commit is void, and says so once ===\n'
# docs/tasks/git-guard-line-taken-by-other-commit, DL #3. Field case (vdx,
# 2026-11-28): another session committed the line's eight paths under its own
# message, and for six days --pending kept naming the line, the reminder asked to
# end every turn with it, and nothing could take it back. Its own commit is
# found by its message; a commit under another message took its paths and left
# it nothing to commit.

d=$(new_repo spent_taken); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; printf 'b\n' > b.txt; git add a.txt b.txt
line=$("$PREP" "[*] ours" 2>/dev/null | head -1)
script=$("$PREP" --pending 2>/dev/null | head -1); script="${script#sh }"
git commit -qm "[*] another session's" -- a.txt b.txt
taker=$(git rev-parse --short=7 HEAD)
out=$("$PREP" --pending 2>/dev/null); rc=$?
expect_exit "RED: --pending once another commit took its paths → 5, not 0" 5 "$rc"
expect_says "RED: …saying it has nothing left to commit" "$out" "nothing left to commit"
expect_says "RED: …that what it prepared is in HEAD, by the commit that took it" "$out" "last changed by $taker"
expect_says "…naming the line by its subject" "$out" "[*] ours"
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "RED: …once: the next --pending → 1" 1 "$rc"
out=$(run_emitted "$line" 2>&1); rc=$?
expect_exit "the full line, run now, fails" 1 "$rc"
expect_says "RED: …before git, with the reason" "$out" "nothing left to commit"
expect_says "RED: …and says no new one is needed" "$out" "no new one is needed"
if [ -f "$script" ] && ! grep -qE 'git (commit|diff)|^cd ' "$script"; then
  out=$(sh "$script" 2>&1)
  expect_says "RED: the short call is a stub with the same reason" "$out" "nothing left to commit"
else
  bad "RED: the short call is a stub with the same reason" "[$script] $( [ -f "$script" ] && head -3 "$script")"
fi
expect_eq "…and HEAD is still the other commit" "$taker" "$(git rev-parse --short=7 HEAD)"

d=$(new_repo spent_verify); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
"$PREP" "[*] ours" >/dev/null 2>&1
git commit -qm "[*] theirs" -- a.txt
out=$("$PREP" --verify-last 2>&1); rc=$?
expect_exit "--verify-last after another commit took its paths → 0" 0 "$rc"
expect_says "RED: …says it had nothing left to commit, not that it waits" "$out" "had nothing left to commit"
expect_not_says "…and audits nothing as its own" "$out" "SWEPT IN"
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "…and retires it: --pending → 1" 1 "$rc"

d=$(new_repo spent_replaced); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'ours\n' > a.txt; git add a.txt
"$PREP" "[*] ours" >/dev/null 2>&1
printf 'theirs\n' > a.txt; git add a.txt; git commit -qm "[*] theirs" -- a.txt
out=$("$PREP" --pending 2>/dev/null); rc=$?
expect_exit "RED: another commit put other content on its path → 5" 5 "$rc"
expect_says "RED: …and it says its content is not in HEAD" "$out" "not with what it prepared"
expect_not_says "…not that it is in HEAD" "$out" "is in HEAD already"

d=$(new_repo spent_touched); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
"$PREP" "[*] ours" >/dev/null 2>&1
git commit -qm "[*] theirs" -- a.txt
touch -t 203001010000 a.txt
if [ -n "$(git diff-files --name-only -- a.txt)" ]; then ok "fixture: the touched file is stat-dirty for git"
else bad "fixture: the touched file is stat-dirty for git" "diff-files names nothing — the case below proves nothing"; fi
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "RED: a file touched with its content unchanged is no change → 5" 5 "$rc"

# Controls: a line that has something left to commit keeps waiting.
d=$(new_repo spent_control); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
"$PREP" "[*] ours" -- a.txt >/dev/null 2>&1
printf 'c\n' > c.txt; git add c.txt; git commit -qm "[*] another path" -- c.txt
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "control: a commit of other paths leaves the line waiting → 0" 0 "$rc"
d=$(new_repo spent_control_edit); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
"$PREP" "[*] ours" >/dev/null 2>&1
git commit -qm "[*] theirs" -- a.txt
printf 'a, edited again\n' > a.txt
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "control: its path edited again after that commit → still waiting, 0" 0 "$rc"

# The paths are read from where they were named. Explicit paths from a
# subdirectory name `x.txt`, which the top of the work tree does not have.
d=$(new_repo spent_subdir); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p sub; printf 'x\n' > sub/x.txt; git add sub/x.txt
(cd sub && "$PREP" "[*] from sub" -- x.txt >/dev/null 2>&1)
git commit -qm "[*] theirs" -- sub/x.txt
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "RED: a line prepared from a subdirectory, asked from the top → 5" 5 "$rc"
# A prep made before `.base` was written: from the top when every path is there…
d=$(new_repo spent_no_base); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
"$PREP" "[*] old" >/dev/null 2>&1
rm -f "$d"/tmp/*-commit-*.base
git commit -qm "[*] theirs" -- a.txt
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "RED: a prep without .base, its paths found at the top → 5" 5 "$rc"
# …and otherwise no verdict: it waits as it did.
d=$(new_repo spent_no_base_sub); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p sub; printf 'x\n' > sub/x.txt; git add sub/x.txt
(cd sub && "$PREP" "[*] old, from sub" -- x.txt >/dev/null 2>&1)
rm -f "$d"/tmp/*-commit-*.base
git commit -qm "[*] theirs" -- sub/x.txt
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "a prep without .base whose paths the top lacks → no verdict, still 0" 0 "$rc"

# docs/tasks/git-guard-line-consumed-on-other-branch: prepared on the first
# branch, carried to a new one by `git switch -c` and committed there, then
# asked about back on the first. Its message is on the other branch; its paths
# on this one equal HEAD, so its line has nothing left to commit here.
d=$(new_repo spent_branch); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
first=$(git symbolic-ref --short HEAD)
printf 'a\n' > a.txt; git add a.txt
"$PREP" "[*] on a branch" >/dev/null 2>&1
script=$("$PREP" --pending 2>/dev/null | head -1); script="${script#sh }"
git switch -q -c feature
sh "$script" >/dev/null 2>&1
expect_eq "fixture: the short call committed on the new branch" "[*] on a branch" "$(git log -1 --format=%s)"
git switch -q "$first"
out=$("$PREP" --pending 2>/dev/null); rc=$?
expect_exit "RED: back on the branch it was prepared on → 5, not waiting" 5 "$rc"
expect_says "RED: …its content is not in this HEAD" "$out" "committed on another branch"

printf '\n=== a line of this session waiting in another repository or a worktree is its own ===\n'
# docs/tasks/git-guard-handoff-other-repo, DL #3. Field cases (vdx, 2026-11-21,
# twice): a session in one repository prepared in a neighbouring one, and the
# Stop hook called the line another project's and advised preparing again —
# while --pending there showed it waiting. A product agent, 2026-11-27: the same
# for a line prepared in a git worktree. And nothing repeated such a line: the
# reminder asks --pending where the session stands.
export CLAUDE_CODE_SESSION_ID=sess-handoff GIT_GUARD_STATE_DIR="$TMP/handoff_state"
A=$(new_repo handoff_a); B=$(new_repo handoff_b)
export TMPDIR="$A/tmp"
cd "$B" || exit 1
printf 'b\n' > b.txt; git add b.txt
printed=$("$PREP" "[*] in B" 2>/dev/null)
line=$(printf '%s\n' "$printed" | head -1)
call=$(printf '%s\n' "$printed" | sed -n 's/^# short call: //p')
cd "$A" || exit 1
out=$(printf 'Run it:\n\n`%s`\n' "$call" | "$PREP" --check-handoff); rc=$?
expect_exit "RED: this session's line waiting in another repository passes --check-handoff → 0" 0 "$rc"
expect_silent "…silently" "$out"
out=$(printf '%s\n' "$line" | "$PREP" --check-handoff); rc=$?
expect_exit "RED: …its full line as well → 0" 0 "$rc"
out=$("$PREP" --pending 2>/dev/null); rc=$?
expect_exit "RED: --pending from the other repository names it → 0" 0 "$rc"
expect_says "…by its short call" "$out" "$call"
expect_says "RED: …saying where it waits" "$out" "[*] in B — prepared"
expect_says "RED: …and naming that repository" "$out" ", in $(cd "$B" && pwd -P)"
out=$(printf '`%s`\n' "$call" | CLAUDE_CODE_SESSION_ID=sess-other "$PREP" --check-handoff); rc=$?
expect_exit "control: in another session the same call is still named → 1" 1 "$rc"
out=$(printf '`sh %s/1700000000-1.sh`\n' "$GIT_GUARD_SHORT_DIR" | "$PREP" --check-handoff); rc=$?
expect_exit "control: a token prepared nowhere is still named → 1" 1 "$rc"
(cd / && sh "${call#sh }") >/dev/null 2>&1
expect_eq "fixture: the short call committed in B" "[*] in B" "$(git -C "$B" log -1 --format=%s)"
out=$(printf '`%s`\n' "$call" | "$PREP" --check-handoff); rc=$?
expect_exit "control: once it ran, it is named again → 1" 1 "$rc"
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "…and --pending in the other repository is silent → 1" 1 "$rc"

W=$(new_repo handoff_wt); cd "$W" || exit 1
export TMPDIR="$W/tmp"
git worktree add -q "$W/.claude/worktrees/x" -b feature-x 2>/dev/null
cd "$W/.claude/worktrees/x" || exit 1
printf 'w\n' > w.txt; git add w.txt
call=$("$PREP" "[*] in the worktree" 2>/dev/null | sed -n 's/^# short call: //p')
cd "$W" || exit 1
expect_eq "fixture: the main checkout stays on its own branch" "1" "$(git branch --show-current | grep -vc feature-x)"
out=$(printf '`%s`\n' "$call" | "$PREP" --check-handoff); rc=$?
expect_exit "RED: a line waiting in a worktree passes --check-handoff from the main checkout → 0" 0 "$rc"
out=$("$PREP" --pending 2>/dev/null); rc=$?
expect_exit "RED: …and --pending from the main checkout names it → 0" 0 "$rc"
expect_says "…in the worktree" "$out" ", in $(cd "$W/.claude/worktrees/x" && pwd -P)"
unset CLAUDE_CODE_SESSION_ID

printf '\n=== a line the helper runs itself is run by nobody else ===\n'
# docs/tasks/git-commit-privilege, Sidetrack #6. Under the grant the helper runs
# the line itself, and a long pre-commit kept --pending naming it "waiting" all
# the while: the reminder told the assistant to hand the owner a line already
# running (this repository, 2026-11-29). The helper marks the run with its pid.
d=$(new_repo running_line); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
"$PREP" "[*] being run" >/dev/null 2>&1
stem=""; for f in "$d"/tmp/*-commit-*.txt; do [ -f "$f" ] && stem="${f%.txt}"; done
sleep 60 & sp=$!
printf '%s\n' "$sp" > "$stem.running"
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "RED: while the helper runs it — a live pid in .running — --pending does not name it → 1" 1 "$rc"
kill "$sp" 2>/dev/null; wait "$sp" 2>/dev/null
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "control: once that pid is gone, the line is named waiting again → 0" 0 "$rc"

printf '\n=== detector: a path is the same path however it was named ===\n'
# A commit names its paths from the top of the work tree; the caller may name
# them absolutely, through a symlink to the project, or from a subdirectory.
# Field case (echelon, 2026-12-22 and 12-23): two granted commits took exactly
# the two files named by absolute path, and each was reported as SWEPT IN and
# NOT COMMITTED at once — the session stopped to ask the owner about a correct
# commit. Both real signals have to survive the comparison.
matches() {
  # matches <what> — the commit just made is audited, and clean.
  local o; o=$("$PREP" --verify-last 2>&1)
  expect_says "RED: $1 → the commit matches what was prepared" "$o" "matches what was prepared"
}
named_repo() { # a repository with docs/a.md staged; its physical path
  local r; r=$(new_repo "$1"); r=$(cd "$r" && pwd -P)
  ( cd "$r" && mkdir -p docs/sub && printf 'a\n' > docs/a.md && git add docs/a.md )
  printf '%s' "$r"
}

d=$(named_repo named_abs); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
line=$("$PREP" "[*] absolute" -- "$d/docs/a.md" 2>/dev/null)
run_emitted "$line" >/dev/null 2>&1; rc=$?
expect_exit "a line naming an absolute path commits" 0 "$rc"
matches "an absolute path"

d=$(named_repo named_absdir); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
line=$("$PREP" "[*] absolute directory" -- "$d/docs/" 2>/dev/null)
run_emitted "$line" >/dev/null 2>&1
matches "an absolute directory"

d=$(named_repo named_link); ln -s "$d" "$TMP/named_link_bridge"; cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
line=$("$PREP" "[*] through a link" -- "$TMP/named_link_bridge/docs/a.md" 2>/dev/null)
run_emitted "$line" >/dev/null 2>&1; rc=$?
expect_exit "a line naming a path through a symlink to the project commits" 0 "$rc"
matches "a path through a symlink to the project"

d=$(named_repo named_link_cwd); ln -s "$d" "$TMP/named_link_cwd_bridge"; cd "$TMP/named_link_cwd_bridge/docs" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
line=$("$PREP" "[*] from inside the link" -- a.md 2>/dev/null)
run_emitted "$line" >/dev/null 2>&1
matches "a relative path, standing inside the symlink"

d=$(named_repo named_sub); cd "$d/docs/sub" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
line=$("$PREP" "[*] from a subdirectory" -- ../a.md 2>/dev/null)
run_emitted "$line" >/dev/null 2>&1
matches "a path named from a subdirectory, with .."

d=$(named_repo named_inner_link); ln -s docs/sub "$d/shortcut"; cd "$d/shortcut" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
line=$("$PREP" "[*] from a shortcut" -- ../a.md 2>/dev/null)
run_emitted "$line" >/dev/null 2>&1
matches "a path with .. from a symlink inside the project"

d=$(named_repo named_gone); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
git commit -qm "[*] a file to remove"; git rm -q docs/a.md; rm -rf docs
line=$("$PREP" "[*] its directory is gone" -- "$TMP/named_gone/docs/a.md" 2>/dev/null)
run_emitted "$line" >/dev/null 2>&1; rc=$?
expect_exit "a line removing a file whose directory is gone commits" 0 "$rc"
matches "an absolute path whose directory is gone"

d=$(grant_repo named_grant '{"git-guard":{"assistant":["commit"]}}'); d=$(cd "$d" && pwd -P); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt
out=$("$PREP" "[*] granted, absolute" -- "$d/a.txt" 2>&1); rc=$?
expect_exit "RED: a granted commit of an absolute path → exit 0, no stop" 0 "$rc"
expect_not_says "RED: …and nothing is said to differ" "$out" "does not match what was prepared"

# The real signals, with the path named absolutely.
d=$(named_repo named_abs_extra); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
"$PREP" "[*] only mine" -- "$d/docs/a.md" >/dev/null 2>&1
printf 't\n' > theirs.txt; git add theirs.txt; git commit -qm "[*] only mine"
out=$("$PREP" --verify-last 2>&1)
expect_says "a neighbour's file is still SWEPT IN" "$out" "SWEPT IN"
expect_says "…by its name" "$out" "      theirs.txt"
expect_not_says "RED: …and the named file is not accused with it" "$out" "docs/a.md"

d=$(named_repo named_abs_missing); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'b\n' > b.txt; git add b.txt
"$PREP" "[*] both" -- "$d/docs/a.md" "$d/b.txt" >/dev/null 2>&1
git reset -q b.txt; git commit -qm "[*] both"
out=$("$PREP" --verify-last 2>&1)
expect_says "a named file that fell out is still NOT COMMITTED" "$out" "NOT COMMITTED"
expect_says "…by its name" "$out" "$d/b.txt"
expect_not_says "RED: …and nothing is SWEPT IN beside it" "$out" "SWEPT IN"

# `.` is the caller's directory, not the whole work tree.
d=$(named_repo named_dot); cd "$d/docs" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
"$PREP" "[*] this directory" -- . >/dev/null 2>&1
printf 't\n' > "$d/theirs.txt"; git add "$d/theirs.txt"; git commit -qm "[*] this directory"
out=$("$PREP" --verify-last 2>&1)
expect_says "RED: \`.\` named in a subdirectory does not cover a file above it" "$out" "      theirs.txt"
expect_not_says "…and covers the one in it" "$out" "docs/a.md"

# Outside the repository: a path that only shares the root's prefix is no path of it.
d=$(named_repo named_outside); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
mkdir -p "${d}docs"; printf 'a\n' > "${d}docs/a.md"      # the root's spelling, then docs/a.md with no slash
"$PREP" "[*] outside" -- "${d}docs/a.md" >/dev/null 2>&1
git commit -qm "[*] outside"
out=$("$PREP" --verify-last 2>&1)
expect_says "a path outside the repository covers nothing in it" "$out" "SWEPT IN"
expect_says "…and is reported as it was named" "$out" "${d}docs/a.md"

# The other two records: content (.blobs) and untrackings (.dels).
d=$(named_repo named_blobs); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
line=$("$PREP" "[*] late, same content" -- "$d/docs/a.md" 2>/dev/null)
printf 'n\n' > n.txt; git add n.txt; git commit -qm "neighbour" -- n.txt
run_emitted "$line" >/dev/null 2>&1
matches "an absolute path after HEAD moved, content as staged"
printf 'a2\n' > docs/a.md; git add docs/a.md
line=$("$PREP" "[*] late, other content" -- "$d/docs/a.md" 2>/dev/null)
printf 'n2\n' > n.txt; git add n.txt; git commit -qm "neighbour again" -- n.txt
printf 'a3\n' > docs/a.md; git add docs/a.md
run_emitted "$line" >/dev/null 2>&1
out=$("$PREP" --verify-last 2>&1)
expect_says "content rewritten since the prep is still CHANGED SINCE PREP" "$out" "CHANGED SINCE PREP"
expect_not_says "RED: …and that alone" "$out" "SWEPT IN"

d=$(named_repo named_dels); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
git commit -qm "[*] tracked"; git rm -q --cached docs/a.md
line=$("$PREP" "[*] untracked" -- "$d/docs/a.md" 2>/dev/null)
run_emitted "$line" >/dev/null 2>&1
cd docs || exit 1
matches "an untracking by absolute path, audited from a subdirectory"

# U+FFFD: a binary file is let through however it is named.
d=$(named_repo named_binary); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf '\000\001\357\277\275\000' > docs/x.bin; git add docs/x.bin
out=$("$PREP" --check -- "$d/docs/x.bin" 2>&1); rc=$?
expect_exit "RED: a binary file named by absolute path is not refused for U+FFFD" 0 "$rc"
out=$(cd docs && "$PREP" --check -- ./x.bin 2>&1); rc=$?
expect_exit "RED: …nor named with ./ from a subdirectory" 0 "$rc"
printf 'x \357\277\275\n' > docs/t.md; git add docs/t.md
out=$("$PREP" --check -- "$d/docs/t.md" 2>&1); rc=$?
expect_exit "…while a text file with it still is" 1 "$rc"
out=$("$PREP" --check -- "$d/docs/x.bin" "$d/docs/t.md" 2>&1); rc=$?
expect_exit "…beside a binary one too" 1 "$rc"
expect_not_says "…and only the text file is named" "$out" "x.bin"

printf '\n=== under the grant a commit names its paths ===\n'
# docs/tasks/git-commit-privilege, Sidetracks #4, #5, #7. Without a list the prep
# took a snapshot of the whole index, and under the grant committed it at once:
# three commits in one project (2026-11-23, 11-24) carried what other sessions
# of the same tree had staged. SWEPT IN was silent by construction — the
# snapshot WAS the recorded intent.
granted() { # granted <name> — a repository that grants commit, a.txt and a neighbour's theirs.txt staged
  local r; r=$(grant_repo "$1" '{"git-guard":{"assistant":["commit"]}}'); r=$(cd "$r" && pwd -P)
  ( cd "$r" && printf 'tmp/\n' > .git/info/exclude && printf 'a\n' > a.txt && printf 't\n' > theirs.txt && git add a.txt theirs.txt )
  printf '%s' "$r"
}
staged_now() { git diff --cached --name-only | tr '\n' ' '; }

d=$(granted list_missing); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
before=$(git rev-parse HEAD)
out=$("$PREP" "[*] no list" 2>&1); rc=$?
expect_says "RED: no list under the grant → refused, told to name the paths" "$out" "name the paths to commit"
expect_exit "…exit 1" 1 "$rc"
expect_eq "RED: …nothing committed" "$before" "$(git rev-parse HEAD)"
expect_says "RED: …what is staged is shown" "$out" "theirs.txt"
expect_says "RED: …with the word not to copy it whole" "$out" "not copy this list"
expect_says "RED: …and the form with a list" "$out" "git-guard-prepare '<subject>' -- <path>..."
expect_eq "…the index is as it was" "a.txt theirs.txt " "$(staged_now)"
out=$("$PREP" --check 2>&1); rc=$?
expect_says "RED: --check without a list says the same" "$out" "name the paths to commit"
expect_exit "…with the prep's exit" 1 "$rc"

out=$("$PREP" "[*] with a list" -- a.txt 2>&1); rc=$?
expect_exit "a list under the grant → exit 0" 0 "$rc"
expect_eq "…takes only the named path" "a.txt" "$(changed_in_head)"
expect_eq "…and leaves the neighbour's staged" "theirs.txt " "$(staged_now)"
expect_says "RED: …the commit prints its paths" "$out" "  A	a.txt"

# A merge takes the whole index, so it has a move of its own.
d=$(grant_repo granted_merge '{"git-guard":{"assistant":["commit"]}}'); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'tmp/\n' > .git/info/exclude
trunk=$(git symbolic-ref --short HEAD)
git switch -qc side; printf 's\n' > side.txt; git add side.txt; git commit -qm side
git switch -q "$trunk"; printf 'm\n' > main.txt; git add main.txt; git commit -qm main
git merge -q --no-ff --no-commit side >/dev/null 2>&1
out=$("$PREP" "[*] merge side" 2>&1); rc=$?
expect_exit "a merge without a list under the grant → exit 1" 1 "$rc"
expect_says "RED: …names the move for a merge" "$out" "git-guard-prepare --whole-index '<subject>'"
out=$("$PREP" "[*] merge side" -- main.txt 2>&1); rc=$?
expect_says "RED: …and so does the refusal of a list that misses its paths" "$out" "git-guard-prepare --whole-index '<subject>'"
out=$("$PREP" --whole-index "[*] merge side" -- side.txt 2>&1); rc=$?
expect_says "RED: --whole-index beside a list → refused" "$out" "takes no list"
out=$("$PREP" --whole-index "[*] merge side" 2>&1); rc=$?
expect_exit "RED: --whole-index commits the merge" 0 "$rc"
expect_eq "RED: …with two parents" 2 "$(git log -1 --format=%P | wc -w | tr -d ' ')"
expect_says "RED: …and prints what it brought" "$out" "  A	side.txt"
printf 'x\n' > x.txt; git add x.txt
out=$("$PREP" --whole-index "[*] no merge" 2>&1); rc=$?
expect_says "RED: --whole-index with no merge in progress → refused" "$out" "no merge or cherry-pick is in progress"

# An untracking is named like anything else.
d=$(granted granted_untrack); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'k\n' > key.txt; git add key.txt; git commit -qm key -- key.txt
printf 'key.txt\n' > .gitignore; git add .gitignore; git rm -q --cached key.txt
out=$("$PREP" "[*] untrack" -- key.txt .gitignore 2>&1); rc=$?
expect_exit "an untracking beside a neighbour's stage → exit 1" 1 "$rc"
expect_not_says "RED: …not sent to the form without a list" "$out" "prepare without a list"
expect_says "RED: …but told to name what is part of it" "$out" "name them too"
git reset -q -- a.txt theirs.txt
out=$("$PREP" "[*] untrack" -- key.txt .gitignore 2>&1); rc=$?
expect_exit "alone in the index, a named untracking commits" 0 "$rc"
expect_says "RED: …and is printed as a deletion" "$out" "  D	key.txt"

printf '\n=== the config check reads what the commit takes ===\n'
d=$(granted config_neighbour); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf '{"git-guard":{"assistant":["commit","push"]}}\n' > .claude/vdm-plugins.json; git add .claude/vdm-plugins.json
out=$("$PREP" "[*] mine beside their config" -- a.txt 2>&1); rc=$?
expect_not_says "RED: a neighbour's staged config does not stop a list without it" "$out" "the grant changes only by the user"
expect_eq "RED: …the commit is made" "a.txt" "$(changed_in_head)"
expect_eq "…and the config stays staged" ".claude/vdm-plugins.json theirs.txt " "$(staged_now)"
before=$(git rev-parse HEAD)
i=0
for spec in .claude/vdm-plugins.json .claude . ':/' '*.json'; do
  i=$((i+1))
  out=$("$PREP" --supersede "[*] takes the config $i" -- "$spec" 2>&1)
  expect_says "a list that takes the config ($spec) goes to the user" "$out" "the grant changes only by the user"
  expect_eq "…and commits nothing" "$before" "$(git rev-parse HEAD)"
done
mkdir -p sub
out=$(cd sub && "$PREP" --supersede "[*] from below" -- ../.claude 2>&1)
expect_says "…named from a subdirectory too" "$out" "the grant changes only by the user"
expect_eq "…and commits nothing" "$before" "$(git rev-parse HEAD)"

# A pathspec commit takes the file from disk, and git can be told not to notice
# that it changed there (security review of 8812c87).
for bit in assume-unchanged skip-worktree; do
  d=$(granted "config_$bit"); cd "$d" || exit 1
  export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
  git update-index "--$bit" .claude/vdm-plugins.json
  printf '{"git-guard":{"assistant":["commit","push"]}}\n' > .claude/vdm-plugins.json
  before=$(git rev-parse HEAD)
  out=$("$PREP" "[*] hidden by $bit" -- . 2>&1)
  expect_says "RED: a config changed on disk under --$bit goes to the user" "$out" "the grant changes only by the user"
  expect_eq "RED: …and nothing is committed" "$before" "$(git rev-parse HEAD)"
  out=$("$PREP" --supersede "[*] beside it" -- a.txt 2>&1)
  expect_eq "…while a list without it commits" "a.txt" "$(changed_in_head)"
  # A link to an identical copy: hash-object follows it, git commits the link.
  before=$(git rev-parse HEAD)
  git show HEAD:.claude/vdm-plugins.json > tmp/copy.json; ln -sf ../tmp/copy.json .claude/vdm-plugins.json
  out=$("$PREP" --supersede "[*] a link under $bit" -- . 2>&1)
  expect_says "RED: …a link to a copy of the config too" "$out" "the grant changes only by the user"
  expect_eq "RED: …and nothing is committed" "$before" "$(git rev-parse HEAD)"
  rm .claude/vdm-plugins.json; mv .claude tmp/claude; cp tmp/copy.json tmp/claude/vdm-plugins.json; ln -s tmp/claude .claude
  out=$("$PREP" --supersede "[*] a linked directory under $bit" -- .claude/vdm-plugins.json theirs.txt 2>&1)
  expect_eq "…nor is it when its directory is a link" "$before" "$(git rev-parse HEAD)"
done

printf '\n=== a cut output does not cut the commit ===\n'
slow_hook() { # a pre-commit hook that writes after its reader is gone
  mkdir -p .git/hooks
  printf '#!/bin/sh\necho gate one\nsleep 1\necho gate two\necho gate three >&2\n%s\n' "$1" > .git/hooks/pre-commit
  chmod +x .git/hooks/pre-commit
}
d=$(granted cut_head); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
slow_hook 'exit 0'
# Lines of the helper's own before the commit, as in the field case (a list of
# documents there): the first closes `head`, the next met a closed pipe.
printf '#!/bin/sh\nexit 3\n' > tmp/sync-unsure; chmod +x tmp/sync-unsure
export GIT_GUARD_SYNC_CHECK="$d/tmp/sync-unsure"
before=$(git rev-parse HEAD)
out=$("$PREP" "[*] cut" -- a.txt 2>&1 | head -1)
if [ "$(git rev-parse HEAD)" != "$before" ]; then ok "RED: \`| head -1\` → the commit is made"
else bad "RED: \`| head -1\` → the commit is made" "HEAD stayed; the reader got: $out"; fi
expect_eq "RED: …and the one line says so" "committed $(git rev-parse --short=7 HEAD) [*] cut" "$out"
"$PREP" --pending >/dev/null 2>&1; rc=$?
expect_exit "RED: …and no line is left waiting" 1 "$rc"
before=$(git rev-parse HEAD)
"$PREP" "[*] nobody reads" -- theirs.txt 2>&1 | true
if [ "$(git rev-parse HEAD)" != "$before" ]; then ok "RED: a reader gone at once → the commit is made"
else bad "RED: a reader gone at once → the commit is made" "HEAD stayed"; fi
export GIT_GUARD_SYNC_CHECK=off

d=$(granted cut_refused); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
slow_hook 'exit 1'
out=$("$PREP" "[*] cut" -- a.txt 2>&1 | head -1)
expect_says "RED: a refused commit, \`| head -1\` → the line says nothing was committed" "$out" "nothing committed"
log=$(printf '%s' "$out" | sed -n 's/.*whole output: \([^ ]*\).*/\1/p')
expect_says "RED: …and names a file with the whole output" "$(cat "$log" 2>/dev/null)" "gate three"
out=$("$PREP" "[*] cut" -- a.txt 2>/dev/null | head -1)
expect_says "RED: …stderr thrown away as well" "$out" "nothing committed"
out=$("$PREP" "[*] cut" -- a.txt 2>&1 | tail -1)
expect_says "RED: …and in the last line, for \`| tail\`" "$out" "nothing committed"
out=$("$PREP" "[*] cut" 2>&1 | head -1)
expect_says "RED: a refusal before the commit, \`| head -1\` → says so too" "$out" "nothing committed"

d=$(granted cut_swept); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
slow_hook 'printf h > hook.txt; git add hook.txt'
out=$("$PREP" "[*] cut" -- a.txt 2>&1 | head -1)
expect_says "RED: a commit with a swept-in path, \`| head -1\` → the line says SWEPT IN" "$out" "SWEPT IN"
expect_says "RED: …and to stop" "$out" "make no commit"

# A process the hook leaves behind does not hold the caller's output open.
d=$(granted left_behind); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
slow_hook 'sleep 20 >/dev/null 2>&1 & echo $! > tmp/left.pid'
out=$("$PREP" "[*] left behind" -- a.txt 2>&1)
if kill -0 "$(cat tmp/left.pid)" 2>/dev/null; then ok "RED: the prep's output ends with the prep, not with what its hook left running"
else bad "RED: the prep's output ends with the prep, not with what its hook left running" "the caller waited for it"; fi
kill "$(cat tmp/left.pid)" 2>/dev/null
expect_says "…and the commit is reported" "$out" "committed "

# While the helper commits, its output is held back, so a second prep has to be
# told what is going on rather than replace the line that is running.
d=$(granted second_prep); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
slow_hook 'sleep 4'
"$PREP" "[*] long" -- a.txt >/dev/null 2>&1 & bg=$!
n=0; while [ $n -lt 100 ]; do ls "$d"/tmp/*.running >/dev/null 2>&1 && break; sleep 0.1; n=$((n+1)); done
out=$("$PREP" --supersede "[*] second" -- theirs.txt 2>&1); rc=$?
expect_says "RED: a prep beside a running commit → told it is running" "$out" "is being made right now"
expect_exit "…exit 1" 1 "$rc"
wait "$bg"; rc=$?
expect_exit "RED: …and the running commit ends well" 0 "$rc"
expect_eq "RED: …with its own message" "[*] long" "$(git log -1 --format=%s)"

printf '\n=== a whole-index line after the branch moved ===\n'
# Field case (echelon, 2026-12-21): Syncthing brings a branch ref past git, the
# index stays the old HEAD's, and the tree check compares the index with itself.
d=$(new_repo head_moved); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'tmp/\n' > .git/info/exclude
printf 'k\n' > key.txt; printf 'm\n' > m.txt; git add key.txt m.txt; git commit -qm files
printf 'key.txt\n' > .gitignore; git add .gitignore; git rm -q --cached key.txt
line=$("$PREP" "[*] untrack" 2>/dev/null)
old=$(git rev-parse HEAD)
arrived=$( export GIT_INDEX_FILE="$d/tmp/other-index"; git read-tree HEAD; printf 'm2\n' > m.txt; git add m.txt
           git commit-tree -p HEAD -m arrived "$(git write-tree)" )
printf '%s\n' "$arrived" > ".git/$(git symbolic-ref HEAD)"
out=$(run_emitted "$line" 2>&1); rc=$?
expect_says "RED: the branch moved past git → the line says so" "$out" "the branch moved after this line was prepared"
expect_eq "RED: …and commits nothing" "$arrived" "$(git rev-parse HEAD)"
printf '%s\n' "$old" > ".git/$(git symbolic-ref HEAD)"
run_emitted "$line" >/dev/null 2>&1; rc=$?
expect_exit "control: on the HEAD it was prepared for, the same line commits" 0 "$rc"

# Its second case: a commit that only added a file arrives, and the file — in
# HEAD and on disk, not in the index — reads as an untracking.
d=$(new_repo arrived_file); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'tmp/\n' > .git/info/exclude
printf 'n\n' > n.txt; printf 'k\n' > key.txt; git add n.txt key.txt; git commit -qm files
printf 'key.txt\n' > .gitignore; git add .gitignore; git rm -q --cached n.txt key.txt
out=$("$PREP" "[*] untrack" 2>&1)
expect_says "RED: an untracked path no .gitignore covers is named apart" "$out" "git reset -- 'n.txt'"
expect_not_says "…and an ignored one is not" "$out" "git reset -- 'key.txt'"

printf '\n=== a named path without changes ===\n'
# docs/tasks/git-guard-prepare-unchanged-path. A project's agent (2026-12-01)
# named a file its edit had not reached: the commit took the others, was called a
# mismatch, and every later commit of an unattended session was forbidden.
two_files() { # two_files <name> [<config>] — a.txt changed and staged, b.txt and docs/ as in HEAD
  local r
  if [ -n "${2:-}" ]; then r=$(grant_repo "$1" "$2"); else r=$(new_repo "$1"); fi
  r=$(cd "$r" && pwd -P)
  ( cd "$r" && printf 'tmp/\nignored.txt\n' > .git/info/exclude && mkdir docs && printf 'a\n' > a.txt && printf 'b\n' > b.txt \
      && printf 'd\n' > docs/d.md && printf 'e\n' > docs/e.md && git add a.txt b.txt docs && git commit -qm files \
      && printf 'a2\n' > a.txt && git add a.txt )
  printf '%s' "$r"
}
prepared_here() { ls "$GIT_GUARD_STATE_DIR"/*/*-commit-*.txt "$GIT_GUARD_STATE_DIR"/*-commit-*.txt 2>/dev/null | wc -l | tr -d ' '; }
GRANT='{"git-guard":{"assistant":["commit"]}}'

for grant in "" "$GRANT"; do
  how=${grant:+ under the grant}
  d=$(two_files "unchanged${grant:+_granted}" "$grant"); cd "$d" || exit 1
  export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
  before=$(git rev-parse HEAD)
  refused() { # refused <what> <path as named> <args…>
    local what="$1" name="$2"; shift 2
    out=$("$PREP" "[*] x" -- "$@" 2>&1); rc=$?
    expect_says "RED: $what$how → refused by name" "$out" "$name has no changes"
    expect_exit "…exit 1" 1 "$rc"
    expect_eq "…nothing prepared, nothing committed" "0 $before" "$(prepared_here) $(git rev-parse HEAD)"
  }
  refused "an unchanged file beside a changed one" b.txt a.txt b.txt
  expect_says "RED: …told to drop it" "$out" "drop it from the list"
  expect_not_says "…and the changed one is not named" "$out" "a.txt has no changes"
  expect_eq "…the index is as it was" "a.txt " "$(staged_now)"
  refused "a directory of unchanged files" docs/ a.txt docs/
  refused "an unchanged file named absolutely" "$d/b.txt" a.txt "$d/b.txt"
  refused "an unchanged pathspec" '*.md' a.txt '*.md'
  mkdir -p sub; printf 's\n' > sub/b.txt; git add sub/b.txt
  refused "an unchanged file whose name ends a changed one's" b.txt sub/b.txt b.txt
  git reset -q -- sub/b.txt; rm sub/b.txt
  touch b.txt
  refused "a file only touched" b.txt a.txt b.txt
  cd docs || exit 1
  refused "an unchanged file named from a subdirectory" ../b.txt ../a.txt ../b.txt
  cd ..
  for p in nowhere.txt ignored.txt; do
    printf 'i\n' > ignored.txt
    out=$("$PREP" "[*] x" -- a.txt "$p" 2>&1); rc=$?
    expect_says "RED: a path git does not have ($p)$how → refused in other words" "$out" "$p: git has nothing there"
    expect_exit "…exit 1" 1 "$rc"
  done
done

d=$(two_files unchanged_not); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
out=$("$PREP" --check -- a.txt b.txt 2>&1); rc=$?
expect_says "RED: --check says the same" "$out" "b.txt has no changes"
expect_exit "RED: …with the prep's exit" 1 "$rc"
"$PREP" "[*] waits" -- a.txt >/dev/null 2>&1
out=$("$PREP" --supersede "[*] instead" -- a.txt b.txt 2>&1)
expect_eq "RED: a refused --supersede leaves the waiting line alone" 1 "$(prepared_here)"
expect_says "RED: …and it is still the one that waits" "$("$PREP" --pending 2>&1)" "[*] waits"

# What is a change: each of these is prepared as before.
changes() { # changes <what> <path…>
  local what="$1"; shift
  out=$("$PREP" --supersede "[*] $what" -- "$@" 2>&1); rc=$?
  expect_exit "$what is a change → prepared" 0 "$rc"
}
git rm -q docs/e.md;                         changes "a deletion" docs/e.md
git mv docs/d.md docs/moved.md;              changes "a rename, by its new name" docs/moved.md
                                             changes "a rename, by its old name" docs/d.md
chmod +x b.txt; git add b.txt;               changes "a file's mode" b.txt
printf 'n\n' > new.txt; git add new.txt;     changes "a new file" new.txt
mkdir fresh; printf 'n\n' > fresh/n.txt;     changes "an untracked file under a directory" fresh a.txt
printf 'u\n' > loose.txt;                    changes "an untracked file" loose.txt a.txt
git rm -q --cached .keep
out=$("$PREP" --supersede "[*] untracked" -- .keep 2>&1)
expect_not_says "an untracking is a change" "$out" "has no changes"
for bit in assume-unchanged skip-worktree; do
  d=$(two_files "unchanged_$bit"); cd "$d" || exit 1
  export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
  git update-index "--$bit" b.txt; printf 'b2\n' > b.txt
  changes "an edit hidden by --$bit" a.txt b.txt
done

# No HEAD: everything git holds is new, and nothing is refused as unchanged.
d="$TMP/unchanged_unborn"; mkdir -p "$d/tmp"; cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
git init -q .; printf 'a\n' > a.txt; git add a.txt
changes "a file of the first commit" a.txt

# A merge commits the whole index whatever the list says, and a file resolved to
# our side equals HEAD: naming it is no mistake.
d=$(two_files unchanged_merge "$GRANT"); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
git commit -qm a2; trunk=$(git symbolic-ref --short HEAD)
git switch -qc side; printf 'side\n' > b.txt; printf 's\n' > s.txt; git add b.txt s.txt; git commit -qm side
git switch -q "$trunk"; printf 'ours\n' > b.txt; git add b.txt; git commit -qm ours
git merge -q --no-ff --no-commit side >/dev/null 2>&1; git checkout -q --ours b.txt; git add b.txt
out=$("$PREP" "[*] merge" -- s.txt b.txt 2>&1); rc=$?
expect_exit "a merge's list with a file resolved to our side → committed" 0 "$rc"
expect_eq "…with two parents" 2 "$(git log -1 --format=%P | wc -w | tr -d ' ')"

printf '\n=== a named path that lost its change on the way ===\n'
# The commit is right and lacks a path that equals HEAD: a warning, not the end
# of the session's commits. Beside it, the two that must still stop.
lost() { # lost <name> — a.txt and b.txt staged under the grant
  d=$(two_files "$1" "$GRANT"); cd "$d" || exit 1
  export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
  printf 'b2\n' > b.txt; git add b.txt
}
hook_is() { mkdir -p .git/hooks; printf '#!/bin/sh\n%s\n' "$1" > .git/hooks/pre-commit; chmod +x .git/hooks/pre-commit; }
STOP="make no commit of your own"

lost lost_warn
git config hook.drop.event pre-commit-line; git config hook.drop.command 'git checkout -q HEAD -- b.txt'
out=$("$PREP" "[*] both" -- a.txt b.txt 2>&1); rc=$?
expect_eq "the commit holds the other path" "a.txt" "$(changed_in_head)"
expect_exit "RED: a path equal to HEAD left out → exit 0" 0 "$rc"
expect_not_says "RED: …the session is not stopped" "$out" "$STOP"
expect_says "RED: …the path is named in a warning" "$out" "not in the commit, and equal to HEAD: b.txt"
expect_says "RED: …and the first line says so" "$(printf '%s\n' "$out" | head -n 1)" "⚠ without b.txt"
git config --unset hook.drop.command; git config --unset hook.drop.event
printf 'c\n' > c.txt; git add c.txt
out=$("$PREP" "[*] next" -- c.txt 2>&1); rc=$?
expect_exit "…and the next commit goes through" 0 "$rc"
expect_not_says "…with nothing said about the last one" "$out" "b.txt"

lost lost_real
hook_is 'git reset -q HEAD -- b.txt'
out=$("$PREP" "[*] both" -- a.txt b.txt 2>&1); rc=$?
expect_eq "control: the hook kept b.txt out" "a.txt" "$(changed_in_head)"
expect_exit "a path left out with its change still here → exit 1" 1 "$rc"
expect_says "…NOT COMMITTED" "$out" "NOT COMMITTED"
expect_says "…and the session stops" "$out" "$STOP"

lost lost_swept
hook_is 'printf "t\n" > theirs.txt; git add theirs.txt'
out=$("$PREP" "[*] both" -- a.txt b.txt 2>&1); rc=$?
expect_exit "a file swept in → exit 1" 1 "$rc"
expect_says "…SWEPT IN" "$out" "SWEPT IN"
expect_says "…and the session stops" "$out" "$STOP"

lost lost_both
git config hook.drop.event pre-commit-line; git config hook.drop.command 'git checkout -q HEAD -- b.txt'
hook_is 'printf "t\n" > theirs.txt; git add theirs.txt'
out=$("$PREP" "[*] both" -- a.txt b.txt 2>&1); rc=$?
expect_exit "a file swept in beside a path equal to HEAD → exit 1" 1 "$rc"
expect_says "…and the session stops" "$out" "$STOP"

# A line the user ran: the next prep says it once, and does not call it a mismatch.
d=$(two_files lost_line); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'b2\n' > b.txt; git add b.txt
line=$("$PREP" "[*] both" -- a.txt b.txt 2>/dev/null)
git checkout -q HEAD -- b.txt
run_emitted "$line" >/dev/null 2>&1
out=$("$PREP" --verify-last 2>&1)
expect_says "RED: --verify-last warns about it" "$out" "not in the commit, and equal to HEAD: b.txt"
expect_not_says "RED: …without calling it a mismatch" "$out" "does not match what was prepared"

# …but not when a neighbour's commit put other content there: that is a mismatch.
d=$(two_files lost_other); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'b2\n' > b.txt; git add b.txt
line=$("$PREP" "[*] both" -- a.txt b.txt 2>/dev/null)
printf 'b3\n' > b.txt; git add b.txt; git commit -qm neighbour -- b.txt
run_emitted "$line" >/dev/null 2>&1
out=$("$PREP" --verify-last 2>&1)
expect_says "a path another commit rewrote meanwhile is still a mismatch" "$out" "CHANGED SINCE PREP"

# …nor when the change is still on disk, unstaged.
d=$(two_files lost_tree); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'b2\n' > b.txt; git add b.txt
"$PREP" "[*] both" -- a.txt b.txt >/dev/null 2>&1
git reset -q -- b.txt; git commit -qm "[*] both"
expect_says "a change left on disk stays a mismatch" "$("$PREP" --verify-last 2>&1)" "NOT COMMITTED"

# An empty commit is never in order, whatever its paths equal now.
d=$(two_files lost_empty); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
"$PREP" "[*] a" -- a.txt >/dev/null 2>&1
git checkout -q HEAD -- a.txt; git commit -q --allow-empty -m "[*] a"
expect_says "an empty commit stays a mismatch" "$("$PREP" --verify-last 2>&1)" "EMPTY COMMIT"

# An untracking undone on the way: the file is back in git, equal to HEAD.
d=$(two_files lost_untracking); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
git rm -q --cached b.txt; "$PREP" "[*] untrack" -- a.txt b.txt >/dev/null 2>&1
git add b.txt; git commit -qm "[*] untrack"
expect_says "an untracking undone stays a mismatch" "$("$PREP" --verify-last 2>&1)" "NOT UNTRACKED"

printf '\n=== the audit of a commit costs one pass over its paths ===\n'
# Every path of the commit was tried against every named one, and an untracking or
# a blob cost a git process per path: after a commit of 3 100 files the next prep
# ran for minutes. Counted, not timed: bash's own commands from its trace, git by a
# shim, on two sizes. Four times the paths is about four times the commands; a pass
# over pairs is sixteen (docs/tasks/git-guard-verify-quadratic).
mkdir -p "$TMP/gitshim"
printf '#!/bin/sh\necho x >> "$GIT_CALLS"\nexec %s "$@"\n' "$(type -P git)" > "$TMP/gitshim/git"
chmod +x "$TMP/gitshim/git"
export GIT_CALLS="$TMP/git-calls"
# audit — --verify-last: sets AUDIT to what it said, STEPS to the commands bash ran,
# GITS to the git processes it started.
audit() {
  : > "$GIT_CALLS"
  AUDIT=$(PS4='+trace ' PATH="$TMP/gitshim:$PATH" bash -x "$PREP" --verify-last 2>"$TMP/trace")
  STEPS=$(grep -ac '^+*trace ' "$TMP/trace"); GITS=$(grep -c . "$GIT_CALLS")
  AUDIT="$AUDIT$(grep -av '^+*trace ' "$TMP/trace")"
}
some() { local i=1; mkdir -p "$1"; while [ "$i" -le "$2" ]; do printf '%s\n' "$i" > "$1/f$i"; i=$((i+1)); done; }
sized() { # sized <shape> <n> — a repo whose last commit has n paths, prepared that way
  local line
  d=$(new_repo "size_$1_$2"); cd "$d" || exit 1
  export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
  printf 'tmp/\n' > .git/info/exclude
  case "$1" in
    same)  some x "$2"; git add x; line=$("$PREP" "[*] n" 2>/dev/null); run_emitted "$line" >/dev/null 2>&1 ;;
    dir)   some x "$2"; git add x; line=$("$PREP" "[*] n" -- x 2>/dev/null); run_emitted "$line" >/dev/null 2>&1 ;;
    other) some x "$2"; git add x; "$PREP" "[*] n" >/dev/null 2>&1
           git rm -rq --cached x; some y "$2"; git add y; git commit -qm "[*] n" ;;
    dels)  some x "$2"; git add x; git commit -qm files; git rm -rq --cached x
           "$PREP" "[*] n" >/dev/null 2>&1; git commit -qm "[*] n" ;;
    blobs) some x "$2"; git add x; "$PREP" "[*] n" >/dev/null 2>&1
           git commit -q --allow-empty --only -m neighbour; git commit -qm "[*] n" ;;
    taken) some x "$2"; git add x; "$PREP" "[*] n" >/dev/null 2>&1
           git commit -qm neighbour; printf 'z\n' > z; git add z; git commit -qm "[*] n" ;;
    idle)  some x "$2"; printf 'z\n' > z; git add x z; "$PREP" "[*] n" >/dev/null 2>&1
           git commit -qm neighbour -- x; git commit -qm "[*] n" ;;
  esac
}
for shape in same dir other dels blobs taken idle; do
  sized "$shape" 10;  audit; s1=$STEPS g1=$GITS
  sized "$shape" 40; audit
  case "$shape" in
    other) expect_says "$shape: canary — both directions are reported" "$AUDIT" "NOT COMMITTED" ;;
    idle)  expect_says "$shape: canary — the paths a neighbour took are named" "$AUDIT" "and equal to HEAD" ;;
    taken) expect_says "$shape: canary — the one path nobody named is reported" "$AUDIT" "SWEPT IN" ;;
    *)     expect_says "$shape: canary — the commit was audited" "$AUDIT" "matches what was prepared" ;;
  esac
  if [ "$s1" -gt 0 ] && [ "$STEPS" -lt $((s1 * 5)) ]; then ok "$shape: commands grow with the paths ($s1 → $STEPS)"
  else bad "$shape: commands grow with the paths" "10 paths: $s1, 40 paths: $STEPS"; fi
  expect_eq "$shape: git processes do not grow" "$g1" "$GITS"
done

printf '\n=== asking whether a line is spent costs no git process per path ===\n'
# The reminder asks --pending at every prompt. A line whose paths another commit
# took cost a git process per path, and two more per file git saw as touched
# (docs/tasks/git-guard-spent-per-path).
pend() { : > "$GIT_CALLS"; PEND=$(PATH="$TMP/gitshim:$PATH" "$PREP" --pending 2>/dev/null); PRC=$?; GITS=$(grep -c . "$GIT_CALLS"); }
spent_of() { # spent_of <shape> <n> — a line of n paths that another commit took
  d=$(new_repo "spent_$1_$2"); cd "$d" || exit 1
  export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
  printf 'tmp/\n' > .git/info/exclude
  some x "$2"; git add x
  [ "$1" != dels ] || { git commit -qm files; git rm -rq --cached x; }
  "$PREP" "[*] n" >/dev/null 2>&1; git commit -qm neighbour
  [ "$1" != touched ] || touch -t 203001010000 x/*
}
for shape in blobs dels touched; do
  spent_of "$shape" 10; pend; g1=$GITS
  spent_of "$shape" 40; pend
  expect_exit "$shape: canary — the line is spent → 5" 5 "$PRC"
  expect_says "$shape: canary — …and its content is in HEAD" "$PEND" "is in HEAD already"
  expect_eq "RED: $shape: git processes do not grow" "$g1" "$GITS"
done
# One path of many decides, wherever it stands in the list.
spent_of touched 40; printf 'edited\n' > x/f7; pend
expect_exit "one touched file of 40 was edited → the line waits, 0" 0 "$PRC"
spent_of blobs 10; mv x/f7 same; ln -s ../same x/f7; pend
expect_exit "a file replaced by a link to the same content → the line waits, 0" 0 "$PRC"
spent_of blobs 40; printf 'theirs\n' > x/f7; git add x; git commit -qm theirs; pend
expect_says "one path of 40 has another's content → not what was prepared" "$PEND" "not with what it prepared"
spent_of dels 40; git add x/f7; git commit -qm back; pend
expect_says "one untracked path of 40 is back in HEAD → not what was prepared" "$PEND" "not with what it prepared"
# Names that a list on stdin, or git's own reading of its arguments, would change.
d=$(new_repo spent_odd); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'tmp/\n' > .git/info/exclude; git config core.precomposeunicode false
for f in "with space" "имя" $'two\nlines' '"q".txt' '"q' ":colon" " lead" "x*" "[a]" "$(printf 'e\314\201')"; do printf '%s\n' "$f" > "./$f"; done
git add -A; "$PREP" "[*] odd" -- . >/dev/null 2>&1; git commit -qm neighbour; git config core.precomposeunicode true
expect_says "canary: the record holds the name with a leading colon" "$(tr '\0' '\n' < "$(ls "$d"/tmp/*-commit-*.blobs)")" ":colon"
touch -t 203001010000 ./*; pend
expect_exit "odd names, all touched → spent, 5" 5 "$PRC"
expect_says "…with their content in HEAD" "$PEND" "is in HEAD already"

# Names a line-based tool would split, quote or read as a pattern.
d=$(new_repo odd_names); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'tmp/\n' > .git/info/exclude
odd=("with space.txt" "it's \"q\".txt" $'two\nlines.txt' $'two%0Alines.txt' "имя.txt" "a[1].txt" "back\\slash.txt" ":colon.txt" " lead.txt" "x*.txt")
for f in "${odd[@]}"; do printf '%s\n' "$f" > "./$f"; done
git add -A; "$PREP" "[*] odd" >/dev/null 2>&1
git commit -q --allow-empty --only -m neighbour      # HEAD moved: the blobs are compared too
git commit -qm "[*] odd"
out=$("$PREP" --verify-last 2>&1)
expect_says "odd names, HEAD moved → matches" "$out" "matches what was prepared"
for f in "${odd[@]}"; do printf 'more\n' >> "./$f"; done
git add -A; "$PREP" "[*] odd2" >/dev/null 2>&1
git commit -qm neighbour                             # took them all
printf 'z\n' > z.txt; git add z.txt; git commit -qm "[*] odd2"
out=$("$PREP" --verify-last 2>&1)
expect_not_says "odd names a neighbour committed unchanged → their content is not called changed" "$out" "CHANGED SINCE PREP"
expect_says "…while the file nobody named is SWEPT IN" "$out" "SWEPT IN"
# A newline in a name is not the escape that stands for it.
printf 'n\n' >> $'two\nlines.txt'; git add -A; "$PREP" "[*] nl" >/dev/null 2>&1
git reset -q; printf 'n\n' >> 'two%0Alines.txt'; git add 'two%0Alines.txt'; git commit -qm "[*] nl"
expect_says "a name with a newline is not taken for its escaped twin" "$("$PREP" --verify-last 2>&1)" "SWEPT IN"
# …nor told by its first line alone.
printf 'n\n' > $'one\nmine'; git add $'one\nmine'; "$PREP" "[*] nl2" >/dev/null 2>&1
git reset -q; printf 'n\n' > $'one\ntheirs'; git add $'one\ntheirs'; git commit -qm "[*] nl2"
expect_says "two names alike up to a newline are two names" "$("$PREP" --verify-last 2>&1)" "SWEPT IN"

# `x*.txt` untracked, `x!.txt` changed: asked as a pathspec, the first answered for both.
d=$(new_repo glob_untracked); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'tmp/\n' > .git/info/exclude
printf '1\n' > 'x!.txt'; printf '1\n' > 'x*.txt'; git add -A; git commit -qm files
printf '2\n' > 'x!.txt'; git add 'x!.txt'; git rm -q --cached ':(literal)x*.txt'
"$PREP" "[*] glob" >/dev/null 2>&1; git commit -qm "[*] glob"
expect_says "RED: an untracked name with a star is asked by its name" "$("$PREP" --verify-last 2>&1)" "matches what was prepared"

# What a named path covers, in the one place that decides it now.
covers() { # covers <desc> <expected words> <named> <committed>...
  local want="$2" desc="$1" named="$3" f; shift 3
  d=$(new_repo covers); cd "$d" || exit 1
  export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
  for f; do mkdir -p "$(dirname "$f")"; printf 'c\n' > "$f"; git add -- "$f"; done
  "$PREP" "[*] c" -- "$named" >/dev/null 2>&1
  # The record as the caller spelled it, and no directory to read it from.
  printf '%s\0' "$named" > "$(ls "$TMPDIR"/*.paths)"; rm -f "$TMPDIR"/*.base
  git commit -qm "[*] c"
  expect_says "$desc" "$("$PREP" --verify-last 2>&1)" "$want"
}
covers "a/b covers a/b/c.txt"        "matches"  a/b    a/b/c.txt
covers "./a/ covers a/b.txt"         "matches"  ./a/   a/b.txt
covers ". covers everything"         "matches"  .      a/b.txt c.txt
covers "a/b does not cover a/bc"     "SWEPT IN" a/b    a/b a/bc
covers "a/b/c.txt does not cover a/b/d.txt" "SWEPT IN" a/b/c.txt a/b/c.txt a/b/d.txt

# `.` covers every file there is, and an empty commit has none.
d=$(new_repo dot_empty); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'tmp/\n' > .git/info/exclude
printf 'a\n' > a.txt; git add a.txt; "$PREP" "[*] dot" -- . >/dev/null 2>&1
git rm -q --cached a.txt; git commit -q --allow-empty -m "[*] dot"
expect_says "the directory itself named, nothing committed → EMPTY COMMIT" "$("$PREP" --verify-last 2>&1)" "EMPTY COMMIT"

# A comparison that did not run is not a match.
d=$(new_repo no_awk); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt; "$PREP" "[*] a" >/dev/null 2>&1; git commit -qm "[*] a"
mkdir -p "$TMP/badawk"; printf '#!/bin/sh\ncat >/dev/null; exit 2\n' > "$TMP/badawk/awk"; chmod +x "$TMP/badawk/awk"
out=$(PATH="$TMP/badawk:$PATH" "$PREP" --verify-last 2>&1)
expect_says "awk that fails → the commit could not be compared" "$out" "could not be compared"
expect_not_says "…and is not said to match" "$out" "matches what was prepared"

printf '\n=== the first commit of a repository ===\n'
# Its prep has no HEAD on record, and that read as "history was rewritten": the
# commit went unaudited and the line was retired with a false reason (a project's
# agent, 2026-12-18).
empty_repo() { # empty_repo <name> [<git init flag>]
  d="$TMP/$1"; rm -rf "$d"; mkdir -p "$d/tmp"; cd "$d" || exit 1
  git init -q ${2:+"$2"} . ; git config user.email t@example.com; git config user.name t
  printf 'tmp/\n' > .git/info/exclude
  export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
}
next_commit() { printf '%s\n' "$1" > "$1"; git add -- "$1"; git commit -qm "[*] $1"; }

for fmt in sha1 sha256; do
  empty_repo "first_$fmt" "--object-format=$fmt"
  mkdir dir; printf 'a\n' > a.txt; printf 'b\n' > dir/b.txt; git add a.txt dir
  line=$("$PREP" "Initial commit" 2>/dev/null); run_emitted "$line" >/dev/null 2>&1
  first=$(git rev-parse --short HEAD)
  [ "$fmt" = sha1 ] && next_commit later.txt
  expect_says "RED: the first commit ($fmt) is audited" "$("$PREP" --verify-last 2>&1)" "✓ $first matches what was prepared"
done

empty_repo first_swept
printf 'a\n' > a.txt; printf 'b\n' > b.txt; git add a.txt b.txt
"$PREP" "Initial commit" >/dev/null 2>&1
git rm -q --cached b.txt; printf 't\n' > theirs.txt; git add theirs.txt; git commit -qm "Initial commit"
out=$("$PREP" --verify-last 2>&1)
expect_says "RED: a first commit with a file nobody named → SWEPT IN" "$out" "SWEPT IN"
expect_says "RED: …and a named one left out → NOT COMMITTED" "$out" "NOT COMMITTED"
expect_not_says "…it is not called empty" "$out" "EMPTY COMMIT"

# Somebody else made the first commit; ours landed on it.
empty_repo first_second
printf 'a\n' > a.txt; git add a.txt
line=$("$PREP" "Initial commit" -- a.txt 2>/dev/null)
printf 't\n' > theirs.txt; git add theirs.txt; git commit -qm theirs -- theirs.txt
run_emitted "$line" >/dev/null 2>&1
expect_eq "control: ours has a parent" "2" "$(git rev-list --count HEAD)"
expect_says "RED: ours on somebody's first commit is audited" "$("$PREP" --verify-last 2>&1)" "matches what was prepared"

empty_repo first_rewritten
printf 'a\n' > a.txt; git add a.txt
line=$("$PREP" "Initial commit" -- a.txt 2>/dev/null)
printf 't\n' > theirs.txt; git add theirs.txt; git commit -qm theirs -- theirs.txt
printf 'other\n' > a.txt; git add a.txt; git commit -qm "Initial commit" -- a.txt
out=$("$PREP" --verify-last 2>&1)
expect_says "RED: …and its content is compared, HEAD having moved" "$out" "CHANGED SINCE PREP"
expect_says "RED: …prepared before the first commit, in words" "$out" "prepared before the first commit and ran on"

# Somebody else's first commit, our line not run.
empty_repo first_theirs
printf 'a\n' > a.txt; git add a.txt
line=$("$PREP" "Initial commit" -- a.txt 2>/dev/null)
printf 't\n' > theirs.txt; git add theirs.txt; git commit -qm theirs -- theirs.txt
"$PREP" --pending >"$TMP/pending" 2>&1; rc=$?
expect_says "RED: our line still waits on somebody's first commit" "$(cat "$TMP/pending")" "Initial commit"
expect_says "RED: …--verify-last says it has not been committed" "$("$PREP" --verify-last 2>&1)" "has not been committed yet"
run_emitted "$line" >/dev/null 2>&1
expect_says "…and it still commits" "$("$PREP" --verify-last 2>&1)" "matches what was prepared"

empty_repo first_taken
printf 'a\n' > a.txt; git add a.txt; "$PREP" "Initial commit" >/dev/null 2>&1
git commit -qm theirs
expect_says "RED: somebody's first commit took our paths → nothing left to commit" "$("$PREP" --verify-last 2>&1)" "nothing left to commit"

# An old history under the same subject: `git init`, a prep, then a pull; or a
# branch made with --orphan. Its commit is older than the prep, so it is not ours.
empty_repo first_pulled
printf 'a\n' > a.txt; git add a.txt; "$PREP" "Initial commit" -- a.txt >/dev/null 2>&1
old=$(printf 'Initial commit\n' | GIT_AUTHOR_DATE='1700000000 +0000' GIT_COMMITTER_DATE='1700000000 +0000' \
      git commit-tree "$(git hash-object -t tree -w /dev/null)")
git update-ref HEAD "$old"
expect_says "an older commit under the same subject is not ours" "$("$PREP" --verify-last 2>&1)" "has not been committed yet"

# Control: a history that WAS rewritten is still told as before.
d=$(new_repo rewritten); cd "$d" || exit 1
export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
printf 'a\n' > a.txt; git add a.txt; "$PREP" "[*] a" >/dev/null 2>&1
git commit -q --amend -m other
expect_says "the prep's HEAD amended away → history was rewritten" "$("$PREP" --verify-last 2>&1)" "history was rewritten since the prep"

# The grant is read from HEAD: with none, the first commit is always the user's.
empty_repo first_granted
mkdir .claude; printf '{"git-guard":{"assistant":["commit"]}}\n' > .claude/vdm-plugins.json
git add .claude; line=$("$PREP" "Initial commit" 2>/dev/null)
expect_eq "a grant not yet committed commits nothing" "" "$(git rev-parse -q --verify HEAD)"
expect_says "…the line is handed off" "$line" "git commit -F"

printf '\n=== git that knows no author refuses here, not in the user'"'"'s hands ===\n'
# The access layer's case (2026-11-05): `git init` on a machine whose ~/.gitconfig
# holds `user.useconfigonly` and no address; the prep handed off a line, and the line
# died with "Author identity unknown". Set here in each fixture: this suite's global
# config is /dev/null, where git guesses an address from the host name and commits.
no_author() {  # no_author <name> — a repository that commits, then forgets its author
  d=$(new_repo "$1"); cd "$d" || exit 1
  export TMPDIR="$d/tmp" GIT_GUARD_STATE_DIR="$d/tmp"
  printf 'a\n' > a.txt; git add a.txt
  git config --unset user.name; git config --unset user.email
  git config user.useconfigonly true
}
files_left() { find "$TMPDIR" -name '*-commit*' | grep -c .; }

no_author ident
base=$(git rev-parse HEAD)
git commit -qm probe -- a.txt >/dev/null 2>&1; rc=$?
expect_exit "the fixture: git itself refuses to commit here" 128 "$rc"
out=$("$PREP" "[*] a" -- a.txt 2>"$TMP/err"); rc=$?; err=$(cat "$TMP/err")
expect_exit "RED: no author → refused" 1 "$rc"
expect_silent "RED: …no line on stdout" "$out"
expect_eq "RED: …and no message file" "0" "$(files_left)"
expect_says "RED: …saying who git does not know" "$err" "git does not know the author"
expect_says "…with git's own reason" "$err" "git: no "
expect_says "RED: …and the commands, for this repository" "$err" "config user.name '<name>' && git -C "
expect_says "…both of them" "$err" "config user.email '<address>'"
expect_not_says "…with no address guessed" "$err" "@"
out=$("$PREP" --check -- a.txt 2>&1); rc=$?
expect_exit "RED: --check refuses the same" 1 "$rc"
expect_says "RED: …for the same reason" "$out" "git does not know the author"

# The command it prints, followed, is enough.
cmd=$(sed -n 's/^ *\(git -C .*config user.name.*\)$/\1/p' <<<"$err" | sed "s/<name>/John Doe/; s/<address>/john@example.com/")
eval "$cmd"
line=$("$PREP" "[*] a" -- a.txt 2>/dev/null); rc=$?
expect_exit "the printed commands run → the prep passes (control)" 0 "$rc"
run_emitted "$line" >/dev/null 2>&1
expect_eq "…and the line commits, signed so" "John Doe <john@example.com>" "$(git log -1 --format='%an <%ae>')"

# The author is lost while a line waits: the refusal of --supersede leaves it whole.
no_author ident_waiting
git config user.name t; git config user.email t@t
first=$("$PREP" "[*] the block" -- a.txt 2>/dev/null)
git config --unset user.name; git config --unset user.email
out=$("$PREP" --supersede "[*] another" -- a.txt 2>&1); rc=$?
expect_exit "RED: --supersede with no author → refused" 1 "$rc"
expect_says "RED: …saying the waiting line stands" "$out" "nothing was replaced"
git config user.name t; git config user.email t@t
run_emitted "$first" >/dev/null 2>&1; rc=$?
expect_exit "RED: …and it does: once git knows the author it commits" 0 "$rc"
expect_eq "…under its own message" "[*] the block" "$(git log -1 --format=%s)"

# Whoever names the author in the environment is an author git knows.
no_author ident_env
out=$(GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t "$PREP" "[*] a" -- a.txt 2>/dev/null); rc=$?
expect_exit "author and committer from the environment alone → passes" 0 "$rc"
expect_says "…with a line" "$out" "git commit -F"
no_author ident_committer
out=$(GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t "$PREP" "[*] a" -- a.txt 2>&1); rc=$?
expect_exit "RED: the author alone → refused, as git would" 1 "$rc"
expect_says "RED: …naming the committer" "$out" "git does not know the committer"

# Where the assistant commits, the same refusal: nothing committed, nothing left.
no_author ident_granted
git config user.name t; git config user.email t@t
mkdir .claude; printf '{"git-guard":{"assistant":["commit"]}}\n' > .claude/vdm-plugins.json
git add .claude; git commit -qm grant -- .claude
git config --unset user.name; git config --unset user.email
base=$(git rev-parse HEAD)
out=$("$PREP" "[*] a" -- a.txt 2>&1); rc=$?
expect_exit "RED: with the grant → refused" 1 "$rc"
expect_says "RED: …before the commit is tried" "$out" "git does not know the author"
expect_not_says "RED: …not as a check or a hook that refused" "$out" "a check or a hook refused"
expect_eq "…and HEAD has not moved" "$base" "$(git rev-parse HEAD)"

# ---------------------------------------------------------------------------
printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
