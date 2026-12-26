# -*- coding: utf-8 -*-
"""comms_closing — which open items one write closed, and what each left behind.

An item is closed once, and the moment passes: the line leaves the summary, and
whatever it still owed is seen by nobody. Two things are asked at that moment
(crystals `pending-hand-over-on-close`, `filed-ticket-open-line`):

  * the line named who else needs the answer — `→ отдать: <who> — <why>`, in
    English `→ hand to:` — and nothing on it says they got it: a reminder;
  * the line was the last open one with the key of a filed ticket, and the
    ticket's file does not say it was accepted: a violation.

A third is asked of the ticket's file itself: it was filed since HEAD, and no
open line holds its key.

One reading of a write serves all of them: `changed_lines` (what this write took
away and what it put there) and `closed_items` (which of the open lines among
them are open no longer). No state is kept. Before a Write or an Edit is what the
harness hands over with it; before a shell command it is HEAD, and only files
that changed while the command ran are looked at — so there the reminder comes
back with the next command that writes the file, until the line says the answer
was given or the closing is committed.
"""
from __future__ import annotations

import collections
import os
import re
import subprocess
import time

import comms_frontmatter as fmmod

# A checkbox's state is the one character between its brackets. Obsidian Tasks
# writes `x` for done, `-` for cancelled and `/` for in progress, and a vault
# may add its own; only `x`, `X` and `-` close an item, and every other state
# is open — an extra line in the summary costs less than a lost one. A line
# `- [-] … [due:: …]` used to be read as open and would have turned into a false
# overdue (vault agent, 2026-10-24). Past the space, the next character must be
# whitespace or the end, as Tasks requires: `- [a](url)` is a link, not a state.
ITEM_OPEN_RE = re.compile(r"^- \[(?: \]|[^\]xX-]\](?=\s|$))\s*(.*)$")
ITEM_DONE_RE = re.compile(r"^- \[[xX-]\]")
FENCE_RE = re.compile(r"^(```|~~~)")

# The phrase, up to where the line goes on about something else: the date, an
# update (`↪`), a field, the crystal's `— when:`, a block id. Not in backquotes:
# there the form is being talked about.
HAND_RE = re.compile(r"(?<!`)→\s*\**(?:отдать|hand to)\b\**:?\s*(.*?)"
                     r"(?=\s*(?:⏰|↪|→\s*\**(?:отдать|hand to)\b|\[[a-z]+::|[—–-]\s+when:|\s\^[A-Za-z0-9-]+\s*$|$))",
                     re.I)
# What the writer says of it: «отдано `product` письмом …», "handed over".
GIVEN_RE = re.compile(r"(?<!не )(?<!not )\b(?:отдан[оаы]?|передан[оаы]?|handed (?:over|to))\b", re.I)
LETTER_LINK_RE = re.compile(r"\[\[([^\]|#]*comms/[^\]|#]*-out)(?:\.md)?[^\]]*\]\]"
                            r"|\]\(([^)]*comms/[^)]*-out\.md)\)")
WORD_RE = re.compile(r"\w{3,}")
KEY_RE = re.compile(r"(?<![^\W_])[A-Z][A-Z\d]*-\d+(?![^\W_])")
DATE_RE = re.compile(r"\d{4}-\d{2}-\d{2}\b")
PRUNE_DIRS = {"node_modules", "vendor", "dist", "build", "target", "__pycache__"}
COMMS_MD = ":(glob)**/comms/*.md"

SAME_ITEM = 0.5     # this share of the shorter line's words: the same item, rewritten
PHRASE_CHARS = 300
READ_LIMIT = 65536
SLACK = 5           # seconds the hook itself may take to start
FRESH = 300         # how far back to look when the command's length is not known


def is_open(line):
    m = ITEM_OPEN_RE.match(line)
    return bool(m) and "~~" not in m.group(1)[:8]


def unfenced(lines):
    """The lines outside code blocks: a documented example is no obligation."""
    out, fence = [], None
    for line in lines:
        m = FENCE_RE.match(line.lstrip())
        if m:
            fence = None if fence == m.group(1) else (fence or m.group(1))
        elif fence is None:
            out.append(line.rstrip())
    return out


