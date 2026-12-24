#!/usr/bin/env python3
"""What this session staged itself, written into the records of its waiting lines.

Called by git-guard-own-stage.sh with the scope directory and the harness's
payload on stdin. A line's record, `<stem>.staged`, holds what its paths had
staged at the prep, one `<mode> <blob> <status>\\t<path>` a line, as the line
itself prints it when it runs; an entry not in the record stops the line.

After a Bash call, an entry is this session's when the call's `git add` (or
another command writing the index) names its path. Where the names cannot be
read — a variable, `$( )`, xargs, a nested shell — it is this session's when it
appeared during the call: the entries there before it were noted by PreToolUse.
"""
import fnmatch
import json
import os
import subprocess
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib"))
from shellwords import simple_commands  # noqa: E402

WRITES = {"add", "stage", "rm", "mv", "reset", "restore", "checkout", "switch",
          "apply", "stash", "update-index"}
VALUED = {"-C", "-c", "--git-dir", "--work-tree", "--namespace"}
UNREAD = set("$`{")


def git(base, *args):
    """Only commands that never refresh the index: a hook must not rewrite
    .git/index (tests/hook-index-writes.test.sh)."""
    r = subprocess.run(["git", "-C", base, *args], capture_output=True, timeout=20)
    if r.returncode != 0:
        raise OSError(r.stderr)
    return r.stdout


def staged(base, paths):
    """The entries of these paths that differ from HEAD, in the record's form."""
    try:
        git(base, "rev-parse", "-q", "--verify", "HEAD")
        against = "HEAD"
    except OSError:  # before the first commit: the empty tree, as in the line
        against = os.fsdecode(git(base, "hash-object", "-t", "tree", "/dev/null")).strip()
    out = git(base, "-c", "core.quotePath=false", "diff-index", "--cached", "--no-renames", against, "--", *paths)
    entries = []
    for line in out.split(b"\n"):
        if line:
            f = line.split(b" ", 4)
            entries.append(b" ".join((f[1], f[3], f[4])))
    return entries


def named(command, cwd):
    """(absolute paths and patterns the command's git calls name, whether some
    of what it stages could not be read)."""
    try:
        commands = simple_commands(command)
    except ValueError:
        return [], True
    names, unread, seen, here = [], False, False, cwd
    for argv in commands:
        if argv[0] == "cd" and len(argv) > 1:
            here = os.path.join(here, argv[-1])
            continue
        for i, word in enumerate(argv):
            if os.path.basename(word) != "git":
                continue
            at, j = here, i + 1
            while j < len(argv) and argv[j].startswith("-"):
                if argv[j] == "-C" and j + 1 < len(argv):
                    at = os.path.join(at, argv[j + 1])
                j += 2 if argv[j] in VALUED else 1
            if j >= len(argv) or argv[j] not in WRITES:
                continue
            seen = True
            rest = argv[j + 1:]
            words = [w for w in rest if not w.startswith("-")]
            if argv[j] in ("add", "stage") and any(w in ("-A", "--all", "-u", "--update") for w in rest) and not words:
                if UNREAD & set(at):
                    unread = True
                else:
                    names.append((at,))     # the whole tree of the repository there
                continue
            if not words or i or UNREAD & set("".join(words) + at):
                unread = True
            names += [os.path.join(at, w) for w in words if not UNREAD & set(w + at)]
            break
    return names, unread or not seen


def covers(name, path, top):
    """A name of the command covers this path of the repository."""
    if isinstance(name, tuple):
        try:
            return os.path.realpath(os.fsdecode(git(name[0], "rev-parse", "--show-toplevel")).rstrip("\n")) == top
        except OSError:
            return False
    full = os.path.normpath(name)
    parent = os.path.realpath(os.path.dirname(full))
    rel = os.path.relpath(os.path.join(parent, os.path.basename(full)), top)
    return rel == "." or path == rel or path.startswith(rel + "/") or fnmatch.fnmatchcase(path, rel)


def write(path, entries):
    tmp = f"{path}.tmp.{os.getpid()}"
    with open(tmp, "wb") as f:
        f.write(b"".join(e + b"\n" for e in entries))
    os.replace(tmp, path)


def update(stem, event, command, cwd):
    with open(stem + ".base", encoding="utf-8", errors="surrogateescape") as f:
        base = f.readline().rstrip("\n")
    with open(stem + ".paths", "rb") as f:
        paths = [p for p in f.read().split(b"\0") if p]
    now = staged(base, paths)
    if event == "PreToolUse":
        write(stem + ".before", now)
        return
    before = None
    if os.path.exists(stem + ".before"):
        with open(stem + ".before", "rb") as f:
            before = set(f.read().split(b"\n"))
        os.remove(stem + ".before")
    with open(stem + ".staged", "rb") as f:
        record = [e for e in f.read().split(b"\n") if e]
    new = [e for e in now if e not in set(record)]
    if not new:
        return
    top = os.path.realpath(os.fsdecode(git(base, "rev-parse", "--show-toplevel")).rstrip("\n"))
    names, unread = named(command, cwd)
    own = []
    for entry in new:
        path = os.fsdecode(entry.split(b"\t", 1)[1])
        if any(covers(n, path, top) for n in names) or (unread and before is not None and entry not in before):
            own.append(entry)
    if own:
        gone = {e.split(b"\t", 1)[1] for e in own}
        write(stem + ".staged", [e for e in record if e.split(b"\t", 1)[1] not in gone] + own)


def main():
    scope = sys.argv[1]
    data = json.load(sys.stdin)
    command = (data.get("tool_input") or {}).get("command") or ""
    cwd = data.get("cwd") or os.getcwd()
    for name in os.listdir(scope):
        if name.endswith(".staged") and os.path.exists(os.path.join(scope, name[:-7] + ".txt")):
            try:
                update(os.path.join(scope, name[:-7]), data.get("hook_event_name"), command, cwd)
            except (OSError, ValueError, subprocess.SubprocessError):
                continue


if __name__ == "__main__":
    main()
