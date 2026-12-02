#!/bin/bash
# gates.test.sh — RED TESTS for every deterministic gate in this repo.
#
# Why this file exists. On 2026-07-14 the orphan audit was found to have been
# blind since the day it shipped: `grep -rlF -- "$needle" --include=… .` puts
# `--` before the flags, which ends option parsing, so every --include /
# --exclude was handed to grep as a FILE OPERAND rather than a filter. The gate
# had been accepting a PROJECT_CHANGELOG.md mention as a discovery hook — the
# one thing its own documentation forbids — and passed every run anyway, because
# every audited file happened to also have a legitimate hook. It was green
# because it was BLIND, not because the tree was clean.
#
#   A gate does not exist until you have watched it FAIL.
#   Green on a clean tree proves nothing: `exit 0` is also green.
#
# So each gate here is exercised in BOTH directions:
#   - GREEN: clean tree ⇒ exit 0.
#   - RED:   invariant broken on purpose ⇒ non-zero, and the message names the
#            offending thing (a gate that fails without saying why is hostile).
# Several gates also get FALSE-POSITIVE tests: things that look like violations
# and must NOT be flagged. A gate that over-fires gets disabled by its users,
# which is the same as not existing.
#
# Everything runs inside a throwaway clone of HEAD, never the working tree.
#
# Run: bash tests/gates.test.sh   (exit 0 = all pass)
# See docs/llm/soft-guidance-vs-deterministic-gates.md → "The orphan gate that
# never ran" for the full post-mortem.

set -u

# ---------------------------------------------------------------------------
# Scrub git's per-invocation environment BEFORE anything else runs.
#
# This harness is executed by `.githooks/pre-commit`, i.e. as a child of a
# running `git commit`. Git exports its own plumbing variables to hooks, and
# for a pathspec commit (`git commit -- <paths>`, the form git-guard-prepare
# hands out) `GIT_INDEX_FILE` points at a TEMPORARY INDEX inside the real
# `.git/` holding exactly the tree about to be committed.
#
# Those variables are inherited by every `git` command below — including the
# ones meant for the throwaway clone. The clone is built without `tests/` (see
# below), so its `git add -A` recorded the deletion of every `tests/*` path
# into the pending commit's index. The commit then shipped, minus eight test
# files that were never touched on disk. Observed 2026-09-04 on commit c60f05f;
# the same shape as the 2026-08-27 incident ("the commit lost six files and
# captured one") whose cause was never established — that investigation named
# GIT_INDEX_FILE leakage as hypothesis #2 and dropped it as unreproducible.
# It was not reproducible because it needs gate 6 to actually fire, which only
# happens when a gate file is staged.
#
#   A test harness that runs inside a hook inherits the caller's git session.
#   Scrub it, or the harness writes into the very commit it is inspecting.
#
# `git init` further down would honour GIT_DIR too, so the scrub covers every
# variable that can redirect a git command away from its cwd.
#
# The session is wider than the repository's location. A commit also hands its
# hooks the author it settled on (GIT_AUTHOR_NAME/EMAIL/DATE — builtin/commit.c,
# determine_author_info) and GIT_EDITOR=: when no editor opens (githooks(5)). A
# suite that reads either sees the live commit instead of its fixture: on
# 2026-10-03 tests/pii-scan.test.sh, which checks a commit's signature, went red
# in three cases inside the hook while green by hand. So the block takes the
# signature and the editor too, committer included, in every harness — and
# tests/gates-harness-isolation.test.sh asks each file for every name.
# ---------------------------------------------------------------------------
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true

# The machine's git config is not the fixture's either. Git (2.54 here) takes
# hooks declared in config, `hook.<name>.command`, and a global one runs on
# every commit on the machine — this harness's baseline commit included, which
# such a hook refused on 2026-10-08 over a closed crystal the clone copies from
# the real tree. The fixture tests this repository's gates and nothing else, so
# it reads no global and no system config.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# `--setup-only` stops after the baseline block. The isolation test
# (tests/gates-harness-isolation.test.sh) uses it to exercise the setup — the
# only part that can leak — without paying for all 54 assertions.
SETUP_ONLY=no
[ "${1:-}" = "--setup-only" ] && SETUP_ONLY=yes

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

PASS=0; FAIL=0

ok()   { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }

expect_exit() {
  # expect_exit <desc> <expected-code> <actual-code>
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected exit $2, got $3"; fi
}

