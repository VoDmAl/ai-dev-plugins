#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""comms_checklist — the checks an outgoing draft goes through before it is shown.

One text, because a draft is born two ways:

  * `comms-new.py` (the scaffold, run through Bash — no Write hook fires) prints
    it after the path;
  * two PreToolUse hooks on the Write that creates `*/comms/*-out.md` hand it
    over as additionalContext, a part each:

      comms-draft-guard.sh      →  --hook --file <path>  < content
      comms-draft-checklist.sh  →  --rest                < the hook's payload

    Two, because the harness puts one output past about 10 000 characters into a
    file and shows its first two thousand. At 9 958 characters, with no register
    and no language, one more line would have cost every draft the list
    (2026-12-27, a live run). Each part stays under 9 500, held by tests/comms.test.sh.

The skill is `/vdm-comms:letters`; this is its short form at the moment of
writing. The owner, 2026-09-13: «Скил не лечит — его тоже надо не забыть
вызвать». Lines are checks, not a lecture, and carry no cluster numbers.

The register line comes from the letter's own `register:`, else from
`comms.register`; the language line from `comms.language`. Neither is printed
when undeclared — a line that says nothing specific is a line nobody reads.
"""
from __future__ import annotations

import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import comms_config as cfgmod  # noqa: E402
import comms_frontmatter as fmmod  # noqa: E402
import comms_letter as lettermod  # noqa: E402

CHECKS = (
    "Whose subject it is — asked of the access layer (`hq --topic \"<subject>\"`, § 5) unless this project's notes name it as its own: another HQ keeps it → no letter from here, the facts go to that HQ by intercom.",
    "Goal: what changes once it is answered — in `goal:`, one sentence, from the owner's words. A likely answer of \"yes\" or \"we'll see\" → do not write it. What you can assume is not asked: a plan from the assumption, and one line for whoever wants another variant.",
    "Answering a question: the asker does not already see the answer where they look themselves — their ticket, a bot's comment, the merge request; if they do, no draft — one line to the owner on why not.",
    "One subject: one request or one statement; every sentence carries it. One addressee, one letter: an unsent draft to the same person (a family is one) going at the same moment on the same condition joins this one — a different date or condition is a question to the owner.",
    "Writing into someone else's ticket, document or thread: it was read live first, and the draft is built from it — the answer goes where its author called, in its terms, along its structure; what we ask for comes with the condition that lifts it.",
    "The decision and the request — not the reader's own decisions retold, not our own corrections.",
    "In the owner's voice, nothing the agent perceived: \"I saw / did not see / checked\" only where the owner could say it with their own eyes; a tool's limit is a question to the owner or a note above the separator; where a line in someone else's text came from — ask the owner and the transcripts first.",
    "No exit: nothing lets them close or park it in one line (\"if not, fine\", \"let me know when convenient\", \"send X, then\"); the request ends with what happens once it is done — our next step goes to the owner above the separator, as a proposal: a letter first; a meeting with the one who answered, anyone else in it only if the owner named them — the addressee's \"let's all get together\" is not a plan.",
    "A letter that defends a boundary or fixes an agreement: first, an ally or a counterparty — the profile, else one line to the owner. An ally: is the letter needed at all. A counterparty and an agreement to fix: above the separator their next moves by their recorded words, what closes each, what we get at yes, no, silence; an action or \"do not send\" is a result too — to foresee and be exact, never to mislead or keep back what they must be told.",
    "Everything needed to start is inside the letter; procedural asks run in parallel, not as a condition.",
    "Every request can be done right on reading, with nothing from us first; where a step of ours stands in the chain and is not done, the request becomes a report of that step and names what we will ask for after it.",
    "Every promise and date of ours was named by the owner (others go above the separator, as a proposal); the pronoun names who really acts: the owner's and their agent's work is \"I\", «от меня», \"we\" only for what is truly shared; between teams a side goes by its name, not «у нас / у вас»; the request's verb names who on their side does the work — a head asked for the team's work, in the plural — and the forms in one sentence agree.",
    "No obliging extras: no help nobody asked for, no \"happy to\", no \"while we're at it\" — \"please\" and \"thanks\" are the register's, not extras.",
    "Reviewing someone's work: every \"does not fit\" carries its own \"I propose\" — \"your call\" with no option is no move; the proposal promises no work of ours, who would do it is named by zone.",
    "Cut: what we already decided, our own status, what they already know — and a last sentence that reports the sender's status («вопрос снимаю», «тему закрываю», «на этом всё»): a reply to a reply ends on its last substantive sentence.",
    "Not cut: the limit of what was checked (\"X works, Y not tried yet\" — only a date or a promise goes from it), and every point the owner dictated for the text — its substance and its link, found one by one; a point changed, or one with a risk, is a line above the text, never a silent swap.",
    "Questions only for the gap: a \"What we know\" line above the separator, with sources; not found = \"not seen in our sources\". A question about the state of their system — a version, a config, a count, a status, \"does it work\" — is first measured with your own tools: the fact goes in, and the question asks for what only they have (plans, complaints, decisions).",
    "Every fact about their system or a person has a source; \"always\" / \"any\" holds in every case; \"most\", \"almost all\", \"only\" come from a source that counts everyone, not from a stream of errors or complaints; a ticket goes by its full key, never a bare number — under the ticket itself, \"this task\". People's words go as a quote — who, when, a link; a condition stays a condition, the owner's \"but\" stays in; our conclusion on its own line.",
    "Every date named in the text is checked: what falls on it — a holiday, the owner's absence, the reader's — comes back right after the write, and a hit opens the answer to the owner; the date moves, or `date_ok:` in the frontmatter says why it stands. \"Not checked\" and a date in Russian words (the check does not read those yet) — asked of the access layer, `day <date>`.",
    "Their field is not explained to them; nothing is prescribed inside their zone.",
    "Recipients' profiles read and applied, and their `trust` lets this project write: a hand writes to team and peer only — careful, exec and anyone not in people/ go through the HQ. No reproach for a past silence; after an unanswered letter this is a follow-up — say so to the owner, keep the external deadline and the route promised in the thread. Praise in public, the awkward in private.",
    "Tone: polite and warm with everyone, those who report to the sender too — a request carries \"please\", a bare imperative is an order, help is thanked for. A disagreement is soft in its verbs («скорее не соглашусь», not «не соглашаюсь»), and what is not accepted is still named. A date for their answer or work only with what breaks without it, in the same sentence; our own review date lives in the waiting item, not in the text.",
    "Greeting: by when the two last spoke — looked up in the thread and the chats, not guessed. Both already spoke today: no \"hi\", straight to the matter (an email keeps the name alone); a reply opens the way the person opened theirs — a bare name answers a bare name; the same thread a day or two ago: the name at most; otherwise, as the sender greets this person.",
    "To someone above the sender (`trust: exec`): not a line about their answer — no «ответа не нужно», no \"reply by…\"; an outside date stays as a fact of the matter. To a regulated company the letter is a record: the goal named first, the draft read as their compliance would, nothing superfluous — and nothing they must be told left out, softened or moved into a conversation.",
    "The channel's form: an email has a subject (the same thread keeps `RE:` and the history under the text — without the history, a subject of its own; a new matter a new one; an earlier letter of the thread is «как в письме выше», not its date), the greeting or the name on its own line, a paragraph per thought, a signature only where the owner signs — none to people they know well; a reply goes to the address the letter came from, not to the one on file; an SMS or a messenger text is one thought and one or two questions — count what they have to answer, not the question marks; the rest is named to the owner above the separator (an answer to their own questions and a point the owner dictated are not cut); a ticket addresses people by mention — `[~login]` in Jira, `@login` in GitLab — and so does a group chat: `@username` or the tool's mention field in Telegram, `@**Full Name**` in Zulip.",
    "Markup, by what the channel shows: mail shows bold, italics and `[text](https://…)` — a heading is a bold line, not `#`; no backquotes, no table, a file or an e-mail address is not a Markdown link. Telegram and SMS show none: plain text, the address itself. An address not meant to be opened (an Origin value, a host, an API path) is no bare link: the words say what it is.",
    "Attachments: the text says \"attached\", and the file has a 📎 section; a file that already went through the thread to the same people is named, not attached again.",
    "Before it is shown: the claim the reader will act on is checked — what we saw ourselves, what we would see were it false (a `**Rests on:**` line above the separator); a question struck at the owner's word is not replaced by an unchecked claim; a second reader went through it (`reviewed:` — the date and what was done with the remarks); to the owner, name as unchecked the claim that would cost the reader most.",
    "The step: this file is the draft — one the owner did not ask for says why we write, in `initiative:`; where the project may put a draft into the box the owner sends from, it goes there in the turn the text is shown, with no question — one line names the box and says \"not sent\"; one the owner opened or changed in the mail client is theirs, and a letter on hold stays a file. The send, a draft others see or that publishes, and a print only with the project's right to that step and the owner's word about this letter; `sent:` only with `sent-proof:` — the sending tool's id or link, or `owner`.",
    "A brief to an agent: the owner's position beside the fact; no HQ rule as a fact about the product, a filter as a rule, not a list of what to hide; an example is a placeholder, never a real name; a letter that replaces earlier ones says what of theirs stands, and on whom — a capability to switch on is a Ball item.",
    "After sending: \"sent\" closes the wording — what follows is the consequences; which version left is read, not guessed. Who has the ball, and where the waiting item with a review date lives; To is whoever the text asks, the greeting names the same people; whoever only needs to know, or waits on this subject, is in copy — not us in the middle; whoever saw the subject earlier and needs no part in what follows (a copy of the letter we answer, someone the document was shared with) gets a blind copy of this first answer — they see it is not dropped, and reply-all leaves them out.",
)

# The last checks go with the second hook: how the draft goes on from here. The
# register and the language stay with the first — they are about the text.
REST = 4

REGISTER_LINES = {
    "volunteer": "ask, don't assign — what, and what counts as done; a date only with what breaks without it, and then what we take off them if it is tight",
    "executor": "direct, no hedging about our own actions — the need and the outcome; where and how is theirs; never an order to the person",
    "peer": "a request, not an order — no imperatives, no order of steps, no deadline for their answer; a favour outside their queue gets a please and a thanks",
    "arbiter": "a report to whoever decides between the sides — positions without owners (no mine / theirs), our neutrality in our words and never \"your decision\", \"no answer yet\" only with our next move",
}


def render(cfg, register=None, part=None):
    """The list — whole, for one who prints it, or the part 1 or 2 of a hook."""
    checks = ["%d. %s" % (i, text) for i, text in enumerate(CHECKS, 1)]
    cut = len(checks) - REST
    if part == 2:
        return "\n".join(["Before showing this draft, %d–%d of %d:" % (cut + 1, len(checks), len(checks))]
                         + checks[cut:])
    reg = register if register in cfgmod.REGISTERS else cfg.get("register")
    if part == 1:
        lines = ["Before showing this draft (skill /vdm-comms:letters), 1–%d of %d, the rest comes beside this:"
                 % (cut, len(checks))] + checks[:cut]
    else:
        lines = ["Before showing this draft (skill /vdm-comms:letters):"] + checks
    if reg in REGISTER_LINES:
        lines.append("Register: %s — %s." % (reg, REGISTER_LINES[reg]))
    lang = cfg.get("language")
    if isinstance(lang, str) and lang.strip():
        lines.append("Language of the letter: %s — the recipient's, without calques." % lang.strip())
    return "\n".join(lines)


def _register_of(content):
    try:
        fm_text, _ = fmmod.split_frontmatter(content)
    except fmmod.FrontmatterError:
        return None
    value = fmmod.scalar_keys(fm_text).get("register")
    return str(value) if value not in (None, "") else None


def _context(text):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                             "additionalContext": text}}, ensure_ascii=False))


def main(argv):
    ap = argparse.ArgumentParser(prog="comms_checklist", add_help=True)
    ap.add_argument("--rest", action="store_true")
    ap.add_argument("--hook", action="store_true")
    ap.add_argument("--file", default=None)
    ap.add_argument("--project-root", default=None)
    args = ap.parse_args(argv)

    new = lettermod.new_draft(sys.stdin.read()) if args.rest else None
    if args.rest and new is None:
        return 0
    anchor = args.file or (new[0] if new else os.getcwd())
    root = os.path.abspath(args.project_root or cfgmod.project_root_of(anchor))
    cfg, cfg_err = cfgmod.load(root)
    if cfg_err or cfg.get("enabled") is False:
        return 0
    if args.rest:
        _context(render(cfg, part=2))
    elif args.hook:
        _context(render(cfg, _register_of(sys.stdin.read()), part=1))
    else:
        print(render(cfg))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
