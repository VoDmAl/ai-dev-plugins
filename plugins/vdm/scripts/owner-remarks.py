#!/usr/bin/env python3
"""owner-remarks.py — what the owner said in this session that no file of the project holds.

A remark that rides on an answer to something else ("skip that one", "by the way…") is
acted on in the chat and written nowhere, and every other check of the suite starts
from files. This one starts from the owner's words: each sentence of theirs in the
transcript is looked for in the files written since the session began, and those with
no trace are printed, to be read before anyone says "everything is recorded".

It is a list to read, not a gate. In the field case 52 of 194 sentences had no trace
and one of them was a loss; the rest were questions, requests carried out, or recorded
in other words. It blocks nothing and writes nothing: the owner's words go to the
output only. And a trace is RUN words in a row, no more — it does not say that the
record is right, or that the line holding it is still open.

Whose words: lib/owner_turns.py. The session: its own, by CLAUDE_CODE_SESSION_ID,
never "the newest transcript" — another session of the same project may be running.

Where a trace is looked for, in files changed since the first turn read:
  * the project — committed or not, ignored by git or not (crystals may be kept out
    of git); code too: a remark can live in a comment;
  * the homes outside it that `wrap` itself names: the project's memory in the harness's
    directory, the shared rules and the owner's facts (~/.claude/vdm/), and the letters
    this session sent. Without them every lesson would stand here as lost.
Older files are left out: they hold common runs of words by chance. So are transcripts,
logs and JSON (data, not a record), Syncthing's conflict copies, and a saved output of
this very command.

Usage:
  owner-remarks.py [--since YYYY-MM-DD] [--root DIR]... [--session ID | --transcript FILE]

  --since   only the turns from that local day on
  --root    the project's directory; default: the repository the session started in.
            Repeat it when the work was recorded in several

Exit: 0 — the sentences were checked, whatever was found; 2 — nothing was checked, and
the line says why.

@see docs/tasks/owner-side-remarks-trace/workitem.md
"""

import argparse
import datetime
import glob
import json
import os
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "lib"))
from owner_turns import Launch, owner_words, records, typed_text  # noqa: E402

NAME = "owner-remarks"
RUN = 4              # words in a row that make a trace
SHORTEST = RUN + 1   # a sentence of fewer words is counted, not judged
SHOWN = 300          # characters of a sentence printed
BIG = 2 * 1024 * 1024
PRUNED = {".git", "node_modules", "vendor", ".venv", "venv", "__pycache__", ".cache"}
DATA = (".jsonl", ".json", ".log")
WORD_RE = re.compile(r"[^\W_]+")
SENTENCE_RE = re.compile(r"(?<=[.?!…])\s+|\n+")
PASTED_RE = re.compile(r"<pasted_content\b.*?</pasted_content[^>]*>|^```.*?^```", re.S | re.M)
REMINDER_RE = re.compile(r"<system-reminder>.*?</system-reminder>", re.S)
COMMAND_RE = re.compile(r"^/[\w:-]+\s+")


def words(text):
    return WORD_RE.findall(text.lower().replace("ё", "е"))


def runs(ws):
    return zip(*(ws[i:] for i in range(RUN)))


def local(stamp):
    """The local time of a transcript's UTC stamp, or None."""
    try:
        return datetime.datetime.fromisoformat(stamp.replace("Z", "+00:00")).astimezone()
    except ValueError:
        return None


def read_turns(path):
    """→ ([(local time or None, text)], cwd the session started in, answers given in
    question dialogs — they carry no mark of who typed them —, was a launch passed over)."""
    turns, cwd, dialogs, launch, launch_at = [], None, 0, Launch(), None
    for rec in records(path):
        if cwd is None and isinstance(rec.get("cwd"), str):
            cwd = rec["cwd"]
        result = rec.get("toolUseResult")
        if isinstance(result, dict) and isinstance(result.get("answers"), dict):
            dialogs += 1
        raw = typed_text(rec)
        if launch.see(rec, raw):
            launch_at = len(turns)
        said = owner_words(raw) if raw else ""
        if said or launch_at == len(turns):
            turns.append((local(str(rec.get("timestamp") or "")), said))
    launched = launch_at is not None and launch.typed_by_nobody()
    if launched:
        del turns[launch_at]
    return [t for t in turns if t[1]], cwd, dialogs, launched


def repository(path):
    """The repository `path` is in, or `path` itself."""
    top = path
    while True:
        if os.path.exists(os.path.join(top, ".git")):
            return top
        up = os.path.dirname(top)
        if up == top:
            return path
        top = up


def texts(top, since, only=None):
    """The text of each file under `top` changed since then; `only(text)` narrows them."""
    for where, dirs, names in os.walk(top):
        dirs[:] = [d for d in dirs if d not in PRUNED]
        for name in names:
            if ".sync-conflict-" in name or name.lower().endswith(DATA):
                continue
            text = read_text(os.path.join(where, name), since)
            if text is not None and (only is None or only(text)):
                yield text


def read_text(path, since):
    try:
        st = os.stat(path)
        if st.st_mtime < since or st.st_size > BIG or not os.path.isfile(path):
            return None
        with open(path, "rb") as fh:
            body = fh.read()
    except OSError:
        return None
    if b"\0" in body or body.startswith((NAME + ":").encode()):
        return None
    return body.decode("utf-8", "replace")


