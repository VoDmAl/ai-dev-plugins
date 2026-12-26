#!/bin/bash
# crystal-lint-bash.test.sh — `crystal-lint.sh --bash-hook`, PostToolUse on
# Bash: a workitem a shell command changed is checked against HEAD after the
# fact, by the rules the write gates apply to Write, Edit and MultiEdit.
#
# Field case (late-grow DL #6, Sidetrack #3, 2026-10-25): seven of nine sessions
# looked at closely wrote their workitem with `python3 - <<EOF … write_text`,
# `open(p,'w')` or `sed -i`, one of them flipping `status: in-progress` to
# `done` that way. crystal-completion-guard and the canon gate hold the three
# write tools only, so none of it was checked before the commit — and only
# where a pre-commit gate is wired. Letters had the same side door, closed by
# looking at the disk after the command (comms-sent-check, outgoing-ladder DL #6).
#
# What this file holds:
#   - the three rules on a workitem new to git: the canon, an open sidetrack
#     without a checkbox, a terminal status with obligations left;
#   - a clean workitem, a command that names no workitem (no process at all),
#     another tool, a directory outside git, crystal off: silence;
#   - against HEAD: only what the change brought — an unchanged file, a prose
#     edit, an old Decision Log entry are not named, a new one without its
#     fields is, and so is a flip to done;
#   - only a file whose last change fell inside a shell command of this session:
#     this one, or an earlier one the hook never checked — not a read, not a
#     Write or Edit, not another session between the calls.
#
# No commit anywhere: the HEAD cases borrow a commit of this repository through
# objects/info/alternates, as tests/docs-pairs.test.sh does.
#
# Run: bash tests/crystal-lint-bash.test.sh   (exit 0 = all pass)
#
# @see plugins/vdm/scripts/crystal-lint.sh (--bash-hook)

set -u
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LINT="${CRYSTAL_LINT:-$REPO_ROOT/plugins/vdm/scripts/crystal-lint.sh}"
# A workitem that holds the canon, at a commit of this repository: the donor
# for every fixture below, and the HEAD the borrowed fixture points at.
DONOR_SHA=5090caf
DONOR_PATH=docs/tasks/late-grow/workitem.md

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/      /'; }
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$2], got [$3]"; fi; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3"$'\n'"${2:0:600}" ;; esac; }
says_not() {
  [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there"; return; }
  case "$2" in *"$3"*) bad "$1" "output should not mention: $3"$'\n'"${2:0:600}" ;; *) ok "$1" ;; esac
}

command -v python3 >/dev/null 2>&1 || { printf 'needs python3 — 0 assertions\n'; exit 0; }
DONOR=$(git -C "$REPO_ROOT" show "$DONOR_SHA:$DONOR_PATH" 2>/dev/null)
if [ -z "$DONOR" ]; then
  printf '  ✗ the donor %s:%s is not in this clone — every case below would pass against nothing\n\n0 passed, 1 failed\n' "$DONOR_SHA" "$DONOR_PATH"
  exit 1
fi

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t crystallintbash)
TMP=$(cd "$TMP" && pwd -P)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME"

# The git journal sits outside every fixture.
SHIM="$TMP/shim"; mkdir -p "$SHIM"
REAL_GIT=$(type -P git)
cat >"$SHIM/git" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >>"$TMP/git.log"
exec "$REAL_GIT" "\$@"
EOF
REAL_PY=$(type -P python3)
cat >"$SHIM/python3" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >>"$TMP/py.log"
exec "$REAL_PY" "\$@"
EOF
chmod +x "$SHIM/git" "$SHIM/python3"

# hook <cwd> <tool> <command> — the way the harness calls a PostToolUse hook.
# Prints "<exit>|<stderr>".
hook() {
  local payload err rc
  payload=$(python3 -c 'import json,sys; print(json.dumps({"session_id":"t","hook_event_name":"PostToolUse","tool_name":sys.argv[1],"tool_input":{"command":sys.argv[2]},"tool_response":{"stdout":""}}))' "$2" "$3")
  rm -f "$TMP/git.log" "$TMP/py.log"
  err=$( { cd "$1" && printf '%s' "$payload" | PATH="${HOOK_SHIM:-$SHIM}:$PATH" bash "$LINT" --bash-hook 2>&1 >/dev/null; } ); rc=$?
  printf '%s|%s' "$rc" "$err"
}
rc_of()  { printf '%s' "${1%%|*}"; }
err_of() { printf '%s' "${1#*|}"; }

