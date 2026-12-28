#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""comms-pending — who owes what, to whom, and by when.

An open checkbox has no second artefact to compare against, so "this item went
stale" is not detectable at all. The missing artefact is the **date the item
promised to be revisited**, written on the same line. With it, the signal is an
ordinary comparison — and that is the whole mechanism here.

## Two markers, one detector

Field repositories converged on two spellings of the same thing, and neither is
reducible to the other:

    - [ ] **<owner>** — <what> ⏰ 2026-09-26
    - [ ] **<owner>** — <what> ⏰ after: <the event that will signal>
    - [ ] <what> (due: 2026-09-26)

`⏰ after: <event>` cannot be written as `(due:)` — that is why both exist, not
an accident of history. `(due:)` is the crystal suite's own marker, so a
repository already using crystals writes the same thing in `docs/tasks/**` and
here without learning a second form.

The event word is read in either language (`после`, `after`, `когда`, `when`,
…). Reading is permissive on purpose: this tool reads text the project wrote,
and a project does not change language because a plugin was installed. What the
plugin *writes* is a different matter and is governed by `comms.labels`;
diagnostics like this one's output are the plugin talking to you, and stay in
English.

## Two scopes, and why a section changes the contract

`comms.pending-paths` says which files hold obligations. Inside those files:

  * a line inside a **declared section** (`comms.pending-sections`) is under the
    full contract — owner and date are both required;
  * anywhere else, only a line that already **carries a date marker** is an
    item, and the only violation available is a broken marker.

That is the suite's standing law — soft until named, binding once named —
applied to a heading. Naming `## Ожидаем ответы` as a waiting section is the act
that makes everything under it an obligation; without such a declaration a
checkbox is just a checkbox, and linting every checkbox in a repository is how
a linter gets switched off.

## Owner

Measured against 314 live items rather than against the documented contract,
because the two disagree. The written rule is `**<owner>** — <what>`; two
thirds of the corpus does not have that shape. What it does have:

    - [ ] 🔴 **[[../../people/x|Surname]] / Agent API — subject.**   owner inside the bold
    - [ ] ⏰ 2026-09-15 — Accounting — what we expect                    owner not marked at all
    - ⏰ **2026-09-15** — `team`: what we expect                      the bold is the DATE

So: a people wikilink wins when it OPENS the head of the item (alone, or inside
the emphasis that opens it — further in, the person is the one being told,
asked or written to); otherwise the first emphasised fragment (bold or code
span) with everything after a separator and a trailing parenthesis cut off —
a declared name, a role word plus a declared name (`**agent product**`), or
"we"; otherwise a name from `comms.owners` that the head starts with. The
whitelist is what keeps `**Решить судьбу PROJ-5168**` from being read as a
person — a bold fragment is a subject at least as often as it is an owner, and
no structural rule separates them.

In an `action` section the owner defaults to "us": the section already said
whose ball it is, and repeating it on every line is noise.

## Use

    comms-pending.py                     summary: overdue · 7 days · by event
    comms-pending.py --owner             the same, grouped by owner
    comms-pending.py --all               everything, including far-dated
    comms-pending.py --brief             one line, for a session-start reminder
    comms-pending.py --json              machine-readable — a contract: keys are
                                         added, never renamed without notice
    comms-pending.py --lint [files]      contract violations
    comms-pending.py --lint --changed F  only lines absent from HEAD (the hook)
    comms-pending.py --hook-payload      a PostToolUse payload on stdin: the same for
                                         a Write or an Edit, and what the write
                                         closed (comms_closing); after a shell
                                         command, only the second

Exit: 0 clean, 1 violations (`--lint`) or something to say (`--brief`).
"""
from __future__ import annotations

import argparse
import datetime
import glob
import json
import os
import re
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import comms_meeting as meetingmod  # noqa: E402
import comms_cancelled as cancelledmod  # noqa: E402
import comms_initiative as initiativemod  # noqa: E402
import comms_config as cfgmod  # noqa: E402
import comms_closing as closing  # noqa: E402
import comms_frontmatter as fmmod  # noqa: E402
import comms_workdays as workdaysmod  # noqa: E402
from comms_closing import FENCE_RE, ITEM_DONE_RE, ITEM_OPEN_RE  # noqa: E402

SOON_DAYS = 7
HEAD_CHARS = 160

HEADING_RE = re.compile(r"^(#{1,2})\s+(.*?)\s*$")
ITEM_BULLET_RE = re.compile(r"^- (?!\[(?: \]|[^\]]\](?=\s|$)))\s*(.*)$")

BOLD_RE = re.compile(r"\*\*([^*]+?)\*\*")
CODE_RE = re.compile(r"`([^`]+?)`")
WIKI_ALIAS_RE = re.compile(r"\[\[[^\]|]*\|([^\]]*)\]\]")
WIKI_RE = re.compile(r"\[\[([^\]|]*)\]\]")
MDLINK_RE = re.compile(r"\[([^\]]*)\]\([^)]*\)")
# U+1F100–1F2FF is not decoration-adjacent trivia: 🆕 lives there, and a flag
# the class did not know stayed glued to the front of the owner. ⏰ is left out
# on purpose — it is the date marker, and the head of an item steps over it
# with its date, not as a flag.
EMOJI_RE = re.compile(r"[\U0001F100-\U0001F2FF\U0001F300-\U0001FAFF☀-➿️⬀-⯿⏳]")

# `(due:)` — the crystal marker. A broken value is a violation in its own right:
# it looks like a promise and is invisible to every detector, which is the one
# state this marker exists to rule out.
# The full form (vdm-comms 0.33.0, crystal `vdm-comms-commitment-form`): Dataview
# inline fields on the line — who moves now, the state, the review date, how
# many times we reminded, where the matter lives. One project wrote exactly this
# on 380 of its 381 open lines before the plugin read it; the old form below is
# read during the transition and gives an item with no state.
# A value may hold Obsidian links, whose own `]]` does not close the field; with
# the field's bracket forgotten after one, the value ends where it did before —
# at the first `]` — and the next field stays a field.
FIELD_RE = re.compile(r"\[(who|state|due|nudges|track|at|plan)::\s*"
                      r"((?:[^\[\]]*\[\[[^\[\]]*\]\])+[^\[\]]*?|[^\]]*?)\s*\]")
# Dataview also takes a field in round brackets, `(due:: 2026-10-31)`, and
# Obsidian Tasks may leave one when the line is edited there. It is the same
# field, not the crystal's `(due: …)` with a stray colon, which read it as a
# broken date (vault agent, 2026-10-24).
DUE_FIELD_RE = re.compile(r"\[due::\s*([^\]]*?)\s*\]|\(due::\s*([^)]*?)\s*\)")
# Code is where the form is talked about: `[at::]` in backquotes standing before
# the real `[at:: …]` was read as the empty first field, and the knot was lost
# (echelon, 2026-12-06). A run of backquotes closes with a run of the same length;
# a lone or an escaped one opens nothing.
CODE_SPAN_RE = re.compile(r"(?<![`\\])(`+)(?!`)(.+?)(?<!`)\1(?!`)|<code\b[^<>]*>.*?</code\s*>", re.I)
CODE_FORM_RE = re.compile(r"\[(?:who|state|due|nudges|track|at|plan)::|\(due:|⏰")
STATES = ("ask", "sent", "ack")
DUE_ISO_RE = re.compile(r"\(due:\s*(\d{4})-(\d{2})-(\d{2})\s*\)")
DUE_ANY_RE = re.compile(r"\(due:\s*([^)]*)\)")

# `⏰` — the field marker. The gap allowance absorbs `⏰ **2026-09-15**` and
# `⏰ ~2026-09-15`, both of which occur live.
CLOCK_ISO_RE = re.compile(r"⏰[^\d]{0,40}?(\d{4})-(\d{2})-(\d{2})")
CLOCK_DMY_RE = re.compile(r"⏰[^\d]{0,40}?~?(\d{1,2})\.(\d{1,2})(?:\.(\d{4}))?")
# Each cue word starts at a word boundary: without it `к` matched the end of
# «синк 27.08» («a sync on 27.08» — history, not a promise) and dated the line.
LOOSE_DMY_RE = re.compile(
    r"(?:\b[Пп]ересмотр|\b[Сс]рок|\b[Rr]eview|\b[Dd]ue|\bк|\bдо|\bby)"
    r"\s*\**~?(\d{1,2})\.(\d{1,2})(?:\.(\d{4}))?\**")
EVENT_RE = re.compile(
    r"⏰\s*\**\s*(?:после|по событию|при|когда|after|once|upon|when|on)\b\s*[:—–-]?", re.I)
EVENT_END_RE = re.compile(r"\s+(?:—|–|→)\s+")

LEAD_CHARS = 80
LEAD_SEP_RE = re.compile(r"\s+(?:—|–|→)\s+|\s*:\s+")
PAREN_TAIL_RE = re.compile(r"\s*\([^()]*\)\s*$")
LEAD_CLOCK_RE = re.compile(r"⏰[^\d]{0,20}?~?(?:\d{4}-\d{2}-\d{2}|\d{1,2}\.\d{1,2}(?:\.\d{4})?)\**")

# Read in either language; see the module docstring. A project writing "we" and
# a project writing "мы" mean the same group, and neither should have to say so
# in configuration.
US_WORDS = ("мы", "я", "we", "us", "i")
US_LABEL = "us"
NO_OWNER = "(no owner)"

SEND_WORDS_RE = re.compile(r"отправить|отправка|драфт|черновик|send\b|draft\b|📝", re.I)
OUT_LINK_RE = re.compile(r"\[\[([^\]|]*comms/[^\]|#]*-out)(?:\.md)?[^\]]*\]\]"
                         r"|\]\(([^)]*comms/[^)]*-out\.md)\)")
FILE_DATE_RE = re.compile(r"^(\d{4})-(\d{2})-(\d{2})")
LETTER_READ_LIMIT = 65536
PRUNE_DIRS = {"node_modules", "vendor", "dist", "build", "target", "__pycache__"}


# --------------------------------------------------------------------------- #
# text helpers
# --------------------------------------------------------------------------- #

def fold(text):
    return re.sub(r"\s+", " ", (text or "")).strip().lower()


def clean(text):
    text = WIKI_ALIAS_RE.sub(r"\1", text)
    text = WIKI_RE.sub(r"\1", text)
    text = MDLINK_RE.sub(r"\1", text)
    return text


def strip_emoji(text):
    return EMOJI_RE.sub("", text or "").strip()


def _boundary_find(hay, needle):
    """Index of `needle` in `hay`, both folded, not glued to a word.

    `backend` must match `backend-агент` and must not match inside a longer word:
    a two-letter team name in the whitelist would otherwise claim every item
    whose text happens to contain those letters.
    """
    if not needle:
        return -1
    i = hay.find(needle)
    while i != -1:
        before = hay[i - 1] if i else ""
        j = i + len(needle)
        after = hay[j] if j < len(hay) else ""
        if not before.isalnum() and not after.isalnum():
            return i
        i = hay.find(needle, i + 1)
    return -1


# --------------------------------------------------------------------------- #
# dates
# --------------------------------------------------------------------------- #

# --------------------------------------------------------------------------- #
# the session-start hook's deadline
# --------------------------------------------------------------------------- #
# The harness kills a hook at its timeout without a word, and a check that was
# killed reads exactly like one that found nothing (vault agent, 2026-10-24:
# 29.7 s of a 30 s budget over a 22k-note tree). So the hook passes the moment
# it must be done by — absolute, in epoch seconds — and every walk stops there
# and says so.

class OverDeadline(Exception):
    def __init__(self, files):
        super().__init__(files)
        self.files = files


def _env_seconds(name):
    try:
        return float(os.environ.get(name) or "")
    except ValueError:
        return None


DEADLINE_AT = _env_seconds("COMMS_DEADLINE_AT")
STARTED_AT = time.time()
# Past this many seconds a finished check still says it was slow: the next few
# hundred notes take it over the edge, and then it says nothing at all.
SLOW_AFTER = _env_seconds("COMMS_SLOW_AFTER")
if SLOW_AFTER is None:
    SLOW_AFTER = 10.0


def check_deadline(files):
    if DEADLINE_AT is not None and time.time() > DEADLINE_AT:
        raise OverDeadline(files)


def deadline_line(files):
    return ("[comms] pending: NOT CHECKED — stopped at the session-start hook's deadline after %d file(s); "
            "the globs in comms.pending-paths cover more than the hook can read in time — narrow them" % files)


def slow_line():
    return ("[comms] pending: the check took %.0f s — near the hook's 30 s, past which it is stopped; "
            "narrow comms.pending-paths" % (time.time() - STARTED_AT))


def _mkdate(y, m, d):
    try:
        return datetime.date(int(y), int(m), int(d))
    except ValueError:
        return None


def outside_code(text):
    """`text` with every code span that holds a field or a date marker blanked,
    at the same length: what is found here stands at the same place in `text`.
    A span that holds neither is left alone — it is somebody's name, or a value
    (`[track:: `tracks/a`]`)."""
    if not CODE_FORM_RE.search(text):
        return text
    return CODE_SPAN_RE.sub(
        lambda m: "\0" * len(m.group(0)) if CODE_FORM_RE.search(m.group(0)) else m.group(0), text)


def parse_date(line, today):
    """→ (date | None, kind) with kind ∈ iso | dmy | loose | event | broken | none."""
    line = outside_code(line)
    m = DUE_FIELD_RE.search(line)
    if m:
        value = m.group(1) if m.group(1) is not None else m.group(2)
        dm = re.fullmatch(r"(\d{4})-(\d{2})-(\d{2})", value)
        d = _mkdate(*dm.groups()) if dm else None
        return (d, "iso") if d else (None, "broken")
    m = DUE_ISO_RE.search(line)
    if m:
        d = _mkdate(*m.groups())
        if d:
            return d, "iso"
        return None, "broken"
    if DUE_ANY_RE.search(line):
        return None, "broken"

    m = CLOCK_ISO_RE.search(line)
    if m:
        d = _mkdate(*m.groups())
        if d:
            return d, "iso"
        return None, "broken"
    if EVENT_RE.search(line):
        return None, "event"
    # `dd.mm` is not an unambiguous shape — `до 8.19.1` is a version number and
    # `§4.2` is a section. An unparseable one is therefore NOT a date at all,
    # not a broken date; only the two explicit forms above can be broken.
    m = CLOCK_DMY_RE.search(line)
    if m:
        d = _mkdate(m.group(3) or today.year, m.group(2), m.group(1))
        if d:
            return d, "dmy"
    if "⏰" in line:
        m = LOOSE_DMY_RE.search(line)
        if m:
            d = _mkdate(m.group(3) or today.year, m.group(2), m.group(1))
            if d:
                return d, "loose"
    # A bare `⏰` with no date is a MISSING date, not a broken one. One
    # repository uses the clock as the marker for "this line is a hook" and
    # writes the date separately or not at all; calling that a broken marker
    # would report 26 violations where the contract says "no date", and the two
    # deserve different words — a missing date is a gap, a broken one is a
    # promise that cannot fire.
    return None, "none"


# The knot — a date that is not ours to move: a meeting, an event, the other
# side's date (crystal `comms-thread-contract`, DL #2). `[due::]` is the day we
# look again, and moving it never moves the knot; that is why the two are two
# fields. `[at::]` is the knot itself, `[plan::]` a plan item there whose deed is
# closing this line. In the field the knot is written as the meeting it is —
# `[at:: meetings/2026-11-20-sync]`, `[plan:: meetings/2026-11-20-sync#a3f]` —
# and the date lives only in the folder's name: a reader expecting an ISO date
# right after `::` found none on 22 997 open lines (2026-11-12). So the date is
# read from the start of the value, or else from the name of the last folder in
# the path before `#` — the last name, or the one before it when the last is a
# file in that folder (`meetings/2026-11-20-sync/agenda.md`). A dated folder
# further up is not the meeting's, and the meeting's file is never opened.
KNOT_DATE_RE = re.compile(r"(\d{4})-(\d{2})-(\d{2})(?!\d)")
KNOT_FIELDS = ("at", "plan")


def link_path(value):
    """The path of a value written as an Obsidian link, `[[path|alias]]`; any
    other value as it is."""
    value = (value or "").strip()
    if not value.startswith("[["):
        return value
    return value[2:].split("]]", 1)[0].split("|", 1)[0].rstrip("\\").strip()


def _knot_date(value):
    value = link_path(value)
    m = KNOT_DATE_RE.match(value)
    if not m:
        names = [n for n in value.split("#", 1)[0].strip().rstrip("/").split("/") if n]
        for name in reversed(names[-2:]):
            m = KNOT_DATE_RE.match(name)
            if m:
                break
    d = _mkdate(*m.groups()) if m else None
    return d.isoformat() if d else None


def knot_of(fields):
    """→ ISO date of the knot, or None: `[at::]` first, then `[plan::]`."""
    for name in KNOT_FIELDS:
        d = _knot_date(fields.get(name))
        if d:
            return d
    return None


# --------------------------------------------------------------------------- #
# owners
# --------------------------------------------------------------------------- #

def line_fields(body):
    """The full form's inline fields on one line, `{name: value}`; the first of
    each name wins, and one written in code is none."""
    out = {}
    for m in FIELD_RE.finditer(outside_code(body)):
        out.setdefault(m.group(1), body[m.start(2):m.end(2)].strip())
    return out


def without_fields(body):
    """The line's words: the fields cut out, a code span kept as written."""
    out, pos = [], 0
    for m in FIELD_RE.finditer(outside_code(body)):
        out.append(body[pos:m.start()])
        pos = m.end()
    return "".join(out) + body[pos:]


