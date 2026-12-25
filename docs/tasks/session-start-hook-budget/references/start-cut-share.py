#!/usr/bin/env python3
"""How many session starts lost the crystals' text: read-only, prints numbers only.

  python3 start-cut-share.py <from: YYYY-MM-DD[THH:MM]> [<to>]      (UTC)

Reads the harness's transcripts on this machine. Per start whose crystal hook printed
something: did the session get the text whole, or the 2 KB preview of a file; how long
was it, in the harness's unit (UTF-16); and how many starts the harness cut the hook off
at its time limit, when the session gets nothing at all.
"""
import datetime, glob, json, os, sys

lo = sys.argv[1]
hi = sys.argv[2] if len(sys.argv) > 2 else "9999"
since = datetime.datetime.fromisoformat(lo).replace(tzinfo=datetime.timezone.utc).timestamp()
u16 = lambda s: len(s.encode("utf-16-le", "surrogatepass")) // 2
whole = away = unknown = cancelled = longest_whole = longest = 0
shortest_away, projects, ms = None, set(), []
for f in glob.glob(os.path.expanduser("~/.claude/projects/*/*.jsonl")):
    if os.path.getmtime(f) < since:
        continue
    given, printed = [], []
    for line in open(f, encoding="utf-8", errors="replace"):
        if "SessionStart" not in line or ("[crystal]" not in line and "crystal-hydrate" not in line):
            continue
        try:
            d = json.loads(line)
        except ValueError:
            continue
        a = d.get("attachment") or {}
        if a.get("hookEvent") != "SessionStart" or not lo <= (d.get("timestamp") or "") < hi:
            continue
        if a["type"] == "hook_cancelled" and "crystal-hydrate" in (a.get("command") or ""):
            cancelled += 1
        elif a["type"] == "hook_additional_context":
            given += a["content"] if isinstance(a["content"], list) else [a["content"]]
        elif a["type"] == "hook_success" and "crystal-hydrate" in (a.get("command") or ""):
            try:
                printed.append(json.loads(a["stdout"])["hookSpecificOutput"]["additionalContext"].strip())
                ms.append(int(a.get("durationMs") or 0))
            except (ValueError, KeyError, TypeError):
                pass
    for t in printed:
        n = u16(t)
        longest = max(longest, n)
        if any(t in g for g in given):
            whole += 1
            longest_whole = max(longest_whole, n)
        elif not any("Output too large" in g and t[:200] in g for g in given):
            unknown += 1      # no record of what the session was given
        else:
            away += 1
            shortest_away = n if shortest_away is None else min(shortest_away, n)
            projects.add(os.path.dirname(f))
ms.sort()
total = whole + away
print(f"starts with a text: {total}; whole {whole}, put away {away} ({100 * away // max(total, 1)}%), in {len(projects)} projects; no record of delivery: {unknown}")
print(f"longest whole {longest_whole}, shortest put away {shortest_away}, longest {longest} characters")
print(f"cut off at the time limit: {cancelled}; the hook took {ms[len(ms) // 2] if ms else 0} ms at the median, {ms[-1] if ms else 0} at most")
