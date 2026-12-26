#!/usr/bin/env python3
"""owner-write.py — install a changed file of facts about the owner, or refuse to.

`~/.claude/vdm/owner.md` reaches every session on the machine. It has no history
of its own, `~/.claude` travels between machines by Syncthing, and until vdm
2.127.0 a line was put in by an edit: two sessions wrote over each other without
a word. So the file is replaced whole, by this script, as the rules layer is by
rules-write.py (the common half is lib/layer_write.py):

  * `--hash` prints the fingerprint, `absent` when there is no file. The write is
    refused if the file changed since (exit 3), if Syncthing has changes on the
    way or left a conflict copy beside it (exit 4);
  * the candidate is read here first: no file, not text, or not one line of fact
    is a refusal (exit 2), and so is one that does not fit what a session
    receives (`owner-facts.sh --measure`, exit 5);
  * a fact line of the live file that the candidate does not carry as it stands
    has to be meant (exit 6). A corrected line and a lost one look the same from
    here, so whoever writes says how many go: `--gone N`, exactly. The refusal
    shows the lines that go and the lines that are new. More named than go is a
    refusal too: a correction that left the wrong fact standing beside the new
    one. Not the owner's word, as a heading of the layer is: nothing points at a
    line of this file, and a wrong fact is corrected by the session that heard so;
  * the version it replaces goes to `~/.claude/vdm/history/owner-*.md`, the last
    50 kept, counted apart from the layer's, and the line that puts it back is
    printed.

Usage:
  owner-write.py --hash
  owner-write.py --base HASH CANDIDATE [--gone N] [--session ID]

Exit: 0 written · 2 usage, or a candidate or live file that cannot be used ·
3 the file changed since HASH · 4 Syncthing has changes on the way, or a conflict
copy lies beside the file · 5 the candidate does not fit the output · 6 the fact
lines that go are not the number named.

Environment: VDM_OWNER_SYNC_CHECK — `off`, or the command to ask instead of
`syncthing-caught-up`; VDM_OWNER_HISTORY_KEEP — versions kept (default 50).

@see plugins/vdm/skills/learn/SKILL.md — "→ Facts about the owner"
@see docs/tasks/hq-lessons-core/workitem.md — DL #20
"""

import argparse
import os
import subprocess
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "lib"))
import layer_write  # noqa: E402  (the path is set above)

HERE = os.path.dirname(os.path.abspath(__file__))
OWNER_FACTS = os.path.join(HERE, "owner-facts.sh")


def say(text):
    print("owner-write: %s" % text, file=sys.stderr)


def facts(path):
    """The lines of a file that ride, by the hook's own reading of it."""
    run = subprocess.run(["bash", OWNER_FACTS, "--facts", path], capture_output=True, encoding="utf-8")
    if run.returncode != 0:
        raise OSError(run.stderr.strip() or "owner-facts.sh failed on %s" % path)
    return [line.rstrip() for line in run.stdout.splitlines()]


def missing(these, there):
    """Lines of `these` that `there` does not have, each once."""
    return [line for line in dict.fromkeys(these) if line not in set(there)]


def changed(path, base, now):
    say("%s changed since it was read (%s, now %s) — another session or machine wrote it; read it again and make "
        "the change in the file as it is now" % (path, base[:12], now[:12]))
    return 3


def write(args, path):
    try:
        with open(args.candidate, encoding="utf-8") as fh:
            text = fh.read()
        new = facts(args.candidate)
    except (OSError, UnicodeDecodeError) as e:
        say("cannot read the candidate: %s" % e)
        return 2
    if not new:
        say("the candidate has no fact in it — refusing to replace the file with it")
        return 2
    now = layer_write.fingerprint(path)
    if now != args.base:
        return changed(path, args.base, now)
    old = facts(path) if now != "absent" else []
    why = layer_write.sync_refusal(path, os.environ.get("VDM_OWNER_SYNC_CHECK"), "owner-write")
    if why:
        say(why)
        return 4
    measured = subprocess.run(["bash", OWNER_FACTS, "--measure", args.candidate], capture_output=True, encoding="utf-8")
    if measured.returncode != 0:
        sys.stderr.write(measured.stdout + measured.stderr)
        say("the candidate does not fit what a session receives — nothing written; merge lines, or replace one "
            "that no longer holds")
        return 5
    gone, added = missing(old, new), missing(new, old)
    if len(gone) != args.gone:
        for line in gone:
            print("  goes: %s" % line, file=sys.stderr)
        for line in added:
            print("  new:  %s" % line, file=sys.stderr)
        if len(gone) > args.gone:
            say("%d fact line(s) of the file are not in the candidate as they stand, --gone names %d — nothing "
                "written. A corrected line counts as gone. All of them meant: --gone %d; one that is not: put it back"
                % (len(gone), args.gone, len(gone)))
        else:
            say("--gone names %d fact line(s), and %d go — nothing written. A corrected fact replaces its line: the "
                "old one still stands in the candidate. Nothing was to go: leave --gone out"
                % (args.gone, len(gone)))
        return 6
    keep = int(os.environ.get("VDM_OWNER_HISTORY_KEEP", "50") or 50)
    written, saved = layer_write.install(path, text, args.base, args.session, keep)
    if not written:
        return changed(path, args.base, layer_write.fingerprint(path))
    print("owner-write: written %s%s" % (path, " — the previous version is %s" % saved if saved else ""))
    for line in gone:
        print("  gone: %s" % line)
    for line in added:
        print("  new:  %s" % line)
    if saved:
        print("owner-write: to put it back: \"%s\" --base %s \"%s\"%s" % (
            os.path.abspath(__file__), layer_write.fingerprint(path), saved,
            " --gone %d" % len(added) if added else ""))
    sys.stdout.write(measured.stdout)
    return 0


def main(argv):
    ap = argparse.ArgumentParser(prog="owner-write.py")
    ap.add_argument("--hash", action="store_true")
    ap.add_argument("--base", metavar="HASH")
    ap.add_argument("--gone", type=int, default=0, metavar="N")
    ap.add_argument("--session", default=os.environ.get("CLAUDE_CODE_SESSION_ID", ""))
    ap.add_argument("candidate", nargs="?")
    args = ap.parse_args(argv)
    path = layer_write.live_path("owner.md")
    try:
        if os.path.islink(path) and not os.path.exists(path):
            raise OSError("%s is a link to a file that is not there" % path)
        if args.hash:
            print(layer_write.fingerprint(path))
            return 0
        if not args.base or not args.candidate:
            ap.print_usage(sys.stderr)
            return 2
        return write(args, path)
    except (OSError, UnicodeDecodeError) as e:
        say("the facts file cannot be used: %s" % e)
        return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
