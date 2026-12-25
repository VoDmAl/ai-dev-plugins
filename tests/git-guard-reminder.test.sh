#!/bin/bash
# git-guard-reminder.test.sh — the commit reminder speaks for work, not notes.
#
# Field case (a project, 2026-10-20…22): the assistant's working record — a
# crystal in the branch of a merge request under review — took three of the
# branch's four commits, each with its own push: a pipeline run and an "added 1
# commit" for the reviewer every time, all three bound for main. The owner:
# «Почему так много коммитов и пушей?» What pushed was this reminder, which asks
# for a commit whenever the tree is dirty and a crystal edit makes it dirty. A
# note rides with the next work commit or the session's last (/vdm:wrap).
#
# A note: a file under a crystal root — the lib's own answer, configured or
# auto-scanned — or the assistant's memory in `.claude/memory/`. Not docs/llm/:
# a long-lived doc is part of the work it documents.
#
# No commit anywhere: in a repository without one every tracked file is a
# change, so the fixtures hold only the files a case is about, and the config
# stays out of `git status` through `.git/info/exclude`.
#
# Run: bash tests/git-guard-reminder.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm-git/scripts/git-guard-reminder.sh

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true

# Nor the machine's git config: a global excludesFile would hide files the
# fixture means to show, and git 2.54 runs a hook declared there on commands of
# its own (the case is in tests/gates.test.sh).
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REMINDER="${GIT_GUARD_REMINDER:-$REPO_ROOT/plugins/vdm-git/scripts/git-guard-reminder.sh}"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says()   { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3" ;; esac; }
silent() { if [ -z "$2" ]; then ok "$1"; else bad "$1" "expected no output, got: ${2:0:120}…"; fi; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t gitguardrem)
trap 'rm -rf "$TMP"' EXIT
TMP="$(cd "$TMP" && pwd -P)"
export TMPDIR="$TMP/tmp" HOME="$TMP/home"
mkdir -p "$TMPDIR" "$HOME"

# repo <dir> <mode> [crystal.paths json] — a fresh repository whose config
# git does not see.
repo() {
  mkdir -p "$1/.claude"
  git -C "$1" init -q
  if [ -n "${3:-}" ]; then
    printf '{"git-guard":{"mode":"%s"},"crystal":{"paths":%s}}\n' "$2" "$3" > "$1/.claude/vdm-plugins.json"
  else
    printf '{"git-guard":{"mode":"%s"}}\n' "$2" > "$1/.claude/vdm-plugins.json"
  fi
  printf '.claude/vdm-plugins.json\n' >> "$1/.git/info/exclude"
}
put() { mkdir -p "$(dirname "$1/$2")"; printf 'x\n' > "$1/$2"; git -C "$1" add -- "$2"; }
# A session of its own per call: `remind` runs inside $(…), so a counter kept
# in the shell would never move.
remind() { ( cd "$1" && printf '{"session_id":"s%s%s"}' "$RANDOM" "$RANDOM" | bash "$REMINDER" 2>/dev/null ); }

echo "== notes alone ask for no commit =="
R="$TMP/notes"; repo "$R" conditional
put "$R" docs/tasks/demo/workitem.md
put "$R" docs/tasks/demo/references/brief.md
put "$R" .claude/memory/lesson.md
silent "RED: a crystal and the assistant's memory changed ⇒ silent" "$(remind "$R")"
mkdir -p "$R/docs/tasks/fresh"; printf 'x\n' > "$R/docs/tasks/fresh/workitem.md"
silent "RED: …a crystal folder nobody has added yet too" "$(remind "$R")"
put "$R" "docs/tasks/demo/заметка.md"
silent "RED: …and a note named outside ASCII" "$(remind "$R")"
silent "RED: …asked from a subdirectory, where git still names paths from the top" "$(remind "$R/docs/tasks/demo")"

echo "== work beside them asks as before =="
put "$R" src/app.js
out="$(remind "$R")"
says "a source file among the notes ⇒ the reminder" "$out" "[git-guard]"
says "RED: …which says notes alone wait for work" "$out" "NOTES ALONE ARE NO COMMIT"
W="$TMP/llm"; repo "$W" conditional
put "$W" docs/tasks/demo/workitem.md
put "$W" docs/llm/topic.md
says "a docs/llm/ doc is work, not a note ⇒ the reminder" "$(remind "$W")" "[git-guard]"

echo "== the crystal roots are the lib's =="
C="$TMP/configured"; repo "$C" conditional '["work/items"]'
put "$C" work/items/demo/workitem.md
silent "RED: a configured root holds notes ⇒ silent" "$(remind "$C")"
put "$C" docs/tasks/other/workitem.md
says "…and a tasks/ outside the configured roots is not one ⇒ the reminder" "$(remind "$C")" "[git-guard]"

echo "== the default mode =="
S="$TMP/smart"; repo "$S" smart
put "$S" docs/tasks/demo/workitem.md
silent "RED: smart, notes alone, first prompt of a session ⇒ silent" "$(remind "$S")"
put "$S" lib/tool.py
says "smart, work, a fresh session ⇒ the reminder" "$(remind "$S")" "[git-guard]"
P="$TMP/proactive"; repo "$P" proactive
put "$P" docs/tasks/demo/workitem.md
says "proactive still speaks on every prompt" "$(remind "$P")" "[git-guard]"

echo "== a clean tree =="
E="$TMP/clean"; repo "$E" conditional
silent "nothing changed ⇒ silent" "$(remind "$E")"

echo "== a line still waiting: every turn ends with its short call =="
# Field case (echelon, 2026-10-23): a ~900-character commit line handed off,
# then a new task, and the line was hundreds of lines up when it was due. The
# owner: past a hundred lines or so, a short call, repeated. The prep keeps the
# line as a script; while it waits, every prompt says to end the turn with it.
PREP="$REPO_ROOT/plugins/vdm-git/bin/git-guard-prepare"
export GIT_GUARD_SHORT_DIR="$TMP/short" GIT_GUARD_SYNC_CHECK=off
remind_as() { ( cd "$1" && printf '{"session_id":"%s"}' "$2" | bash "$REMINDER" 2>/dev/null ); }
L="$TMP/waiting"; repo "$L" smart
put "$L" src/app.js
( cd "$L" && CLAUDE_CODE_SESSION_ID=sess-w "$PREP" "[*] the block" >/dev/null 2>&1 )
out="$(remind_as "$L" sess-w)"
says "RED: the session whose line waits is told so" "$out" "is still waiting to be run: [*] the block"
says "RED: …and given the short call to end the turn with" "$out" "\`sh $TMP/short/"
says "…on every turn, not once a window" "$(remind_as "$L" sess-w)" "still waiting to be run"
if printf '%s' "$out" | jq -e '.hookSpecificOutput.additionalContext' >/dev/null 2>&1; then
  ok "…as valid hook JSON"
else
  bad "…as valid hook JSON" "${out:0:160}"
fi
says_not_w() { case "$2" in *"$3"*) bad "$1" "output should not mention: $3" ;; *) ok "$1" ;; esac; }
other="$(remind_as "$L" sess-other)"
says "another session's line is not this one's: the usual reminder" "$other" "[git-guard]"
says_not_w "…with nothing about a waiting line" "$other" "still waiting"
# A line whose message file someone deleted is not silence: it is named lost,
# with what to do (docs/tasks/git-guard-line-lifetime, DL #4).
rm -f "$HOME/.local/state/vdm-git/sess-w/"*.txt
lost="$(remind_as "$L" sess-w)"
says "RED: a line whose message file went outside git-guard is named lost" "$lost" "is lost: its message file was deleted outside git-guard"
says "…with what to do: prepare again, no --supersede" "$lost" "no --supersede needed"
printf '{"git-guard":{"mode":"silent"}}\n' > "$L/.claude/vdm-plugins.json"
silent "silent stays silent, a waiting line or not" "$(remind_as "$L" sess-w)"

