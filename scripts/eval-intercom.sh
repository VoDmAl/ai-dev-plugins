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
# Writing a grader: a `tool_used` grader's input_match is tested against the tool's
# input as JSON (`{"command":"…","description":"…"}`), not the bare command — a quote
# there is `\"` and a newline `\n` (measured 2026-12-02: 87 of 87 verdicts on each arm
# reproduced that way, 57 off against the bare command). Anchor on the call itself —
# `(intercom[.]sh|[$][{]?NAME[}]?)[^ ]* +<subcommand>` — never on the words alone: a
# letter's body written by a heredoc in the same command carries them too, and a
# `\"?` after the path never matches (intercom-skill-weight, DL #15, #17).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SUITE="$ROOT/evals/intercom"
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

cd "$stage"
claude plugin eval ./vdm --eval-dir evals \
  --model claude-opus-5-5 --ablation none --allow-tools Bash \
  --scaffold --trust-plugin --no-publish \
  --output-dir "$out" --json "$out/result.json" --report "$out/report.html" \
  "$@"
