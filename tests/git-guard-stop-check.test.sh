#!/bin/bash
# git-guard-stop-check.test.sh — the answer that hands off a commit line is
# checked against the line waiting in this session and repository.
#
# Field case (a project, 2026-11-17): the prep refused twice, the assistant's
# grep cut the refusal away, and it handed the owner the newest script of the
# shared sh/ directory — another project's commit. The owner: «git guard … должен
# такое брать на себя полностью» (docs/tasks/git-guard-line-handoff).
#
# No `git commit` anywhere: most fixtures have an unborn HEAD, and the one line that
# "ran" gets its commit from commit-tree — no hook, no guard, nothing outside $TMP.
#
# Run: bash tests/git-guard-stop-check.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm-git/scripts/git-guard-stop-check.sh
# @see plugins/vdm-git/bin/git-guard-prepare (--check-handoff)
# @see docs/tasks/git-guard-stop-relayed-line/workitem.md

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export VDX_HOST=one

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="${GIT_GUARD_STOP_CHECK:-$REPO_ROOT/plugins/vdm-git/scripts/git-guard-stop-check.sh}"
PREP="$REPO_ROOT/plugins/vdm-git/bin/git-guard-prepare"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says()     { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3 — got: ${2:0:200}" ;; esac; }
not_says() { case "$2" in *"$3"*) bad "$1" "output mentioned: $3" ;; *) ok "$1" ;; esac; }
silent()   { if [ -z "$2" ]; then ok "$1"; else bad "$1" "expected no output, got: ${2:0:200}…"; fi; }

command -v jq >/dev/null 2>&1 || { echo "jq is needed for this suite"; exit 1; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t gitguardstop)
trap 'rm -rf "$TMP"' EXIT
TMP="$(cd "$TMP" && pwd -P)"
export TMPDIR="$TMP/tmp" HOME="$TMP/home"
export GIT_GUARD_STATE_DIR="$TMP/state" GIT_GUARD_SHORT_DIR="$TMP/state/sh" GIT_GUARD_SYNC_CHECK=off
mkdir -p "$TMPDIR" "$HOME"

repo() { git -C "$1" init -q 2>/dev/null || { mkdir -p "$1" && git -C "$1" init -q; }; }
# prep <repo> <session> <subject> <file> — stage the file, prepare; stdout as printed.
prep() {
  printf 'x\n' > "$1/$4"; git -C "$1" add -- "$4"
  ( cd "$1" && CLAUDE_CODE_SESSION_ID="$2" bash "$PREP" "$3" -- "$4" 2>/dev/null )
}
# stop <repo> <session> <answer> [active] — the hook's additionalContext, or nothing.
stop() {
  jq -n --arg c "$1" --arg s "$2" --arg m "$3" --argjson a "${4:-false}" \
    '{session_id: $s, cwd: $c, stop_hook_active: $a, last_assistant_message: $m}' \
    | bash "$HOOK" 2>/dev/null | jq -r '.hookSpecificOutput.additionalContext // empty' 2>/dev/null
}

echo "== the waiting line itself passes =="
A="$TMP/alpha"; mkdir -p "$A"; repo "$A"
out=$(prep "$A" s1 "[*] alpha" a.txt)
line=$(printf '%s\n' "$out" | head -1)
call=$(printf '%s\n' "$out" | sed -n 's/^# short call: //p')
[ -n "$line" ] && [ -n "$call" ] && ok "the canary: the prep printed a line and its short call" \
  || bad "the canary: the prep printed a line and its short call" "[$out]"
