#!/bin/bash
# git-guard-own-stage.test.sh — a waiting line and what is staged after it was
# prepared: this session's own `git add` rides with the line, a neighbour's stops it.
#
# Field case (an agent's vault, 2026-11-04): a line with paths waited, another
# session of the same tree added its entry to the shared changelog and staged
# it, and the line committed that entry under its own message. The line compared
# the work tree with the index, and the neighbour's `git add` had made them
# equal. The index holds content, not its author — so the author is taken from
# the harness: a hook sees the `git add` this session runs.
#
# Two sessions are two session ids here. A session's Bash call is played the way
# the harness plays it: the hook before, the command, the hook after.
#
# Run: bash tests/git-guard-own-stage.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm-git/scripts/git-guard-own-stage.sh
# @see plugins/vdm-git/bin/git-guard-prepare
# @see docs/tasks/git-guard-staged-neighbour-sweep/workitem.md — DL #3

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_GUARD_SYNC_CHECK=off

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN="${GIT_GUARD_PLUGIN:-$REPO_ROOT/plugins/vdm-git}"
PREP="$PLUGIN/bin/git-guard-prepare"
HOOK="$PLUGIN/scripts/git-guard-own-stage.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t ownstage)
trap 'rm -rf "$TMP"' EXIT
TMP="$(cd "$TMP" && pwd -P)"
REFUSAL="staged by something other than this session"

# fresh <name> — a repository with log.md and sub/b.md committed, this session's
# entry staged in both, and its line prepared: D, LINE.
fresh() {
  D="$TMP/$1"; mkdir -p "$D/sub"
  export GIT_GUARD_STATE_DIR="$TMP/state-$1"
  cd "$D" || exit 1
  git init -q .; git config user.email t@t; git config user.name t
  printf 'old\n' > log.md; printf 'old\n' > sub/b.md; git add .; git commit -qm base
  printf 'mine\nold\n' > log.md; printf 'mine\nold\n' > sub/b.md; git add log.md sub/b.md
  LINE=$(CLAUDE_CODE_SESSION_ID=mine "$PREP" "[*] mine" -- log.md sub/b.md 2>/dev/null | head -n 1)
}
hook() { # hook <event> <command> [<dir>]
  python3 -c 'import json, sys; json.dump({"hook_event_name": sys.argv[1], "tool_name": "Bash", "session_id": "mine", "cwd": sys.argv[3], "tool_input": {"command": sys.argv[2]}}, sys.stdout)' \
    "$1" "$2" "${3:-$D}" | bash "$HOOK"
}
# own <command> [<dir>] — a Bash call of the session whose line waits.
own() {
  hook PreToolUse "$1" "${2:-$D}"
  if ( cd "${2:-$D}" && eval "$1" ) >/dev/null 2>&1; then hook PostToolUse "$1" "${2:-$D}"
  else hook PostToolUseFailure "$1" "${2:-$D}"; fi
}
theirs() { ( cd "$D" && printf 'theirs\n' | cat - "$1" > "$1.new" && mv "$1.new" "$1" && git add "$1" ); }
run() { OUT=$(eval "$LINE" 2>&1); RC=$?; }
passes() {
  run
  if [ "$RC" = 0 ] && [ "$(git -C "$D" log -1 --format=%s)" = "[*] mine" ]; then ok "$1"
  else bad "$1" "exit $RC: $(printf '%s' "$OUT" | tail -2)"; fi
}
refuses() { # refuses <what> <path named>
  run
  case "$OUT" in *"$REFUSAL"*) ok "$1" ;; *) bad "$1" "no word of it: $(printf '%s' "$OUT" | tail -2)" ;; esac
  case "$OUT" in *"$2"*"$REFUSAL"*) ok "…naming $2" ;; *) bad "…naming $2" "$OUT" ;; esac
  if [ "$(git -C "$D" log -1 --format=%s)" != "[*] mine" ]; then ok "…and nothing is committed"
  else bad "…and nothing is committed" "the line committed"; fi
}

