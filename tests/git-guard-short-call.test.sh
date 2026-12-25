#!/bin/bash
# git-guard-short-call.test.sh — what a short call says about itself is true,
# however its run ended.
#
# Field case (a project's HQ session, 2026-11-27): the owner ran a short call and
# got "this line is void — already committed as <sha>", and there was no commit:
# the sha was the HEAD the line had been prepared on. `sh` cut short by a signal
# ran the exit trap with $? = 0, and the trap took that for a commit. And a line
# that did commit, in a session that prepared nothing more, was written off thirty
# days later as "expired: unused".
#
# A signal goes to the `sh` of the call alone, by its pid, while a git hook of the
# fixture holds the commit; or to its whole process group, as a closed terminal
# sends it. The call runs in a process group of its own, and the case ends when
# that group is empty: nothing started here outlives the suite.
#
# Run: bash tests/git-guard-short-call.test.sh          (exit 0 = all pass)
#      bash tests/git-guard-short-call.test.sh <part>…   one part, or several
# The parts share nothing — each has its own temporary directory — so with no
# argument they run at the same time.
#
# @see plugins/vdm-git/bin/git-guard-prepare — "The short call"
# @see docs/tasks/git-guard-short-call-tombstone/workitem.md — DL #3, #4

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_GUARD_SYNC_CHECK=off
unset GIT_GUARD_SHORT_DIR GIT_GUARD_EXPIRE_DAYS XDG_STATE_HOME VDX_HOST 2>/dev/null || true

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN="${GIT_GUARD_PLUGIN:-$REPO_ROOT/plugins/vdm-git}"
PREP="$PLUGIN/bin/git-guard-prepare"
REMINDER="$PLUGIN/scripts/git-guard-reminder.sh"

PARTS="cut made others expired"
if [ $# -eq 0 ]; then
  OUT=$(mktemp -d 2>/dev/null || mktemp -d -t shortcallout); trap 'rm -rf "$OUT"' EXIT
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
  printf '\ngit-guard-short-call: %d passed, %d failed\n' "$PASS" "$FAIL"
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

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t shortcall)
trap 'rm -rf "$TMP"' EXIT
TMP="$(cd "$TMP" && pwd -P)"
export HOME="$TMP/home" TMPDIR="$TMP/tmp"; mkdir -p "$HOME" "$TMPDIR"

# fresh <name> — a repository on `main` with one commit; D, BASE.
fresh() {
  D="$TMP/$1"; mkdir -p "$D"
  export GIT_GUARD_STATE_DIR="$TMP/state-$1" HELD="$TMP/held-$1" GO="$TMP/go-$1"
  cd "$D" || exit 1
  git init -q .; git symbolic-ref HEAD refs/heads/main
  git config user.email t@t; git config user.name t
  printf 'old\n' > a.txt; git add .; git commit -qm base
  BASE=$(git rev-parse HEAD)
}
as() { local s="$1"; shift; CLAUDE_CODE_SESSION_ID="$s" "$PREP" "$@"; }
# prepare <session> <message> — a change of a.txt, staged and prepared; LINE, CALL, STEM.
prepare() {
  local out
  printf '%s\n' "$2" > a.txt; git add a.txt
  out=$(as "$1" "$2" -- a.txt 2>/dev/null)
  LINE=${out%%$'\n'*}; CALL=$(printf '%s\n' "$out" | sed -n 's/^# short call: sh //p')
  STEM=$(ls "$GIT_GUARD_STATE_DIR/$1/"*.meta); STEM=${STEM%.meta}
}
# held_hook <name> <exit code> [<command>] — a git hook that says it runs, waits for
# the signal to be sent, and ends as told.
held_hook() {
  mkdir -p .git/hooks
  printf '#!/bin/sh\n: > "%s"\nn=0; while [ ! -e "%s" ] && [ "$n" -lt 400 ]; do sleep 0.05; n=$((n+1)); done\n%s\nexit %s\n' \
    "$HELD" "$GO" "${3:-:}" "$2" > ".git/hooks/$1"; chmod +x ".git/hooks/$1"
}
# cut_short <signal> <one|group> — runs CALL and sends the signal while the hook
# holds; prints "exit <code>" and the call's output once nothing of it is left.
cut_short() {
  rm -f "$HELD" "$GO"
  python3 - "$1" "$2" "$CALL" "$HELD" "$GO" <<'EOF'
import os, signal, subprocess, sys, time
sig, whom, call, held, go = sys.argv[1:]
sig = getattr(signal, "SIG" + sig)
def defaults():   # a suite started in the background has SIGINT ignored
    for s in (signal.SIGINT, signal.SIGPIPE, signal.SIGHUP, signal.SIGTERM):
        signal.signal(s, signal.SIG_DFL)
out = open(held + ".out", "w+b")
p = subprocess.Popen(["sh", call], stdout=out, stderr=subprocess.STDOUT, preexec_fn=defaults, start_new_session=True)
end = time.time() + 20
while not os.path.exists(held) and p.poll() is None and time.time() < end:
    time.sleep(0.02)
if whom == "group":
    os.killpg(p.pid, sig)
else:
    os.kill(p.pid, sig)
time.sleep(0.3)
open(go, "w").close()
rc = p.wait(timeout=30)
while time.time() < end:
    try:
        os.killpg(p.pid, 0)
    except (ProcessLookupError, PermissionError):
        break
    time.sleep(0.05)
out.seek(0)
print("exit", rc)
print(out.read().decode("utf-8", "replace"))
EOF
}
intact() { if grep -q 'git commit -F' "$CALL" 2>/dev/null; then ok "$1"; else bad "$1" "$(head -c 300 "$CALL" 2>/dev/null)"; fi; }

