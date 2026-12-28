# -*- coding: utf-8 -*-
"""The dates a text names, and the word that a date stands: `date_ok`.

`mentions(text, ref)` reads the forms a draft written in English names a day by
— «May 7–9», «26 November», «5/7», «Saturday the 8th», «by the 21st» — and
`2027-05-07` in any language. The forms and most of the traps come from a
script one HQ ran over its letters for a month (crystal `date-check`):

  * a date with no year is the nearest one ahead, up to nine months, or up to
    three behind; with a day of the week beside it, the year where the two agree;
  * «May 5 – 7 pm» is a time, « — » with blanks is a pause and not a range;
  * «May» and «March» count with a capital only: «you may 5 times» is no date;
  * `1/2`, `2/3` and their like are fractions unless a preposition says a date,
    and `5/7` is read at all only where the text is mostly in Latin letters:
    elsewhere it is a fraction or a day before a month;
  * «Saturday the 29th» is read from today and from an explicit date of the same
    paragraph: «May 28: … Saturday the 29th» is in May. A date too many is a line
    to skip, a date missed is the failure this exists for.

NOT READ: a day of the week alone («on Thursday») — the donor's one false alarm
came from it — and Russian forms («8 января», «08.01»): crystal
`date-check-at-write`.

`date_ok` in a frontmatter is a judgement written beside the date:

    date_ok: ["2027-01-01 — the trip starts on it, the owner's word of 2026-11-25"]

A date or a range `A..B`, and the reason. A date with no reason clears nothing
— the one reader is here, for the linter and for the check (`comms_day.py`)."""
from __future__ import annotations

import datetime as dt
import re
from collections import namedtuple

import comms_frontmatter as fm

KEY = "date_ok"
FORM = "`date_ok: [\"<YYYY-MM-DD> — <why it stands>\"]`, a range as `A..B`"

# first, last — dates; label — the words of the text; wrong — a day of the week that
# is not the date's, as `(said, date)`, or None.
Mention = namedtuple("Mention", "first last label wrong")

RANGE_MAX = 31      # days; a longer span is two dates, not a month of them
ONE_DAY = dt.timedelta(days=1)

MONTHS = {m: i for i, ms in enumerate([
    ("jan", "january"), ("feb", "february"), ("mar", "march"), ("apr", "april"), ("may",), ("jun", "june"),
    ("jul", "july"), ("aug", "august"), ("sep", "sept", "september"), ("oct", "october"), ("nov", "november"),
    ("dec", "december")], 1) for m in ms}
WEEKDAYS = {w: i for i, ws in enumerate([
    ("mon", "monday"), ("tue", "tues", "tuesday"), ("wed", "wednesday"), ("thu", "thur", "thurs", "thursday"),
    ("fri", "friday"), ("sat", "saturday"), ("sun", "sunday")]) for w in ws}
DAY_NAMES = ("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday")


def _any(words):
    return r"(?:" + "|".join(sorted(words, key=len, reverse=True)) + r")\b\.?"


MON, WD, ORD = _any(MONTHS), _any(WEEKDAYS), r"(?:st|nd|rd|th)?"
DASH = r"\s*(?:–|-|to|through|thru)\s*"
NO_TIME = r"(?!\s*(?:[ap]\.?m\b|:\d))"

RX_ISO = re.compile(
    rf"(?i)(?:\b(?P<wd>{WD}),?\s+)?(?<![\w./-])(?P<a>20\d\d-\d\d-\d\d)(?![\w-])"
    rf"(?:\s*(?:\.\.|…|–|—|-|to|through)\s*(?P<b>20\d\d-\d\d-\d\d)(?![\w-]))?(?:\s*\((?P<wdt>{WD})\))?")
RX_MD = re.compile(      # [Fri–Sun,] May 7[–9 | – June 1][, 2027] [(Sun)]
    rf"(?i)\b(?:(?P<wd1>{WD}){DASH})?(?:(?P<wd>{WD}),?\s+)?(?P<m>{MON})\s+(?P<d>\d{{1,2}}){ORD}\b"
    rf"(?:{DASH}(?:(?:{WD}),?\s+)?(?:(?P<m2>{MON})\s+)?(?P<d2>\d{{1,2}}){ORD}\b{NO_TIME})?"
    rf"(?:,?\s+(?P<y>20\d\d)\b)?(?:\s*\((?P<wdt>{WD})\))?")