def read_lines(path):
    try:
        with open(path, encoding="utf-8") as fh:
            return fh.read().splitlines()
    except (OSError, UnicodeDecodeError):
        return []


def head_text(root, path):
    """The file as committed, or None: no repository, no HEAD, or not in it."""
    rel = os.path.relpath(os.path.realpath(path), os.path.realpath(root))
    try:
        proc = subprocess.run(["git", "-C", root, "show", "HEAD:./" + rel],
                              capture_output=True, timeout=20)
    except (OSError, subprocess.SubprocessError):
        return None
    return proc.stdout.decode("utf-8", "replace") if proc.returncode == 0 else None


# --------------------------------------------------------------------------- #
# one write: what it took away, what it put there
# --------------------------------------------------------------------------- #

def _minus(a, b):
    left = collections.Counter(b)
    out = []
    for line in a:
        if left[line] > 0:
            left[line] -= 1
        else:
            out.append(line)
    return out


def changed_lines(payload, root, path):
    """→ (removed, added) lines of the write in `payload`; against HEAD for a
    shell command, and wherever the harness does not say what was there."""
    now = [line.rstrip() for line in read_lines(path)]
    done = payload.get("tool_response")
    done = done if isinstance(done, dict) else {}
    asked = payload.get("tool_input")
    asked = asked if isinstance(asked, dict) else {}
    if payload.get("tool_name") != "Bash":
        # The hunks, not `originalFile`: that is null on most edits of a large
        # file (440 of 551 on one project's transcripts, 2026-12-26).
        hunks = done.get("structuredPatch")
        if isinstance(hunks, list) and hunks:
            lines = [x for h in hunks if isinstance(h, dict) for x in h.get("lines") or []
                     if isinstance(x, str)]
            removed = [x[1:].rstrip() for x in lines if x.startswith("-")]
            added = [x[1:].rstrip() for x in lines if x.startswith("+")]
            return _minus(removed, added), _minus(added, removed)
        if done.get("type") == "create":
            return [], now
        old, new = asked.get("old_string"), asked.get("new_string")
        text = "\n".join(now)
        if isinstance(old, str) and isinstance(new, str) and new and new in text:
            was = text.replace(new, old, 1).splitlines()
            return _minus(was, now), _minus(now, was)
    committed = head_text(root, path)
    if committed is None:
        return [], now
    was = [line.rstrip() for line in committed.splitlines()]
    return _minus(was, now), _minus(now, was)


def _words(line):
    return collections.Counter(w.lower() for w in WORD_RE.findall(line))


def _likeness(a, b):
    x, y = _words(a), _words(b)
    shorter = min(sum(x.values()), sum(y.values()))
    return sum((x & y).values()) / shorter if shorter >= 3 else 0.0


BLOCK_ID_RE = re.compile(r"\s\^([A-Za-z0-9-]+)\s*$")


def closed_items(removed, added):
    """→ [(open line, what it became or None)] — the open lines this write left
    open no longer: closed, struck through, or gone from the file. A line rewritten
    and still open is none of these; one that was moved is in neither list."""
    boxes = [a for a in added if ITEM_OPEN_RE.match(a) or ITEM_DONE_RE.match(a)]
    out = []
    for line in removed:
        if not is_open(line):
            continue
        bid = BLOCK_ID_RE.search(line)
        same = [b for b in boxes if bid and (BLOCK_ID_RE.search(b) or [None, None])[1] == bid[1]]
        if not same:
            ranked = sorted(((_likeness(line, b), i) for i, b in enumerate(boxes)), reverse=True)
            same = [boxes[ranked[0][1]]] if ranked and ranked[0][0] >= SAME_ITEM else []
        if same and is_open(same[0]):
            continue
        out.append((line, same[0] if same else None))
    return out


# --------------------------------------------------------------------------- #
# → отдать: / → hand to:
# --------------------------------------------------------------------------- #

def phrases(line):
    return [p for p in (m.group(1).strip(" *~") for m in HAND_RE.finditer(line)) if p]