part_cut() {
echo "== a call cut short with nothing committed =="
for s in HUP INT TERM PIPE; do
  fresh "cut-$s"; prepare me "[*] mine"; held_hook pre-commit 1
  out=$(cut_short "$s" one)
  eq "canary ($s): nothing was committed" "$(git rev-parse HEAD)" "$BASE"
  says_not "RED ($s): the script does not say it was committed" "$(cat "$CALL" 2>/dev/null)x" "void — already committed as ${BASE:0:7}"
  intact "RED ($s): …it stays, still holding the commit"
  says_not "RED ($s): the call does not end as if it had worked" "$out" "exit 0"
  says "RED ($s): …and says nothing was committed" "$out" "interrupted, nothing committed"
  [ ! -e "$STEM.ran" ] && ok "RED ($s): …no commit is written into the record" || bad "RED ($s): …no commit is written into the record" "$(cat "$STEM.ran")"
  eq "($s) --pending names the same call" "$(as me --pending 2>/dev/null | head -n 1)" "sh $CALL"
  rm -f .git/hooks/pre-commit
  sh "$CALL" >/dev/null 2>&1
  eq "RED ($s): run again, it commits" "$(git log -1 --format=%s)" "[*] mine"
  # git-commit-privilege, Sidetrack #2: its record stays on disk until the session's next prep.
  out=$(as me --pending 2>/dev/null); eq "($s) …and --pending no longer calls it waiting" "$?|$out" "1|"
  out=$(as neighbour --pending 2>/dev/null); eq "($s) …nor does another session's" "$?|$out" "1|"
done
fresh cut-group; prepare me "[*] mine"; held_hook pre-commit 0
out=$(cut_short HUP group)
eq "canary: a terminal closed under it — nothing was committed" "$(git rev-parse HEAD)" "$BASE"
intact "a terminal closed under it: the script stays"
[ ! -e "$STEM.ran" ] && ok "…and nothing is recorded" || bad "…and nothing is recorded" "$(cat "$STEM.ran")"
}

