#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""comms-lint — contract validator for a meetings tree.

The contract is a FLOOR, not a ceiling: what the linter checks is the part
three independent repositories turned out to share, measured on their live
trees rather than on their documentation. Extra frontmatter keys, extra
sections and extra file classes are never violations — a project layers its own
conventions on top, and this linter stays silent about them.

What is configurable lives in `.claude/vdm-plugins.json` → `comms`, and it is
only the part that genuinely differs between those repositories:

    meetings-dir    where meetings live                 (default "meetings")
    track-roots     allowed first path segment of a track (default: any)
    series          declared series slugs                (default: no check)
    topic-sections  also check the body's topic sections (default false)

Everything else is hardcoded here, because it did NOT differ:

  * a meeting lives in <meetings-dir>/<YYYY-MM-DD>-<slug>/
  * roles are file names — index | prep | agenda | pitch[-vN] | questions
  * `type` selects which contract applies: meeting | meeting-series | index |
    readme; an unknown value is a warning, not an error, since a project may
    add classes of its own
  * `date` is required and must parse, and must equal the directory's date
  * `index.md` is required ONLY when the meeting is in the past — before it,
    its absence is the normal state of a planned meeting, and demanding it
    blocks every write into a perfectly healthy directory
  * a meeting that did not take place says so — `cancelled: <YYYY-MM-DD> — <why>`
    in any role file — and then owes no record; a value without a date or a
    reason is an error, and cancels nothing
  * `presence: attend | read` says whether the owner goes; a meeting they only
    read, not yet held, has no agenda and no pitch — `questions.md` instead
  * a track may resolve as `<track>/` OR `<track>.md`, at any depth, with no
    assumption about case
  * `series:` without its file is a warning; the invariant is membership in
    the declared list
  * a series file's `slug:`, when present, names the file — a slug that
    disagrees is a contradiction, and contradictions are what the floor reports
  * the BODY of a series file is never checked
  * a pitch of a meeting not yet held is shown on the screen whole — the
    editor window, properties included: it carries no `tracks:` value and no
    link into the project (an embedded image or diagram, an outside URL and
    an anchor within the pitch are fine). A pitch of a past meeting was
    shown already, and is not fitted to this. One note to the owner may stand
    in it: a folded `[!warning]- Update DD.MM` first under the heading
  * a directory without <meetings-dir> exits silently

Above the floor sit a project's OWN conventions, which the plugin enforces
only when the project names them — `comms.meeting-rules`:

    forbidden-keys    [keys]   frontmatter keys a meeting file must not carry
    people-profiles   true     every people / absent / topics[].owner has a profile;
                               a series file's counterparts too (warning)
    topic-owner       [roles]  every topic in these role files names an owner
    tail-owner        true     a topic with no track names an owner
    max-must          N        an agenda carries at most N `must: true` topics
    topic-track-line  "> …"    the first line under each topic heading starts so,
                               and carries a link or the word "tail" / "хвост"
    series-slug       true     a series file carries `slug:` at all
    covered-bool      true     a record's `covered:` is true or false (warning)
    unique-topics     true     topic names do not repeat (warning)
    required-keys     [keys]   keys that must be present (null and [] allowed);
                               never asked of a pitch, whose properties are on
                               the screen — the agenda carries them
    speech-markers    [marks]  agenda.md carries none of them: what is said aloud
                               lives in pitch.md
    internal-markers  [marks]  pitch.md carries none of them, and no topic name
                               does: the pitch is read to the counterpart as it
                               stands, a topic's name is the record's heading
    promises          {heading, since, none}
                               a record with a transcript holds the section;
                               each line in it links to its track item (warnings)
    deferrals         {column, limit}
                               the counter of a series queue opens with a number
                               (warning); the pending summary lists topics at the limit
    topic-lines       {lines, since}
                               every topic section of the agenda of a meeting ahead
                               holds each of these lines, with text of its own (a
                               warning while the agenda is a skeleton)
    unclear           {heading, since}
                               a question in the record's section is a checkbox;
                               the pending summary lists the open ones (warnings)
    outside-speaker   true     a record names as the source of words someone who is
                               not in `people:`, with no timecode, date or link in
                               the line (warning; Russian only)

A file carrying `migrated_from` is a record imported as it was: the authoring
rules (topic-owner, max-must, topic-track-line, topic-lines) skip it, and the reference
rules (people-profiles, tail-owner) only warn — it was written before the
convention, and failing it for that is reporting history as a defect.

