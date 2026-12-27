#!/usr/bin/env python3
"""eval-regrade.py — re-score eval runs with a suite's `tool_used` graders, at $0.

    python3 scripts/eval-regrade.py --check  [--suite evals/intercom]
        Every case's fixtures/*.jsonl against its graders. Each verdict must equal
        fixtures/expected.json; exit 1 names every difference. Gate 15 of
        .githooks/pre-commit runs this when a grader or a fixture is staged.

    python3 scripts/eval-regrade.py --update [--suite evals/intercom]
        Rewrite each expected.json from the graders as they are now, printing every
        verdict that changes. Run it after reading what --check said, when the
        change is the one you meant; stage expected.json with the grader.

    python3 scripts/eval-regrade.py --from-result <results/dir> [--suite …] [--runs N]
        Turn a run kept with --keep-temp into fixtures: the tool calls only, run
        paths replaced by placeholders. Refuses a case unless re-scoring its fixture
        reproduces the harness's own verdict for every tool_used grader — the
        control that keeps a fixture honest.

    python3 scripts/eval-regrade.py --expand <grader.md>…
        Replace {{q}} and {{args}} (see MACROS) by their patterns in these files: the
        staged copy's, by scripts/eval-suite.sh.

Why: a grader is a claim too, and on 2026-12-02 two of them were wrong — one caught
words inside a letter's body, the next never matched at all, because the harness
tests `input_match` against the tool input as JSON (a quote is `\\"`) and the anchor
had been checked against the bare command. The second cost a $22 run in which every
positive grader failed on both versions (crystal intercom-skill-weight, DL #15, #17;
crystal skill-evals-upkeep, DL #2). Kept traces re-scored the same way the harness
scores reproduced 87 of 87 verdicts per version; that comparison is this script.

Only `tool_used` graders replay from a trace. `regex` graders read a file the run
wrote and `llm` graders call a model; neither is re-scored here.
"""
import argparse
import glob
import json
import os
import re
import sys

INF = float("inf")

# What every grader of a shell call needs and none can write by hand twice the same way:
# an argument may stand in quotes, and a separator inside quotes ends nothing. Written out
# as `+hop-hq +slug[^|;&]*--at` a grader failed an agent that quoted the address or put `;`
# in a title, and a `max: 0` one let the real failure through (2026-12-27, queue 117).
# The pattern meets the input as JSON: a shell `"` is `\\"` there, a newline `\\n`.
#   {{q}}     the edge of an argument: a quote or none, never half of one
#   {{args}}  the rest of this one command: quoted text whole, up to `|`, `;`, `&`
#             or a newline outside quotes
# scripts/eval-suite.sh expands them in the staged copy (--expand); the harness never
# sees the names.
MACROS = {
    "{{q}}": r"""(\\"|')?(?!\\"|')""",
    "{{args}}": r"""('[^']*'|\\"([^"\\]|\\[^"\\]|\\\\(\\.|[^"\\]))*\\"|[^|;&'"\\]|\\t|\\\\(\\.|[^"\\]))*""",
}


def expand(text, quoted=False):
    """The names replaced by their patterns; quoted: into a YAML double-quoted value."""
    for name, pat in MACROS.items():
        text = text.replace(name, pat.replace("\\", "\\\\").replace('"', '\\"') if quoted else pat)
    return text


def _unquote(v):
    v = v.strip()
    if len(v) >= 2 and v[0] == '"' and v[-1] == '"':
        out, i, body = [], 0, v[1:-1]
        esc = {'"': '"', "\\": "\\", "/": "/", "n": "\n", "t": "\t"}
        while i < len(body):
            c = body[i]
            if c == "\\" and i + 1 < len(body) and body[i + 1] in esc:
                out.append(esc[body[i + 1]])
                i += 2
                continue
            out.append(c)
            i += 1
        return "".join(out)
    if len(v) >= 2 and v[0] == "'" and v[-1] == "'":
        return v[1:-1].replace("''", "'")
    if re.fullmatch(r"-?\d+", v):
        return int(v)
    return v