def repeated_fields(body):
    """→ [(name, value read, [values not read])] for a name written twice with
    different values. A line moved to a new date by adding a second set of
    fields kept its old one: the first is read, and nothing said so (two agents,
    2026-12-07). Reading the last would be a guess of the same kind. The same
    value twice loses nothing, and the edit that parts the two is a changed
    line, which the hook reads."""
    masked = outside_code(body)
    found = [(m.start(), m.group(1), body[m.start(2):m.end(2)].strip()) for m in FIELD_RE.finditer(masked)]
    found += [(m.start(), "due", m.group(2).strip()) for m in DUE_FIELD_RE.finditer(masked) if m.group(2) is not None]
    values = {}
    for _, name, value in sorted(found):
        values.setdefault(name, []).append(value)
    return [(name, got[0], list(dict.fromkeys(v for v in got if v != got[0])))
            for name, got in values.items() if len(set(got)) > 1]


def people_re(cfg):
    d = re.escape(str(cfg.get("people-dir") or "people").strip("/"))
    return re.compile(r"\[\[[^\]|]*" + d + r"/([^\]|]+?)(?:\|([^\]]*))?\]\]")


def _cut_at_separator(text):
    return re.split(r"\s+(?:→|—|–|:)\s+", text)[0].strip(" :—–→`")


def _match_listed(candidate, owners):
    cand = fold(candidate)
    for name in owners:
        n = fold(name)
        if not n:
            continue
        if cand == n or (cand.startswith(n) and not cand[len(n):len(n) + 1].isalnum()):
            return name
    return None


def lead_segment(body):
    """The head of the item — the only place an owner can be.

    Measured, not assumed. Searching the whole line for a known name attributed
    `- [ ] Завершить миграцию пользователей Alpha → Beta` to the Beta team
    and `- [ ] Реактивировать диалог с СБ` to security: in both the name is the
    SUBJECT, and the owner is whoever the section says. Sixty-one such
    misattributions in one repository of 304 items — a report that confident and
    that wrong is worse than no report.

    So the search is bounded to what precedes the first separator, after a
    leading date marker is stepped over (`⏰ 2026-09-15 — Accounting — …` puts the
    counterparty *after* the first dash, and that shape is a third of another
    repository's items). A leading event marker is stepped over the same way,
    together with its event: `⏰ после: доступ подтверждён — **echelon** — …`
    names the condition first and the owner after it. Taken for a bare flag, it
    made the word «после» the head, and the owner was lost — "no owner" in a
    waiting section, "us" in an action one (hq, 2026-09-26).
    """
    s = body.strip()
    while s:
        m = EMOJI_RE.match(s)
        if m:
            s = s[m.end():].lstrip()
            continue
        if s[0] in " \t":
            s = s[1:]
            continue
        break
    m = LEAD_CLOCK_RE.match(s)
    ev = None if m else EVENT_RE.match(s)
    if m:
        s = re.sub(r"^\s*(?:—|–|→|:)\s*", "", s[m.end():])
    elif ev:
        # The event runs to the first dash or arrow — a colon may sit inside
        # it — and the head is what follows. With nothing after the event there
        # is no head at all: its words name what we wait for, and an owner
        # picked out of them would be a guess.
        sep = EVENT_END_RE.search(s, ev.end())
        s = s[sep.end():] if sep else ""
    elif s.startswith("⏰"):
        # A bare clock is a flag, like 🔴: `⏰ If <person> comes back with …`
        # opens with the condition, and the person in it is not the owner.
        s = s[1:].lstrip()
    m = LEAD_SEP_RE.search(s)
    if m:
        s = s[:m.start()]
    return s[:LEAD_CHARS]


def _opening(lead):
    """The lead with what opens it stepped over — `**`, `_`, a backtick, and
    the flags written inside the emphasis (`**🆕 [[…|Name]] (security)**`) —
    so a link inside the emphasis that opens the item still counts as opening
    it."""
    s = lead
    while True:
        t = s.lstrip(" \t*_`")
        m = EMOJI_RE.match(t)
        if m:
            t = t[m.end():]
        if t == s:
            return s
        s = t


def _emphasis_candidates(lead):
    hits = sorted([m for m in BOLD_RE.finditer(lead)] + [m for m in CODE_RE.finditer(lead)],
                  key=lambda m: m.start())
    return hits


def _match_role_named(candidate, owners):
    """`**agent product**`, `**команда backend**` — one word naming a role,
    then a declared name. Only inside emphasis: bold is a label someone chose,
    while the same two words in running text are as often a verb and its
    object («Спросить product»), which is the misattribution this whole rule
    set exists to avoid."""
    words = fold(candidate).split(" ")
    for name in owners:
        n = fold(name).split(" ")
        if n != [""] and len(words) == len(n) + 1 and words[1:] == n:
            return name
    return None


def parse_owner(body, side, cfg, prx, today):
    """→ (display, kind, key) with kind ∈ person | owner | us | missing.

    `key` is what the report groups by and `display` is what it prints. They
    differ for people: a Russian repository writes the same person as
    «Соколов», «Соколова» and «Соколову» depending on the sentence, and
    grouping on the written form produces three owners who are one. The profile
    slug behind the wikilink does not decline.
    """
    owners = [o for o in (cfg.get("owners") or []) if isinstance(o, str)]
    fields = line_fields(body)

    # The full form names who moves now in `[who::]`, and then the bold that
    # opens the line is the SUBJECT, not the owner — the reverse of the old
    # form. The two are told apart by the field, never by the bold. The value is
    # a profile slug, a name from `comms.owners`, or our side; a slug groups with
    # the wikilink form of the same profile.
    if "who" in fields:
        who = fields["who"]
        if not who:
            return None, "missing", "missing"
        listed = _match_listed(who, owners)
        if listed:
            return listed, "owner", "owner:" + fold(listed)
        if fold(who) in US_WORDS:
            return US_LABEL, "us", "us"
        return who, "person", "person:" + fold(who)

    lead = lead_segment(body)

    # A person is the owner only when the link OPENS the head of the item —
    # alone, or inside the emphasis that opens it. Anywhere later in the head
    # the person is the object of the sentence: «Tell <person> that…», «Ask
    # <person> about…», «Second letter to <person>: …». Four such items in one
    # repository's action section were handed to the person being told,
    # asked or written to, while the ball was ours — the same class as the
    # team name mid-sentence, and it gets the same rule.
    pm = prx.match(_opening(lead))
    if pm:
        slug = (pm.group(1) or "").strip().rstrip("\\")
        alias = _cut_at_separator(strip_emoji(pm.group(2) or slug))
        if alias:
            return alias, "person", "person:" + fold(slug)

    for em in _emphasis_candidates(lead):
        cand = _cut_at_separator(clean(strip_emoji(em.group(1))))
        # `**We (the platform team)**` qualifies the owner, it does not rename
        # it: compared whole, the parenthesis made «we» unrecognisable.
        cand = PAREN_TAIL_RE.sub("", cand).strip()
        if not cand:
            continue
        # `- ⏰ **2026-09-15** — who: what` emphasises the DATE. A date is never
        # an owner, so step over it rather than reporting a group called 2026.
        if parse_date("⏰ " + cand, today)[1] in ("iso", "dmy"):
            continue
        listed = _match_listed(cand, owners) or _match_role_named(cand, owners)
        if listed:
            return listed, "owner", "owner:" + fold(listed)
        if fold(cand) in US_WORDS:
            return US_LABEL, "us", "us"
        break

    # Unmarked owner: the declared vocabulary, and only where the lead STARTS
    # with it. Anywhere else in the lead it is a mention, not a hand-off.
    bare = fold(clean(lead).strip(" *`~"))
    listed = _match_listed(bare, owners)
    if listed:
        return listed, "owner", "owner:" + fold(listed)
    if bare in US_WORDS:
        return US_LABEL, "us", "us"

    if side == "action":
        return US_LABEL, "us", "us"
    return None, "missing", "missing"


