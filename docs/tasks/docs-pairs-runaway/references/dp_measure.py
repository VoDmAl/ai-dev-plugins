"""Read-only measurement of docs-pairs --worktree on a repository.

Usage: python3 -I dp_measure.py <repo> <docs-pairs.py> [timeout]
Prints: change size, identifier count, doc count/bytes, and git grep timings
for variants of the same search. Writes nothing in <repo>.
"""
import importlib.util
import os
import subprocess
import sys
import time

repo, lib = sys.argv[1], sys.argv[2]
TMO = int(sys.argv[3]) if len(sys.argv) > 3 else 60
os.environ["GIT_OPTIONAL_LOCKS"] = "0"
os.chdir(repo)

spec = importlib.util.spec_from_file_location("dp", lib)
dp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dp)

text = dp.git(["diff-index", "-p", "HEAD", "-U0", "--no-renames"])
removed, touched = dp.parse_diff(text or "")
untracked = dp.nul_list(dp.git(["ls-files", "-z", "-o", "--exclude-standard"]))
touched |= set(untracked)
code = {p for p in touched
        if not dp.is_doc(p) and not dp.SKIP_CODE.search(p)
        and not any(d in dp.SKIP_DIRS for d in p.split("/")[:-1])}
ids = set()
per_file = {}
for p in code:
    if not dp.TEST_PATH.search(p):
        got = dp.identifiers(removed.get(p, []))
        per_file[p] = len(got)
        ids |= got
docs_all = dp.nul_list(dp.git(["ls-files", "-z", "-co", "--exclude-standard", "--", *dp.DOC_SPEC]))
docs = [d for d in docs_all if dp.is_doc(d) and dp.doc_in_scope(d)]
size = sum(os.path.getsize(d) for d in docs_all if os.path.isfile(d))
print(f"diff bytes={len(text or '')} touched={len(touched)} untracked={len(untracked)} code(non-doc)={len(code)}")
print(f"ids={len(ids)}  md listed={len(docs_all)} ({size/1e6:.1f} MB)  in scope={len(docs)}")
top = sorted(per_file.items(), key=lambda kv: -kv[1])[:8]
print("ids per changed code file (top):", top)
print("sample ids:", sorted(ids)[:15])

pat = ("\n".join(sorted(ids)) + "\n").encode()


def run(label, args, input_=pat):
    t = time.monotonic()
    try:
        r = subprocess.run(["git", *args], input=input_, capture_output=True, timeout=TMO)
        dt = time.monotonic() - t
        lines = r.stdout.count(b"\n")
        print(f"{label:<44} {dt:7.2f}s  rc={r.returncode} out-lines={lines}")
        return r.stdout
    except subprocess.TimeoutExpired:
        print(f"{label:<44} >{TMO}s  (timed out)")
        return None


base = ["grep", "-z", "-I", "-F"]
tail = ["--untracked", "--", *dp.DOC_SPEC]
if ids:
    run("as shipped: -o -w -F -f", [*base[:2], "-o", *base[2:], "-w", "-f", "-", *tail])
    run("-o -F -f   (no -w)", [*base[:2], "-o", *base[2:], "-f", "-", *tail])
    run("-l -w -F -f (names only)", [*base, "-l", "-w", "-f", "-", *tail])
    run("-l -F -f   (names only, no -w)", [*base, "-l", "-f", "-", *tail])
    one = sorted(ids)[0]
    run(f"one id, -o -w ({one[:20]})", [*base[:2], "-o", *base[2:], "-w", "-e", one, *tail], None)
