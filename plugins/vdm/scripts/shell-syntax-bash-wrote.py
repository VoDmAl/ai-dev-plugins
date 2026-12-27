#!/usr/bin/env python3
"""shell-syntax-bash-wrote.py — the shell files a Bash call names that changed while it ran.

    shell-syntax-bash-wrote.py      a PostToolUse(Bash) payload on stdin
    → one path per line

Two conditions, for each alone is noisy: the command names the file — so a file another
session is writing next door stops nobody here — and its ctime falls inside the call,
counted back from now by `duration_ms`, so reading a broken file says nothing. The ctime,
not the mtime: `cp -p` and `mv` carry an old one along.

Not seen, and left to the pre-commit surface (`shell-syntax-check.sh --staged`): a file
whose path the command builds (`scripts/$f.sh`) or keeps in a script it runs, a shell file
without an extension, a command that failed (it gets no PostToolUse), one left in the
background.

@see docs/tasks/intercom-owner-step-and-own-arrival/workitem.md, DL #5
"""
import json
import os
import re
import sys
import time

SLACK = 5       # the hook starts some time after the call has ended
FRESH = 60      # no duration in the payload
NAME = re.compile(r"""[^\s'"`$<>|&;()=,:{}]+\.(?:sh|bash|zsh)(?![\w.])""")
INTO = re.compile(r"""(?:\bcd|\s-C)\s+(?:"([^"$`]+)"|'([^']+)'|([^\s'"$`;&|()]+))""")


def main():
    payload = json.load(sys.stdin)
    if payload.get("tool_name") != "Bash":
        return
    command = str((payload.get("tool_input") or {}).get("command") or "")
    here = payload.get("cwd") or os.getcwd()
    bases = [here] + [os.path.join(here, os.path.expanduser(next(filter(None, m))))
                      for m in INTO.findall(command)]
    took = payload.get("duration_ms")
    known = isinstance(took, (int, float)) and not isinstance(took, bool)
    since = time.time() - (took / 1000.0 + SLACK if known else FRESH)
    seen = set()
    for name in dict.fromkeys(NAME.findall(command)):
        for base in bases:
            path = os.path.realpath(os.path.join(base, os.path.expanduser(name)))
            if path in seen or "\n" in path or not os.path.isfile(path):
                continue
            seen.add(path)
            if os.stat(path).st_ctime >= since:
                print(path)


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8", errors="surrogateescape")
    main()