echo "== a project that lets the assistant commit or push =="
# docs/tasks/git-commit-privilege, DL #2. The grant is read by the helper alone
# (git-guard-prepare --grant), so a copy of the plugin whose helper is a stub
# shows every branch with no commit in any fixture.
GP="$TMP/plugin"; cp -R "$REPO_ROOT/plugins/vdm-git" "$GP"
G="$TMP/grant"; repo "$G" proactive
git -C "$G" remote add origin https://example.com/x.git
grant_says() {
  printf '#!/bin/bash\ncase "$1" in --grant) for w in %s; do echo "$w"; done ;; *) exit 1 ;; esac\n' "$1" \
    > "$GP/bin/git-guard-prepare"
  chmod +x "$GP/bin/git-guard-prepare"
  ( cd "$G" && printf '{"session_id":"g%s"}' "$RANDOM" | bash "$GP/scripts/git-guard-reminder.sh" 2>/dev/null )
}
json_ok() {
  if printf '%s' "$2" | python3 -c 'import json, sys; json.load(sys.stdin)' 2>/dev/null; then ok "$1"
  else bad "$1" "not JSON: ${2:0:120}…"; fi
}
says_not_g() { case "$2" in *"$3"*) bad "$1" "output should not mention: $3" ;; *) ok "$1" ;; esac; }
out=$(grant_says "")
says "canary: no grant ⇒ the line reminder" "$out" "When work warrants a commit"
says_not_g "…with nothing about a grant" "$out" "lets the assistant commit itself"
out=$(grant_says commit)
json_ok "commit granted ⇒ still a JSON answer" "$out"
says "RED: commit granted ⇒ the prep makes the commit, no line" "$out" "makes the commit, and there is no line to hand off"
says "…and push stays the user's" "$out" "Push stays with the user"
# git-commit-privilege, Sidetrack #4: the reminder named the form without a list,
# and that form committed what other sessions had staged.
says "RED: …the prep named with its list" "$out" "git-guard-prepare '<subject>' -- <files>"
says_not_g "RED: …and never without one" "$out" "git-guard-prepare '<subject>'\`"
says "RED: …a merge has its own move" "$out" "--whole-index"
# notes-ride-unnamed-commit, DL #3: the next work commit takes only the paths it
# names, so notes do not "ride with" it unless this session's commit names them.
says "RED: …notes ride with a commit of this session, else alone before it ends" "$out" "ride with a commit of this session you can name, else alone before it ends"
says_not_g "RED: …never 'with the next work commit'" "$out" "notes alone ride with the next work commit"
# git-commit-privilege, Sidetrack #1: 407 preps in 21 days refused for a long
# subject, most of them a session's first; 433 pushes for company in their call.
says "RED: …the subject's ceiling is said before the first prep" "$out" "at most 72 characters"
printf '{"git-guard":{"mode":"proactive","subject-max":80}}\n' > "$G/.claude/vdm-plugins.json"
says "RED: …the project's own number, where it sets one" "$(grant_says commit)" "at most 80 characters"
says "RED: …and in the line reminder too" "$(grant_says "")" "at most 80 characters"
printf '{"git-guard":{"mode":"proactive","subject-max":"long"}}\n' > "$G/.claude/vdm-plugins.json"
says "a value that is no number ⇒ the helper's default" "$(grant_says commit)" "at most 72 characters"
out=$(grant_says "")
json_ok "the line reminder with the ceiling ⇒ still JSON" "$out"
out=$(grant_says "commit push")
says "RED: a granted push goes in a call of its own" "$out" "in a Bash call of its own"
json_ok "…still a JSON answer" "$out"
says "RED: commit and push granted ⇒ the push is the assistant's too" "$out" "Push is yours too"
out=$(grant_says push)
json_ok "push alone ⇒ still a JSON answer" "$out"
says "RED: push alone ⇒ the line reminder, the push named the assistant's" "$out" "is yours here: this project grants push"

