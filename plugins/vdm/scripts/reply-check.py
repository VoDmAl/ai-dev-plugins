#!/usr/bin/env python3
"""reply-check.py — what the assistant's final reply leaves unreadable.

`ticket-keys`: the reply names a task by its full key (PROJ-512) and elsewhere
by the bare number (512). The key goes by once, the number is all that is left
where the reader looks, and the shared rule against it ("Name each thing by what
it is") has not held on its own: the owner pointed at a bare number three times.

`owner-asks`: the reply lists what waits for the user's word, and an item is a
label coined earlier in the session ("the task for the login service"). It was
explained once; the user comes back the next day to the label alone.

    reply-check.py [ticket-keys …] < <Stop payload>
        prints the text for the assistant, or nothing. The names are the checks
        to run; none named means all of them.

The keys come from the reply itself. There is no list of projects and no request
to a tracker: the plugin serves projects with and without one, and this
repository is public.

What is quiet in `ticket-keys`, and why:
  * code — fenced and in backquotes; URLs, link targets, [[wikilinks]];
  * a number that is part of something longer: a decimal, a time, a range, a
    path, a thousands group, file.py:512, !512 and #512 (a merge request or an
    issue has a numbering of its own);
  * a number with a unit, a currency or a counted noun after it, or with
    "line", "port", "code" before it;
  * 1990–2099, always: a year. A task with such a number is missed;
  * SHA-256, UTF-8, CVE-2025-777 and the like, which are not tasks at all.

What is quiet in `owner-asks`: an item with a reference (code, a link, a key) or
under a line that has one; one longer than a label; one that says what it asks or
does — "whether …", "which …", an infinitive, a recommendation, a second sentence;
one whose words the rest of the reply explains; a choice between options. "Commit?"
after a change shown is no list and is never looked at. Missed for the same reason:
a single thing named by a label in running text.

Exit 0 always: advice, not a gate.

@see docs/tasks/bare-ticket-number-in-reply/workitem.md
@see docs/tasks/owner-ask-items-named/workitem.md
"""
import itertools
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


# --- owner-asks -------------------------------------------------------------
# The words that say the user's word is awaited: the one place for them, Russian and
# English. The hook starts this script on their stems (reply-check-hook.sh); the parity
# is held by tests/reply-check.test.sh, which walks these two lists.
WAITING = "жду ждёт ждет ждут ждём ждем нужен нужна нужно нужны требует требуют требуется waiting awaiting need needs needed".split()
ADDRESSED = "тебя тебе тобой твой твоя твоё твое твои твоего твоей твоих твоему вас вам вами ваш ваша ваше ваши вашего вашей ваших you your".split()

_WAIT, _YOU = r"\b(?:%s)\b" % "|".join(WAITING), r"\b(?:%s)\b" % "|".join(ADDRESSED)
_WORD = r"(?:слов|ответ|решени|word|answer|decision)"
ASK = re.compile(
    r"%(w)s[^.!?:]{0,60}?%(y)s|%(y)s[^.!?:]{0,60}?%(w)s"
    r"|\b%(n)s\w*[^.!?:]{0,20} за (?:тобой|вами)\b|\bза (?:тобой|вами)\b[^.!?:]{0,20}\b%(n)s"
    r"|\bжду (?:слова|ответ\w*|решени\w*)(?=\s*(?::|$|на\b|по\b))"
    % {"w": _WAIT, "y": _YOU, "n": _WORD},
    re.I,
)
# "Nothing is needed from you", "without your word", "waiting, but not for you".
NOT_ASKED = re.compile(
    r"\b(?:ничего|ничто|nothing|without your)\b|\bбез (?:тво|теб|ваш|вас)|\bне (?:нуж|жд|треб|от |тебя|вас)|\bни (?:од|на)|"
    r"\b(?:not|n't) (?:need|wait|from|for) ",
    re.I,
)
# Several words of the user's are awaited: only then is what follows a colon in the same
# line a list of them. "Waits for you: he writes tomorrow" is not.
SEVERAL = re.compile(r"\b(?:ждут|нужны|требуют|два|две|три|четыре|пять|шесть|are waiting|two|three|four|five|six)\b", re.I)
# The list under it is a choice, each line one option, not a thing to be named.
CHOICE = re.compile(r"выбор|выбер|вариант|\bchoice|\bchoose|\boptions?\b|\bpick\b", re.I)

