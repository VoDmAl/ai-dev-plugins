#!/usr/bin/env python3
"""reply-check.py — what the assistant's final reply leaves unreadable.

One check so far, `ticket-keys`: the reply names a task by its full key
(PROJ-512) and elsewhere by the bare number (512). The key goes by once, the
number is all that is left where the reader looks, and the shared rule against
it ("Name each thing by what it is") has not held on its own: the owner pointed
at a bare number three times.

    reply-check.py [ticket-keys …] < <Stop payload>
        prints the text for the assistant, or nothing. The names are the checks
        to run; none named means all of them.

The keys come from the reply itself. There is no list of projects and no request
to a tracker: the plugin serves projects with and without one, and this
repository is public.

What is quiet, and why:
  * code — fenced and in backquotes; URLs, link targets, [[wikilinks]];
  * a number that is part of something longer: a decimal, a time, a range, a
    path, a thousands group, file.py:512, !512 and #512 (a merge request or an
    issue has a numbering of its own);
  * a number with a unit, a currency or a counted noun after it, or with
    "line", "port", "code" before it;
  * 1990–2099, always: a year. A task with such a number is missed;
  * SHA-256, UTF-8, CVE-2025-777 and the like, which are not tasks at all.

Exit 0 always: advice, not a gate.

@see docs/tasks/bare-ticket-number-in-reply/workitem.md
"""
import json
import re
import sys

KEY = re.compile(r"(?<![\w-])([A-Z][A-Z\d]{1,15})-(\d{3,6})(?!\w|-\d)")

# Standards, algorithms and hardware written in the shape of a task key.
NOT_A_PROJECT = frozenset(
    "SHA MD AES RSA HMAC CVE CWE GHSA RFC ISO IEC IEEE ANSI ECMA GOST UTF UCS CP "
    "HTTP TLS USB DDR PCI RTX GTX RX GPT COVID IP".split()
)

NUMBER = re.compile(r"(?<![\w.:/\\#!№$€£₽+~≈=<>@&%…–—-])(?<!\d,)(\d{3,6})(?![\w%/\\]|[.,:]\d|[-–—]\w)")

GAP = "[ \u00a0\u202f]"
GROUP_BEFORE = re.compile(r"(?<!\d)\d{1,3}(?:%s\d{3})*%s$" % (GAP, GAP))
GROUP_AFTER = re.compile(r"%s\d{3}(?!\d)" % GAP)

LABEL_BEFORE = re.compile(
    r"(?:\b(?:строк\w*|стр\.|страниц\w*|lines?|pages?|порт(?:а|у|ом|е|ы|ов)?|ports?|код(?:а|у|ом|е|ы|ов)?|codes?|http|"
    r"ошибк\w*|errors?|верси\w*|versions?|сборк\w*|builds?|pid)|[$€£₽№~≈<>=+])\s*$",
    re.I,
)
# Counted nouns in the form a count takes, and no other: "по 512 ответа нет" and "в 512
# строка о сроке" are about the task.
UNIT_AFTER = re.compile(
    r"\s{0,2}(?:[₽$€£°×]|(?:"
    r"руб(?:л\w+)?|р\.|долл\w*|евро|rub|usd|eur|тыс\w*|млн|млрд|"
    r"[кмгт]б|байт|[kmgt]i?b|bytes?|"
    r"мс|ms|сек|секунд|sec|seconds?|мин|минут|min|minutes?|ч|часов|hours?|дней|дня|days?|недель|weeks?|"
    r"месяцев|months?|лет|год|года|году|years?|"
    r"раза?|times|шт|штук|px|пикселей|токенов|tokens?|знаков|символов|chars?|characters?|"
    r"строк|lines?|rows?|файлов|files?|записей|records?|тестов|tests?|проверок|checks?|"
    r"человек|people|пользователей|users?|задач|тикетов|tickets|tasks|issues|"
    r"коммитов|commits|ответов|сообщений|messages|писем|letters|запросов|requests|вызовов|calls|"
    r"из\s+\d+|of\s+\d+"
    r")(?!\w))",
    re.I,
)

FENCE = re.compile(r"^[ \t]*(```+|~~~+).*?(?:^[ \t]*\1[`~]*[ \t]*$|\Z)", re.S | re.M)
INLINE = re.compile(r"(`+)(?!`)[^\n]*?(?<!`)\1(?!`)")
# Bounded: a run of unclosed brackets would otherwise cost the square of its length.
LINKS = re.compile(r"\]\([^)\n]{0,1000}\)|\[\[[^\]\n]{0,500}\]\]|https?://[^\s)>\]]+")

SHOWN = 5


def blank(rx, text):
    """`text` with every match spaced out in place: offsets stay the reply's own."""
    return rx.sub(lambda m: "\0" * len(m.group()), text)


def prose(text):
    for rx in (FENCE, INLINE, LINKS):
        text = blank(rx, text)
    return text


def keys_of(text):
    """number → its keys, in the order named."""
    found = {}
    for project, number in KEY.findall(text):
        if project not in NOT_A_PROJECT:
            keys = found.setdefault(number, [])
            if project + "-" + number not in keys:
                keys.append(project + "-" + number)
    return found


def bare_numbers(text, keys):
    """(offset, number) of every number of `keys` standing in the prose without its key."""
    body = blank(KEY, prose(text))
    for m in NUMBER.finditer(body):
        number = m.group(1)
        if number not in keys or (len(number) == 4 and 1990 <= int(number) <= 2099):
            continue
        before, after = body[max(0, m.start() - 24):m.start()], body[m.end():m.end() + 24]
        if len(number) == 3 and GROUP_BEFORE.search(before):
            continue
        if len(number) == 3 and GROUP_AFTER.match(after):
            continue
        if LABEL_BEFORE.search(before) or UNIT_AFTER.match(after):
            continue
        yield m.start(), number


def excerpt(text, at, length):
    left = text[max(0, at - 30):at]
    right = text[at + length:at + length + 20]
    if at > 30:
        left = "…" + left.split(" ", 1)[-1]
    if at + length + 20 < len(text):
        right = right.rsplit(" ", 1)[0] + "…"
    return " ".join((left + text[at:at + length] + right).split())


def ticket_keys(text):
    keys = keys_of(text)
    if not keys:
        return ""
    hits = list(bare_numbers(text, keys))
    if not hits:
        return ""
    places = ["  - «%s» → %s" % (excerpt(text, at, len(n)), " or ".join(keys[n])) for at, n in hits[:SHOWN]]
    if len(hits) > SHOWN:
        places.append("  - +%d more" % (len(hits) - SHOWN))
    return (
        "[reply-check] This reply names a task by its bare number, though its key is known:\n"
        + "\n".join(places)
        + "\nWhoever reads that line alone cannot tell what the number is. Add ONE short line, in the language of "
        "the reply, that names these tasks by their full keys; do not repeat the reply. A number above that is not "
        "a task needs no correction: say so in a few words. From here on write the key in full every time."
    )


CHECKS = {"ticket-keys": ticket_keys}


def main(argv):
    try:
        payload = json.loads(sys.stdin.buffer.read().decode("utf-8", "replace"))
        text = payload.get("last_assistant_message")
    except (ValueError, AttributeError):
        return 0
    if not isinstance(text, str) or payload.get("stop_hook_active"):
        return 0
    said = [s for s in (CHECKS[name](text) for name in (argv or CHECKS) if name in CHECKS) if s]
    if said:
        json.dump(
            {"hookSpecificOutput": {"hookEventName": "Stop", "additionalContext": "\n\n".join(said)}},
            sys.stdout,
        )
        sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
