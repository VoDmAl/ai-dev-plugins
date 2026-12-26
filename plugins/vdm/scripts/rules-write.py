#!/usr/bin/env python3
"""rules-write.py — install a rewritten shared rules layer, or refuse to.

A lesson about how the assistant works is folded into the whole layer
(`~/.claude/vdm/rules.md`) by a subagent, which may rewrite one rule or several
(crystal rules-dream, DL #2). A rewrite destroys the text it replaces, and the
file has no history of its own: `~/.claude` is synced between the owner's
machines by Syncthing, and parallel sessions write the same file. So the
rewrite is installed by this script and never by an edit:

  * `--hash` prints the file's fingerprint. The subagent gets it with the text
    it reads; the write is refused if the file changed since (exit 3) — a
    neighbouring session's lesson would otherwise vanish without a trace;
  * Syncthing is asked whether changes to the file are still on their way, and
    a conflict copy beside it is a refusal too (exit 4): either means another
    machine's edit is not in the text the subagent read;
  * the candidate's layer must fit the hook's budget (`shared-rules.sh
    --measure`), or nothing is written (exit 5);
  * a heading the candidate no longer has is the owner's to remove: memory
    records in every project point at rules by heading (`shared: rules.md →
    <heading>`). Without their words in `--owner-word` nothing is written
    (exit 6), and the words are looked up in what the human typed in this
    session's transcript: the one who passes them is the one the gate holds.
    What it cannot see is whether the words were about this heading — a bare
    "yes" to something else passes. Everything else a session installs on its own — the owner's word
    of 2026-12-02: autonomy within the gates, and this is the gate (crystal
    learn-install-and-deep-pass, DL #2, #3);
  * the version it replaces goes to `~/.claude/vdm/history/`, the last 50 kept,
    and the line that puts it back is printed.

The fingerprint, the question to Syncthing, the history and the rename are
lib/layer_write.py's, one copy with owner-write.py.

`--diff` prints how the layer — headings and first paragraphs, what a session
receives — differs between the live file and a candidate: exit 0 when it does
not, 1 when it does, and names the headings that would go.

Usage:
  rules-write.py --hash
  rules-write.py --diff CANDIDATE
  rules-write.py --base HASH CANDIDATE [--session ID] [--owner-word '<verbatim>']

Exit: 0 written / layer unchanged · 1 layer differs (--diff) · 2 usage or a
candidate with no rules · 3 the file changed since HASH · 4 Syncthing has
changes on the way, or a conflict copy lies beside the file · 5 the candidate
does not fit the layer · 6 a heading would go, and no word of the owner's in
this session says so.

Environment: VDM_RULES_SYNC_CHECK — `off`, or the command to ask instead of
`syncthing-caught-up`; VDM_RULES_HISTORY_KEEP — versions kept (default 50).
"""

import argparse
import difflib
import os
import re
import subprocess
import sys

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "lib"))
import layer_write  # noqa: E402  (the path is set above)
from layer_write import fingerprint  # noqa: E402

SHARED_RULES = os.path.join(HERE, "shared-rules.sh")
INTERCOM_COMMON = os.path.join(HERE, "intercom-common.sh")
RULE_RE = re.compile(r"(?m)^## \S")
HEADING_RE = re.compile(r"(?m)^## (.+?)[ \t]*$")


def layer(path=None):
    """The rules as a session receives them, from the hook itself."""
    cmd = ["bash", SHARED_RULES, "--layer"] + ([path] if path else [])
    return subprocess.run(cmd, capture_output=True, text=True).stdout


def headings_gone(path, text):
    """Rule headings of the live file that the candidate does not have."""
    try:
        with open(path, encoding="utf-8") as fh:
            live = HEADING_RE.findall(fh.read())
    except FileNotFoundError:
        return []
    kept = set(HEADING_RE.findall(text))
    return [h for h in live if h not in kept]