echo "== a line with nothing left to commit: named void once =="
# docs/tasks/git-guard-line-taken-by-other-commit, DL #3. --pending retires such
# a line itself and exits 5 with its reason; the reminder says it once. The
# helper is a stub here: the real case needs a commit (tests/git-guard-prepare).
# The record the reminder looks for before asking is the waiting section's.
printf '#!/bin/bash\ncase "$1" in --pending) echo "[*] the block — prepared 10:00, 5 min ago: nothing left to commit: what it prepared is in HEAD already"; exit 5 ;; *) exit 1 ;; esac\n' \
  > "$GP/bin/git-guard-prepare"
chmod +x "$GP/bin/git-guard-prepare"
out=$( cd "$G" && printf '{"session_id":"sess-w"}' | bash "$GP/scripts/git-guard-reminder.sh" 2>/dev/null )
json_ok "exit 5 ⇒ a JSON answer" "$out"
says "RED: …naming the line void, retired now" "$out" "is void, retired just now"
says "…with the helper's reason" "$out" "nothing left to commit"
says "RED: …and naming the helper's path for a new prep" "$out" "$GP/bin/git-guard-prepare"
says "RED: …and telling the assistant to stop repeating it" "$out" "stop repeating it"

echo "== the helper's own path, for a session whose PATH lacks bin/ =="
# docs/tasks/git-guard-helper-path-unmounted, DL #1: in four field cases the harness
# had not put the plugin's bin/ on PATH, the first call ended in `command not found`,
# and the session took another version from the cache. The path is the hook's own.
# The directory's name holds what breaks JSON, a shell word, or both.
OP="$TMP/pl ug's \"q\" \\ x"; cp -R "$REPO_ROOT/plugins/vdm-git" "$OP"
text_of() { printf '%s' "$1" | python3 -c 'import json, sys; sys.stdout.write(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])' 2>/dev/null; }
# call_in <text> — the call the text gives for a helper that is not found.
call_in() { printf '%s' "$1" | python3 -c 'import re, sys; m = re.findall(r"`command not found`[^`]*`([^`]+)`", sys.stdin.read()); m = [c for c in m if "/bin/git-guard-prepare" in c]; sys.stdout.write(m[0] if m else "")'; }
# path_case <label> <text> — named once, and it runs with no bin/ on PATH, in both shells.
path_case() {
  local call sh got n
  call=$(call_in "$2")
  if [ -z "$call" ]; then bad "RED: $1: the helper's path is named" "no call after \`command not found\`"; return; fi
  ok "RED: $1: the helper's path is named"
  n=$(printf '%s' "$2" | python3 -c 'import sys; print(sys.stdin.read().count("/bin/git-guard-prepare"))')
  [ "$n" = 1 ] && ok "…once" || bad "…once" "named $n times"
  for sh in bash zsh; do
    command -v "$sh" >/dev/null 2>&1 || continue
    got=$(env PATH=/usr/bin:/bin "$sh" -c "command -v git-guard-prepare; $call" 2>&1 </dev/null)
    says "RED: …and runs in $sh with no bin/ on PATH" "$got" "Usage: git-guard-prepare"
  done
}
real_says() { ( cd "$1" && printf '{"session_id":"%s"}' "$2" | bash "$OP/scripts/git-guard-reminder.sh" 2>/dev/null ); }
N="$TMP/pathrepo"; repo "$N" proactive; put "$N" src/app.js
out=$(real_says "$N" p1); json_ok "a path with a space, quotes and a backslash ⇒ still JSON" "$out"
path_case "no grant" "$(text_of "$out")"
says_not_g "RED: nothing is promised about PATH" "$out" "live on your PATH only"
cp "$OP/bin/git-guard-prepare" "$TMP/real-helper"
for g in commit push "commit push"; do
  # The grant is stubbed, everything else is the real helper's.
  printf '#!/bin/bash\n[ "${1:-}" = --grant ] && { printf "%%s\\n" %s; exit 0; }\nexec bash "%s" "$@"\n' "$g" "$TMP/real-helper" > "$OP/bin/git-guard-prepare"
  out=$(real_says "$N" p2); json_ok "$g granted ⇒ still JSON" "$out"
  path_case "$g granted" "$(text_of "$out")"
