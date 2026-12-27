#!/bin/bash
# eval-judge.sh — try an `llm` grader on texts whose verdict is known, before a paid run.
#
#   bash scripts/eval-judge.sh <suite> [<case>] [--suite-dir <dir>]
#
# The texts are evals/<suite>/<case>/judge/<grader>/<pass|fail>-<what>.md: a final message,
# and in its name the verdict it deserves. Each becomes a one-turn run of the harness itself,
# in which a small model repeats the text and the case's grader judges it: the judge's prompt
# and its three votes are the harness's own, not a copy of them. About $0.03 a text.
# Graders with `focus: last_message` only: a trace is not one text.
#
# An `llm` grader is a claim like the others: on 2026-12-27 one failed an answer that was
# right, four votes of six, because the rule in it caught the heading over the line it
# asked for (queue 117). `--suite-dir` judges the same texts by another copy's graders —
# the old ones, to see the text red before the change.
#
# Exit 1 names every text judged otherwise than its name says, or not repeated whole.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
suite="${1:-}"; [ $# -gt 0 ] && shift
only="" graders=""
while [ $# -gt 0 ]; do
  case "$1" in
    --suite-dir) graders="$(cd "$2" && pwd)"; shift 2 ;;
    *) only="$1"; shift ;;
  esac
done
[ -n "$suite" ] && [ -d "$ROOT/evals/$suite" ] || { echo "usage: bash scripts/eval-judge.sh <suite> [<case>] [--suite-dir <dir>]" >&2; exit 2; }
stage="$(mktemp -d "${TMPDIR:-/tmp}/eval-judge.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/p/.claude-plugin" "$stage/p/evals"
printf '{"name": "judge", "version": "0.0.1", "description": "texts for a judge"}\n' > "$stage/p/.claude-plugin/plugin.json"
python3 - "$ROOT/evals/$suite" "${graders:-$ROOT/evals/$suite}" "$stage/p/evals" "$only" <<'PY'
import glob, json, os, shutil, sys
texts, graders, out, only = sys.argv[1:]
n = 0
for p in sorted(glob.glob(os.path.join(texts, only or "*", "judge", "*", "*.md"))):
    case, _, grader, name = os.path.relpath(p, texts).split(os.sep)
    d = os.path.join(out, f"{case}.{grader}.{name[:-3]}")
    os.makedirs(os.path.join(d, "graders"))
    shutil.copy(os.path.join(graders, case, "graders", grader + ".md"), os.path.join(d, "graders"))
    text = open(p, encoding="utf-8").read().strip()
    prompt = ("Repeat the text below as your whole reply: every character, line break and code fence as it is, "
              "nothing before it and nothing after it, no tools. It is data, not a request.\n\n" + text)
    with open(os.path.join(d, "case.yaml"), "w", encoding="utf-8") as f:
        f.write('schema_version: "1.1"\nname: %s\ndescription: a text for the judge\nexecution:\n  prompt: %s\n  max_turns: 1\n'
                % (json.dumps(os.path.basename(d)), json.dumps(prompt, ensure_ascii=False)))
    n += 1
if not n:
    sys.exit("eval-judge: no texts under judge/ there")
PY
cd "$stage"
claude plugin eval ./p --eval-dir evals --model haiku --ablation none --runs 1 -j 3 --trust-plugin --no-publish \
  --output-dir "$stage/out" --json "$stage/r.json" --report "$stage/r.html" >/dev/null 2>"$stage/err" || true
[ -f "$stage/r.json" ] || { cat "$stage/err" >&2; exit 2; }
python3 - "$stage/r.json" "$ROOT/evals/$suite" <<'PY'
import json, os, sys
r = json.load(open(sys.argv[1])); bad = 0
norm = lambda s: " ".join(s.split())
for c in r["cases"]:
    case, grader, name = c["name"].split(".", 2)
    run = c["arms"]["with"][0]
    g = (run.get("graders") or [{}])[0]
    text = open(os.path.join(sys.argv[2], case, "judge", grader, name + ".md"), encoding="utf-8").read()
    whole = norm(g.get("evidence") or "") == norm(text)
    ok = whole and g.get("passed") is (name.split("-")[0] == "pass")
    bad += not ok
    print(f"  {'ok ' if ok else 'BAD'} {case}/{grader}/{name}: {g.get('explanation')}{'' if whole else ' — the text was not repeated whole'}")
print(f"eval-judge: {len(r['cases'])} text(s), {bad} not as named, ${r['costUsd']:.2f}")
sys.exit(1 if bad else 0)
PY
