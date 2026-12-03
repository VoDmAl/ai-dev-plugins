#!/usr/bin/env python3
"""Baseline for a bare-ticket-number check on the assistant's replies.

Prints counts only — never a key, a project or a context line — so its output
may be quoted in a public crystal. Read samples locally, by hand.

    python3 -I bare-number-baseline.py [days]      # default 30

A  — the reply names KEY-512 and, elsewhere, a bare 512 (the brief's case).
S  — KEY-512 was named earlier in the session (by the user or the assistant),
     this reply has the bare 512 and not the key.
B  — a bare 3–5 digit number right after a ticket word, no key anywhere in the
     reply (the brief's second sign).

Code spans and fenced blocks are cut before the search: paths, hashes, commands.

@see docs/tasks/bare-ticket-number-in-reply/workitem.md — DL #1
"""
import collections, glob, json, os, re, sys, time

root = os.path.expanduser("~/.claude/projects")
days = int(sys.argv[1]) if len(sys.argv) > 1 else 30
cut = time.time() - days * 86400

KEY = re.compile(r"\b([A-Z][A-Z\d]{1,15})-(\d{2,6})\b")
NUM = re.compile(r"(?<![\w.:/#\-])(\d{3,5})(?![\w.:/\-%])")
TRIG = re.compile(r"(задач\w*|тикет\w*|комментари\w*\s+в|ключ\w*|MR|issue|ticket|в|к|по)\s+$", re.I)


def text_of(d):
    c = (d.get("message") or {}).get("content")
    if isinstance(c, str):
        return c
    if not isinstance(c, list):
        return ""
    return "\n".join(x.get("text", "") for x in c if isinstance(x, dict) and x.get("type") == "text")


msgs = key_msgs = 0
n = collections.Counter()
proj = collections.defaultdict(set)
for f in glob.glob(os.path.join(root, "*", "*.jsonl")):
    try:
        if os.path.getmtime(f) < cut:
            continue
    except OSError:
        continue
    p = os.path.basename(os.path.dirname(f))
    seen = set()
    with open(f, errors="replace") as fh:
        for line in fh:
            try:
                d = json.loads(line)
            except Exception:
                continue
            ty = d.get("type")
            if ty not in ("assistant", "user"):
                continue
            raw = text_of(d)
            if not raw.strip():
                continue
            keys = KEY.findall(raw)
            kn = {num for _, num in keys}
            if ty == "assistant":
                t = re.sub(r"```.*?```", " ", raw, flags=re.S)
                t = re.sub(r"`[^`\n]*`", " ", t)
                s = KEY.sub(" ", t)
                msgs += 1
                key_msgs += bool(keys)
                a = sess = b = False
                for m in NUM.finditer(s):
                    num = m.group(1)
                    if num in kn:
                        a = True
                    elif num in seen:
                        sess = True
                    elif not keys and TRIG.search(s[max(0, m.start() - 25):m.start()]):
                        b = True
                for name, hit in (("A", a), ("S-only", sess and not a), ("B", b)):
                    if hit:
                        n[name] += 1
                        proj[name].add(p)
            seen |= kn

print(f"days={days} assistant text replies={msgs}, with a full key={key_msgs}")
for name in ("A", "S-only", "B"):
    print(f"{name}: {n[name]} replies in {len(proj[name])} projects")
