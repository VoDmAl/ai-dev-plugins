#!/bin/bash
# git-guard-hook.test.sh — the lists of files git-guard prints when it stops a
# commit.
#
# The assertion this file exists for: a file is named as itself. The block
# message tells the assistant what is staged and what could be, so that the
# hand-off names explicit paths. The lists came from `git diff --cached
# --name-status` and `git status --porcelain` in line form, where git quotes a
# path holding any byte outside ASCII — `"docs/\320\227…"` — and the quoted form
# is not a path anyone can stage. A Cyrillic file was listed as a string that
# `git add` then refused (Sidetrack #9, docs/tasks/crystal-wake/workitem.md).
#
# Run: bash tests/git-guard-hook.test.sh   (exit 0 = all pass)

set -u

# Scrub git's per-invocation environment first: the fixture below runs
# `git init` / `git add` / `git commit`, and as a child of a live `git commit`
# the inherited GIT_INDEX_FILE would point them at that commit's index
# (tests/gates.test.sh, 2026-09-03: eight files swept into an unrelated commit).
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
HOOK="$REPO_ROOT/plugins/vdm-git/scripts/git-guard-hook.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
says() {
  case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3" ;; esac
}
says_not() {
  # An empty haystack contains nothing, so absence there proves nothing.
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there"; return; }
  case "$2" in *"$3"*) bad "$1" "output should not mention: $3" ;; *) ok "$1" ;; esac
}
eq() {
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected $2, got $3"; fi
}

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t gitguardhook)
trap 'rm -rf "$TMP"' EXIT

FX="$TMP/repo"
mkdir -p "$FX/docs"
( cd "$FX" && git init -q . && git config user.email t@t && git config user.name t ) >/dev/null 2>&1
printf 'x\n' > "$FX/README.md"
( cd "$FX" && git add -A && git commit -qm init ) >/dev/null 2>&1
printf 'x\n' > "$FX/docs/Заметка.md"
( cd "$FX" && git add -- "docs/Заметка.md" ) >/dev/null 2>&1
printf 'y\n' > "$FX/Черновик.txt"
printf 'z\n' >> "$FX/README.md"

# The command is assembled, not written out, as tests/hook-fail-closed.test.sh
# does for the same payload.
cmd="git "; cmd="${cmd}commit -m x"
python3 -c 'import json, sys; json.dump({"tool_name": "Bash", "tool_input": {"command": sys.argv[1]}, "cwd": sys.argv[2]}, open(sys.argv[3], "w"))' \
  "$cmd" "$FX" "$TMP/p-commit.json"

OUT=$(cd "$FX" && LC_ALL=en_US.UTF-8 CLAUDE_PROJECT_DIR="$FX" bash "$HOOK" < "$TMP/p-commit.json" 2>&1)
RC=$?

# ---------------------------------------------------------------------------
printf '\nthe lists name files as themselves\n'
# ---------------------------------------------------------------------------
# The canary first: without a block there is no message, and every assertion
# below would be about nothing.
eq "canary: the commit is blocked" 2 "$RC"
says "…and the message lists what is staged" "$OUT" "STAGED"
says "RED: a staged Cyrillic file is listed as itself" "$OUT" "docs/Заметка.md"
says "RED: an untracked Cyrillic file is listed as itself" "$OUT" "Черновик.txt"
says "…next to an ASCII one" "$OUT" "README.md"
says_not "RED: …and no quoted octal leaks into the list" "$OUT" '\320'

# ---------------------------------------------------------------------------
printf '\na name that is not UTF-8 does not empty the lists\n'
# ---------------------------------------------------------------------------
# With -z the names arrive raw, and a strict decode of one that is not UTF-8
# raises; run_git turns any exception into "no output". The list then came back
# empty, and the message told the assistant to stage what was already staged.
# APFS will not store such a name; a git index will, so the entry is written
# straight into the index.
FB="$TMP/badname"
mkdir -p "$FB/docs"
( cd "$FB" && git init -q . && git config user.email t@t && git config user.name t ) >/dev/null 2>&1
printf 'x\n' > "$FB/README.md"
( cd "$FB" && git add -A && git commit -qm init ) >/dev/null 2>&1
printf 'x\n' > "$FB/docs/Заметка.md"
( cd "$FB" && git add -- "docs/Заметка.md" &&
  blob=$(git hash-object -w README.md) &&
  git update-index --add --cacheinfo "100644,$blob,b$(printf '\377')d.txt" ) >/dev/null 2>&1
