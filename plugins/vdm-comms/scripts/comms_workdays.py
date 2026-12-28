#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""The public holidays that a count of working days leaves out.

The agenda's ladder counts back from a meeting (`comms-pending.py`, LADDER). By
Monday to Friday alone the skeleton for Thursday 14 January 2027 was owed on the
5th, inside the Russian New Year holidays; with them left out it is 25 December
(crystal `agenda-ladder-holidays`).

NOBODY WAITS FOR IT. Session start prints the ladder, and one question to the
access layer took from one to six seconds. So the year ahead is kept in a file
of this machine; a copy older than a week is asked for again in the background
by whoever reads it, and that reader goes on with what there is. Only the
summary a person asked for waits, and only when there is no copy at all.

WHOSE HOLIDAYS — `comms.holiday-countries`. Without the key none are left out: a
Chinese holiday would move a Russian agenda. With several countries a day off in
any of them is off: a reminder too early costs a glance, one too late is what
this repairs. Whatever could not be counted is said (`note`).

The file holds public holidays alone — dates by country, nothing of the owner's
calendars: `$COMMS_HOLIDAYS_FILE`, else `vdm-comms/holidays.json` of
`$XDG_CACHE_HOME` or `~/.cache`. A cache: delete it, and it is asked for again."""
from __future__ import annotations

import datetime as dt
import json
import os
import subprocess
import sys
import time
from collections import namedtuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import comms_config as cfgmod  # noqa: E402
import comms_dates as datesmod  # noqa: E402
import comms_day as daymod  # noqa: E402

FRESH = 7           # days a copy is taken as it is
KEEP = 60           # days it is still counted by while a new one is asked for
YEAR = 364          # the access layer's window is a year from today
RETRY = 3600        # seconds between two background questions, answered or not

# off — the dates left out; countries — as the project wrote them; as_of — the day the
# copy was asked; note — what is not counted and why, None when everything is.
Known = namedtuple("Known", "off countries as_of note")
NONE = Known(frozenset(), [], None, None)


def _file():
    return os.environ.get("COMMS_HOLIDAYS_FILE") or os.path.join(
        os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "vdm-comms", "holidays.json")


def _read():
    try:
        with open(_file(), encoding="utf-8") as fh:
            data = json.load(fh)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def _write(data):
    path = _file()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    draft = "%s.%d" % (path, os.getpid())
    with open(draft, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=0)
    os.replace(draft, path)


def refresh(project_root, today):
    """Ask for the year ahead and keep it. A failure keeps the days there were and
    says why beside them."""
    days = [today + dt.timedelta(days=k) for k in range(0, YEAR + 1)]
    edges = [d for i, d in enumerate(days) if i % daymod.RANGE_MAX in (0, daymod.RANGE_MAX - 1)] + [days[-1]]
    try:
        answers = daymod.ask(project_root, set(edges))
    except daymod.NotChecked as exc:
        answers = [(today, today, exc)]
    if isinstance(answers[0][2], daymod.NotChecked):
        _write(dict(_read(), failed=str(answers[0][2])))
        return
    kept, short, upto = {}, {}, None
    for _, last, answer in answers:
        if isinstance(answer, daymod.NotChecked):
            break               # what is known ends where the first hole is
        upto = last
        for h in answer["holidays"]:
            if h.get("kind") == "public" and h.get("country") and not h.get("canceled"):
                try:
                    span = datesmod.days(dt.date.fromisoformat(h["date"]), dt.date.fromisoformat(h.get("last") or h["date"]))
                    kept.setdefault(h["country"], set()).update(d.isoformat() for d in span)
                except (KeyError, ValueError):
                    continue
        for title, country, until in daymod.short_calendars(answer):
            short[country] = [title, until]
    _write({"asked": today.isoformat(), "to": upto.isoformat(), "short": short,
            "days": {c: sorted(ds) for c, ds in sorted(kept.items())}})


def unknown(named, data=None):
    """The countries of `named` with no holiday in the copy → [words]. A misspelt one
    names no holiday and no failure: «Rusia» would be silent for good. Without a copy
    there is nothing to tell it by."""
    there = (_read() if data is None else data).get("days") or {}
    folded = {c.lower() for c in there}
    return ["no public holiday of «%s» in the year ahead — the countries known are %s" % (c, ", ".join(sorted(there)))
            for c in named if there and c.strip().lower() not in folded]


def _in_background(project_root):
    """Start `refresh` and do not wait for it — once an hour at most, so that a
    machine with nobody to ask does not ask at every session start. It ends by
    itself: the question has its own limit."""
    stamp = _file() + ".asked"
    try:
        if time.time() - os.path.getmtime(stamp) < RETRY:
            return
    except OSError:
        pass
    try:
        os.makedirs(os.path.dirname(stamp), exist_ok=True)
        with open(stamp, "w", encoding="utf-8"):
            pass
        subprocess.Popen([sys.executable, os.path.abspath(__file__), "--refresh", project_root], cwd=project_root,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
    except (OSError, subprocess.SubprocessError):
        pass


def _age(data, today):
    """Days since the copy was asked; None for one that cannot be counted by."""
    try:
        age = (today - dt.date.fromisoformat(data["asked"])).days
    except (KeyError, TypeError, ValueError):
        return None
    return age if 0 <= age <= KEEP else None


def known(project_root, cfg, today, wait=False):
    """→ Known. `wait` — the reader asked for the summary and can wait once."""
    folded, problem = daymod.countries_of(cfg)
    if folded is None:
        return NONE._replace(note=problem or "no country is named in `comms.holiday-countries`")
    named = [c.strip() for c in cfg["holiday-countries"]]
    asks = cfg.get("date-check") is not False
    data = _read()
    age = _age(data, today)
    if asks and age is None and wait:
        refresh(project_root, today)
        data = _read()
        age = _age(data, today)
    elif asks and (age is None or age >= FRESH):
        _in_background(project_root)
    if age is None:
        return Known(frozenset(), named, None, "off by `comms.date-check: false`" if not asks
                     else data.get("failed") or "not asked yet — asked now, the next count has them")
    by_country = {c.lower(): (c, ds) for c, ds in (data.get("days") or {}).items()}
    off = {dt.date.fromisoformat(d) for c in folded for d in by_country.get(c, ("", []))[1]}
    notes = unknown(named, data)
    # A calendar is "known up to" its last holiday, so a whole one ends some months
    # short of the year: it is a gap only where the count of a ladder reaches.
    near = (today + dt.timedelta(days=KEEP)).isoformat()
    notes += ["%s is known up to %s" % (title, end) if end else "%s does not refresh" % title
              for c, (title, end) in sorted((data.get("short") or {}).items())
              if c.lower() in folded and (end is None or end < near)]
    return Known(frozenset(off), named, data["asked"], "; ".join(notes) or None)


def until(today, day, off=frozenset()):
    """Working days after today up to and including `day` — the eve of a meeting is
    1, its own day 0: Monday to Friday without the days of `off`."""
    n = 0
    for d in datesmod.days(today + datesmod.ONE_DAY, day):
        n += d.weekday() < 5 and d not in off
    return n


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--refresh":
        refresh(sys.argv[2], cfgmod.today())