# --------------------------------------------------------------------------- #
# scanning
# --------------------------------------------------------------------------- #

def section_sides(cfg):
    """→ [(side, folded-heading-prefix)] from `comms.pending-sections`."""
    raw = cfg.get("pending-sections") or {}
    out = []
    if isinstance(raw, dict):
        for side in ("waiting", "action"):
            for head in raw.get(side) or []:
                if isinstance(head, str) and head.strip():
                    out.append((side, fold(head)))
    return out


def _side_of(heading, sides):
    h = fold(heading)
    for side, prefix in sides:
        if h.startswith(prefix):
            return side
    return None


def pending_files(root, cfg):
    """Expand `comms.pending-paths`, then add the declared series files.

    Globs are relative to the project root. A series file's queue of topics is
    where a promise made at a meeting waits for the next one — `| … | ours,
    ⏰ 22.09 |` — so once the pending half is on, `<meetings-dir>/<series>.md`
    of every series in `comms.series` is read too. Taken from the declared
    list rather than from a glob on purpose: `meetings/*.md` also matches the
    directory's README, whose prose explains the ⏰ marker in a bullet and would
    come back as an obligation. The list already says which files are series;
    asking for it twice is how the two copies drift."""
    patterns = [p for p in (cfg.get("pending-paths") or []) if isinstance(p, str) and p.strip()]
    if not patterns:
        return []
    seen, out = set(), []

    def add(path):
        real = os.path.abspath(path)
        if os.path.isfile(real) and real not in seen:
            seen.add(real)
            out.append(real)

    for pattern in patterns:
        found = []
        # iglob, not glob: a `**` over a large tree is the slow part, and only
        # an iterator lets the deadline stop it midway.
        for path in glob.iglob(os.path.join(root, pattern), recursive=True):
            check_deadline(len(out) + len(found))
            found.append(path)
        for path in sorted(found):
            add(path)
    meetings_dir = str(cfg.get("meetings-dir") or "meetings")
    for series in cfg.get("series") or []:
        if isinstance(series, str) and series.strip():
            add(os.path.join(root, meetings_dir, "%s.md" % series.strip()))
    return out


def in_scope(root, cfg, path):
    return os.path.abspath(path) in set(pending_files(root, cfg))


CELL_SPLIT_RE = re.compile(r"(?<!\\)\|")
WIKILINK_RE = re.compile(r"\[\[[^\[\]]*\]\]")


def table_cells(line):
    """The cells of a table row, as written. A `|` inside `[[path|alias]]` is
    the link's, escaped or not: split there, every later column shifts by one,
    and a counter is read out of its neighbour."""
    text = WIKILINK_RE.sub(lambda m: m.group(0).replace("|", "\0"), line.strip())
    text = text[1:] if text.startswith("|") else text
    text = text[:-1] if text.endswith("|") and not text.endswith("\\|") else text
    return [c.replace("\0", "|").strip() for c in CELL_SPLIT_RE.split(text)]


def table_item(line):
    """A table row carrying a date marker → (marker cell, readable text).

    A queue of topics is a table, and its promises sit in a cell — `| 2 | the
    status of X | … | our promise, ⏰ 22.09 |`. A scanner that reads bullets
    only never sees them, and adding the file to `pending-paths` does not help.

    Such a row is an item and never a strict one: a table has no checkbox to
    declare an obligation and no head to put an owner in, so demanding the
    line contract of it would be demanding a different file format. The only
    violation available is the one available everywhere — a broken marker.
    The date is read from the marker's own cell: across cells, `⏰` would pick
    up the next column's `08.09.2026`, which is when the topic was queued."""
    if "⏰" not in line and "(due:" not in line:
        return None
    cells = table_cells(line)
    marker = next((c for c in cells if any(x in outside_code(c) for x in ("⏰", "(due:"))), None)
    if not marker or marker.startswith("~~"):
        return None
    words = [clean(c).replace("\\|", "|").strip() for c in cells]
    text = " · ".join(w for w in words if w and w not in ("—", "-", "–"))
    return marker, re.sub(r"\*\*", "", text)


def scan_file(path, root, cfg, sides, today, prx):
    """Items in one file. Fenced blocks are skipped: a documented example is not
    an obligation, and a doc describing this format would otherwise report
    itself."""
    try:
        text = open(path, encoding="utf-8").read()
    except OSError:
        return []
    rel = os.path.relpath(os.path.abspath(path), root)
    items, fence, side = [], None, None

    for lineno, raw in enumerate(text.splitlines(), 1):
        line = raw.rstrip()
        stripped = line.lstrip()
        fm = FENCE_RE.match(stripped)
        if fm:
            token = fm.group(1)
            fence = None if fence == token else (fence or token)
            continue
        if fence is not None:
            continue

        hm = HEADING_RE.match(line)
        if hm:
            side = _side_of(hm.group(2), sides)
            continue

        if line.startswith("|"):
            row = table_item(line)
            if row:
                cell, text = row
                due, dkind = parse_date(cell, today)
                owner, okind, okey = parse_owner(cell, None, cfg, prx, today)
                # The same keys as a line's, null where a table has none: a
                # reader of --json gets one shape of item. The key set is a
                # contract, held by tests/comms-pending.test.sh.
                items.append({
                    "file": rel,
                    "line_no": lineno,
                    "section": side or "",
                    "strict": False,
                    "full": False,
                    "owner": owner or NO_OWNER,
                    "owner_kind": okind,
                    "owner_key": okey,
                    "due": due.isoformat() if due else None,
                    "date_kind": dkind,
                    "state": None,
                    "nudges": None,
                    "track": None,
                    "at": None,
                    "plan": None,
                    "knot": None,
                    "text": text,
                    "line": line,
                })
            continue

        if not line or line[0] in " \t":
            continue
        if ITEM_DONE_RE.match(line):
            continue
        m = ITEM_OPEN_RE.match(line)
        checkbox = m is not None
        if not m:
            m = ITEM_BULLET_RE.match(line)
        if not m:
            continue
        body = m.group(1)
        if "~~" in body[:8]:
            continue

        due, dkind = parse_date(body, today)
        strict = side is not None
        # An item is an OPEN CHECKBOX inside a declared section, or any bullet
        # carrying a marker. A bare `⏰` counts as a marker even with no date
        # behind it: one repository uses the clock to mean "this line is a
        # hook", and dropping those would silently lose the very lines whose
        # missing date is the finding. A plain prose bullet with no marker at
        # all is not an obligation — the checkbox is what declares one, and
        # treating every bullet in a section as a promise is how a linter earns
        # its first `|| true`.
        fields = line_fields(body) if checkbox else {}
        # A line that writes `[who::]` has named itself an obligation, so it is
        # under the full contract wherever it stands — soft until named, binding
        # once named, applied to the line instead of the heading.
        full = "who" in fields
        strict = strict or full
        read = outside_code(body)
        marked = (dkind != "none" or "⏰" in read or "(due:" in read
                  or "[due::" in read or full)
        if not marked and not (checkbox and strict):
            continue

        owner, okind, okey = parse_owner(body, side, cfg, prx, today)
        items.append({
            "file": rel,
            "line_no": lineno,
            "section": side or "",
            "strict": strict,
            "full": full,
            "owner": owner or NO_OWNER,
            "owner_kind": okind,
            "owner_key": okey,
            "due": due.isoformat() if due else None,
            "date_kind": dkind,
            "state": fields.get("state"),
            "nudges": fields.get("nudges"),
            "track": fields.get("track"),
            "at": fields.get("at"),
            "plan": fields.get("plan"),
            "knot": knot_of(fields),
            "text": re.sub(r"\s{2,}", " ", re.sub(r"\*\*", "", clean(without_fields(body)))).strip().rstrip(" —–"),
            "line": line,
        })
    return items


def collect(root, cfg, today, files=None):
    sides = section_sides(cfg)
    prx = people_re(cfg)
    out = []
    for n, path in enumerate(files if files is not None else pending_files(root, cfg)):
        check_deadline(n)
        out.extend(scan_file(path, root, cfg, sides, today, prx))
    return out


def letter_head(path):
    """The frontmatter of a letter as text; None when it cannot be read or found."""
    try:
        with open(path, encoding="utf-8") as fh:
            return fmmod.split_frontmatter(fh.read(LETTER_READ_LIMIT))[0]
    except (OSError, UnicodeDecodeError, fmmod.FrontmatterError):
        return None


def letter_flags(path):
    """→ (is_draft, is_sent), read from the file's frontmatter and nowhere else."""
    return flags_of(letter_head(path))


def flags_of(fm_text):
    """→ (is_draft, is_sent) of a letter's frontmatter (`letter_head`).

    `sent:` counts only with a value ON ITS OWN LINE. An empty `sent:` is what
    a ticket-draft template writes on purpose, and `null` / `""` say the same
    thing; none of them is a send. A file whose frontmatter cannot be found is
    neither — it declared nothing, and a detector must not guess.
    """
    if fm_text is None:
        return False, False
    keys = fmmod.scalar_keys(fm_text)
    return fmmod.marks_unsent(keys), keys.get("sent") not in (None, "", False)


def unsent_drafts(root, cfg, today):
    """Written and never sent: any `*.md` inside a `comms/` directory whose own
    frontmatter says it has not gone out — `draft: true`, or `sent: false` —
    and carries no `sent:` value (`comms_frontmatter.marks_unsent`).

    The file names itself a draft, so the name of the file is not asked. The
    first version asked it — `*-out.md` only — and a repository whose ticket
    drafts are `*-task.md` and `*-draft.md` lost eight of twelve from the list,
    including one found by accident after six weeks, which is the whole class
    this list exists for.

    Deliberately NOT the draft guard's scope. The guard refuses to CREATE a
    `*-out.md` claiming `sent:`, and it keys off direction for a reason: an
    inbound letter carries `sent:` legitimately (the day the other side sent
    it — a quarter of the inbound letters in the repository measured). Here the
    question is the opposite one, and the frontmatter answers it directly."""
    try:
        threshold = int(cfg.get("pending-draft-days", 3))
    except (TypeError, ValueError):
        threshold = 3
    if threshold <= 0:
        return []
    out = []
    for dirpath, dirnames, filenames in os.walk(root):
        check_deadline(len(out))
        dirnames[:] = [d for d in dirnames if not d.startswith(".") and d not in PRUNE_DIRS]
        if os.path.basename(dirpath) != "comms":
            continue
        for name in sorted(filenames):
            if not name.endswith(".md"):
                continue
            path = os.path.join(dirpath, name)
            head = letter_head(path)
            is_draft, is_sent = flags_of(head)
            if not is_draft or is_sent:
                continue
            dm = FILE_DATE_RE.match(name)
            fdate = _mkdate(*dm.groups()) if dm else None
            age = (today - fdate).days if fdate else None
            if age is not None and age < threshold:
                continue
            out.append({"file": os.path.relpath(path, root), "age": age,
                        "initiative": initiativemod.reason(head)})
    return sorted(out, key=lambda d: -(d["age"] or 0))


def proposed_mark(draft):
    """The tail of a draft's line when the owner did not ask for the letter: the
    question it puts is another one — whether it goes at all."""
    if draft["initiative"] is None:
        return ""
    return " · ↗ not asked for — send or withdraw: %s" % (
        initiativemod.short(draft["initiative"]) or "🔴 no reason given")


