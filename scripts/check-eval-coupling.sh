#!/bin/bash
# check-eval-coupling.sh — pre-commit gate for THIS dev repo (gate 14): a change to
# what the intercom agents execute comes with its eval, or says why it needs none.
#
# What the agents execute is the skill text (plugins/vdm/skills/intercom/**) and the
# lines intercom.sh prints — an agent follows a printed remedy as readily as a rule.
# A commit that stages any of those must also stage one of:
#
#   - a change under evals/intercom/ — a case that is red on the old text and green
#     on the new, a moved field case, a grader; or
#   - a line in what it adds to PROJECT_CHANGELOG.md that starts the eval's account
#     with `Эвал:` (or `Eval:`) — the run and its result, or "не нужен: <причина>"
#     for a change no agent can tell apart (a refactor, a typo, a comment).
#
# Why a gate and not a habit: a rule of behaviour is born from a field case, and the
# case that proves it is the same story; written in the same commit, the suite grows
# with the skill and nobody has to remember it (crystal skill-evals-upkeep, DL #2).
# The gate runs no agent and costs nothing; the run itself is the author's, by the
# owner's word when it is a full one.
#
# Cost: a fixed handful of launches, whatever the size of the tree.

set -eu

cd "$(git rev-parse --show-toplevel 2>/dev/null || echo .)"

# -z and the C locale, as in every gate here: a quoted non-ASCII path matches no
# pattern below (tests/git-path-lists.test.sh).
staged=$(git diff --cached --name-only -z 2>/dev/null | LC_ALL=C tr '\0' '\n' || true)
[ -n "$staged" ] || exit 0

touched=$(printf '%s\n' "$staged" | grep -E '^(plugins/vdm/skills/intercom/|plugins/vdm/scripts/intercom(-common)?\.sh$)' || true)
[ -n "$touched" ] || exit 0

if printf '%s\n' "$staged" | grep -qE '^evals/intercom/'; then
  exit 0
fi

# Only what this commit adds to the changelog counts: an old entry's `Эвал:` line
# says nothing about this change.
if printf '%s\n' "$staged" | grep -qx 'PROJECT_CHANGELOG.md'; then
  if git diff --cached -U0 -- PROJECT_CHANGELOG.md 2>/dev/null \
      | grep -E '^\+' | grep -vE '^\+\+\+ ' | grep -q -e 'Эвал:' -e 'Eval:'; then
    exit 0
  fi
fi

{
  echo "eval-coupling: this commit changes what the intercom agents execute:"
  printf '%s\n' "$touched" | sed 's/^/  /'
  echo "and carries no eval. Stage one of:"
  echo "  - a change under evals/intercom/ — the case that is red on the old text and green"
  echo "    on the new (a moved field case or a grader counts too);"
  echo "  - an 'Эвал:' line in this commit's PROJECT_CHANGELOG.md entry — the run and its"
  echo "    result (bash scripts/eval-intercom.sh <rev> --case <name> --runs 3), or"
  echo "    'Эвал: не нужен — <причина>' for a change no agent can tell apart."
  echo "Rule: CLAUDE.md, Critical Rule 8 (crystal skill-evals-upkeep)."
} >&2
exit 1
