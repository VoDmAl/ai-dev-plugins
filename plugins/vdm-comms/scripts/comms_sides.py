#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""comms_sides — who a draft speaks to, and who it says "we" about.

Two readings of the text a draft sends, both for a WARNING: each names what it
found and asks the writer, because the answer is not in the text.

ONE GREETED, MORE IN `To` (`extra_recipients`; crystal `letters-to-cc-by-ask`).
To is whoever the text asks; whoever only needs to know is in copy (skill
`letters` § 5). Whether a text asks someone cannot be read off it — a table, an
attachment, a thank-you by name — but one shape can: an email opens with one
name, speaks to nobody else by name, and has more people in To. Field case: a
reply gathered To from the thread's participants, and the owner moved the second
one to copy by hand. Measured on the letters of three projects (2026-12-26):
silent when

  * a second person is spoken to in the text («Anna, could you …»), or the
    opening greets a group;
  * the extra address is the same person's other box (one local part);
  * the frontmatter has `asks:` — the project reckons who is asked by itself, or
    the letter says why its To is wider: `asks: none — <why>`.

Only mail: elsewhere the list of recipients is a chat or a ticket, with no copy.

"WE" WITH NOBODY BEHIND IT (`unowned_we`; crystal `letters-sides-by-name`). In a
text the owner sends, the work of the owner and their agent is "I" (§ 6). A
check for any «мы / нас / наш» was measured and refused: 130 human letters carry
one, and in all but a few it is a system, a team or a family. What is looked for
is the narrow shape where the "we" turned out to be the owner and the agent:
questions or requests «от нас», and «мы» that looked, checked or did not find.
Russian only: the same shape in English was a troop's or a family's lawful "we"
every time. A verb with no subject («посмотрели») is not looked for either: four
of five such words were not verbs of ours. A `**«Мы» — это:** <who>` line above
the separator answers the question for good.

Stdlib only, like the rest of the plugin.
"""
from __future__ import annotations

import email.utils
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import comms_markup as markupmod  # noqa: E402

GREETING = (r"(?:hi|hello|hey|dear|good\s+(?:morning|afternoon|evening)|привет|здравствуй(?:те)?|"
            r"добр(?:ый|ое|ого)\s+(?:день|дня|вечер|утро)|уважаем(?:ый|ая)|дорог(?:ой|ая))")
NAME = r"[A-ZА-ЯЁ][\w'’-]*\.?"
OPENING_RE = re.compile(r"^\**(?:(?i:%s)[,!]?\s+)?(%s(?:\s+%s){0,2})\**\s*(?:[,!:]|\s[—–-](?=\s|$)|$)(.*)$"
                        % (GREETING, NAME, NAME))
# «Anna, Peter, …» and «Anna, and Peter»: the opening names more than one.
MORE_NAMES_RE = re.compile(r"^\s*(?:(?:and|и)\s+)?%s\s*(?:[,!:]|$|\s(?:and|и)\s)" % NAME)
GROUP_RE = re.compile(r"(?<!\w)(?:коллеги|друзья|ребята|всем|всех|все|вдвоём|оба|обе|team|all|everyone|folks|both)(?!\w)", re.I)
# A second person spoken to: a name that opens a sentence and is cut off by a comma.
SPOKEN_TO_RE = re.compile(r"(?:^|(?<=[.!?…]\s))\**(%s)\**," % NAME, re.M)
# Words that open a sentence before a comma and are nobody's name. An imperative
# («Подскажите,») is known by its ending.
NOT_A_NAME_RE = re.compile(
    r"^(?:\w+те|спасибо|пожалуйста|согласен|согласна|отлично|хорошо|понял|поняла|похоже|кажется|видимо|думаю|думал|"
    r"думала|вижу|кстати|там|здесь|если|когда|нужно|отдельно|итак|да|нет|ок|конечно|возможно|во-первых|"
    r"во-вторых|также|thanks|thank|yes|no|ok|okay|sure|btw|also|however|if|when|first|second|finally|"
    r"congratulations|great|wonderful|sorry|today|tomorrow|monday|tuesday|wednesday|thursday|friday|"
    r"saturday|sunday|привет|здравствуй|hi|hello|dear)\.?$", re.I)

LOOKED = (r"(?:(?:про|по|пере)?смотрели|проверили|проверяли|перепроверили|сверили|сверяли|нашли|искали|поискали|"
          r"видели|увидели|заметили|замерили|измерили|посчитали|подсчитали|прочитали|прочли|изучили|выяснили)")
WE_RES = tuple(re.compile(p, re.I) for p in (
    r"(?<![\w-])(?:от|у)\s+нас(?![\w-])[^.!?\n]{0,30}?(?<![\w-])(?:вопрос(?:а|ов|ы)?|просьб[аы]?|предложени[ейя])(?![\w-])",
    r"(?<![\w-])мы(?![\w-])(?:\s+[\w-]+){0,3}\s+%s(?![\w-])" % LOOKED,
    r"(?<![\w-])%s\s+мы(?![\w-])" % LOOKED,
    r"(?<![\w-])мы\s+бы(?![\w-])",
))
WE_IS_RE = re.compile(r"^\s*(?:>\s*)?\*\*[«\"“]?(?:мы|we)[»\"”]?\s*(?:[—–-]\s*это|is|are|=)?\s*(?::\*\*|\*\*:?)\s*(\S.*)$", re.I)

QUOTED_RE = re.compile(r"«[^«»\n]*»|“[^“”\n]*”|\"[^\"\n]*\"|`[^`\n]*`")


def own_words(text):
    """The text without what it quotes or hides: a `>` block, a fence, a
    comment, words in quotation marks — somebody else's, or shown to nobody."""
    text = markupmod.FENCE_RE.sub("", markupmod.uncommented(text))
    text = "\n".join("" if ln.lstrip().startswith(">") else ln for ln in text.split("\n"))
    return QUOTED_RE.sub("«…»", text)


def _is_name(word):
    return not NOT_A_NAME_RE.match(word)


def greeted(text):
    """The one name the text opens with, or None: no name, several, a group."""
    first = next((ln.strip() for ln in text.split("\n") if ln.strip()), "")
    m = OPENING_RE.match(first)
    if not m or not _is_name(m.group(1).split()[0]) or GROUP_RE.search(first):
        return None
    return None if MORE_NAMES_RE.match(m.group(2)) else m.group(1)


def _person(written):
    """What tells one recipient from another: the local part of an address, so
    two boxes of one person are one, else the value as written."""
    addr = email.utils.parseaddr(written)[1] if "@" in written else ""
    return (addr.split("@")[0] or written).strip().lower()


def extra_recipients(text, to):
    """(name, how many in To) when the text speaks to one person and To holds
    more; None otherwise."""
    count = len({_person(w) for w in to})
    if count < 2:
        return None
    text = own_words(text)
    name = greeted(text)
    if name is None:
        return None
    known = set(name.split())
    if any(w not in known and _is_name(w) for w in SPOKEN_TO_RE.findall(text)):
        return None
    return name, count


def unowned_we(text, head):
    """The words where "we" may be the owner and their agent, in the order they
    stand; [] when the header says who "we" is."""
    if any(WE_IS_RE.match(ln) for ln in head):
        return []
    text = own_words(text)
    hits = sorted((m.start(), " ".join(m.group(0).split())) for rx in WE_RES for m in rx.finditer(text))
    return list(dict.fromkeys(h for _, h in hits))