def retired_line(path):
    """A project may still carry `comms.now`. Said at session start: a generated
    file nobody rebuilds reads as current (vdm-comms-live-now, DL #11)."""
    return ("[comms] `comms.now` is no longer read (vdm-comms 0.80.0): nothing rebuilds %s, so a copy left there "
            "shows an old state. Answer the replies the owner wrote in it, then remove the file and the key." % path)


EDITED_SHOWN = 5


def edited_records(root):
    """Sent letters edited since their commit: a `*.md` in a `comms/` directory
    whose frontmatter carries `sent:` and whose working tree differs from HEAD.
    → [{"file", "added", "deleted"}], paths relative to `root`.

    A sent letter is the record of what went out. An edit after its commit is
    either a sync with what was really sent — made in the same turn and
    committed with it — or an accident, and one that outlives a session is
    almost always the second. Field case (2026-10-06): the name of another
    letter landed in a sent one from an editor, past every hook, and lay there
    20 days; every session saw ` M` in `git status` and committed around it
    with explicit paths. An editor's write has no tool call to hang a check on,
    so session start is the moment.

    An inbound letter carries `sent:` too (the day the other side sent it), and
    it is a record just the same.

    Modified and deleted only (`--diff-filter=MD`). A letter staged and never
    committed is not an edited record: measured on the owner's projects
    2026-10-07, all six such hits were new letters in a neighbour session's
    index — its work in flight, not this session's to commit.

    Plumbing, `git diff-index`, not `git diff HEAD`: the porcelain refreshes
    the stat data of every path it reads and writes the index back when one is
    stat-dirty — even with optional locks turned off, by environment or by flag
    (measured 2026-10-07, git 2.54.0) — and the owner's `.git` travels between
    machines. diff-index does not refresh; with --numstat it compares content,
    so a file whose mtime alone moved is not listed. `git show` reads objects
    only. Not a repository, or no HEAD yet — nothing to compare with, and
    nothing is said.
    """
    try:
        proc = subprocess.run(
            ["git", "-C", root, "diff-index", "--numstat", "-z", "--no-renames", "--relative",
             "--diff-filter=MD", "HEAD", "--", ":(glob)**/comms/*.md"],
            capture_output=True, timeout=20)
    except (OSError, subprocess.SubprocessError):
        return []
    if proc.returncode != 0:
        return []
    out = []
    for rec in proc.stdout.decode("utf-8", "surrogateescape").split("\0"):
        parts = rec.split("\t", 2)
        if len(parts) != 3:
            continue
        added, deleted, rel = parts
        path = os.path.join(root, rel)
        if os.path.exists(path):
            sent = letter_flags(path)[1]
        else:
            # Deleted: the record was the HEAD version, so that is what is read.
            try:
                text = subprocess.run(["git", "-C", root, "show", "HEAD:./" + rel],
                                      capture_output=True, timeout=20).stdout
                keys = fmmod.scalar_keys(fmmod.split_frontmatter(
                    text.decode("utf-8", "replace")[:LETTER_READ_LIMIT])[0])
                sent = keys.get("sent") not in (None, "", False)
            except (OSError, subprocess.SubprocessError, fmmod.FrontmatterError):
                sent = False
        if sent:
            out.append({"file": rel, "added": added, "deleted": deleted})
    return out


def edited_line(edited):
    shown = ", ".join("%s (+%s/−%s)" % (e["file"], e["added"], e["deleted"])
                      for e in edited[:EDITED_SHOWN])
    more = " and %d more" % (len(edited) - EDITED_SHOWN) if len(edited) > EDITED_SHOWN else ""
    return ("[comms] %d sent letter(s) differ from HEAD — a record of what went out, edited and not "
            "committed: %s%s. Look first (git diff -- <path>): an edit that syncs the record with what "
            "was really sent is committed now; anything else is restored (git checkout -- <path>)."
            % (len(edited), shown, more))


MEETING_DIR_RE = re.compile(r"^(\d{4})-(\d{2})-(\d{2})-")


def has_transcript(mdir):
    """A meeting has a transcript when its directory holds a file named
    `transcript*`, or its `index.md` carries a non-empty `transcript:`. One
    definition for the summary and for the linter's promise rule — two
    definitions of one word drift."""
    try:
        leaves = os.listdir(mdir)
    except OSError:
        leaves = []
    if any(leaf.startswith("transcript") for leaf in leaves):
        return True
    index = os.path.join(mdir, "index.md")
    if not os.path.isfile(index):
        return False
    try:
        with open(index, encoding="utf-8") as fh:
            fm_text, _ = fmmod.split_frontmatter(fh.read(LETTER_READ_LIMIT))
        return fmmod.scalar_keys(fm_text).get("transcript") not in (None, "", False)
    except (OSError, UnicodeDecodeError, fmmod.FrontmatterError):
        return False


def meetings_without_transcript(root, cfg, today):
    """Meetings held within the last `pending-transcript-days` whose record
    has no transcript yet — a file named `transcript*` in the meeting's
    directory, or a non-empty `transcript:` in its `index.md`.

    Off by default (0): a repository that does not keep transcripts would
    otherwise be told about every meeting it ever held, and a signal that is
    always on for a reason the project never chose is one it switches off.
    The window exists because the signal is about a transcript that is still
    easy to get; a year-old meeting is history, not a loose end. Today's
    meeting is not counted — its transcript arriving later that day is the
    normal case, not a lapse. A cancelled one was not held."""
    try:
        window = int(cfg.get("pending-transcript-days", 0) or 0)
    except (TypeError, ValueError):
        window = 0
    if window <= 0:
        return []
    base = os.path.join(root, str(cfg.get("meetings-dir") or "meetings"))
    if not os.path.isdir(base):
        return []
    edge = today - datetime.timedelta(days=window)
    out = []
    for name in sorted(os.listdir(base)):
        m = MEETING_DIR_RE.match(name)
        mdir = os.path.join(base, name)
        if not m or not os.path.isdir(mdir):
            continue
        held = _mkdate(*m.groups())
        if not held or not edge <= held < today:
            continue
        if has_transcript(mdir) or cancelledmod.cancellation(mdir, today):
            continue
        out.append({"meeting": os.path.relpath(mdir, root), "age": (today - held).days})
    return out


SECTION_HEADING_RE = re.compile(r"^(#{1,6})\s+(.*?)\s*#*\s*$")
SECTION_COMMENT_RE = re.compile(r"<!--.*?-->", re.S)
OPEN_BOX_RE = re.compile(r"^\s*(?:[-*+]|\d+[.)])\s+\[(.)\]")


def unclear_rule(cfg):
    """`comms.meeting-rules.unclear` → (heading, since, problem). Off (heading
    None) until the project names the section of a record that holds the
    questions a meeting left for the owner. `since` keeps records written
    before the rule out of it, as `promises` does."""
    rules = cfg.get("meeting-rules")
    raw = rules.get("unclear") if isinstance(rules, dict) else None
    if not isinstance(raw, dict):
        return None, None, None
    heading = str(raw.get("heading") or "").strip()
    if not heading:
        return None, None, None
    since, problem = None, None
    if raw.get("since") not in (None, ""):
        s = str(raw["since"]).strip()
        try:
            since = datetime.date.fromisoformat(s) if re.match(r"^\d{4}-\d{2}-\d{2}$", s) else None
        except ValueError:
            since = None
        if since is None:
            problem = ("comms.meeting-rules.unclear.since is %r, not a date (YYYY-MM-DD) — the "
                       "rule is not applied until it is" % s)
    return heading, since, problem


def section_lines(text, heading):
    """(line number, line) under the `#… <heading>` heading of `text`, up to the
    next heading of its level or higher; HTML comments blanked out with their
    line count kept; None when there is no such heading. A heading inside
    fenced code is not one."""
    lines = (text or "").split("\n")
    want = heading.casefold()
    fence, start, level, end = False, None, 0, len(lines)
    for i, line in enumerate(lines):
        if line.lstrip().startswith(("```", "~~~")):
            fence = not fence
            continue
        m = None if fence else SECTION_HEADING_RE.match(line)
        if not m:
            continue
        if start is None:
            if m.group(2).strip().casefold() == want:
                start, level = i + 1, len(m.group(1))
        elif len(m.group(1)) <= level:
            end = i
            break
    if start is None:
        return None
    body = SECTION_COMMENT_RE.sub(lambda m: "\n" * m.group(0).count("\n"), "\n".join(lines[start:end]))
    return list(enumerate(body.split("\n"), start + 1))


def unclear_open(text, heading):
    """The questions still open in a record's `heading` section: checkboxes in
    any state but `[x]`, `[X]`, `[-]` — the same reading as a pending item."""
    out = []
    for n, line in section_lines(text, heading) or []:
        m = OPEN_BOX_RE.match(line)
        if m and m.group(1) not in "xX-":
            out.append((n, line.strip()))
    return out


def meetings_unclear(root, cfg, today):
    """Records with questions a meeting left for the owner and nobody answered:
    open checkboxes under `comms.meeting-rules.unclear.heading` in the
    `index.md` of a meeting held on or after `since`. A doubtful place is
    marked where it stands and asked in that one block; without a reader the
    block is where the mark drowns (the parse-practice survey, 2026-10: one
    project audits its unresolved marks at every session start for that
    reason). Off until the project names the heading."""
    heading, since, problem = unclear_rule(cfg)
    if heading is None or problem:
        return []
    base = os.path.join(root, str(cfg.get("meetings-dir") or "meetings"))
    if not os.path.isdir(base):
        return []
    out = []
    for name in sorted(os.listdir(base)):
        m = MEETING_DIR_RE.match(name)
        if not m:
            continue
        held = _mkdate(*m.groups())
        if not held or held > today or (since is not None and held < since):
            continue
        index = os.path.join(base, name, "index.md")
        try:
            with open(index, encoding="utf-8") as fh:
                text = fh.read()
        except (OSError, UnicodeDecodeError):
            continue
        open_ = unclear_open(text, heading)
        if open_:
            out.append({"meeting": os.path.relpath(os.path.join(base, name), root),
                        "held": held.isoformat(), "open": len(open_),
                        "first": open_[0][1][:120]})
    return out


def _series_of_dir(dirpath):
    """The `series:` a meeting directory declares in any of its role files."""
    for leaf in ("agenda.md", "questions.md", "prep.md", "index.md"):
        f = os.path.join(dirpath, leaf)
        if not os.path.isfile(f):
            continue
        try:
            with open(f, encoding="utf-8") as fh:
                fm_text, _ = fmmod.split_frontmatter(fh.read(LETTER_READ_LIMIT))
        except (OSError, UnicodeDecodeError, fmmod.FrontmatterError):
            continue
        v = fmmod.scalar_keys(fm_text).get("series")
        if v:
            return str(v).strip()
    return None


# The agenda grows by a ladder (crystal `meetings-agenda-stage`): a skeleton of
# the lines to touch a week ahead, the meat two days ahead, and — if the owner
# had the time — approved. The owner, 2026-11-24: "first just the lines to
# touch … then they take shape … great if I had time to approve them; if not,
# it grows the meat by itself". The stage is `prepared:` in agenda.md, the field
# the field sample grew (DL #5). `approved` is never owed: a meeting goes by the
# draft when there was no time.
STAGES = ("skeleton", "draft", "approved")
LADDER = ((2, "draft"), (7, "skeleton"))
# The session-start line speaks this close to a meeting (command-center,
# 2026-12-02: "a series meeting in two working days, and the agenda is a
# skeleton or there is no pitch").
READY_WORKDAYS = 2
# This many weekdays before a meeting a break can hide a stage already owed: the longest
# one known, the New Year holidays in Russia, takes seven of them.
HOLIDAYS_REACH = 2 * LADDER[-1][0]


def owed_stage(workdays):
    """The stage the ladder owes this many working days before the meeting."""
    for limit, stage in LADDER:
        if workdays <= limit:
            return stage
    return None


