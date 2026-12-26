#!/usr/bin/env python3
"""pending-surface.py — when does the start of a session remind of the items in a file?

    pending-surface.py <project root> <vdm plugin root> <file>…

For `list-open-crystals.sh --surface <file>` (/vdm:wrap): per file named, a line
`F<TAB><file>` and one per open item, `<state><TAB><day><TAB><item>`:

    past    its date is past or within the week: a start reminds of it already
    from    a start reminds of it from <day>, and is silent until then
    none    no date: no start reminds of it
    unread  (alone) no start reads this file

The answer is vdm-comms' own, `comms-pending.py --json`: which files a project declares
and what an item is are its contract, and nothing here restates them. What is ours is the
address. In the eval of 2026-12-26 six agents of six did not load the skill that knows it:
they searched the disk, and one that found nothing answered from memory
(docs/tasks/wrap-phrase-held-by-pending/workitem.md, DL #3).

Exit 3 with a reason on stdout when there is nobody to ask: vdm-comms is not installed or
is switched off, or it failed. That is «not checked», never «nothing reminds».
"""
import datetime
import json
import os
import re
import subprocess
import sys

# comms-pending.py's SOON_DAYS: a start names an item this many days ahead. Held equal by
# tests/crystal-hydrate.test.sh, which asks its `--brief` on both sides of the day.
SOON_DAYS = 7
OPEN_RE = re.compile(r"^\s*- \[ \]\s+(.*)$")


def read_json(path):
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def section(data, key):
    value = data.get(key)
    return value if isinstance(value, dict) else {}


def neighbour(root, plugin_root):
    """vdm-comms as this session has it: beside this plugin in a checkout, else as the
    harness recorded its install — not the newest folder of the cache."""
    beside = os.path.join(os.path.dirname(os.path.abspath(plugin_root)), "vdm-comms")
    if os.path.isfile(os.path.join(beside, "scripts", "comms-pending.py")):
        return beside
    home = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
    enabled = {}
    for path in (os.path.join(home, "settings.json"),
                 os.path.join(root, ".claude", "settings.json"),
                 os.path.join(root, ".claude", "settings.local.json")):
        enabled.update(section(read_json(path), "enabledPlugins"))
    installed = section(read_json(os.path.join(home, "plugins", "installed_plugins.json")), "plugins")
    for key, entries in installed.items():
        if key.split("@")[0] != "vdm-comms" or not enabled.get(key) or not isinstance(entries, list):
            continue
        for entry in entries:
            if not isinstance(entry, dict):
                continue
            where = entry.get("projectPath")
            if where and os.path.realpath(where) != os.path.realpath(root):
                continue
            path = entry.get("installPath") or ""
            if os.path.isfile(os.path.join(path, "scripts", "comms-pending.py")):
                return path
    return None


def one_line(text):
    return re.sub(r"\s+", " ", text).strip()


def main(argv):
    root, plugin_root, files = os.path.abspath(argv[0]), argv[1], argv[2:]
    comms = neighbour(root, plugin_root)
    if not comms:
        print("vdm-comms is not installed or not enabled here")
        return 3
    try:
        run = subprocess.run(
            [sys.executable, os.path.join(comms, "scripts", "comms-pending.py"), "--json", "--project-root", root],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
        out = run.stdout.decode("utf-8", "replace").strip()
        data = json.loads(out) if out else {}
    except (OSError, ValueError, subprocess.TimeoutExpired):
        run, data = None, {}
    if run is None or run.returncode != 0:
        print("comms-pending.py failed")
        return 3
    by_file = {}
    for item in data.get("items", []):
        by_file.setdefault(os.path.realpath(os.path.join(root, item["file"])), []).append(item)
    today = datetime.date.fromisoformat(data["today"]) if data else None
    for name in files:
        path = os.path.realpath(os.path.join(root, name))
        print("F\t%s" % one_line(name))
        items = by_file.get(path)
        if not items:
            print("unread\t\t")
            continue
        seen = set()
        for item in items:
            seen.add(item["line_no"])
            text = one_line(OPEN_RE.sub(r"\1", item["line"]))
            if not item["due"]:
                print("none\t\t%s" % text)
                continue
            day = datetime.date.fromisoformat(item["due"]) - datetime.timedelta(days=SOON_DAYS)
            print("%s\t%s\t%s" % ("past" if day <= today else "from", day.isoformat(), text))
        # An open checkbox the contract does not count is one no start knows of.
        with open(path, encoding="utf-8") as fh:
            for number, line in enumerate(fh, 1):
                m = OPEN_RE.match(line)
                if m and number not in seen:
                    print("none\t\t%s" % one_line(m.group(1)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