python3 -c 'import json, sys; json.dump({"tool_name": "Bash", "tool_input": {"command": sys.argv[1]}, "cwd": sys.argv[2]}, open(sys.argv[3], "w"))' \
  "$cmd" "$FB" "$TMP/p-badname.json"

OUT=$(cd "$FB" && LC_ALL=en_US.UTF-8 CLAUDE_PROJECT_DIR="$FB" bash "$HOOK" < "$TMP/p-badname.json" 2>&1)
RC=$?
eq "canary: the commit is blocked" 2 "$RC"
says "RED: the staged Cyrillic file is still listed" "$OUT" "docs/Заметка.md"
says_not "RED: …and the message does not claim nothing is staged" "$OUT" "STAGED: none"
says "…with both entries counted" "$OUT" "STAGED (2 file(s))"

# ---------------------------------------------------------------------------
printf '\nthe grant: a project that lets the assistant push or commit\n'
# ---------------------------------------------------------------------------
# docs/tasks/git-commit-privilege, DL #2, #3. The hook asks the helper for the
# grant, read from the committed vdm-plugins.json: a plain push goes through, a
# forced one does not, a raw commit is still sent to the prep, and a grant that
# lives only in the working tree grants nothing.
payload() {
  python3 -c 'import json, sys; json.dump({"tool_name": "Bash", "tool_input": {"command": sys.argv[1]}, "cwd": sys.argv[2]}, open(sys.argv[3], "w"))' \
    "$1" "$2" "$3"
}
FG="$TMP/grant"
mkdir -p "$FG/.claude"
( cd "$FG" && git init -q . && git config user.email t@t && git config user.name t ) >/dev/null 2>&1
printf '{"git-guard":{"assistant":["commit","push"]}}\n' > "$FG/.claude/vdm-plugins.json"
( cd "$FG" && git add -A && git commit -qm init && git remote add origin "$TMP/nowhere.git" ) >/dev/null 2>&1
pcmd="git "; pcmd="${pcmd}push"

payload "$pcmd origin master" "$FG" "$TMP/p-push.json"
OUT=$(cd "$FG" && bash "$HOOK" < "$TMP/p-push.json" 2>&1); RC=$?
eq "RED: a plain push under the grant goes through" 0 "$RC"

payload "$pcmd --force origin master" "$FG" "$TMP/p-force.json"
OUT=$(cd "$FG" && bash "$HOOK" < "$TMP/p-force.json" 2>&1); RC=$?
eq "RED: …a forced one does not" 2 "$RC"
says "…and the refusal says why" "$OUT" "is not among the options a granted push may carry"

payload "$pcmd upstream master" "$FG" "$TMP/p-noremote.json"
OUT=$(cd "$FG" && bash "$HOOK" < "$TMP/p-noremote.json" 2>&1); RC=$?
eq "RED: …nor one to a remote the repository does not have" 2 "$RC"
says "…and the refusal says so" "$OUT" "is not a configured remote"

( cd "$FG" && git config remote.origin.mirror true )
payload "$pcmd origin master" "$FG" "$TMP/p-mirror.json"
OUT=$(cd "$FG" && bash "$HOOK" < "$TMP/p-mirror.json" 2>&1); RC=$?
eq "RED: …nor a plain one from a repository whose config mirrors" 2 "$RC"
says "…and the refusal names the key" "$OUT" "remote.origin.mirror"
( cd "$FG" && git config --unset remote.origin.mirror )

payload "$cmd" "$FG" "$TMP/p-gcommit.json"
OUT=$(cd "$FG" && bash "$HOOK" < "$TMP/p-gcommit.json" 2>&1); RC=$?
eq "a raw commit under the grant is still blocked" 2 "$RC"
says "RED: …and sent to the prep, which commits itself" "$OUT" "goes through the helper"
says "RED: …named with the list of paths" "$OUT" "git-guard-prepare '<subject>' -- <files>"

# Over ssh the grant does not hold: it was read from this repository, and the
# hook cannot see the one on the other machine (docs/tasks/bash-kill-guard, DL #5).
payload "ssh box.example.com 'cd /x && $pcmd origin master'" "$FG" "$TMP/p-sshpush.json"
OUT=$(cd "$FG" && bash "$HOOK" < "$TMP/p-sshpush.json" 2>&1); RC=$?
eq "RED: a push over ssh is stopped under the grant too" 2 "$RC"
says "RED: …the refusal names the machine" "$OUT" 'over `ssh box.example.com`'
says "RED: …and says the grant does not reach there" "$OUT" "does not reach another machine"
says "RED: …and names the move" "$OUT" "from the machine this session runs on"
says "RED: …and the way out when the repository is not here" "$OUT" "hand the user"
says_not "…without the words about a plain push" "$OUT" "only a plain push"