Exit: 0 clean (warnings do not count), 1 violations found.
"""
from __future__ import annotations

import argparse
import datetime
import json
import os
import re
import shlex
import sys
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import comms_cancelled as cancelledmod  # noqa: E402
import comms_initiative as initiativemod  # noqa: E402
import comms_config as cfgmod  # noqa: E402
import comms_dates as datesmod  # noqa: E402
import comms_frontmatter as fm  # noqa: E402
import comms_unwrap as unwrapmod  # noqa: E402
from comms_closing import BLOCK_ID_RE  # noqa: E402
import comms_letter as lettermod  # noqa: E402
import comms_meeting as meetingmod  # noqa: E402
import comms_markup as markupmod  # noqa: E402
import comms_sides as sidesmod  # noqa: E402
import comms_speaker as speakermod  # noqa: E402

DIR_RE = re.compile(r"^(\d{4}-\d{2}-\d{2})-([^/]+)$")
ROLE_RE = meetingmod.ROLE_RE
DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
TOPIC_HEAD_RE = re.compile(r"^##\s+((?:Тема|Topic)\s+\d+\.\s*.+?)\s*$")
TAIL_WORDS = ("хвост", "tail")

# Outgoing letters: `<track>/comms/<date>-<slug>-out.md`.
LETTER_RE = re.compile(r"(^|/)comms/[^/]+-out\.md$")

# The form of an outgoing DRAFT, per channel (`comms.letter-form`).
FORM_ELEMENTS = ("channel", "subject", "separator", "goal", "known", "recipients",
                 "rests-on", "reviewed")
# «Rests on» above the separator: the claim the reader will act on — what we saw
# ourselves; what we would see were it false. Field case (an HQ of a working
# line, 2026-12-18): a question the owner had struck was replaced by a claim,
# and the screenshot that "proved" it would have looked the same were the claim
# false; `known` keys off a question mark, so the swap silenced it too. Another
# HQ's visible «Проверка» block is the same trace, and its label counts.
RESTS_ON_RE = re.compile(r"^\s*(>\s*)?\*\*(держится на|rests on|проверка|check)"
                         r"(?::\*\*|\*\*:?)\s*(?P<rest>.*)$", re.I)
# Words that say the line rests on a guess. A loose sign, so a warning.
HEDGE_RE = re.compile(r"(?<!\w)(вывод\w*|похоже|предполож\w*|видимо|наверн\w*|кажется|"
                      r"догадк\w*|не провер\w*|guess\w*|assum\w*|probably|likely|seems|"
                      r"unverified|unchecked|not (?:yet )?(?:checked|verified)|inferred|"
                      r"conclusion)(?!\w)", re.I)
# `reviewed:` — the trace of a second reader (a program HQ's reviewer, 2026-10-12):
# the date and what was done with the remarks, or `skip — why`. `false` is no
# review: the program HQ's own check once took `reviewed: false` for a pass.
REVIEWED_DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}(?P<rest>.*)$")
REVIEWED_SKIP_RE = re.compile(r"^skip\b(?P<rest>.*)$", re.I)
# «What we know» before the questions: a header line such as
# `> **Знаем сами** (разбор 26.09): …` — the form hq writes.
KNOWN_RE = re.compile(r"^\s*(>\s*)?\*\*(знаем сами|what we know)\*\*", re.I)
# The recipients line, `**To:** … · **Cc:** … · **Bcc:** …` (or the Russian
# labels); the colon inside the bold or after it, as both are written. The
# blind-copy segment is what the element is for: whoever saw the subject
# earlier and needs no part in what follows is in BCC of the first answer
# (skill `letters` § 5, program 2026-10-04), and `—` says it was decided.
RECIPIENTS_RE = re.compile(r"^\s*(>\s*)?\*\*(to|кому)(:\*\*|\*\*:)", re.I)
BCC_RE = re.compile(r"\*\*(bcc|скрытая копия)(:\*\*|\*\*:)", re.I)
URL_RE = re.compile(r"\bhttps?://\S+")
CODE_SPAN_RE = re.compile(r"`[^`]*`")
QUESTION_RE = re.compile(r"\?(?=[\s\"'»)\]]|$)")
SUBJECT_RE = re.compile(r"^\*\*(Subject|Тема)\*\*:\s*\S")
QUOTED_SUBJECT_RE = re.compile(r"^\s*>.*\*\*(Subject|Тема)\*\*:")
SEPARATOR_RE = re.compile(r"^\s{0,3}(-{3,}|\*{3,}|_{3,})\s*$")

KNOWN_TYPES = ("meeting", "meeting-series", "index", "readme", "meeting-link")

UNWRAP_BIN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "comms-unwrap.py")

channel_of = cfgmod.channel_of


def _declared_letter(path):
    """(channel, is_draft) from a file's own frontmatter, or None when it
    declares no channel. Read leniently: a shape the vendored reader does not
    know is not a declaration."""
    try:
        with open(path, encoding="utf-8") as fh:
            fm_text, _body = fm.split_frontmatter(fh.read())
        keys = fm.scalar_keys(fm_text)
    except (OSError, UnicodeDecodeError, fm.FrontmatterError):
        return None
    channel = channel_of(keys.get("channel"))
    if channel is None:
        return None
    return channel, fm.marks_unsent(keys)


today = cfgmod.today
track_exists = cfgmod.track_exists
project_root_of = cfgmod.project_root_of

class Report:
    """A verdict on one file. `skipped` is the third outcome besides "failed" and
    "passed": nothing on this file was under a rule. It exists because printing
    `ok` — or nothing — for a file that was never checked is the same answer as
    for a file that was checked and clean, and a reader cannot tell them apart.
    Field case, 2026-09-23: 88 letters with a multi-line goal read as having
    passed, when the linter had not looked at them at all."""

    def __init__(self, path):
        self.path = path
        self.errors = []
        self.warnings = []
        self.skipped = None

    def error(self, msg):
        self.errors.append(msg)

    def warn(self, msg):
        self.warnings.append(msg)

    def skip(self, reason):
        self.skipped = reason

    @property
    def clean(self):
        return not self.errors


def _classify(rel_path, meetings_dir):
    """Return (kind, meeting_dir_name, leaf) for a path inside the tree."""
    parts = rel_path.split(os.sep)
    if not parts or parts[0] != meetings_dir:
        return None, None, None
    rest = parts[1:]
    if len(rest) == 1:
        return "flat", None, rest[0]
    if len(rest) == 2:
        return "in-meeting-dir", rest[0], rest[1]
    return "deep", rest[0], rest[-1]


def lint_file(path, cfg, project_root):
    rep = Report(path)
    meetings_dir = cfg["meetings-dir"]
    rel = os.path.relpath(os.path.abspath(path), project_root)
    rel_posix = rel.replace(os.sep, "/")
    if LETTER_RE.search(rel_posix):
        return _lint_letter(rep, path, cfg, outside=False, project_root=project_root)
    kind, dir_name, leaf = _classify(rel, meetings_dir)
    if kind is None and _is_profile(rel_posix, cfg):
        absences = _profile_absences(path)
        if absences is not None:
            for msg in absences["errors"]:
                rep.error(msg)
            for msg in absences["warnings"]:
                rep.warn(msg)
            return rep
    if kind is None:
        # A file anywhere else is a letter when it SAYS so: `channel:` in its
        # frontmatter. Recognising outgoing text by folder alone left a board
        # post that lived a day outside comms/ invisible to every tool
        # (hq, 2026-09-25).
        if path.endswith(".md") and _declared_letter(path):
            return _lint_letter(rep, path, cfg, project_root=project_root,
                                outside=not re.search(r"(^|/)comms/", rel_posix))
        return None  # not ours

    try:
        data, body = fm.read(path)
    except fm.FrontmatterError as exc:
        rep.error(str(exc))
        return rep
    except OSError as exc:
        rep.error("cannot read file: %s" % exc)
        return rep

    ftype = data.get("type")
    is_role = bool(ROLE_RE.match(leaf)) and kind == "in-meeting-dir"

    # WHAT IS UNDER CONTRACT is decided by the file's ROLE — its name — and not
    # by its `type`. Two field observations forced this, and both would have
    # been mis-handled by trusting `type` alone:
    #
    #   * a meetings directory holds raw material next to the contract files —
    #     transcripts with no frontmatter at all. Demanding a `type` of them
    #     turns thirteen honest files into thirteen violations.
    #   * a repository grew its own type vocabulary (`meeting-agenda`,
    #     `meeting-handout`, `meeting-checklist`, `transcript`). Keying off
    #     `type` would have left its `agenda.md` unchecked while shouting about
    #     a dozen handouts that were never anyone's contract.
    #
    # So: a role file (index|prep|agenda|pitch|questions) owes the meeting contract
    # whatever its `type` says; `type` selects only for everything else.
    if not data:
        if is_role:
            rep.error("no frontmatter — a role file (%s) is under contract" % leaf)
        else:
            rep.skip("no frontmatter and not a role file — raw material is not under contract")
        return rep

    if is_role or ftype == "meeting":
        if ftype is not None and ftype != "meeting":
            rep.warn("`type: %s` on a role file — the shared contract says `meeting`, "
                     "and the role comes from the file name" % ftype)
        _lint_meeting(rep, data, body, path, rel, kind, dir_name, leaf, cfg, project_root)
        return rep

    if ftype == "meeting-series":
        _lint_series(rep, data, rel, meetings_dir, rules_of(cfg), cfg, project_root)
        return rep

    # index / readme / generated pointers own their own shape; an unknown type
    # on a non-role file is a project's own class, not a violation.
    rep.skip("not a role file, and `type: %s` carries no contract here — only its "
             "frontmatter was read" % (ftype if ftype is not None else "—"))
    return rep


def _is_profile(rel_posix, cfg):
    pdir = str(cfg.get("people-dir") or "people").strip("/")
    return rel_posix.startswith(pdir + "/") and rel_posix.endswith(".md")


def _profile_absences(path):
    """What `away:` of a profile says, as `comms_people.absences` reads it; None
    when the profile has no such field — it owes nothing then. The other fields
    are not checked here: who reads them says what it could not read."""
    try:
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
    except (OSError, UnicodeDecodeError):
        return None
    try:
        fm_text, _body = fm.split_frontmatter(text)
    except fm.FrontmatterError as exc:
        if re.search(r"(?m)^away:", text):
            return {"entries": [], "errors": ["`away:` cannot be read: %s" % exc], "warnings": []}
        return None
    if not re.search(r"(?m)^away:", fm_text):
        return None
    import comms_people  # noqa: E402 — same directory; asked only when the field is there
    return comms_people.absences(fm_text)


def _goal_text(keys, fm_text):
    """The letter's goal, as text. The line reader sees a block (`goal: |`) as
    its marker alone, so a block is read by the full parser — executor writes its
    goals that way in over a hundred letters. A frontmatter the parser refuses
    returns the marker: a shape it does not know is no verdict on the letter."""
    value = keys.get("goal")
    if isinstance(value, str) and value and value[0] in "|>":
        try:
            value = fm.parse(fm_text).get("goal")
        except fm.FrontmatterError:
            return value
    if value in (None, False, True):
        return ""
    return str(value).strip()


def _lint_letter_form(rep, keys, body, cfg, fm_text=""):
    """What a DRAFT owes for its channel, per `comms.letter-form`.

    Only drafts: a letter already sent is history, and fitting it to a form
    written later falsifies the record — the same reason crystal-lint leaves a
    closed workitem alone. Measured 2026-09-25: of 413 outgoing letters in three
    repositories, 12 were drafts; the rest predate any form.

    Returns whether any element applied — a draft whose channel requires
    nothing was not checked, and must not read as `ok`."""
    channel = channel_of(keys.get("channel"))
    own = keys.get("register")
    if own not in (None, ""):
        if str(own) not in cfgmod.REGISTERS:
            rep.error("`register: %s` — the known registers are %s (skill `letters` § 6)"
                      % (own, ", ".join(cfgmod.REGISTERS)))
    elif cfg.get("register") not in (None, "") and cfg.get("register") not in cfgmod.REGISTERS:
        rep.error("`comms.register: %s` in the project config — the known registers are %s"
                  % (cfg.get("register"), ", ".join(cfgmod.REGISTERS)))
    need = cfgmod.form_need(cfg, channel)
    if need is None:
        rep.error("`comms.letter-form` must map a channel to a list of elements "
                  "(%s)" % ", ".join(FORM_ELEMENTS))
        return True
    unknown = [e for e in need if e not in FORM_ELEMENTS]
    if unknown:
        rep.error("`comms.letter-form` names %s — the known elements are %s"
                  % (", ".join("`%s`" % u for u in unknown), ", ".join(FORM_ELEMENTS)))
    lines = body.split("\n")
    sep = next((i for i, line in enumerate(lines) if SEPARATOR_RE.match(line)), None)
    head = lines if sep is None else lines[:sep]
    if "channel" in need and channel is None:
        rep.error("a draft with no `channel:` in its frontmatter — the channel decides the "
                  "letter's form (an email needs a subject line); declare it: `channel: "
                  "email`, `telegram`, …")
    if "subject" in need and not any(SUBJECT_RE.match(line) for line in head):
        if any(QUOTED_SUBJECT_RE.match(line) for line in head):
            rep.error("`**Subject**:` is inside the `>` header — put it on a line of its "
                      "own between the header and the separator, where it is seen and "
                      "copied with the letter")
        else:
            rep.error("a `channel: %s` draft has no `**Subject**:` line — write it on a "
                      "line of its own before the separator (`RE: <original subject>` "
                      "when the letter answers a thread)" % channel)
    if "separator" in need:
        if sep is None:
            rep.error("no `---` separator between the service header and the text to "
                      "send — everything after it is pasted as it stands")
        elif not "".join(lines[sep + 1:]).strip():
            rep.error("nothing after the `---` separator — the text to send goes there")
    if "known" in need:
        text = lines if sep is None else lines[sep + 1:]
        asks = any(QUESTION_RE.search(CODE_SPAN_RE.sub("", URL_RE.sub("", line))) for line in text)
        if asks and not any(KNOWN_RE.match(line) for line in head):
            rep.warn("the text asks questions, and the header has no `**What we know**` / "
                     "`**Знаем сами**` line — write down first what the sources already hold on "
                     "the subject, with where it came from, and what they cannot show (the "
                     "recipient's private mail and chats); then ask only for the gap")
    if "recipients" in need:
        line = next((l for l in head if RECIPIENTS_RE.match(l)), None)
        if line is None:
            rep.error("a `channel: %s` draft has no recipients line — before the separator: "
                      "`**To:** … · **Cc:** … · **Bcc:** …` (`**Кому:** … · **копия:** … · "
                      "**скрытая копия:** …`)" % channel)
        elif not BCC_RE.search(line):
            rep.error("the recipients line has no blind copy — add `· **Bcc:** …`, or "
                      "`**Bcc:** —` when nobody: whoever saw the subject earlier and needs no "
                      "part in what follows gets the first answer in BCC (skill `letters` § 5)")
    if "goal" in need and not _goal_text(keys, fm_text):
        rep.error("a draft with no `goal:` in its frontmatter — say what should change once "
                  "the letter is answered; if it does not fit in one sentence, the letter is "
                  "not ready yet")
    if "rests-on" in need:
        _lint_rests_on(rep, head)
    if "reviewed" in need:
        _lint_reviewed(rep, keys)
    return bool(need)


RESTS_ON_HOW = ("the claim the reader will act on — what we saw ourselves; what we would see "
                "were it false (skill `letters` § 15)")


def _rests_on_text(head):
    """The `**Rests on:**` line and the lines that carry it on — up to a blank
    line, another bold label or the separator; None when there is no such line.
    A block (`**Проверка**` and a list under it) reads as one text."""
    for i, line in enumerate(head):
        m = RESTS_ON_RE.match(line)
        if not m:
            continue
        parts = [m.group("rest")]
        for nxt in head[i + 1:]:
            body = re.sub(r"^\s*>?\s*", "", nxt)
            if not body.strip() or body.startswith("**") or SEPARATOR_RE.match(nxt):
                break
            parts.append(body)
        return " ".join(p.strip() for p in parts if p.strip())
    return None


def _lint_rests_on(rep, head):
    """`rests-on`: the header names what the text's load-bearing claim rests on.
    Warnings only: whether a claim is load-bearing is a reading, not a pattern."""
    text = _rests_on_text(head)
    if text is None:
        rep.warn("no `**Rests on:**` / `**Держится на:**` line above the separator — name "
                 + RESTS_ON_HOW)
        return
    if not text:
        rep.warn("the `**Rests on:**` line is empty — name " + RESTS_ON_HOW)
        return
    m = HEDGE_RE.search(text)
    if m:
        rep.warn("the `**Rests on:**` line rests on a guess («%s») — check the claim before the "
                 "draft is shown, or turn it back into a question to the reader (skill "
                 "`letters` § 15)" % m.group(0))


REVIEWED_HOW = ("`reviewed: <YYYY-MM-DD> — what was done with the remarks`, or `reviewed: skip — "
                "why` where no review is needed (skill `letters` § 15)")


def _lint_reviewed(rep, keys):
    """`reviewed`: the trace of the second reader, in the frontmatter. A warning:
    the draft is written before it is reviewed, and the warning comes back at
    every write until the trace is there."""
    value = keys.get("reviewed")
    text = "" if value in (None, False, True) else str(value).strip()
    if not text:
        rep.warn("no `reviewed:` — have the draft read by a second reader before it is "
                 "shown, then write " + REVIEWED_HOW)
        return
    m = REVIEWED_DATE_RE.match(text) or REVIEWED_SKIP_RE.match(text)
    if not m:
        rep.warn("`reviewed: %s` is neither a date nor `skip` — write %s" % (text, REVIEWED_HOW))
    elif not re.sub(r"^[\s—–:,;.-]+", "", m.group("rest")).strip():
        rep.warn("`reviewed: %s` does not say %s — write %s"
                 % (text, "why" if REVIEWED_SKIP_RE.match(text) else
                    "what was done with the remarks", REVIEWED_HOW))


def _lint_unwrapped(rep, path, text, keys, cfg):
    """A draft whose receiver keeps every line break sends each paragraph as
    one line. Wrapped at ~100 columns, the text looks right in the editor — the
    Markdown renderer joins the lines — and arrives broken mid-sentence in mail,
    SMS, a chat or a CMS field (crystal `outgoing-text-unwrapped`). Checked for a
    draft that declares its channel, unless the channel is one whose receiver
    renders Markdown (`comms.markdown-channels`); only the text it sends, after
    the separator. Returns whether the check applied."""
    channel = channel_of(keys.get("channel"))
    if channel is None:
        return False
    markdown = cfg.get("markdown-channels")
    if not isinstance(markdown, list):
        rep.error("`comms.markdown-channels` is a list of channels whose receiver renders "
                  "Markdown, e.g. [\"wiki\"] — intercom and gitlab are always in it")
        return True
    if channel in {channel_of(c) for c in markdown}:
        return False
    lines = text.split("\n")
    start, end = unwrapmod.outgoing(lines)
    paras = unwrapmod.wrapped(lines, start, end)
    if paras:
        rep.error("a `channel: %s` draft has %d hard-wrapped paragraph(s) in the text it "
                  "sends, at %s — this channel keeps every line break, so the text arrives "
                  "broken mid-sentence; one paragraph is one line. Join them: %s --fix %s. "
                  "If a render of the live receiver joins the lines, name the channel in "
                  "comms.markdown-channels"
                  % (channel, len(paras),
                     ", ".join("L%d–%d" % (p[0][0] + 1, p[-1][0] + 1) for p in paras),
                     shlex.quote(UNWRAP_BIN), shlex.quote(path)))
    return True


def _service_line(line):
    """A line of the header a draft opens with: `# → …`, the `>` block, the
    subject, the recipients."""
    return bool(line.lstrip().startswith(">") or lettermod.HEADING_TO_RE.match(line)
                or lettermod.RECIPIENTS_RE.match(line) or lettermod.SUBJECT_LINE_RE.match(line))


def _lint_markup(rep, text, body, keys, cfg):
    """Markup below the separator that the draft's channel does not show: the
    text goes out as typed, and the reader sees the signs. What each channel
    shows is `comms_markup.py`; a channel it does not know, and one in
    `comms.markdown-channels`, is not judged. Returns whether the check applied."""
    channel = channel_of(keys.get("channel"))
    markdown = cfg.get("markdown-channels")
    if markupmod.family(channel) is None or not isinstance(markdown, list):
        return False
    if channel in {channel_of(c) for c in markdown}:
        return False
    lines = text.split("\n")
    start, end = unwrapmod.outgoing(lines)
    if not any(SEPARATOR_RE.match(ln) for ln in body.split("\n")):
        # The separator is a project's own convention (`comms.letter-form`), so
        # its absence is not this check's to name — but the header above the
        # text is ours, and its markup is no finding.
        while start < end and (not lines[start].strip() or _service_line(lines[start])):
            start += 1
    found = markupmod.findings(lines, start, end, channel)
    if found:
        where, how = markupmod.describe(found, channel)
        rep.error("a `channel: %s` draft carries markup the channel does not show, and the reader "
                  "gets the signs as typed: %s. Instead: %s. If a render of the live receiver shows "
                  "Markdown whole, name the channel in comms.markdown-channels" % (channel, where, how))
    return True


def _lint_sides(rep, text, body, keys, fm_text):
    """Who the draft speaks to and who its "we" is (`comms_sides.py`). Warnings:
    whether the second person in To is asked, and who stands behind the "we", are
    the writer's to say. Returns whether the check applied."""
    channel = channel_of(keys.get("channel"))
    if channel in (None, "intercom"):
        return False
    lines = text.split("\n")
    start, end = unwrapmod.outgoing(lines)
    body_lines = body.split("\n")
    sep = next((i for i, ln in enumerate(body_lines) if SEPARATOR_RE.match(ln)), None)
    if sep is None:
        while start < end and (not lines[start].strip() or _service_line(lines[start])):
            start += 1
    sent = "\n".join(lines[start:end])
    if markupmod.family(channel) == "email" and not lettermod.declares(fm_text, "asks"):
        found = sidesmod.extra_recipients(sent, lettermod.recipients_written(fm_text))
        if found:
            rep.warn("the text speaks to one person («%s»), and To holds %d — To is whoever the text asks, "
                     "the rest are in copy (skill `letters` § 5): move them to `cc:`, or write what is asked "
                     "of each. A wider To on purpose says why: `asks: none — <why>` in the frontmatter" % found)
    we = sidesmod.unowned_we(sent, body_lines if sep is None else body_lines[:sep])
    if we:
        rep.warn("%s — who is this «мы»? What the owner and their agent did or ask is «я», «от меня»; the "
                 "reader may count themselves in (skill `letters` § 6). A real group: name it in the text, or "
                 "above the separator — `**«Мы» — это:** <who, as the reader will take it>`"
                 % ", ".join("«%s»" % w for w in we[:4]))
    return True


