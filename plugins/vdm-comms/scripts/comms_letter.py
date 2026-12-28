#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""comms_letter — one reading of an outgoing letter's file.

A letter's file is read by more than one tool: the linter, at every write, and
whoever turns the file into the thing that goes out — the access layer building
a mail draft from it. Each of them reading the file its own way is how a letter
left with another set of files than its sender saw (field reports of the access
layer, 2026-11-03 and 2026-11-06): the draft was built from `attachments:` in
the frontmatter, the person sending looked at the 📎 section, and nothing
compared the two; the subject was looked for in the frontmatter, where two HQs
of three do not write it. So the reading is here once, and both callers take
it: `comms-lint.py` for its findings, `comms-letter.py --json` for the letter.

WHERE EACH PART IS READ (crystal `comms-letter-file-reader`, DL #2 and #3;
`comms-attachments-from-paperclip`, DL #2–#4):

  * **recipients** — the frontmatter: `to:` (or `person:` where a project
    names the recipient so and writes no `to:`), `cc:`, `bcc:`. A value is a
    slug of `people/`, a wikilink to a profile, an address, or a name with an
    address. The `**To:** … · **Cc:** …` line of the body is for the person
    reading the draft and is written as they speak — a surname, «the adults on
    the trip» — so it is handed over as written and never resolved. A role the
    line fills and the frontmatter lacks is a problem: taken from the
    frontmatter alone, the copy would be dropped without a word.
  * **subject** — `subject:` of the frontmatter, else the `**Subject**:` /
    `**Тема**:` line above the separator. Both, and different: a problem, and
    no subject is picked.
  * **text** — what lies below the first separator, to the end of the file;
    the whole body when there is none. The cut is `comms_unwrap.outgoing`, the
    one the wrapped-paragraph check and `intercom send --body` make. A body
    with no separator that opens with service lines — the `# →` heading, a
    subject or recipients line — is a problem: they would go out as text.
  * **attachments** — the 📎 section: one checkbox per file, and the FIRST link
    of an item is the file. Whatever follows it in the item is context — the
    note a sheet was made from (128 of 388 items of one HQ carry such a second
    link). `attachments:` in the frontmatter is optional; non-empty, it names
    the same files, or the letter is refused.

HOW A LINK OF A 📎 ITEM IS RESOLVED:

  * a markdown link — from the letter's folder, as it clicks;
  * a wikilink — from the letter's folder, then from the project root; as
    written, then with `.md` added (Obsidian writes a note without it). Not
    searched for by bare name across the tree: none of the 519 wikilinks in
    the 📎 sections of three HQs is one (2026-12-24), a walk of the tree at
    every write is the cost a gate must not have, and two files of one name
    would make the answer a guess;
  * either one must lead to a FILE. A folder passed the old `exists` check;
  * and to a file of the PROJECT, judged by where it really lies, links
    followed. A link is all it takes to name a file, and the caller attaches
    what it is handed: one that leaves the project would put any file of the
    machine into a letter. In the field none does (395 of 395, 2026-12-24);
  * a link outward is `http` or `https`; any other scheme is an error;
  * the section is read above the first separator — in the field it stands
    there in 210 letters of 210. Below it lies the text that goes out;
  * what a Markdown view does not show as an item is not one: a heading or an
    item inside `<!-- -->` or a code block neither opens the section nor
    attaches. The separator is another matter: the cut is shared
    (`comms_unwrap.outgoing`, `intercom send --body`, the access layer) and
    knows no comments, so a rule inside one cuts the text there — which is
    named (`separator_inside`), not cut differently;
  * a line meant as an item and not written as one — `- [х]` with a Cyrillic
    letter, `- []`, `- [[file]]` with no box — is named: skipped, it would
    leave the letter one file short without a word.

Stdlib only, like the rest of the plugin.
"""
from __future__ import annotations

import email.utils
import json
import os
import re
import sys
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import comms_config as cfgmod  # noqa: E402
import comms_frontmatter as fm  # noqa: E402
import comms_unwrap as unwrapmod  # noqa: E402

HEADING_ANY_RE = re.compile(r"^#{1,6}\s")
ATTACH_HEAD_RE = re.compile(r"^#{1,6}\s*📎")
CHECK_ITEM_RE = re.compile(r"^\s*[-*]\s+\[([ xX])\]\s+(.*)$")
# A box that is not `- [ ]` / `- [x]`: another mark, none, no blank after it,
# another bullet or none. `[name](path)` and `[ref]: url` are no boxes.
BOX_RE = re.compile(r"^(\s*)(?:>\s*)*(?:(?:[-*+]|\d+[.)])\s*)?\[\s*([^\[\]\s]?)\s*\](?![(:])\s*(\S.*)$")
BOX_MARKS = ("", "x", "X", "х", "Х", "v", "V", "✓", "✔", "✅", "+")  # the second pair is Cyrillic
BARE_ITEM_RE = re.compile(r"^(\s*)(?:[-*+]|\d+[.)])\s*!?(\[.*)$")
FENCE_RE = re.compile(r"^\s*(`{3,}(?=[^`]*$)|~{3,})(.*)$")
COMMENT_OPEN_RE = re.compile(r"`[^`]*`|(<!--)")
# A wikilink or a markdown link, whichever comes first in the line.
LINK_RE = re.compile(r"\[\[([^\]]+)\]\]|\[([^\]]*)\]\(\s*<?([^)>]+?)>?\s*\)")
SCHEME_RE = re.compile(r"^[a-z][a-z0-9+.-]*:", re.I)
SEPARATOR_RE = unwrapmod.SEPARATOR_RE
HEADING_TO_RE = re.compile(r"^#\s+→")
SUBJECT_LINE_RE = re.compile(r"^\*\*(?:Subject|Тема)\*\*:\s*(\S.*?)\s*$")
RECIPIENTS_RE = re.compile(r"^\s*(>\s*)?\*\*(to|кому)(:\*\*|\*\*:)", re.I)
RCPT_PART_RE = re.compile(r"\*\*(to|кому|cc|копия|bcc|скрытая копия|скрытая)(?::\*\*|\*\*:)\s*([^·]*)", re.I)
RCPT_ROLE = {"to": "to", "кому": "to", "cc": "cc", "копия": "cc",
             "bcc": "bcc", "скрытая копия": "bcc", "скрытая": "bcc"}
DASHES = ("", "—", "–", "-")
SLUG_RE = re.compile(r"^[A-Za-z0-9][\w.-]*$")
WIKI_ONLY_RE = re.compile(r"^\[\[([^\]]+)\]\]$")

WIKI_HOW = ("a wikilink is looked up from the letter's folder, then from the project root, as "
            "written and with `.md` added; a bare name is not searched for across the tree, so "
            "write the path")
ONE_FILE = "an item leads to one file; give each file its own item"
WEB_SCHEMES = ("http", "https")
OWN_FILES = ("a letter attaches files of its own project, and whoever builds the draft takes the "
             "file from where the link really leads: copy the file in next to the letter")


class NotALetter(Exception):
    """The file cannot be read as a letter at all — there is nothing to hand over."""


# --- the 📎 section ----------------------------------------------------------

def visible(lines):
    """`lines` as a Markdown view shows them: a comment cut out of its line, a
    line of a code block None. Same length, so an index means the same line. A
    comment never closed hides the rest when it opens its line, as CommonMark
    has it, and is plain text otherwise."""
    out, fence, inside = [], None, False
    for i, line in enumerate(lines):
        if fence:
            m = FENCE_RE.match(line)
            if m and m.group(1).startswith(fence) and not m.group(2).strip():
                fence = None
            out.append(None)
            continue
        if not inside:
            m = FENCE_RE.match(line)
            if m:
                fence = m.group(1)
                out.append(None)
                continue
        shown, rest = "", line
        while rest:
            if inside:
                _, closed, rest = rest.partition("-->")
                inside = not closed
                continue
            m = next((m for m in COMMENT_OPEN_RE.finditer(rest) if m.group(1)), None)
            if m is None or not ("-->" in rest[m.end():] or not (shown + rest[:m.start()]).strip()
                                 or any("-->" in later for later in lines[i + 1:])):
                shown += rest
                break
            shown, rest, inside = shown + rest[:m.start()], rest[m.end():], True
        out.append(shown)
    return out


def _odd_item(line, item_indent):
    """Whether a line of the 📎 section was meant as an item and is not one.
    `item_indent` — the indent of the item above, None when there is none: a
    link nested under an item is its context. A line of prose, a bullet with
    words before its link included, is an explanation; so is a web address with
    no box — it attaches nothing either way."""
    m = BOX_RE.match(line)
    if m and (m.group(2) in BOX_MARKS or LINK_RE.match(m.group(3))):
        return True
    m = BARE_ITEM_RE.match(line)
    link = LINK_RE.match(m.group(2)) if m else None
    if not link or (item_indent is not None and len(m.group(1)) > item_indent):
        return False
    return link.group(1) is not None or not SCHEME_RE.match(link.group(3))


def attachment_section(body):
    """(has_section, items, odd): the checkbox lines under a heading that
    carries 📎, each `(checked, text)`, and the lines meant as one (`_odd_item`)
    as written. Another heading closes the section.

    Read ABOVE the first separator: below it lies the text that goes out, and
    a text may quote anything — a 📎 heading and a checkbox from a letter that
    came must not name the files this one attaches. With no separator the whole
    body is read, as it always was."""
    has_section, in_section, items, odd, indent = False, False, [], [], None
    lines = body.split("\n")
    for raw, line in zip(lines, visible(lines)):
        if SEPARATOR_RE.match(raw):
            break
        if line is None:
            continue
        if HEADING_ANY_RE.match(line):
            in_section = bool(ATTACH_HEAD_RE.match(line))
            has_section = has_section or in_section
            continue
        if in_section:
            m = CHECK_ITEM_RE.match(line)
            if m:
                items.append((m.group(1) != " ", m.group(2)))
            elif _odd_item(line, indent):
                odd.append(line.strip())
            else:
                continue
            indent = len(line) - len(line.lstrip())
    return has_section, items, odd


def attachment_heading_in_text(body):
    """Whether a 📎 heading lies below the first separator — in the text."""
    below = False
    lines = body.split("\n")
    for raw, line in zip(lines, visible(lines)):
        if not below:
            below = bool(SEPARATOR_RE.match(raw))
        elif line and ATTACH_HEAD_RE.match(line):
            return True
    return False


def resolve_wikilink(target, letter_dir, project_root):
    """(path, fault) of a wikilink's target, anchor and alias already cut.
    fault: None, "folder" or "missing"."""
    rel = target.strip().lstrip("/")
    bases = (letter_dir, project_root)
    if rel:
        for suffix in ("", ".md"):
            for base in bases:
                cand = os.path.normpath(os.path.join(base, rel + suffix))
                if os.path.isfile(cand):
                    return cand, None
        for base in bases:
            cand = os.path.normpath(os.path.join(base, rel))
            if os.path.isdir(cand):
                return cand, "folder"
    return os.path.normpath(os.path.join(project_root, rel)), "missing"


def resolve_item(text, letter_dir, project_root):
    """What one 📎 item attaches — its FIRST link.

    → {"kind": "md" | "wiki" | "url" | None, "written", "name", "path", "fault"};
    fault: None, "no-link", "missing" or "folder". `path` is absolute; for a file
    that is not there it is where the link points, so two lists can still be
    compared."""
    m = LINK_RE.search(text)
    if not m:
        return {"kind": None, "written": text, "name": None, "path": None, "fault": "no-link"}
    if m.group(1) is not None:
        inner = m.group(1)
        target, _, alias = inner.partition("|")
        target = target.split("#", 1)[0]
        path, fault = resolve_wikilink(target, letter_dir, project_root)
        name = alias.strip() or os.path.basename(path)
        return {"kind": "wiki", "written": "[[%s]]" % inner, "name": name, "path": path, "fault": fault}
    label, target = m.group(2), m.group(3)
    if SCHEME_RE.match(target):
        # A web address is somebody else's to keep alive. Any other scheme is a
        # file named past the check of where it lies (`file:` is a path in
        # another spelling), and a caller that follows what it is handed would
        # fetch it.
        web = target.split(":", 1)[0].lower() in WEB_SCHEMES
        return {"kind": "url", "written": target, "name": label.strip() or target, "path": None,
                "fault": None if web else "scheme"}
    local = urllib.parse.unquote(target.split("#", 1)[0])
    path = os.path.normpath(os.path.join(letter_dir, local))
    fault = None if local and os.path.isfile(path) else "folder" if local and os.path.isdir(path) else "missing"
    return {"kind": "md", "written": target, "name": label.strip() or os.path.basename(path),
            "path": path, "fault": fault}


def _declared(fm_text):
    """(values, fault) of `attachments:` — the key read by its own lines, so a
    shape the parser refuses elsewhere in the frontmatter does not hide it."""
    if not fm_text.strip():
        return [], None
    try:
        _found, value = fm.key(fm_text, "attachments")
    except fm.FrontmatterError as exc:
        return [], str(exc)
    if isinstance(value, (str, int, float)) and not isinstance(value, bool):
        value = [value]
    if not isinstance(value, list):
        return [], None
    return [str(v).strip() for v in value if v not in (None, "", False, True) and str(v).strip()], None


def _declared_path(written, letter_dir, project_root, item_paths):
    """Where a value of `attachments:` points. The access layer reads the key
    from the project root; one HQ wrote it from the letter's folder (9 values
    of 11, 2026-12-24) — so both are tried, the root first."""
    m = WIKI_ONLY_RE.match(written)
    if m:
        return resolve_wikilink(m.group(1).partition("|")[0].split("#", 1)[0], letter_dir, project_root)[0]
    from_root = os.path.normpath(os.path.join(project_root, written))
    beside = os.path.normpath(os.path.join(letter_dir, written))
    for cand in (from_root, beside):
        if os.path.isfile(cand):
            return cand
    return beside if beside in item_paths else from_root


def _inside(path, project_root):
    """Whether the file at `path` really lies in the project, links followed."""
    root, real = os.path.realpath(project_root), os.path.realpath(path)
    try:
        return real != root and os.path.commonpath([root, real]) == root
    except ValueError:  # another drive
        return False


def _shown(path, project_root):
    rel = os.path.relpath(path, project_root)
    return (path if rel.startswith("..") else rel).replace(os.sep, "/")


def attachments(fm_text, body, letter_dir, project_root):
    """The letter's attachments, read once for every caller.

    → {"section": bool, "declared": int, "files": [...], "links": [...],
       "errors": [str]} — `files` are the items that lead to a file on disk,
    `{"path" (absolute), "name", "checked"}`; `links` the items that are a URL;
    `errors` what makes the two lists unfit to send, worded for whoever wrote
    the letter. A letter with no section and no `attachments:` has none of it."""
    declared, fault = _declared(fm_text)
    has_section, raw, odd = attachment_section(body)
    out = {"section": has_section, "declared": len(declared), "files": [], "links": [], "errors": []}
    if fault:
        out["errors"].append("`attachments:` in the frontmatter cannot be read (%s) — and the files a "
                             "letter attaches are compared with it" % fault)
    if attachment_heading_in_text(body):
        out["errors"].append("a 📎 heading lies below the separator — there it is part of the text that "
                             "goes out, and its items attach nothing: the section belongs above the "
                             "separator, before the text")
    if declared and not has_section:
        out["errors"].append(
            "`attachments:` names %d file(s), but the body has no `## 📎 …` section — "
            "the person sending the letter reads the body, not the frontmatter, and so does "
            "whoever builds the draft: one "
            "`- [ ] [<name the file goes out under>](attachments/<file>) — what it is and "
            "why now` per file, before the letter text" % len(declared))
        return out
    if not has_section:
        return out
    for line in odd:
        out["errors"].append("a line of the 📎 section is not an item, and the file it names would not be "
                             "attached: %r — an item is `- [ ] [name](path)`, the box with a blank or a Latin "
                             "x; an explanation puts its words before the link" % line[:80])
    if not raw and not odd:
        out["errors"].append("the 📎 section has no `- [ ]` items — one checkbox per file to attach")
        return out
    item_paths = []
    for checked, text in raw:
        item = resolve_item(text, letter_dir, project_root)
        if item["fault"] == "no-link":
            out["errors"].append("a 📎 item is not a link to the file: %r — a path in backticks does "
                                 "not open" % text[:80])
            continue
        if item["fault"] == "scheme":
            out["errors"].append("a 📎 item links %s, which is neither a file of the project nor a web "
                                 "address — a file is linked by its path, a page by http(s)" % item["written"])
            continue
        if item["kind"] == "url":
            out["links"].append({"url": item["written"], "name": item["name"], "checked": checked})
            continue
        item_paths.append(item["path"])
        if item["fault"] is None and not _inside(item["path"], project_root):
            # Judged by where the file really lies: a link inside the project
            # that leads out of it names a file of the machine, not of the project.
            out["errors"].append("a 📎 item links %s, which lies outside the project — %s"
                                 % (item["written"], OWN_FILES))
        elif item["fault"] == "folder":
            out["errors"].append("a 📎 item links %s, which is a folder — %s" % (item["written"], ONE_FILE))
        elif item["fault"] == "missing" and item["kind"] == "wiki":
            out["errors"].append("a 📎 item links %s, which does not exist — %s" % (item["written"], WIKI_HOW))
        elif item["fault"] == "missing":
            out["errors"].append("a 📎 item links %s, which does not exist next to the letter"
                                 % item["written"])
        else:
            out["files"].append({"path": item["path"], "name": item["name"], "checked": checked})
    if declared:
        real = os.path.realpath
        in_section = {real(p) for p in item_paths}
        named = {real(_declared_path(w, letter_dir, project_root, item_paths)) for w in declared}
        only_fm, only_section = sorted(named - in_section), sorted(in_section - named)
        if only_fm or only_section:
            root = real(project_root)
            parts = []
            if only_fm:
                parts.append("only in `attachments:`: %s" % ", ".join(_shown(p, root) for p in only_fm))
            if only_section:
                parts.append("only in 📎: %s" % ", ".join(_shown(p, root) for p in only_section))
            out["errors"].append(
                "`attachments:` in the frontmatter and the 📎 section name different files — %s. "
                "The section is what goes out, its first link per item: make the frontmatter name "
                "the same files, or drop the key" % "; ".join(parts))
    return out


# --- the whole letter --------------------------------------------------------

# Read from the key's own line. `draft:` is too, and is not here: one HQ keeps
# under it a record of the mail draft, a mapping, and YAML makes no "true" of it.
SCALAR_KEYS = ("sent", "channel")
READ_KEYS = SCALAR_KEYS + ("draft", "to", "person", "cc", "bcc", "subject", "attachments")
MISREAD = {
    "quoted": "`%s:` in the frontmatter is written in quotes or with a space before its colon, and is not "
              "read — write the key bare, `%s:`",
    "repeated": "`%s:` stands in the frontmatter more than once, and its readers take different ones — "
                "leave one `%s:`",
    "below": "`%s:` in the frontmatter has its value on the lines below, and is read from its own line "
             "only — write it on one line, `%s: <value>`",
}


def form_problems(fm_text, body):
    """What the file says to YAML or to a Markdown view and not to the readers
    of a letter — for the linter and the reader alike."""
    out = [MISREAD[kind] % (name, name) for name, kind in fm.misread(fm_text, READ_KEYS, SCALAR_KEYS)]
    if separator_inside(body) == "comment":
        out.append("the first separator stands inside a `<!-- -->` comment, and the text to send starts "
                   "right after it, the comment's tail included — take the rule out of the comment")
    return out


def separator_inside(body):
    """Where the first separator stands when a view shows none there: "comment",
    "code", or None. In a code block it is a note only: a ticket draft holds the
    ticket's text in one, with rules of its own markup (two letters, 2026-12-26)."""
    lines = body.split("\n")
    sep = next((i for i, ln in enumerate(lines) if SEPARATOR_RE.match(ln)), None)
    if sep is None:
        return None
    shown = visible(lines)[sep]
    return "code" if shown is None else "comment" if shown != lines[sep] else None