payload "ssh box.example.com 'cd /x && $cmd'" "$FG" "$TMP/p-sshcommit.json"
OUT=$(cd "$FG" && bash "$HOOK" < "$TMP/p-sshcommit.json" 2>&1); RC=$?
eq "RED: a commit over ssh is stopped" 2 "$RC"
says "RED: …and sent to the prep on this machine, with a list" "$OUT" "git-guard-prepare '<subject>' -- <files>"
says_not "…without this repository's staged list" "$OUT" "STAGED"

payload "ssh box.example.com 'cd /x && git status && git ls-remote origin'" "$FG" "$TMP/p-sshread.json"
OUT=$(cd "$FG" && bash "$HOOK" < "$TMP/p-sshread.json" 2>&1); RC=$?
eq "a read over ssh passes" 0 "$RC"

# The short call run by the assistant here (2026-12-20, twice): a commit, under
# the grant or not, and each refusal names its own move.
payload "sh ~/.local/state/vdm-git/sh/1700000000-1.sh | tail -4" "$FX" "$TMP/p-short.json"
OUT=$(cd "$FX" && bash "$HOOK" < "$TMP/p-short.json" 2>&1); RC=$?
eq "RED: a short call run by the assistant is stopped" 2 "$RC"
says "RED: …it is the user's to run" "$OUT" "they run it, not the assistant"
payload "sh ~/.local/state/vdm-git/sh/1700000000-1.sh | tail -4" "$FG" "$TMP/p-gshort.json"
OUT=$(cd "$FG" && bash "$HOOK" < "$TMP/p-gshort.json" 2>&1); RC=$?
eq "RED: …under the grant too" 2 "$RC"
says "RED: …where the prep, run whole, commits itself" "$OUT" "git-guard-prepare --supersede"

payload "echo \$'it\\'s'; sh ~/.local/state/vdm-git/sh/1700000000-1.sh" "$FX" "$TMP/p-ushort.json"
OUT=$(cd "$FX" && bash "$HOOK" < "$TMP/p-ushort.json" 2>&1); RC=$?
eq "RED: …in a command that cannot be read too" 2 "$RC"
says "RED: …as a short call" "$OUT" "they run it, not the assistant"
says "RED: …saying the command could not be read" "$OUT" "could not be read"

# A command that cannot be read is stopped by its words alone, and those may be
# text: a message in an argument naming `git commit` (2026-11-16). The reading
# stays — `bash -c` runs what is quoted — and the refusal names the way out.
payload "notify --done 'fixed: $cmd now works" "$FX" "$TMP/p-unread.json"
OUT=$(cd "$FX" && bash "$HOOK" < "$TMP/p-unread.json" 2>&1); RC=$?
eq "a command that cannot be read and names a commit is stopped" 2 "$RC"
says "RED: …saying it went by the words" "$OUT" "could not be read"
says "RED: …and what to do when they are only text" "$OUT" "write the text to a file"
payload "notify --done 'fixed: $pcmd now works" "$FG" "$TMP/p-unread-push.json"
OUT=$(cd "$FG" && bash "$HOOK" < "$TMP/p-unread-push.json" 2>&1); RC=$?
eq "…a push too, under the grant" 2 "$RC"
says "RED: …with the same way out" "$OUT" "write the text to a file"
OUT=$(cd "$FX" && bash "$HOOK" < "$TMP/p-commit.json" 2>&1)
says_not "a commit that was read gets no such advice" "$OUT" "write the text to a file"
says "RED: the block text names the prep with a list" "$OUT" "git-guard-prepare '<subject>' -- <file1> <file2>"
says "RED: …and says what a prep without one takes" "$OUT" "everything staged"

FW="$TMP/grant-tree"
mkdir -p "$FW/.claude"
( cd "$FW" && git init -q . && git config user.email t@t && git config user.name t ) >/dev/null 2>&1
printf 'x\n' > "$FW/README.md"
( cd "$FW" && git add -A && git commit -qm init ) >/dev/null 2>&1
printf '{"git-guard":{"assistant":["push"]}}\n' > "$FW/.claude/vdm-plugins.json"
payload "$pcmd" "$FW" "$TMP/p-tree.json"
OUT=$(cd "$FW" && bash "$HOOK" < "$TMP/p-tree.json" 2>&1); RC=$?
eq "RED: a grant only in the working tree grants nothing" 2 "$RC"
says "…the push is blocked as before" "$OUT" "BLOCKED — git push"