def _lint_initiative(rep, fm_text):
    """`initiative:` — a letter the owner did not ask for (`comms_initiative.py`).
    No field, no finding. With it the reason is owed: by the reason the owner
    decides whether the letter goes at all, and whoever wrote the field knows it
    now. Returns whether the check applied."""
    reason = initiativemod.reason(fm_text)
    if reason is None:
        return False
    if not reason:
        rep.error("`initiative:` does not say why we write — the owner did not ask for this letter and "
                  "decides by the reason whether it goes: %s, on one line, quoted when it holds a colon. "
                  "A letter the owner asked for has no such key" % initiativemod.FORM)
    return True


def _lint_date_ok(rep, fm_text):
    """`date_ok:` — why a date that falls on a holiday stands (`comms_dates.cleared`).
    One that names no reason clears nothing, and its writer thinks it does: the date
    was said once, at the write that named it, and the next write is silent. Returns
    whether the key is there."""
    spans, problems = datesmod.cleared(fm_text)
    for msg in problems:
        rep.error(msg)
    return bool(spans or problems)


def _lint_letter(rep, path, cfg, outside=False, project_root=None):
    """An outgoing letter that attaches files lists them where the person who
    sends it will look: a `📎` section in the body, one `- [ ]` per file, each a
    link to the file itself.

    The 📎 section is the SOURCE of the letter's attachments — for the person
    sending it and for the tool that builds the draft alike (`comms-letter.py`
    reads the same section). The FIRST link of an item is the file; what
    follows it is context. `attachments:` in the frontmatter is optional: empty
    or absent it states nothing, non-empty it names the same files, compared
    by where they resolve — or the letter went out with another set than its
    sender saw (the access layer, 2026-11-06). A path in backticks in a
    blockquote does not click and blends into the header; it was tried on a
    live letter, and the attachment got lost while the body already said
    "attached".

    A link leads to a file: a markdown link from the letter's folder, a wikilink
    from the letter's folder, then from the project root, as written and with
    `.md` added. A folder is not a file, and neither is a file that really lies
    outside the project, links followed. A link outward is http or https. The
    section is read above the separator: below it lies the text, and a 📎
    heading there is an error. The reading is `comms_letter.py`.

    Soft until named: checked only for a letter not yet sent, and only once the
    letter itself says it attaches something (`attachments:` in its
    frontmatter, or a `📎` heading). A letter that attaches nothing is never
    asked about attachments. The frontmatter is read leniently — a letter is
    not under the meeting contract, and a shape the vendored reader does not
    know must not turn into a verdict about the letter; `attachments:` is read
    by its own lines, so such a shape elsewhere does not hide it."""
    try:
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
    except (OSError, UnicodeDecodeError) as exc:
        rep.error("cannot read file: %s" % exc)
        return rep
    try:
        fm_text, body = fm.split_frontmatter(text)
    except fm.FrontmatterError:
        return rep
    keys = fm.scalar_keys(fm_text)
    if keys.get("sent") not in (None, "", False):
        rep.skip("a letter already sent — the record is history")
        return rep
    is_draft = fm.marks_unsent(keys)
    checked = _lint_letter_form(rep, keys, body, cfg, fm_text) if is_draft else False
    if is_draft:
        checked = _lint_unwrapped(rep, path, text, keys, cfg) or checked
        checked = _lint_markup(rep, text, body, keys, cfg) or checked
        checked = _lint_sides(rep, text, body, keys, fm_text) or checked
        checked = _lint_initiative(rep, fm_text) or checked
        checked = _lint_date_ok(rep, fm_text) or checked
    if outside:
        if not is_draft:
            rep.skip("declares a channel but is not a draft — nothing to check")
            return rep
        # Recognised here, invisible elsewhere: the draft guard and `pending`
        # look in comms/ only (walking every file's frontmatter at session
        # start is the cost that was not taken — workitem DL #6). So the signal
        # is given at the one moment it is free: now.
        rep.error("an outgoing draft (`channel: %s`) outside comms/ — the draft guard "
                  "and `pending` look only in comms/, so this letter is not tracked. "
                  "Move it to `<track>/comms/<date>-<slug>-out.md`; keep the working "
                  "notes here with a link to it" % channel_of(keys.get("channel")))
    for msg in lettermod.form_problems(fm_text, body):
        rep.error(msg)
    att = lettermod.attachments(fm_text, body, os.path.dirname(os.path.abspath(path)),
                                project_root or project_root_of(path))
    for msg in att["errors"]:
        rep.error(msg)
    if not att["section"] and not att["declared"] and not checked and not rep.errors:
        rep.skip("a letter that attaches nothing, and no form is required for its "
                 "channel (comms.letter-form) — the form and the 📎 checklist are the "
                 "rules for letters")
    return rep


def rules_of(cfg):
    """`comms.meeting-rules` as a dict; anything else reads as "no rules"."""
    raw = cfg.get("meeting-rules")
    return raw if isinstance(raw, dict) else {}


def _str_list(value):
    if isinstance(value, str):
        return [value]
    if isinstance(value, list):
        return [str(v) for v in value if isinstance(v, (str, int, float)) and str(v)]
    return []


