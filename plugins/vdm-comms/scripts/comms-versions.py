#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""comms-versions — the versions an outgoing letter had, as they were written.

    comms-versions.py list <letter.md>          every version, oldest first, across renames, and the
                                                session it was kept in, where that changes
    comms-versions.py diff <letter.md>          what each version changed, with the owner's turn before it
    comms-versions.py diff <letter.md> A [B]    between two versions: numbers from `list`, or `now`
                                                for the file as it is (B defaults to `now`)
    comms-versions.py where <letter.md>         the folders that keep its versions

The versions are kept by the plugin's hooks as the letter is written
(`comms_versions.py`). A letter the owner sent by hand, once its copy says what
left (`letters` § 9): the last step of `diff` is what the owner changed in the
mail client, and the steps before it, each after its turn, what they asked for
in the conversation — the lines of the project's journal of cuts.

No versions here and a letter by mail: the access layer, where this machine has
one, keeps the texts of the mail drafts it made, a draft with no file included.
What it holds of this letter is said on stderr, with the command that shows it.

Exit: 0 · 1 no versions kept for this letter · 2 bad arguments · 3 the folder of
the versions cannot be reached, so whether any were kept is not known.
"""
from __future__ import annotations

import argparse
import datetime
import json
import os
import shlex
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import comms_versions as vermod  # noqa: E402
from comms_store import unreachable  # noqa: E402

RESCUED = "index.md"
# The access layer reads its own files, no network: 0.4-0.6 s (2026-12-26).
LAYER_TIMEOUT = 10


def _local(at):
    try:
        moment = datetime.datetime.fromisoformat(at.replace("Z", "+00:00"))
    except (AttributeError, ValueError):
        return at or "?"
    return moment.astimezone().strftime("%Y-%m-%d %H:%M")


def _one_line(text, width=90):
    line = " ".join((text or "").split())
    return line if len(line) <= width else line[:width - 1] + "…"


def versions(path):
    """→ [(number, meta, text)], oldest first, and the folders they came from."""
    found, folders = [], []
    for folder, metas in vermod.chain(path):
        folders.append(folder)
        for meta_path in metas:
            meta = vermod.read_meta(meta_path)
            text = vermod.text_of(meta_path)
            if meta is not None and text is not None:
                found.append((len(found) + 1, meta, text))
    return found, folders


def _state(text):
    return "sent" if vermod.is_sent(text) else "draft"


def _owner_did(versions_):
    """What the owner did to a mail letter, by the access layer's own fields —
    not by a diff: a mail client re-wraps lines and marks bold with one `*`.
    `edited` missing where the letter was found in Sent is "not checked", never
    "no edits": the data of the machine that laid the last draft (`behind`) may
    not be here yet."""
    said = []
    for v in versions_:
        if v.get("phase") == "found" and v.get("edited"):
            said.append("the owner edited the draft in the mail client (seen %s)" % _local(v.get("at")))
        if v.get("phase") != "sent" or v.get("by") != "pass":
            continue
        behind, marks = v.get("behind"), v.get("emphasis")
        if behind or v.get("edited") is None:
            where = behind.get("machine") if isinstance(behind, dict) else None
            said.append("whether the owner edited what left is NOT CHECKED%s"
                        % (" — the data of %s has not arrived here" % where if where else ""))
        elif marks in ("added", "removed", "changed"):
            said.append("the owner %s emphasis in what left, the words are the same" % marks)
        elif v["edited"]:
            said.append("the owner changed the words of what left")
        else:
            said.append("what left is the last draft, unedited")
    return "; ".join(said)


def elsewhere(path):
    """→ the lines on what the access layer keeps of this letter's mail draft;
    empty when there is nothing to say: no access layer on this machine, a
    letter by another channel, a project it keeps no mail drafts of."""
    try:
        import comms_author as authormod
        import comms_config as cfgmod
        import comms_people as peoplemod
        try:
            with open(path, encoding="utf-8", errors="replace") as fh:
                keys = vermod.fmmod.scalar_keys(vermod.split(fh.read())[0])
        except OSError:
            keys = {}
        channel = cfgmod.channel_of(keys.get("channel"))
        if channel and channel != "email":
            return []
        binary = peoplemod.access_layer()
        root = vermod.project_root(os.path.realpath(path))
        project = authormod.project(root, root) if root else None
        if not project or not (os.path.isfile(binary) and os.access(binary, os.X_OK)):
            return []
    except Exception:  # no access layer here: the answer is what it was without one
        return []
    command = "%s drafts versions %s --json" % (shlex.quote(binary), shlex.quote(project))
    head = "the access layer keeps the texts of the mail drafts it made, those with no file too: %s" % command
    try:
        run = subprocess.run([binary, "drafts", "versions", project, "--json"],
                             capture_output=True, text=True, timeout=LAYER_TIMEOUT)
        chains = [c for c in json.loads(run.stdout)["chains"] if c.get("kind") == "mail"]
        rel = os.path.relpath(os.path.realpath(path), root)
        proof = str(keys.get("sent-proof") or "").strip().strip("<>")
        mine = [c for c in chains if any(
            v.get("file") == rel or (proof and str(v.get("message_id") or "").strip("<>") == proof)
            for v in c["versions"])]
        if not chains:
            return []
        if not mine:
            if not channel:  # not known to be a letter by mail at all
                return []
            return [head, "  none of its %d letters is tied to this file — look by `subject` and `to`" % len(chains)]
        lines = [head]
        for c in mine:
            texts = sum(1 for v in c["versions"] if v.get("text") is not None)
            lines.append("  this letter is there: %d texts, %s … %s" % (
                texts, _local(c["versions"][0].get("at")), _local(c["versions"][-1].get("at"))))
            did = _owner_did(c["versions"])
            if did:
                lines.append("  " + did)
        return lines
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError, AttributeError, IndexError):
        return [head, "  it gave no answer that could be read just now, so whether this letter is there is not known"]


def _none_kept(path, tail=""):
    print("no versions kept for %s%s" % (path, tail), file=sys.stderr)
    for line in elsewhere(path):
        print(line, file=sys.stderr)
    return 1


def cmd_where(path):
    _, folders = versions(path)
    for folder in folders:
        print(folder)
    return 0


def cmd_list(path):
    found, folders = versions(path)
    if not found:
        return _none_kept(path, " (looked in %s)" % folders[-1])
    prev, where, session = None, None, None
    for number, meta, text in found:
        if meta.get("path") != where:
            where = meta.get("path")
            print("%s" % where)
        _, changed = vermod.word_diff(vermod.split(prev)[1], vermod.split(text)[1]) if prev is not None else ("", 0)
        print("  %2d  %s  %-6s %-17s %-5s %s" % (
            number, _local(meta.get("at")), meta.get("machine", "?"), meta.get("how", "?"),
            _state(text), ("±%d words" % changed) if prev is not None else "first"))
        if meta.get("session") != session:
            session = meta.get("session")
            print("        session: %s" % (session or "?"))
        if meta.get("owner_turn"):
            print("        owner: %s" % _one_line(meta["owner_turn"]))
        prev = text
    for folder in folders:
        rescued = os.path.join(folder, RESCUED)
        if os.path.isfile(rescued):
            print("rescued from transcripts: %s" % rescued)
    return 0


def _step(label, old, new):
    print("── %s" % label)
    for line in vermod.frontmatter_changes(old, new):
        print("   frontmatter  %s" % line)
    text, changed = vermod.word_diff(vermod.split(old)[1], vermod.split(new)[1])
    print(text if changed else "   (the text below the frontmatter is the same)")
    print()


def cmd_diff(path, a, b):
    found, _ = versions(path)
    if not found:
        return _none_kept(path)
    by_number = {number: (meta, text) for number, meta, text in found}

    def pick(token):
        if token == "now":
            try:
                with open(path, encoding="utf-8", errors="replace") as fh:
                    return "the file now", fh.read()
            except OSError:
                return None
        try:
            meta, text = by_number[int(token)]
        except (ValueError, KeyError):
            return None
        return "%s (%s, %s)" % (token, _local(meta.get("at")), meta.get("how", "?")), text

    if a is not None:
        old, new = pick(a), pick(b or "now")
        if old is None or new is None:
            print("no version %s — numbers are those of `list`, or `now`" % (a if old is None else b),
                  file=sys.stderr)
            return 2
        _step("%s → %s" % (old[0], new[0]), old[1], new[1])
        return 0
    prev = None
    for number, meta, text in found:
        if meta.get("owner_turn"):
            print("👤 %s: %s\n" % (_local(meta.get("owner_turn_at")), meta["owner_turn"].strip()))
        if prev is not None:
            _step("%d → %d  %s  %s, %s" % (number - 1, number, _local(meta.get("at")),
                                          meta.get("how", "?"), _state(text)), prev, text)
        prev = text
    return 0


def main(argv):
    ap = argparse.ArgumentParser(prog="comms-versions")
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("list", "where"):
        sub.add_parser(name).add_argument("letter")
    d = sub.add_parser("diff")
    d.add_argument("letter")
    d.add_argument("a", nargs="?")
    d.add_argument("b", nargs="?")
    args = ap.parse_args(argv)
    path = os.path.abspath(args.letter)
    if args.cmd == "where":
        return cmd_where(path)
    why = unreachable(vermod.letter_dir(path))
    if why:
        print("the kept versions are unavailable: %s — whether this letter has any is not known" % why,
              file=sys.stderr)
        return 3
    if args.cmd == "list":
        return cmd_list(path)
    return cmd_diff(path, args.a, args.b)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
