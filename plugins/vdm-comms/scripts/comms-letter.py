#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""comms-letter — a letter's file, read once, as JSON.

    comms-letter.py --json <letter.md> [--project-root <dir>] [--hq <identity>]

For whoever turns the file into what goes out — the access layer building a
mail draft — so that the forms a project's letters take (`comms.letter-form`,
`to:` or `person:`, a subject in the frontmatter or as a line of the body, 📎)
are read by the plugin that sets them, once, and not by every caller its own
way (crystal `comms-letter-file-reader`). The reading itself is
`comms_letter.py`; the linter takes the same one.

**The JSON is a contract.** A key is added freely; a key renamed, dropped or
given another meaning is announced to its readers first. Read it by key and
skip the keys you do not know. The key sets are held by the plugin's tests.

    file              the letter, from the project root
    channel           `channel:` by its first word, lowercase; null when undeclared
    draft             true when the letter says it has not gone out (`draft: true`, `sent: false`)
    sent              `sent:` as written; null when absent
    subject           `subject:` of the frontmatter, else the `**Subject**:` / `**Тема**:` line
                      above the separator; null when neither, or when the two differ (a problem)
    to, cc, bcc       the frontmatter's `to:` (`person:` where there is no `to:`), `cc:`, `bcc:` —
                      a list of {written, slug, address, addresses, profile}: `written` as it
                      stands; `slug` when it names a profile (a bare slug, a wikilink to one);
                      `addresses` — every mail address known (the value's own, or the profile's
                      `identity.email`, else its top-level `email:`); `address` — the one address,
                      null when there is none or several; `profile` — the profile's path in the
                      checkout that keeps people/, null when no file `<slug>.md` is there
    recipients_line   {to, cc, bcc} — the segments of the body's `**To:** … · **Cc:** …` line as
                      written, null for an absent one or a dash. Never resolved: it is written
                      for a person
    separator         whether the body has a separator; without one `text` is the whole body
    text              what goes out: below the first separator to the end of the file, blank
                      lines at both ends dropped — the cut of `comms_unwrap.outgoing`
    attachments       the files of the 📎 section, the FIRST link of each item:
                      [{path — from the project root, name — the link's text, checked}];
                      a file that really lies outside the project is never among them —
                      it is a problem
    attachment_links  the 📎 items that are a web address (http, https): [{url, name, checked}]
    problems          what the letter says in two places differently or leaves unfit to send;
                      non-empty ⇒ exit 1
    notes             what the caller may want to know and what stops nothing

`--hq` is the answer of the access layer's `hq <project root>` when the caller
already holds it, an empty value for a project that is its own HQ. Without it
the reader asks for itself, once, and only for a letter with a slug among its
recipients; that question is most of the call.

Exit: 0 read, no problems · 1 read, `problems` is not empty (the JSON is still
printed) · 2 not a letter's file, or bad arguments — nothing on stdout, the
reason on stderr.
"""
from __future__ import annotations

import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import comms_config as cfgmod  # noqa: E402
import comms_letter as lettermod  # noqa: E402


def main(argv):
    ap = argparse.ArgumentParser(prog="comms-letter", add_help=True)
    ap.add_argument("file")
    ap.add_argument("--json", action="store_true",
                    help="the output form; the only one there is, named so a caller's line says what it reads")
    ap.add_argument("--project-root", default=None)
    ap.add_argument("--hq", default=None, help="the project's HQ, already known; empty: its own")
    args = ap.parse_args(argv)

    root = os.path.abspath(args.project_root or cfgmod.project_root_of(args.file))
    cfg, cfg_err = cfgmod.load(root)
    if cfg_err:
        print("✖ %s" % cfg_err, file=sys.stderr)
        return 2
    try:
        # A path from the project root is taken too: the caller's directory is its own.
        path = (args.file if os.path.isabs(args.file) or os.path.exists(args.file)
                else os.path.join(root, args.file))
        letter = lettermod.read(path, root, cfg, args.hq)
    except lettermod.NotALetter as exc:
        print("✖ %s" % exc, file=sys.stderr)
        return 2
    print(json.dumps(letter, ensure_ascii=False, indent=2))
    return 1 if letter["problems"] else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