def _lint_series(rep, data, rel, meetings_dir, rules, cfg, project_root):
    parts = rel.split(os.sep)
    if len(parts) != 2:
        rep.error("a series file belongs at %s/<series>.md" % meetings_dir)
    name = os.path.splitext(parts[-1])[0]
    slug = data.get("slug")
    if slug is not None and str(slug) != name:
        rep.error("`slug: %s` disagrees with the file name %s.md" % (slug, name))
    elif slug is None and rules.get("series-slug"):
        rep.error("no `slug:` — comms.meeting-rules.series-slug asks every series file to "
                  "carry one (= %s)" % name)
    # The people a series meets live in its `counterparts:`; a name there with no
    # profile is the same gap as in a meeting's `people:`. A WARNING, not an
    # error: that is what the tool this plugin replaced said, and the switch was
    # accepted file for file on the number of warnings — turning it into an error
    # would change the verdict without anything in the field asking for it.
    # `next:` is the date of the series' next meeting, written by a person. A
    # value that is not a date is a promise nothing can compare against — the
    # same class as a broken `(due:)`.
    nxt = data.get("next")
    if nxt is not None and not DATE_RE.match(str(nxt).strip()):
        rep.error("`next: %s` is not a date (YYYY-MM-DD) — the next meeting nothing can "
                  "compare against is not announced anywhere" % nxt)
    if rules.get("people-profiles"):
        pdir = str(cfg.get("people-dir") or "people").strip("/")
        values = data.get("counterparts")
        values = [values] if isinstance(values, str) else values
        for v in values if isinstance(values, list) else []:
            slug_v = str(v).strip() if v is not None else ""
            if slug_v and not os.path.isfile(os.path.join(project_root, pdir, slug_v + ".md")):
                rep.warn("`counterparts`: no profile %s/%s.md" % (pdir, slug_v))
    # The BODY of a series file is never checked — but for the counter column the
    # project itself named (`deferrals`): a cell the summary cannot count is a
    # topic that will never reach the limit.
    pm = _pending()
    column, _, problem = pm.deferrals_rule(cfg)
    if problem:
        rep.warn(problem)
    if column:
        try:
            with open(os.path.join(project_root, rel), encoding="utf-8") as fh:
                rows = pm.deferral_rows(fh.read(), column)
        except (OSError, UnicodeDecodeError):
            rows = None
        for n, _topic, cell in rows or []:
            if pm.deferral_count(cell) is None:
                rep.warn("line %d: «%s» holds «%s» — open it with the number of times the topic was put off, "
                         "or the summary cannot count it" % (n, column, cell[:40]))


def _lint_meeting(rep, data, body, path, rel, kind, dir_name, leaf, cfg, project_root):
    meetings_dir = cfg["meetings-dir"]

    if kind != "in-meeting-dir":
        rep.error("a meeting file belongs at %s/<YYYY-MM-DD>-<slug>/<role>.md"
                  % meetings_dir)
        return

    m = DIR_RE.match(dir_name or "")
    if not m:
        rep.error("directory %r is not <YYYY-MM-DD>-<slug>" % dir_name)
        return
    dir_date = m.group(1)

    if not ROLE_RE.match(leaf):
        rep.warn("file name %r is not a known role (%s)" % (leaf, "|".join(meetingmod.ROLES)))

    mdir = os.path.dirname(os.path.abspath(path))
    cancelled = cancelledmod.cancellation(mdir, today())
    _lint_cancelled(rep, data, mdir, cancelled)
    _lint_organizer(rep, data)

    upcoming = False
    raw_date = data.get("date")
    date_str = str(raw_date) if raw_date is not None else ""
    if not date_str:
        rep.error("`date:` is required — it decides whether index.md is owed yet")
    elif not DATE_RE.match(date_str):
        rep.error("`date: %s` is not a parseable YYYY-MM-DD" % date_str)
    elif date_str != dir_date:
        rep.error("`date: %s` disagrees with the directory date %s" % (date_str, dir_date))
    else:
        meeting_date = datetime.date.fromisoformat(date_str)
        upcoming = meeting_date >= today()
        index_path = os.path.join(mdir, "index.md")
        if meeting_date < today() and not cancelled and not os.path.isfile(index_path):
            rep.error("the meeting is in the past and %s/%s/index.md does not exist "
                      "(before the date its absence is normal; a meeting that did not take "
                      "place says so in this file: %s)"
                      % (meetings_dir, dir_name, cancelledmod.FORM))

    series = data.get("series")
    if series:
        declared = cfg["series"] or []
        if declared and series not in declared:
            rep.error("`series: %s` is not in the declared list (%s) — declare it in "
                      "the `comms.series` config or fix the value"
                      % (series, ", ".join(declared)))
        series_file = os.path.join(project_root, meetings_dir, "%s.md" % series)
        if not os.path.isfile(series_file):
            rep.warn("no %s/%s.md — a series file is written when it is needed, so "
                     "this is a note, not a violation" % (meetings_dir, series))

    tracks = data.get("tracks") or []
    if isinstance(tracks, str):
        tracks = [tracks]
    roots = cfg["track-roots"] or []
    for track in tracks:
        if not track:
            continue
        track = str(track)
        first = track.split("/")[0]
        if roots and first not in roots:
            rep.error("track %r starts with %r, which is not a configured track root "
                      "(%s)" % (track, first, ", ".join(roots)))
            continue
        if not track_exists(project_root, track):
            rep.error("track %r resolves to neither %s/ nor %s.md" % (track, track, track))

    topics = data.get("topics") or []
    if isinstance(topics, list):
        for idx, topic in enumerate(topics, 1):
            if not isinstance(topic, dict):
                continue
            t_track = topic.get("track")
            if t_track and str(t_track) not in [str(x) for x in tracks]:
                rep.error("topic %d points at track %r, which is not in this meeting's "
                          "`tracks:`" % (idx, t_track))
            if not t_track and not topic.get("tail"):
                rep.warn("topic %d has no track and is not marked `tail: true`" % idx)

    _lint_pitch_link(rep, data, path, leaf)
    _lint_agenda_stage(rep, data, leaf)
    if upcoming:
        _lint_pitch_screen(rep, data, body, path, leaf)
        _lint_pitch_update(rep, data, body, path, leaf)
        if not cancelled:
            _lint_topic_lines(rep, data, body, leaf, meeting_date, cfg)
    _lint_presence(rep, data, mdir, leaf, upcoming and not cancelled)
    _lint_meeting_rules(rep, data, body, leaf, cfg, project_root, path)
    _lint_hidden_promises(rep, data, path, cfg, project_root)
    _lint_promise_section(rep, data, body, path, leaf, dir_date, cfg, project_root, cancelled)
    _lint_unclear_section(rep, data, body, path, leaf, dir_date, cfg)
    _lint_outside_speaker(rep, data, body, path, leaf, cfg, project_root)

    # A pitch's headings are the topics as the counterpart knows them, not their
    # names: demanding `## Topic N. <name>` there would put the internal anchor
    # into the text read aloud — the defect the pitch exists to keep out.
    if cfg.get("topic-sections") and not data.get("migrated_from") and not leaf.startswith("pitch"):
        _lint_topic_sections(rep, data, body)


_PENDING = None


def _pending():
    """comms-pending, loaded once. Its file name has a hyphen, so it cannot be
    imported by name; its definition of "an item" is the one this linter must
    use, not a second copy of it."""
    global _PENDING
    if _PENDING is None:
        import importlib.util
        here = os.path.dirname(os.path.abspath(__file__))
        spec = importlib.util.spec_from_file_location("comms_pending",
                                                      os.path.join(here, "comms-pending.py"))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        _PENDING = mod
    return _PENDING


def _lint_hidden_promises(rep, data, path, cfg, project_root):
    """A dated promise in a meeting record, in a project whose pending summary
    does not read that record, fires nowhere.

    Field case (command-center, 2026-09-23): `- [ ] ⏰ **Пересмотр 17.09**` sat in
    the «Our actions» of a meeting record; the summary reads tracks, the record
    was read by nobody, and the promise to a lawyer surfaced the evening before
    the next meeting — by accident. Measured the day after: 25 such lines in 9
    records of the same repository, every one of them invisible.

    The rule is DERIVED, not added to the floor: it applies only where the
    pending summary is on (`comms.pending-paths`) and only to files it does not
    read. A repository without the summary loses nothing it had; a repository
    that wants its records read adds them to `pending-paths`, and the rule
    steps aside for exactly those files. "An item" is decided by the summary's
    own scanner — two definitions of one word drift."""
    if not cfg.get("pending-paths"):
        return
    try:
        pm = _pending()
        if pm.in_scope(project_root, cfg, path):
            return
        items = pm.scan_file(path, project_root, cfg, [], today(), pm.people_re(cfg))
    except Exception as exc:  # noqa: BLE001
        rep.warn("could not check for dated promises (%s)" % exc)
        return
    if not items:
        return
    homes = []
    for t in _str_list(data.get("tracks"))[:3]:
        t = t.strip().rstrip("/")
        homes.append("%s.md" % t if os.path.isfile(os.path.join(project_root, t + ".md"))
                     else "%s/index.md" % t)
    where = ", ".join(homes) if homes else "the index.md of the track it belongs to"
    soft = rep.warn if data.get("migrated_from") else rep.error
    for it in items:
        soft("line %d: a dated promise in a meeting record, and the pending summary does not "
             "read meeting records — it fires nowhere. Move it to %s and leave a link here "
             "(or add this file to comms.pending-paths)" % (it["line_no"], where))


def _lint_cancelled(rep, data, mdir, cancelled):
    """`cancelled:` — the meeting did not take place (`comms_cancelled.py`). A
    value every reader ignores is the worst one to leave quiet: its author
    believes the signal is off."""
    if cancelledmod.MISSPELT in data and cancelledmod.KEY not in data:
        rep.error("`canceled:` is read by nothing — the key is %s" % cancelledmod.FORM)
    for msg in datesmod.read_value(data.get(datesmod.KEY))[1]:
        rep.error(msg)
    if cancelledmod.KEY in data:
        _, problem = cancelledmod.read_value(data[cancelledmod.KEY], today())
        if problem:
            rep.error(problem)
    if cancelled and _pending().has_transcript(mdir):
        rep.warn("the meeting is marked cancelled («%s») and has a transcript — one of the two "
                 "is wrong" % cancelled)


def _lint_presence(rep, data, mdir, leaf, ahead):
    """`presence:` — whether the owner goes (`comms_meeting.py`). The two files
    of a meeting they attend are refused only before it: one that was held has
    its record, and the agenda beside it is what was prepared before the owner
    said they would not go. Rewriting it would falsify that."""
    value = data.get(meetingmod.PRESENCE)
    if value is not None and value not in meetingmod.PRESENCE_VALUES:
        rep.error("`presence: %s` is neither `attend` nor `read` — it is the owner's word on whether they go; "
                  "not said yet — remove the key" % value)
    held = os.path.isfile(os.path.join(mdir, "index.md"))
    said = meetingmod.presence_said(mdir)
    if not held and leaf in said and len(set(said.values())) > 1:
        rep.error("the meeting's files disagree on `presence:` (%s) — keep the owner's last word in each"
                  % ", ".join("%s: %s" % kv for kv in said.items()))
    if ahead and not held and meetingmod.presence(mdir) == meetingmod.READ:
        extra = meetingmod.not_for_reading(mdir)
        if extra:
            rep.error("`presence: read` — the owner does not go, and the meeting has %s; what we want to ask "
                      "goes to questions.md and to the organizer" % ", ".join(extra))


def _lint_organizer(rep, data):
    """`organizer:` names who runs the meeting when it is not the owner. Any
    text will do — people with no profile run meetings too; a yes or a no names
    nobody."""
    if isinstance(data.get("organizer"), bool):
        rep.warn("`organizer: %s` names nobody — write who runs the meeting, or remove the key when it is ours"
                 % str(data["organizer"]).lower())


AGENDA_STAGES = ("skeleton", "draft", "approved")


def _lint_agenda_stage(rep, data, leaf):
    """`prepared:` in agenda.md is the agenda's stage on the ladder — skeleton,
    draft, approved (crystal `meetings-agenda-stage`, DL #5). Absent, it says
    nothing and nothing is asked; written, it is compared against the ladder by
    the pending summary, and a value outside the three compares with nothing —
    the same class as a `next:` that is not a date."""
    if leaf != "agenda.md" or "prepared" not in data:
        return
    value = data.get("prepared")
    if str(value).strip() not in AGENDA_STAGES:
        rep.error("`prepared: %s` is not a stage — skeleton, draft or approved; the ladder "
                  "of the agenda compares nothing else" % value)