# ---------------------------------------------------------------------------
printf '\nevery refusal names the helper by a path that works\n'
# ---------------------------------------------------------------------------
# docs/tasks/git-guard-helper-path-unmounted, DL #1. The plugin's directory holds
# a space and an apostrophe, so the path has to come quoted.
OP="$TMP/pl ug's"; cp -R "$REPO_ROOT/plugins/vdm-git" "$OP"
hook_at() { ( cd "$2" && bash "$OP/scripts/git-guard-hook.sh" < "$1" 2>&1 ); }
for c in "p-commit $FX a commit" "p-gcommit $FG a commit under the grant" "p-gshort $FG a short call under the grant" "p-sshcommit $FG a commit over ssh"; do
  f=${c%% *}; rest=${c#* }; dir=${rest%% *}; label=${rest#* }
  OUT=$(hook_at "$TMP/$f.json" "$dir")
  call=$(printf '%s' "$OUT" | sed -n 's/^.*`command not found`.*: //p')
  if [ -z "$call" ]; then bad "RED: $label: the refusal names the helper's path" "no line with \`command not found\`"; continue; fi
  ok "RED: $label: the refusal names the helper's path"
  for sh in bash zsh; do
    command -v "$sh" >/dev/null 2>&1 || continue
    says "RED: …and it runs in $sh with no bin/ on PATH" \
      "$(env PATH=/usr/bin:/bin "$sh" -c "command -v git-guard-prepare; $call" 2>&1 </dev/null)" "Usage: git-guard-prepare"
  done
done

# ---------------------------------------------------------------------------
printf '\nthe helper called by its full path is read as the bare name\n'
# ---------------------------------------------------------------------------
Q="'"; HP="$OP/bin/git-guard-prepare"
sq="$Q${HP//$Q/$Q\\$Q$Q}$Q"; dq="\"$HP\""; plain="$REPO_ROOT/plugins/vdm-git/bin/git-guard-prepare"
nl=$'\n'
verdict() {  # <command> <dir> — the hook's exit code and what it calls the stop
  payload "$1" "$2" "$TMP/p-form.json"
  local o r; o=$(cd "$2" && bash "$HOOK" < "$TMP/p-form.json" 2>&1); r=$?
  printf '%s %s' "$r" "$(printf '%s\n' "$o" | grep -m1 'git-guard:')"
}
i=0
while IFS= read -r form; do
  [ -n "$form" ] || continue
  form=${form//@NL@/$nl}; form=${form//@C@/$cmd}; form=${form//@P@/$pcmd}
  for dir in "$FX" "$FG"; do
    want=$(verdict "${form//@H@/git-guard-prepare}" "$dir")
    for h in "$sq" "$dq" "$plain"; do
      i=$((i+1))
      got=$(verdict "${form//@H@/$h}" "$dir")
      [ "$got" = "$want" ] || bad "by its full path: ${form:0:60}" "bare: $want; $h: $got"
    done
  done
done <<'FORMS'
@H@ '[*] x' -- a.md
@H@ --supersede '[*] x' -- a.md
@H@ --whole-index '[*] x'
@H@ --check -- a.md
@H@ --pending
git add a.md && @H@ '[*] x' -- a.md
cd sub && @H@ '[*] x' -- a.md
@H@ - -- a.md <<'EOF'@NL@[*] `@C@` in a subject@NL@EOF
@H@ - -- a.md <<'EOF'@NL@[*] $(@P@) in a subject@NL@EOF
@H@ '[*] `@C@` in a subject' -- a.md
@H@ '[*] $(@P@) in a subject' -- a.md
@H@ "[*] `@C@`" -- a.md
@H@ '[*] x' -- a.md && @P@
@H@ '[*] don't @C@' -- a.md
FORMS
if [ "$i" -eq 84 ]; then ok "canary: 14 forms, 3 spellings, 2 projects compared"; else bad "canary: 14 forms, 3 spellings, 2 projects compared" "$i"; fi

# ---------------------------------------------------------------------------
printf '\na subject that names a command: the way through is said\n'
# ---------------------------------------------------------------------------
# docs/tasks/git-guard-subject-quotes, DL #2: in single quotes such a subject is
# text, and the hook stops it all the same; on stdin it passes.
for op in "$cmd" "$pcmd"; do
  for dir in "$FX" "$FG"; do
    payload "git-guard-prepare '[-] guard: \`$op\` in a subject' -- a.md" "$dir" "$TMP/p-subj.json"
    OUT=$(cd "$dir" && bash "$HOOK" < "$TMP/p-subj.json" 2>&1); RC=$?
    eq "'$op' in a subject is stopped (${dir##*/})" 2 "$RC"
    says "RED: …and sent through stdin" "$OUT" "only text in the commit's subject"
    says "RED: …with the call" "$OUT" "git-guard-prepare - -- <files> <<'EOF'"
  done
  payload "git-guard-prepare - -- a.md <<'EOF'${nl}[-] guard: \`$op\` in a subject${nl}EOF" "$FX" "$TMP/p-subj.json"
  OUT=$(cd "$FX" && bash "$HOOK" < "$TMP/p-subj.json" 2>&1); RC=$?
  eq "…where the same subject passes" 0 "$RC"
done
OUT=$(cd "$FX" && bash "$HOOK" < "$TMP/p-commit.json" 2>&1)
says_not "a commit of its own gets no such advice" "$OUT" "only text in the commit's subject"

# ---------------------------------------------------------------------------
printf '\na push where there is no remote is not handed on\n'
# ---------------------------------------------------------------------------
# docs/tasks/git-guard-push-without-remote. FX has no remote.
refusal() { payload "$1" "$2" "$TMP/p-nr.json"; ( cd "$2" && bash "$HOOK" < "$TMP/p-nr.json" 2>&1 ); }
OUT=$(refusal "$pcmd" "$FX")
says "RED: a plain push with no remote ⇒ said" "$OUT" "has no remote"
says_not "RED: …and the user is handed nothing" "$OUT" "Hand the user the exact command"
says "a push to a URL is still the user's" "$(refusal "$pcmd https://example.com/x.git main" "$FX")" "Hand the user the exact command"
says "…in an option too" "$(refusal "$pcmd --repo=https://example.com/x.git" "$FX")" "Hand the user the exact command"
says "RED: …and -u changes nothing" "$(refusal "$pcmd -u" "$FX")" "has no remote"
says "…and one after a cd, which this repository says nothing about" "$(refusal "cd /x && $pcmd" "$FX")" "Hand the user the exact command"
says "…and two pushes in one call, the second elsewhere" "$(refusal "$pcmd && git -C /x push" "$FX")" "Hand the user the exact command"
mkdir -p "$TMP/norepo"
says "…and one from outside any repository" "$(GIT_CEILING_DIRECTORIES="$TMP" refusal "$pcmd" "$TMP/norepo")" "Hand the user the exact command"
payload "$pcmd" "$FX" "$TMP/p-nr.json"
says "RED: the repository asked is the session's, not the hook's own directory" "$(cd "$TMP/norepo" && bash "$HOOK" < "$TMP/p-nr.json" 2>&1)" "has no remote"
( cd "$FX" && git remote add origin https://example.com/x.git )
says "…and a plain one where a remote is" "$(refusal "$pcmd" "$FX")" "Hand the user the exact command"
( cd "$FX" && git remote remove origin )

# ---------------------------------------------------------------------------
printf '\nthe command matcher: every case in scripts/test-git-guard-hook.py\n'
# ---------------------------------------------------------------------------
# The table was written with the matcher and run by hand only: no gate called
# it. On 2026-09-26 the 23 cases added to it were red on the matcher of the
# time — `git -C <dir> commit`, `bash -c 'git commit'`, a commit after a
# here-string (Sidetrack #18, docs/tasks/crystal-wake/workitem.md).
CASES_OUT=$(python3 "$REPO_ROOT/scripts/test-git-guard-hook.py" 2>&1); RC=$?
n=$(printf '%s\n' "$CASES_OUT" | grep -cE '✓|✗')
if [ "$n" -ge 160 ]; then ok "canary: the table ran ($n cases)"
else bad "canary: the table ran" "only $n cases — the table was cut or did not load"; fi
if [ "$RC" = 0 ]; then ok "RED: every case in the table holds"
else bad "RED: every case in the table holds" "$(printf '%s\n' "$CASES_OUT" | grep -A1 '✗' | head -20)"; fi

printf '\ngit-guard-hook: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
