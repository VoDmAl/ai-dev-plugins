# -*- coding: utf-8 -*-
"""Whose words a meeting record repeats, when they were not at the meeting —
`comms.meeting-rules.outside-speaker` (crystal `meetings-speaker-not-participant`).

A machine transcript turns a word into a surname, the record says "<surname>
said", and the next session takes it for a fact. The line is named when the
surname belongs to a profile, that person is not in `people:`, and the line says
nothing of where the words come from: no timecode, no date, no link.

Not knowing a participant reads as silence. A participant whose surname cannot
be read — no profile, no Cyrillic heading, a first name alone — silences the
whole record, and a surname like a participant's is taken for theirs whatever
its ending. Someone absent, on the contrary, is known only by an exact form: the
nominative before the verb, the genitive after «по словам».

Known limits: Russian only; a surname with no profile is not named, since nothing
on disk tells it from any other capitalised word."""
from __future__ import annotations

import difflib
import os
import re

import comms_frontmatter as fm

WORD = r"[А-ЯЁ][а-яё]+(?:-[А-ЯЁ][а-яё]+)?"
NAME = r"%s(?: %s){0,2}" % (WORD, WORD)
OPEN = r"\**(?:\[\[(?P<card>[^\]|\n]*)\|)?\**"
SAID = r"(?:сказал|говорил|сообщил)а?|говорит|сообщает"
BEFORE_VERB_RE = re.compile(r"(?<![\w-])%s(?P<who>%s)\**(?:\]\])?\**\s+(?:(?:сам|сама|тоже|также|прямо)\s+)?"
                            r"(?:%s)(?!\w)" % (OPEN, NAME, SAID))
IN_WORDS_OF_RE = re.compile(r"(?<!\w)(?:[Пп]о словам|[Сс]о слов)\s+%s(?P<who>%s)\**(?:\]\])?" % (OPEN, NAME))
# Where the words come from: a timecode, a date, a link.
SOURCE_RE = re.compile(r"(?<!\d)\d{1,2}:\d{2}(?!\d)"
                       r"|(?<![\d.])(?:0?[1-9]|[12]\d|3[01])\.(?:0[1-9]|1[0-2])(?!\d)"
                       r"|(?<!\d)\d{4}-\d{2}-\d{2}(?!\d)"
                       r"|\[\[|\]\(|https?://")
HEADING_RE = re.compile(r"(?m)^#\s+(.+)$")
ENDING_RE = re.compile(r"(?:ого|его|ому|ему|ыми|ими|ой|ей|ый|ий|ая|яя|ую|юю|ым|им|ом|ем|ою|ых|их|[аяуюеыиоьй])$")
LATIN = dict(zip("абвгдезийклмнопрстуфхцчшщъыьэюя",
                 "a b v g d e z i y k l m n o p r s t u f kh ts ch sh sch  y  e yu ya".split(" ")), ж="zh")


def fold(word):
    return word.lower().replace("ё", "е")


def alike(a, b):
    """One surname up to its ending: Петров, Петрова, Петровой. Wide on
    purpose — it only ever silences."""
    a, b = ENDING_RE.sub("", fold(a)), ENDING_RE.sub("", fold(b))
    return a == b or (min(len(a), len(b)) >= 4 and abs(len(a) - len(b)) <= 1
                      and (a.startswith(b) or b.startswith(a)))


def genitives(surname):
    s = fold(surname)
    if s.endswith(("ый", "ий", "ой")):
        return {s[:-2] + "ого", s[:-2] + "его", s[:-1] + "я"}
    if s.endswith(("ая", "яя")):
        return {s[:-2] + "ой", s[:-2] + "ей"}
    if s.endswith("а"):
        return {s[:-1] + "ой", s[:-1] + "ы", s[:-1] + "и"}
    if s.endswith("я"):
        return {s[:-1] + "и", s[:-1] + "ей"}
    if s[-1] in "ьй":
        return {s[:-1] + "я", s[:-1] + "и"}
    if s[-1] in "оеиуюыэ" or s.endswith(("ых", "их")):
        return {s}
    out = {s, s + "а"}
    if s.endswith(("ец", "ок", "ек")):
        out.add(s[:-2] + s[-1] + "а")
    return out


def _latin(word):
    return "".join(LATIN.get(c, c) for c in fold(word))


def profile_names(path, slug):
    """(words of the name in the heading, the surname or None). The heading is
    the body's first; which word is the surname the slug says (`ivan-petrov`),
    since both orders are written."""
    try:
        with open(path, encoding="utf-8") as fh:
            body = fm.split_frontmatter(fh.read())[1]
    except (OSError, UnicodeDecodeError, fm.FrontmatterError):
        return [], None
    m = HEADING_RE.search(body)
    words = re.findall(WORD, re.split(r"[—–(|:,/]", m.group(1))[0]) if m else []
    last = slug.lower().split("-")[-1]
    near = sorted(((difflib.SequenceMatcher(None, _latin(w), last).ratio(), w) for w in words), reverse=True)
    return words, near[0][1] if near and near[0][0] >= 0.6 else None


class People:
    """The profiles of one project, read when a line first asks for them."""

    def __init__(self, pdir):
        self.names = {}
        for dp, dn, files in os.walk(pdir):
            dn[:] = sorted(d for d in dn if not d.startswith("."))
            for f in sorted(files):
                if f.endswith(".md"):
                    self.names.setdefault(f[:-3], profile_names(os.path.join(dp, f), f[:-3]))
        self.surnames = {slug: s for slug, (_, s) in self.names.items() if s}


_READ = {}


def people_of(pdir):
    if pdir not in _READ:
        _READ[pdir] = People(pdir)
    return _READ[pdir]


def _mentions(line):
    for rx, forms in ((BEFORE_VERB_RE, lambda s: {fold(s)}), (IN_WORDS_OF_RE, genitives)):
        for m in rx.finditer(line):
            rest = line[:m.start()] + " " + line[m.end():]
            if not SOURCE_RE.search(rest):
                yield m, forms


def outside_speakers(lines, participants, pdir):
    """([(line number, the name as written)], nothing_to_read). `lines` are
    (number, text); `participants` the slugs of `people:`."""
    found = [(n, m, forms) for n, line in lines for m, forms in _mentions(line)]
    if not found or not participants:
        return [], False
    people = people_of(pdir)
    if not people.surnames:
        return [], True
    if any(slug not in people.surnames for slug in participants):
        return [], False
    theirs = [w for slug in participants for w in people.names[slug][0]]
    out = []
    for n, m, forms in found:
        card = os.path.basename((m.group("card") or "").split("#")[0])
        if (card[:-3] if card.endswith(".md") else card) in participants:
            continue
        for word in m.group("who").split():
            absent = [s for s in people.surnames.values() if fold(word) in forms(s)]
            if absent and not any(alike(x, w) for x in absent + [word] for w in theirs):
                out.append((n, m.group("who")))
                break
    return out, False