PROMISE_DEFAULT_NONE = "No promises"
HEADING_LEVEL_RE = re.compile(r"^(#{1,6})\s+(.*?)\s*#*\s*$")
COMMENT_RE = re.compile(r"<!--.*?-->", re.S)
TOP_ITEM_RE = re.compile(r"^(?:[-*+]|\d+[.)])\s+\S")
LIST_MARK_RE = re.compile(r"^(?:[-*+]|\d+[.)])\s+")
CHECKBOX_RE = re.compile(r"^\s*(?:[-*+]|\d+[.)])\s+\[.\]")
# A link to a block: `[[path#^id]]`, `[[path#^id|alias]]`, `[text](path#^id)`.
BLOCK_WIKI_RE = re.compile(r"\[\[([^\]|#]*)#\^([A-Za-z0-9-]+)(?:\|[^\]]*)?\]\]")
BLOCK_MD_RE = re.compile(r"\]\(\s*<?([^)#>]*?)#\^([A-Za-z0-9-]+)>?\s*\)")


def promise_rule(cfg):
    """`comms.meeting-rules.promises` → (heading, since, none, problem). The
    rule is off (heading None) until the project names its section."""
    raw = rules_of(cfg).get("promises")
    if not isinstance(raw, dict):
        return None, None, None, None
    heading = str(raw.get("heading") or "").strip()
    if not heading:
        return None, None, None, None
    since, problem = None, None
    if raw.get("since") not in (None, ""):
        s = str(raw["since"]).strip()
        try:
            since = datetime.date.fromisoformat(s) if DATE_RE.match(s) else None
        except ValueError:
            since = None
        if since is None:
            problem = ("comms.meeting-rules.promises.since is %r, not a date (YYYY-MM-DD) — the "
                       "promise rule is not applied until it is" % s)
    none = str(raw.get("none") or PROMISE_DEFAULT_NONE).strip()
    return heading, since, none, problem


def _section_lines(body, heading):
    """(index, line) of every line under the `#… <heading>` heading, up to the
    next heading of its level or higher, comments blanked out with their line
    count kept; None when the body has no such heading. Fenced code is not a
    heading."""
    lines = (body or "").split("\n")
    want = heading.casefold()
    fence, start, level = False, None, 0
    for i, line in enumerate(lines):
        if line.lstrip().startswith(("```", "~~~")):
            fence = not fence
            continue
        if fence:
            continue
        m = HEADING_LEVEL_RE.match(line)
        if not m:
            continue
        if start is None:
            if m.group(2).strip().casefold() == want:
                start, level = i + 1, len(m.group(1))
        elif len(m.group(1)) <= level:
            return _uncommented(lines, start, i)
    return None if start is None else _uncommented(lines, start, len(lines))


def _uncommented(lines, start, end):
    text = COMMENT_RE.sub(lambda m: "\n" * m.group(0).count("\n"), "\n".join(lines[start:end]))
    return list(enumerate(text.split("\n"), start))


def _block_target(project_root, record_dir, target, homes):
    """The files a block link may land in. A path is tried from the record and
    then from the project root — Obsidian writes either, by a setting — with
    `.md` added when written without. A bare name is how Obsidian links when
    the name is unique in the vault, and a record is itself an `index.md`, so it
    is matched against the files the pending summary reads by their name — not
    from the record's folder, where `index` is the record. What resolves
    nowhere falls back to every file the summary reads."""
    target = urllib.parse.unquote(target.strip())
    if not target:
        return list(homes)
    if "/" not in target:
        named = [h for h in homes if os.path.basename(h) in (target, target + ".md")]
        return named or list(homes)
    for base in (os.path.join(record_dir, target), os.path.join(project_root, target)):
        base = os.path.normpath(base)
        for cand in (base, base + ".md"):
            if os.path.isfile(cand):
                return [cand]
    return list(homes)


def _find_block(files, block_id):
    """→ (file, line) carrying ` ^<block_id>` at its end, or (None, None)."""
    for f in files:
        try:
            with open(f, encoding="utf-8") as fh:
                for line in fh:
                    m = BLOCK_ID_RE.search(line.rstrip("\n"))
                    if m and m.group(1) == block_id:
                        return f, line.rstrip("\n")
        except (OSError, UnicodeDecodeError):
            continue
    return None, None


def _lint_promise_section(rep, data, body, path, leaf, dir_date, cfg, project_root, cancelled=None):
    """The promises made at a meeting, listed in the record — each line linked
    to the open item of its track (crystal `meetings-promise-section`).

    Field case (command-center, 2026-12-02): of ten promises the owner made at
    meetings since 1 October and left hanging, three had no line in any track —
    the record was written, and the promise stayed in its text. Finding them took
    a pass through 44 records. A dated promise in a record is already refused
    (`_lint_hidden_promises`); a promise with no date was seen by nothing.

    Off until the project names its section (`comms.meeting-rules.promises`).
    A record dated before `since` is not looked at: the section did not exist
    when it was written. A cancelled meeting owes no section and no «none»: nobody
    promised anything at it; a line written there is checked as any other.
    Everything here is a warning — the sender asked for
    warnings, and the hook hands them to the assistant with the tool result."""
    heading, since, none, problem = promise_rule(cfg)
    if heading is None or leaf != "index.md" or data.get("migrated_from") or not path:
        return
    if problem:
        rep.warn(problem)
        return
    try:
        held = datetime.date.fromisoformat(dir_date)
    except (TypeError, ValueError):
        return
    if since is not None and held < since:
        return
    record_dir = os.path.dirname(os.path.abspath(path))
    try:
        with open(path, encoding="utf-8") as fh:
            before = fh.read().count("\n") - (body or "").count("\n")
    except (OSError, UnicodeDecodeError):
        before = 0
    section = _section_lines(body, heading)
    if cancelled and not any(line.strip() for _, line in section or []):
        return
    if section is None:
        try:
            transcribed = _pending().has_transcript(record_dir)
        except Exception:  # noqa: BLE001
            transcribed = False
        if transcribed:
            rep.warn("no «%s» section — the meeting has a transcript, and a promise made there "
                     "lives only in its text; list each with a link to its track item, or write "
                     "«%s»" % (heading, none))
        return
    filled = [(i, line) for i, line in section if line.strip()]
    if not filled:
        rep.warn("the «%s» section is empty — list each promise with a link to its track item, "
                 "or write «%s»" % (heading, none))
        return
    try:
        pm = _pending()
        homes = [os.path.abspath(p) for p in pm.pending_files(project_root, cfg)]
    except Exception as exc:  # noqa: BLE001
        rep.warn("could not read the pending summary's files (%s)" % exc)
        return
    # Only a project whose summary is on has "a file the summary reads"; the
    # series files alone are not a summary of tracks.
    in_summary = set(homes) if cfg.get("pending-paths") else set()
    for i, line in filled:
        n = i + before + 1
        if line[0] in " \t":
            continue  # a continuation of the item above
        words = LIST_MARK_RE.sub("", line.strip()).lstrip(">*_ ").casefold()
        if words.startswith(none.casefold()):
            continue
        if not TOP_ITEM_RE.match(line):
            rep.warn("line %d: text in «%s» that is neither a promise line nor «%s» — a promise "
                     "is a list line with a link to its track item" % (n, heading, none))
            continue
        links = [(m.group(1), m.group(2)) for m in BLOCK_WIKI_RE.finditer(line)]
        links += [(m.group(1), m.group(2)) for m in BLOCK_MD_RE.finditer(line)]
        if not links:
            rep.warn("line %d: a promise with no link to its track item (`#^<id>`) — the pending "
                     "summary does not read meeting records, so it fires nowhere; write it in the "
                     "track as a checkbox with a block id and link it here" % n)
            continue
        verdicts = []
        for target, block_id in links:
            if not target.strip():
                verdicts.append("^%s points into this record, not at a track" % block_id)
                continue
            files = _block_target(project_root, record_dir, target, homes)
            found, item = _find_block(files, block_id)
            if found is None:
                where = (os.path.relpath(files[0], project_root) if len(files) == 1
                         else "%s or any file the pending summary reads" % target.strip())
                verdicts.append("^%s is not found in %s" % (block_id, where))
            elif not CHECKBOX_RE.match(item):
                verdicts.append("^%s in %s is not a checkbox item"
                                % (block_id, os.path.relpath(found, project_root)))
            elif in_summary and os.path.abspath(found) not in in_summary:
                verdicts.append("%s is not read by the pending summary (comms.pending-paths)"
                                % os.path.relpath(found, project_root))
            else:
                verdicts = None
                break
        if verdicts:
            rep.warn("line %d: the promise's link leads to no track item — %s"
                     % (n, "; ".join(verdicts)))


def _lint_unclear_section(rep, data, body, path, leaf, dir_date, cfg):
    """`comms.meeting-rules.unclear`: a question the meeting left for the owner
    is a checkbox in the record's section of that name — the session-start
    summary lists open checkboxes there and nothing else, so a plain list line
    is a question nobody will be shown again. Warnings only; a record held
    before `since`, and an imported one, are not looked at."""
    try:
        pm = _pending()
        heading, since, problem = pm.unclear_rule(cfg)
    except Exception:  # noqa: BLE001
        return
    if heading is None or leaf != "index.md" or data.get("migrated_from"):
        return
    if problem:
        rep.warn(problem)
        return
    try:
        held = datetime.date.fromisoformat(dir_date)
    except (TypeError, ValueError):
        return
    if since is not None and held < since:
        return
    section = pm.section_lines(body, heading)
    if not section:
        return
    try:
        with open(path, encoding="utf-8") as fh:
            before = fh.read().count("\n") - (body or "").count("\n")
    except (OSError, UnicodeDecodeError, TypeError):
        before = 0
    for n, line in section:
        if not line.strip() or line[0] in " \t":
            continue
        if TOP_ITEM_RE.match(line) and not CHECKBOX_RE.match(line):
            rep.warn("line %d: a question in «%s» that is not a checkbox — the session-start "
                     "summary lists the open `- [ ]` items there and nothing else; write it as "
                     "`- [ ] …`, and an answered one as `[x]` with the answer" % (n + before, heading))


def _lint_outside_speaker(rep, data, body, path, leaf, cfg, project_root):
    """`comms.meeting-rules.outside-speaker`: whose words the record repeats when
    they were not there — see `comms_speaker`. Warnings only; an imported record
    is not looked at."""
    if rules_of(cfg).get("outside-speaker") is not True or leaf != "index.md" or data.get("migrated_from"):
        return
    people = data.get("people")
    people = [people] if isinstance(people, str) else people
    slugs = [str(p).strip() for p in people if p] if isinstance(people, list) else []
    try:
        with open(path, encoding="utf-8") as fh:
            before = fh.read().count("\n") - body.count("\n")
    except (OSError, UnicodeDecodeError):
        before = 0
    text = body.split("\n")
    lines = [(n + before + 1, line) for n, line in _uncommented(text, 0, len(text))]
    pdir = str(cfg.get("people-dir") or "people").strip("/")
    found, blind = speakermod.outside_speakers(lines, slugs, os.path.join(project_root, pdir))
    if blind:
        rep.warn("comms.meeting-rules.outside-speaker has nothing to read: no profile in %s/ has a "
                 "Cyrillic name in its heading" % pdir)
    for n, who in found:
        rep.warn("line %d: «%s» is named as the source of words but is not in `people:` — a retelling, or a "
                 "recognition error: check it against the transcript and put the timecode beside it; said "
                 "elsewhere — the date or a link; was there — add them to `people:`" % (n, who))