def meeting_prep(mdir):
    """What a meeting directory holds before the meeting, read from its files:
    the agenda and its stage, the prep, the pitch, whether a topic is spoken
    (`pitch: true` — then a pitch is owed), the topics' tracks, the series; our
    questions to it, and whether the owner goes (`comms_meeting.py`)."""
    out = {"agenda": None, "stage": None, "prep": None, "pitch": None, "pitch_owed": False,
           "questions": None, "presence": meetingmod.presence(mdir),
           "tracks": [], "series": None, "held": False}
    try:
        leaves = sorted(os.listdir(mdir))
    except OSError:
        return out
    out["held"] = "index.md" in leaves
    out["prep"] = "prep.md" if "prep.md" in leaves else None
    out["questions"] = "questions.md" if "questions.md" in leaves else None
    out["pitch"] = next((f for f in leaves if meetingmod.PITCH_RE.match(f)), None)
    if "agenda.md" in leaves:
        out["agenda"] = "agenda.md"
        try:
            data, _ = fmmod.read(os.path.join(mdir, "agenda.md"))
        except (OSError, UnicodeDecodeError, fmmod.FrontmatterError):
            data = {}
        data = data if isinstance(data, dict) else {}
        stage = str(data.get("prepared") or "").strip()
        out["stage"] = stage if stage in STAGES else None
        out["series"] = str(data["series"]).strip() if data.get("series") else None
        topics = data.get("topics") if isinstance(data.get("topics"), list) else []
        out["pitch_owed"] = any(isinstance(t, dict) and t.get("pitch") is True for t in topics)
        # The agenda's tracks: what `tracks:` names and what its topics name —
        # an agenda written as prose under its tracks has no `topics:` at all
        # (the program HQ's, measured 2026-12-02).
        declared = data.get("tracks")
        declared = [declared] if isinstance(declared, str) else (declared or [])
        out["tracks"] = sorted({_track_key(t) for t in declared if t} |
                               {_track_key(t.get("track")) for t in topics
                                if isinstance(t, dict) and t.get("track")})
    if out["series"] is None:
        out["series"] = _series_of_dir(mdir)
    return out


def _no_md(path):
    return path[:-3] if path.endswith(".md") else path


def _track_key(value):
    return _no_md(str(value or "").strip().strip("/"))


def knot_meetings(root, cfg, value):
    """→ [(meeting dir relative to root, plan id or None)] that a knot value
    names: `meetings/<date>-<slug>[/<file>][#<id>]`, several separated by
    commas, or a bare date when exactly one meeting directory carries it."""
    meetings_dir = str(cfg.get("meetings-dir") or "meetings").strip("/")
    out = []
    for part in str(value or "").split(","):
        link = part.strip().startswith("[[")
        path, _, anchor = link_path(part).partition("#")
        path = path.strip().strip("/")
        # `#^<id>` is how Obsidian links to a block; the id is what follows.
        anchor = anchor.strip().lstrip("^") or None
        # Obsidian's shortest path leaves the meetings directory out.
        if link and MEETING_DIR_RE.match(path) and not DATE_ONLY_RE.match(path):
            path = meetings_dir + "/" + path
        if DATE_ONLY_RE.match(path):
            hits = [d for d in glob.glob(os.path.join(root, meetings_dir, path + "-*"))
                    if os.path.isdir(d)]
            if len(hits) == 1:
                out.append((os.path.relpath(hits[0], root), anchor))
            continue
        if not path.startswith(meetings_dir + "/"):
            continue
        full = os.path.join(root, path)
        if os.path.isfile(full) or os.path.isfile(full + ".md"):
            full = os.path.dirname(full)
        if os.path.isdir(full):
            out.append((os.path.relpath(full, root), anchor))
    return out


DATE_ONLY_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")


# What an event waits for opens it: `⏰ after: the transcript of meetings/<dir>`,
# `⏰ после: протокол [[../../meetings/<dir>/index|…]]`, or the meeting itself.
# «The reply to the letter about meetings/<dir>» waits for a reply, and naming it
# would be a finding nobody could answer. A meeting named in words alone
# («транскрипт регулярки 05.11») is not guessed at.
EVENT_RECORD_RE = re.compile(
    r"^\W*(?:(?:the|a|an)\s+)?(?:transcript|record|minutes|notes|meeting(?!s/)|транскрипт|расшифровк|"
    r"протокол|запис[ьи]|встреч|регуляр)", re.I)
EVENT_STOP_RE = re.compile(r"\s(?:—|–|→|↪|·|\|)\s|[.;]\s|\[(?:who|state|due|nudges|track|at|plan)::|\(due:")


def event_meetings(root, cfg, line):
    """→ [meeting dir relative to root] whose record — or which itself — the
    line's `⏰ after:` event waits for, named by the directory."""
    line = outside_code(line)
    m = EVENT_RE.search(line)
    if not m:
        return []
    event = EVENT_STOP_RE.split(line[m.end():], maxsplit=1)[0]
    meetings_dir = str(cfg.get("meetings-dir") or "meetings").strip("/")
    names = list(re.finditer(r"(?<![\w-])%s/(\d{4}-\d{2}-\d{2}-[\w-]+)" % re.escape(meetings_dir), event))
    if not names:
        return []
    # Opened by the directory itself: nothing but link syntax and `../` before it.
    if not EVENT_RECORD_RE.match(event) and re.search(r"\w", event[:names[0].start()]):
        return []
    dirs = [os.path.join(meetings_dir, n.group(1)) for n in names]
    return [d for d in dirs if os.path.isdir(os.path.join(root, d))]


def plan_id_declared(mdir, plan_id):
    """A plan item's id is declared in a file of its meeting: as a block id
    (` ^<id>` closing a line) or as `id: <id>` — the form a plan file's
    frontmatter list writes (`- id: <id>`)."""
    pat = re.compile(r"(\s\^%s\s*$)|(^\s*(-\s+)?id:\s*[\"']?%s[\"']?\s*$)"
                     % (re.escape(plan_id), re.escape(plan_id)), re.M)
    for f in glob.glob(os.path.join(mdir, "*.md")):
        try:
            with open(f, encoding="utf-8") as fh:
                if pat.search(fh.read()):
                    return True
        except (OSError, UnicodeDecodeError):
            continue
    return False


def thread_on_agenda(item, tracks):
    """Is a thread's track one of the agenda topics' tracks? The thread's track
    is its `[track::]`, else the file it lives in — as a track that is a file
    (`org/roles.md`) or inside a track's folder (`gaps/alpha/index.md`). None
    when a thread in a file at the project's root names no track: nothing to
    compare."""
    own = _track_key(item.get("track"))
    if own:
        paths = [own]
    else:
        f = item["file"].replace(os.sep, "/")
        if "/" not in f:
            return None
        paths = [_no_md(f), os.path.dirname(f)]
    return any(p == t or p.startswith(t + "/") for p in paths for t in tracks if t)


def knot_findings(root, cfg, items, today):
    """→ {item id: [finding]} for open threads knotted on a meeting ahead
    (crystal `meetings-agenda-stage` DL #4): the thread knows its meeting, the
    agenda does not list threads. A `plan::` id that a file of the meeting
    declares is the thread's place in the plan; one that none declares points
    at nothing. A thread knotted otherwise is in the agenda when its track is
    one of the agenda's tracks. A thread that waits on a cancelled meeting, past
    or ahead, by a knot or by its event, will not hear from it."""
    out = {}
    cache, off = {}, {}

    def cancelled(mrel):
        if mrel not in off:
            off[mrel] = cancelledmod.cancellation(os.path.join(root, mrel), today)
        return off[mrel]

    for it in items:
        found = []
        waits = [mrel for name in KNOT_FIELDS for mrel, _ in knot_meetings(root, cfg, it.get(name))]
        for mrel in dict.fromkeys(waits + event_meetings(root, cfg, it["line"])):
            if cancelled(mrel):
                found.append({"meeting": mrel, "kind": "cancelled",
                              "text": "waits on %s, and that meeting did not take place («%s») — it will "
                                      "give no record; move the line to what will signal now"
                                      % (mrel, cancelled(mrel))})
        for name in ("at", "plan"):
            for mrel, plan_id in knot_meetings(root, cfg, it.get(name)):
                m = MEETING_DIR_RE.match(os.path.basename(mrel))
                held = _mkdate(*m.groups()) if m else None
                if held is None or held < today or cancelled(mrel):
                    continue
                if mrel not in cache:
                    cache[mrel] = meeting_prep(os.path.join(root, mrel))
                prep = cache[mrel]
                if name == "plan" and plan_id:
                    if plan_id_declared(os.path.join(root, mrel), plan_id):
                        continue
                    found.append({"meeting": mrel, "kind": "plan-id",
                                  "text": "`plan::` names #%s, and no file of %s declares it"
                                          % (plan_id, mrel)})
                    continue
                if (prep["agenda"] and prep["presence"] != meetingmod.READ
                        and thread_on_agenda(it, prep["tracks"]) is False):
                    found.append({"meeting": mrel, "kind": "not-in-agenda",
                                  "text": "knotted on %s, and its agenda is not on this thread's "
                                          "track — add a topic there, or move the knot" % mrel})
        if found:
            out[(it["file"], it["line_no"])] = found
    return out


def meetings_upcoming(root, cfg, today, items=(), off=frozenset()):
    """Every meeting directory dated today or later, not yet held (no
    `index.md`) and not cancelled: its date, working days to it, the agenda's stage against the
    one the ladder owes, the pitch, and the open threads knotted on it that its
    agenda does not cover. A meeting with an agenda that names no stage is not
    behind: the field is soft until the agenda writes it. One with no agenda, no
    prep and no questions of ours is behind once a skeleton is owed. A meeting
    the owner only reads owes nothing: no stage, no pitch. `off` — the holidays
    the working days leave out (`comms_workdays.known`)."""
    base = os.path.join(root, str(cfg.get("meetings-dir") or "meetings"))
    if not os.path.isdir(base):
        return []
    findings = knot_findings(root, cfg, items, today) if items else {}
    missing = {}
    for (f, n), found in findings.items():
        for x in found:
            if x["kind"] == "not-in-agenda":
                missing.setdefault(x["meeting"], []).append("%s:%d" % (f, n))
    rank = {s: i for i, s in enumerate(STAGES)}
    out = []
    for name in sorted(os.listdir(base)):
        m = MEETING_DIR_RE.match(name)
        mdir = os.path.join(base, name)
        if not m or not os.path.isdir(mdir):
            continue
        day = _mkdate(*m.groups())
        if day is None or day < today:
            continue
        prep = meeting_prep(mdir)
        if prep["held"] or cancelledmod.cancellation(mdir, today):
            continue
        rel = os.path.relpath(mdir, root)
        workdays = workdaysmod.until(today, day, off)
        reads = prep["presence"] == meetingmod.READ
        owed = None if reads else owed_stage(workdays)
        if owed is None:
            behind = False
        elif prep["agenda"]:
            behind = prep["stage"] is not None and rank[prep["stage"]] < rank[owed]
        else:
            behind = prep["prep"] is None and prep["questions"] is None
        out.append({
            "meeting": rel,
            "date": day.isoformat(),
            "series": prep["series"],
            "workdays": workdays,
            "stage": prep["stage"],
            "owed": owed,
            "behind": behind,
            "agenda": os.path.join(rel, prep["agenda"]) if prep["agenda"] else None,
            "pitch": os.path.join(rel, prep["pitch"]) if prep["pitch"] else None,
            "pitch_owed": prep["pitch_owed"] and not reads,
            "questions": os.path.join(rel, prep["questions"]) if prep["questions"] else None,
            "presence": prep["presence"],
            "not_in_agenda": missing.get(rel, []),
        })
    return out


def meeting_ahead(root, cfg, today):
    """Whether any meeting directory is dated today or later: only then does the
    count of days to one, and whose holidays are in it, matter."""
    try:
        names = os.listdir(os.path.join(root, str(cfg.get("meetings-dir") or "meetings")))
    except OSError:
        return False
    days = [_mkdate(*m.groups()) for m in map(MEETING_DIR_RE.match, names) if m]
    return any(d is not None and d >= today for d in days)


def holidays_line(known):
    """What the days to a meeting leave out, and what they do not."""
    if known.as_of is None:
        return "holidays not counted: %s" % known.note
    return "public holidays of %s left out, as of %s%s" % (
        ", ".join(known.countries), known.as_of, "; " + known.note if known.note else "")