done
cp "$TMP/real-helper" "$OP/bin/git-guard-prepare"
( cd "$N" && CLAUDE_CODE_SESSION_ID=p3 "$PREP" '[*] the block' >/dev/null 2>&1 )
out=$(real_says "$N" p3)
says "canary: a line is waiting" "$out" "still waiting to be run"
json_ok "a waiting line ⇒ still JSON" "$out"
path_case "a waiting line" "$(text_of "$out")"
rm -f "$HOME/.local/state/vdm-git/p3/"*.txt
out=$(real_says "$N" p3)
says "canary: the line is lost" "$out" "is lost"
path_case "a lost line" "$(text_of "$out")"

echo "== the subject in single quotes =="
# docs/tasks/git-guard-subject-quotes, DL #1: the shell runs `…` and expands $… in
# double quotes before the helper sees the subject, and the example taught them.
for g in "" commit push "commit push"; do
  t=$(text_of "$(grant_says "$g")")
  says "RED: '${g:-no grant}': the example is in single quotes" "$t" "git-guard-prepare '<subject>' -- <files>"
  says_not_g "RED: …never in double ones" "$t" 'git-guard-prepare "'
  says "RED: …and an apostrophe or a command in backquotes goes on stdin" "$t" "git-guard-prepare - -- <files> <<'EOF'"
