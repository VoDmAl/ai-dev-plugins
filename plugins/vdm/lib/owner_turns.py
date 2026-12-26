"""owner_turns.py — which records of a harness transcript are the owner's own words.

One rule for every reader in Python: retro-corpus.py (every session, for a
retrospective) and owner-remarks.py (this session, before "everything is recorded").

  * a turn is typed by a person — `turnOrigin: human`, or `origin.kind: human` on
    records older than that field — so a tool result, a hook, a peer session or an
    SDK caller never passes for the owner. A record with neither cannot be
    attributed and is left out;
  * so is a message typed in the middle of a turn: the harness keeps it as a
    `queued_command` attachment with the same origin and writes no other record of
    it (276 on one machine, none with a twin, 2026-12-26);
  * three records the marks get wrong. A compaction's summary carries
    `turnOrigin: human` and is the model's retelling, so it is dropped. A slash
    command is markup, but its arguments are the owner's (`/vdm:learn <the
    correction>`), so they are kept. The prompt a session was started with is marked
    as typed whoever started it, so the first turn of a session an agent started,
    and the `/vdm:intercom` vdx starts an intercom session with, are passed over;
    the turns after them are the owner's. That last rule is `_intercom_typed_turns`
    of intercom-common.sh, which picks whom to wake by it;
    tests/retro-corpus.test.sh holds the two together (crystal
    `intercom-session-start-counts-as-user-turn`, DL #4).

@see docs/tasks/owner-side-remarks-trace/workitem.md, DL #2
"""

import json
import re

# A turn that is only harness markup — a `!` command, a slash command, its
# output — was typed by the owner but says nothing about the assistant. A slash
# command's arguments are the exception: `/vdm:learn <the correction>` is the
# owner's own channel for a correction, and dropping the markup with them left
# 52 such turns in 10 projects out of the first full pass (2026-10-18).
MARKUP_RE = re.compile(r"^\s*<(bash-|command-|local-command)")
COMMAND_NAME_RE = re.compile(r"<command-name>\s*(.*?)\s*</command-name>", re.S)
COMMAND_ARGS_RE = re.compile(r"<command-args>(.*?)</command-args>", re.S)
# The intercom start line of a session, as its hook printed it: who started the
# session, and whether it is an intercom session (both its wordings).
START_RE = re.compile(r"(?:🪪 You are|INCOMPLETE for) `[^`]*` on `")
STARTED_BY_RE = re.compile(r", started by an agent \(`@vdx_by` [a-z]+\)")
MAIL_RE = re.compile(r"📮 (?:Intercom|Mail) session")
INTERCOM_COMMAND = "<command-name>/vdm:intercom</command-name>"


def text_of(content):
    """The text parts of a message `content`, joined; '' when there are none."""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(p.get("text", "") for p in content
                         if isinstance(p, dict) and p.get("type") == "text")
    return ""


def start_line_of(attachment):
    """The text of an intercom session-start line, or None. Only a hook's own
    record counts: the same line quoted in a conversation is a message."""
    if not isinstance(attachment, dict) or attachment.get("type") != "hook_success" \
            or attachment.get("hookEvent") != "SessionStart":
        return None
    for key in ("stdout", "content"):
        body = attachment.get(key)
        if isinstance(body, str) and START_RE.search(body):
            return body
    return None


def owner_words(said):
    """What a turn says from the owner: the text itself, a slash command as
    `/name <arguments>`, '' for markup with nothing of theirs in it."""
    if not MARKUP_RE.match(said):
        return said
    args = COMMAND_ARGS_RE.search(said)
    if not args or not args.group(1).strip():
        return ""
    name = COMMAND_NAME_RE.search(said)
    return ("%s %s" % (name.group(1) if name else "", args.group(1).strip())).strip()


def from_human(origin):
    return isinstance(origin, dict) and origin.get("kind") == "human"


def typed_by_person(record):
    origin = record.get("turnOrigin")
    if origin is not None:
        return origin == "human"
    return from_human(record.get("origin"))


def typed_text(record):
    """The raw text of a record a person typed, or None for any other record."""
    if record.get("isSidechain") or record.get("isMeta"):
        return None
    if record.get("type") == "attachment":
        a = record.get("attachment")
        if isinstance(a, dict) and a.get("type") == "queued_command" and not a.get("isMeta") \
                and a.get("commandMode", "prompt") == "prompt" and from_human(a.get("origin")):
            return text_of(a.get("prompt")).strip()
        return None
    # The summary a compaction leaves is marked as typed by a human,
    # but the model wrote it, retelling the session's corrections.
    if record.get("type") != "user" or record.get("isCompactSummary") or not typed_by_person(record):
        return None
    return text_of((record.get("message") or {}).get("content")).strip()


class Launch:
    """The prompt a session was started with: the first `user` record marked human,
    judged at the end of the transcript by the first start line (who started the
    session) and the last (what kind it is)."""

    def __init__(self):
        self.prompt, self.starts = None, []

    def see(self, record, raw):
        """Take one record with its typed_text(); True when it is the launch."""
        if record.get("type") == "attachment":
            start = start_line_of(record.get("attachment"))
            if start is not None:
                self.starts.append(start)
            return False
        if raw is None or self.prompt is not None:
            return False
        self.prompt = raw
        return True

    def typed_by_nobody(self):
        return self.prompt is not None and bool(self.starts) and bool(
            STARTED_BY_RE.search(self.starts[0])
            or (MAIL_RE.search(self.starts[-1]) and INTERCOM_COMMAND in self.prompt))


def records(path):
    """The records of a transcript, in order; a line still being written is skipped.
    OSError when the file does not open."""
    with open(path, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            try:
                record = json.loads(line)
            except ValueError:
                continue
            if isinstance(record, dict):
                yield record