part_made() {
echo "== the commit is made, and the call cut short all the same =="
for h in pre-commit post-commit; do for s in HUP INT TERM PIPE; do
  fresh "made-$h-$s"; prepare me "[*] mine"; held_hook "$h" 0
  out=$(cut_short "$s" one); sha=$(git rev-parse HEAD)
  eq "canary ($h, $s): the commit is there" "$(git log -1 --format=%s)" "[*] mine"
  says "RED ($h, $s): the script names it, not the HEAD before it" "$(cat "$CALL")" "already committed as ${sha:0:7}"
  eq "RED ($h, $s): …and so does the record" "$(cat "$STEM.ran" 2>/dev/null)" "$sha"
  says "RED ($h, $s): the call says the commit was made" "$out" "the commit was made: ${sha:0:7}"
  says_not "($h, $s) …and does not end as if nothing had happened" "$out" "exit 0"
done; done
}

part_others() {
echo "== someone else moved HEAD =="
# A neighbour's commit between the prep and the run is no commit of this call.
fresh moved-before; prepare me "[*] mine"
other() { git commit-tree -p HEAD -m "theirs" 'HEAD^{tree}'; }
git update-ref refs/heads/main "$(other)"; at=$(git rev-parse HEAD); held_hook pre-commit 1
out=$(cut_short TERM one)
eq "canary: HEAD is the neighbour's commit" "$(git rev-parse HEAD)" "$at"
intact "RED: a neighbour's commit made before the run is not taken for the call's"
says "RED: …nothing committed" "$out" "interrupted, nothing committed"
fresh moved-while; prepare me "[*] mine"
held_hook pre-commit 1 'git update-ref refs/heads/main "$(git commit-tree -p HEAD -m theirs "HEAD^{tree}")"'
out=$(cut_short TERM one)
eq "canary: a neighbour committed during the run" "$(git log -1 --format=%s)" "theirs"
intact "RED: a neighbour's commit made during the run is not taken for the call's"
says "RED: …and it says to look first" "$out" "HEAD moved to $(git rev-parse --short=7 HEAD) meanwhile"

echo "== a stub is no waiting call =="
fresh stub; prepare me "[*] mine"
# What a version before this one left behind an interrupted call.
printf '#!/bin/sh\necho '"'"'git-guard: this line is void — already committed as %s; ask for a new one'"'"' >&2\nexit 1\n' "${BASE:0:7}" > "$CALL"
out=$(as me --pending 2>/dev/null); rc=$?
eq "RED: --pending: the line waits and has no short call (exit 3)" "$rc" "3"
says_not "RED: …the stub is not printed as one" "$out" "sh $CALL"
out=$(printf '{"session_id":"me"}' | bash "$REMINDER" 2>/dev/null)
says "RED: the reminder repeats the full line instead" "$out" "It has no short call"
says_not "RED: …and does not name the stub" "$out" "$CALL"
out=$(as me "[*] next" -- a.txt 2>&1)
says_not "RED: a prep refused over that line does not name it either" "$out" "$CALL"

echo "== the assistant's own commit, its call cut short after it was made =="
fresh grant; mkdir -p .claude; printf '{"git-guard":{"assistant":["commit"]}}\n' > .claude/vdm-plugins.json
git add .claude; git commit -qm grant; mkdir -p .git/hooks
cat > .git/hooks/post-commit <<'EOF'
#!/bin/sh
# Up from the hook to the `sh <call>` that runs the line, and TERM to that pid alone.
# Only a call of this fixture's: under a pre-commit the ancestors go on up to the
# short call of the real commit, and the first form of this hook cut that one.
p=$PPID
while [ "$p" -gt 1 ]; do
  case "$(ps -o command= -p "$p")" in "sh $GIT_GUARD_STATE_DIR/sh/"*) top=$p ;; esac
  p=$(ps -o ppid= -p "$p" | tr -d ' ')
done
[ -n "${top:-}" ] && kill -TERM "$top"
EOF
chmod +x .git/hooks/post-commit
printf 'x\n' > a.txt; git add a.txt
out=$(as me "[*] granted" -- a.txt 2>&1); rc=$?; sha=$(git rev-parse --short=7 HEAD)
eq "canary: the commit is there" "$(git log -1 --format=%s)" "[*] granted"
says "canary: the call was cut short" "$out" "the commit was made: $sha"
says "RED: the prep reports the commit" "$out" "committed $sha [*] granted"
says_not "RED: …not that nothing was committed" "$out" "nothing committed"
eq "RED: …and ends well" "$rc" "0"
}

