#!/bin/bash
# eval-suite.sh — run one eval suite (evals/<suite>/) against one version of the vdm
# plugin (crystals intercom-skill-weight, skill-evals-upkeep).
#
#   bash scripts/eval-suite.sh <suite> <rev|worktree> [claude plugin eval options…]
#   bash scripts/eval-intercom.sh <rev|worktree> […]        # the same, suite intercom
#
# One runner for every suite: the staging below — a plugin from a revision, vdm-comms
# inside it, the shared fixture in front of each scaffold — is what a second copy would
# drift from first (skill-evals-upkeep, DL #8).
#
# <rev> is any git revision (HEAD, master, a sha): the plugin is taken from it with
# `git archive`; `worktree` takes plugins/vdm as it is on disk. The suite always
# comes from the working tree, so two versions are measured on the same cases.
# Results go to evals/<suite>/results/<label>-<time>/ (not committed).
#
# `claude plugin eval` loads the plugin's skills and hooks into a fresh session in
# an empty folder under a temporary HOME; the intercom store there is that HOME's
# own, so a run cannot touch the real one. A case names the session's kind as
# EVAL_VDX_* — the only variables the harness passes (intercom-skill-weight, DL #3).
# Defaults: the model this project's sessions run on (scripts/eval-model.sh; `--model` on
# the line wins), one arm (no plugin-less baseline: a skill without its plugin is no
# skill), Bash granted, scaffolds run.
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
# An address, a slug, the rest of a command — `{{q}}` and `{{args}}`, never `[^|;&]*` by
# hand: an agent quotes the address and puts `;` in a title (eval-regrade.py, MACROS). An
# `llm` grader is judged on texts of both verdicts first: scripts/eval-judge.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
name="${1:-}"; [ $# -gt 0 ] && shift
rev="${1:-}"; [ $# -gt 0 ] && shift
SUITE="$ROOT/evals/$name"
if [ -z "$name" ] || [ -z "$rev" ] || [ ! -d "$SUITE" ]; then
  echo "usage: bash scripts/eval-suite.sh <suite> <rev|worktree> [claude plugin eval options…] (suites: folders of evals/)" >&2; exit 2
fi
MODEL="" prev=""
for a in "$@"; do
  case "$a" in --model=*) MODEL="${a#--model=}" ;; esac
  [ "$prev" != --model ] || MODEL="$a"
  prev="$a"
done
[ -n "$MODEL" ] || MODEL="$("$ROOT/scripts/eval-model.sh")" || {
  echo "eval-suite: no session of this project names its model on this machine — name it: --model <id>" >&2; exit 2; }

# Claude Code 2.1.333 refuses Bash to the agent under test when ~/.ssh holds an entry
# it has no name for, and `agent` — the socket folder OpenSSH 10.1+ creates there by
# itself, as a link or a folder — is one: every run then ends in 0 s with "credential
# store … cannot run here" in result.json, not on the screen (intercom-skill-weight,
# DL #10–#11). Say so before the run, so a failed run is not read as a failed skill.
if [ -e "$HOME/.ssh/agent" ] || [ -L "$HOME/.ssh/agent" ]; then
  echo "eval-suite: ~/.ssh/agent exists — claude plugin eval may refuse Bash on it (every run 0 turns, \$0); remove it before the run if so (it is recreated by ssh-agent; safe while no 'ssh -A' into this machine is live)" >&2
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
    sys.exit("eval-suite: pending-surface.py no longer looks beside the plugin the way this staging expects")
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
  [ "$(basename "$d")" != results ] || continue
  cp -R "$d" "$stage/vdm/evals/"
  c="$stage/vdm/evals/$(basename "$d")"
  # Fixtures are for scripts/eval-regrade.py, at $0; the harness has no use for them.
  rm -rf "$c/fixtures" "$c/judge"
  python3 "$ROOT/scripts/eval-regrade.py" --expand "$c"/graders/*.md
  if [ -f "$c/scaffold.sh" ]; then
    { cat "$ROOT/evals/_lib/fixture.sh"; cat "$d/scaffold.sh"; } > "$c/scaffold.sh"
    chmod +x "$c/scaffold.sh"
  fi
done

out="$SUITE/results/$label-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$out"
skill_bytes="$(wc -c < "$stage/vdm/skills/$name/SKILL.md" | tr -d ' ')"
printf 'plugin %s (%s), %s SKILL.md %s bytes, %s → %s\n' "$label" "$(jq -r .version "$stage/vdm/.claude-plugin/plugin.json")" "$name" "$skill_bytes" "$MODEL" "$out"
printf '%s\n' "$skill_bytes" > "$out/skill-bytes"

# A full run of intercom — every case, of a committed revision — is stamped into the suite:
# evals/intercom/stamp.json, committed by whoever ran it. It is what a later run of
# one version is compared with, and what scripts/eval-stamp-check.sh compares HEAD,
# the model and Claude Code with at session start (crystal skill-evals-upkeep, DL #2).
full=yes
for a in "$@"; do case "$a" in --case|--case=*|--tag|--tag=*) full=no ;; esac; done
[ "$rev" != worktree ] || full=no
[ "$name" = intercom ] || full=no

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
  echo "eval-suite: full run stamped → evals/intercom/stamp.json (commit it with the run's account)"
fi
exit "$rc"