PY=$'python3 - <<\'EOF\'\np=\'docs/tasks/demo/workitem.md\'\ns=open(p).read()\nopen(p,\'w\').write(s)\nEOF'

# fresh <dir> — a repository without a commit, the donor as a new workitem.
fresh() {
  mkdir -p "$1/docs/tasks/demo"
  git -C "$1" init -q
  printf '%s\n' "$DONOR" >"$1/docs/tasks/demo/workitem.md"
  git -C "$1" add -A
}

echo "== a workitem new to git, changed by a shell command =="
F="$TMP/clean"; fresh "$F"
out=$(hook "$F" Bash "$PY")
eq "a workitem that holds the canon → silence" "0|" "$out"

F="$TMP/done"; fresh "$F"
sed -i.bak 's/^status: in-progress$/status: done/' "$F/docs/tasks/demo/workitem.md"; rm -f "$F/docs/tasks/demo/workitem.md.bak"
out=$(hook "$F" Bash "sed -i '' 's/^status: in-progress\$/status: done/' docs/tasks/demo/workitem.md")
eq "RED: flipped to done with open items → named (exit 2)" "2" "$(rc_of "$out")"
says "…with the obligations left" "$(err_of "$out")" "Unchecked items"
says "…and the word that it already happened" "$(err_of "$out")" "already on disk"

F="$TMP/offcanon"; fresh "$F"
python3 - "$F/docs/tasks/demo/workitem.md" <<'EOF'
import re, sys
p = sys.argv[1]; s = open(p, encoding='utf-8').read()
s = re.sub(r'\n## Текущая модель\n.*?(?=\n## )', '\n', s, flags=re.S)
open(p, 'w', encoding='utf-8').write(s)
EOF
out=$(hook "$F" Bash "$PY")
eq "RED: a required section dropped → named (exit 2)" "2" "$(rc_of "$out")"
says "…by the canon" "$(err_of "$out")" "Текущая модель"

F="$TMP/orphan"; fresh "$F"
python3 - "$F/docs/tasks/demo/workitem.md" <<'EOF'
import sys
p = sys.argv[1]; s = open(p, encoding='utf-8').read()
s = s.replace('\n## Next actions', '\n### #3. A card with no checkbox\n\n**Возникло в:** DL #5\n**Описание:** x\n\n**Status:** open\n\n## Next actions', 1)
open(p, 'w', encoding='utf-8').write(s)
EOF
out=$(hook "$F" Bash "$PY")
eq "RED: an open sidetrack without a checkbox → named (exit 2)" "2" "$(rc_of "$out")"
says "…by its number" "$(err_of "$out")" "#3. A card with no checkbox"

echo "== a workitem the repository keeps out of git =="
# In neither `diff-index` nor `ls-files --others --exclude-standard`: flipped to
# done by `sed -i`, it went unchecked (crystal-roots-git-excluded, Sidetrack #1).
F="$TMP/excluded"; mkdir -p "$F/docs/tasks/demo"; git -C "$F" init -q
printf '/docs/tasks/\n' >>"$F/.git/info/exclude"
printf '%s\n' "$DONOR" >"$F/docs/tasks/demo/workitem.md"
out=$(hook "$F" Bash "$PY")
eq "excluded and in order → silence" "0|" "$out"
sed -i.bak 's/^status: in-progress$/status: done/' "$F/docs/tasks/demo/workitem.md"; rm -f "$F/docs/tasks/demo/workitem.md.bak"
out=$(hook "$F" Bash "sed -i '' 's/^status: in-progress\$/status: done/' docs/tasks/demo/workitem.md")
eq "RED: excluded, flipped to done with open items → named (exit 2)" "2" "$(rc_of "$out")"
says "…by its path" "$(err_of "$out")" "── docs/tasks/demo/workitem.md"
says "…with the obligations left" "$(err_of "$out")" "Unchecked items"