def _given(old, new, path, letter_sent):
    """The closed line says the answer went: a word for it the open line did not
    have, or a link the closing added to a letter that is sent. A letter speaks
    for one recipient, so where the phrase lists several (`;`) only the word
    counts."""
    if len(GIVEN_RE.findall(new)) > len(GIVEN_RE.findall(old)):
        return True
    if any(";" in p for p in phrases(old)):
        return False
    had = {m.group(1) or m.group(2) for m in LETTER_LINK_RE.finditer(old)}
    for m in LETTER_LINK_RE.finditer(new):
        rel = m.group(1) or m.group(2)
        if rel in had:
            continue
        target = os.path.join(os.path.dirname(path), rel if rel.endswith(".md") else rel + ".md")
        if letter_sent(target):
            return True
    return False


def hand_over(closed, now, path, others, letter_sent):
    """→ [(what happened, [phrase…], the line)] for the closed items that named
    who else needs the answer. `others()` gives the lines of the project's other
    files — asked only when a line has gone, since it may have moved there."""
    carried = [p for line in now if is_open(line) for p in phrases(line)]
    out = []
    for old, new in closed:
        owed = [p for p in phrases(old) if p not in carried]
        if not owed:
            continue
        if new is None:
            if old in others():
                continue
            out.append(("removed", owed, old))
        elif not _given(old, new, path, letter_sent):
            out.append(("cancelled" if new.startswith("- [-]") else "closed", owed, old))
    return out


# --------------------------------------------------------------------------- #
# filed tickets
# --------------------------------------------------------------------------- #

def _keys_of(text):
    try:
        return fmmod.scalar_keys(fmmod.split_frontmatter(text[:READ_LIMIT])[0])
    except fmmod.FrontmatterError:
        return {}


def filed_keys(keys):
    """A filed ticket names itself: `filed:` holds its key. A date there, or
    nothing, is not a ticket this check can look for."""
    return KEY_RE.findall(str(keys.get("filed") or ""))


def settled(keys):
    """`accepted: <date>` — the work was accepted; `no-open-line: <reason>` — no
    line is owed (someone else delivers it, it was withdrawn)."""
    return bool(DATE_RE.match(str(keys.get("accepted") or "").strip())
                or str(keys.get("no-open-line") or "").strip())


def holds(line, key):
    """The key whole: ABC-12 is not in ABC-123."""
    return bool(re.search(r"(?<![^\W_])" + re.escape(key) + r"(?![^\W_])", line))


def in_comms(path):
    return path.endswith(".md") and os.path.basename(os.path.dirname(path)) == "comms"


def newly_filed(root, path):
    """The ticket keys this file has and its committed version has not."""
    keys = _keys_of("\n".join(read_lines(path)))
    found = filed_keys(keys)
    if not found or settled(keys):
        return []
    before = head_text(root, path)
    had = filed_keys(_keys_of(before)) if before is not None else []
    return found if not had else []


def ticket_files(root, wanted):
    """→ {key: [file…]} for the `wanted` keys: every filed, unsettled ticket."""
    out = {}
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if not d.startswith(".") and d not in PRUNE_DIRS]
        if os.path.basename(dirpath) != "comms":
            continue
        for name in filenames:
            if not name.endswith(".md"):
                continue
            path = os.path.join(dirpath, name)
            try:
                with open(path, encoding="utf-8") as fh:
                    text = fh.read(READ_LIMIT)
            except (OSError, UnicodeDecodeError):
                continue
            if "filed:" not in text or not any(k in text for k in wanted):
                continue
            keys = _keys_of(text)
            if settled(keys):
                continue
            for key in set(filed_keys(keys)) & set(wanted):
                out.setdefault(key, []).append(os.path.relpath(path, root))
    return out


# --------------------------------------------------------------------------- #
# the shell: which files changed while the command ran
# --------------------------------------------------------------------------- #