ITEM = re.compile(r"^(\s*)(?:[-*•]|\d+[.)])\s+(?:\[[ xX]\]\s*)?(.*)")
# Something to open or to look up: code (a path, a command), a link, a task key.
REFERENCE = re.compile(r"`[^`\n]+`|https?://|\]\(|\[\[|\0|(?<![\w-])[A-Z][A-Z\d]{1,15}-\d+")
# A phrase that says what is asked or done: a question of its own ("… ли …", "какой …"),
# an instruction, a recommendation; or points at what stands beside it ("по этому плану").
SAYS_IT = re.compile(
    r"^(?:(?:в|с|о|на|по|к|из|у|за|для|in|on|to|with|for)\s+)?(?:что|чем|кто|кого|кому|как|какой|какая|какое|какие|какую|каким|где|куда|когда|откуда|почему|сколько|"
    r"what|who|which|how|where|when|why|whether|if|should|shall|do|does|did|is|are|can)\b|\b(?:ли|whether)\b|"
    r"\bэт(?:от|а|о|и|у|ого|ой|ому|им|их)\b|\b(?:this|that|these|those)\b|\b(?:рекоменд|совет|recommend|suggest)|"
    r"\b(?!(?:пять|шесть|девять|десять|память|печать|часть|почти|дети|сети)\b)\w{2,}(?:[аеиоуыя]ть|[аеиоуыя]ться|[йс]ти|чься)\b|^\w{2,}[йи]те\b|"
    r"\b(?:скажи|напиши|ответь|открой|нажми|войди|отметь|подтверди)(?:те)?\b|[.!?…]\s+\S",
    re.I,
)
LABEL_WORDS = 8
QUESTION_WORDS = 5  # with a question mark: six words already ask something


def words(text):
    return re.findall(r"[^\W_]+", text)


def stems(text):
    """What a reader would recognise again: words of four letters and up, endings cut."""
    return {w.lower().replace("ё", "е")[:5] for w in words(text) if len(w) > 3 and not w.isdigit()}


def is_label(item, rest):
    """A few words that name nothing the reply itself explains. `rest` — stems of the rest of it."""
    item = re.sub(r"[*_]{1,3}", "", item).strip()
    longest = QUESTION_WORDS if "?" in item else LABEL_WORDS
    if REFERENCE.search(item) or not 0 < len(words(item)) <= longest or SAYS_IT.search(item):
        return False
    own = stems(item)
    return bool(own) and 2 * len(own & rest) < len(own)


def asks(sentence):
    return bool(ASK.search(sentence)) and not NOT_ASKED.search(sentence)


def last_sentence(line):
    return re.split(r"(?<=[.!?])\s", line)[-1]


def asked_items(text):
    """(lead, items, the rest of the reply) for every place that awaits the user's word:
    a list under such a line, or several things after a colon in it."""
    lines = blank_fences(text).split("\n")
    i = 0
    while i < len(lines):
        line, plain = lines[i], re.sub(r"[*_#>]+", "", lines[i]).strip()
        first = i + 1
        while first < len(lines) and not lines[first].strip():
            first += 1
        lead = last_sentence(plain)
        titled = line.lstrip().startswith(("#", "**")) and len(words(plain)) <= 10
        if (plain.endswith(":") or titled) and not ITEM.match(line) and first < len(lines) and ITEM.match(lines[first]) \
                and asks(lead):
            indent, items, j = len(ITEM.match(lines[first]).group(1)), [], first
            while j < len(lines):
                m = ITEM.match(lines[j])
                if m and len(m.group(1)) <= indent:
                    items.append(m.group(2))
                elif lines[j].startswith("  ") or m:
                    items[-1] += " " + lines[j].strip()
                elif lines[j].strip():
                    break
                j += 1
            yield plain, items, "\n".join(lines[:i] + lines[j:])
            i = j
            continue
        for sentence in re.split(r"(?<=[.!?])\s", plain):
            lead, colon, tail = sentence.partition(": ")
            if colon and asks(lead) and SEVERAL.search(lead) and re.search(r"\b" + _WORD, lead, re.I):
                tail = re.sub(r"\([^)]*\)", lambda m: re.sub(r"\s", "\u00a0", m.group()), tail.rstrip(" .;"))
                items = [s for s in re.split(r"[,;][ ]+|[ ](?:и|and)[ ]", tail) if s]
                if len(items) > 1:
                    yield lead, items, "\n".join(lines[:i] + [plain.replace(sentence, "")] + lines[i + 1:])
        i += 1


def blank_fences(text):
    # One mark, not nothing: a command shown under an item is what the item is about.
    return FENCE.sub(lambda m: "  \0", text)


def owner_asks(text):
    found = []
    # Bounded: each place reads the rest of the reply, and a reply has a few of them.
    for lead, items, rest in itertools.islice(asked_items(text), 20):
        if REFERENCE.search(lead) or CHOICE.search(lead):
            continue
        known = stems(rest)
        found += [s for s in items if is_label(s, known)]
    if not found:
        return ""
    places = ["  - «%s»" % " ".join(re.sub(r"[*_]{2,3}", "", s).split()).rstrip(";,. ")[:120] for s in found[:SHOWN]]
    if len(found) > SHOWN:
        places.append("  - +%d more" % (len(found) - SHOWN))
    return (
        "[reply-check] This reply waits for the user's word on things it only labels:\n"
        + "\n".join(places)
        + "\nThe user comes back after a break with nothing else open, and a label from earlier in the session names "
        "nothing. Add ONE short line per item above, in the language of the reply: what it does, and its reference — "
        "a task by key and URL, a file by its path in code. Do not repeat the reply. An item that needs none: say so "
        "in a few words. From here on do this at every mention, repeats included."
    )


CHECKS = {"ticket-keys": ticket_keys, "owner-asks": owner_asks}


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
