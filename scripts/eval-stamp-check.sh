#!/bin/bash
# eval-stamp-check.sh — SessionStart (dev, this repo only): say when the last full
# run of the intercom evals no longer describes what the agents would meet.
#
# A full run costs the owner's weekly limit tens of dollars, so it is never started here: the
# line names the reason and the command, and the run is the owner's word (crystal
# skill-evals-upkeep, DL #2). Day-to-day edits of the skill are not a reason — gate 14
# (scripts/check-eval-coupling.sh) ties each of them to its own case. The reasons are
# the ones a case-by-case run cannot see:
#
#   - no full run is stamped yet (evals/intercom/stamp.json);
#   - the model the sessions run on (scripts/eval-model.sh) is not the stamped one;
#   - Claude Code moved to another minor version (2.1 → 2.2) — patch releases come
#     daily and would make the line noise, which is read as noise;
#   - the core SKILL.md is more than 15 % off the stamped size — a restructure.
#
# The owner may answer the line with something other than a full run. Their answer is
# evals/intercom/owner-answer.json — the day, what they chose, and the model, the version
# and the size it was given at — written by hand on their word. While it is newer than the
# stamp, the three are compared with it: the line does not ask again what was answered, and
# speaks when one of them moves on from there. The stamp itself is written by a full run
# only (crystal skill-evals-upkeep, DL #9).
#
# Every operand is on disk or one `claude --version` away (~0.2 s); nothing is kept.
# Silent when nothing applies, or outside this repo.

set -u

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || exit 0
root=$(git rev-parse --show-toplevel)
stamp="$root/evals/intercom/stamp.json"
answer="$root/evals/intercom/owner-answer.json"
runner="$root/scripts/eval-intercom.sh"
skill="$root/plugins/vdm/skills/intercom/SKILL.md"
[ -f "$runner" ] && [ -f "$skill" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

reasons=""
add() { reasons="${reasons:+$reasons; }$1"; }

if [ ! -f "$stamp" ]; then
  add "no full run is stamped yet"
else
  s_date=$(jq -r '.date // ""' "$stamp" | cut -c1-10)
  s_rev=$(jq -r '.rev // ""' "$stamp")

  base="$stamp" was="stamped at" answered=""
  if [ -f "$answer" ] && [ "$(jq -r '.date // ""' "$answer")" \> "$(jq -r '.date // ""' "$stamp")" ]; then
    base="$answer" was="at the owner's answer"
    answered=$(jq -r '" The owner answered this line on \(.date[0:10]): \(.answer). What is named here is new since."' "$answer")
  fi
  s_model=$(jq -r '.model // ""' "$base")
  s_cc=$(jq -r '.claude_version // ""' "$base")
  s_bytes=$(jq -r '.skill_bytes // 0' "$base")

  model=$("$root/scripts/eval-model.sh" 2>/dev/null || true)
  [ -z "$model" ] || [ "$model" = "$s_model" ] || add "model $s_model → $model"

  cc=$(claude --version 2>/dev/null | awk '{print $1}')
  minor() { printf '%s\n' "$1" | awk -F. '{print $1"."$2}'; }
  if [ -n "$cc" ] && [ -n "$s_cc" ] && [ "$(minor "$cc")" != "$(minor "$s_cc")" ]; then
    add "Claude Code $s_cc → $cc"
  fi

  bytes=$(wc -c < "$skill" | tr -d ' ')
  if [ "${s_bytes:-0}" -gt 0 ]; then
    d=$(( bytes > s_bytes ? bytes - s_bytes : s_bytes - bytes ))
    [ $(( d * 100 / s_bytes )) -le 15 ] || add "the core SKILL.md is $bytes bytes, $was $s_bytes"
  fi
fi

[ -n "$reasons" ] || exit 0

since=""
if [ -f "$stamp" ] && git cat-file -e "${s_rev}^{commit}" 2>/dev/null; then
  n=$(git rev-list --count "$s_rev"..HEAD -- plugins/vdm/skills/intercom plugins/vdm/scripts/intercom.sh plugins/vdm/scripts/intercom-common.sh 2>/dev/null || echo "?")
  since=" Last full run: $s_date, $n commit(s) to the skill or intercom.sh since."
fi

# The price follows the suite: the stamped cost of one run times the cases there are now.
# A number written by hand said $8 for ten cases while there were 42 (2026-12-27).
cases=0
for f in "$root"/evals/intercom/*/case.yaml; do [ ! -f "$f" ] || cases=$((cases + 1)); done
price=""
[ ! -f "$stamp" ] || price=$(jq -r --argjson n "$cases" '
  ((.cases // {} | length) * (.runs_per_case // 0)) as $runs
  | if $runs > 0 and (.cost_usd // 0) > 0 then "about $\(.cost_usd / $runs * $n * 3 | round)" else "" end' "$stamp" 2>/dev/null)

msg="[vdm-dev] intercom evals: a full run is due — $reasons.$since${answered:-} It costs ${price:-tens of dollars} of the owner's weekly limit ($cases cases, 3 runs each) and runs only on their word: bash scripts/eval-intercom.sh HEAD --runs 3 -j 2 --keep-temp, then commit evals/intercom/stamp.json (CLAUDE.md, Critical Rule 8)."
jq -n --arg m "$msg" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $m}}'