def read_grader(path):
    """The frontmatter's top-level `key: value` lines — all a tool_used grader has."""
    text = open(path, encoding="utf-8").read()
    parts = text.split("\n---", 1)
    head = parts[0][4:] if text.startswith("---\n") else ""
    g = {"name": os.path.basename(path)[:-3]}
    for line in head.splitlines():
        if not line or line[0] in " \t#":
            continue
        k, sep, v = line.partition(":")
        if sep:
            v = _unquote(v)
            g[k.strip()] = expand(v) if isinstance(v, str) else v
    return g


def graders_of(case_dir):
    gs = [read_grader(p) for p in sorted(glob.glob(os.path.join(case_dir, "graders", "*.md")))]
    return [g for g in gs if g.get("type") == "tool_used"]


def subject(inp):
    # What the harness matches: the input as JSON, as JSON.stringify writes it.
    return json.dumps(inp, ensure_ascii=False, separators=(",", ":"))


def verdict(g, calls):
    pat = g.get("input_match")
    n = 0
    for c in calls:
        if c.get("name") != g.get("tool"):
            continue
        if pat is None or re.search(pat, subject(c.get("input", {}))):
            n += 1
    lo, hi = g.get("min", 1), g.get("max", INF)
    return lo <= n <= hi


def load_calls(path):
    with open(path, encoding="utf-8") as f:
        return [json.loads(l) for l in f if l.strip()]


def cases(suite):
    for d in sorted(glob.glob(os.path.join(suite, "*", ""))):
        name = os.path.basename(d.rstrip("/"))
        if name in ("results", "_lib"):
            continue
        yield name, d.rstrip("/")


def score_case(case_dir):
    gs = graders_of(case_dir)
    got = {}
    for fx in sorted(glob.glob(os.path.join(case_dir, "fixtures", "*.jsonl"))):
        calls = load_calls(fx)
        got[os.path.basename(fx)] = {g["name"]: verdict(g, calls) for g in gs}
    return got


def cmd_expand(paths):
    for p in paths:
        old = open(p, encoding="utf-8").read()
        new = expand(old, quoted=True)
        if re.search(r"^input_match:.*\{\{", new, re.M):
            sys.exit(f"eval-regrade: {p} names a pattern that is not one of {', '.join(MACROS)}")
        if new != old:
            with open(p, "w", encoding="utf-8") as f:
                f.write(new)
    return 0


# A run of "anything but a separator" written by hand: blind to quotes both ways.
BLIND = re.compile(r"\[\^[|;&]{3}\]")


def blind_graders(suite):
    n = 0
    for name, d in cases(suite):
        for p in sorted(glob.glob(os.path.join(d, "graders", "*.md"))):
            if any(l.startswith("input_match:") and BLIND.search(l) for l in open(p, encoding="utf-8")):
                n += 1
                print(f"  {name}: {os.path.basename(p)[:-3]} — a `;` inside a quoted title ends this pattern: "
                      "write {{args}} for the rest of the command, {{q}} around an address or a slug")
    return n


def cmd_check(suite, update=False):
    if not update and blind_graders(suite):
        return 1
    diffs = 0
    seen = 0
    for name, d in cases(suite):
        got = score_case(d)
        if not got:
            continue
        seen += len(got)
        exp_path = os.path.join(d, "fixtures", "expected.json")
        exp = json.load(open(exp_path, encoding="utf-8")) if os.path.exists(exp_path) else {}
        for fx, verdicts in got.items():
            for g, v in verdicts.items():
                e = exp.get(fx, {}).get(g)
                if e != v:
                    diffs += 1
                    was = "missing" if e is None else ("pass" if e else "fail")
                    print(f"  {name}/{fx}: {g} — expected {was}, now {'pass' if v else 'fail'}")
            for g in exp.get(fx, {}):
                if g not in verdicts:
                    diffs += 1
                    print(f"  {name}/{fx}: {g} — expected a verdict, the grader is gone")
        if update:
            with open(exp_path, "w", encoding="utf-8") as f:
                json.dump(got, f, ensure_ascii=False, indent=1, sort_keys=True)
                f.write("\n")
    if update:
        print(f"eval-regrade: expected verdicts rewritten ({diffs} changed, {seen} fixtures)")
        return 0
    if diffs:
        print(f"eval-regrade: {diffs} verdict(s) differ from fixtures/expected.json ({seen} fixtures).\n"
              "  A grader changed what it passes. Read each line above: if that is the change you meant,\n"
              "  run python3 scripts/eval-regrade.py --update and stage expected.json with the grader.",
              file=sys.stderr)
        return 1
    print(f"eval-regrade: {seen} fixture(s), every verdict as expected")
    return 0