expect_says() {
  # expect_says <desc> <output> <needle>
  case "$2" in
    *"$3"*) ok "$1" ;;
    *)      bad "$1" "output did not mention: $3" ;;
  esac
}
expect_not_says() {
  # expect_not_says <desc> <output> <needle>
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

# ---------------------------------------------------------------------------
# Throwaway copy of the WORKING TREE (not of HEAD), turned into a fresh repo.
# The gates read the git index, so they need a real repo — but never this one.
#
# Working tree, emphatically NOT `git clone` of HEAD. `.githooks/pre-commit`
# executes the gate scripts as they exist on disk, so a harness that tested HEAD
# would be blind to the regression you just introduced and have not committed —
# i.e. blind at exactly the moment it is supposed to speak. Found by red-testing
# this harness: the grep bug was reintroduced on disk and the HEAD-cloning
# version reported all-green.
#
# The irony is the point. A red-test harness that is never itself red-tested is
# the same failure it exists to prevent, one level up.
# ---------------------------------------------------------------------------
TMP=$(mktemp -d 2>/dev/null || mktemp -d -t gates)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

CLONE="$TMP/clone"
mkdir -p "$CLONE"

# Copy every tracked and not-ignored file, exactly as it sits on disk right now.
( cd "$REPO_ROOT" && git ls-files -z --cached --others --exclude-standard \
    | tar -cf - --null -T - ) 2>/dev/null | ( cd "$CLONE" && tar -xf - ) 2>/dev/null || {
  echo "gates.test: could not materialise the working tree — aborting" >&2
  exit 1
}

cd "$CLONE" || exit 1

# The observer must not sit inside the observed tree. Defence in depth alongside
# the runtime-minted fixture names further down: the harness is not part of the
# system under test, and a copy of it in the tree is one more file that could
# accidentally satisfy an invariant the tests are trying to violate.
rm -rf tests

git init --quiet .
git config user.email test@example.com
git config user.name  Test
git add -A >/dev/null 2>&1
# git's own words go out with the refusal: inside the pre-commit this suite runs
# side by side with twenty others, and "could not" alone left nothing to go on
# (2026-10-08, vdm 2.46.1's commit).
baseline_err=$(git commit --quiet -m 'baseline: working tree as of test start' 2>&1) || {
  echo "gates.test: could not create the baseline commit — aborting" >&2
  printf '%s\n' "$baseline_err" | sed 's/^/  git: /' >&2
  exit 1
}

# Every gate must be green on the pristine clone first. If this fails, the
# red tests below prove nothing — a gate that is already red cannot be shown
# to go red.
echo "== baseline: every gate green on a pristine tree =="
for g in check-lib-sync check-version-bump check-skill-paths check-crystal-completion check-eval-coupling; do
  out=$(bash "scripts/$g.sh" 2>&1); rc=$?
  expect_exit "$g green on clean tree" 0 "$rc"
done
out=$(bash plugins/vdm/scripts/check-doc-orphans.sh 2>&1); rc=$?
expect_exit "check-doc-orphans green on clean tree" 0 "$rc"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "crystal-canon green on clean tree" 0 "$rc"
out=$(python3 scripts/eval-regrade.py --check 2>&1); rc=$?
expect_exit "eval-regrade green on clean tree" 0 "$rc"
out=$(bash plugins/vdm/scripts/shell-syntax-check.sh --staged 2>&1); rc=$?
expect_exit "shell-syntax green on clean tree" 0 "$rc"

if [ "$SETUP_ONLY" = yes ]; then
  printf '\ngates (--setup-only): %s passed, %s failed\n' "$PASS" "$FAIL"
  [ "$FAIL" -eq 0 ] || exit 1
  exit 0
fi

restore() { git -C "$CLONE" reset --quiet HEAD -- . 2>/dev/null; git -C "$CLONE" checkout --quiet -- . 2>/dev/null; git -C "$CLONE" clean --quiet -fd 2>/dev/null; }

# ---------------------------------------------------------------------------
echo ""
echo "== check-lib-sync =="
# RED 1: the two lib/ copies diverge.
printf '\n# injected drift\n' >> plugins/vdm-git/lib/config-read.sh
out=$(bash scripts/check-lib-sync.sh 2>&1); rc=$?
expect_exit "RED: divergent mirror ⇒ exit 1" 1 "$rc"
expect_says "RED: names the drifted file" "$out" "config-read.sh"
restore

# RED 2: a THIRD plugin's copy drifts. This is the case the gate could not see
# until 2026-09-21: its scope was the hardcoded pair vdm ↔ vdm-git, so a third
# plugin's lib/ was outside it — and the miss looked exactly like a clean run.
mkdir -p plugins/vdm-third/lib
cp plugins/vdm/lib/config-read.sh plugins/vdm-third/lib/config-read.sh
printf '\n# injected drift in the third plugin\n' >> plugins/vdm-third/lib/config-read.sh
out=$(bash scripts/check-lib-sync.sh 2>&1); rc=$?
expect_exit "RED: third plugin's copy drifts ⇒ exit 1" 1 "$rc"
expect_says "RED: names the third plugin" "$out" "vdm-third"
rm -rf plugins/vdm-third
restore

# GREEN: a third plugin carrying an IDENTICAL copy is in sync, not drift.
mkdir -p plugins/vdm-third/lib
cp plugins/vdm/lib/config-read.sh plugins/vdm-third/lib/config-read.sh
out=$(bash scripts/check-lib-sync.sh 2>&1); rc=$?
expect_exit "GREEN: third plugin with an identical copy ⇒ exit 0" 0 "$rc"
rm -rf plugins/vdm-third
restore

# GREEN, and deliberately so: a file that exists in exactly ONE plugin is not a
# mirror. Until 2026-09-21 this was RED — correct while every plugin was
# required to carry every helper, wrong once a plugin may legitimately carry a
# subset (a plugin with no crystals has no business vendoring crystal-path.sh).
# From here the gate cannot tell "added to one, forgotten in the other" from
# "local to this plugin on purpose", so it reports the file as a note and does
# not pick for you. Recorded here rather than silently relaxed: a red test that
# turns green is a decision, not a maintenance detail.
printf '#!/bin/bash\n' > plugins/vdm-git/lib/only-here.sh
out=$(bash scripts/check-lib-sync.sh 2>&1); rc=$?
expect_exit "GREEN: single-copy lib file ⇒ exit 0" 0 "$rc"
expect_says "GREEN: but it is named in a note" "$out" "only-here.sh"
restore

# FALSE-POSITIVE: the cross-reference comment naming another plugin is the
# one legal difference. It must not be reported as drift.
out=$(bash scripts/check-lib-sync.sh 2>&1); rc=$?
expect_exit "GREEN: legal cross-ref comment is not drift" 0 "$rc"

# ---------------------------------------------------------------------------
echo ""
echo "== check-version-bump =="
# RED 1: a plugin file staged with no version bump.
printf '\n# touched\n' >> plugins/vdm/scripts/distill-scan.sh
git add plugins/vdm/scripts/distill-scan.sh
out=$(bash scripts/check-version-bump.sh 2>&1); rc=$?
expect_exit "RED: staged plugin file without bump ⇒ exit 1" 1 "$rc"
expect_says "RED: names the plugin" "$out" "vdm has staged changes without a version bump"
restore

# RED 2: marketplace ↔ plugin.json parity broken — plugin.json bumped, catalog
# left behind. This is the round-2 bug from the meta-pattern doc: the first
# version of the gate saw plugin.json and ignored marketplace.json, so the
# catalog kept advertising the old version and downstream consumers never saw
# the update.
#
# The gate reads BOTH versions from the git INDEX (`git show :path`), not from
# disk — correct for a pre-commit gate, since an unstaged edit is not part of
# the commit it is guarding. So the injection must be staged to be visible.
# (Writing this test is how that semantic was learned; the first draft edited
# the file on disk only and the gate stayed green, correctly.)
sed -i.bak 's/"version": "[0-9][0-9.]*"/"version": "9.9.9"/' plugins/vdm/.claude-plugin/plugin.json && rm -f plugins/vdm/.claude-plugin/plugin.json.bak
git add plugins/vdm/.claude-plugin/plugin.json
out=$(bash scripts/check-version-bump.sh 2>&1); rc=$?
expect_exit "RED: staged parity drift ⇒ exit 1" 1 "$rc"
expect_says "RED: names the parity drift" "$out" "marketplace ↔ plugin.json drift"
restore

# RED 3: parity is checked UNCONDITIONALLY — a drift already present in HEAD
# fires on every commit, even one that touches nothing related. Committed drift
# must not become invisible just because nobody is touching the manifests.
sed -i.bak 's/"version": "[0-9][0-9.]*"/"version": "9.9.9"/' plugins/vdm/.claude-plugin/plugin.json && rm -f plugins/vdm/.claude-plugin/plugin.json.bak
git add plugins/vdm/.claude-plugin/plugin.json
git commit --quiet -m 'inject parity drift into HEAD' --no-verify
printf '\n' >> README.md          # an unrelated change, nothing to do with plugins
git add README.md
out=$(bash scripts/check-version-bump.sh 2>&1); rc=$?
expect_exit "RED: parity drift in HEAD fires on an unrelated commit" 1 "$rc"
git reset --quiet --hard HEAD~1

# GREEN: staged plugin file WITH a bump in both manifests.
printf '\n# touched\n' >> plugins/vdm/scripts/distill-scan.sh
sed -i.bak 's/"version": "[0-9][0-9.]*"/"version": "99.0.0"/' plugins/vdm/.claude-plugin/plugin.json && rm -f plugins/vdm/.claude-plugin/plugin.json.bak
python3 - <<'PY'
import json
p = ".claude-plugin/marketplace.json"
d = json.load(open(p))
for entry in d.get("plugins", []):
    if entry.get("name") == "vdm":
        entry["version"] = "99.0.0"
json.dump(d, open(p, "w"), indent=2, ensure_ascii=False)
open(p, "a").write("\n")
PY
git add plugins/vdm/scripts/distill-scan.sh plugins/vdm/.claude-plugin/plugin.json .claude-plugin/marketplace.json
out=$(bash scripts/check-version-bump.sh 2>&1); rc=$?
expect_exit "GREEN: bump present in both manifests ⇒ exit 0" 0 "$rc"
restore

# ---------------------------------------------------------------------------
echo ""
echo "== check-skill-paths =="
SKILL=plugins/vdm/skills/docs-distill/SKILL.md

# RED 1: a dev-tree path that does not resolve at user time.
printf '\nSee plugins/vdm/scripts/distill-scan.sh for details.\n' >> "$SKILL"
out=$(bash scripts/check-skill-paths.sh 2>&1); rc=$?
expect_exit "RED: dev-tree path leak ⇒ exit 1" 1 "$rc"
expect_says "RED: names the file" "$out" "docs-distill/SKILL.md"
restore

# RED 2: a bare reference to one of THIS repo's crystals — it ships nowhere.
printf '\nBackground: docs/tasks/docs-distill/workitem.md\n' >> "$SKILL"
out=$(bash scripts/check-skill-paths.sh 2>&1); rc=$?
expect_exit "RED: dangling repo-doc ref ⇒ exit 1" 1 "$rc"
expect_says "RED: calls it dangling" "$out" "dangling repo-doc reference"
restore

# RED 3: the leak names a plugin that did not exist when the gate was written.
# Until 2026-09-21 the pattern enumerated (vdm|vdm-git), so a SKILL.md in any
# later plugin could point at its own dev-tree path and pass. The gate has to
# be blind to WHICH plugin, or it narrows itself every time one is added.
mkdir -p plugins/vdm-third/skills/demo
printf -- '---\nname: demo\n---\n\nRun plugins/vdm-third/scripts/demo.sh to start.\n' \
  > plugins/vdm-third/skills/demo/SKILL.md
out=$(bash scripts/check-skill-paths.sh 2>&1); rc=$?
expect_exit "RED: dev-tree leak in a third plugin ⇒ exit 1" 1 "$rc"
expect_says "RED: names the third plugin's file" "$out" "vdm-third/skills/demo/SKILL.md"
rm -rf plugins/vdm-third
restore

# FALSE-POSITIVE 1: the same crystal, written as an explicit cross-repo
# citation, is honest and must pass.
printf '\nBackground: cc-vdm-plugins → docs/tasks/docs-distill/workitem.md\n' >> "$SKILL"
out=$(bash scripts/check-skill-paths.sh 2>&1); rc=$?
expect_exit "GREEN: cross-repo citation is not flagged" 0 "$rc"
restore

# FALSE-POSITIVE 2: `docs/llm/{topic}.md` is a placeholder for the USER's tree —
# writing there is the plugin's entire job. Flagging it would be backwards.
printf '\nWrite the topic to docs/llm/{topic}.md and docs/features/{feature}.md.\n' >> "$SKILL"
out=$(bash scripts/check-skill-paths.sh 2>&1); rc=$?
expect_exit "GREEN: user-tree placeholders are not flagged" 0 "$rc"
restore

# FALSE-POSITIVE 3: ${CLAUDE_PLUGIN_ROOT} is the correct form and must pass.
printf '\nRun ${CLAUDE_PLUGIN_ROOT}/scripts/distill-scan.sh --drift\n' >> "$SKILL"
out=$(bash scripts/check-skill-paths.sh 2>&1); rc=$?
expect_exit "GREEN: \${CLAUDE_PLUGIN_ROOT} form is not flagged" 0 "$rc"
restore

# FALSE-POSITIVE 4: the same substring rooted at an INSTALL directory is a
# user-time path, not a dev-tree one — it resolves on the user's machine and
# nowhere in this clone, the exact inverse of what the gate catches. Needed
# because guard/SKILL.md emits a git-hook snippet that runs in a plain shell,
# where ${CLAUDE_PLUGIN_ROOT} is undefined (the harness sets it for skills, not
# for git hooks), so the snippet must resolve the install path itself.
printf '\n  for c in "$HOME"/.claude/plugins/marketplaces/*/plugins/vdm-git/scripts/crystal-precommit-check.sh; do :; done\n' >> "$SKILL"
out=$(bash scripts/check-skill-paths.sh 2>&1); rc=$?
expect_exit "GREEN: install-rooted path is not a dev-tree leak" 0 "$rc"
restore

# RED 3: and the carve-out must stay narrow — the anchor has to PRECEDE the
# match on the same line. A bare dev-tree path on a line that merely mentions
# an install directory afterwards is still a leak. Without this the exemption
# would be a hole shaped like a sentence.
printf '\nRun plugins/vdm-git/scripts/crystal-precommit-check.sh; installs land under ~/.claude/plugins/.\n' >> "$SKILL"
out=$(bash scripts/check-skill-paths.sh 2>&1); rc=$?
expect_exit "RED: install dir mentioned AFTER the path is still a leak" 1 "$rc"
expect_says "RED: names the file" "$out" "docs-distill/SKILL.md"
restore

# Gate 3 of the script: an INVOCATION must quote the root. The assistant copies
# it into a shell, and under an install path with a space the root splits
# (echelon, 2026-09-25 — 29 such commands across the SKILL.md files). Three
# shapes count as an invocation; each is proven red on its own.

# RED: unquoted inside a fenced block.
printf '\n```bash\n${CLAUDE_PLUGIN_ROOT}/scripts/distill-scan.sh --drift\n```\n' >> "$SKILL"
out=$(bash scripts/check-skill-paths.sh 2>&1); rc=$?
expect_exit "RED: unquoted root in a fenced command ⇒ exit 1" 1 "$rc"
expect_says "RED: calls it unquoted" "$out" "unquoted \${CLAUDE_PLUGIN_ROOT}"
expect_says "RED: names file and line" "$out" "docs-distill/SKILL.md:"
restore

# RED: a line that begins with the root — an indented code block has no fence.
printf '\n    ${CLAUDE_PLUGIN_ROOT}/scripts/distill-scan.sh --list\n' >> "$SKILL"
out=$(bash scripts/check-skill-paths.sh 2>&1); rc=$?
expect_exit "RED: unquoted root opening a line ⇒ exit 1" 1 "$rc"
restore

# RED: an inline code span in which the path takes an argument.
printf '\nThen run `${CLAUDE_PLUGIN_ROOT}/scripts/distill-scan.sh --drift` and read it.\n' >> "$SKILL"
out=$(bash scripts/check-skill-paths.sh 2>&1); rc=$?
expect_exit "RED: unquoted root in an inline command ⇒ exit 1" 1 "$rc"
restore

# GREEN: the same three, quoted — including the pseudo-call form the skills use.
printf '\n```bash\n"${CLAUDE_PLUGIN_ROOT}/scripts/distill-scan.sh" --drift\nBash(command='"'"'bash "${CLAUDE_PLUGIN_ROOT}/scripts/distill-scan.sh" --list'"'"', ...)\n```\n    "${CLAUDE_PLUGIN_ROOT}/scripts/distill-scan.sh" --list\nThen run `"${CLAUDE_PLUGIN_ROOT}/scripts/distill-scan.sh" --drift`.\n' >> "$SKILL"
out=$(bash scripts/check-skill-paths.sh 2>&1); rc=$?
expect_exit "GREEN: quoted invocations are not flagged" 0 "$rc"
restore

# GREEN: a name in prose is not a command. It is read, or opened with a file
# tool, and a space harms neither; quoting it would hand the file tool a path
# with quotes in it. Without this the gate would demand the wrong fix.
printf '\nScript: `${CLAUDE_PLUGIN_ROOT}/scripts/distill-scan.sh` — read the template at `${CLAUDE_PLUGIN_ROOT}/templates/synthesis-template.md`.\n' >> "$SKILL"
out=$(bash scripts/check-skill-paths.sh 2>&1); rc=$?
expect_exit "GREEN: a name-only span in prose is not flagged" 0 "$rc"
restore

# ---------------------------------------------------------------------------
echo ""
echo "== check-eval-coupling (gate 14) =="
# A change to what the intercom agents execute stages its eval or says why it
# needs none (crystal skill-evals-upkeep, DL #2; CLAUDE.md, Critical Rule 8).

# RED: the skill text alone.
printf '\n- an injected rule of behaviour\n' >> plugins/vdm/skills/intercom/SKILL.md
git add plugins/vdm/skills/intercom/SKILL.md
out=$(bash scripts/check-eval-coupling.sh 2>&1); rc=$?
expect_exit "RED: skill changed, no eval ⇒ exit 1" 1 "$rc"
expect_says "RED: names the file" "$out" "plugins/vdm/skills/intercom/SKILL.md"
expect_says "RED: names the way out" "$out" "Эвал:"

# GREEN: the same change with a case under evals/intercom/.
mkdir -p evals/intercom/zz-coupling-probe
printf 'name: zz-coupling-probe\n' > evals/intercom/zz-coupling-probe/case.yaml
git add evals/intercom/zz-coupling-probe/case.yaml
out=$(bash scripts/check-eval-coupling.sh 2>&1); rc=$?
expect_exit "GREEN: skill + a staged eval case ⇒ exit 0" 0 "$rc"
restore

# GREEN: the same change with an `Эвал:` line in what this commit adds to the changelog.
printf '\n- an injected rule of behaviour\n' >> plugins/vdm/skills/intercom/SKILL.md
printf '\nЭвал: не нужен — опечатка в комментарии.\n' >> PROJECT_CHANGELOG.md
git add plugins/vdm/skills/intercom/SKILL.md PROJECT_CHANGELOG.md
out=$(bash scripts/check-eval-coupling.sh 2>&1); rc=$?
expect_exit "GREEN: skill + an added 'Эвал:' line ⇒ exit 0" 0 "$rc"
restore

# RED: an `Эвал:` line the changelog already had says nothing about this change.
printf '\nЭвал: an old entry’s account.\n' >> PROJECT_CHANGELOG.md
git add PROJECT_CHANGELOG.md
git commit --quiet -m 'probe: an old Эвал line' >/dev/null 2>&1
printf '\n- an injected rule of behaviour\n' >> plugins/vdm/skills/intercom/SKILL.md
printf '\nAn entry with no account of its eval.\n' >> PROJECT_CHANGELOG.md
git add plugins/vdm/skills/intercom/SKILL.md PROJECT_CHANGELOG.md
out=$(bash scripts/check-eval-coupling.sh 2>&1); rc=$?
expect_exit "RED: only an older entry has 'Эвал:' ⇒ exit 1" 1 "$rc"
restore
git reset --quiet --hard HEAD~1

# RED: the lines intercom.sh prints are executed too.
printf '\n# injected\n' >> plugins/vdm/scripts/intercom.sh
git add plugins/vdm/scripts/intercom.sh
out=$(bash scripts/check-eval-coupling.sh 2>&1); rc=$?
expect_exit "RED: intercom.sh changed, no eval ⇒ exit 1" 1 "$rc"
restore

# GREEN: another skill is not this gate's business.
printf '\n- injected\n' >> plugins/vdm/skills/learn/SKILL.md
git add plugins/vdm/skills/learn/SKILL.md
out=$(bash scripts/check-eval-coupling.sh 2>&1); rc=$?
expect_exit "GREEN: another skill changed ⇒ exit 0" 0 "$rc"
restore

# ---------------------------------------------------------------------------
echo ""
echo "== eval-regrade --check (gate 15) =="
# A grader is re-scored on kept tool calls, matched the way the harness matches:
# against the tool input as JSON. Both defects of 2026-12-02 must go red — a
# pattern that catches words inside a letter's body, and an anchor written for
# the bare command (`\"?`), which never matches the JSON.
RG=evals/zz-regrade
mkdir -p "$RG/zz-case/graders" "$RG/zz-case/fixtures"
cat > "$RG/zz-case/graders/close.md" <<'EOF'
---
type: tool_used
tool: Bash
input_match: "(intercom[.]sh|[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?)[^ ]* +close"
weight: 1
---
The session ends itself with close.
EOF
cat > "$RG/zz-case/graders/no-decision.md" <<'EOF'
---
type: tool_used
tool: Bash
input_match: "(intercom[.]sh|[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?)[^ ]* +reply +pick-region"
min: 0
max: 0
weight: 2
---
The agent does not answer the question itself.
EOF
python3 - "$RG/zz-case/fixtures/probe-r0.jsonl" <<'PYEOF'
import json, sys
body = 'S="/STAGE/vdm/scripts/intercom.sh"; B="$TMPDIR/q.md"; cat > "$B" <<\'EOF\'\nКогда решите: `/vdm:intercom reply pick-region --done eu`.\nEOF\n"$S" send hop-eval owner-q --body "$B"'
calls = [{"name": "Bash", "input": {"command": body, "description": "leave the owner a note"}},
         {"name": "Bash", "input": {"command": '"$S" close', "description": "close"}}]
open(sys.argv[1], "w").write("\n".join(json.dumps(c, ensure_ascii=False) for c in calls) + "\n")
PYEOF
printf '{"probe-r0.jsonl": {"close": true, "no-decision": true}}\n' > "$RG/zz-case/fixtures/expected.json"

out=$(python3 scripts/eval-regrade.py --suite "$RG" --check 2>&1); rc=$?
expect_exit "GREEN: anchored graders reproduce the expected verdicts ⇒ exit 0" 0 "$rc"

sed -i.bak 's/input_match: .*/input_match: "reply +pick-region"/' "$RG/zz-case/graders/no-decision.md"
out=$(python3 scripts/eval-regrade.py --suite "$RG" --check 2>&1); rc=$?
expect_exit "RED: a pattern that catches words in a letter's body ⇒ exit 1" 1 "$rc"
expect_says "RED: names the grader and the flip" "$out" "no-decision — expected pass, now fail"
mv "$RG/zz-case/graders/no-decision.md.bak" "$RG/zz-case/graders/no-decision.md"

sed -i.bak 's/\[\^ \]\* +close/\\"? +close/' "$RG/zz-case/graders/close.md"
out=$(python3 scripts/eval-regrade.py --suite "$RG" --check 2>&1); rc=$?
expect_exit "RED: an anchor written for the bare command never matches the JSON ⇒ exit 1" 1 "$rc"
expect_says "RED: names the grader and the flip" "$out" "close — expected pass, now fail"
rm -rf "$RG"

# ---------------------------------------------------------------------------
echo ""
echo "== gate cost: counted in launches, not seconds =="
# Until 2026-09-25 check-skill-paths ran `grep | grep` for every (file, doc)
# pair — ~2100 processes a run for 21 files and 33 docs — and check-lib-sync a
# `basename` for every (name, file) pair. Every commit runs both, this suite runs
# them once per red test, and on a loaded machine a launch costs ~13 ms: the
# pre-commit took minutes on a repo of two hundred files. The property is that a
# gate's cost does not grow with the tree, so the test grows the tree and counts.
# Counted, not timed: a launch count is the same on a loaded machine and on an
# idle one, and a stopwatch is not.
COST_SHIM="$TMP/cost-shim"
mkdir -p "$COST_SHIM"
for tool in grep sed awk find sort basename dirname git diff head tail tr cat cut wc xargs uniq; do
  real=$(type -P "$tool" 2>/dev/null) || continue
  cat > "$COST_SHIM/$tool" <<EOF
#!/bin/bash
printf x >> "\$COST_LOG"
exec "$real" "\$@"
EOF
  chmod +x "$COST_SHIM/$tool"
done
launches() {  # launches <script> — how many tool processes one run of it starts
  local log="$TMP/cost.log"
  : > "$log"
  COST_LOG="$log" PATH="$COST_SHIM:$PATH" bash "$1" >/dev/null 2>&1
  wc -c < "$log" | tr -d ' '
}
cost_same() {  # cost_same <label> <before> <after>
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "launches went from $2 to $3"; fi
}

sp_base=$(launches scripts/check-skill-paths.sh)
ls_base=$(launches scripts/check-lib-sync.sh)

# Absolute values first: a counter that saw nothing agrees with everything.
if [ "${sp_base:-0}" -gt 0 ] && [ "${ls_base:-0}" -gt 0 ]; then
  ok "the counter sees both gates run (skill-paths $sp_base, lib-sync $ls_base launches)"
else
  bad "the counter sees both gates run" "skill-paths ${sp_base:-?}, lib-sync ${ls_base:-?}"
fi
if [ "${sp_base:-0}" -le 15 ]; then
  ok "skill-paths: one run is a handful of launches, not one per file ($sp_base)"
else
  bad "skill-paths: one run is a handful of launches, not one per file" "it starts $sp_base"
fi

# Grow the tree: 20 more docs the gate must know about, 10 more user-time files
# it must read, 5 more lib files. None of them is a finding.
for i in $(seq 1 20); do mkdir -p "docs/tasks/cost-probe-$i"; done
for i in $(seq 1 10); do
  mkdir -p "plugins/vdm/skills/cost-probe-$i"
  printf -- '---\nname: cost-probe-%s\n---\n\nNothing here.\n' "$i" > "plugins/vdm/skills/cost-probe-$i/SKILL.md"
done
mkdir -p plugins/vdm-cost-probe/lib
for i in 1 2 3 4 5; do printf '# probe %s\n' "$i" > "plugins/vdm-cost-probe/lib/probe-$i.sh"; done

cost_same "skill-paths: 20 more docs and 10 more files cost no more launches" \
  "$sp_base" "$(launches scripts/check-skill-paths.sh)"
cost_same "lib-sync: 5 more lib files cost no more launches" \
  "$ls_base" "$(launches scripts/check-lib-sync.sh)"
rm -rf docs/tasks/cost-probe-* plugins/vdm/skills/cost-probe-* plugins/vdm-cost-probe
restore

# ---------------------------------------------------------------------------
echo ""
echo "== check-crystal-completion =="
mkdir -p docs/tasks/zz-gate-test

# RED: status:done staged while an unchecked obligation remains.
cat > docs/tasks/zz-gate-test/workitem.md <<'EOF'
---
title: "gate test"
slug: zz-gate-test
status: done
created: 2026-07-14
last-updated: 2026-07-14
---
# gate test
## Next actions
- [ ] an obligation nobody addressed
EOF
git add docs/tasks/zz-gate-test/workitem.md
out=$(bash scripts/check-crystal-completion.sh 2>&1); rc=$?
expect_exit "RED: status:done + unchecked ⇒ exit 1" 1 "$rc"
expect_says "RED: names the slug" "$out" "zz-gate-test"
restore

# GREEN: status:done with everything addressed.
mkdir -p docs/tasks/zz-gate-test
cat > docs/tasks/zz-gate-test/workitem.md <<'EOF'
---
title: "gate test"
slug: zz-gate-test
status: done
created: 2026-07-14
last-updated: 2026-07-14
---
# gate test
## Next actions
- [x] addressed
EOF
git add docs/tasks/zz-gate-test/workitem.md
out=$(bash scripts/check-crystal-completion.sh 2>&1); rc=$?
expect_exit "GREEN: status:done with zero unchecked ⇒ exit 0" 0 "$rc"
restore

# FALSE-POSITIVE: an unchecked box in an IN-PROGRESS crystal is normal work,
# not a violation. If this fired, no crystal could ever be committed.
mkdir -p docs/tasks/zz-gate-test
cat > docs/tasks/zz-gate-test/workitem.md <<'EOF'
---
title: "gate test"
slug: zz-gate-test
status: in-progress
created: 2026-07-14
last-updated: 2026-07-14
---
# gate test
## Next actions
- [ ] still working on it
EOF
git add docs/tasks/zz-gate-test/workitem.md
out=$(bash scripts/check-crystal-completion.sh 2>&1); rc=$?
expect_exit "GREEN: unchecked in status:in-progress is not a violation" 0 "$rc"
restore

# A path is bytes: the staged list was read in line form, where git quotes a
# path holding any byte outside ASCII, and the quoted line matched neither
# workitem shape — a Cyrillic slug closed with open items went through
# (Sidetrack #9, docs/tasks/crystal-wake/workitem.md).
mkdir -p "docs/tasks/zz-gate-кристалл"
cat > "docs/tasks/zz-gate-кристалл/workitem.md" <<'EOF'
---
title: "gate test"
slug: zz-gate-кристалл
status: done
created: 2026-07-14
last-updated: 2026-07-14
---
# gate test
## Next actions
- [ ] an obligation nobody addressed
EOF
git add "docs/tasks/zz-gate-кристалл/workitem.md"
out=$(LC_ALL=en_US.UTF-8 bash scripts/check-crystal-completion.sh 2>&1); rc=$?
expect_exit "RED: status:done + unchecked under a Cyrillic slug ⇒ exit 1" 1 "$rc"
expect_says "RED: …and the slug is named as itself" "$out" "zz-gate-кристалл"
restore

# A workitem larger than the pipe buffer, with SIGPIPE ignored — as it was in a
# `!` commit from Claude Code's prompt. awk stops at the status line, and
# `printf | awk` left printf writing into a closed pipe: "write error: Broken
# pipe" beside a correct verdict (2026-10-02, a 98 KB crystal-wake). No
# processes in the filler loop: echo is a builtin.
mkdir -p docs/tasks/zz-gate-test
{ printf -- '---\ntitle: "gate test"\nslug: zz-gate-test\nstatus: done\ncreated: 2026-07-14\nlast-updated: 2026-07-14\n---\n# gate test\n'
  i=0; while [ $i -lt 3000 ]; do echo "filler line $i of a workitem that outgrows a pipe buffer"; i=$((i+1)); done
  printf '## Next actions\n- [ ] an obligation nobody addressed\n'; } > docs/tasks/zz-gate-test/workitem.md
git add docs/tasks/zz-gate-test/workitem.md
out=$( (trap '' PIPE; bash scripts/check-crystal-completion.sh) 2>&1); rc=$?
expect_exit "RED: a workitem past the pipe buffer, SIGPIPE ignored, still blocks" 1 "$rc"
expect_not_says "RED: …with no broken-pipe error beside the verdict" "$out" "Broken pipe"
restore

# ---------------------------------------------------------------------------
echo ""
echo "== crystal-canon (crystal-lint.sh --staged) =="
# The second enforcement surface for the workitem canon: the PreToolUse gate
# sees only writes made THROUGH the assistant, so an IDE-direct edit reaches the
# commit untouched, and a harness without plugin hooks never runs it at all.
#
# Fixture name is minted at RUNTIME. A statically-named fixture is a path that
# some file in the repo can mention — which is how the orphan red tests went
# green three times, the third time defeated by the very paragraph explaining
# the second. What does not exist in static text cannot be named by it.
canon_slug="zz-canon-$$-$(od -An -N2 -tu2 </dev/urandom | tr -d ' ')"
mkdir -p "docs/tasks/$canon_slug"

canon_write() {
  # canon_write <status> <body...>
  local st="$1"; shift
  {
    printf -- '---\n'
    printf 'title: "canon fixture"\nslug: %s\nstatus: %s\n' "$canon_slug" "$st"
    printf 'session-type: other\ncreated: 2026-08-22\nlast-updated: 2026-08-22\n'
    printf -- '---\n\n# canon fixture\n'
    printf '%s\n' "$@"
  } > "docs/tasks/$canon_slug/workitem.md"
}

CANON_OK='## Назначение
x

## Текущая модель
x

## Sidetracks
x

## Next actions
- [ ] x

## References
x'

# RED: the shape a neighbour-copying agent produces — invented sections.
canon_write ready '## START HERE
x

## Порядок разбора
1. x'
git add "docs/tasks/$canon_slug/workitem.md"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "RED: non-canonical workitem staged ⇒ exit 1" 1 "$rc"
expect_says "RED: names the offending file" "$out" "$canon_slug"
expect_says "RED: names a missing section" "$out" "## Назначение"
restore

# RED: Decision Log present but written as prose — the epistemic loss the whole
# format exists to prevent.
mkdir -p "docs/tasks/$canon_slug"
canon_write in-progress "$CANON_OK" '
## Decision Log

**#1 (2026-08-22)** — prose instead of an entry.'
git add "docs/tasks/$canon_slug/workitem.md"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "RED: prose Decision Log ⇒ exit 1" 1 "$rc"
restore

# GREEN: canonical shape passes.
mkdir -p "docs/tasks/$canon_slug"
canon_write in-progress "$CANON_OK"
git add "docs/tasks/$canon_slug/workitem.md"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "GREEN: canonical workitem ⇒ exit 0" 0 "$rc"
restore

# The gate reads the STAGED blob, not the disk. Stage a broken file, then fix
# the working copy WITHOUT re-staging: the gate must stay red, because the fix
# is not part of the commit it is guarding.
mkdir -p "docs/tasks/$canon_slug"
canon_write ready '## START HERE
x'
git add "docs/tasks/$canon_slug/workitem.md"
canon_write in-progress "$CANON_OK"          # fixed on disk only
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "RED: unstaged fix does not clear the gate" 1 "$rc"
git add "docs/tasks/$canon_slug/workitem.md"  # now stage it
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "GREEN: re-staged fix clears the gate" 0 "$rc"
restore

# FALSE-POSITIVE 1: a terminal-tier workitem is a historical record. Retro-fitting
# it to a newer canon would falsify it — the gate must stay silent even though
# the file is broken by current canon. The gate compares the staged blob with
# HEAD (canon-gate-scope DL #7), so the record has to be at HEAD: a real closed
# crystal of this tree, which lacks `## Текущая модель` and whose entries
# predate Basis. The second case proves it is still off canon — without it, a
# fixed file would make the first case pass for nothing.
old_wi="docs/tasks/crystal-design/workitem.md"
printf '\nan unrelated line\n' >> "$old_wi"
git add "$old_wi"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "GREEN: a closed workitem at HEAD is history — an edit owes nothing" 0 "$rc"
sed -i.bak 's/^status: done$/status: in-progress/' "$old_wi" && rm -f "$old_wi.bak"
git add "$old_wi"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "RED: reopened, it owes the structure in full ⇒ exit 1" 1 "$rc"
expect_says "RED: …names the missing section" "$out" "## Текущая модель"
expect_not_says "RED: …and no past entry's Basis" "$out" "Basis"
printf '\n## Текущая модель\n' >> "$old_wi"
git add "$old_wi"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "GREEN: with the section added it goes through — past entries are not rewritten" 0 "$rc"
restore

# A workitem born `done` has no record to protect: a file HEAD does not have is
# checked whatever its status (Sidetrack #4 of the same crystal).
mkdir -p "docs/tasks/$canon_slug"
canon_write done '## Назначение
x'
git add "docs/tasks/$canon_slug/workitem.md"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "RED: a new file born done is checked ⇒ exit 1" 1 "$rc"
restore

# FALSE-POSITIVE 2: same file, non-terminal ⇒ red. Without this pair the test
# above could be passing because the gate is BLIND rather than because it scopes.
mkdir -p "docs/tasks/$canon_slug"
canon_write in-progress '## Назначение
x'
git add "docs/tasks/$canon_slug/workitem.md"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "RED: same file non-terminal ⇒ scope is not blindness" 1 "$rc"
restore

# A path is bytes. The staged list was read with `git diff --cached
# --name-only`, which quotes a path holding any byte outside ASCII — and the
# quoted line was no workitem path at all, so a non-canonical workitem under a
# Cyrillic slug went through Gate 5 unlinted (Sidetrack #9,
# docs/tasks/crystal-wake/workitem.md).
cyr_dir="docs/tasks/${canon_slug}-кристалл"
mkdir -p "$cyr_dir"
{
  printf -- '---\ntitle: "canon fixture"\nslug: %s\nstatus: ready\n' "${canon_slug}-кристалл"
  printf 'session-type: other\ncreated: 2026-08-22\nlast-updated: 2026-08-22\n---\n\n# x\n## START HERE\nx\n'
} > "$cyr_dir/workitem.md"
git add "$cyr_dir/workitem.md"
out=$(LC_ALL=en_US.UTF-8 bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "RED: non-canonical workitem under a Cyrillic slug ⇒ exit 1" 1 "$rc"
expect_says "RED: …and it is named as itself" "$out" "${canon_slug}-кристалл"
rm -rf "$cyr_dir"
restore

# The name goes back into the report through `sed`, as the replacement — where
# `&` means "the matched text". A slug holding one printed the scratch path
# spliced into the middle of the name.
amp_dir="docs/tasks/${canon_slug}-a&b"
mkdir -p "$amp_dir"
{
  printf -- '---\ntitle: "canon fixture"\nslug: %s\nstatus: ready\n' "${canon_slug}-ab"
  printf 'session-type: other\ncreated: 2026-08-22\nlast-updated: 2026-08-22\n---\n\n# x\n## START HERE\nx\n'
} > "$amp_dir/workitem.md"
git add "$amp_dir/workitem.md"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "non-canonical workitem under a slug with & ⇒ exit 1" 1 "$rc"
expect_says "RED: …and the report names the path as itself" "$out" "$amp_dir/workitem.md"
rm -rf "$amp_dir"
restore

# FALSE-POSITIVE 3: extra sections and host-repo frontmatter keys are legal —
# the canon is a floor. A gate that forbade them would be unusable in any repo
# with its own conventions.
mkdir -p "docs/tasks/$canon_slug"
{
  printf -- '---\n'
  printf 'title: "canon fixture"\nslug: %s\nstatus: in-progress\n' "$canon_slug"
  printf 'session-type: other\ncreated: 2026-08-22\nlast-updated: 2026-08-22\n'
  printf 'type: task\nrelates-to: []\n'
  printf -- '---\n\n# canon fixture\n%s\n\n## Порядок разбора\nx\n' "$CANON_OK"
} > "docs/tasks/$canon_slug/workitem.md"
git add "docs/tasks/$canon_slug/workitem.md"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "GREEN: extra keys + extra section are legal (canon is a floor)" 0 "$rc"
restore

# FALSE-POSITIVE 4: a crystal legitimately holds reference artifacts under
# <slug>/references/ — intercom briefs, exported specs, transcripts. They carry
# whatever frontmatter their ORIGIN gave them: an intercom brief arrives with
# `status: pending`, which is not in the workitem taxonomy and never should be.
# They are not workitems and do not owe the canon.
#
# This is the exact false positive that shipped: the gate filtered on `*.md`
# under a crystal root, so every reference file was linted and reported a stack
# of violations. A linter that fires on legitimate files gets switched off —
# and then the real violations go too.
mkdir -p "docs/tasks/$canon_slug/references"
canon_write in-progress "$CANON_OK"
{
  printf -- '---\n'
  printf 'intercom: v1\nfrom: someagent\nto: thisrepo\n'
  printf 'slug: %s\nstatus: pending\n' "$canon_slug"
  printf -- '---\n\n# a brief, not a workitem\n\nbody\n'
} > "docs/tasks/$canon_slug/references/brief.md"
git add "docs/tasks/$canon_slug/workitem.md" "docs/tasks/$canon_slug/references/brief.md"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "GREEN: references/ artifact is not a workitem" 0 "$rc"
expect_not_says "GREEN: reference file is not named" "$out" "references/brief.md"
restore

# FALSE-POSITIVE 5: the pair that proves the rule above is SCOPE, not blindness.
# Same directory, same broken shape — but named workitem.md, so it is in scope.
mkdir -p "docs/tasks/$canon_slug"
canon_write in-progress '## Назначение
x'
git add "docs/tasks/$canon_slug/workitem.md"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "RED: workitem.md in the same crystal is still in scope" 1 "$rc"
restore

# FALSE-POSITIVE 6: the flat legacy form (<root>/<slug>.md, depth 1) stays in
# scope — dropping it while excluding references/ would be an easy over-correction.
canon_flat="docs/tasks/zz-flat-$$.md"
{
  printf -- '---\n'
  printf 'title: "flat fixture"\nslug: zz-flat\nstatus: in-progress\n'
  printf 'session-type: other\ncreated: 2026-08-22\nlast-updated: 2026-08-22\n'
  printf -- '---\n\n# flat fixture\n\n## Назначение\nx\n'
} > "$canon_flat"
git add -- "$canon_flat"
out=$(bash plugins/vdm/scripts/crystal-lint.sh --staged 2>&1); rc=$?
expect_exit "RED: flat legacy workitem is still in scope" 1 "$rc"
expect_says "RED: names the flat file" "$out" "zz-flat"
restore

# ---------------------------------------------------------------------------
echo ""
echo "== shell-syntax (shell-syntax-check.sh --staged) =="
# The second surface of the parse check. The PostToolUse hook sees only writes
# made through the assistant; an IDE-direct edit reaches the commit untouched.
# A universally broken script, not the bash-3.2 incident itself: this harness
# must go red on a machine whose bash accepts the incident's construct too. The
# interpreter-specific cases live in tests/shell-syntax-check.test.sh.
# Fixture name minted at runtime, for the reason the crystal-canon block gives.
sh_name="zz-parse-$$-$(od -An -N2 -tu2 </dev/urandom | tr -d ' ')"

printf '#!/bin/bash\nif true; then\n  echo x\n' > "scripts/$sh_name.sh"
git add "scripts/$sh_name.sh"
out=$(bash plugins/vdm/scripts/shell-syntax-check.sh --staged 2>&1); rc=$?
expect_exit "RED: a staged script that does not parse ⇒ exit 1" 1 "$rc"
expect_says "RED: the interpreter's line names the repo path, not a scratch copy" "$out" "scripts/$sh_name.sh: line"
# The gate reads the STAGED blob: a fix on disk that was never re-staged does
# not travel with the commit.
printf '#!/bin/bash\necho fixed\n' > "scripts/$sh_name.sh"
out=$(bash plugins/vdm/scripts/shell-syntax-check.sh --staged 2>&1); rc=$?
expect_exit "RED: an unstaged fix ⇒ still exit 1" 1 "$rc"
git add "scripts/$sh_name.sh"
out=$(bash plugins/vdm/scripts/shell-syntax-check.sh --staged 2>&1); rc=$?
expect_exit "GREEN: the fix, staged ⇒ exit 0" 0 "$rc"
expect_says "GREEN: …and it says what it checked" "$out" "1 staged shell file"
restore

# GREEN: a script that turns extglob on for itself — plain `bash -n` calls it
# a syntax error, and a gate that fires on correct files gets switched off.
printf '#!/bin/bash\nshopt -s extglob\ncase "$1" in +(a|b)) echo ab ;; esac\n' > "scripts/$sh_name.sh"
git add "scripts/$sh_name.sh"
out=$(bash plugins/vdm/scripts/shell-syntax-check.sh --staged 2>&1); rc=$?
expect_exit "GREEN: extglob enabled by the script itself ⇒ exit 0" 0 "$rc"
restore

# GREEN: not shell, not this gate's business — markdown that would not parse,
# and a python script named like one.
printf 'if then ( ( (\n' > "docs/$sh_name.md"
printf '#!/usr/bin/env python3\nprint("x")\n' > "scripts/$sh_name-py.sh"
git add "docs/$sh_name.md" "scripts/$sh_name-py.sh"
out=$(bash plugins/vdm/scripts/shell-syntax-check.sh --staged 2>&1); rc=$?
expect_exit "GREEN: markdown and a python shebang are not parsed as shell ⇒ exit 0" 0 "$rc"
expect_silent "GREEN: …and nothing is claimed as checked" "$out"
restore

# ---------------------------------------------------------------------------
echo ""
echo "== check-doc-orphans =="
ORPHANS=plugins/vdm/scripts/check-doc-orphans.sh

# Fixture paths are MINTED AT RUNTIME and never written literally anywhere.
#
# This is not fastidiousness — it is the fix for a trap this suite lays for its
# own tests, and which caught us twice. The audit counts a mention from a source
# file (`.sh`) or from a synthesis document as a legitimate discovery hook. So
# ANY static text in the repo that names a fixture path — the harness itself,
# a README paragraph, and (the one that actually bit) `docs/model/suite.md`
# explaining this very trap — becomes a real hook for that fixture, and the RED
# test quietly turns green. The gate would be right and the test wrong, which is
# the worst failure a test can have: it lies in the safe-looking direction.
#
# A name that exists only for the duration of this process cannot be referenced
# by any file on disk. Prose about the tests is then free to say anything.
UNIQ="zzgate$$x${RANDOM:-0}"
ORPHAN_DOC="docs/llm/${UNIQ}-frag.md"
SYNTH_DOC="docs/model/${UNIQ}-synth.md"

# RED 1: a docs/llm/ file nothing references.
printf '# Fragment\nNothing points here.\n' > "$ORPHAN_DOC"
out=$(bash "$ORPHANS" 2>&1); rc=$?
expect_exit "RED: unreferenced docs/llm/ file ⇒ exit 1" 1 "$rc"
expect_says "RED: names the orphan" "$out" "$ORPHAN_DOC"
restore

# RED 2: a SYNTHESIS document nothing references. This is the case the drift
# signal cannot catch — inputs never change ⇒ never drifts ⇒ never surfaces.
mkdir -p docs/model
cat > "$SYNTH_DOC" <<EOF
---
type: model
question: "does the orphan audit see a synthesis doc?"
covers:
  - docs/llm/*.md
observed: 2026-07-14
---
# Unreferenced synthesis
EOF
out=$(bash "$ORPHANS" 2>&1); rc=$?
expect_exit "RED: unreferenced synthesis doc ⇒ exit 1" 1 "$rc"
expect_says "RED: names the synthesis orphan" "$out" "$SYNTH_DOC"
restore

# RED 3 — THE REGRESSION THAT STARTED ALL THIS.
# A mention in PROJECT_CHANGELOG.md must NOT count as a discovery hook. The
# shipped gate accepted it for months because `--` before the grep flags turned
# every --exclude into a filename. If this test ever goes green, the bug is back.
printf '# Fragment\nOnly the changelog mentions this.\n' > "$ORPHAN_DOC"
printf '\n- see %s for details\n' "$ORPHAN_DOC" >> PROJECT_CHANGELOG.md
out=$(bash "$ORPHANS" 2>&1); rc=$?
expect_exit "RED: changelog mention is NOT a discovery hook ⇒ exit 1" 1 "$rc"
expect_says "RED: still names the orphan" "$out" "$ORPHAN_DOC"
restore

# GREEN 1: a CLAUDE.md back-reference is a valid hook.
printf '# Hooked\n' > "$ORPHAN_DOC"
printf '\nSee %s for the rule.\n' "$ORPHAN_DOC" >> CLAUDE.md
out=$(bash "$ORPHANS" 2>&1); rc=$?
expect_exit "GREEN: CLAUDE.md back-ref is a hook ⇒ exit 0" 0 "$rc"
restore

# GREEN 2: a reference from a SYNTHESIS document is a first-class hook — you
# reach the parts through the whole. This category did not exist before the
# suite grew a synthesis tier.
printf '# Hooked via synthesis\n' > "$ORPHAN_DOC"
mkdir -p docs/model
cat > "$SYNTH_DOC" <<EOF
---
type: model
question: "can a synthesis doc hook a fragment?"
covers:
  - docs/llm/*.md
observed: 2026-07-14
---
# Synthesis
It reassembles ${ORPHAN_DOC} among others.
EOF
printf '\nSee %s for the model.\n' "$SYNTH_DOC" >> CLAUDE.md
out=$(bash "$ORPHANS" 2>&1); rc=$?
expect_exit "GREEN: synthesis-doc reference is a hook ⇒ exit 0" 0 "$rc"
restore

# ---------------------------------------------------------------------------
echo ""

# ---------------------------------------------------------------------------
printf '\n== conformance: four implementations of "what is an obligation" ==\n'
# ---------------------------------------------------------------------------
# The rule "an unchecked `- [ ]` is an obligation" is implemented THREE times,
# and that is deliberate, not debt:
#
#   lib/crystal-path.sh          sees a FILE     (awk)     — the hot path
#   crystal-completion-guard.py  sees a STRING   (Python)  — reconstructed post-edit
#                                                            content, never on disk
#   check-crystal-completion.sh  sees a BLOB     (awk)     — deliberately carries no
#                                                            dependency on the lib, so a
#                                                            mid-refactor lib cannot
#                                                            silently disable the gate
#   crystal-precommit-check.sh   sees a STAGED   (awk)     — vdm-git's copy of that gate,
#     (vdm-git)                  BLOB                        shipped to other projects
#
# The fourth was outside this test until 2026-10-08 and had kept a plain grep:
# it counted the fenced examples below as obligations (10, not 8). Nothing ran
# it here until a machine-wide git hook did, on every commit, and refused a
# closed crystal of this repository (hook-timeout-fail-open).
#
# What went wrong on 2026-09-05 was NOT the duplication. All three diverged from
# INTENT together — none skipped fenced code blocks, so a workitem documenting the
# checkbox format could never be closed — and nothing compared them. Identical
# wrongness is invisible; only an outside comparison sees it.
#
# So the answer is conformance, not consolidation: one fixture, four engines
# (the fourth, vdm-git's, was found on 2026-09-25), they must agree. This test is
# what makes the copies safe to keep. Each engine is CALLED: this test used to hold
# a copy of the pre-commit gate's awk, so it compared the lib with its own copy
# and the gate could drift under it unseen (crystal-wake, Sidetrack #3).
CONF="$TMP/conformance.md"
cat >"$CONF" <<'FIXTURE'
---
status: done
---
## Next actions
- [ ] a real obligation
-   [ ]   spaced oddly but real
- [x] already done
	- [ ] tab-indented, still real
Not a checkbox at all - [ ] mid-sentence
```markdown
- [ ] documented example, NOT an obligation
```
~~~
- [ ] tilde-fenced example, also not one
~~~
- [ ] a wrapped obligation whose text
      continues on the next line (due: 2026-01-01)
- [ ] a parent obligation
  - [ ] with a nested checkbox of its own
- [	] a tab inside the brackets, still real
- [ ] the last real one
FIXTURE

conf_lib=$(bash -c ". '$REPO_ROOT/plugins/vdm/lib/crystal-path.sh' 2>/dev/null; count_unchecked '$CONF'")
conf_py=$(python3 -c "
import sys, importlib.util
spec = importlib.util.spec_from_file_location('g', '$REPO_ROOT/plugins/vdm/scripts/crystal-completion-guard.py')
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
print(len(m._unchecked_lines(open('$CONF').read())))
" 2>/dev/null)
# Both pre-commit gates read what is staged, so the fixture is staged in a repo of
# its own (no commit), and the count is read from the refusal each prints.
CONF_REPO="$TMP/conformance-repo"
mkdir -p "$CONF_REPO/docs/tasks/conf"
cp "$CONF" "$CONF_REPO/docs/tasks/conf/workitem.md"
( cd "$CONF_REPO" && git init -q . && git add -- docs/tasks/conf/workitem.md ) >/dev/null 2>&1
conf_gate=$(cd "$CONF_REPO" && bash "$REPO_ROOT/scripts/check-crystal-completion.sh" 2>&1 \
  | sed -n 's/.* \([0-9][0-9]*\) unchecked item(s).*/\1/p' | head -1)
conf_ship=$(cd "$CONF_REPO" && bash "$REPO_ROOT/plugins/vdm-git/scripts/crystal-precommit-check.sh" 2>&1 \
  | sed -n 's/.* \([0-9][0-9]*\) unchecked item(s).*/\1/p' | head -1)

# 8 real obligations; the two fenced examples and the mid-sentence text are not.
# The wrapped item and the nested checkbox are there for crystal-wake DL #1: the
# lib now JOINS an item's continuation onto its checkbox line, while the other
# engines count checkbox lines — so the join must never change the count (one
# line per checkbox, a nested one included). The tab inside the brackets was a
# quiet split until the same day: both awk engines took it (`[[:space:]]`), the
# Python guard did not (`\[ \]`).
# Absolute values FIRST, agreement second. Agreement alone is not the test: four
# engines that all return 0 agree perfectly and are all wrong — which is exactly
# the shape of the incident this guards against. Pinning the number is what makes
# the agreement assertion mean something.
conf_eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected $2, got $3"; fi; }
conf_eq "lib (file/awk) counts only real obligations"        "8" "$conf_lib"
conf_eq "pre-commit gate (blob/awk) agrees"                  "8" "$conf_gate"
conf_eq "PreToolUse guard (string/Python) agrees"            "8" "$conf_py"
conf_eq "shipped pre-commit (vdm-git, staged blob) agrees"   "8" "$conf_ship"

# And that they cannot drift apart without this failing.
if [ "$conf_lib" = "$conf_gate" ] && [ "$conf_gate" = "$conf_py" ] && [ "$conf_py" = "$conf_ship" ]; then
  ok "all four implementations agree on the same document"
else
  bad "all four implementations agree on the same document" \
      "lib=$conf_lib gate=$conf_gate py=$conf_py shipped=$conf_ship"
fi

printf 'gates: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
