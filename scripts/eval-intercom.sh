#!/bin/bash
# eval-intercom.sh — the intercom eval suite (evals/intercom/) against one version of
# the vdm plugin: scripts/eval-suite.sh with the suite named. How a run is staged, how a
# grader is written and which model runs — there.
#
#   bash scripts/eval-intercom.sh <rev|worktree> [claude plugin eval options…]
#
# When to run what (CLAUDE.md, Critical Rule 8; crystal skill-evals-upkeep): the cases a
# commit touches, on its revision, before the commit (gate 14 asks for the case or an
# `Эвал:` line); a full run — every case, 3 runs — only on the owner's word, which the
# session-start line from scripts/eval-stamp-check.sh asks for. A full run of a revision
# writes evals/intercom/stamp.json; commit it.
exec bash "$(dirname "${BASH_SOURCE[0]}")/eval-suite.sh" intercom "$@"
