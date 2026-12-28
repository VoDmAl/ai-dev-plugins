#!/usr/bin/env python3
"""session-level.py — the model and effort a session's replies ran on, before a lesson is written.

`/vdm:learn` calls it at the cause. A failure at a lower level than the one asked
for is still the assistant's, but a rule written without knowing it is weighed
wrong: from 2026-12-22 to 12-27 sessions ran at `medium` where `xhigh` was meant,
and the failures of those days were read as failures of rules.

Usage:
  session-level.py                                  this session
  session-level.py <session id | transcript>        another one: each stretch at one level
  session-level.py [<session>] --at <time>          the reply given at that time
                   [--projects-dir DIR]

A session id may be its first characters, as retro-corpus.py prints them. A time
without a zone is the machine's own.

This session's level now is `$CLAUDE_EFFORT`; the model, and any earlier level, are
its transcript's. What a transcript says of a level is lib/reply_level.py.

The level asked for is vdx's answer, `vdx ai <project> --dry-run`: the `--effort` of
the command it would start the project's agent with, for an intercom session the one
of an intercom session. It is what the profile says now, not on the day of the
session, and the output says so. No vdx, no profile or no `--effort` in it: the
level is named and compared with nothing. The harness's own setting is not taken for
what was asked: it is the one that moved.

Exit: 0 = the level is known, 1 = not known, 2 = usage error or no such session.

@see docs/tasks/learn-retro-see-effort/workitem.md, DL #2
"""

import argparse
import glob
import json
import os
import re
import shutil
import subprocess
import sys
from datetime import datetime

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "lib"))
from owner_turns import MAIL_RE, start_line_of  # noqa: E402
from reply_level import UNKNOWN, below, request_level  # noqa: E402

SESSION_RE = re.compile(r"[0-9A-Za-z_-]+")
EFFORT_RE = re.compile(r"--effort[= ]([A-Za-z]+)")


def moment(text):
    """An ISO time as an aware datetime (the machine's zone when it names none), or None."""
    try:
        return datetime.fromisoformat(re.sub(r"[Zz]$", "+00:00", text.strip())).astimezone()
    except ValueError:
        return None


def transcripts_of(session, projects_dir):
    """The transcripts whose session id is, or begins with, `session`."""
    if not SESSION_RE.fullmatch(session):
        return []
    exact = glob.glob(os.path.join(projects_dir, "*", session + ".jsonl"))
    return exact or sorted(glob.glob(os.path.join(projects_dir, "*", session + "*.jsonl")))


def read(path):
    """→ (requests of the main thread as (time, model, effort), the session's folder,
    whether it is an intercom session). Only the lines that can matter are parsed: a
    transcript may run to a gigabyte."""
    requests, folder, mail = [], None, False
    with open(path, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            asks = '"api-request"' in line
            if not asks and folder is not None and '"SessionStart"' not in line:
                continue
            try:
                record = json.loads(line)
            except ValueError:
                continue
            if not isinstance(record, dict):
                continue
            cwd = record.get("cwd")
            if folder is None and isinstance(cwd, str) and cwd.strip("/"):
                folder = cwd
            start = start_line_of(record.get("attachment"))
            if start is not None:
                mail = bool(MAIL_RE.search(start))
            level = request_level(record)
            at = moment(str(record.get("timestamp") or "")) if level else None
            if at is not None:
                requests.append((at,) + level)
    return requests, folder, mail


def asked_for(folder, mail):
    """The effort vdx would start this project's agent with, or None."""
    vdx = shutil.which("vdx")
    if vdx is None or not folder or not os.path.isdir(folder):
        return None
    command = [vdx, "ai", folder, "--no-input", "--dry-run"] + (["--intercom"] if mail else [])
    try:
        out = subprocess.run(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                             stderr=subprocess.DEVNULL, timeout=20).stdout.decode("utf-8", "replace")
    except (OSError, subprocess.SubprocessError):
        return None
    for line in out.splitlines():
        if line.strip().startswith("agent:"):
            named = EFFORT_RE.findall(line)
            return named[-1] if named else None
    return None


def main(argv):
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("session", nargs="?", help="a session id, its first characters, or a transcript")
    ap.add_argument("--at", help="the time of the reply that failed")
    config = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
    ap.add_argument("--projects-dir", default=os.path.join(config, "projects"))
    args = ap.parse_args(argv)
    at = None
    if args.at:
        at = moment(args.at)
        if at is None:
            print("session-level: --at wants a time, YYYY-MM-DDTHH:MM", file=sys.stderr)
            return 2

    own = args.session is None
    session = args.session or os.environ.get("CLAUDE_CODE_SESSION_ID") or ""
    effort_now = os.environ.get("CLAUDE_EFFORT") if own and at is None else None
    if session.endswith(".jsonl"):
        found = [session] if os.path.isfile(session) else []
    else:
        found = transcripts_of(session, args.projects_dir)
    if len(found) > 1:
        print("session-level: %d sessions begin with %s — name one:\n%s" % (len(found), session, "\n".join(
            "  " + os.path.splitext(os.path.basename(f))[0] for f in found)), file=sys.stderr)
        return 2
    if not found and not effort_now:
        print("session-level: no transcript of %s under %s"
              % ("session " + session if session else "this session", args.projects_dir), file=sys.stderr)
        return 2
    requests, folder, mail = [], None, False
    if found:
        try:
            requests, folder, mail = read(found[0])
        except OSError as e:
            print("session-level: cannot read the transcript: %s" % e, file=sys.stderr)
            return 2
        session = os.path.splitext(os.path.basename(found[0]))[0]

    # Stretches at one level, each from the request that began it.
    if at is not None:
        requests = [r for r in requests if r[0] <= at][-1:]
    stretches = []
    for when, model, effort in requests:
        if not stretches or stretches[-1][1:] != (model, effort):
            stretches.append((when, model, effort))
    if effort_now and (not stretches or stretches[-1][2] != effort_now):
        stretches.append((None, stretches[-1][1] if stretches else "model " + UNKNOWN, effort_now))

    name = "session " + (session[:8] or UNKNOWN)
    if not stretches:
        print("%s · level unknown: no request of it is recorded%s"
              % (name, " before that time" if at is not None else ""))
        return 1
    if len(stretches) == 1:
        print("%s · %s · effort %s" % ((name,) + stretches[0][1:]))
    else:
        print("%s · the level changed inside it; for the reply that failed: --at <time of the reply>" % name)
        for when, model, effort in stretches:
            print("  %s · %s · effort %s" % (when.astimezone().strftime("%Y-%m-%d %H:%M %Z") if when else "now",
                                             model, effort))
    asked = asked_for(folder or (os.getcwd() if own else None), mail)
    if asked:
        low = [below(s[2], asked) for s in stretches]
        print("asked for: %s (the vdx profile as it stands now)%s" % (
            asked, " — this ran BELOW it" if all(low) else " — part of this ran BELOW it" if any(low) else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
