# -*- coding: utf-8 -*-
"""A letter the owner did not ask for: `initiative: <YYYY-MM-DD> — <why we write>`.

A session that read an incoming letter offered its answer to the owner as a quote
in the chat and wrote no file; two hours later another session was told to turn
it into a draft and looked for the text in transcripts. The file was owed all
along; what was missing is a way to tell a letter the session PROPOSES from one
the owner asked for, because the owner decides them differently: "send it or
withdraw it", not "send it".

The field stands in the frontmatter of the outgoing letter. Its absence says
nothing and is never a finding. Its value is the reason: empty, or a date alone,
it leaves the owner nothing to decide by, and the linter names it.

One reader for the linter, the summary, now.md and the scaffold (crystal
`comms-initiative-letter`, DL #2) — as `cancelled:` has one."""
from __future__ import annotations

import re

import comms_frontmatter as fm

KEY = "initiative"
FORM = "`initiative: <YYYY-MM-DD> — <why we write>`"
SHOWN = 110

DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}(?!\d)")
LEAD_RE = re.compile(r"^[\s—–:,;.-]+")
WIKILINK_RE = re.compile(r"\[\[(?:[^\]|]*\|)?([^\]]*)\]\]")
LINK_RE = re.compile(r"\[([^\]]*)\]\([^)]*\)")


def reason(fm_text):
    """→ None when the letter does not carry the field (`false` says the same),
    "" when it does and gives no reason, else the value on one line, its date
    included. A value the reader refuses is a reason not given: the field is
    there, and a mark that broke must not turn the letter into a requested one."""
    try:
        found, value = fm.key(fm_text, KEY)
    except fm.FrontmatterError:
        return ""
    if not found or value is False:
        return None
    if value is None or isinstance(value, (bool, list, dict)):
        return ""
    text = " ".join(str(value).split())
    return text if why(text) else ""


def why(text):
    """The reason without its leading date; "" when nothing with a letter or a
    digit in it is left."""
    rest = LEAD_RE.sub("", DATE_RE.sub("", " ".join(str(text).split())))
    return rest if re.search(r"\w", rest) else ""


def dated(text, today):
    """The value the scaffold writes: the reason with a date in front, today's
    unless the text opens with one."""
    text = " ".join(str(text).split())
    return text if DATE_RE.match(text) else "%s — %s" % (today.isoformat(), text)


def short(text):
    """The reason for a line of a list: links by their words — a path is
    relative to the letter, not to where the line is shown — no markup that a
    cut would leave open, no longer than SHOWN."""
    text = LINK_RE.sub(r"\1", WIKILINK_RE.sub(r"\1", why(text)))
    text = " ".join(re.sub(r"[*`\[\]|<>]", "", text).split())
    return text if len(text) <= SHOWN else text[:SHOWN - 1].rstrip() + "…"
