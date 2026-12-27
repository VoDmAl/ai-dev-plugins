#!/bin/bash
# eval-model.sh — print the model this project's sessions run on: the one most of its last
# ten session transcripts ended on. scripts/eval-suite.sh runs the evals on it, and
# scripts/eval-stamp-check.sh compares it with the stamped run.
#
# It is read, not written down: the line `MODEL=…` in the runner stood at one model for
# weeks after the sessions had moved to the next, and the check that compares it with the
# stamp saw two equal strings (2026-12-27, queue 117). Most of ten and not the last one:
# a single session on another model is not a move.
#
# Nothing printed, exit 1: no transcript of this project names a model on this machine.
set -u
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
exec python3 - "$root" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects" <<'PY'
import collections, glob, os, re, sys
root, projects = sys.argv[1:]
files = glob.glob(os.path.join(projects, re.sub(r"[^A-Za-z0-9]", "-", root), "*.jsonl"))
seen = []
for p in sorted(files, key=os.path.getmtime, reverse=True):
    with open(p, "rb") as f:
        f.seek(0, 2)
        f.seek(max(0, f.tell() - 2_000_000))
        got = re.findall(rb'"model":"(claude-[a-z0-9.-]+)"', f.read())
    if got:
        seen.append(got[-1].decode())
    if len(seen) == 10:
        break
if not seen:
    sys.exit(1)
print(collections.Counter(seen).most_common(1)[0][0])
PY
