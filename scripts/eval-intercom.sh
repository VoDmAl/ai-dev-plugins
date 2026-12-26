#!/bin/bash
# eval-intercom.sh — run the intercom eval suite (evals/intercom/) against one
# version of the vdm plugin (docs/tasks/intercom-skill-weight).
#
#   bash scripts/eval-intercom.sh <rev|worktree> [claude plugin eval options…]
#
# <rev> is any git revision (HEAD, master, a sha): the plugin is taken from it with
# `git archive`; `worktree` takes plugins/vdm as it is on disk. The suite always
# comes from the working tree, so two versions are measured on the same cases.
# Results go to evals/intercom/results/<label>-<time>/ (not committed).
#
# `claude plugin eval` loads the plugin's skills and hooks into a fresh session in
# an empty folder under a temporary HOME; the intercom store there is that HOME's
# own, so a run cannot touch the real one. A case names the session's kind as
# EVAL_VDX_* — the only variables the harness passes (intercom-skill-weight, DL #3).
# Defaults: the model of the intercom sessions, one arm (no plugin-less baseline:
# intercom without the plugin is no intercom), Bash granted, scaffolds run.
#
# What a case cannot show: anything read from the harness's config folder — transcripts,
# session files. The sandbox denies the agent's commands that folder, and project settings
# do not move it (measured 2026-12-25: a session put there by a scaffold was seen by the
# hooks' code and never by `reply`), so another session, live or on another machine, does
# not exist for the scripts the agent runs (intercom-release-own-mark, DL #5).
#
# Writing a grader: a `tool_used` grader's input_match is tested against the tool's
# input as JSON (`{"command":"…","description":"…"}`), not the bare command — a quote
# there is `\"` and a newline `\n` (measured 2026-12-02: 87 of 87 verdicts on each arm
# reproduced that way, 57 off against the bare command). Anchor on the call itself —
# `(intercom[.]sh|[$][{]?NAME[}]?)[^ ]* +<subcommand>` — never on the words alone: a
# letter's body written by a heredoc in the same command carries them too, and a
# `\"?` after the path never matches (intercom-skill-weight, DL #15, #17). A changed
# grader is re-scored on the kept fixtures first, at $0: python3 scripts/eval-regrade.py
# --check (fixtures from a run kept with --keep-temp: --from-result <results/dir>).
#
# When to run what (CLAUDE.md, Critical Rule 8; crystal skill-evals-upkeep): the cases a
# commit touches, on its revision, before the commit (gate 14 asks for the case or an
# `Эвал:` line); a full run — every case, 3 runs — only on the owner's word, which the
# session-start line from scripts/eval-stamp-check.sh asks for when the model, Claude
# Code's minor version or the core's size moved. A full run of a revision writes
# evals/intercom/stamp.json; commit it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SUITE="$ROOT/evals/intercom"
# The model of the intercom sessions. scripts/eval-stamp-check.sh reads this line
# and compares it with the last stamped full run.
MODEL=claude-opus-5-5
rev="${1:-}"; [ $# -gt 0 ] && shift
[ -n "$rev" ] || { echo "usage: bash scripts/eval-intercom.sh <rev|worktree> [claude plugin eval options…]" >&2; exit 2; }

# Claude Code 2.1.333 refuses Bash to the agent under test when ~/.ssh holds an entry
# it has no name for, and `agent` — the socket folder OpenSSH 10.1+ creates there by
# itself, as a link or a folder — is one: every run then ends in 0 s with "credential
# store … cannot run here" in result.json, not on the screen (intercom-skill-weight,
# DL #10–#11). Say so before the run, so a failed run is not read as a failed skill.
if [ -e "$HOME/.ssh/agent" ] || [ -L "$HOME/.ssh/agent" ]; then
  echo "eval-intercom: ~/.ssh/agent exists — claude plugin eval may refuse Bash on it (every run 0 turns, \$0); remove it before the run if so (it is recreated by ssh-agent; safe while no 'ssh -A' into this machine is live)" >&2
fi

stage="$(mktemp -d "${TMPDIR:-/tmp}/eval-intercom.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
if [ "$rev" = worktree ]; then
  label="worktree"
  cp -R "$ROOT/plugins/vdm" "$stage/vdm"
else
  label="$(git -C "$ROOT" rev-parse --short "$rev")"
  git -C "$ROOT" archive "$rev" plugins/vdm | tar -x -C "$stage"
  mv "$stage/plugins/vdm" "$stage/vdm"; rmdir "$stage/plugins"
fi
# `/vdm:wrap` asks vdm-comms from what day a start reminds of an item, and the harness loads
# one plugin only: a project or skills-dir plugin beside it is not seen (measured
# 2026-12-26), and the agent's sandbox may read no folder but the plugin's. So vdm-comms,
# from the working tree on every revision, lies inside the staged copy, the staged script
# looks for it there, and its line at the start of a session is hooked in: without it the
# agent reads the project as one where nothing reminds.
cp -R "$ROOT/plugins/vdm-comms" "$stage/vdm/vdm-comms"
if [ -f "$stage/vdm/scripts/pending-surface.py" ]; then
  python3 - "$stage/vdm/scripts/pending-surface.py" <<'PY'
import sys
path, was, now = sys.argv[1], "os.path.dirname(os.path.abspath(plugin_root))", "os.path.abspath(plugin_root)"
text = open(path, encoding="utf-8").read()
if text.count(was) != 1:
    sys.exit("eval-intercom: pending-surface.py no longer looks beside the plugin the way this staging expects")
open(path, "w", encoding="utf-8").write(text.replace(was, now))
PY
fi
jq '.hooks.SessionStart += [{"hooks": [{"type": "command", "command": "\"${CLAUDE_PLUGIN_ROOT}/vdm-comms/scripts/comms-pending-check.sh\"", "timeout": 30}]}]' \
  "$stage/vdm/hooks/hooks.json" > "$stage/hooks.json"
mv "$stage/hooks.json" "$stage/vdm/hooks/hooks.json"
rm -rf "$stage/vdm/evals"
mkdir -p "$stage/vdm/evals"
# Each case is copied as a folder — `cp -R dir/` with the slash copies only what is
# in it, and the case then lands in the eval dir's root. The shared helper goes in
# front of each scaffold, so a scaffold needs no file beside it wherever it runs.
for d in "$SUITE"/*/; do
  d="${d%/}"
  case "$(basename "$d")" in results|_lib) continue ;; esac
  cp -R "$d" "$stage/vdm/evals/"
  c="$stage/vdm/evals/$(basename "$d")"
  # Fixtures are for scripts/eval-regrade.py, at $0; the harness has no use for them.
  rm -rf "$c/fixtures"
  if [ -f "$c/scaffold.sh" ]; then
    { cat "$SUITE/_lib/fixture.sh"; cat "$d/scaffold.sh"; } > "$c/scaffold.sh"
    chmod +x "$c/scaffold.sh"
  fi
done

out="$SUITE/results/$label-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$out"
skill_bytes="$(wc -c < "$stage/vdm/skills/intercom/SKILL.md" | tr -d ' ')"
printf 'plugin %s (%s), intercom SKILL.md %s bytes → %s\n' "$label" "$(jq -r .version "$stage/vdm/.claude-plugin/plugin.json")" "$skill_bytes" "$out"
printf '%s\n' "$skill_bytes" > "$out/skill-bytes"

# A full run — every case, of a committed revision — is stamped into the suite:
# evals/intercom/stamp.json, committed by whoever ran it. It is what a later run of
# one version is compared with, and what scripts/eval-stamp-check.sh compares HEAD,
# the model and Claude Code with at session start (crystal skill-evals-upkeep, DL #2).
full=yes
for a in "$@"; do case "$a" in --case|--case=*|--tag|--tag=*) full=no ;; esac; done
[ "$rev" != worktree ] || full=no

cd "$stage"
rc=0
claude plugin eval ./vdm --eval-dir evals \
  --model "$MODEL" --ablation none --allow-tools Bash \
  --scaffold --trust-plugin --no-publish \
  --output-dir "$out" --json "$out/result.json" --report "$out/report.html" \
  "$@" || rc=$?

if [ "$full" = yes ] && [ -f "$out/result.json" ] && [ "$(jq -r .partial "$out/result.json")" = false ]; then
  sha="$(git -C "$ROOT" rev-parse "$rev")"
  jq --arg date "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg rev "$sha" --arg model "$MODEL" \
     --arg tree "$(git -C "$ROOT" rev-parse "$sha:plugins/vdm/skills/intercom")" \
     --arg ish "$(git -C "$ROOT" rev-parse "$sha:plugins/vdm/scripts/intercom.sh")" \
     --arg ich "$(git -C "$ROOT" rev-parse "$sha:plugins/vdm/scripts/intercom-common.sh")" \
     --arg version "$(jq -r .version "$stage/vdm/.claude-plugin/plugin.json")" \
     --argjson bytes "$skill_bytes" --arg result "${out#"$ROOT"/}" '
    { date: $date, rev: $rev, plugin_version: $version, model: $model,
      claude_version: .claudeVersion, skill_tree: $tree, skill_bytes: $bytes,
      scripts: { "intercom.sh": $ish, "intercom-common.sh": $ich },
      runs_per_case: (.cases[0].runsPerCase), cost_usd: .costUsd, result: $result,
      cases: (.cases | map({ key: .name, value: [ .arms.with[].score ] }) | from_entries) }' \
    "$out/result.json" > "$SUITE/stamp.json"
  echo "eval-intercom: full run stamped → evals/intercom/stamp.json (commit it with the run's account)"
fi
exit "$rc"