def touched(payload, paths):
    took = payload.get("duration_ms")
    known = isinstance(took, (int, float)) and not isinstance(took, bool)
    since = time.time() - (took / 1000.0 + SLACK if known else FRESH)
    out = []
    for path in paths:
        try:
            # ctime, not mtime: `mv` and `cp -p` carry an old mtime along.
            if os.stat(path).st_ctime >= since:
                out.append(path)
        except OSError:
            continue
    return out


def changed_tickets(root):
    """Files in a `comms/` directory that differ from HEAD or are not in it.
    Plumbing: `git diff` would refresh the index."""
    found = []
    for args in (["diff-index", "--name-only", "-z", "--no-renames", "--relative",
                  "--diff-filter=AM", "HEAD", "--", COMMS_MD],
                 ["ls-files", "-z", "--others", "--exclude-standard", "--", COMMS_MD]):
        try:
            proc = subprocess.run(["git", "-C", root] + args, capture_output=True, timeout=20)
        except (OSError, subprocess.SubprocessError):
            continue
        if proc.returncode == 0:
            found += [os.path.join(root, p) for p in
                      proc.stdout.decode("utf-8", "surrogateescape").split("\0") if p]
    return found


# --------------------------------------------------------------------------- #
# the verdict
# --------------------------------------------------------------------------- #

NO_LINE = ("✖ %s — %s is filed, and no open item in the pending files holds its key. Add one now for the "
           "delivery itself, `- [ ] … %s …` with who and a date, and keep it open until the work is accepted. "
           "No line is owed — `no-open-line: <reason>` in this file's frontmatter.")
LAST_LINE = ("✖ %s — the last open item with %s is %s, and %s does not say the work was accepted. "
             "Accepted — `accepted: <YYYY-MM-DD>` in that file's frontmatter. Only your step is done — keep a "
             "line open for the delivery. No line is owed — `no-open-line: <reason>` there.")


def check(payload, root, scoped, letter_sent):
    """→ (violations, reminders), lists of printed lines."""
    bash = payload.get("tool_name") == "Bash"
    if bash:
        homes = touched(payload, scoped)
        tickets = touched(payload, changed_tickets(root))
    else:
        asked = payload.get("tool_input")
        path = os.path.abspath(str((asked if isinstance(asked, dict) else {}).get("file_path") or ""))
        homes = [p for p in scoped if p == path]
        tickets = [path] if in_comms(path) else []

    cache = {}

    def every():
        for p in scoped:
            if p not in cache:
                cache[p] = unfenced(read_lines(p))
        return cache

    def is_held(key):
        return any(is_open(line) and holds(line, key) for lines in every().values() for line in lines)

    violations, reminders = [], []
    for path in tickets:
        keys = newly_filed(root, path)
        if keys and not any(is_held(k) for k in keys):
            violations.append(NO_LINE % (os.path.relpath(path, root), ", ".join(keys), keys[0]))

    ended = {}
    for path in homes:
        rel = os.path.relpath(path, root)
        removed, added = changed_lines(payload, root, path)
        if not any(is_open(line) for line in removed):
            continue
        now = unfenced(read_lines(path))
        closed = closed_items(removed, added)

        def others(here=path):
            return {line for p, lines in every().items() if p != here for line in lines}

        for what, owed, line in hand_over(closed, now, path, others, letter_sent):
            reminders.append("  %s — %s: %s" % (rel, what, short(HAND_RE.split(line)[0])))
            reminders += ["    → %s" % short(p, PHRASE_CHARS) for p in owed]
        for line, new in closed:
            for key in KEY_RE.findall(line):
                ended.setdefault(key, (rel, "closed" if new else "gone from the file"))

    ended = {k: v for k, v in ended.items() if not is_held(k)}
    if ended:
        for key, files in sorted(ticket_files(root, ended).items()):
            rel, how = ended[key]
            violations.append(LAST_LINE % (rel, key, how, ", ".join(sorted(files))))
    return violations, reminders


def short(text, limit=140):
    text = re.sub(r"\[\[[^\]|]*\|([^\]]*)\]\]", r"\1", text)
    text = re.sub(r"\s+", " ", ITEM_OPEN_RE.sub(r"\1", text).replace("**", "")).strip()
    return text if len(text) <= limit else text[:limit].rstrip() + "…"
