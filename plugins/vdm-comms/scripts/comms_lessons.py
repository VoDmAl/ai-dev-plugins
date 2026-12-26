#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""comms_lessons — what the owner already corrected in letters to this person,
shown at the moment a new draft to them is born.

The owner corrected the tone of letters to one addressee two days running; the
first lesson lay in the project's log of struck clauses, and nothing showed it
to the session that wrote the second (crystal `letters-recipient-tone`). So the
scaffold prints it beside the recipient's `trust`, and a hook of its own
(`comms-draft-lessons.sh`) hands it over with a new draft made by Write. Two
sources:

  * **the card** — the section `## Как писать` / `## How to write` of the
    profile, read where `trust` is read: a hand sees its HQ's;
  * **the log** — `comms.letter-cuts` (default `docs/llm/letter-cuts.md`), of
    this project only: the last three edits of letters to this person.

WHOSE LINE IT IS (DL #4). A lesson about one person shown for another is worse
than a lesson not shown, and a surname in a line is declined, shortened, or
somebody else's. So a line belongs to a person only through the letter it
links: exactly one letter (`…-out`) that is there, in the project, with exactly
one recipient, who is this person by slug or by an address of their profile.
Anything else — no link, a letter deleted, two letters, two recipients, «ibid.»
— is not shown. On the log it was measured on, 2026-12-26, 112 lines of 145
lead to one letter that is there.

WHAT IS LATEST. The log has sections with the newest line first in each, so its
tail is not the latest: lines are ordered by date. A date there has no year; it
is the letter's, or the next one when the day is earlier in the year than the
letter's own.

A card with `confidential: true` (or the former `trust: top`): neither its text
nor the lines are printed, only that they are there. A card that could not be
settled — the people directory unresolved, two cards, a slug or an address some
card mentions and none has as its own — may be such a one: the lines are named by number
and not printed. Nothing found, no file, a reading that broke: silence
— a draft is never held up by this.

Stdlib only, like the rest of the plugin.
"""
from __future__ import annotations

import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import comms_config as cfgmod  # noqa: E402
import comms_frontmatter as fmmod  # noqa: E402
import comms_letter  # noqa: E402
import comms_people  # noqa: E402

DEFAULT_CUTS = "docs/llm/letter-cuts.md"
MAX_LINES = 3        # edits of the log, per person
MAX_LINE = 300       # characters of one edit; half a kilobyte on average in the field
MAX_SECTION = 1200   # characters of the card's section
MAX_PEOPLE = 3       # recipients of one draft

HEADING_RE = re.compile(r"^(#{2,3})\s+(?:как писать|how to write)\s*(?:[:(—–-].*)?$", re.I)
ANY_HEADING_RE = re.compile(r"^(#{1,6})\s")
FENCE_RE = re.compile(r"^\s*(```|~~~)")
WIKI_RE = re.compile(r"\[\[([^\[\]|#]+)(?:#[^\[\]|]*)?(?:\\?\|([^\[\]]*))?\]\]")
MD_RE = re.compile(r"\[([^\[\]]*)\]\(<?([^()<>\s]+)>?\)")
LINE_DATE_RE = re.compile(r"^[-*]\s+\W{0,3}(\d{1,2})\.(\d{1,2})(?:\.(\d{4}))?\b")
LETTER_DATE_RE = re.compile(r"^(\d{4})-(\d{2})-(\d{2})-")


def _read(path):
    # -sig: a BOM before `---` would hide the frontmatter, and with it the mark
    with open(path, encoding="utf-8-sig", errors="replace") as fh:
        return fh.read()


def _cut(text, limit):
    """The text within `limit`, the cut said in words: a lesson that ends in the
    middle must not read as whole."""
    if len(text) <= limit:
        return text
    return "%s… [cut: %d more characters]" % (text[:limit].rstrip(), len(text) - limit)


# --- who ---------------------------------------------------------------------

class Person:
    def __init__(self, written, slug=None, address=None, path=None, settled=True):
        self.written, self.path = written, path
        self.settled = settled   # the card was found, or a whole search says there is none
        self.slugs = {slug.lower()} if slug else set()
        self.addresses = {address} if address else set()
        if path:
            self.slugs.add(os.path.splitext(os.path.basename(path))[0].lower())
            self.addresses |= set(comms_people.addresses(path))

    def is_named(self, one):
        return bool((one["slug"] and one["slug"].lower() in self.slugs)
                    or (one["address"] and one["address"] in self.addresses))


def _find_card(pdir, slug, address):
    """(the person's one card or None, whether that is settled). By file name in
    the whole tree, or by an address the card lists as its own — not
    `comms_people.find`, which takes a mention in somebody else's prose."""
    hits, mentioned = [], False
    # A plain substring, wider than a name's own bounds on purpose: a mention only
    # withholds the lines, and `@login` or `_login_` missed would print them.
    wanted = (slug or address).lower()
    for path in comms_people._profiles(pdir):
        if slug and os.path.splitext(os.path.basename(path))[0].lower() == slug.lower():
            hits.append(path)
            continue
        try:
            if wanted not in _read(path).lower():
                continue
        except OSError:
            mentioned = True   # may be theirs: not known
            continue
        mentioned = True
        if address and address in comms_people.addresses(path):
            hits.append(path)
    if len(hits) == 1:
        return hits[0], True
    return None, not hits and not mentioned


def person(written, where):
    one = comms_letter._recipient(written, None)
    if not one["slug"] and not one["address"]:
        return None
    path, settled = _find_card(where["dir"], one["slug"], one["address"]) if where else (None, False)
    return Person(written, one["slug"], one["address"], path, settled)


# --- the card ----------------------------------------------------------------

def section(body):
    """The text under the card's heading, up to the next heading of its level
    or above; "" when there is none or it is empty."""
    out, level, fenced = [], 0, False
    for line in body.split("\n"):
        if FENCE_RE.match(line):
            fenced = not fenced
        elif not fenced:
            if not level:
                m = HEADING_RE.match(line.strip())
                if m:
                    level = len(m.group(1))
                    continue
            else:
                m = ANY_HEADING_RE.match(line)
                if m and len(m.group(1)) <= level:
                    break
        if level:
            out.append(line.rstrip())
    return "\n".join(ln for ln in out if ln.strip())


def card(path):
    """(the section's text, whether the card is confidential). A frontmatter
    that cannot be read may be hiding the mark, so it counts as confidential."""
    text = _read(path)
    try:
        fm_text, body = fmmod.split_frontmatter(text)
    except fmmod.FrontmatterError:
        return section(text), True
    return section(body), comms_people.is_confidential(fm_text or text)


# --- the log -----------------------------------------------------------------

def _entries(text):
    """(line number, text) of each top-level bullet, its wrapped lines joined."""
    out, fenced = [], False
    for n, line in enumerate(text.split("\n"), 1):
        if FENCE_RE.match(line):
            fenced = not fenced
            continue
        if fenced:
            continue
        if re.match(r"^[-*]\s+\S", line):
            out.append([n, line.rstrip()])
        elif out and re.match(r"^\s+\S", line) and out[-1] is not None:
            out[-1][1] += " " + line.strip()
        else:
            out.append(None)
    return [e for e in out if e]


def _letter_of(line, log_dir, root):
    """The one letter the line links, or None in any doubt."""
    targets = [m.group(1) for m in WIKI_RE.finditer(line)] + [m.group(2) for m in MD_RE.finditer(line)]
    found = set()
    for target in targets:
        name = os.path.basename(target.strip())
        name = name[:-3] if name.endswith(".md") else name
        if "/comms/" not in "/" + target and not name.endswith("-out"):
            continue
        path, fault = comms_letter.resolve_wikilink(target, log_dir, root)
        if fault or not comms_letter._inside(path, root):
            return None
        found.add(os.path.realpath(path))
    return found.pop() if len(found) == 1 else None


def _only_recipient(path):
    """The letter's one recipient, or None: none, several, or unreadable."""
    try:
        fm_text, _ = fmmod.split_frontmatter(_read(path))
        value = fmmod.key(fm_text, "to")[1]
    except (OSError, fmmod.FrontmatterError):
        return None
    values = comms_letter._values(value)
    if len(values) == 1 and "," in values[0]:
        return None
    return comms_letter._recipient(values[0], None) if len(values) == 1 else None


def _when(line, letter):
    """The day of the edit as a sortable tuple."""
    m, d = LINE_DATE_RE.match(line), LETTER_DATE_RE.match(os.path.basename(letter))
    sent = tuple(int(x) for x in d.groups()) if d else (0, 0, 0)
    if not m:
        return sent
    day = (int(m.group(2)), int(m.group(1)))
    year = int(m.group(3)) if m.group(3) else sent[0] + (1 if day < sent[1:] else 0)
    return (year,) + day


def log_path(root, cfg):
    """(path, as named) of this project's log, or None when there is none, or
    the key leads out of the project."""
    named = cfg.get("letter-cuts")
    named = named.strip() if isinstance(named, str) and named.strip() else DEFAULT_CUTS
    path = os.path.normpath(os.path.join(root, named))
    return (path, named) if os.path.isfile(path) and comms_letter._inside(path, root) else None


def edits(root, cfg, who):
    """[[(line number, text), …] newest first, one list per person of `who`]."""
    out = [[] for _ in who]
    log = log_path(root, cfg)
    if not log:
        return out
    seen = {}
    for n, line in _entries(_read(log[0])):
        letter = _letter_of(line, os.path.dirname(log[0]), root)
        if not letter:
            continue
        if letter not in seen:
            seen[letter] = _only_recipient(letter)
        one = seen[letter]
        for i, p in enumerate(who):
            if one and p.is_named(one):
                out[i].append((_when(line, letter), n, line))
    for i, found in enumerate(out):
        found.sort(key=lambda e: e[0], reverse=True)   # stable: the log's own order within a day
        out[i] = [(n, line) for _, n, line in found]
    return out


def _plain(line):
    """A line without its bullet, and a link as its words: the path is long and
    the line's number leads to it."""
    line = re.sub(r"^[-*]\s+", "", line)
    line = WIKI_RE.sub(lambda m: m.group(2) or os.path.basename(m.group(1)), line)
    return MD_RE.sub(lambda m: m.group(1) or os.path.basename(m.group(2)), line)


# --- the block ----------------------------------------------------------------

def _one(p, found, where, log_name):
    text, closed = card(p.path) if p.path else ("", False)
    if not text and not found:
        return []
    shown = os.path.relpath(p.path, where["hq_root"]) if p.path else None
    name = os.path.splitext(os.path.basename(p.path))[0] if p.path else p.written
    if closed:
        have = (["a section on how to write to them"] if text else []) + (
            ["%d edit(s) of the owner's in %s" % (len(found), log_name)] if found else [])
        return ["Lessons for `%s`: the card (%s) is confidential, not printed here. There is %s — "
                "ask the owner before leaning on it." % (name, shown, " and ".join(have))]
    if not p.settled:
        return ["Lessons for `%s`: %d edit(s) of the owner's in %s, line(s) %s — not printed: their card could not be "
                "settled, and it may be confidential." % (name, len(found), log_name, ", ".join(
                    str(n) for n, _ in found[:MAX_LINES]))]
    lines = ["Lessons for `%s` — what the owner already corrected in letters to them:" % name]
    if text:
        lines.append("  the card, %s:" % shown)
        lines += ["    " + ln for ln in _cut(text, MAX_SECTION).split("\n")]
    if found:
        last = found[:MAX_LINES]
        lines.append("  the latest edits, %d of %d in %s:" % (len(last), len(found), log_name))
        lines += ["    :%d  %s" % (n, _cut(_plain(line), MAX_LINE)) for n, line in last]
    if found and not text:
        if not p.path:
            lines.append("  they have no card in people/ — a lesson that will hold next time goes there, "
                         "under `## How to write`")
        elif where["hq"]:
            lines.append("  the card has no `## How to write` — a lesson that will hold next time goes there: "
                         "brief the HQ `%s`" % where["hq"])
        else:
            lines.append("  the card has no `## How to write` — lift the lesson that will hold next time into %s" % shown)
    return lines


def block(root, cfg, written):
    """The text for a new draft to `written` (values of `to:`), "" when there
    is nothing to say. Never raises: a reminder does not hold a letter up."""
    try:
        values = [w for w in comms_letter._values(written) if w][:MAX_PEOPLE]
        if not values:
            return ""
        try:
            where = comms_people.locate(root, cfg)
        except comms_people.Unresolved:
            where = None
        who = [p for p in (person(w, where) for w in values) if p]
        log = log_path(root, cfg)
        lines = []
        for p, found in zip(who, edits(root, cfg, who)):
            lines += _one(p, found, where, log[1] if log else "")
        return "\n".join(lines)
    except Exception:  # noqa: BLE001 — see above
        return ""


def main():
    """The hook: a Write that creates an outgoing letter which is not sent."""
    try:
        payload = json.loads(sys.stdin.read())
        given = payload.get("tool_input") or {}
        path, content = str(given.get("file_path") or ""), str(given.get("content") or "")
        if (payload.get("tool_name") != "Write" or not re.search(r"/comms/[^/]*-out\.md$", path)
                or os.path.exists(path)):
            return 0
        fm_text, _ = fmmod.split_frontmatter(content)
        if fmmod.scalar_keys(fm_text).get("sent"):
            return 0
        root = cfgmod.project_root_of(path)
        cfg, err = cfgmod.load(root)
        if err or cfg.get("enabled") is False:
            return 0
        comms_people.HQ_TIMEOUT = 3   # the draft waits for this: a slow access layer costs the card, not the time
        text = block(root, cfg, fmmod.key(fm_text, "to")[1])
        if text:
            print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                                     "additionalContext": text}}, ensure_ascii=False))
    except Exception:  # noqa: BLE001 — a reminder
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