def series_upcoming(root, cfg, today):
    """The next meeting of each declared series, from its `next:` — a date a
    person writes, never computed from `cadence`.

    Field case (command-center, 2026-09-23): the lawyer asked for questions
    "before the next regular", and the next regular was written down nowhere —
    `cadence: "as questions arise"` had been read as "no more regulars". A
    meeting tomorrow with no agenda is a signal of the same weight as an
    overdue item, and it cannot be given without the date.

    Reported: a meeting within SOON_DAYS (with whether it has an agenda or a
    prep yet), and a `next:` that has already passed — the field then says
    something false about the future, which is worse than saying nothing. So
    does a `next:` whose only meeting is cancelled: `cancelled` says why."""
    meetings_dir = str(cfg.get("meetings-dir") or "meetings")
    out = []
    for series in cfg.get("series") or []:
        if not isinstance(series, str) or not series.strip():
            continue
        series = series.strip()
        path = os.path.join(root, meetings_dir, series + ".md")
        try:
            with open(path, encoding="utf-8") as fh:
                fm_text, _ = fmmod.split_frontmatter(fh.read(LETTER_READ_LIMIT))
        except (OSError, UnicodeDecodeError, fmmod.FrontmatterError):
            continue
        raw = fmmod.scalar_keys(fm_text).get("next")
        m = re.match(r"^(\d{4})-(\d{2})-(\d{2})$", str(raw or "").strip())
        d = _mkdate(*m.groups()) if m else None
        if d is None:
            continue  # absent, or not a date — the linter reports the latter
        days = (d - today).days
        if days > SOON_DAYS:
            continue
        prepared, stage, off, live, goes = None, None, None, False, None
        for dirpath in sorted(glob.glob(os.path.join(root, meetings_dir, "%s-*" % d.isoformat()))):
            if not os.path.isdir(dirpath):
                continue
            declared = _series_of_dir(dirpath)
            slug = os.path.basename(dirpath)[11:]
            if declared == series or (declared is None and series in slug):
                why = cancelledmod.cancellation(dirpath, today)
                if why:
                    off = why
                    continue
                live = True
                goes = meetingmod.presence(dirpath)
                for leaf in ("agenda.md", "questions.md", "prep.md"):
                    if os.path.isfile(os.path.join(dirpath, leaf)):
                        prepared = os.path.relpath(os.path.join(dirpath, leaf), root)
                        break
                if prepared:
                    stage = meeting_prep(dirpath)["stage"]
                    break
        # `prepared` is the file, as it always was; the agenda's own field of
        # that name is `stage` here — one name, two meanings, would be a rename.
        out.append({"series": series, "date": d.isoformat(), "days": days,
                    "passed": days < 0, "prepared": prepared, "stage": stage,
                    "cancelled": None if live else off, "presence": goes,
                    "file": os.path.relpath(path, root)})
    return sorted(out, key=lambda x: x["date"])


# A topic that keeps being put off (crystal `series-queue-deferral-count`). The
# counter is the project's: a person raises it after a meeting, by the project's
# own idea of what counts — one HQ leaves it alone when the meeting itself was
# called off — and the plugin only reads it.
DEFERRALS_LIMIT = 3
# `**3** (20.11; 27.11)` is 3; `20.11 — not reached` opens with a date, not a count.
COUNT_RE = re.compile(r"^\W*(\d+)(?![\d.:/-]*\d)")
STRUCK_RE = re.compile(r"~~.*?~~")
TABLE_RULE_RE = re.compile(r"^\|[\s:|-]*-[\s:|-]*$")
NO_COUNT = ("", "—", "–", "-")


def deferrals_rule(cfg):
    """`comms.meeting-rules.deferrals` → (column, limit, problem). Off (all None)
    until the project names it; named and unreadable, it says so."""
    rules = cfg.get("meeting-rules")
    raw = rules.get("deferrals") if isinstance(rules, dict) else None
    if raw is None or raw is False:
        return None, None, None
    column = raw.get("column") if isinstance(raw, dict) else None
    limit = raw.get("limit", DEFERRALS_LIMIT) if isinstance(raw, dict) else None
    if not isinstance(column, str) or not column.strip():
        return None, None, ("comms.meeting-rules.deferrals names no `column` — the heading of the counter's column "
                            "in a series queue; the rule is not applied until it does")
    if isinstance(limit, bool) or not isinstance(limit, int) or limit < 1:
        return None, None, ("comms.meeting-rules.deferrals.limit is %r, not a number from 1 — the rule is not "
                            "applied until it is" % (limit,))
    return column.strip(), limit, None


def deferral_rows(text, column):
    """Rows of the tables of a series file that have the counter's column →
    [(line number, topic cell, counter cell)]; None when no table has it."""
    lines, out, seen = (text or "").split("\n"), [], False
    want, fence, col = fold(column), None, None
    for n, line in enumerate(lines, 1):
        fm = FENCE_RE.match(line.lstrip())
        if fm:
            fence = None if fence == fm.group(1) else (fence or fm.group(1))
        if fence is not None or not line.startswith("|"):
            col = None
            continue
        if n < len(lines) and TABLE_RULE_RE.match(lines[n].rstrip()):
            heads = [fold(clean(c).strip(" *`")) for c in table_cells(line)]
            col = heads.index(want) if want in heads else None
            seen = seen or col is not None
            continue
        if col is None or TABLE_RULE_RE.match(line.rstrip()):
            continue
        cells = table_cells(line)
        if col < len(cells):
            topic = next((c for i, c in enumerate(cells) if i != col and re.search(r"[^\W\d_]", clean(c))), "")
            out.append((n, topic, cells[col]))
    return out if seen else None


def deferral_count(cell):
    """→ the number that opens the counter cell, 0 for an empty one or a dash,
    None when it opens with anything else."""
    text = STRUCK_RE.sub("", cell).strip()
    if text.strip("* ") in NO_COUNT:
        return 0
    m = COUNT_RE.match(text)
    return int(m.group(1)) if m else None


def _series_file(root, cfg, series):
    return os.path.join(root, str(cfg.get("meetings-dir") or "meetings"), "%s.md" % series)


def topics_put_off(root, cfg):
    """→ (rows, note): topics still in the queue of a declared series whose
    counter reached the limit, [{"series", "file", "line_no", "count", "topic"}].

    Two rows have already been acted on and are not named: a topic struck out
    of the queue, and one whose counter cell links an outgoing letter — it went
    another way. In the one project that keeps such queues (2026-12-26) that
    was 6 of 11 rows at the limit; named for ever, they would teach the reader
    to skip the line. `note` says why the rule reads nothing."""
    column, limit, problem = deferrals_rule(cfg)
    if column is None:
        return [], problem
    out, found = [], False
    for series in cfg.get("series") or []:
        if not isinstance(series, str) or not series.strip():
            continue
        path = _series_file(root, cfg, series.strip())
        try:
            with open(path, encoding="utf-8") as fh:
                rows = deferral_rows(fh.read(), column)
        except (OSError, UnicodeDecodeError):
            continue
        found = found or rows is not None
        for n, topic, cell in rows or []:
            count = deferral_count(cell)
            if count is None or count < limit or strip_emoji(topic).lstrip("* ").startswith("~~"):
                continue
            if any(_letter_exists(root, path, m.group(1) or m.group(2)) for m in OUT_LINK_RE.finditer(cell)):
                continue
            out.append({"series": series.strip(), "file": os.path.relpath(path, root), "line_no": n,
                        "count": count, "topic": re.sub(r"[*`]", "", clean(strip_emoji(topic))).strip()})
    note = None if found else ("no queue of a declared series has a column «%s» (comms.meeting-rules.deferrals) — "
                               "the rule reads nothing" % column)
    return out, note


def _letter_exists(root, path, rel):
    rel = rel if rel.endswith(".md") else rel + ".md"
    return any(os.path.isfile(os.path.normpath(os.path.join(base, rel))) for base in (os.path.dirname(path), root))


def stale_sent_hints(root, items):
    """An item that says "send X" pointing at a letter that already carries
    `sent:`. Not a violation — the item may still owe something after the
    letter went out — but the one formal sign available that an open item is
    already done, and an item that is done and open is the state the whole
    mechanism exists to notice."""
    hints = []
    for it in items:
        if not SEND_WORDS_RE.search(it["line"]):
            continue
        for lm in OUT_LINK_RE.finditer(it["line"]):
            rel = lm.group(1) or lm.group(2)
            if not rel:
                continue
            if not rel.endswith(".md"):
                rel += ".md"
            path = os.path.normpath(os.path.join(root, os.path.dirname(it["file"]), rel))
            if not os.path.isfile(path):
                continue
            if letter_flags(path)[1]:
                hints.append((it, os.path.relpath(path, root)))
                break
    return hints


# --------------------------------------------------------------------------- #
# buckets, report, lint
# --------------------------------------------------------------------------- #

def buckets(items, today):
    edge = today + datetime.timedelta(days=SOON_DAYS)
    dated = [(i, datetime.date.fromisoformat(i["due"])) for i in items if i["due"]]
    return {
        "overdue": [i for i, d in dated if d < today],
        "soon": [i for i, d in dated if today <= d <= edge],
        "later": [i for i, d in dated if d > edge],
        "event": [i for i in items if i["date_kind"] == "event"],
        "undated": [i for i in items if not i["due"] and i["date_kind"] not in ("event",)],
    }


def _fmt(it, with_file=True, with_owner=True):
    flag = "🔴" if "🔴" in it["line"][:14] else "  "
    when = it["due"] or ("on an event" if it["date_kind"] == "event" else "no date")
    head = "%s %s" % (flag, when)
    if with_owner:
        head += " · %s" % it["owner"]
    if it.get("state"):
        head += " · %s" % it["state"]
    if it.get("nudges") not in (None, "", "0"):
        head += " · nudged %s" % it["nudges"]
    if with_file:
        head += " · %s" % it["file"]
    text = it["text"]
    if len(text) > 170:
        text = text[:167] + "…"
    return "%s\n      %s" % (head, text)


def _block(title, lst, key=None, with_file=True, with_owner=True):
    if not lst:
        return
    print("## %s (%d)" % (title, len(lst)))
    for it in sorted(lst, key=key or (lambda i: (i["due"] or "9999", i["file"]))):
        print("  " + _fmt(it, with_file, with_owner))
    print()