RX_DM = re.compile(      # 7–9 May, 26 November
    rf"(?i)(?<![\d/.:-])(?P<d>\d{{1,2}}){ORD}(?:{DASH}(?P<d2>\d{{1,2}}){ORD})?\s+(?:of\s+)?(?P<m>{MON})(?![a-z])"
    rf"(?:,?\s+(?P<y>20\d\d)\b)?")
RX_NUM = re.compile(     # 5/7, 5/7–5/9, 5/7-9, 5/7/2027
    rf"(?i)(?:\b(?P<say>on|by|until|till|before|after|from|{WD}),?\s+)?"
    r"(?<![\d/])(?P<m>1[0-2]|0?[1-9])/(?P<d>3[01]|[12]\d|0?[1-9])(?:/(?P<y>20\d\d|\d\d))?"
    r"(?:\s*[–-]\s*(?:(?P<m2>1[0-2]|0?[1-9])/)?(?P<d2>3[01]|[12]\d|0?[1-9])(?!\s*[ap]\.?m\b))?(?![\d/])")
RX_WD_ORD = re.compile(rf"(?i)\b(?P<wd>{WD}),?\s+(?:the\s+)?(?P<d>\d{{1,2}})(?:st|nd|rd|th)\b")     # Saturday the 8th
RX_ORD = re.compile(r"(?i)\b(?:on|by|until|till|before|after|from)\s+the\s+(?P<d>\d{1,2})(?:st|nd|rd|th)\b"
                    r"(?!\s+(?:of\b|[a-z]))")      # by the 21st, not «on the 2nd floor»
FRACTIONS = {(1, 2), (1, 3), (2, 3), (1, 4), (3, 4)}

STRIP = (re.compile(r"(?s)<!--.*?-->"), re.compile(r"(?m)^\s*>.*$"), re.compile(r"https?://\S+"),
         re.compile(r"\[\[[^\]]*\]\]"), re.compile(r"\]\([^)\s]*\)"), re.compile(r"(?s)```.*?```"),
         re.compile(r"`[^`\n]*`"))


def _month(word):
    """The month's number, or None for «may» and «march» with a small letter."""
    w = word.lower().rstrip(".")
    return None if w in ("may", "mar", "march") and not word[0].isupper() else MONTHS[w]


def _weekday(word):
    return WEEKDAYS.get(word.lower().rstrip(".")) if word else None


def _day(y, m, d):
    try:
        return dt.date(y, m, d)
    except ValueError:
        return None


def _year_for(m, d, ref, y=None, wd=None):
    if y:
        y = int(y)
        return _day(y + 2000 if y < 100 else y, m, d)
    near = [c for c in (_day(yy, m, d) for yy in (ref.year - 1, ref.year, ref.year + 1)) if c]
    if wd is not None:
        fits = [c for c in near if c.weekday() == wd and abs((c - ref).days) <= 400]
        if fits:
            return min(fits, key=lambda c: (abs((c - ref).days), c < ref))
    return next((c for c in near if ref - dt.timedelta(days=90) < c <= ref + dt.timedelta(days=275)), None)


def _closest(anchor, ok, back, ahead):
    found = [c for c in (anchor + dt.timedelta(days=k) for k in range(-back, ahead + 1)) if ok(c)]
    return min(found, key=lambda c: (abs((c - anchor).days), c < anchor)) if found else None


def _latin(text):
    return len(re.findall(r"[A-Za-z]", text)) >= len(re.findall(r"[а-яёА-ЯЁ]", text))