def new_draft(payload):
    """The hook payload of a Write that creates an outgoing letter not marked sent →
    (path, content); None for anything else, a payload that cannot be read too."""
    try:
        data = json.loads(payload)
        given = data.get("tool_input") or {}
        path, content = str(given.get("file_path") or ""), str(given.get("content") or "")
        if (data.get("tool_name") != "Write" or not re.search(r"/comms/[^/]*-out\.md$", path)
                or os.path.exists(path) or fm.scalar_keys(fm.split_frontmatter(content)[0]).get("sent")):
            return None
    except (ValueError, AttributeError, fm.FrontmatterError):
        return None
    return path, content


def _values(value):
    """A frontmatter value as a list of its texts."""
    if value in (None, "", False, True):
        return []
    items = value if isinstance(value, list) else [value]
    return [str(v).strip() for v in items if v not in (None, "", False, True) and str(v).strip()]


def recipients_written(fm_text, role="to"):
    """The values of `to:` (or of `person:`, where a project names the recipient
    so), as written; [] for a shape the reader refuses — that is no verdict."""
    for name in (role, "person") if role == "to" else (role,):
        try:
            values = _values(fm.key(fm_text, name)[1])
        except fm.FrontmatterError:
            return []
        if values:
            return values
    return []


def declares(fm_text, name):
    """Whether the frontmatter gives `name:` any value, one the reader refuses
    included: the field is there."""
    try:
        found, value = fm.key(fm_text, name)
    except fm.FrontmatterError:
        return True
    return bool(found) and value not in (None, "", False, [], {})


