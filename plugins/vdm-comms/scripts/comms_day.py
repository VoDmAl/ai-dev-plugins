# -*- coding: utf-8 -*-
"""What falls on a day a meeting or a draft names — said at the write that names it.

Two cases of one day (2026-11-24): a trip offered by letter for the weekend of
Mother's Day, and a working meeting put on Thanksgiving. Both facts were on
disk; there was no moment at which a date met them. This is the moment
(crystals `date-check`, `date-check-at-write`): the PostToolUse hook of the
linter hands over the file and what it was before, and each NEW date is asked
about once.

The facts are the access layer's: `<its command> day A..B --json`, from the
project's root. The command is found by the role access-layer
(`comms_people.access_layer`), as for the proof of a send. Read of the answer:

  * `holidays` — those of `kind` public and observance. A holiday with no kind is
    a religious or cultural date and takes nobody's day; observance is needed,
    since Mother's Day is one. `comms.holiday-countries` narrows the countries;
  * `owner_away` — the owner's absence and the hours of part of a day;
  * `people_away` — absences of the project's people, `away:` of their profiles.

The events of the owner's calendars are in the answer too and are not read:
which of them concern a project is its own to say, and nobody has asked it yet.

NOT CHECKED IS SAID, for what is read here and for nothing else. `complete:
false` is about every calendar of the owner, and on the first live answer it was
false for a work feed dead for a year: said at every date, it would have been
read by nobody within a day. So `gaps` looks at the sources of these three
facts alone. What it cannot see: a calendar that was not read at all is named in
`errors` by its key, with no title, so a holiday calendar cannot be told from a
personal one there.

The write is never held: the answer has COMMS_DAY_TIMEOUT seconds, 10 by
default, and past them the date is "not checked".

A DATE STANDS by `date_ok` with a reason (`comms_dates.cleared`): in the letter
or the meeting itself — for that file; in any other file of the project outside
`comms/` — the event's track, the meeting on that day — for every letter of the
project. In the HQ this came from, 44 letters named one New Year's Day, and 77
letters carried the same reason pasted by hand."""
from __future__ import annotations

import datetime as dt
import json
import os
import re
import signal
import subprocess
import time

import comms_cancelled as cancelledmod
import comms_config as cfgmod
import comms_dates as datesmod
import comms_frontmatter as fm
import comms_meeting as meetingmod
import comms_people as people
import comms_unwrap as unwrapmod

TIMEOUT = 10        # seconds for the whole question; the hook itself has 30
RANGE_MAX = 92      # days in one question — the access layer's own limit
KINDS = {"public": "public holiday", "observance": "observance"}
# A calendar whose holidays carry a kind: its title names the country.
HOLIDAY_CALENDAR = re.compile(r"(?i)^\s*holidays\s+in\s+(.+?)\s*$")
SHOWN = 6           # lines of dates; a letter that names a year's calendar is one line longer


class NotChecked(Exception):
    """The question got no answer; the message says why."""


# --- asking ------------------------------------------------------------------

def groups(dates):
    """The dates in as few questions as the limit allows → [(first, last)]."""
    out = []
    for d in sorted(dates):
        if out and (d - out[-1][0]).days < RANGE_MAX:
            out[-1] = (out[-1][0], d)
        else:
            out.append((d, d))
    return out


def _seconds():
    try:
        return max(1, int(os.environ.get("COMMS_DAY_TIMEOUT") or TIMEOUT))
    except ValueError:
        return TIMEOUT


def _said(text):
    """The last line of what a failed call printed — a crash says why there."""
    lines = [ln.strip() for ln in (text or "").splitlines() if ln.strip()]
    return lines[-1][:240] if lines else ""