def mentions(text, ref):
    """[Mention] in the order they stand in the text; `ref` — the day it is written."""
    for rx in STRIP:
        text = rx.sub(" ", text)
    taken, out = [], []

    def free(m):
        return all(m.end() <= a or m.start() >= b for a, b in taken)

    def add(m, first, last, said=()):
        """said — the days of the week the text puts beside `first` and `last`."""
        taken.append((m.start(), m.end()))
        label, wrong = " ".join(m.group(0).split()), None
        for word, day in said:
            if _weekday(word) is not None and day and _weekday(word) != day.weekday():
                wrong = (label, day)
                break
        if last is None or last < first:
            last = first
        spans = [(first, last)] if (last - first).days <= RANGE_MAX else [(first, first), (last, last)]
        out.extend((m.start(), Mention(a, b, label, wrong)) for a, b in spans)

    for m in RX_ISO.finditer(text):
        try:
            a = dt.date.fromisoformat(m["a"])
            b = dt.date.fromisoformat(m["b"]) if m["b"] else a
        except ValueError:
            continue
        add(m, a, b, ((m["wd"], a), (m["wdt"], b)))
    for m in RX_MD.finditer(text):
        month = _month(m["m"])
        if month is None or not free(m):
            continue
        a = _year_for(month, int(m["d"]), ref, m["y"], _weekday(m["wd1"] or m["wd"] or (None if m["d2"] else m["wdt"])))
        if a is None:
            continue
        b = a
        if m["d2"]:
            m2 = MONTHS[m["m2"].lower().rstrip(".")] if m["m2"] else month
            b = _day(a.year + (m2 < month), m2, int(m["d2"]))
        add(m, a, b, ((m["wd1"], a), (m["wd"], b), (m["wdt"], b)) if m["wd1"] else ((m["wd"], a), (m["wdt"], b)))
    for m in RX_DM.finditer(text):
        month = _month(m["m"])
        a = _year_for(month, int(m["d"]), ref, m["y"]) if month and free(m) else None
        if a:
            add(m, a, _day(a.year, month, int(m["d2"])) if m["d2"] else a)
    latin = _latin(text)
    for m in RX_NUM.finditer(text) if latin else ():
        month, day = int(m["m"]), int(m["d"])
        if not free(m) or ((month, day) in FRACTIONS and not (m["y"] or m["d2"] or m["say"])):
            continue
        a = _year_for(month, day, ref, m["y"], _weekday(m["say"]))
        if a:
            m2 = int(m["m2"]) if m["m2"] else month
            add(m, a, _day(a.year + (m2 < month), m2, int(m["d2"])) if m["d2"] else a, ((m["say"], a),))

    # Relative forms: from today, and from an explicit date ahead in the same paragraph.
    explicit = [(pos, x) for pos, x in out if x.first >= ref]
    blocks = [(p.start(), p.end()) for p in re.finditer(r"(?:[^\n]|\n(?!\s*\n))+", text)]

    def relative(m, ok, back):
        box = next(((a, b) for a, b in blocks if a <= m.start() < b), (0, len(text)))
        near = [x for x in explicit if box[0] <= x[0] < box[1]]
        got = _closest(ref, ok, 0, 400)
        if near:
            anchor = min(near, key=lambda x: abs(x[0] - m.start()))[1]
            got = _closest(anchor.first, ok, back, back) or got
        if got:
            add(m, got, got)

    for m in RX_WD_ORD.finditer(text) if latin else ():
        if free(m):
            relative(m, lambda c, d=int(m["d"]), w=_weekday(m["wd"]): c.day == d and c.weekday() == w, 200)
    for m in RX_ORD.finditer(text) if latin else ():
        if free(m):
            relative(m, lambda c, d=int(m["d"]): c.day == d, 40)
    return [x for _, x in sorted(out, key=lambda p: (p[0], p[1].first))]


def days(first, last):
    while first <= last:
        yield first
        first += ONE_DAY


# --- date_ok -----------------------------------------------------------------

ITEM_RE = re.compile(r"^(\d{4}-\d{2}-\d{2})(?:\s*(?:\.\.\.?|…)\s*(\d{4}-\d{2}-\d{2}))?(?!\d)(.*)$", re.S)


def cleared(fm_text):
    """`date_ok` of a frontmatter → ([(first, last)], [problem]). A date with no
    reason, or in another form, is a problem and clears nothing."""
    try:
        found, value = fm.key(fm_text, KEY)
    except fm.FrontmatterError as exc:
        return [], ["`date_ok` cannot be read (%s) — write %s" % (exc, FORM)]
    return read_value(value if found else None)


def read_value(value):
    """The key's value → as `cleared`."""
    if value is None or value is False:
        return [], []
    spans, problems = [], []
    for item in value if isinstance(value, list) else [value]:
        if isinstance(item, dict) and len(item) == 1:
            item = "%s — %s" % next(iter(item.items()))
        m = ITEM_RE.match(item.strip()) if isinstance(item, str) else None
        try:
            first = dt.date.fromisoformat(m.group(1)) if m else None
            last = dt.date.fromisoformat(m.group(2) or m.group(1)) if m else None
        except ValueError:
            first = None
        if first is None or last < first:
            problems.append("`date_ok` item «%s» does not open with a date — write %s, in quotes: a comma splits it"
                            % (" ".join(str(item).split())[:60], FORM))
        elif not re.search(r"\w", m.group(3)):
            problems.append("`date_ok` names %s and not why the date stands, so it clears nothing — write %s"
                            % (m.group(1) if first == last else "%s..%s" % (first, last), FORM))
        else:
            spans.append((first, last))
    return spans, problems


def stands(day, spans):
    return any(a <= day <= b for a, b in spans)