echo "== silence =="
F="$TMP/other"; fresh "$F"
sed -i.bak 's/^status: in-progress$/status: done/' "$F/docs/tasks/demo/workitem.md"; rm -f "$F/docs/tasks/demo/workitem.md.bak"
out=$(hook "$F" Bash "ls -la && git status --short")
eq "RED-guard: a command that names no workitem → silence, though one is broken" "0|" "$out"
eq "…and not one process for it" "0" "$(grep -c . "$TMP/git.log" 2>/dev/null || echo 0)"
eq "another tool (the --hook mode's) → silence" "0|" "$(hook "$F" Write "docs/tasks/demo/workitem.md")"
N="$TMP/nogit"; mkdir -p "$N/docs/tasks/demo"; printf '%s\n' "$DONOR" | sed 's/^status: in-progress$/status: done/' >"$N/docs/tasks/demo/workitem.md"
eq "outside a git work tree → silence" "0|" "$(hook "$N" Bash "$PY")"
mkdir -p "$F/.claude"; printf '{"crystal":{"enabled":false}}\n' >"$F/.claude/vdm-plugins.json"
eq "crystal off → silence" "0|" "$(hook "$F" Bash "$PY")"

echo "== against HEAD: only what the change brought =="
B="$TMP/borrowed"; mkdir -p "$B"; git -C "$B" init -q
git -C "$REPO_ROOT" rev-parse --git-path objects | ( cd "$REPO_ROOT" && xargs -I{} sh -c 'cd "{}" && pwd' ) \
  >"$B/.git/objects/info/alternates"
full=$(git -C "$REPO_ROOT" rev-parse "$DONOR_SHA")
( cd "$B" && git update-ref refs/heads/main "$full" && git symbolic-ref HEAD refs/heads/main \
    && git read-tree HEAD && git checkout-index -f -- "$DONOR_PATH" ) >/dev/null 2>&1
W="$B/$DONOR_PATH"
if [ -f "$W" ]; then ok "the borrowed fixture: HEAD at $DONOR_SHA, the workitem checked out"
else bad "the borrowed fixture: HEAD at $DONOR_SHA, the workitem checked out"; fi
LG=$'python3 - <<\'EOF\'\np=\'docs/tasks/late-grow/workitem.md\'\nopen(p,\'w\').write(open(p).read())\nEOF'

touch "$W"
eq "unchanged since HEAD, only touched → silence" "0|" "$(hook "$B" Bash "$LG")"
# Silence alone holds nothing here: the donor holds the canon, so a lint would
# be silent too. A committed workitem written under an older canon, rewritten
# byte for byte by a no-op `sed -i`, would not be — so the same bytes as HEAD
# are not linted at all.
eq "RED-guard: …and not linted" "0" "$(grep -c 'crystal-lint[.]py' "$TMP/py.log")"
eq "…while the check of what changed did run" "1" "$(grep -c 'crystal-lint-bash-wrote[.]py' "$TMP/py.log")"

python3 - "$W" <<'EOF'
import sys
p = sys.argv[1]; s = open(p, encoding='utf-8').read()
s = s.replace('## Назначение\n', '## Назначение\n\nОдна строка прозы, дописанная через python.\n', 1)
open(p, 'w', encoding='utf-8').write(s)
EOF
eq "a prose edit → silence: older Decision Log entries are not re-checked" "0|" "$(hook "$B" Bash "$LG")"

cp "$W" "$TMP/prose.md"
python3 - "$W" <<'EOF'
import sys
p = sys.argv[1]; s = open(p, encoding='utf-8').read()
s = s.replace('\n## Sidetracks', '\n### #6 / 2026-10-25 / Решение записано прозой\n\nБез полей.\n\n## Sidetracks', 1)
open(p, 'w', encoding='utf-8').write(s)
EOF
out=$(hook "$B" Bash "$LG")
eq "RED: a Decision Log entry added without its fields → named (exit 2)" "2" "$(rc_of "$out")"
says "…that entry" "$(err_of "$out")" "Решение записано прозой"
says "…under its real path" "$(err_of "$out")" "$DONOR_PATH"

