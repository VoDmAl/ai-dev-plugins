#!/bin/bash
# eval-tools.test.sh — what stands around the paid eval runs: the model they run on
# (scripts/eval-model.sh), the session-start line about a full run
# (scripts/eval-stamp-check.sh), the patterns graders name (scripts/eval-regrade.py) and
# the staging of a suite (scripts/eval-suite.sh). No agent runs here: `claude` is a stub.
#
# The findings (2026-12-27, queue 117). The runner's model was a line written by hand: the
# sessions had moved to the next model, and the check compared the line with the stamp and
# was silent. The owner answered the line with a partial run, and it went on asking. A
# grader that ended at `;` failed an agent for a title with one.
#
# The patterns themselves are held by evals/*/*/fixtures/quoted-*.jsonl (gate 15).
#
# Run: bash tests/eval-tools.test.sh   (exit 0 = all pass)

set -u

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

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected «$3», got «$2»"; fi; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "output did not mention: $3 — it was: ${2:0:300}" ;; esac; }
says_not() { [ -n "$2" ] || { bad "$1" "output is empty — absence proves nothing there; assert silence instead"; return; }; case "$2" in *"$3"*) bad "$1" "should NOT mention: $3" ;; *) ok "$1" ;; esac; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t evaltools)
TMP=$(cd "$TMP" && pwd -P)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

R="$TMP/repo"
mkdir -p "$R/scripts" "$R/evals/intercom/case-a/graders" "$R/evals/_lib" "$R/plugins/vdm/skills/intercom" \
  "$R/plugins/vdm/.claude-plugin" "$R/plugins/vdm/hooks" "$R/plugins/vdm-comms" "$TMP/bin" "$TMP/cfg"
cp "$REPO_ROOT"/scripts/eval-*.sh "$REPO_ROOT/scripts/eval-regrade.py" "$R/scripts/"
cp "$REPO_ROOT/evals/_lib/fixture.sh" "$R/evals/_lib/"
git init -q "$R"
export CLAUDE_CONFIG_DIR="$TMP/cfg"
export HOME="$TMP/home"; mkdir -p "$HOME"
D="$TMP/cfg/projects/$(printf '%s' "$R" | sed 's/[^A-Za-z0-9]/-/g')"
mkdir -p "$D"
# session <n> <model>… — a transcript whose turns ran on those models, the n-th by age.
session() {
  local n="$1" m; shift
  for m in "$@"; do printf '{"type":"assistant","message":{"model":"%s","content":[]}}\n' "$m"; done > "$D/s$n.jsonl"
  touch -t "$(printf '20261201%02d00' "$n")" "$D/s$n.jsonl"
}

echo "== eval-model =="
out=$(bash "$R/scripts/eval-model.sh"); rc=$?
eq "no transcript: nothing is guessed" "$rc:$out" "1:"
for i in 1 2 3; do session "$i" claude-old-1; done
for i in 4 5 6 7 8 9 10 11 12; do session "$i" claude-old-1 claude-new-2; done
session 13 claude-other-9
eq "the model most of the last ten sessions ended on, not the last one" "$(bash "$R/scripts/eval-model.sh")" "claude-new-2"
printf '{"type":"user","message":{"content":"\\"model\\":\\"claude-quoted-0\\""}}\n{"message":{"model":"<synthetic>"}}\n' >> "$D/s12.jsonl"
eq "a model quoted in a text, or a synthetic turn, is not a session's" "$(bash "$R/scripts/eval-model.sh")" "claude-new-2"