def ask(project_root, dates):
    """→ [(first, last, answer or NotChecked)], a pair of dates per question. The
    questions run side by side and share one limit; one that passed it is killed
    with what it started. Raises NotChecked when there is nobody to ask."""
    try:
        binary = people.access_layer()
    except people.Unresolved as exc:
        raise NotChecked("no access layer on this machine to ask (%s)" % exc
                         if isinstance(exc, people.NoAccessLayer) else str(exc))
    runs, limit = [], _seconds()
    until = time.monotonic() + limit
    for first, last in groups(dates):
        span = str(first) if first == last else "%s..%s" % (first, last)
        try:
            run = subprocess.Popen([binary, "day", span, "--json"], cwd=project_root, stdin=subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
        except (OSError, subprocess.SubprocessError) as exc:
            run = NotChecked("the access layer's `day` did not run: %s" % exc)
        runs.append((first, last, run))
    return [(first, last, run if isinstance(run, NotChecked) else _answer(run, until, limit))
            for first, last, run in runs]


def _answer(run, until, limit):
    try:
        out, err = run.communicate(timeout=max(0.1, until - time.monotonic()))
    except subprocess.TimeoutExpired:
        try:
            os.killpg(run.pid, signal.SIGKILL)
        except OSError:
            run.kill()
        run.communicate()
        return NotChecked("the access layer gave no answer in %d s" % limit)
    out, err = (raw.decode("utf-8", "replace") for raw in (out, err))
    if run.returncode != 0:
        # Exit 1 past the calendars' end, 2 for a project it does not know: words, not JSON.
        return NotChecked(_said(out) or _said(err) or "`day` ended with exit %d and no words" % run.returncode)
    try:
        answer = json.loads(out)
    except ValueError:
        answer = None
    if not isinstance(answer, dict) or not isinstance(answer.get("holidays"), list):
        return NotChecked("the answer of `day` could not be read")
    return answer


# --- reading the answer ------------------------------------------------------

def countries_of(cfg):
    """`comms.holiday-countries` → (folded names or None for all, problem)."""
    raw = cfg.get("holiday-countries")
    if raw in (None, []):
        return None, None
    if not isinstance(raw, list) or not all(isinstance(c, str) and c.strip() for c in raw):
        return None, ("comms.holiday-countries is a list of countries as the check names them, e.g. "
                      "[\"United States\", \"Russia\"] — not read, every country is named")
    return {c.strip().lower() for c in raw}, None


def _covers(item, day):
    first = item.get("date") or item.get("from") or item.get("on") or item.get("day")
    last = item.get("last") or item.get("to") or first
    return bool(first) and str(first) <= day.isoformat() <= str(last)


def _titles(answer, day, countries):
    """«Victory Day (Belarus, Russia, public holiday)»: the holidays of the day, a
    title once — two calendars of one country carry the same one, in two spellings
    of the apostrophe — public first."""
    found = {}
    for h in answer["holidays"]:
        kind, country = h.get("kind"), h.get("country") or "country not named"
        if kind not in KINDS or h.get("canceled") or not _covers(h, day):
            continue
        if countries is not None and country.lower() not in countries:
            continue
        title = " ".join(str(h.get("title") or "").split())
        key = (list(KINDS).index(kind), re.sub(r"[\W_]+", " ", title.replace("’", "").replace("'", "")).lower())
        found.setdefault(key, (title, []))[1].append(country)
    return ["%s (%s, %s)" % (title, ", ".join(sorted(set(where))), list(KINDS.values())[rank])
            for (rank, _), (title, where) in sorted(found.items(), key=lambda kv: kv[0][0])]


def _span(first, last):
    return str(first) if str(first) == str(last) else "%s…%s" % (first, last)


def _away(answer, day):
    out = []
    owner = answer.get("owner_away") or {}
    for s in owner.get("spans") or []:
        if _covers(s, day):
            out.append("the owner is away %s%s" % (_span(s["from"], s["to"]), " (%s)" % s["what"] if s.get("what") else ""))
    out += ["the owner's hours that day: %s" % h.get("what") for h in owner.get("hours") or [] if _covers(h, day)]
    for e in (answer.get("people_away") or {}).get("entries") or []:
        if _covers(e, day):
            first = e.get("from") or e.get("on")
            out.append("%s is away %s%s" % (e.get("who"), _span(first, e.get("to") or first),
                                            " (%s)" % e["kind"] if e.get("kind") else ""))
    return out


def on(answer, day, countries):
    """What falls on the day, the absences first; [] when nothing does."""
    return _away(answer, day) + _titles(answer, day, countries)


def short_calendars(answer):
    """The holiday calendars that are not whole → [(title, country, the day it is known
    up to, or None for one that does not refresh)]."""
    cal = (answer.get("sources") or {}).get("calendar") or {}
    found = [(c, str(c.get("until"))) for c in cal.get("not_filled") or []]
    found += [(c, None) for c in (cal.get("subscriptions") or []) + (cal.get("failing") or [])
              if c.get("error") or c.get("code") or "refreshed" in c and not c["refreshed"]]
    named = [(c, HOLIDAY_CALENDAR.match(str(c.get("title") or "")), until) for c, until in found]
    return [(c["title"], m.group(1), until) for c, m, until in named if m]


def gaps(answer, dates, countries):
    """Why the facts read here are not known for these dates → [reason]."""
    out = []
    cal = (answer.get("sources") or {}).get("calendar")
    if not cal:
        errors = "; ".join(str(e) for e in answer.get("errors") or [])[:240]
        out.append("holidays not checked: the access layer gave no calendars%s" % (" — " + errors if errors else ""))
    else:
        end = str((cal.get("window") or {}).get("to") or "")[:10]     # the first day that is not in it
        late = [d for d in dates if end and d.isoformat() >= end]
        if late:
            out.append("holidays not checked for %s: the calendars end at %s"
                       % (", ".join(map(str, late[:4])), dt.date.fromisoformat(end) - datesmod.ONE_DAY))

        for title, country, until in short_calendars(answer):
            if countries is not None and country.lower() not in countries:
                continue
            if until is None:
                out.append("not checked in full: %s does not refresh, what changed in it is not seen" % title)
            elif any(d.isoformat() > until for d in dates):
                out.append("not checked past it: %s is known up to %s" % (title, until))
    owner = answer.get("owner_away") or {}
    for key, what in (("error", "the owner's absence"), ("hours_error", "the owner's hours")):
        if owner.get(key) and not (key == "hours_error" and owner.get("error")):
            out.append("%s not checked: %s" % (what, str(owner[key])[:200]))
    problems = (answer.get("people_away") or {}).get("problems") or []
    if problems:
        out.append("people's absences not checked in full: %s%s"
                   % (str(problems[0])[:200], " (+%d more)" % (len(problems) - 1) if len(problems) > 1 else ""))
    return out


def own_absences(project_root, cfg, dates):
    """The absences of the project's own profiles, for when nobody else read them:
    they lie in this repository → {date: [words]}."""
    out, pdir = {}, os.path.join(project_root, str(cfg.get("people-dir") or "people").strip("/"))
    for path in people._profiles(pdir) if os.path.isdir(pdir) else ():
        try:
            with open(path, encoding="utf-8") as fh:
                fm_text, _ = fm.split_frontmatter(fh.read())
        except (OSError, UnicodeDecodeError, fm.FrontmatterError):
            continue
        if not re.search(r"(?m)^away:", fm_text):
            continue
        for e in people.absences(fm_text)["entries"]:
            for d in dates:
                if e["from"] <= d.isoformat() <= e["to"]:
                    out.setdefault(d, []).append("%s is away %s%s" % (
                        os.path.basename(path)[:-3], _span(e["from"], e["to"]), " (%s)" % e["kind"] if e["kind"] else ""))
    return out


# --- which dates of a file are new, and which stand ----------------------------

def before(payload, after):
    """The file as it stood before this write; "" for a new one and when it cannot
    be told — then every date in it counts as new: a word twice is better than none.
    The harness hands the text back (`tool_response.originalFile`, seen on Claude
    Code 2.1.358); where it does not, an edit is undone."""
    response = payload.get("tool_response")
    response = response if isinstance(response, dict) else {}
    if isinstance(response.get("originalFile"), str):
        return response["originalFile"]
    asked = payload.get("tool_input") or {}
    edits = asked.get("edits") if isinstance(asked.get("edits"), list) else [asked]
    text = after
    for e in reversed(edits):
        old, new = (e.get("old_string"), e.get("new_string")) if isinstance(e, dict) else (None, None)
        if not isinstance(old, str) or not isinstance(new, str) or not new or new not in text:
            return ""
        text = text.replace(new, old, -1 if e.get("replace_all") else 1)
    return text


def _split(text):
    try:
        return fm.split_frontmatter(text)
    except fm.FrontmatterError:
        return "", text


def _letter(text, today):
    """→ ({date: the words that named it}, {words with a wrong day of the week})."""
    lines = text.split("\n")
    first, last = unwrapmod.outgoing(lines)
    found, wrong = {}, {}
    for m in datesmod.mentions("\n".join(lines[first:last]), today):
        for d in datesmod.days(m.first, m.last):
            if d >= today:
                found.setdefault(d, m.label)
        if m.wrong and m.wrong[1] >= today:
            wrong[m.wrong[0]] = m.wrong[1]
    return found, wrong


def _meeting_date(text):
    value = fm.scalar_keys(_split(text)[0]).get("date") if text else None
    try:
        return dt.date.fromisoformat(str(value))
    except ValueError:
        return None


def _new_in_meeting(path, text, was, today):
    """{date: ""} when this write puts the meeting on a day: a first file, or a
    `date:` that changed; a day a sibling file already stands on was said there."""
    mdir, leaf = os.path.split(os.path.abspath(path))
    if not meetingmod.ROLE_RE.match(leaf):
        return {}
    day = _meeting_date(text)
    if day is None or day < today or (was and _meeting_date(was) == day) or cancelledmod.cancellation(mdir, today):
        return {}
    for other in meetingmod.role_files(mdir):
        if other != leaf and str(meetingmod.role_key(mdir, other, "date")) == day.isoformat():
            return {}
    return {day: ""}


def _spans_of(path):
    try:
        with open(path, encoding="utf-8") as fh:
            return datesmod.cleared(_split(fh.read())[0])[0]
    except (OSError, UnicodeDecodeError):
        return []


def event_spans(project_root):
    """`date_ok` of every file of the project outside `comms/`: there it is a word
    about the event, not about one letter. Asked only when there is something to
    say. A project outside git answers with none."""
    try:
        run = subprocess.run(["git", "-C", project_root, "grep", "--untracked", "-l", "-z", "-E", "^date_ok:", "--",
                              "*.md", ":(exclude,glob)**/comms/**"], capture_output=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return []
    names = [n for n in run.stdout.decode("utf-8", "replace").split("\0") if n]
    return [span for n in names[:200] for span in _spans_of(os.path.join(project_root, n))]


def new_dates(path, kind, text, was, cfg):
    """→ ({date: label}, {label: date with another day of the week})."""
    today = cfgmod.today()
    if kind == "meeting":
        mdir = os.path.dirname(os.path.abspath(path))
        spans = datesmod.cleared(_split(text)[0])[0]
        spans += [s for leaf in meetingmod.role_files(mdir) for s in _spans_of(os.path.join(mdir, leaf))]
        found, wrong = _new_in_meeting(path, text, was, today), {}
    else:
        spans = datesmod.cleared(_split(text)[0])[0]
        (found, wrong), (old, old_wrong) = _letter(text, today), _letter(was, today) if was else ({}, {})
        found = {d: label for d, label in found.items() if d not in old}
        wrong = {label: d for label, d in wrong.items() if label not in old_wrong}
    return {d: label for d, label in found.items() if not datesmod.stands(d, spans)}, wrong


# --- the words ---------------------------------------------------------------

HOW = ("Does the date stand? Move it, or write why it does in the frontmatter: `date_ok: [%s]` — in "
       "this file for this file, in the event's own file (its track, its meeting) for every letter that names it. "
       "Whether a person can come is a question to them or to the owner, not a conclusion from here.")
NARROW = " Only some countries concern this project — name them once in `comms.holiday-countries`."
SWITCH = "a project that has nobody to ask switches this off: `comms.date-check: false`"


def _items(hits):
    """The dates to write into `date_ok`, days in a row as one range: a hint that named
    the first alone would clear a third of «January 1–3»."""
    runs = []
    for d in sorted(hits):
        if runs and d - runs[-1][1] == datesmod.ONE_DAY:
            runs[-1][1] = d
        else:
            runs.append([d, d])
    return ", ".join('"%s — <why>"' % (a if a == b else "%s..%s" % (a, b)) for a, b in runs[:SHOWN])


def _named(day):
    return "%s (%s)" % (day, datesmod.DAY_NAMES[day.weekday()][:3])


def _lines(hits, labels):
    """One line a date; days in a row with the same words are one line."""
    runs = []
    for d in sorted(hits):
        if runs and runs[-1][2] == hits[d] and d - runs[-1][1] == datesmod.ONE_DAY:
            runs[-1][1] = d
        else:
            runs.append([d, d, hits[d], labels.get(d)])
    out = []
    for first, last, words, label in runs[:SHOWN]:
        when = _named(first) if first == last else "%s…%s" % (first, last)
        out.append("%s%s: %s" % ("«%s» — " % label if label and label != str(first) else "", when, "; ".join(words)))
    if len(runs) > SHOWN:
        out.append("…and %d more: %s" % (len(runs) - SHOWN, ", ".join(_span(r[0], r[1]) for r in runs[SHOWN:][:12])))
    return out


def findings(path, kind, text, was, cfg, project_root):
    """What the write of this file has to hear about the days it names → [line].
    `kind` — "meeting" or "letter"; `was` — the file before, "" for a new one."""
    if cfg.get("date-check") is False:
        return []
    labels, wrong = new_dates(path, kind, text, was, cfg)
    out = ["«%s»: %s is a %s" % (label, d, datesmod.DAY_NAMES[d.weekday()]) for label, d in wrong.items()]
    if not labels:
        return out
    countries, problem = countries_of(cfg)
    if problem:
        out.append(problem)
    if countries:
        import comms_workdays  # noqa: E402 — it imports this module
        out += comms_workdays.unknown(cfg["holiday-countries"])
    hits, reasons = {}, []
    try:
        answers = ask(project_root, labels)
    except NotChecked as exc:
        hits, reasons = own_absences(project_root, cfg, labels), ["holidays not checked: %s; %s" % (exc, SWITCH)]
    else:
        for first, last, answer in answers:
            mine = [d for d in sorted(labels) if first <= d <= last]
            if isinstance(answer, NotChecked):
                hits.update(own_absences(project_root, cfg, mine))
                reasons.append("holidays not checked for %s: %s" % (_span(first, last), answer))
                continue
            hits.update({d: words for d in mine for words in [on(answer, d, countries)] if words})
            reasons += gaps(answer, mine, countries)
    if (hits or reasons) and kind == "letter":
        # The event's own file may already say the date stands: looked for now, when
        # there is a word to spare, and not at every date.
        spans = event_spans(project_root)
        hits = {d: w for d, w in hits.items() if not datesmod.stands(d, spans)}
        if all(datesmod.stands(d, spans) for d in labels):
            reasons = []
    lines = _lines(hits, labels)
    if lines:
        lines[-1] += "\n    " + HOW % _items(hits) + ("" if cfg.get("holiday-countries") else NARROW)
    return out + lines + list(dict.fromkeys(reasons))