def _topic_names(data):
    """The topic names a role file declares: `- name: …` items, or plain
    strings — the form a pitch writes, since its topics are only references."""
    raw = data.get("topics")
    out = []
    for t in raw if isinstance(raw, list) else []:
        name = t.get("name") if isinstance(t, dict) else t
        if isinstance(name, str) and name.strip():
            out.append(name.strip())
    return out


LINK_RE = re.compile(r"(!?)\[\[([^\]|#]*)(?:[^\]]*)\]\]|(!?)\[[^\]]*\]\(([^)\s]*)[^)]*\)")
SCHEME_RE = re.compile(r"^[A-Za-z][A-Za-z0-9+.-]*:")


def _lint_pitch_screen(rep, data, body, path, leaf):
    """A pitch is shown on the screen whole (the owner, 2026-10-29: "pitch is
    always what can be shared … I will share the whole Obsidian window"). The
    window shows the file's properties and every link in it, and a link opens
    on the same screen. So: no track in the properties — tracks are the
    project's inner structure and live in the agenda — and no link into the
    project: the agenda, the prep, a letter, a track, a profile. An embedded
    image or diagram is what the counterpart is meant to see; an outside URL
    and an anchor inside the pitch open nothing of ours.

    Asked only before the meeting. Of 11 pitches in the one project that keeps
    them (2026-10-29), 10 carried a track and 9 linked into the project — all
    of meetings already held, shown as they were; fitting them now would
    rewrite what was on the screen."""
    if not leaf.startswith("pitch") or data.get("migrated_from") or not path:
        return
    tracks = data.get("tracks")
    tracks = [tracks] if isinstance(tracks, str) else (tracks if isinstance(tracks, list) else [])
    named = [str(t) for t in tracks if t]
    if named:
        rep.error("`tracks: %s` — a pitch is shown on the screen with its properties, and "
                  "tracks are the project's inner structure; they live in agenda.md"
                  % ", ".join(named))
    try:
        with open(path, encoding="utf-8") as fh:
            before = fh.read().count("\n") - (body or "").count("\n")
    except (OSError, UnicodeDecodeError):
        before = 0
    fence = False
    for i, line in enumerate((body or "").split("\n"), before + 1):
        if line.lstrip().startswith(("```", "~~~")):
            fence = not fence
            continue
        if fence:
            continue
        for m in LINK_RE.finditer(line):
            embed = (m.group(1) or m.group(3)) == "!"
            target = (m.group(2) if m.group(2) is not None else m.group(4) or "").strip()
            if not target or target.startswith("#") or SCHEME_RE.match(target):
                continue
            ext = os.path.splitext(urllib.parse.unquote(target).rstrip("/"))[1].lower()
            if embed and ext and ext != ".md":
                continue
            rep.error("line %d links to «%s» — a pitch is shown on the screen whole, and a link "
                      "into the project opens it there; name it in words, or move the link to "
                      "agenda.md" % (i, target))


CALLOUT_RE = re.compile(r"^\s{0,3}>\s*\[!([\w-]+)\]([+-]?)\s*(.*?)\s*$")
UPDATE_TITLE_RE = re.compile(r"^(?:обновлени[ея]|update)(?!\w)", re.I)
UPDATE_EXACT_RE = re.compile(r"^(?:Обновление|Update) \d{2}\.\d{2}$")
UPDATE_FORM = "`> [!warning]- Update DD.MM` (`Обновление ДД.ММ`)"


def _lint_pitch_update(rep, data, body, path, leaf):
    """The one block of a pitch that is a note to the owner: what changed in the
    text since they read it, and what to watch. The owner, 2026-11-19: "a
    collapsible block with a neutral name, but visually very noticeable, at the
    top of the document". On a shared screen its title is all that shows, so the
    title holds nothing but the word and the date, the block is folded, and it
    stands where the owner's eye starts. Its text is under the same rules as the
    rest of the file: the owner may unfold it with the screen shared."""
    if not leaf.startswith("pitch") or data.get("migrated_from"):
        return
    lines = (body or "").split("\n")
    try:
        with open(path, encoding="utf-8") as fh:
            before = fh.read().count("\n") - (body or "").count("\n")
    except (OSError, UnicodeDecodeError):
        before = 0
    fence, blocks, first, titled = False, [], None, False
    for i, line in enumerate(lines):
        if line.lstrip().startswith(("```", "~~~")):
            fence = not fence
        if not fence and not titled and line.startswith("# "):
            first, titled = None, True
            continue
        if first is None and line.strip():
            first = i
        m = None if fence else CALLOUT_RE.match(line)
        if m and UPDATE_TITLE_RE.match(m.group(3)):
            blocks.append((i, m))
    for n, (i, m) in enumerate(blocks):
        said = []
        if n:
            said.append("it is the second one — one block holds the last update")
        if m.group(1).lower() != "warning" or m.group(2) != "-":
            said.append("it is not a folded `[!warning]-`")
        if not UPDATE_EXACT_RE.match(m.group(3)):
            said.append("its title says more than the word and the date, and a folded block shows its title")
        if not n and i != first:
            said.append("it is not the first thing under the heading")
        if i + 1 >= len(lines) or not lines[i + 1].lstrip().startswith(">"):
            said.append("it holds nothing — no changes, no block")
        if said:
            rep.error("line %d, the update block: %s; the form is %s"
                      % (before + i + 1, "; ".join(said), UPDATE_FORM))


def _lint_pitch_link(rep, data, path, leaf):
    """A pitch and the agenda are matched by topic NAME, never by order
    (crystal `vdm-comms-meeting-audience`). The agenda is the owner's — order,
    owners, warnings; the pitch is what the counterpart hears. A pitch lists
    in `topics:` the names of the topics it speaks; an agenda topic that is
    spoken says `pitch: true`. Both checks fire only when the field is used.

    Field case (command-center, 2026-10-01): seven agendas had no pitch, and
    the clean pitch for one meeting was assembled minutes before it began —
    out of an agenda the owner could not read aloud."""
    role = leaf[:-3].split("-")[0] if leaf.endswith(".md") else leaf
    if role not in ("pitch", "agenda") or data.get("migrated_from"):
        return
    here = os.path.dirname(os.path.abspath(path))
    siblings = {}
    try:
        names = sorted(os.listdir(here))
    except OSError:
        names = []
    for f in names:
        if f == leaf or not ROLE_RE.match(f):
            continue
        try:
            sdata, _ = fm.read(os.path.join(here, f))
        except (fm.FrontmatterError, OSError, UnicodeDecodeError):
            continue
        siblings[f] = sdata or {}
    if role == "pitch":
        known = {n for f, d in siblings.items() if not f.startswith("pitch")
                 for n in _topic_names(d)}
        if known:
            for name in _topic_names(data):
                if name not in known:
                    rep.error("pitch topic «%s» is not a topic of this meeting — the pitch "
                              "names the agenda's topics by their `name`, so the two are "
                              "matched by name, not by order" % name)
        return
    raw = data.get("topics")
    spoken = [str(t.get("name")).strip() for t in (raw if isinstance(raw, list) else [])
              if isinstance(t, dict) and t.get("pitch") is True and t.get("name")]
    if spoken:
        pitched = {n for f, d in siblings.items() if f.startswith("pitch")
                   for n in _topic_names(d)}
        for name in spoken:
            if name not in pitched:
                rep.error("topic «%s» is spoken (`pitch: true`), and no pitch*.md here "
                          "lists it in `topics:` — what is said aloud lives in the pitch, "
                          "the agenda is the owner's" % name)


def _marker_lines(path, body, markers):
    """(file line, marker) for every body line holding one of `markers` —
    case-blind, and blind to the emoji variation selector, so `⚠` and `⚠️`
    are one mark."""
    def norm(s):
        return s.replace("\ufe0f", "").casefold()
    marks = [(m, norm(m)) for m in markers if m.strip()]
    try:
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        before = text.count("\n") - body.count("\n")
    except (OSError, UnicodeDecodeError):
        before = 0
    for i, line in enumerate(body.split("\n"), before + 1):
        low = norm(line)
        hit = next((m for m, nm in marks if nm in low), None)
        if hit is not None:
            yield i, hit