echo "== a neighbour's git add stops the line =="
fresh control; passes "control: nothing staged since → the line commits"
fresh neighbour; theirs log.md
refuses "RED: a neighbour staged its entry in a path of the line → refused" log.md
own 'git add log.md'
passes "RED: …the session takes it with its own git add → the same line commits"
fresh newfile
LINE=$(CLAUDE_CODE_SESSION_ID=mine "$PREP" --supersede "[*] mine" -- log.md sub 2>/dev/null | head -n 1)
printf 'x\n' > sub/new.md; git add sub/new.md
refuses "RED: a file staged under a directory the line names → refused" sub/new.md

echo "== the session's own rides without a new line =="
# The forms sessions use while a line waits — 35 days of transcripts, 80 lines.
i=0
for form in 'git add log.md' 'git add -- log.md' 'git add ./log.md' "git add '$TMP/'own*/log.md" 'git add -A' 'git add -u' 'git add .' \
            'F=log.md; git add "$F"' 'for f in log.md; do git add "$f"; done' 'git add *.md' 'git add {log,gone}.md || git add log.md' \
            "bash -c 'git add log.md'" 'cd sub && git add ../log.md' 'git stage log.md' 'git diff --name-only | xargs git add' \
            'git add log.md && false' 'git add log.md 2>&1 | tail -1'; do
  i=$((i+1)); fresh "own$i"
  form=${form//$TMP\/\'own\*/$D\'}
  own "printf 'more\n' >> log.md; $form"
  passes "RED: own \`${form/$TMP/…}\` → the same line commits"
done
fresh owndir; own "printf 'more\n' >> b.md; git add b.md" "$D/sub"
passes "RED: own git add from a subdirectory"
fresh ownc; own "printf 'more\n' >> '$D/log.md'; git -C '$D' add log.md" "$TMP"
passes "RED: own git -C <repository> add from elsewhere"

echo "== and takes nothing of the neighbour's with it =="
fresh mixed; theirs log.md; own "printf 'more\n' >> sub/b.md; git add sub/b.md"
refuses "RED: own git add of one path does not cover the neighbour's in another" log.md
fresh mixedvar; theirs log.md; own "F=sub/b.md; printf 'more\n' >> \$F; git add \"\$F\""
refuses "RED: …nor when the path stands in a variable" log.md
fresh talk; theirs log.md; own "echo 'git add log.md'"
refuses "…nor does a command that only speaks of git add" log.md
git init -q "$TMP/elsewhere"
fresh otherrepo; theirs log.md; own "git -C '$TMP/elsewhere' add -A"
refuses "RED: …nor does git add -A in another repository" log.md
fresh othersess; theirs log.md
python3 -c 'import json; print(json.dumps({"hook_event_name": "PostToolUse", "tool_name": "Bash", "session_id": "theirs", "cwd": "'"$D"'", "tool_input": {"command": "git add log.md"}}))' | bash "$HOOK"
refuses "RED: the neighbour's own hook changes nothing for this line" log.md

echo "== a neighbour's commit does not stop the line =="
fresh commit; ( cd "$D" && printf 'theirs\n' >> log.md && git add log.md && git commit -qm theirs -- log.md )
passes "RED: the shared file went out in the neighbour's commit → the line commits the rest"

fresh norecord; rm -f "$GIT_GUARD_STATE_DIR"/mine/*.staged
run; case "$OUT" in *"$REFUSAL"*) ok "RED: a record that is gone refuses, it does not pass" ;; *) bad "RED: a record that is gone refuses, it does not pass" "exit $RC" ;; esac

fresh broken; theirs log.md; mkdir -p "$TMP/bin"
printf '#!/bin/sh\nfor a; do [ "$a" = diff-index ] && { echo "fixture: diff-index fails" >&2; exit 128; }; done\nexec %s "$@"\n' "$(command -v git)" > "$TMP/bin/git"; chmod +x "$TMP/bin/git"
OUT=$(PATH="$TMP/bin:$PATH"; eval "$LINE" 2>&1); RC=$?
case "$OUT" in *"$REFUSAL"*) ok "RED: a comparison that fails refuses, it does not pass" ;; *) bad "RED: a comparison that fails refuses, it does not pass" "exit $RC: $OUT" ;; esac

echo "== the first commit of a repository =="
first() {
  D="$TMP/$1"; mkdir -p "$D"; export GIT_GUARD_STATE_DIR="$TMP/state-$1"; cd "$D" || exit 1
  git init -q .; git config user.email t@t; git config user.name t; printf 'mine\n' > log.md; git add log.md
  LINE=$(CLAUDE_CODE_SESSION_ID=mine "$PREP" "[*] mine" -- log.md 2>/dev/null | head -n 1)
}
first first1; own "printf 'more\n' >> log.md; git add log.md"; passes "own git add rides with the first commit too"
case "$OUT" in *fatal*) bad "RED: …with no git error beside it" "$OUT" ;; *) ok "RED: …with no git error beside it" ;; esac
first first2; theirs log.md
run; case "$OUT" in *"$REFUSAL"*) ok "RED: a neighbour's git add stops the first commit" ;; *) bad "RED: a neighbour's git add stops the first commit" "exit $RC" ;; esac

echo "== a long list, and a line without a session =="
fresh long; ( cd "$D"; n=0; while [ $n -lt 25 ]; do printf 'x\n' > "f$n.md"; n=$((n+1)); done; git add . )
LINE=$(CLAUDE_CODE_SESSION_ID=mine "$PREP" --supersede "[*] mine" -- log.md f*.md 2>/dev/null | head -n 1)
theirs f7.md
refuses "RED: a list too long for the line is checked too" f7.md
fresh nosession
LINE=$("$PREP" "[*] mine" -- log.md sub/b.md 2>/dev/null | head -n 1)
printf 'more\n' >> "$D/log.md"; git -C "$D" add log.md
passes "with no session id no hook can speak for it: the line is the old one"

echo "== the harness calls it =="
for ev in PreToolUse PostToolUse PostToolUseFailure; do
  if jq -e --arg e "$ev" '.hooks[$e][] | select(.matcher == "Bash|Monitor") | .hooks[] | select(.command | contains("git-guard-own-stage.sh"))' "$PLUGIN/hooks/hooks.json" >/dev/null 2>&1
  then ok "RED: hooks.json registers it on $ev"; else bad "RED: hooks.json registers it on $ev"; fi
done

echo "== the hook costs nothing where nothing waits =="
fresh idle
SH="$TMP/shims"; mkdir -p "$SH"; printf '#!/bin/sh\necho ran >> %s/py\nexit 0\n' "$TMP" > "$SH/python3"; chmod +x "$SH/python3"
printf '{"hook_event_name":"PostToolUse","tool_name":"Bash","session_id":"mine","cwd":"/","tool_input":{"command":"ls"}}' | PATH="$SH:$PATH" bash "$HOOK"
printf '{"hook_event_name":"PostToolUse","tool_name":"Bash","session_id":"mine","cwd":"/","tool_input":{"command":"git status"}}' | PATH="$SH:$PATH" bash "$HOOK"
printf '{"hook_event_name":"PostToolUse","tool_name":"Bash","session_id":"other","cwd":"/","tool_input":{"command":"git add x"}}' | PATH="$SH:$PATH" bash "$HOOK"
if [ ! -f "$TMP/py" ]; then ok "RED: no python for a command without git add, or a session with no line"; else bad "RED: no python for a command without git add, or a session with no line" "it ran"; fi
printf '{"hook_event_name":"PostToolUse","tool_name":"Bash","session_id":"mine","cwd":"/","tool_input":{"command":"git add x"}}' | PATH="$SH:$PATH" bash "$HOOK"
if [ -f "$TMP/py" ]; then ok "canary: with a line waiting and a git add it does run"; else bad "canary: with a line waiting and a git add it does run"; fi

printf '\ngit-guard-own-stage: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