def word_refusal(word):
    """A reason the owner's word does not count, or None. The session is the
    harness's own id, not `--session`: that one the caller writes."""
    if not word.strip():
        return "ask them and pass their answer: --owner-word '<verbatim>'"
    sid = os.environ.get("CLAUDE_CODE_SESSION_ID", "")
    rc = subprocess.run(["bash", "-c", '. "$1"; intercom_word_said "$2" "$3"', "_",
                         INTERCOM_COMMON, sid, word], capture_output=True).returncode
    if rc == 0:
        return None
    if rc == 1:
        return ("the words passed are not in anything the user typed in this session — quote a run of their "
                "message exactly, or ask them")
    return ("there is no transcript of this session to find the words in — install from the session "
            "the owner answered in")


def changed(path, base, now):
    print("rules-write: %s changed since it was read (%s, now %s) — another session or machine wrote it; "
          "fold the lesson into the file as it is now" % (path, base[:12], now[:12]), file=sys.stderr)
    return 3


def main(argv):
    ap = argparse.ArgumentParser(prog="rules-write.py")
    ap.add_argument("--hash", action="store_true")
    ap.add_argument("--diff", metavar="CANDIDATE")
    ap.add_argument("--base", metavar="HASH")
    ap.add_argument("--session", default=os.environ.get("CLAUDE_CODE_SESSION_ID", ""))
    ap.add_argument("--owner-word", default="", metavar="VERBATIM")
    ap.add_argument("candidate", nargs="?")
    args = ap.parse_args(argv)
    path = layer_write.live_path("rules.md")

    if args.hash:
        print(fingerprint(path))
        return 0

    if args.diff:
        if not os.path.isfile(args.diff):
            print("rules-write: no candidate at %s" % args.diff, file=sys.stderr)
            return 2
        before, after = layer(), layer(args.diff)
        if before == after:
            print("rules-write: the layer is unchanged — what sessions receive stays the same")
            return 0
        sys.stdout.writelines(difflib.unified_diff(
            before.splitlines(True), after.splitlines(True), "layer now", "layer after"))
        with open(args.diff, encoding="utf-8") as fh:
            for heading in headings_gone(path, fh.read()):
                print("rules-write: ⚠ a heading goes: %s — the owner decides that" % heading)
        return 1

    if not args.base or not args.candidate:
        ap.print_usage(sys.stderr)
        return 2
    try:
        with open(args.candidate, encoding="utf-8") as fh:
            text = fh.read()
    except OSError as e:
        print("rules-write: cannot read the candidate: %s" % e, file=sys.stderr)
        return 2
    if not RULE_RE.search(text):
        print("rules-write: the candidate has no `## ` rule — refusing to replace the layer with it",
              file=sys.stderr)
        return 2
    now = fingerprint(path)
    if now != args.base:
        return changed(path, args.base, now)
    why = layer_write.sync_refusal(path, os.environ.get("VDM_RULES_SYNC_CHECK"), "rules-write")
    if why:
        print("rules-write: %s" % why, file=sys.stderr)
        return 4
    measured = subprocess.run(["bash", SHARED_RULES, "--measure", args.candidate],
                              capture_output=True, text=True)
    if measured.returncode != 0:
        sys.stderr.write(measured.stdout)
        print("rules-write: the candidate does not fit the layer — nothing written", file=sys.stderr)
        return 5
    gone = headings_gone(path, text)
    why = word_refusal(args.owner_word) if gone else None
    if why:
        print("rules-write: the candidate has no rule under: %s — memory records in other projects point at it "
              "by that heading, so removing or renaming it is the owner's word. Keep the heading, or: %s"
              % ("; ".join(gone), why), file=sys.stderr)
        return 6
    keep = int(os.environ.get("VDM_RULES_HISTORY_KEEP", "50") or 50)
    written, saved = layer_write.install(path, text, args.base, args.session, keep)
    if not written:
        return changed(path, args.base, fingerprint(path))
    print("rules-write: written %s%s" % (path, " — the previous version is %s" % saved if saved else ""))
    if saved:
        with open(saved, encoding="utf-8") as fh:
            added = headings_gone(path, fh.read())
        print("rules-write: to put it back: \"%s\" --base %s \"%s\"%s" % (
            os.path.abspath(__file__), fingerprint(path), saved,
            " --owner-word '<verbatim>'" if added else ""))
    sys.stdout.write(measured.stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
