# -*- coding: utf-8 -*-
"""A meeting that did not take place: `cancelled: <YYYY-MM-DD> — <why>`.

A meeting directory carries its date in its name, and every reader took a date
that had passed for a meeting that was held: the summary asked for a transcript
that would never come, the linter for a record of nothing. Field case
(2026-11-06): two meetings of one day, one called off, one moved by a week, both
"held, no transcript yet" — and the only way to silence it was to write
something false into `transcript:`.

The field stands in the frontmatter of any role file of the meeting — whichever
the meeting has: the one called off beforehand has an agenda and no record. The
date is the day it became known, never the new day of a moved meeting; the
reason is required, and for a moved meeting names the new directory. A value
that is not both is an error for the linter and NOT a cancellation for anybody:
a broken mark must not silence a signal.

One reader for the linter, the summary and the index (crystal
`meetings-cancelled-not-held`, DL #2) — two definitions of one word drift."""
from __future__ import annotations

import datetime
import os
import re

import comms_frontmatter as fm

KEY = "cancelled"
MISSPELT = "canceled"
ROLE_RE = re.compile(r"^(index|prep|agenda|pitch(-v\d+)?)\.md$")
VALUE_RE = re.compile(r"^(\d{4}-\d{2}-\d{2})(?!\d)(.*)$", re.S)
FORM = "`cancelled: <YYYY-MM-DD> — <why>`"


def read_value(value, today):
    """The field's value → (reason or None, problem or None)."""
    text = "" if value is None or isinstance(value, (bool, list, dict)) else str(value).strip()
    m = VALUE_RE.match(text)
    try:
        day = datetime.date.fromisoformat(m.group(1)) if m else None
    except ValueError:
        day = None
    if day is None:
        return None, "`cancelled:` holds no date — write %s, or remove the key" % FORM
    if day > today:
        return None, ("`cancelled: %s` is ahead of today — it is the day the meeting was called off, not the "
                      "new day of a moved one; the new directory goes into the reason: %s" % (day, FORM))
    reason = " ".join(re.sub(r"^[\s—–:,;.-]+", "", m.group(2)).split())
    if not reason:
        return None, "`cancelled: %s` does not say why — write %s" % (day, FORM)
    return reason, None


def cancellation(mdir, today):
    """Why the meeting of this directory did not take place, or None. The key is
    read by its own lines, so an unreadable shape elsewhere does not hide it."""
    try:
        leaves = sorted(leaf for leaf in os.listdir(mdir) if ROLE_RE.match(leaf))
    except OSError:
        return None
    for leaf in leaves:
        try:
            with open(os.path.join(mdir, leaf), encoding="utf-8") as fh:
                fm_text, _ = fm.split_frontmatter(fh.read())
            found, value = fm.key(fm_text, KEY)
        except (OSError, UnicodeDecodeError, fm.FrontmatterError):
            continue
        if found:
            reason, _ = read_value(value, today)
            if reason:
                return reason
    return None