done
# Every text of the plugins and the README, not the reminder alone: whichever is
# read, its example is what gets copied.
left=$(cd "$REPO_ROOT" && grep -rnE "git-guard-prepare( --[a-z-]+)* \\\\*\"|\\\\*\" *\\| *git-guard-prepare" plugins README.md --include='*.sh' --include='*.py' --include='*.md' --include='git-guard-prepare')
if [ -z "$left" ]; then ok "RED: no example anywhere puts the subject in double quotes"
else bad "RED: no example anywhere puts the subject in double quotes" "$(printf '%s\n' "$left" | cut -c1-110 | head -5)"; fi

echo "== a repository with no remote: no push is offered =="
# docs/tasks/git-guard-push-without-remote: the user was handed `git push` where
# there is nowhere to push, twice.
for g in "" commit push "commit push"; do
  t=$(text_of "$(grant_says "$g")")
  says_not_g "canary: '${g:-no grant}', a remote ⇒ nothing about its absence" "$t" "no remote"
done
says "a remote ⇒ the push line as it was" "$(text_of "$(grant_says commit)")" 'when the commits are in, hand them `git push`.'
git -C "$G" remote remove origin
for g in "" commit push "commit push"; do
  out=$(grant_says "$g"); t=$(text_of "$out")
  json_ok "'${g:-no grant}', no remote ⇒ still JSON" "$out"
  says "RED: '${g:-no grant}', no remote ⇒ said, and no push is needed" "$t" "has no remote"
  says "RED: …" "$t" "no push is needed"
  says_not_g "RED: …no push for the user" "$t" 'hand them `git push`'
  says_not_g "RED: …nor for the assistant" "$t" 'a plain `git push`'
done
# A `git remote` that fails says nothing about the remotes: the push line stays.
mkdir -p "$TMP/badgit"; real_git=$(command -v git)
printf '#!/bin/sh\n[ "$1" = remote ] && exit 3\nexec "%s" "$@"\n' "$real_git" > "$TMP/badgit/git"; chmod +x "$TMP/badgit/git"
says_not_g "a git remote that fails ⇒ no word about its absence" "$(PATH="$TMP/badgit:$PATH" grant_says commit)" "no remote"
git -C "$G" remote add origin https://example.com/x.git

printf '\ngit-guard-reminder: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
