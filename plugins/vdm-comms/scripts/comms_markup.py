#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""comms_markup — markup in the text a draft sends that its channel does not show.

A draft is written in Markdown and read in an editor that renders it; the
channel gets the text as typed. What the channel does not render reaches the
person as `#`, backquotes and brackets (field report, 2026-11-12: a letter with
headings and links lay in Drafts, and the linter had said `ok`).

WHAT A CHANNEL SHOWS IS A SET, not yes or no (crystal `outgoing-text-markup`,
DL #3). The facts are the access layer's — it builds the mail and sends the
messages; read in its code on 2026-12-24 (`ownerword.py`, `mail.py`) or told by
it (Zulip and Telegram, 2026-11-12):

  email      shows paired `**bold**`, `*italics*`, `[text](http…)`, `==highlight==`,
             paired <span> / <mark>; drops `<!-- … -->` and a block id `^id`.
             A finding: a heading `#`, backquotes, a link to anything but a web
             address, a wikilink, `__…__` / `_…_`, `~~…~~`, any other tag or a
             colour tag with no pair, a table.
  telegram   shows nothing: the text goes as typed. Any markup is a finding. A
             draft put into the owner's input field counts the same until it is
             known what the application does with it at the send.
  sms        shows nothing: the protocol has no markup.
  zulip      shows Markdown but `__…__`.

A channel not listed is not judged: what it shows is not known here, and a
guess would forbid what the reader sees well (Jira has a markup of its own, in
which `# ` opens a numbered item). A channel in `comms.markdown-channels` is not
checked at all.

`## Message 1` in a messenger's draft marks where one message ends and is not
pasted (`/vdm-comms:meetings`), so it is no finding there.

Stdlib only, like the rest of the plugin.
"""
from __future__ import annotations

import re

ALIASES = {"mail": "email", "gmail": "email", "tg": "telegram"}

HEADING, CODE, LINK, FILE_LINK, WIKILINK, TAG, EMPHASIS, UNDERSCORE, STRIKE, HIGHLIGHT, TABLE, BLOCK_ID = (
    "heading `#`", "backquotes", "link", "link not to a web address", "wikilink", "HTML tag",
    "bold or italics", "underscores", "strikethrough", "highlight", "table", "block id `^id`")

PLAIN = (HEADING, CODE, LINK, FILE_LINK, WIKILINK, TAG, EMPHASIS, UNDERSCORE, STRIKE, HIGHLIGHT, TABLE, BLOCK_ID)
HIDDEN = {
    "email": (HEADING, CODE, FILE_LINK, WIKILINK, TAG, UNDERSCORE, STRIKE, TABLE),
    "telegram": PLAIN,
    "sms": PLAIN,
    "zulip": (UNDERSCORE,),
}

HOW = {
    HEADING: "a heading is a line of its own, without `#`",
    CODE: "drop the backquotes",
    LINK: "write the address itself",
    FILE_LINK: "name the file in words, and attach it if they need it; an e-mail address stands as it is",
    WIKILINK: "name the note in words — nobody outside can open it",
    TAG: "drop the tag",
    EMPHASIS: "drop the asterisks",
    UNDERSCORE: "drop the underscores",
    STRIKE: "drop the struck text",
    HIGHLIGHT: "drop the `==`",
    TABLE: "write the rows as lines",
    BLOCK_ID: "drop the id",
}
HOW_EMAIL = {HEADING: "a heading is a bold line of its own, not `#`",
             UNDERSCORE: "bold is `**…**`, italics `*…*`",
             TAG: "colour is a paired <span style=\"color: …\"> or <mark>, any other tag is dropped",
             FILE_LINK: "a link is `[text](https://…)` with no brackets or spaces in the address; a file is "
                        "named in words and attached, an e-mail address stands as it is"}

# The longest pair looked for. With no bound every unpaired sign reads on to the
# end of its line, and a line of thousands of them (a pasted log, a data URL)
# took the check past its hook's timeout (2026-12-24).
SPAN = 2000
FENCE_RE = re.compile(r"^[ \t]{0,3}(```|~~~).*?(?:^[ \t]{0,3}\1[ \t]*$|\Z)", re.S | re.M)
INLINE_CODE_RE = re.compile(r"(?<!`)(`+)(?!`)[^\n]{0,%d}?(?<!`)\1(?!`)" % SPAN)
# What the access layer turns into a real link in mail — its `ownerword.LINK`, word for word.
WEB_LINK_RE = re.compile(r"\[([^\[\]\n]+)\]\((https?://[^\s()<>]+)\)")
ANY_LINK_RE = re.compile(r"!?\[[^\[\]\n]*\]\((?:[^()\n]|\([^()\n]*\))+\)")
WIKILINK_RE = re.compile(r"!?\[\[[^\[\]\n]+\]\]")
URL_RE = re.compile(r"https?://[^\s<>*]+")
HEADING_RE = re.compile(r"^ {0,3}#{1,6}[ \t]+\S.*$", re.M)
MESSAGE_RE = re.compile(r"^ {0,3}#{1,6}[ \t]+(?:message|сообщение)[ \t]+\d+\b", re.I)
# Tags that format a text. `<title>` or `<slug>` in a letter about a page is
# text the reader is meant to see, and the channel shows it as typed.
TAG_RE = re.compile(r"<(/?)(span|mark|div|p|br|hr|b|i|u|s|a|em|strong|del|ins|sub|sup|small|center|font|"
                    r"blockquote|details|summary|pre|code|kbd|h[1-6]|ul|ol|li|table|thead|tbody|tr|td|th|img)"
                    r"(?:\s[^<>]*)?/?>", re.I)
COLOUR_TAGS = ("span", "mark")
# Paired, within a line, not inside a word: `5 * 3`, `a == b`, `x**2` are signs.
EMPHASIS_RE = re.compile(r"(?<![*\w])(\*{1,3})(?=[^\s*])[^\n]{0,%d}?(?<=[^\s*])\1(?![*\w])" % SPAN)
UNDERSCORE_RE = re.compile(r"(?<![\w/])(_{1,3})(?=[^\s_])[^\n]{0,%d}?(?<=[^\s_])\1(?![\w/])" % SPAN)
STRIKE_RE = re.compile(r"(?<![\w~])~~(?=[^\s~])[^\n]{0,%d}?(?<=[^\s~])~~(?![\w~])" % SPAN)
HIGHLIGHT_RE = re.compile(r"(?<![=\w])==(?=[^\s=])[^\n]{1,%d}?(?<=[^\s=])==(?![=\w])" % SPAN)
TABLE_RE = re.compile(r"^[ \t]*(?:\|[ \t]*)?:?-{3,}:?[ \t]*\|[ \t|:-]*$", re.M)
BLOCK_ID_RE = re.compile(r"(?<!\S)\^[A-Za-z0-9-]+[ \t]*$", re.M)

MAX_LINES = 8


def family(channel):
    """The channel whose set applies, or None when what it shows is not known."""
    name = ALIASES.get(channel, channel)
    return name if name in HIDDEN else None


def _blank(m):
    """What was read is masked: neither a word nor a space, its lines kept."""
    return "".join("\n" if c == "\n" else "·" for c in m.group(0))


def _uncommented(text):
    """`<!-- … -->` blanked, its lines kept; an unclosed one stays as written.
    By `find`, not by a pattern: that would read to the end from every `<!--`."""
    out, pos = [], 0
    while True:
        a = text.find("<!--", pos)
        b = text.find("-->", a + 4) if a >= 0 else -1
        if b < 0:
            return "".join(out) + text[pos:]
        out += [text[pos:a], re.sub(r"[^\n]", " ", text[a:b + 3])]
        pos = b + 3


def _lone_tags(text):
    """Offsets of the tags mail does not take: all but a paired <span> / <mark>."""
    stack, lone = [], []
    for m in TAG_RE.finditer(text):
        name = m.group(2).lower()
        if name not in COLOUR_TAGS:
            lone.append(m.start())
        elif not m.group(1):
            stack.append((name, m.start()))
        elif stack and stack[-1][0] == name:
            stack.pop()
        else:
            lone.append(m.start())
    return sorted(lone + [at for _, at in stack])


def findings(lines, start, end, channel):
    """[(kind, [line numbers, 1-based])] over lines[start:end] — the text the
    draft sends, as `comms_unwrap.outgoing` cuts it. Empty for a channel whose
    set is not known."""
    fam = family(channel)
    if fam is None:
        return []
    hidden, hits = HIDDEN[fam], {}
    text = "\n".join(lines[start:end])

    def hit(kind, at):
        if kind in hidden:
            n = start + 1 + text.count("\n", 0, at)
            if n not in hits.setdefault(kind, []):
                hits[kind].append(n)

    def take(regex, kind, keep=False):
        nonlocal text
        for m in regex.finditer(text):
            hit(kind, m.start())
        if not keep:
            text = regex.sub(_blank, text)

    text = _uncommented(text)
    take(FENCE_RE, CODE)
    take(INLINE_CODE_RE, CODE)
    # The text of a link stays: bold around it or in it is judged on its own.
    for regex, kind in ((WEB_LINK_RE, LINK), (ANY_LINK_RE, FILE_LINK)):
        for m in regex.finditer(text):
            hit(kind, m.start())
        text = regex.sub(lambda m: "·" * len(m.group(0)), text)
    take(WIKILINK_RE, WIKILINK)
    text = URL_RE.sub(_blank, text)
    for at in (_lone_tags(text) if fam == "email" else [m.start() for m in TAG_RE.finditer(text)]):
        hit(TAG, at)
    text = TAG_RE.sub(_blank, text)
    for m in HEADING_RE.finditer(text):
        if fam == "email" or not MESSAGE_RE.match(m.group(0)):
            hit(HEADING, m.start())
    take(TABLE_RE, TABLE)
    for regex, kind in ((EMPHASIS_RE, EMPHASIS), (UNDERSCORE_RE, UNDERSCORE), (STRIKE_RE, STRIKE),
                        (HIGHLIGHT_RE, HIGHLIGHT), (BLOCK_ID_RE, BLOCK_ID)):
        take(regex, kind, keep=True)
    return [(kind, hits[kind]) for kind in PLAIN if kind in hits]


def describe(found, channel):
    """(where, how): the findings with their lines, and what to write instead."""
    how = dict(HOW, **HOW_EMAIL) if family(channel) == "email" else HOW
    where = []
    for kind, nums in found:
        nums = sorted(nums)
        more = " and %d more" % (len(nums) - MAX_LINES) if len(nums) > MAX_LINES else ""
        where.append("%s at %s%s" % (kind, ", ".join("L%d" % n for n in nums[:MAX_LINES]), more))
    return "; ".join(where), "; ".join(how[kind] for kind, _ in found)