def _recipient(written, where):
    """One value of `to:` / `cc:` / `bcc:`. `where` is the people directory this
    project reads, as `comms_people.locate` answers, or None."""
    out = {"written": written, "slug": None, "address": None, "addresses": [], "profile": None}
    if "@" in written:
        addr = email.utils.parseaddr(written)[1].strip().lower()
        if addr:
            out["address"], out["addresses"] = addr, [addr]
        return out
    m = WIKI_ONLY_RE.match(written)
    slug = os.path.basename(m.group(1).partition("|")[0].split("#", 1)[0].strip()) if m else written
    if slug.endswith(".md"):
        slug = slug[:-3]
    if not SLUG_RE.match(slug):
        return out
    out["slug"] = slug
    if where:
        import comms_people  # noqa: E402 — same directory; asked only when a slug is named
        for cand in dict.fromkeys((slug, slug.lower())):
            path = os.path.join(where["dir"], cand + ".md")
            if os.path.isfile(path):
                out["profile"] = os.path.relpath(path, where["hq_root"]).replace(os.sep, "/")
                out["addresses"] = comms_people.addresses(path)
                if len(out["addresses"]) == 1:
                    out["address"] = out["addresses"][0]
                break
    return out


def _recipients_line(head):
    """{"to", "cc", "bcc"} of the body's recipients line, each segment as
    written; None for a segment that is absent or a dash."""
    out = {"to": None, "cc": None, "bcc": None}
    line = next((ln for ln in head if RECIPIENTS_RE.match(ln)), None)
    for m in RCPT_PART_RE.finditer(line or ""):
        text = m.group(2).strip()
        if text not in DASHES:
            out[RCPT_ROLE[m.group(1).lower()]] = text
    return out