part_expired() {
echo "== thirty days on: a line that ran is not 'unused' =="
# old <session> — its files forty days old; clean — another session's prep.
old() { python3 -c 'import os,sys,time
t = time.time() - 40 * 86400
for f in sys.argv[1:]: os.utime(f, (t, t))' "$GIT_GUARD_STATE_DIR/$1/"*; }
clean() { ( R="$TMP/clean-$RANDOM"; mkdir -p "$R"; cd "$R" && git init -q . && printf 'x\n' > x && git add x && as other "[*] other" >/dev/null 2>&1 ); }
for how in short full; do
  fresh "old-$how"; prepare gone "[*] mine"
  if [ "$how" = short ]; then sh "$CALL" >/dev/null 2>&1; else sh -c "$LINE" >/dev/null 2>&1; fi
  sha=$(git rev-parse --short=7 HEAD); printf 'later\n' > a.txt; git commit -qam later
  old gone; clean
  says "RED: run by its $how form, its record says so" "$(cat "$STEM.gone" 2>/dev/null)" "already committed as $sha"
  says "RED: …and its short call too" "$(sh "$CALL" 2>&1)" "already committed as $sha"
done
fresh old-many; prepare gone "[*] mine"; sh -c "$LINE" >/dev/null 2>&1; sha=$(git rev-parse --short=7 HEAD)
{ for i in $(seq 1 230); do printf 'commit refs/heads/main\ncommitter t <t@t> %s +0000\ndata 5\nlater\n' "$((1900000000 + i))"
    [ "$i" -gt 1 ] || printf 'from refs/heads/main^0\n'; printf 'M 100644 inline a.txt\ndata 4\n%03d\n\n' "$i"; done; } | git fast-import --quiet
git reset -q --hard; eq "canary: 230 commits on top" "$(git rev-list --count "$sha..HEAD")" "230"
old gone; clean
says "RED: …however many commits came after it" "$(cat "$STEM.gone" 2>/dev/null)" "already committed as $sha"
fresh old-gone; prepare gone "[*] mine"; sh "$CALL" >/dev/null 2>&1; sha=$(git rev-parse --short=7 HEAD)
cd "$TMP" && rm -rf "$TMP/old-gone"; old gone; clean
says "RED: the repository gone, what the call recorded still tells" "$(cat "$STEM.gone" 2>/dev/null)" "already committed as $sha"
fresh old-unknown; prepare gone "[*] mine"; cd "$TMP" && rm -rf "$TMP/old-unknown"; old gone; clean
says "nothing to ask: it expired" "$(cat "$STEM.gone" 2>/dev/null)" "expired"
says "RED: …and whether it ran is not claimed" "$(cat "$STEM.gone" 2>/dev/null)" "whether it was run cannot be told"
fresh old-dropped; prepare gone "[*] mine"; sh "$CALL" >/dev/null 2>&1; sha=$(git rev-parse --short HEAD); git reset -q --hard "$BASE"
old gone; clean
says "RED: run, and its commit left the branch: said so" "$(cat "$STEM.gone" 2>/dev/null)" "its commit $sha is not in main"
fresh old-taken; prepare gone "[*] mine"; git commit -qm "[*] someone else took it"
old gone; clean
says "RED: its change went out in another commit: said so" "$(cat "$STEM.gone" 2>/dev/null)" "someone else took it"
fresh old-unused; prepare gone "[*] mine"; old gone; clean
says "a line nobody ran is still 'unused'" "$(cat "$STEM.gone" 2>/dev/null)" "expired: unused for 30 days"
}

TOTAL=0
for part in "$@"; do
  PASS=0; FAIL=0
  "part_$part"
  printf 'part %s: %d passed, %d failed\n' "$part" "$PASS" "$FAIL"
  TOTAL=$((TOTAL + FAIL))
done
[ "$TOTAL" -eq 0 ]