cp "$TMP/prose.md" "$W"
sed -i.bak 's/^status: in-progress$/status: done/' "$W"; rm -f "$W.bak"
out=$(hook "$B" Bash "sed -i '' 's/^status: in-progress\$/status: done/' $DONOR_PATH")
eq "RED: flipped to done against HEAD → named (exit 2)" "2" "$(rc_of "$out")"
says "…with the obligations left" "$(err_of "$out")" "Unchecked items"

echo "== the way out names the cause (crystal-wake, Sidetrack #20) =="
# python3 is fine and the linter fails: a one-liner runs, a script does not.
BADPY="$TMP/badpy"; mkdir -p "$BADPY"
cat >"$BADPY/python3" <<EOF
#!/bin/bash
[ "\$1" = -c ] && exec "$REAL_PY" "\$@"
echo "ZeroDivisionError: boom" >&2
exit 3
EOF
chmod +x "$BADPY/python3"
C20="$TMP/cause"; fresh "$C20"
out=$(HOOK_SHIM="$BADPY" hook "$C20" Bash "$PY")
eq "the linter failed → exit 2" "2" "$(rc_of "$out")"
says "RED: …it is the gate" "$(err_of "$out")" "defect of the gate, not of this machine"
says "RED: …with the error" "$(err_of "$out")" "ZeroDivisionError: boom"
says_not "RED: …not «install»" "$(err_of "$out")" "install python3"

echo "== a Syncthing conflict copy beside the workitem =="
F="$TMP/copy"; fresh "$F"; CP="workitem.sync-conflict-20261103-143329-N223K43.md"
printf 'theirs\n' > "$F/docs/tasks/demo/$CP"
out=$(hook "$F" Bash "$PY")
eq "RED: a copy beside it → named (exit 2)" "2" "$(rc_of "$out")"
says "RED: …by its name" "$(err_of "$out")" "$CP"
rm -f "$F/docs/tasks/demo/$CP"
eq "…and with the copy gone, silence" "0|" "$(hook "$F" Bash "$PY")"

echo "== only what changed while a shell command ran (crystal-lint-bash-false-change) =="
# The harness's own shape, dumped by a hook on Claude Code 2.1.358: PostToolUse carries
# `tool_use_id`, `duration_ms` and `transcript_path`, and by then the transcript
# holds the call. The hook reads the start of the command there and compares it
# with the ctime of the file: no state of its own, and `cp -p` and `mv`, which
# keep an old mtime, are seen.
# The id is taken from the length of the transcript: the calls below run in `$( )`,
# where a counter would not outlive the call.
TR=""; CUR=""
next_id() { CUR="t$(grep -c "" "$TR")"; }
now_iso() { python3 -c 'import datetime as d; print(d.datetime.now(d.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3]+"Z")'; }
# tr_line <use|result> <id> <timestamp> <tool or true/false> <json input or text>
tr_line() {
  python3 - "$TR" "$@" <<'EOF'
import json, sys
tr, kind, i, ts, a, b = sys.argv[1:7]
if kind == "use":
    d = {"type": "assistant", "timestamp": ts, "message": {"content": [{"type": "tool_use", "id": i, "name": a, "input": json.loads(b)}]}}
else:
    d = {"type": "user", "timestamp": ts, "message": {"content": [{"type": "tool_result", "tool_use_id": i, "is_error": a == "true", "content": b}]}}
open(tr, "a", encoding="utf-8").write(json.dumps(d, ensure_ascii=False) + "\n")
EOF
}
cmd_json() { python3 -c 'import json,sys; print(json.dumps({"command": sys.argv[1]}))' "$1"; }
# begin <command> — the call as it stands in the transcript when the command starts.
begin() { next_id; tr_line use "$CUR" "$(now_iso)" Bash "$(cmd_json "$1")"; }
# finish <true|false> <output> — its result: the hook is over by then.
finish() { tr_line result "$CUR" "$(now_iso)" "$1" "$2"; }
# fire <dir> <command> [<transcript> [<duration_ms>]] — the hook at the end of the call.
fire() {
  local payload err rc
  payload=$(python3 -c 'import json,sys
d={"session_id":"t","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":sys.argv[1]},"tool_response":{"stdout":""},"tool_use_id":sys.argv[2],"transcript_path":sys.argv[3]}
if sys.argv[4]: d["duration_ms"]=int(sys.argv[4])
if sys.argv[5]: d["agent_id"]=sys.argv[5]
print(json.dumps(d))' "$2" "$CUR" "${3-$TR}" "${4:-}" "${AGENT:-}")
  err=$( { cd "$1" && printf '%s' "$payload" | bash "$LINT" --bash-hook 2>&1 >/dev/null; } ); rc=$?
  printf '%s|%s' "$rc" "$err"
}
# shell_call <dir> <command> — the command really runs between the two.
shell_call() {
  begin "$2"
  ( cd "$1" && bash -c "$2" ) >/dev/null 2>&1
  fire "$1" "$2"
  finish false "workitem"
}
# write_call <file> — a Write through the tool, whose own gates have reported on it.
write_call() {
  next_id
  tr_line use "$CUR" "$(now_iso)" Write "$(python3 -c 'import json,sys; print(json.dumps({"file_path": sys.argv[1]}))' "$1")"
  cat >"$1"
  tr_line result "$CUR" "$(now_iso)" false ok
}
DW=docs/tasks/demo/workitem.md
BROKEN=$(printf '%s\n' "$DONOR" | sed 's/^status: in-progress$/status: done/')
OK_THEN="sed -i.bak 's/^status: in-progress\$/status: done/' $DW; rm -f $DW.bak"