def _trim(lines):
    lines = list(lines)
    while lines and not lines[0].strip():
        lines.pop(0)
    while lines and not lines[-1].strip():
        lines.pop()
    return "\n".join(lines)


def read(path, project_root, cfg, hq=None):
    """The letter at `path` → the dict `comms-letter.py --json` prints. `hq` —
    the project's HQ when the caller knows it (`comms_people.locate`). Raises
    NotALetter when the file is no letter's file. What the letter says in two
    places differently, or leaves unfit to send, comes back in `problems`."""
    root = os.path.realpath(project_root)
    real = os.path.realpath(path)
    if os.path.commonpath([root, real]) != root or real == root:
        raise NotALetter("%s is outside the project %s" % (path, project_root))
    if not os.path.isfile(real):
        raise NotALetter("%s: no such file" % path)
    try:
        with open(real, encoding="utf-8") as fh:
            text = fh.read()
        fm_text, body = fm.split_frontmatter(text)
    except (OSError, UnicodeDecodeError, fm.FrontmatterError) as exc:
        raise NotALetter("%s: cannot be read (%s)" % (path, exc))
    if not fm_text.strip():
        raise NotALetter("%s: no frontmatter — a letter's file opens with one (`draft:`, `channel:`)" % path)
    keys = fm.scalar_keys(fm_text)
    problems, notes = form_problems(fm_text, body), []
    if separator_inside(body) == "code":
        notes.append("the first separator stands inside a code block — the text is read from there on")

    head = {}
    for name in ("to", "person", "cc", "bcc", "subject"):
        try:
            head[name] = fm.key(fm_text, name)[1]
        except fm.FrontmatterError as exc:
            head[name] = None
            problems.append("`%s:` in the frontmatter cannot be read: %s" % (name, exc))

    all_lines = text.split("\n")
    start, end = unwrapmod.outgoing(all_lines)
    body_lines = body.split("\n")
    sep = next((i for i, ln in enumerate(body_lines) if SEPARATOR_RE.match(ln)), None)
    service = body_lines if sep is None else body_lines[:sep]
    letter_text = _trim(all_lines[start:end])

    # Subject: the frontmatter, else the line above the separator.
    in_head = " ".join(str(head["subject"]).split()) if head["subject"] not in (None, "", False, True) else None
    in_body = list(dict.fromkeys(" ".join(m.group(1).split())
                                 for m in map(SUBJECT_LINE_RE.match, service) if m))
    subject = None
    if len(in_body) > 1:
        problems.append("several subject lines: %s — leave one" % " | ".join("«%s»" % s for s in in_body))
    elif in_head and in_body and in_head != in_body[0]:
        problems.append("the subject is «%s» in the frontmatter and «%s» in the line of the body — "
                        "leave one, or make them the same" % (in_head, in_body[0]))
    else:
        subject = in_head or (in_body[0] if in_body else None)

    # Recipients: the frontmatter. The line of the body is handed over as written.
    written = {"to": _values(head["to"]) or _values(head["person"]),
               "cc": _values(head["cc"]), "bcc": _values(head["bcc"])}
    where = None
    if any("@" not in w for ws in written.values() for w in ws):
        import comms_people  # noqa: E402
        try:
            where = comms_people.locate(root, cfg, hq)
        except comms_people.Unresolved as exc:
            notes.append("people: unresolved — %s; no address is looked up for a slug" % exc)
    people = {role: [_recipient(w, where) for w in ws] for role, ws in written.items()}
    line = _recipients_line(service)
    for role in ("to", "cc", "bcc"):
        if line[role] and not written[role]:
            key = "`to:` (or `person:`)" if role == "to" else "`%s:`" % role
            problems.append("the recipients line names %s («%s»), and the frontmatter has no %s — "
                            "recipients are read from the frontmatter: write them there, each a "
                            "slug of people/ or an address" % (role, line[role], key))

    # With no separator the whole body goes out, and so would the service lines.
    service_lines = [w for w, hit in (("a `# →` heading", any(HEADING_TO_RE.match(ln) for ln in body_lines)),
                                      ("the subject line", bool(in_body)),
                                      ("the recipients line", any(RECIPIENTS_RE.match(ln) for ln in body_lines)),
                                      ("the 📎 section", any(ATTACH_HEAD_RE.match(ln) for ln in body_lines)))
                     if hit]
    if sep is None and service_lines:
        problems.append("no separator between the service lines (%s) and the text — without a "
                        "`---` line before the text they would be sent as part of it"
                        % ", ".join(service_lines))

    letter_dir = os.path.dirname(real)
    att = attachments(fm_text, body, letter_dir, root)
    problems += att["errors"]

    placeholders = {cfgmod.labels(cfg)["letter-text"]} | {lab["letter-text"] for lab in cfgmod.LABELS.values()}
    if not letter_text.strip():
        problems.append("no text to send — nothing lies below the separator")
    elif letter_text.strip() in placeholders:
        problems.append("the text is still the scaffold's placeholder («%s») — nothing was written "
                        "to send" % letter_text.strip())

    sent = keys.get("sent") if "sent" in keys else None
    return {
        "file": os.path.relpath(real, root).replace(os.sep, "/"),
        "channel": cfgmod.channel_of(keys.get("channel")),
        "draft": fm.marks_unsent(keys),
        "sent": sent if sent in (None, False, True) else str(sent),
        "subject": subject,
        "to": people["to"], "cc": people["cc"], "bcc": people["bcc"],
        "recipients_line": line,
        "separator": sep is not None,
        "text": letter_text,
        "attachments": [{"path": _shown(f["path"], root), "name": f["name"], "checked": f["checked"]}
                        for f in att["files"]],
        "attachment_links": att["links"],
        "problems": problems,
        "notes": notes,
    }