silent "an answer with no commit line → silent" "$(stop "$A" s1 'Done. Tests pass.')"
silent "the full line of the waiting prep → silent" "$(stop "$A" s1 "Run this: \`$line\`")"
silent "its short call → silent" "$(stop "$A" s1 "Still waiting: \`$call\`")"
tilde_call="sh ~${call#sh "$HOME"}"
silent "its short call spelled with ~ → silent" "$(stop "$A" s1 "Still waiting: \`$tilde_call\`")"

echo "== another project's line is named back, with the right one =="
B="$TMP/beta"; mkdir -p "$B"; repo "$B"
other=$(prep "$B" s9 "[*] beta" b.txt | sed -n 's/^# short call: //p')
[ -n "$other" ] && [ "$other" != "$call" ] && ok "the canary: another repository has its own short call" \
  || bad "the canary: another repository has its own short call" "[$other] vs [$call]"
out=$(stop "$A" s1 "Run: \`$other\`")
says "RED: another project's short call → named back" "$out" "not the one waiting"
says "…with the line that waits here" "$out" "[*] alpha"
says "…and its short call" "$out" "$call"
out=$(stop "$A" s1 "Run: \`${tilde_call%.sh}x.sh\` and \`$other\`")
says "RED: a foreign call among others is still found" "$out" "not the one waiting"

echo "== another session's line in the same repository =="
out=$(stop "$A" s2 "Run: \`$call\`")
says "RED: session s1's line handed off from session s2 → named back" "$out" "no line of this session waits"

echo "== a prep that refused: nothing waits, any line is named back =="
C="$TMP/gamma"; mkdir -p "$C"; repo "$C"
long=$(printf '[*] %0130d' 0)
refused=$(prep "$C" s3 "$long" c.txt)
[ -z "$refused" ] && ok "the canary: the over-long subject is refused and prints no line" \
  || bad "the canary: the over-long subject is refused and prints no line" "[$refused]"
out=$(stop "$C" s3 "Commit with: \`$other\`")
says "RED: nothing waits here and the answer hands off a line → named back" "$out" "no line of this session waits"
says "…saying the prep may have refused" "$out" "refused"
says "…and to read its whole output" "$out" "unfiltered"

echo "== a line passed on for another session =="
# Four letters of two HQs and the machines agent (2026-12-02 … 12-22): working
# sessions without the commit grant send their line to an HQ, the HQ checks it and
# gives it to the owner — and the hook called every such line a wrong one.
full_of() { prep "$@" | head -1; }
both() { printf '%s\n' "$1" > "$TMP/two"; HANDED_LINE=$(sed -n 1p "$TMP/two"); HANDED_CALL=$(sed -n 's/^# short call: //p' "$TMP/two"); }
seed() { # a first commit, so that a later one can be found on top of it
  local t; t=$(git -C "$1" write-tree)
  git -C "$1" update-ref HEAD "$(printf 'seed\n' | git -C "$1" -c user.name=t -c user.email=t@example.com commit-tree "$t")"
}
land() { # <repo> <message> — what the line would have committed
  local t; t=$(git -C "$1" write-tree)
  git -C "$1" update-ref HEAD "$(printf '%s\n' "$2" | git -C "$1" -c user.name=t -c user.email=t@example.com commit-tree "$t" -p HEAD)"
}
H="$TMP/hub"; mkdir -p "$H"; repo "$H"                      # the HQ: nothing waits here
D="$TMP/delta-shop"; mkdir -p "$D"; repo "$D"; seed "$D"
both "$(prep "$D" w1 "[*] delta" d.txt)"
dline=$HANDED_LINE dcall=$HANDED_CALL
[ -n "$dline" ] && [ -n "$dcall" ] && ok "the canary: the working session has a line and a call" || bad "the canary: the working session has a line and a call"
silent "RED: a live call, its repository named → silent" "$(stop "$H" h1 "delta-shop, run it: \`$dcall\`")"
silent "RED: …its full line → silent" "$(stop "$H" h1 "Commit in Delta-Shop.

\`\`\`
$dline
\`\`\`")"
silent "RED: …named by its path → silent" "$(stop "$H" h1 "In $D: \`$dcall\`")"
silent "RED: …the call behind a cd into its tree → silent" "$(stop "$H" h1 "\`cd '$D' && $dcall\`")"
silent "RED: this session's own line waits, the answer names both → silent" "$(stop "$A" s1 "Mine: \`$call\`. And delta-shop: \`$dcall\`")"
silent "RED: …the other one alone → silent" "$(stop "$A" s1 "delta-shop: \`$dcall\`")"

out=$(stop "$H" h1 "Ready, run it: \`$dcall\`")
says "a live call, no repository named → named back (the case of 17.11)" "$out" "no line of this session waits"
says "RED: …saying it is alive" "$out" "alive"
says "RED: …where it was prepared" "$out" "$D"
says "RED: …and what is missing: the name" "$out" "name its repository (delta-shop)"
says "…and still that the prep may have refused" "$out" "refused"
out=$(stop "$H" h1 "Ready, run it: \`$dline\`")
says "RED: the full line's own paths do not name its tree for the user" "$out" "name its repository (delta-shop)"
out=$(stop "$A" s1 "Run: \`$dcall\`")
says "RED: with a line of its own waiting, the same fact" "$out" "name its repository (delta-shop)"
says "…beside the line that waits" "$out" "$call"
says "a longer name is another repository → named back" "$(stop "$H" h1 "delta-shop-2: \`$dcall\`")" "alive"
out=$(stop "$A" s2 "alpha: \`$call\`")
says "RED: another session's line in this same tree: the tree's name tells nothing" "$out" "another session"
says "RED: …nor does its path" "$(stop "$A" s2 "In $A: \`$call\`")" "another session"
out=$(stop "$H" h1 "delta-shop: \`$dcall\`, and \`$other\`")
says "RED: of two, the unnamed one is named back" "$out" "name its repository (beta)"
not_says "…and the named one is not" "$out" "(delta-shop)"

echo "== …named by its project: a worktree, a clone =="
git -C "$D" worktree add -q "$TMP/wt-7" -b side 2>/dev/null
wcall=$(prep "$TMP/wt-7" w2 "[*] side" s.txt | sed -n 's/^# short call: //p')
[ -n "$wcall" ] && ok "the canary: the worktree has a call" || bad "the canary: the worktree has a call"
silent "RED: a worktree's line, its project named → silent" "$(stop "$H" h1 "delta-shop: \`$wcall\`")"
says "RED: …from the project's own main tree the project's name tells nothing" "$(stop "$D" w9 "delta-shop: \`$wcall\`")" "name its repository (wt-7)"
silent "RED: …the worktree's does → silent" "$(stop "$D" w9 "wt-7: \`$wcall\`")"
K="$TMP/copy-3"; mkdir -p "$K"; repo "$K"; git -C "$K" remote add origin git@example.com:team/kappa.git
kcall=$(prep "$K" w3 "[*] kappa" k.txt | sed -n 's/^# short call: //p')
silent "RED: a clone's line, named by its remote → silent" "$(stop "$H" h1 "kappa: \`$kcall\`")"

J="$TMP/other/hub"; mkdir -p "$J"; repo "$J"                # its directory is called as the HQ's
jcall=$(prep "$J" w8 "[*] hub two" j.txt | sed -n 's/^# short call: //p')
says "RED: a repository called as this one, by that name → named back, with its path" "$(stop "$H" h1 "hub: \`$jcall\`")" "name its repository ($J)"
silent "RED: …by its path → silent" "$(stop "$H" h1 "$J: \`$jcall\`")"
N="$TMP/other/state"; mkdir -p "$N"; repo "$N"              # its name is a word of every call's path
ncall=$(prep "$N" w8 "[*] state" n.txt | sed -n 's/^# short call: //p')
case "$ncall" in */state/*) ok "the canary: the call's path spells that name" ;; *) bad "the canary: the call's path spells that name" "$ncall" ;; esac
says "RED: the call's own path does not name a repository" "$(stop "$H" h1 "Run: \`$ncall\`")" "name its repository (state)"

echo "== …dead: what became of it =="
git -C "$TMP/delta-shop" rev-parse -q --verify HEAD >/dev/null && ok "the canary: delta-shop has a first commit" || bad "the canary: delta-shop has a first commit"
land "$D" "[*] delta"; sha=$(git -C "$D" rev-parse --short=7 HEAD)
for form in "$dcall" "$dline"; do
  out=$(stop "$H" h1 "delta-shop: \`$form\`")
  says "RED: it ran → named back though its repository is named" "$out" "already committed as $sha"
  says "RED: …with the place" "$out" "$D"
  says "RED: …a new one comes from its own session" "$out" "from the session that prepared it"
done
out=$(stop "$A" s1 "delta-shop: \`$dcall\`")
says "RED: …the same with a line of its own waiting" "$out" "already committed as $sha"
# The first commit of a repository, made by the full line: the short call's record
# is not there, only the history tells (docs/tasks/git-guard-verify-quadratic).
F="$TMP/first"; mkdir -p "$F"; repo "$F"
fcall=$(prep "$F" w4 "Initial commit" f.txt | sed -n 's/^# short call: //p')
git -C "$F" update-ref HEAD "$(printf 'Initial commit\n' | git -C "$F" -c user.name=t -c user.email=t@example.com commit-tree "$(git -C "$F" write-tree)")"
says "RED: the first commit of a repository ran → named back as committed" \
  "$(stop "$H" h1 "first: \`$fcall\`")" "already committed as $(git -C "$F" rev-parse --short=7 HEAD)"
E="$TMP/epsilon"; mkdir -p "$E"; repo "$E"
both "$(prep "$E" w4 "[*] epsilon" e.txt)"; ecall=$HANDED_CALL eline=$HANDED_LINE
( cd "$E" && CLAUDE_CODE_SESSION_ID=w4 bash "$PREP" --withdraw 'wrong branch' >/dev/null 2>&1 )
for form in "$ecall" "$eline"; do
  out=$(stop "$H" h1 "epsilon: \`$form\`")
  says "RED: withdrawn → named back with the reason" "$out" "wrong branch"
  says "RED: …and whose it was" "$out" "epsilon"
done
Z="$TMP/zeta"; mkdir -p "$Z"; repo "$Z"
zcall=$(prep "$Z" w5 "[*] zeta" z.txt | sed -n 's/^# short call: //p')
rm -f "$GIT_GUARD_STATE_DIR"/w5/*.txt
says "RED: its message file deleted → named back" "$(stop "$H" h1 "zeta: \`$zcall\`")" "message file"
Q="$TMP/theta"; mkdir -p "$Q"; repo "$Q"; seed "$Q"
qcall=$(prep "$Q" w6 "[*] theta" q.txt | sed -n 's/^# short call: //p')
git -C "$Q" symbolic-ref HEAD refs/heads/elsewhere
says "RED: its repository now on another branch → named back" "$(stop "$H" h1 "theta: \`$qcall\`")" "another branch"
Y="$TMP/iota"; mkdir -p "$Y"; repo "$Y"
ycall=$(prep "$Y" w7 "[*] iota" y.txt | sed -n 's/^# short call: //p')
sleep 60 & sp=$!
for f in "$GIT_GUARD_STATE_DIR"/w7/*.txt; do printf '%s\n' "$sp" > "${f%.txt}.running"; done
says "RED: its session is committing it right now → named back" "$(stop "$H" h1 "iota: \`$ycall\`")" "right now"
kill "$sp" 2>/dev/null; wait "$sp" 2>/dev/null

echo "== …prepared on another machine =="
far="$HOME/.local/state/vdm-git/sh/1797000000-77"
silent "RED: the call names another machine → silent" "$(stop "$H" h1 "Run: \`sh $far.run-on-two.sh\`")"
silent "RED: …with a line of its own waiting → silent" "$(stop "$A" s1 "Run: \`sh $far.run-on-two.sh\`")"
says "the call names this machine and is not here → named back" "$(stop "$H" h1 "Run: \`sh $far.run-on-one.sh\`")" "no record"
fline=$(printf '%s' "$eline" | sed -e "s/machine one/machine two/g" -e "s/$(printf '%s' "$ecall" | sed -E 's/.*\/([0-9-]+)\..*/\1/')/1797000000-78/g")
silent "RED: a full line that names another machine → silent" "$(stop "$H" h1 "Run: \`$fline\`")"
silent "RED: a call inside ssh → silent" "$(stop "$H" h1 "Run: \`ssh two 'sh $far.sh'\`")"
silent "RED: …with options, a user → silent" "$(stop "$H" h1 "Run: \`ssh -t -o BatchMode=yes me@two.example.com sh $far.sh\`")"
says "ssh to this very machine → named back" "$(stop "$H" h1 "Run: \`ssh one 'sh $far.sh'\`")" "no record"
says "RED: …behind its options too" "$(stop "$H" h1 "Run: \`ssh -t -p 22 one 'sh $far.sh'\`")" "no record"
says "ssh named without a machine → named back" "$(stop "$H" h1 "Over ssh \`sh $far.sh\`")" "no record"
out=$(stop "$H" h1 "Run: \`sh $far.sh\`")
says "no file here and no machine named → named back" "$out" "no record"
says "RED: …and says to name the machine" "$out" "name that machine"
says "RED: with no vdx name, the scripts here still tell this machine's" \
  "$(unset VDX_HOST; stop "$H" h1 "Run: \`sh $far.run-on-one.sh\`")" "no record"

out=$(stop "$H" h1 "\`$ecall\` and \`sh $far.sh\`")
says "RED: two wrong ones: the fact of the first" "$out" "wrong branch"
says "RED: …and of the second" "$out" "no record"

echo "== the other session's record is only read =="
snap() { ( cd "$GIT_GUARD_STATE_DIR" && find . -type f -exec cksum {} + | sort ); }
before=$(snap); stop "$H" h1 "\`$dcall\` \`$ecall\` \`$zcall\` \`$qcall\` \`$kcall\` \`$other\`" >/dev/null
[ "$before" = "$(snap)" ] && ok "nothing in the state directory changed" || bad "nothing in the state directory changed"

echo "== where it stays silent =="
silent "its own continuation (stop_hook_active) → silent" "$(stop "$A" s1 "Run: \`$other\`" true)"
silent "outside a repository → silent" "$(stop "$TMP/home" s1 "Run: \`$other\`")"
mkdir -p "$A/.claude"; printf '{"git-guard":{"enabled":false}}\n' > "$A/.claude/vdm-plugins.json"
silent "git-guard switched off in the project → silent" "$(stop "$A" s1 "Run: \`$other\`")"
rm -f "$A/.claude/vdm-plugins.json"
not_says "a number that only looks like a token in prose → no complaint" \
  "$(stop "$A" s1 'Measured 1795122329-3720 ms on the second run.')" "not the one waiting"

echo
echo "git-guard-stop-check: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