def _lint_meeting_rules(rep, data, body, leaf, cfg, project_root, path=None):
    """The project's own conventions — see `comms.meeting-rules` in the module
    docstring. Each rule is off until the project names it; the floor above
    never depends on any of them."""
    rules = rules_of(cfg)
    if not rules:
        return
    role = leaf[:-3].split("-")[0] if leaf.endswith(".md") else leaf
    migrated = bool(data.get("migrated_from"))
    soft = rep.warn if migrated else rep.error
    raw_topics = data.get("topics")
    topics = [t for t in raw_topics if isinstance(t, dict)] if isinstance(raw_topics, list) else []

    def topic_label(idx, t):
        name = str(t.get("name") or "").strip()
        return "topic %d «%s»" % (idx, name) if name else "topic %d" % idx

    forbidden = _str_list(rules.get("forbidden-keys"))
    for key in forbidden:
        if key in data:
            rep.error("`%s:` is a retired key in this project (comms.meeting-rules.forbidden-keys)"
                      % key)
    for idx, t in enumerate(topics, 1):
        for key in forbidden:
            if key in t:
                rep.error("%s carries the retired key `%s:`" % (topic_label(idx, t), key))

    for key in _str_list(rules.get("required-keys")) if role != "pitch" else []:
        if key not in data:
            rep.error("no `%s:` — comms.meeting-rules.required-keys asks for it "
                      "(null and [] are fine; the key itself says the question was answered)"
                      % key)

    if rules.get("people-profiles"):
        pdir = str(cfg.get("people-dir") or "people").strip("/")

        def has_profile(value):
            slug = str(value).strip()
            return not slug or os.path.isfile(os.path.join(project_root, pdir, slug + ".md"))

        for key in ("people", "absent"):
            values = data.get(key)
            values = [values] if isinstance(values, str) else (values or [])
            for v in values if isinstance(values, list) else []:
                if v and not has_profile(v):
                    soft("`%s`: no profile %s/%s.md" % (key, pdir, str(v).strip()))
        for idx, t in enumerate(topics, 1):
            if t.get("owner") and not has_profile(t["owner"]):
                soft("%s: owner %s has no profile %s/%s.md"
                     % (topic_label(idx, t), t["owner"], pdir, str(t["owner"]).strip()))

    if role in _str_list(rules.get("topic-owner")) and not migrated:
        for idx, t in enumerate(topics, 1):
            if not t.get("owner"):
                rep.error("%s has no `owner` — every topic in %s names one "
                          "(comms.meeting-rules.topic-owner)" % (topic_label(idx, t), leaf))

    if rules.get("tail-owner"):
        for idx, t in enumerate(topics, 1):
            if not t.get("track") and not t.get("owner"):
                soft("%s is a tail (no track) with no `owner` — who holds it on their side?"
                     % topic_label(idx, t))

    limit = rules.get("max-must")
    if (role == "agenda" and not migrated and isinstance(limit, int)
            and not isinstance(limit, bool) and limit > 0):
        musts = sum(1 for t in topics if t.get("must") is True)
        if musts > limit:
            rep.error("%d topics are `must: true` — at most %d (comms.meeting-rules.max-must)"
                      % (musts, limit))

    prefix = rules.get("topic-track-line")
    if (isinstance(prefix, str) and prefix.strip() and not migrated
            and role in ("index", "prep", "agenda", "questions")):
        _lint_track_lines(rep, body, prefix.strip())

    if rules.get("covered-bool") and role == "index":
        for idx, t in enumerate(topics, 1):
            if "covered" in t and not isinstance(t["covered"], bool):
                rep.warn("%s: `covered: %s` is neither true nor false"
                         % (topic_label(idx, t), t["covered"]))

    if rules.get("unique-topics"):
        names = [str(t.get("name") or "").strip() for t in topics if t.get("name")]
        for name in sorted({n for n in names if names.count(n) > 1}):
            rep.warn("topic name «%s» repeats — a link to its section becomes ambiguous" % name)

    # Who reads the file (crystal `vdm-comms-meeting-audience`): the agenda is the
    # owner's, the pitch is the counterpart's. The words that mark either side
    # are the project's own, so both lists are.
    speech = _str_list(rules.get("speech-markers"))
    if speech and role == "agenda" and not migrated and path:
        for line, mark in _marker_lines(path, body, speech):
            rep.error("line %d carries «%s» — what is said aloud lives in pitch.md; the "
                      "agenda is the owner's (comms.meeting-rules.speech-markers)" % (line, mark))
    internal = _str_list(rules.get("internal-markers"))
    if internal and not migrated:
        if role == "pitch" and path:
            for line, mark in _marker_lines(path, body, internal):
                rep.error("line %d carries «%s» — every line of the pitch is read to the "
                          "counterpart as it stands; the internal goes to agenda.md or "
                          "prep.md (comms.meeting-rules.internal-markers)" % (line, mark))
        marks = [(m, m.replace("\ufe0f", "").casefold()) for m in internal if m.strip()]
        for name in _topic_names(data):
            low = name.replace("\ufe0f", "").casefold()
            hit = next((m for m, nm in marks if nm in low), None)
            if hit is not None:
                rep.error("topic name «%s» carries «%s» — a topic's name is its anchor and "
                          "the record's heading, which the counterpart may read; name the "
                          "subject (comms.meeting-rules.internal-markers)" % (name, hit))


def _lint_track_lines(rep, body, prefix):
    """Under every `## Topic N. …` heading the first non-empty line starts with
    `prefix` and names where the topic lives: a link, or the word for a tail."""
    lines = (body or "").split("\n")
    fence = False
    for i, line in enumerate(lines):
        if line.lstrip().startswith(("```", "~~~")):
            fence = not fence
            continue
        if fence:
            continue
        m = TOPIC_HEAD_RE.match(line)
        if not m:
            continue
        following = next((x.strip() for x in lines[i + 1:] if x.strip()), None)
        heading = m.group(1)
        if following is None or not following.startswith(prefix):
            rep.error("under «## %s» the first line is not «%s …»" % (heading, prefix))
        elif ("[[" not in following and "](" not in following
              and not any(w in following.lower() for w in TAIL_WORDS)):
            rep.error("«## %s»: the «%s» line names neither a track link nor a tail"
                      % (heading, prefix))


def topic_lines_rule(cfg):
    """`comms.meeting-rules.topic-lines` → (lines, since, problem). Off (lines
    None) until named; named in a form that cannot be read it is a problem to
    say, since a rule skipped in silence is taken for one that passed."""
    raw = rules_of(cfg).get("topic-lines")
    if raw in (None, False):
        return None, None, None
    wanted = [s.strip() for s in _str_list(raw.get("lines")) if s.strip()] if isinstance(raw, dict) else []
    if not wanted:
        return [], None, ("comms.meeting-rules.topic-lines is not {\"lines\": [\"**Where from.**\", …], "
                          "\"since\": \"YYYY-MM-DD\"} — the rule is not applied until it is")
    if raw.get("since") in (None, ""):
        return wanted, None, None
    s = str(raw["since"]).strip()
    try:
        return wanted, datetime.date.fromisoformat(s if DATE_RE.match(s) else ""), None
    except ValueError:
        return wanted, None, ("comms.meeting-rules.topic-lines.since is %r, not a date (YYYY-MM-DD) — the "
                              "rule is not applied until it is" % s)


def _topic_bodies(body):
    """(heading, [lines]) of every `## Topic N. …` section, up to the next
    heading of its level or higher; comments and fenced code left out."""
    out, fence = [], False
    for _, line in _uncommented((body or "").split("\n"), 0, None):
        if line.lstrip().startswith(("```", "~~~")):
            fence = not fence
            continue
        if fence:
            continue
        topic = TOPIC_HEAD_RE.match(line)
        level = HEADING_LEVEL_RE.match(line)
        if topic:
            out.append((topic.group(1), []))
        elif level and len(level.group(1)) <= 2:
            out.append((None, []))
        elif out:
            out[-1][1].append(line.strip())
    return [(head, lines) for head, lines in out if head]


def _says_something(prefix, text):
    """Whether `text`, what follows `prefix` in its paragraph, is more than the
    template's `<…>`. A prefix may stop inside the bold (`**What we need`): the
    label then runs to the closing `**`, and a name left open in it is a
    placeholder too."""
    if prefix.count("**") % 2 and "**" in text:
        label, text = text.split("**", 1)
        if "<" in label:
            return False
    text = text.lstrip(" \t.:—–-")
    return bool(text) and not (text.startswith("<") and not text.startswith(("<http://", "<https://")))


def _lint_topic_lines(rep, data, body, leaf, held, cfg):
    """`comms.meeting-rules.topic-lines`: every topic of the agenda says where it
    comes from and what is needed, in the project's own labels (crystal
    `agenda-topic-backstory`). Field case (an HQ, 2026-12-21): the owner went
    through a call by an agenda that kept the contract, held ready phrases, and
    said neither; a question back had no answer.

    Only a meeting ahead: the lines serve the one who goes in, and added
    afterwards they falsify what was brought. A skeleton is a list of topics a
    week ahead — it is warned, since an error there would ask for an invented
    background; a stale skeleton is the ladder's to name."""
    if leaf != "agenda.md" or data.get("migrated_from"):
        return
    wanted, since, problem = topic_lines_rule(cfg)
    if wanted is None:
        return
    if problem:
        rep.warn(problem)
        return
    if since is not None and held < since:
        return
    say = rep.warn if str(data.get("prepared")).strip() == "skeleton" else rep.error
    topics = _topic_bodies(body)
    if not topics and _topic_names(data) and not cfg.get("topic-sections"):
        say("topics are declared and the body has no «## Topic N. <name>» section — "
            "comms.meeting-rules.topic-lines has nothing to read")
    for head, lines in topics:
        missing = []
        for prefix in wanted:
            found = False
            for i, line in enumerate(lines):
                if not line.startswith(prefix):
                    continue
                # The paragraph: its text may be wrapped under the label.
                rest = [line[len(prefix):]]
                for more in lines[i + 1:]:
                    if not more or more.startswith(tuple(wanted)):
                        break
                    rest.append(more)
                found = found or _says_something(prefix, " ".join(rest))
            if not found:
                missing.append("«%s»" % prefix)
        if missing:
            say("«## %s» has no line with text of its own: %s — the owner could not answer a question "
                "about it (comms.meeting-rules.topic-lines; a template's `<…>` is not text)"
                % (head, ", ".join(missing)))


def _lint_topic_sections(rep, data, body):
    topics = [t for t in (data.get("topics") or []) if isinstance(t, dict)]
    if not topics:
        return
    heads = re.findall(r"^##\s+(?:Тема|Topic)\s+(\d+)\.\s*(.+?)\s*$", body, re.M)
    if len(heads) != len(topics):
        rep.error("body has %d topic section(s) but frontmatter declares %d"
                  % (len(heads), len(topics)))
        return
    for (num, name), topic in zip(heads, topics):
        want = str(topic.get("name") or "").strip()
        if want and name.strip() != want:
            rep.error("topic section %s is titled %r, frontmatter says %r"
                      % (num, name.strip(), want))


def iter_tree(project_root, cfg):
    base = os.path.join(project_root, cfg["meetings-dir"])
    if not os.path.isdir(base):
        return
    for entry in sorted(os.listdir(base)):
        full = os.path.join(base, entry)
        if os.path.isfile(full) and entry.endswith(".md"):
            yield full
        elif os.path.isdir(full):
            for leaf in sorted(os.listdir(full)):
                if leaf.endswith(".md"):
                    yield os.path.join(full, leaf)


