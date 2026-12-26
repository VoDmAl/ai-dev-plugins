#!/bin/bash
# owner-facts.test.sh — standing facts about the owner (SessionStart hook).
#
# The promise (owner's decision 2026-11-04, crystal hq-lessons-core, DL #1): a
# fact about the person these sessions work for — how to reach them, how they
# read a figure — kept in one short file beside the rules layer, reaches EVERY
# session on the machine, whatever the project. Before it such facts lived in
# three projects' memory, and every other session wrote to the owner without them.
#
# The assertions are that promise, plus the ways such a file fails quietly: a
# file that exists but does not load, and a file that grows until it is cut.
#
# No commit anywhere: the fixtures are plain files under an isolated HOME. The
# facts in the fixtures are made up — the real file lives on the machine only
# (Critical Rule 7).
#
# Run: bash tests/owner-facts.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm/scripts/owner-facts.sh

set -u

# Scrub git's per-invocation environment (see gates-harness-isolation.test.sh):
# run from inside a pre-commit gate, a harness inherits the commit's index.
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

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Overridable so the suite can be pointed at a copy and watched go red.
HOOK="${OWNER_FACTS_HOOK:-$REPO_ROOT/plugins/vdm/scripts/owner-facts.sh}"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says()     { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3" ;; esac; }
says_not() { [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there; assert silence instead"; return; }; case "$2" in *"$3"*) bad "$1" "output should not mention: $3" ;; *) ok "$1" ;; esac; }
eq()       { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$3], got [$2]"; fi; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t ownerfacts)
trap 'chmod -R u+rw "$TMP" 2>/dev/null; rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME/.claude/vdm" "$TMP/project-a" "$TMP/project-b/sub" "$TMP/not-a-repo"
git -C "$TMP/project-a" init -q . ; git -C "$TMP/project-b" init -q .
FACTS="$HOME/.claude/vdm/owner.md"
run() { ( cd "$1" && printf '{"session_id":"t","source":"startup"}' | bash "$HOOK" ); }

echo "== no file, no output =="
out="$(run "$TMP/project-a")"; rc=$?
eq "no facts file ⇒ exit 0" "$rc" "0"
eq "…and nothing at all" "$out" ""
printf '  \n\n\t\n' > "$FACTS"
eq "a blank file ⇒ nothing" "$(run "$TMP/project-a")" ""
printf '# About the owner\n\n<!-- one line per fact -->\n\n' > "$FACTS"
eq "a file with a title and a comment only ⇒ nothing" "$(run "$TMP/project-a")" ""

echo "== written once, seen in every session =="
printf '# About the owner\n\n<!-- one line per fact; what goes in: /vdm:learn -->\n\n- Reads dates as YYYY-MM-DD: write them so to them.\n- Prefers a letter to a chat message for anything with a deadline.\n' > "$FACTS"
for d in "$TMP/project-a" "$TMP/project-b/sub" "$TMP/not-a-repo" "$HOME"; do
  out="$(run "$d")"
  says "RED: the fact reaches a session in $(basename "$d")" "$out" "Reads dates as YYYY-MM-DD"
done
out="$(run "$TMP/project-a")"
says "…every fact, not the first only" "$out" "Prefers a letter to a chat message"
says "the header names where the facts live" "$out" "$FACTS"
says "RED: …and by what a wrong one is corrected" "$out" "correct it there, by /vdm:learn → Facts about the owner, not by an edit"
says_not "the title does not ride" "$out" "# About the owner"
says_not "…nor the comment" "$out" "one line per fact;"
eq "the hook exits 0 — it never blocks" "$(run "$TMP/project-a" >/dev/null; echo $?)" "0"
eq "RED: one output: a single header line" "$(printf '%s\n' "$out" | grep -c '^\[vdm\] About the owner')" "1"

echo "== a file that fails must say so =="
chmod 000 "$FACTS"
out="$(run "$TMP/project-a")"; rc=$?
if [ -r "$FACTS" ]; then
  ok "unreadable file — skipped: running as a user who can read anything"
else
  eq "an unreadable facts file ⇒ still exit 0" "$rc" "0"
  says "…and it says the facts did NOT load" "$out" "NOT loaded"
fi
chmod 644 "$FACTS"

echo "== a file past its budget is cut by whole lines, and says so =="
{
  printf '# About the owner\n\n'
  i=1; while [ $i -le 40 ]; do printf -- '- Факт номер %02d о владельце, длинная строка, кириллица, чтобы выйти за бюджет.\n' "$i"; i=$((i+1)); done
} > "$FACTS"
RAW="$TMP/out.bin"; run "$TMP/project-a" > "$RAW"; out="$(cat "$RAW")"
bytes="$(LC_ALL=C wc -c < "$RAW" | tr -d ' ')"
[ "$bytes" -le 2000 ] && ok "RED: the output stays within its budget ($bytes ≤ 2000 bytes)" \
  || bad "RED: the output stays within its budget" "$bytes bytes"
says "the first fact arrives whole" "$out" "Факт номер 01 о владельце, длинная строка, кириллица, чтобы выйти за бюджет."
says "RED: what did not fit is counted" "$out" "line(s) of the facts file did not fit"
says "…and where to read it" "$out" "$FACTS"
if python3 -c 'import sys; open(sys.argv[1], "rb").read().decode("utf-8")' "$RAW" 2>/dev/null; then
  ok "the output is valid UTF-8 — no letter split"
else
  bad "the output is valid UTF-8 — no letter split" "the hook output does not decode as UTF-8"
fi
last="$(grep -- '^- Факт номер' "$RAW" | tail -1)"
case "$last" in
  "- Факт номер "*"чтобы выйти за бюджет.") ok "…and the last fact that rides is whole" ;;
  *) bad "…and the last fact that rides is whole" "got: $last" ;;
esac

echo "== --measure, for /vdm:learn before it adds a fact =="
printf -- '- One short fact.\n' > "$FACTS"
out="$(bash "$HOOK" --measure 2>&1)"; rc=$?
eq "RED: a file that fits ⇒ exit 0" "$rc" "0"
says "…and says how much it carries" "$out" "of 2000 bytes"
run "$TMP/project-a" > "$RAW"
says "RED: …the same count a session receives" "$out" "carries $(LC_ALL=C wc -c < "$RAW" | tr -d ' ') of"
{
  i=1; while [ $i -le 40 ]; do printf -- '- Факт номер %02d о владельце, длинная строка, кириллица, чтобы выйти за бюджет.\n' "$i"; i=$((i+1)); done
} > "$FACTS"
out="$(bash "$HOOK" --measure 2>&1)"; rc=$?
eq "a file that does not fit ⇒ exit 1" "$rc" "1"
says "…and names what did not fit" "$out" "did not fit"
CAND="$TMP/candidate.md"
printf -- '- Candidate fact.\n- Another.\n' > "$CAND"
out="$(bash "$HOOK" --measure "$CAND")"; rc=$?
says "RED: --measure FILE measures a candidate, not the live file" "$out" "2 line(s)"
eq "…and exits 0 when it fits" "$rc" "0"
for m in --measure --facts; do
  bash "$HOOK" $m "$TMP/no-such.md" >/dev/null 2>&1; eq "RED: $m of a candidate that is not there ⇒ exit 2" "$?" "2"
  bash "$HOOK" $m "$TMP/project-a" >/dev/null 2>&1; eq "RED: …of a directory ⇒ exit 2" "$?" "2"
done
printf '# T\n\n<!-- note -->\n- One.\n- Two.\n' > "$TMP/facts.md"
eq "RED: --facts prints the lines that ride, and nothing else" "$(bash "$HOOK" --facts "$TMP/facts.md")" "$(printf -- '- One.\n- Two.')"
eq "RED: …past the budget too" "$(bash "$HOOK" --facts "$FACTS" | wc -l | tr -d ' ')" "40"
out="$(printf '{"session_id":"t"}' | bash "$HOOK" "$CAND")"
says_not "RED: a hook run ignores a stray argument: the live file rides" "$out" "Candidate fact"

echo "== wiring =="
hj="$REPO_ROOT/plugins/vdm/hooks/hooks.json"
says "RED: registered as a SessionStart hook" \
  "$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(" ".join(h["command"] for g in d["hooks"]["SessionStart"] for h in g["hooks"]))' "$hj")" \
  "scripts/owner-facts.sh"
[ -x "$REPO_ROOT/plugins/vdm/scripts/owner-facts.sh" ] && ok "the hook is executable" || bad "the hook is not executable"
says "RED: the learn skill names the address" "$(cat "$REPO_ROOT/plugins/vdm/skills/learn/SKILL.md")" "~/.claude/vdm/owner.md"

printf '\nowner-facts: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
