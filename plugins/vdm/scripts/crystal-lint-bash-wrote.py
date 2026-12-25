#!/usr/bin/env python3
"""crystal-lint-bash-wrote.py — which of the named files last changed while a shell command
of this session was running.

    crystal-lint-bash-wrote.py <path>...      a PostToolUse(Bash) payload on stdin
    → one line per such file: <path>\t<when>

`crystal-lint.sh --bash-hook` used to take every workitem that differs from HEAD
for one the command had changed, and said so after `cat`, `ls` and `git status`
(crystal-lint-bash-false-change). Here two things already on disk are compared,
and nothing is kept between the runs:

- the ctime of the file. Not the mtime: `cp -p` and `mv` carry an old one along;
- the intervals of this session's shell commands, from the transcript, where the
  harness has the call by the time the hook runs. This command, from its start to
  now, and the earlier ones the hook never checked: a command that failed gets no
  PostToolUse, and one that never says `workitem` is dropped before any process
  starts. The walk back ends at the last command the hook did check.

A Write or an Edit falls into no interval: its own gates have reported on it. In
one message with a shell call it comes after the call's own line, so an interval
opens no earlier than the last result of a write tool.

Without the call in the transcript the start is counted back from now by
`duration_ms`, with SLACK for the time the hook took to start; without that too,
the last FRESH seconds. What stays unseen: a file written by a command left in
the background after its call has returned, and what a subagent's commands wrote
when the session itself looks — the transcripts are separate.

@see docs/tasks/crystal-lint-bash-false-change/workitem.md, DL #5
"""
import json
import os
import sys
import time
from datetime import datetime

SLACK = 5
FRESH = 300
WRITE_TOOLS = ("Write", "Edit", "MultiEdit", "NotebookEdit")
WORD = b"workitem"          # the word crystal-lint.sh drops a payload without
TAILS = (1 << 20, 1 << 23, 1 << 26)


def moment(stamp):
    """ISO time of a transcript line → seconds, or None."""
    try:
        return datetime.fromisoformat(stamp.replace("Z", "+00:00")).timestamp()
    except (AttributeError, ValueError):
        return None


def transcript_of(payload):
    """The transcript that holds this call: a subagent has its own."""
    path = payload.get("transcript_path")
    if not isinstance(path, str) or not path:
        return None
    agent = payload.get("agent_id")
    if isinstance(agent, str) and agent:
        own = os.path.join(os.path.splitext(path)[0], "subagents", "agent-%s.jsonl" % agent)
        if os.path.isfile(own):
            return own
    return path


def calls_in(raw):
    """→ ([[id, tool, start, end, failed, says the word, command]…] in order)."""
    calls, by_id = [], {}
    for line in raw.split(b"\n"):
        if b'"tool_use"' not in line and b'"tool_result"' not in line:
            continue
        try:
            entry = json.loads(line)
        except ValueError:
            continue
        if not isinstance(entry, dict) or entry.get("type") not in ("assistant", "user"):
            continue
        at = moment(entry.get("timestamp"))
        content = (entry.get("message") or {}).get("content")
        if at is None or not isinstance(content, list):
            continue
        for block in content:
            if not isinstance(block, dict):
                continue
            if block.get("type") == "tool_use":
                asked = block.get("input") or {}
                call = [block.get("id"), block.get("name"), at, None, False,
                        WORD in line, str(asked.get("command", ""))]
                calls.append(call)
                by_id[call[0]] = call
            elif block.get("type") == "tool_result":
                call = by_id.get(block.get("tool_use_id"))
                if call:
                    call[3], call[4] = at, bool(block.get("is_error"))
                    call[5] = call[5] or WORD in line
    return calls


def intervals(calls, own_id):
    """→ (intervals, closed): [(start, end or None, command)…], this command's
    first; closed — the walk back met a call the hook had checked."""
    here = next((i for i, c in enumerate(calls) if c[0] == own_id), None)
    if here is None:
        return [], False
    written = sorted(c[3] for c in calls if c[1] in WRITE_TOOLS and c[3] is not None)

    def opened(start, end):
        return max([start] + [w for w in written if end is None or w <= end])

    found = [(opened(calls[here][2], None), None, calls[here][6])]
    for _, tool, start, end, failed, word, command in reversed(calls[:here]):
        if tool != "Bash" or end is None:
            continue
        if word and not failed:
            return found, True
        found.append((opened(start, end), end, command))
    return found, False


def short(command):
    text = " ".join(command.split())
    return "`%s`" % (text[:100] + ("…" if len(text) > 100 else ""))


def spans(payload):
    """→ [(start, end or None, what to say of a file that changed in it)…]"""
    found = []
    path = transcript_of(payload)
    try:
        size = os.path.getsize(path) if path else 0
        for tail in TAILS if size else ():
            with open(path, "rb") as fh:
                fh.seek(max(0, size - tail))
                found, closed = intervals(calls_in(fh.read()), payload.get("tool_use_id"))
            if closed or tail >= size:
                break
    except OSError:
        found = []
    if not found:
        took = payload.get("duration_ms")
        if isinstance(took, (int, float)) and not isinstance(took, bool):
            return [(time.time() - took / 1000.0 - SLACK, None,
                     "changed while this command ran, or seconds before it")]
        return [(time.time() - FRESH, None,
                 "changed in the last five minutes; when this command started is not known")]
    out = [(found[0][0], None, "changed while this command ran: %s" % short(found[0][2]))]
    for start, end, command in found[1:]:
        out.append((start, end, "changed while an earlier command of this session ran, one this check "
                    "never saw (it failed, or never said `workitem`): %s" % short(command)))
    return out


def main(paths):
    payload = json.load(sys.stdin)
    looked = spans(payload if isinstance(payload, dict) else {})
    for path in paths:
        try:
            changed = os.stat(path).st_ctime
        except OSError:
            continue
        for start, end, said in looked:
            if changed >= start and (end is None or changed <= end):
                sys.stdout.write("%s\t%s\n" % (path, said))
                break
    return 0


if __name__ == "__main__":
    # The names go out as the bytes they came in as, whatever the locale says.
    sys.stdout.reconfigure(encoding="utf-8", errors="surrogateescape")
    sys.exit(main(sys.argv[1:]))