W1="$TMP/w1"; fresh "$W1"; TR="$TMP/w1.jsonl"; : >"$TR"
printf '%s\n' "$BROKEN" >"$W1/$DW"
for c in "cat $DW" "ls -la docs/tasks/demo" "git status --short # workitem"; do
  out=$(shell_call "$W1" "$c")
  eq "RED: a broken file nobody touches, a read-only command → silence: $c" "0|" "$out"
done
out=$(shell_call "$W1" "sed -i.bak 's/^created: .*/created: 2026-10-01/' $DW; rm -f $DW.bak")
eq "RED-guard: …and a write to that same file → named (exit 2)" "2" "$(rc_of "$out")"
says "RED: …changed while this command ran" "$(err_of "$out")" "$DW — changed while this command ran"
says_not "RED: …and not «a shell command changed»" "$(err_of "$out")" "A shell command changed"
says "…the author is not claimed" "$(err_of "$out")" "not the author"
out=$(shell_call "$W1" "cat $DW")
eq "RED: …and the next read does not repeat it" "0|" "$out"

printf '%s\n' "$BROKEN" | write_call "$W1/$DW"
out=$(shell_call "$W1" "cat $DW")
eq "RED: a fresh Write, then a read → silence (Sidetrack #2)" "0|" "$out"
# In one message with the Write: both calls stand in the transcript before
# either runs, so the call's own line is older than the written file.
begin "cat $DW"
printf '%s\n' "$BROKEN" | write_call "$W1/$DW"
out=$(fire "$W1" "cat $DW"); finish false workitem
eq "RED: …in one message with the Write → silence" "0|" "$out"

echo "== every way to write is seen =="
printf '%s\n' "$BROKEN" >"$TMP/old.md"; touch -t 202601010000 "$TMP/old.md"
out=$(shell_call "$W1" "cp -p '$TMP/old.md' $DW")
eq "RED-guard: cp -p, the mtime of January → named" "2" "$(rc_of "$out")"
cp -p "$TMP/old.md" "$TMP/old2.md"
out=$(shell_call "$W1" "mv '$TMP/old2.md' $DW")
eq "RED-guard: mv, the mtime of January → named" "2" "$(rc_of "$out")"
out=$(shell_call "$W1" "python3 -c \"p='$DW'; s=open(p).read(); open(p,'w').write(s)\"")
eq "RED-guard: python → named" "2" "$(rc_of "$out")"
# A long command that wrote at its start: the start is read, not guessed from now.
begin "long $DW"
python3 - "$TR" <<'EOF'
import json, sys
L = open(sys.argv[1], encoding="utf-8").read().splitlines()
d = json.loads(L[-1]); d["timestamp"] = "2026-01-01T00:00:00.000Z"; L[-1] = json.dumps(d)
open(sys.argv[1], "w", encoding="utf-8").write("\n".join(L) + "\n")
EOF
sleep 0.2; printf '%s\n' "$BROKEN" >"$W1/$DW"; sleep 0.2
out=$(fire "$W1" "long $DW" "$TR" 100); finish false workitem
eq "RED-guard: written long before the end of a long command → named" "2" "$(rc_of "$out")"

