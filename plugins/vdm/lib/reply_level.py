"""reply_level.py — the model and effort a reply of a harness transcript ran on.

One reader for retro-corpus.py (every session, for a retrospective) and
session-level.py (one session, before a lesson is written). The harness records
each request it sends, `api-request`, with the model and the effort asked of it.
A reply is what comes after its request, so the level of the reply an owner's
turn answers is the last request before that turn:

  * not the first of the file: the level changes inside a session;
  * of the main thread only. A side request (a compaction, a title) or a
    subagent's may run on another model;
  * nothing recorded means not known. A default put there would hide the very
    case this exists for: from 2026-12-22 to 12-27 sessions ran at `medium`
    where `xhigh` was meant, and nobody saw it.

@see docs/tasks/learn-retro-see-effort/workitem.md, DL #1
"""

UNKNOWN = "unknown"
# The weakest first. A level outside the list has no rank: it is named, not compared.
RANKS = ("low", "medium", "high", "xhigh", "max")
# `repl_main_thread`, also with what the harness adds after a colon (an output
# style); `sdk` is the main thread of a session run without a terminal.
MAIN_THREAD = ("repl_main_thread", "sdk")


def request_level(record):
    """(model, effort) of a request of the main thread; None for any other record.
    A part the request does not name is UNKNOWN."""
    if record.get("type") != "api-request" or record.get("isSidechain") \
            or str(record.get("querySource") or "").split(":")[0] not in MAIN_THREAD:
        return None
    params = record.get("params")
    params = params if isinstance(params, dict) else {}
    config = params.get("output_config")
    effort = config.get("effort") if isinstance(config, dict) else None
    return str(params.get("model") or UNKNOWN), str(effort or UNKNOWN)


def highest_first(effort):
    """The sort key that puts the highest level first and what is not known last."""
    if effort in RANKS:
        return (0, -RANKS.index(effort), "")
    return (2, 0, "") if effort == UNKNOWN else (1, 0, effort)


def below(effort, asked):
    """Whether `effort` is a lower level than `asked`; False when either has no rank."""
    return effort in RANKS and asked in RANKS and RANKS.index(effort) < RANKS.index(asked)
