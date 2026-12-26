# -*- coding: utf-8 -*-
"""What a meeting directory is made of, and whether the owner goes to it.

ROLES is the one list of a meeting's files under contract: the linter, the
index, the summary and the cancellation reader take it from here. It stood in
three copies, and a role added to one of them would have been raw material for
the other two (crystal `meetings-pitch-block-and-their-agenda`).

`presence: attend | read` is the owner's word about one meeting: they go, or
they do not and read the record. Field case (2026-12-07): three folders of one
day, an agenda in each, and one of the three was a meeting the owner had said
they would not be at — "I see 3 agendas … it confuses". A meeting they read has
no agenda and no pitch; what we want to ask goes to its organizer from
`questions.md`. The key is optional, and without it the answer is "not known",
never `attend`: nobody has asked the owner yet, and nothing changes for a
project that does not write it."""
from __future__ import annotations

import os
import re

import comms_frontmatter as fm

ROLES = ("index", "prep", "agenda", "pitch", "questions")
ROLE_RE = re.compile(r"^(index|prep|agenda|questions|pitch(-v\d+)?)\.md$")
PITCH_RE = re.compile(r"^pitch(-v\d+)?\.md$")
# Which file speaks for the meeting: the record once there is one, else what is
# open at the meeting, else what we ask of it, else the preparation.
SOURCE_ORDER = ("index.md", "agenda.md", "questions.md", "prep.md")

PRESENCE = "presence"
ATTEND, READ = "attend", "read"
PRESENCE_VALUES = (ATTEND, READ)


def role_files(mdir):
    """The meeting's files under contract, sorted; [] for no directory."""
    try:
        return sorted(leaf for leaf in os.listdir(mdir) if ROLE_RE.match(leaf))
    except OSError:
        return []


def role_key(mdir, leaf, name):
    """One key of a role file, read by its own lines, so an unreadable shape
    elsewhere does not hide it; None when absent or unreadable."""
    try:
        with open(os.path.join(mdir, leaf), encoding="utf-8") as fh:
            fm_text, _ = fm.split_frontmatter(fh.read())
        return fm.key(fm_text, name)[1]
    except (OSError, UnicodeDecodeError, fm.FrontmatterError):
        return None


def presence_said(mdir):
    """{role file: attend | read} — the files that say it in a known word."""
    said = {leaf: role_key(mdir, leaf, PRESENCE) for leaf in role_files(mdir)}
    return {leaf: v for leaf, v in said.items() if v in PRESENCE_VALUES}


def presence(mdir):
    """`attend`, `read`, or None — not known. The record wins: it is written
    after the meeting and says what happened, the other files what was planned.
    Two files written before it that disagree say nothing — the linter names
    them, and the meeting is treated as any other."""
    said = presence_said(mdir)
    if "index.md" in said:
        return said["index.md"]
    return next(iter(said.values())) if len(set(said.values())) == 1 else None


def not_for_reading(mdir):
    """The files a meeting the owner only reads does not have."""
    return [leaf for leaf in role_files(mdir) if leaf == "agenda.md" or PITCH_RE.match(leaf)]