def report(root, cfg, items, today, by_owner=False, show_all=False):
    b = buckets(items, today)
    files = {i["file"] for i in items}
    print("# Pending on %s — %d open item(s) in %d file(s)\n" % (today.isoformat(), len(items), len(files)))

    if by_owner:
        order = [o for o in (cfg.get("owners") or []) if isinstance(o, str)]
        rank = {fold(o): n for n, o in enumerate(order)}
        groups, shown = {}, {}
        for it in items:
            groups.setdefault(it["owner_key"], []).append(it)
            shown.setdefault(it["owner_key"], it["owner"])

        # The other side first, ours last: people, then the declared owners in
        # the order `owners` lists them, then "us", then items nobody owns. An
        # item waiting on someone else decays while we do nothing, and being
        # read first is the only thing that recovers it — the order that put
        # "us" on top was the reader's own list read before anyone else's.
        # A name that stands for our side (the maintainer's own) goes LAST in
        # `owners`, and lands right before "us".
        def group_key(key):
            if key == "missing":
                return (4, "")
            if key == "us":
                return (3, "")
            kind, _, name = key.partition(":")
            if kind == "person":
                return (0, name)
            if name in rank:
                return (1, "%04d" % rank[name])
            return (2, name)

        for key in sorted(groups, key=group_key):
            name, lst = shown[key], groups[key]
            if not show_all:
                keep = set(id(i) for i in b["overdue"] + b["soon"] + b["event"] + b["undated"])
                lst = [i for i in lst if id(i) in keep]
            _block(name, lst)
    else:
        _block("🔴 Overdue", b["overdue"])
        _block("⏰ Next %d days" % SOON_DAYS, b["soon"])
        _block("🔁 Waiting on an event", b["event"], key=lambda i: i["file"])
        red = [i for i in b["undated"] if "🔴" in i["line"][:14]]
        if show_all:
            _block("❔ No review date — will not fire on its own", b["undated"], key=lambda i: i["file"])
            _block("📅 Later", b["later"])
        else:
            if red:
                _block("❔ No review date, 🔴 only — %d undated in total, rest under --all" % len(b["undated"]),
                       red, key=lambda i: i["file"])
            elif b["undated"]:
                print("## ❔ No review date: %d (--all)\n" % len(b["undated"]))
            if b["later"]:
                print("## 📅 Dated beyond %d days: %d (--all)\n" % (SOON_DAYS, len(b["later"])))

    hints = stale_sent_hints(root, items)
    if hints:
        print("## ⚠ Possibly already done — the item points at a letter marked `sent:` (%d)" % len(hints))
        for it, rel in hints:
            print("  %s → %s" % (it["file"], rel))
        print()
    drafts = unsent_drafts(root, cfg, today)
    if drafts:
        print("## 📝 Written and never sent (%d)" % len(drafts))
        for d in drafts:
            age = "%3d d" % d["age"] if d["age"] is not None else "  ? d"
            print("  %s · %s%s" % (age, d["file"], proposed_mark(d)))
        print()
    upcoming = series_upcoming(root, cfg, today)
    soon_series = [u for u in upcoming if not u["passed"]]
    if soon_series:
        print("## 📅 Series meetings within %d days (%d)" % (SOON_DAYS, len(soon_series)))
        for u in soon_series:
            when = "today" if u["days"] == 0 else "tomorrow" if u["days"] == 1 else "in %d days" % u["days"]
            prep = ("🔴 cancelled («%s») — write the date of the next one" % u["cancelled"] if u["cancelled"]
                    else "read, not attended" if u["presence"] == meetingmod.READ
                    else "prepared: %s" % u["prepared"] if u["prepared"] else "🔴 no agenda yet")
            print("  %s · %s · %s · %s" % (u["date"], u["series"], when, prep))
        print()
    knots = knot_findings(root, cfg, items, today)
    # Asked by a person: the one reader that waits for the holidays, and only for the first copy.
    known = workdaysmod.known(root, cfg, today, wait=True) if meeting_ahead(root, cfg, today) else workdaysmod.NONE
    ahead = meetings_upcoming(root, cfg, today, items, known.off)
    ladder = [u for u in ahead if u["owed"]]
    if known.as_of is None and not ladder and any(
            u["workdays"] <= HOLIDAYS_REACH and u["presence"] != meetingmod.READ for u in ahead):
        # The case the holidays are counted for: by weekdays nothing is owed, and it may be.
        print("📋 Meetings ahead: nothing owed yet — working days: Monday to Friday, %s" % holidays_line(known))
        print()
    if ladder:
        print("## 📋 Meetings ahead — the agenda by the ladder (%d)" % len(ladder))
        print("  working days: Monday to Friday, %s" % holidays_line(known))
        for u in ladder:
            stage = u["stage"] or ("no stage" if u["agenda"] else "our questions" if u["questions"] else "no agenda")
            flags = [("🔴 behind: %s owed" % u["owed"]) if u["behind"] else None,
                     "🔴 no pitch" if u["pitch_owed"] and not u["pitch"] else None,
                     ("%d thread(s) not in the agenda" % len(u["not_in_agenda"]))
                     if u["not_in_agenda"] else None]
            print("  %s · %s · %d working day(s) · %s%s" % (
                u["date"], os.path.basename(u["meeting"]), u["workdays"], stage,
                "".join(" · " + f for f in flags if f)))
        print()
    put_off, note = topics_put_off(root, cfg)
    if put_off:
        print("## 🔁 Put off %d times or more — not for the next agenda: a letter, an escalation, or out of the queue (%d)"
              % (deferrals_rule(cfg)[1], len(put_off)))
        for t in put_off:
            print("  %d× · %s:%d · %s" % (t["count"], t["file"], t["line_no"], t["topic"][:110]))
        print()
    if note:
        print("## ⚠ %s\n" % note)
    passed = [u for u in upcoming if u["passed"]]
    if passed:
        print("## ⚠ `next:` has passed — write the following meeting's date (%d)" % len(passed))
        for u in passed:
            print("  %s · %s · %s" % (u["date"], u["series"], u["file"]))
        print()
    waiting = [(it, x) for it in items for x in knots.get((it["file"], it["line_no"]), [])
               if x["kind"] == "cancelled"]
    if waiting:
        print("## 🚫 Waiting on a meeting that did not take place (%d)" % len(waiting))
        for it, x in waiting:
            print("  %s:%d · %s\n      %s" % (it["file"], it["line_no"], x["text"], it["text"][:140]))
        print()
    untranscribed = meetings_without_transcript(root, cfg, today)
    if untranscribed:
        print("## 🎙 Held, no transcript yet — last %s days (%d)"
              % (cfg.get("pending-transcript-days"), len(untranscribed)))
        for m in untranscribed:
            print("  %3d d · %s" % (m["age"], m["meeting"]))
        print()
    unclear = meetings_unclear(root, cfg, today)
    if unclear:
        heading = unclear_rule(cfg)[0]
        print("## ❓ Questions a meeting left for the owner — open in «%s» (%d)" % (heading, len(unclear)))
        for m in unclear:
            print("  %s · %s · %d open — %s" % (m["held"], m["meeting"], m["open"], m["first"]))
        print()
    return 0


# How many owners the session-start line names per count before it sums the rest.
BRIEF_OWNERS_SHOWN = 3


def whose(lst):
    """` (<owner> N · <owner> M)` — whose a count is. Field report (vault agent,
    2026-10-24): the agent's own checks (`[who:: агент]`) sat overdue next to
    the owner's — three of them, dated 8, 14 and 20 October — and nobody did
    them, because one number did not say whose they were. The most first."""
    counts, shown = {}, {}
    for it in lst:
        counts[it["owner_key"]] = counts.get(it["owner_key"], 0) + 1
        shown.setdefault(it["owner_key"], it["owner"])
    keys = sorted(counts, key=lambda k: (-counts[k], shown[k]))
    parts = ["%s %d" % (shown[k], counts[k]) for k in keys[:BRIEF_OWNERS_SHOWN]]
    rest = sum(counts[k] for k in keys[BRIEF_OWNERS_SHOWN:])
    if rest:
        parts.append("others %d" % rest)
    return " (%s)" % " · ".join(parts)


def brief(root, cfg, items, today, edited=()):
    """One line for a session start, and one more for sent letters edited since
    their commit. Silent when there is nothing to act on."""
    b = buckets(items, today)
    drafts = unsent_drafts(root, cfg, today)
    untranscribed = meetings_without_transcript(root, cfg, today)
    upcoming = series_upcoming(root, cfg, today)
    off = [u for u in upcoming if not u["passed"] and u["cancelled"]]
    unprepared = [u for u in upcoming if not u["passed"] and not u["prepared"] and not u["cancelled"]
                  and u["presence"] != meetingmod.READ]
    passed = [u for u in upcoming if u["passed"]]
    named = {(u["date"], u["series"]) for u in unprepared}
    not_ready = []
    known = workdaysmod.known(root, cfg, today) if meeting_ahead(root, cfg, today) else workdaysmod.NONE
    for u in meetings_upcoming(root, cfg, today, off=known.off):
        if u["workdays"] > READY_WORKDAYS or (u["date"], u["series"]) in named:
            continue
        why = ([u["stage"] or "no agenda"] if u["behind"] else []) + \
              (["no pitch"] if u["pitch_owed"] and not u["pitch"] else [])
        if why:
            not_ready.append("%s (%s)" % (os.path.basename(u["meeting"]), ", ".join(why)))
    knots = knot_findings(root, cfg, items, today).values()
    off_agenda = [f for f in knots if any(x["kind"] != "cancelled" for x in f)]
    waiting = [f for f in knots if any(x["kind"] == "cancelled" for x in f)]
    parts = []
    if b["overdue"]:
        parts.append("%d overdue%s" % (len(b["overdue"]), whose(b["overdue"])))
    if b["soon"]:
        parts.append("%d due within %d days%s" % (len(b["soon"]), SOON_DAYS, whose(b["soon"])))
    if drafts:
        proposed = sum(d["initiative"] is not None for d in drafts)
        parts.append("%d unsent draft(s)%s" % (
            len(drafts), ", %d of them not asked for — send or withdraw" % proposed if proposed else ""))
    if untranscribed:
        parts.append("%d meeting(s) without a transcript" % len(untranscribed))
    unclear = meetings_unclear(root, cfg, today)
    if unclear:
        parts.append("%d meeting record(s) with open questions for the owner in «%s»"
                     % (len(unclear), unclear_rule(cfg)[0]))
    if unprepared:
        # Named, not counted: which series is meeting without an agenda is the
        # whole message, and there are rarely more than two.
        parts.append("series meeting without an agenda: %s" % ", ".join(
            "%s %s" % (u["series"], u["date"]) for u in unprepared[:3]))
    if passed:
        parts.append("%d series with a past `next:`" % len(passed))
    ahead = {u["series"] for u in upcoming if not u["passed"] and not u["cancelled"]}
    put_off = [t for t in topics_put_off(root, cfg)[0] if t["series"] in ahead]
    if put_off:
        # Said while the agenda is being built, not from the day the counter
        # turned: a queue with no meeting in sight has nothing to decide yet.
        names = sorted({t["series"] for t in put_off})
        parts.append("%d topic(s) put off %d times or more in the queue of a series meeting within %d days: %s"
                     % (len(put_off), deferrals_rule(cfg)[1], SOON_DAYS, ", ".join(names)))
    if off:
        parts.append("`next:` names a cancelled meeting: %s"
                     % ", ".join("%s %s" % (u["series"], u["date"]) for u in off[:3]))
    if waiting:
        parts.append("%d item(s) wait on a meeting that did not take place (--lint names them)" % len(waiting))
    if not_ready:
        # The ladder owes a draft two working days ahead; a skeleton then, or a
        # spoken topic with no pitch, is the meeting arriving unprepared.
        parts.append("agenda not ready, %d working days or less: %s"
                     % (READY_WORKDAYS, ", ".join(not_ready[:3])))
    if known.countries and known.as_of is None and cfg.get("date-check") is not False:
        # The project named whose holidays count, and they are not in the count: the
        # line above may be missing for that alone.
        parts.append("days to a meeting: %s" % holidays_line(known))
    if off_agenda:
        parts.append("%d thread(s) knotted on a meeting ahead miss its agenda or plan (--lint names them)"
                     % len(off_agenda))
    if parts:
        if b["event"]:
            parts.append("%d waiting on an event" % len(b["event"]))
        print("[comms] pending: %s." % " · ".join(parts))
    if edited:
        print(edited_line(edited))
    return 1 if parts or edited else 0


def head_lines(root, path):
    rel = os.path.relpath(os.path.abspath(path), root)
    try:
        out = subprocess.check_output(["git", "-C", root, "show", "HEAD:%s" % rel],
                                      text=True, stderr=subprocess.DEVNULL)
    except Exception:  # noqa: BLE001
        return set()
    return set(line.rstrip() for line in out.splitlines())


LINT_CAP = 20