def print_contract():
    import comms_people  # noqa: E402 — same directory
    print("# comms contract — the floor, derived from three repositories")
    print("config\tmeetings-dir\tdefault: meetings")
    print("config\ttrack-roots\tdefault: any first segment accepted")
    print("config\tseries\tdefault: membership unchecked")
    print("config\ttopic-sections\tdefault: false (body not checked)")
    for t in KNOWN_TYPES:
        print("type\t%s" % t)
    print("layout\t<meetings-dir>/<YYYY-MM-DD>-<slug>/<role>.md")
    print("role\tindex | prep | agenda | pitch[-vN] | questions")
    print("role\tquestions: our questions to a meeting — one the owner only reads, or whose presence is not known")
    print("key\tpresence: attend | read, in any role file — the owner's word on whether they go; no key — not known; "
          "the record's word wins over the files written before it")
    print("key\torganizer: who runs the meeting, free text, when it is not the owner — its agenda.md is then our "
          "questions, and `must` our importance, not an order")
    print("error\t`presence:` with another value — and such a meeting is treated as any other")
    print("error\ttwo files of a meeting not yet held that disagree on `presence:`")
    print("error\tagenda.md or pitch*.md in a meeting ahead, not yet held, with `presence: read`")
    print("warning\t`organizer:` true or false")
    print("error\tmissing type")
    print("error\tmissing or unparseable date")
    print("error\tdate disagrees with directory")
    print("error\tindex.md missing for a PAST meeting that is not cancelled")
    print("key\tcancelled: <YYYY-MM-DD> — <why>, in any role file: the meeting did not take place; moved — the reason "
          "names the new directory")
    print("error\t`cancelled:` with no date, a date ahead of today or no reason — and such a meeting counts as held; "
          "`canceled:`")
    print("warning\ta cancelled meeting with a transcript")
    print("error\tseries not in declared list")
    print("error\ttrack root not configured")
    print("error\ttrack resolves to neither <p>/ nor <p>.md")
    print("error\ttopic track not in tracks")
    print("error\tseries file slug disagrees with its file name")
    print("warning\tunknown type")
    print("warning\tseries file missing")
    print("key\tdate_ok: [\"<YYYY-MM-DD>[..<YYYY-MM-DD>] — <why>\"] in a role file, a letter or any file of the project "
          "outside comms/ — the date stands although a holiday or an absence falls on it: in a letter for that letter, "
          "elsewhere for every letter of the project")
    print("error\t`date_ok:` with no date or no reason — and it clears nothing")
    print("write\ta meeting put on a day, or a draft that names one: the public holiday, the observance, the owner's "
          "absence and the people's on it, from the access layer's `day` — new dates only, never holds the write; what "
          "could not be asked is said as \"not checked\" (comms.date-check, comms.holiday-countries)")
    print("warning\ttopic without track and without tail")
    print("error\t`prepared:` in agenda.md, when present, is not skeleton | draft | approved")
    print("error\ta pitch of a meeting not yet held with a `tracks:` value, or a link into the project (an embedded image, an outside URL and an anchor are fine)")
    print("error\tthe update block of a pitch of a meeting not yet held — a callout titled Update / Обновление — that is not "
          "%s, first under the heading, one, with something in it" % UPDATE_FORM)
    print("error\ta pitch's `topics:` name that no other role file of the meeting declares")
    print("error\tan agenda topic with `pitch: true` that no pitch*.md lists in `topics:`")
    print("never\tbody of a series file")
    print("# opt-in, comms.meeting-rules — a project's own conventions, off until named")
    print("rule\tforbidden-keys [keys]\terror: a retired key in a meeting file or a topic")
    print("rule\tpeople-profiles true\terror: people / absent / topics[].owner without <people-dir>/<slug>.md")
    print("rule\tpeople-profiles true\twarning: a series file's counterparts without <people-dir>/<slug>.md")
    print("rule\ttopic-owner [roles]\terror: a topic without owner in these role files")
    print("rule\ttail-owner true\terror: a topic with no track and no owner")
    print("rule\tmax-must N\terror: more than N `must: true` topics in agenda.md")
    print("rule\ttopic-track-line \"> …\"\terror: a topic section not opening with that line + a link or tail")
    print("rule\tseries-slug true\terror: a series file without `slug:`")
    print("rule\tcovered-bool true\twarning: `covered:` in index.md neither true nor false")
    print("rule\tpromises {heading, since, none}\twarning: index.md of a meeting held on or after `since` "
          "with a transcript and no `heading` section; an empty section; a line in it that is neither "
          "a list item nor starts with `none` (default «%s»); an item with no `#^id` link to a checkbox "
          "in a file the pending summary reads — open or closed" % PROMISE_DEFAULT_NONE)
    print("rule\tdeferrals {column, limit}\twarning: a cell of that column in a series file that opens with no number "
          "(empty and — are 0); the pending summary lists the topics at the limit (default 3)")
    print("rule\ttopic-lines {lines, since}\terror: a topic section of agenda.md, meeting ahead and on or after "
          "`since`, without one of these lines or with a template's `<…>` for its text; a warning at `prepared: skeleton`")
    print("rule\tunclear {heading, since}\twarning: index.md of a meeting held on or after `since` with a list "
          "line under `heading` that is not a checkbox — the pending summary lists the open ones at session start")
    print("rule\toutside-speaker true\twarning: a line of index.md where someone with a profile, not in `people:`, "
          "«сказал / говорит / сообщил» or is the one of «по словам / со слов», with no timecode, date or link in it; "
          "silent when any participant's surname cannot be read from their profile")
    print("rule\tunique-topics true\twarning: a topic name that repeats")
    print("rule\trequired-keys [keys]\terror: a key absent from a meeting file (null and [] allowed); never asked of a pitch")
    print("rule\tspeech-markers [marks]\terror: a line of agenda.md holding one — speech lives in pitch.md")
    print("rule\tinternal-markers [marks]\terror: a line of pitch.md, or a topic name, holding one")
    print("relax\tmigrated_from\tauthoring rules skip it; people-profiles and tail-owner only warn")
    print("# outgoing letters — */comms/*-out.md, not yet sent, that attach something")
    print("letter\tattachments: in frontmatter without a `## 📎 …` section\terror")
    print("letter\ta 📎 section with no `- [ ]` items, or an item that is not a link\terror")
    print("letter\tthe first link of a 📎 item leading to a file that does not exist — a markdown link from the letter's folder; a wikilink from the letter's folder, then the project root, as written and with `.md`\terror")
    print("letter\tthe first link of a 📎 item leading to a folder\terror")
    print("letter\ta line of the 📎 section meant as an item and not one: `- [х]` with a Cyrillic letter, `- []`, `- [[file]]`\terror")
    print("letter\tthe first separator inside a `<!-- -->` comment\terror")
    print("letter\ta key a letter is read by (%s) in quotes, repeated, or — %s — with its value on the lines below\terror"
          % (", ".join(lettermod.READ_KEYS), ", ".join(lettermod.SCALAR_KEYS)))
    print("letter\tthe first link of a 📎 item leading to a file outside the project, links followed\terror")
    print("letter\tthe first link of a 📎 item with a scheme other than http or https\terror")
    print("letter\ta 📎 heading below the separator — the section is read above it\terror")
    print("letter\ta non-empty `attachments:` that names other files than the 📎 items, compared by where they resolve\terror")
    print("# outgoing drafts — `draft: true` or `sent: false`, form per `channel:` (comms.letter-form)")
    print("config\tletter-form\tdefault: {\"email\": [\"subject\"]}; `*` applies to every draft")
    print("draft\tchannel: first word, lowercase — `SMS (to Anna)` is sms")
    print("draft\tchannel element: no `channel:` in the frontmatter\terror")
    print("draft\tsubject element: no `**Subject**:` line before the separator\terror")
    print("draft\tsubject element: `**Subject**:` hidden inside the `>` header\terror")
    print("draft\tseparator element: no `---`, or nothing after it\terror")
    print("draft\tgoal element: no `goal:` in the frontmatter, or an empty one (any YAML form)\terror")
    print("draft\tknown element: a question in the text, no `**What we know**` / `**Знаем сами**` line above the separator\twarning")
    print("draft\trests-on element: no `**Rests on:**` / `**Держится на:**` (or `**Проверка**`) line above the separator, an empty one, or one with a word of a guess\twarning")
    print("draft\treviewed element: no `reviewed:` — a date and what was done with the remarks, or `skip — why`\twarning")
    print("draft\tinitiative: present and empty, a date alone, or not a text — %s; no key is no finding\terror"
          % initiativemod.FORM)
    print("draft\t`register:` (or comms.register) not one of %s\terror" % ", ".join(cfgmod.REGISTERS))
    print("draft\t`channel:` + a draft marker outside comms/ — not tracked there\terror")
    print("config\tmarkdown-channels\tdefault: [\"intercom\", \"gitlab\"]; a project's list is added to it")
    print("draft\ta hard-wrapped paragraph after the separator, channel not in comms.markdown-channels\terror")
    print("draft\tmarkup the channel does not show, after the separator — email: `#` headings, backquotes, links not "
          "to a web address, wikilinks, `__…__`, `~~…~~`, tables, tags but a paired <span> / <mark>; telegram, sms: "
          "any markup; zulip: `__…__`; another channel is not judged\terror")
    print("draft\temail that greets one person, speaks to nobody else by name and holds more in `to:` — silent with "
          "`asks:` in the frontmatter (`asks: none — <why>`)\twarning")
    print("draft\t«от нас … вопрос / просьба», «мы … проверили / не нашли», «мы бы» after the separator, any channel but "
          "intercom — silent with a `**«Мы» — это:** <who>` line above it\twarning")
    print("# people profiles — <people-dir>/**.md that carry `away:`")
    print("profile\taway: a block list — `from` + `to`, or `on`, dates YYYY-MM-DD; `kind` one of %s; `what`, "
          "`source` for the HQ alone; another form, key or kind, an end before the start\terror"
          % ", ".join(comms_people.AWAY_KINDS))
    print("profile\taway: an absence with no `source`\twarning")
    print("never\ta letter already sent (`sent:`) — history is not refitted")


def _payload():
    try:
        data = json.loads(sys.stdin.read())
    except ValueError:
        return {}
    return data if isinstance(data, dict) else {}


def _named_days(path, cfg, root, payload):
    """What falls on the days this write names (comms_day.py): the day of a meeting
    ahead, the dates in the text a draft sends. `payload` — the hook's; empty, every
    date counts as new. A letter to an agent names dates as facts, not as offers."""
    try:
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
    except (OSError, UnicodeDecodeError):
        return []
    kind, _, leaf = _classify(os.path.relpath(os.path.abspath(path), root), cfg["meetings-dir"])
    if kind == "in-meeting-dir" and ROLE_RE.match(leaf):
        what = "meeting"
    else:
        declared = _declared_letter(path)
        if declared is None or not declared[1] or declared[0] == "intercom":
            return []
        what = "letter"
    import comms_day  # noqa: E402 — same directory; asked only where a day can be named
    was = comms_day.before(payload, text) if payload else ""
    return comms_day.findings(path, what, text, was, cfg, root)


def main(argv):
    ap = argparse.ArgumentParser(add_help=False)
    ap.add_argument("files", nargs="*")
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--quiet", action="store_true")
    ap.add_argument("--print-contract", action="store_true")
    # The two ways to have the days a file names checked (comms_day.py): the hook, with
    # its payload on stdin, asks about the new ones; by hand, about every one. Without
    # them nothing is asked: the tree is linted as a whole, a call a file.
    ap.add_argument("--written", action="store_true")
    ap.add_argument("--dates", action="store_true")
    ap.add_argument("--project-root", default=None)
    args = ap.parse_args(argv)

    if args.print_contract:
        print_contract()
        return 0

    root = args.project_root
    if root is None:
        probe = args.files[0] if args.files else os.getcwd()
        root = project_root_of(probe)
    root = os.path.abspath(root)

    cfg, cfg_err = cfgmod.load(root)
    if cfg_err:
        print("✖ %s" % cfg_err, file=sys.stderr)
        return 1
    if cfg.get("enabled") is False:
        return 0

    targets = list(args.files)
    if args.all:
        targets = list(iter_tree(root, cfg))
    if not targets:
        return 0

    payload = _payload() if args.written else {}
    failures = 0
    for path in targets:
        if not os.path.isfile(path):
            continue
        rep = lint_file(path, cfg, root)
        rel = os.path.relpath(os.path.abspath(path), root)
        if rep is None:
            # Named on the command line and outside the meetings tree: say so.
            # An empty answer here read as "checked, clean" in the field.
            if not args.quiet:
                print("%s: skipped (not under the meetings contract — outside %s/ and "
                      "not an outgoing letter)" % (rel, cfg["meetings-dir"]))
            continue
        named = _named_days(path, cfg, root, payload) if args.written or args.dates else []
        for msg in named:       # first: a date on a holiday is the one line not to be missed
            print("⚠ %s: %s" % (rel, msg))
        for msg in rep.errors:
            print("✖ %s: %s" % (rel, msg))
        for msg in rep.warnings:
            print("⚠ %s: %s" % (rel, msg))
        if rep.errors:
            failures += 1
        elif not rep.warnings and not named and not args.quiet:
            if rep.skipped:
                print("%s: skipped (%s)" % (rel, rep.skipped))
            else:
                print("%s: ok" % rel)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