SCRUB = [
    (re.compile(r"/private/var/folders/[^/\s\"']+/[^/\s\"']+/T/eval-intercom\.[A-Za-z0-9]+"), "/STAGE"),
    (re.compile(r"/private/tmp/e-[A-Za-z0-9]+"), "/RUN"),
    (re.compile(r"(/private)?/var/folders/[^/\s\"']+/[^/\s\"']+/T"), "/TMP"),
    (re.compile(r"/Users/[^/\s\"']+"), "/Users/USER"),
]


def scrub(x):
    if isinstance(x, str):
        for rx, rep in SCRUB:
            x = rx.sub(rep, x)
        return x
    if isinstance(x, list):
        return [scrub(i) for i in x]
    if isinstance(x, dict):
        return {k: scrub(v) for k, v in x.items()}
    return x


def trace_calls(path):
    calls = []
    for line in open(path, encoding="utf-8"):
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if d.get("type") != "assistant":
            continue
        for b in (d.get("message") or {}).get("content", []) or []:
            if isinstance(b, dict) and b.get("type") == "tool_use":
                calls.append({"name": b.get("name"), "input": b.get("input", {})})
    return calls


def cmd_from_result(suite, result_dir, runs):
    res = json.load(open(os.path.join(result_dir, "result.json"), encoding="utf-8"))
    label = os.path.basename(result_dir.rstrip("/")).split("-")[0]
    made = refused = 0
    for c in res["cases"]:
        d = os.path.join(suite, c["name"])
        if not os.path.isdir(d):
            continue
        gs = {g["name"]: g for g in graders_of(d)}
        for k, run in enumerate(c["arms"]["with"][:runs]):
            tp = run.get("tracePath") or ""
            if not os.path.exists(tp):
                print(f"  {c['name']} run {k}: no trace (run without --keep-temp?) — skipped")
                refused += 1
                continue
            calls = scrub(trace_calls(tp))
            bad = [hg["name"] for hg in run["graders"]
                   if hg["name"] in gs and verdict(gs[hg["name"]], calls) != hg["passed"]]
            if bad:
                print(f"  {c['name']} run {k}: re-scoring disagrees with the harness on {', '.join(bad)} — not written")
                refused += 1
                continue
            os.makedirs(os.path.join(d, "fixtures"), exist_ok=True)
            fx = os.path.join(d, "fixtures", f"{label}-r{k}.jsonl")
            with open(fx, "w", encoding="utf-8") as f:
                for call in calls:
                    f.write(json.dumps(call, ensure_ascii=False) + "\n")
            made += 1
    print(f"eval-regrade: {made} fixture(s) written, {refused} refused; now --update writes expected.json")
    return 1 if refused and not made else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--suite", help="one suite; without it, every folder of evals/ (--from-result: evals/intercom)")
    m = ap.add_mutually_exclusive_group(required=True)
    m.add_argument("--check", action="store_true")
    m.add_argument("--update", action="store_true")
    m.add_argument("--from-result", metavar="DIR")
    m.add_argument("--expand", metavar="GRADER", nargs="+")
    ap.add_argument("--runs", type=int, default=1, help="with --from-result: runs per case to keep (default 1)")
    a = ap.parse_args()
    if a.expand:
        return cmd_expand(a.expand)
    # Paths given on the line are the caller's; the suite is the repository's.
    from_result = os.path.abspath(a.from_result) if a.from_result else None
    root = os.popen("git rev-parse --show-toplevel 2>/dev/null").read().strip() or "."
    os.chdir(root)
    if from_result:
        return cmd_from_result(a.suite or "evals/intercom", from_result, a.runs)
    suites = [a.suite] if a.suite else sorted(p.rstrip("/") for p in glob.glob("evals/[!_]*/"))
    return max([cmd_check(s, update=a.update) for s in suites] or [0])


if __name__ == "__main__":
    sys.exit(main())