def lint(root, cfg, items, changed_only=False, cap=None, today=None):
    """Violations. `changed_only` keeps the lines absent from HEAD — a file that
    is new or untracked has no HEAD form, so every line counts as new, which is
    true and can still be a flood. Hence the cap: a hook that returns eighty
    findings at once is read as breakage and switched off, and the first twenty
    say the same thing."""
    if changed_only:
        cache, kept = {}, []
        for it in items:
            path = os.path.join(root, it["file"])
            if path not in cache:
                cache[path] = head_lines(root, path)
            if it["line"] not in cache[path]:
                kept.append(it)
        items = kept

    knots = knot_findings(root, cfg, items, today or cfgmod.today())

    problems, printed, suppressed = 0, 0, 0
    for it in items:
        warns = []
        if it["date_kind"] == "broken":
            warns.append("broken date marker — invisible to every detector, so it promises nothing")
        for name, read, others in [] if it["line"].startswith("|") else repeated_fields(it["line"]):
            warns.append("more than one `[%s::]` — the first is read, %s, not %s; leave the one that holds now, an old one goes "
                         "into the words of the line%s"
                         % (name, "`%s`" % read if read else "and it is empty",
                            ", ".join("`%s`" % v if v else "an empty one" for v in others),
                            " (several meetings go into one field, separated by commas)" if name in KNOT_FIELDS else ""))
        warns.extend(x["text"] for x in knots.get((it["file"], it["line_no"]), []))
        if it.get("full"):
            state = (it.get("state") or "").lower()
            if not state:
                warns.append("no `[state:: ask|sent|ack]` — ask: not sent yet, sent: waiting, ack: they confirmed")
            elif state not in STATES:
                warns.append("`[state:: %s]` — the state is ask, sent or ack; a finished item is `[x]`"
                             % it["state"])
            if it.get("nudges") not in (None, "") and not str(it["nudges"]).isdigit():
                warns.append("`[nudges:: %s]` — the number of reminders sent, 0 or more" % it["nudges"])
        if it["strict"]:
            if it["owner_kind"] == "missing":
                warns.append("no owner (a people link, an emphasised name, a name from comms.owners, "
                             "or `[who:: <slug>]`)" if not it.get("full") else
                             "`[who::]` is empty — who moves now: us until they confirm")
            if it["date_kind"] == "none" and it.get("full"):
                warns.append("no `[due:: YYYY-MM-DD]` — the day we come back to it")
            elif it["date_kind"] == "none":
                warns.append("no `⏰ <YYYY-MM-DD>`, `⏰ after: <event>` or `(due: YYYY-MM-DD)` — "
                             "or the full form, `[due:: YYYY-MM-DD]`")
            elif it["date_kind"] in ("dmy", "loose"):
                warns.append("date not in ISO form (read as %s)" % it["due"])
        if warns:
            problems += 1
            if cap is not None and printed >= cap:
                suppressed += 1
                continue
            printed += 1
            print("⚠ %s:%d — %s" % (it["file"], it["line_no"], "; ".join(warns)))
            print("    %s" % it["text"][:140])
    if suppressed:
        print("… and %d more" % suppressed)
    if problems:
        print("comms-pending: %d item(s) outside the contract" % problems)
    return 1 if problems else 0


def print_contract():
    print("# comms pending contract")
    print("config\tpending-paths\tglobs of files holding pending items (empty = off)")
    print("config\tpending-sections\t{\"waiting\": [...], \"action\": [...]} — headings, matched by prefix")
    print("config\towners\taccepted owner names, in report order")
    print("config\tpeople-dir\tdirectory of people profiles (default: people)")
    print("config\tpending-draft-days\tunsent-draft age threshold, 0 = off (default: 3)")
    print("config\tpending-transcript-days\twindow for 'held, no transcript', 0 = off (default: 0)")
    print("config\tmeeting-rules.unclear\t{\"heading\": …, \"since\": YYYY-MM-DD} — a record held on or after `since` "
          "with an open checkbox under that heading: a question the meeting left for the owner (default: off)")
    print("json\tmeetings_unclear: meeting, held, open (count), first (the first open line)")
    print("form\t- [ ] **<what>** — … [who:: <slug>] [state:: ask|sent|ack] [nudges:: N] [track:: <path>] [due:: YYYY-MM-DD]")
    print("form\tdue last: Obsidian Tasks reads fields only at the end of the line; only its own (completion::, cancelled::) may follow")
    print("form\tcheckbox state: [x] [X] [-] close the item; [ ], [/] and any other state are open")
    print("form\twho: who moves now — us until they confirm (ack); a profile slug, a name from comms.owners, or we")
    print("form\ta line with [who::] is under the full contract wherever it stands; the bold is then the subject")
    print("form\twaiting for an event: ⏰ after: <event> in place of [due::]; [due::] holds a date and nothing else")
    print("form\tthe knot, a date not ours to move: [at:: <YYYY-MM-DD | meetings/<date>-<slug>>], "
          "[plan:: <path>#<id>]; before [due::], which stays the review date")
    print("json\tknot: the date at the start of at:: (else plan::), or opening the last folder of its path before #; "
          "null otherwise")
    print("json\tevery item carries the same keys; new keys are added, a rename or a new meaning is announced first")
    print("key\tcancelled: <YYYY-MM-DD> — <why> in a role file of a meeting: not held, not ahead, owes no transcript and no "
          "agenda; a value without a date or a reason cancels nothing")
    print("cancelled\tan item whose at:: / plan:: names a cancelled meeting's directory, or whose ⏰ after: opens with a "
          "transcript, a record or the meeting itself and names the directory — a --lint warning; a meeting named in words "
          "is not guessed at")
    print("config\tmeeting-rules.deferrals\t{\"column\": …, \"limit\": N} — a topic in a declared series' queue whose counter "
          "in that column is N (default 3) or more: listed, and counted at session start when the series meets within "
          "7 days; not a struck-out topic, not one whose counter cell links an outgoing letter (default: off)")
    print("json\tseries_upcoming.cancelled: why the meeting `next:` names did not take place, null otherwise")
    print("json\tmeetings_upcoming: every meeting directory dated today or later with no index.md and not cancelled — date, workdays "
          "(Monday to Friday; the public holidays of comms.holiday-countries left out, `holidays` says whether), stage (agenda's prepared:), owed (the ladder: skeleton at 7, draft at 2), "
          "behind, agenda, pitch, pitch_owed, questions (questions.md), presence (attend | read, null — not known; "
          "read owes nothing: owed null, behind and pitch_owed false), not_in_agenda")
    print("json\tholidays: whether the working days of meetings_upcoming leave the public holidays out — counted, countries "
          "(comms.holiday-countries as written), as_of (the day they were asked; null — not counted), note (what is not "
          "counted and why, null otherwise)")
    print("json\tseries_upcoming.presence: the same word for the meeting `next:` names")
    print("ladder\tagenda.md prepared: skeleton | draft | approved; an agenda without it is never behind; no agenda, "
          "no questions.md and no prep is behind once a skeleton is owed; approved is never owed")
    print("knot\ta thread knotted on a meeting ahead whose agenda (tracks: and topics[].track) is not on its track, "
          "or a plan:: #id no file of the meeting declares (^id or id: <id>) — a --lint warning; a declared plan id "
          "is the thread's place in the plan")
    print("form\tthe old form below is read during the transition and gives an item with no state")
    print("marker\t[due:: YYYY-MM-DD]\tthe full form's date; (due:: YYYY-MM-DD), Dataview's round brackets, is the same field")
    print("marker\t⏰ YYYY-MM-DD")
    print("marker\t⏰ after: <event>\tany of после|при|когда|after|when|once|upon|on")
    print("marker\t(due: YYYY-MM-DD)\tthe crystal suite's own form")
    print("owner\t[[…/<people-dir>/<slug>|Alias]] OPENING the item | **name** | `name` | a name from comms.owners")
    print("owner\ta person further into the head is the object («tell <person>»), not the owner")
    print("order\t--owner: people · comms.owners in listed order · us · no owner")
    print("scope\tinside a declared section: owner AND date required")
    print("scope\telsewhere: only a line already carrying a marker is an item")
    print("scope\ta table row carrying a marker is an item, never a strict one")
    print("scope\t<meetings-dir>/<series>.md of every declared series is read too")
    print("draft\tany */comms/*.md whose frontmatter says draft: true or sent: false, and has no sent: value")
    print("skip\t- [x], ~~struck through~~, indented children, fenced code blocks")
    print("closing\t→ отдать: <who> — <why>; … (or → hand to: …) on an open item: who else needs the answer. Closing, "
          "cancelling or removing the item names them, unless the closed line says «отдано» / 'handed over' or, for a "
          "single recipient, links a letter that is sent")
    print("closing\ta filed ticket — a comms/*.md with `filed: <KEY>` — keeps an open item with that key in the pending "
          "files until `accepted: <YYYY-MM-DD>`; `no-open-line: <reason>` — none is owed")
    print("error\ta ticket filed since HEAD with no open item holding its key")
    print("error\tthe last open item with a filed ticket's key closed or removed, and the ticket not accepted")
    print("error\tbroken date marker")
    print("error\tno owner (declared section only)")
    print("error\tno date (declared section only)")
    print("error\tdate not in ISO form (declared section only)")
    print("error\ttwo fields of one name with different values — the first is read; leave the one that holds now. "
          "The same value twice is no error")
    print("form\ta field or a marker written in code (`…`, ``…``, <code>) is not read: there the form is talked about; "
          "a value written in code is a value")
    print("form\ta knot may be an Obsidian link: [at:: [[2026-11-20-sync/agenda|the sync]]] — the path before | is read")
    print("error\tfull form: no [state::], or a state other than ask, sent, ack")
    print("error\tfull form: [nudges::] that is not a number")


def main(argv):
    ap = argparse.ArgumentParser(add_help=False)
    ap.add_argument("files", nargs="*")
    ap.add_argument("--owner", action="store_true")
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--brief", action="store_true")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--lint", action="store_true")
    ap.add_argument("--changed", action="store_true")
    ap.add_argument("--cap", type=int, default=None)
    ap.add_argument("--hook-payload", action="store_true")
    ap.add_argument("--print-contract", action="store_true")
    ap.add_argument("--project-root", default=None)
    args = ap.parse_args(argv)

    if args.print_contract:
        print_contract()
        return 0

    args.payload = None
    if args.hook_payload:
        args.payload = json.loads(sys.stdin.read())
        if args.payload.get("tool_name") != "Bash":
            args.files = [args.payload["tool_input"]["file_path"]]

    root = args.project_root
    if root is None and args.payload and not args.files:
        root = cfgmod.project_root_of(args.payload.get("cwd") or os.getcwd())
    if root is None:
        root = cfgmod.project_root_of(args.files[0] if args.files else os.getcwd())
    root = os.path.abspath(root)

    cfg, cfg_err = cfgmod.load(root)
    if cfg_err:
        print("✖ %s" % cfg_err, file=sys.stderr)
        return 1
    if cfg.get("enabled") is False:
        return 0

    today = cfgmod.today()
    try:
        return run(args, root, cfg, today)
    except OverDeadline as over:
        if not args.brief:
            raise
        print(deadline_line(over.files))
        return 1


# Between the violations and the reminder on stdout: the hook prints the first as
# feedback that has to be answered, the second as context.
REMINDER_MARK = "\x1e"


def after_write(payload, root, cfg, scoped, today):
    """The hook's whole question in one process: → 1 with a violation, else 0."""
    rc = 0
    if payload.get("tool_name") != "Bash":
        path = os.path.abspath(payload["tool_input"]["file_path"])
        if path in scoped:
            rc = lint(root, cfg, collect(root, cfg, today, files=[path]),
                      changed_only=True, cap=LINT_CAP, today=today)
    violations, reminders = closing.check(payload, root, scoped, lambda p: letter_flags(p)[1])
    for line in violations:
        print(line)
    if reminders:
        print(REMINDER_MARK + "\n".join(reminders))
    return 1 if violations else rc


def run(args, root, cfg, today):
    # Before the pending-paths gate: letters live in `comms/` whether or not the
    # project keeps pending items.
    edited = edited_records(root) if args.brief else []
    retired = args.brief and cfg.get("retired-now")
    if retired:
        print(retired_line(retired))
    scoped = pending_files(root, cfg)
    if not scoped:
        if edited:
            print(edited_line(edited))
        return 1 if edited or retired else 0

    if args.payload is not None:
        return after_write(args.payload, root, cfg, scoped, today)

    if args.files:
        wanted = {os.path.abspath(f) for f in args.files}
        targets = [p for p in scoped if p in wanted]
        if not targets:
            return 0
    else:
        targets = scoped

    items = collect(root, cfg, today, files=targets)
    known = workdaysmod.known(root, cfg, today) if args.json else None

    if args.lint:
        return lint(root, cfg, items, changed_only=args.changed, cap=args.cap, today=today)
    if args.json:
        print(json.dumps({"today": today.isoformat(), "items": items,
                          "drafts": unsent_drafts(root, cfg, today),
                          "meetings_without_transcript":
                              meetings_without_transcript(root, cfg, today),
                          "meetings_unclear": meetings_unclear(root, cfg, today),
                          "series_upcoming": series_upcoming(root, cfg, today),
                          "meetings_upcoming": meetings_upcoming(root, cfg, today, items, known.off),
                          "holidays": {"counted": known.as_of is not None, "countries": known.countries,
                                       "as_of": known.as_of, "note": known.note}},
                         ensure_ascii=False, indent=1))
        return 0
    if args.brief:
        rc = 1 if brief(root, cfg, items, today, edited) or retired else 0
        if time.time() - STARTED_AT > SLOW_AFTER:
            print(slow_line())
            rc = 1
        return rc
    return report(root, cfg, items, today, by_owner=args.owner, show_all=args.all)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