echo "== a write this hook could not check at its own time =="
W2="$TMP/w2"; fresh "$W2"; TR="$TMP/w2.jsonl"; : >"$TR"
begin "python3 transfer.py"; ( cd "$W2" && bash -c "$OK_THEN" ); finish false "moved 3 files"
out=$(shell_call "$W2" "cat $DW")
eq "RED-guard: a script that never says the word wrote it → the next command that does names it" "2" "$(rc_of "$out")"
says "RED: …as an earlier command's, by its text" "$(err_of "$out")" "python3 transfer.py"
eq "RED: …once" "0|" "$(shell_call "$W2" "cat $DW")"
begin "$OK_THEN; false"; ( cd "$W2" && printf '%s\n' "$DONOR" >"$DW" && bash -c "$OK_THEN" ); finish true "workitem: exit 1"
out=$(shell_call "$W2" "cat $DW")
eq "RED-guard: a command that wrote and failed gets no PostToolUse → named by the next" "2" "$(rc_of "$out")"
# Between two calls of this session the file is somebody else's.
begin "ls"; finish false "a"
sleep 0.05; printf '%s\n' "$BROKEN" >"$W2/$DW"; sleep 0.05
eq "RED: written between the calls, by someone else → silence" "0|" "$(shell_call "$W2" "cat $DW")"

echo "== without the transcript =="
printf '%s\n' "$BROKEN" >"$W2/$DW"
out=$(fire "$W2" "cat $DW" "$TMP/none.jsonl" 60000)
eq "no transcript: written within the duration → named" "2" "$(rc_of "$out")"
# Written anew: the slack is 5 s of clock, and under load the call above alone took them.
printf '%s\n' "$BROKEN" >"$W2/$DW"
out=$(fire "$W2" "cat $DW" "$TMP/none.jsonl" 0)
eq "RED-guard: …and in the seconds the hook itself took to start → named" "2" "$(rc_of "$out")"
out=$(fire "$W2" "cat $DW" "$TMP/none.jsonl")
eq "no transcript, no duration: written in the last five minutes → named" "2" "$(rc_of "$out")"
says "RED: …and only that is said" "$(err_of "$out")" "changed in the last five minutes"
sleep 5.3
eq "RED: no transcript: written before the duration → silence" "0|" "$(fire "$W2" "cat $DW" "$TMP/none.jsonl" 10)"
# A subagent has a transcript of its own beside the session's.
TR="$TMP/sess/subagents/agent-a1.jsonl"; mkdir -p "$TMP/sess/subagents"; : >"$TR"; : >"$TMP/sess.jsonl"
begin "write $DW"; sleep 0.05; printf '%s\n' "$BROKEN" >"$W2/$DW"
out=$(AGENT=a1 fire "$W2" "write $DW" "$TMP/sess.jsonl" 0); finish false workitem
says "a subagent's call: its own transcript is read" "$(err_of "$out")" "changed while this command ran:"

echo "== out of git: untracked and excluded =="
for kind in untracked excluded; do
  X="$TMP/x-$kind"; mkdir -p "$X/docs/tasks/demo"; TR="$TMP/x-$kind.jsonl"; : >"$TR"
  git -C "$X" init -q; [ "$kind" = excluded ] && printf '/docs/tasks/\n' >>"$X/.git/info/exclude"
  printf '%s\n' "$DONOR" | sed 's|^## Next actions$|### #3. An old card\n\n**Status:** open\n\n## Next actions|' >"$X/$DW"
  eq "RED: $kind, old violations, a read → silence" "0|" "$(shell_call "$X" "cat $DW")"
  out=$(shell_call "$X" "echo >> $DW")
  eq "$kind, a write → named" "2" "$(rc_of "$out")"
  says "RED: …the old card is not called new" "$(err_of "$out")" "HEAD has no version of this file"
done

printf '\ncrystal-lint-bash: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
