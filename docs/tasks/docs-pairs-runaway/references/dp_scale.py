"""Read-only: how `git grep -o -F -f` time grows with the number of patterns
and with the hits, on one repository. Usage: dp_scale.py <repo> <docs-pairs.py>"""
import importlib.util
import os
import random
import subprocess
import sys
import time

repo, lib = sys.argv[1], sys.argv[2]
os.environ["GIT_OPTIONAL_LOCKS"] = "0"
os.chdir(repo)
spec = importlib.util.spec_from_file_location("dp", lib)
dp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dp)

text = dp.git(["diff-index", "-p", "HEAD", "-U0", "--no-renames"])
removed, touched = dp.parse_diff(text or "")
ids = set()
for p in touched:
    if not dp.is_doc(p) and not dp.TEST_PATH.search(p):
        ids |= dp.identifiers(removed.get(p, []))
ids = sorted(ids)
tail = ["--untracked", "--", *dp.DOC_SPEC]


def t(args, pats, tmo=60):
    s = time.monotonic()
    try:
        r = subprocess.run(["git", "grep", "-z", "-I", "-F", *args, "-f", "-", *tail],
                           input=("\n".join(pats) + "\n").encode(), capture_output=True, timeout=tmo)
        return time.monotonic() - s, r.stdout
    except subprocess.TimeoutExpired:
        return None, b""


# Hits per id with -c over all docs (one fast pass each would be N passes; use -o on small sets instead).
random.seed(1)
for n in (25, 50, 100, 200):
    sub = random.sample(ids, n)
    dt_l, out_l = t(["-l", "-w"], sub)
    dt_o, out_o = t(["-o", "-w"], sub)
    hits = out_o.count(b"\n")
    files = out_l.count(b"\0")
    fmt = lambda x: f"{x:6.2f}s" if x is not None else "  >60s"
    print(f"n={n:4}  -l {fmt(dt_l)} files={files:4}   -o {fmt(dt_o)} hits={hits}")