def letters_root(home):
    """Where the letters are — the order of intercom_store_root in intercom-common.sh."""
    root = os.environ.get("VDM_INTERCOM_ROOT")
    if not root:
        try:
            with open(os.path.join(home, ".claude", "vdm-plugins.json"), encoding="utf-8") as fh:
                root = json.load(fh)["intercom"]["root"]
        except (OSError, ValueError, KeyError, TypeError):
            root = None
    return os.path.expanduser(root) if root else os.path.join(home, ".claude", "vdm", "intercom")


def nothing(why):
    print("%s: NOT CHECKED — %s. Do not say that everything is recorded." % (NAME, why))
    return 2


def main(argv):
    ap = argparse.ArgumentParser(prog=NAME + ".py", description="The owner's sentences from this "
                                 "session with no trace in the project's files. Blocks and writes nothing.")
    ap.add_argument("--since", help="only the turns from this local day on, YYYY-MM-DD")
    ap.add_argument("--root", action="append", help="the project's directory (repeatable)")
    ap.add_argument("--session", default=os.environ.get("CLAUDE_CODE_SESSION_ID", ""))
    ap.add_argument("--transcript")
    args = ap.parse_args(argv)
    if args.since and not re.fullmatch(r"\d{4}-\d{2}-\d{2}", args.since):
        return nothing("--since wants YYYY-MM-DD")

    home = os.path.expanduser("~")
    config = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(home, ".claude")
    path, session = args.transcript, args.session
    if path:
        session = os.path.splitext(os.path.basename(path))[0]
    elif not re.fullmatch(r"[A-Za-z0-9-]+", session):
        return nothing("this session's id is not known (CLAUDE_CODE_SESSION_ID); name it with --session")
    else:
        found = glob.glob(os.path.join(config, "projects", "*", session + ".jsonl"))
        if not found:
            return nothing("no transcript of session %s here" % session)
        path = max(found, key=os.path.getmtime)
    try:
        turns, cwd, dialogs, launched = read_turns(path)
    except OSError as e:
        return nothing("the transcript does not open: %s" % e)
    if args.since:
        turns = [t for t in turns if t[0] is None or t[0].strftime("%Y-%m-%d") >= args.since]
    if not turns:
        return nothing("no turn typed by the owner in session %s%s%s"
                       % (session[:8], " since " + args.since if args.since else "",
                          " (the prompt it was started with is not theirs)" if launched else ""))

    roots = args.root or [repository(cwd or os.getcwd())]
    for r in roots:
        if not os.path.isdir(r):
            return nothing("no directory %s; name the project with --root" % r)
        if os.path.realpath(r) in (os.path.realpath(home), os.path.sep):
            return nothing("the session did not start in a project; name one with --root")

    said, short, pasted, wanted = [], 0, 0, set()
    for when, text in turns:
        text, n = PASTED_RE.subn("\n", REMINDER_RE.sub("\n", text))
        pasted += n
        for sentence in SENTENCE_RE.split(COMMAND_RE.sub("", text)):
            ws = words(sentence)
            if len(ws) >= SHORTEST:
                mine = set(runs(ws))
                wanted |= mine
                said.append((when, sentence.strip(), mine))
            elif ws:
                short += 1

    # With no time on any turn nothing is too old: every file counts.
    times = [t[0] for t in turns if t[0] is not None]
    since = min(times).timestamp() if times else 0
    letter = re.compile(r"(?m)^from-session: *\"?%s\b" % re.escape(session))
    store = letters_root(home)
    places = [("project file(s)", [t for r in roots for t in texts(r, since)])]
    places.append(("memory", list(texts(os.path.join(os.path.dirname(path), "memory"), since))))
    places.append(("shared rules", [t for n in ("rules.md", "owner.md") for t in
                                    [read_text(os.path.join(home, ".claude", "vdm", n), since)] if t]))
    places.append(("letter(s) of this session", list(texts(store, since, lambda t: letter.search(t[:4000])))))
    have = set()
    for _, bodies in places:
        for body in bodies:
            have.update(r for r in runs(words(body)) if r in wanted)

    lost = [(when, s) for when, s, mine in said if not mine & have]
    day = min(times).strftime("%Y-%m-%d") if times else "an unknown day"
    print("%s: %d of %d sentence(s) without a trace — session %s, %d turn(s) of the owner since %s"
          % (NAME, len(lost), len(said), session[:8], len(turns), day))
    last = None
    for when, s in lost:
        if when != last or last is None:
            print("--- %s" % (when.strftime("%Y-%m-%d %H:%M %Z") if when else "no time"))
            last = when
        s = re.sub(r"\s+", " ", s)
        print("  · %s" % (s if len(s) <= SHOWN else s[:SHOWN] + "…"))
    left = ["%d of fewer than %d words" % (short, SHORTEST)] if short else []
    left += ["%d pasted block(s)" % pasted] if pasted else []
    left += ["%d answer(s) in question dialogs" % dialogs] if dialogs else []
    if left:
        print("not judged: " + ", ".join(left))
    print("looked in, changed since then: " + ", ".join("%d %s" % (len(b), what) for what, b in places)
          + " — " + ", ".join(roots))
    if lost:
        print("Give each line the file that holds it, or «nothing to record».")
    if said:
        print("A trace is %d words in a row: it does not say the record is right, or still open." % RUN)
    else:
        print("No sentence was long enough to judge: this is not «everything is recorded».")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