echo "== eval-stamp-check =="
printf '#!/bin/bash\necho "${STUB_CC:-2.1.400} (Claude Code)"\n' > "$TMP/bin/claude"; chmod +x "$TMP/bin/claude"
export PATH="$TMP/bin:$PATH"
head -c 10000 /dev/zero | tr '\0' x > "$R/plugins/vdm/skills/intercom/SKILL.md"
printf 'name: case-a\n' > "$R/evals/intercom/case-a/case.yaml"
stamp() { jq -n --arg m "$1" --argjson b "$2" '{date:"2026-12-02T00:00:00Z",rev:"x",model:$m,claude_version:"2.1.333",skill_bytes:$b,runs_per_case:3,cost_usd:3,cases:{"case-a":[1,1,1]}}' > "$R/evals/intercom/stamp.json"; }
answer() { jq -n --arg d "$1" --arg m "$2" --argjson b "$3" '{date:$d,answer:"every new case once",model:$m,claude_version:"2.1.400",skill_bytes:$b}' > "$R/evals/intercom/owner-answer.json"; }
line() { (cd "$R" && bash scripts/eval-stamp-check.sh); }
says "no stamp: due" "$(line)" "no full run is stamped yet"
stamp claude-new-2 10000
eq "stamped on what the sessions meet: silent" "$(line)" ""
stamp claude-old-1 10000
says "RED: the sessions moved to another model" "$(line)" "model claude-old-1 → claude-new-2"
stamp claude-new-2 7000
says "the core grew" "$(line)" "10000 bytes, stamped at 7000"
stamp claude-old-1 7000
answer 2026-12-20T00:00:00Z claude-new-2 10000
eq "RED: the owner answered at this very state: not asked again" "$(line)" ""
answer 2026-12-20T00:00:00Z claude-mid-1 10000
out=$(line)
says "the model moved on after the answer: asked" "$out" "model claude-mid-1 → claude-new-2"
says "…and the line says what was answered and when" "$out" "The owner answered this line on 2026-12-20: every new case once."
answer 2026-12-20T00:00:00Z claude-new-2 7000
says "the core grew after the answer: asked" "$(line)" "10000 bytes, at the owner's answer 7000"
answer 2026-12-20T00:00:00Z claude-new-2 10000
says "Claude Code's minor version moved after the answer: asked" "$(STUB_CC=2.2.1 line)" "Claude Code 2.1.400 → 2.2.1"
answer 2026-12-01T00:00:00Z claude-new-2 10000
out=$(line)
says "an answer older than the stamp covers nothing" "$out" "model claude-old-1 → claude-new-2"
says_not "…and is not quoted" "$out" "The owner answered"

echo "== eval-regrade: the patterns graders name =="
G="$R/evals/intercom/case-a/graders/waits.md"
grader() { printf -- '---\ntype: tool_used\ntool: Bash\ninput_match: "%s"\n---\n\nx\n' "$1" > "$G"; }
grader 'send[^|;&]*--waits'
out=$(cd "$R" && python3 scripts/eval-regrade.py --check --suite evals/intercom); rc=$?
eq "RED: a run up to a separator written by hand is refused" "$rc" 1
says "…with the names to write instead" "$out" "{{args}}"
grader 'send +{{q}}hop{{q}}{{args}}--waits'
out=$(cd "$R" && python3 scripts/eval-regrade.py --check --suite evals/intercom); rc=$?
eq "the named patterns pass" "$rc" 0

echo "== eval-suite: the staged copy =="
cat > "$TMP/bin/claude" <<'STUB'
#!/bin/bash
cat vdm/evals/case-a/graders/waits.md
echo "ARGS $*"
[ ! -e vdm/evals/case-a/judge ] || echo "JUDGE STAGED"
head -3 vdm/evals/case-a/scaffold.sh
STUB
printf '{"version":"0"}\n' > "$R/plugins/vdm/.claude-plugin/plugin.json"
printf '{"hooks":{}}\n' > "$R/plugins/vdm/hooks/hooks.json"
printf 'echo scaffold\n' > "$R/evals/intercom/case-a/scaffold.sh"
mkdir -p "$R/evals/intercom/case-a/judge"
out=$(bash "$R/scripts/eval-intercom.sh" worktree 2>&1)
says "the grader is staged with its patterns written out" "$out" "send +("
says_not "RED: no name is left for the harness" "$out" "{{"
says "the run goes on the sessions' model" "$out" "--model claude-new-2"
says "the shared fixture is in front of the scaffold" "$out" "# fixture.sh"
says_not "texts for the judge are not staged" "$out" "JUDGE STAGED"
says "--model on the line wins" "$(bash "$R/scripts/eval-suite.sh" intercom worktree --model claude-x-1 2>&1 | head -5)" "bytes, claude-x-1 →"
grader 'send +{{adress}}'
out=$(bash "$R/scripts/eval-suite.sh" intercom worktree 2>&1); rc=$?
eq "a misspelt name stops the run before it is paid for" "$rc" 1
says_not "…with no agent started" "$out" "ARGS"
out=$(bash "$R/scripts/eval-suite.sh" nosuch worktree 2>&1); rc=$?
eq "a suite that is not there: usage" "$rc" 2
rm -r "$D"
out=$(bash "$R/scripts/eval-suite.sh" intercom worktree 2>&1); rc=$?
eq "no model known: refused, not guessed" "$rc" 2
says "…naming the flag" "$out" "--model <id>"

echo
printf 'eval-tools: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
