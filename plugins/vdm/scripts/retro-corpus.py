#!/usr/bin/env python3
"""retro-corpus.py — the owner's turns from every session on this machine, for a retrospective.

The shared rules layer (`~/.claude/vdm/rules.md`, delivered by shared-rules.sh)
grows one field case at a time, and nothing tells whether a rule works: no
session sees another. The harness keeps every session as a transcript, and a
transcript already holds the facts a retrospective needs, so this script only
reads them out (crystal `rules-retro`):

  * who typed a turn — the rule is lib/owner_turns.py, shared with
    owner-remarks.py;
  * what the assistant said just before it — a correction makes no sense
    without what it corrects (a 500-char tail lost the cause in 3 of 83 cases);
  * where the session ran — the first `cwd` of the transcript, not of the turn:
    a session that `cd`s into a subdirectory is still one project;
  * which rules the session actually had — the SessionStart attachment carries
    the text the hook printed. A date in a rule's `Origin` line is not that:
    on 01–07.10 the layer reached sessions only as a harness preview, and a
    rule counted from its date would be charged with failures in sessions
    that never saw it;
  * which model wrote that answer, at which effort — lib/reply_level.py, shared
    with session-level.py. A rule that failed at `medium` where `xhigh` was
    meant is not yet a rule that does not work, and it is not excused either
    (crystal `learn-retro-see-effort`).

Deciding whether a turn is a correction, and of which rule, is not done here:
that is judgment, and the skill hands it to the assistant chunk by chunk. A
keyword pre-filter was tried and caught about one known case in six. Reading
is in two passes because the assistant's text is three quarters of the bytes:
the first with `--assistant-cap 0` picks the corrections, the second reads
only those (`--only`) with the answer before each.

Each turn has an id, `<session>.<n>` — the first eight characters of the
session id and the turn's place in it — so a pick made on one run finds the
same turns on the next, while live sessions keep adding theirs. A launch that is
passed over keeps its number, so the ids of the turns after it are what they were.

The chunks hold people's names and other projects' text. They are written
outside any repository — by default into a fresh directory under the system
temp dir — readable by this user only, and are never committed.

Usage:
  retro-corpus.py [--projects-dir DIR] [--out DIR] [--since YYYY-MM-DD]
                  [--only FILE] [--chunk-bytes N] [--assistant-cap N] [--turn-cap N]

Writes <out>/layers.md (each distinct set of delivered rule headings, by id),
<out>/chunk-NNN.md (the turns), and prints a summary: per heading, how many
sessions received it and how many owner turns those sessions hold — the
denominator a count of corrections is read against — and the same two numbers for
each effort level.

Exit: 0 = written, 2 = usage error or nothing to read.
"""

import argparse
import collections
import glob
import os
import re
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "lib"))
from owner_turns import Launch, owner_words, records, text_of, typed_text  # noqa: E402
from reply_level import UNKNOWN, highest_first, request_level  # noqa: E402

LAYER_MARK = "Cross-project rules"
HEADING_RE = re.compile(r"(?m)^## (.+?)\s*$")
ID_RE = re.compile(r"\b[0-9A-Za-z-]{1,8}\.\d+\b")


def layer_of(attachment):
    """(headings, hidden) for the shared rules layer a hook attachment
    delivered, or None when it is some other hook's. What counts is what the
    session saw: when the harness put a long output into a file, only the
    preview was in context, and only the headings inside it were delivered."""
    if not isinstance(attachment, dict):
        return None
    command = str(attachment.get("command") or "")
    body = attachment.get("content")
    if not isinstance(body, str) or not body:
        body = str(attachment.get("stdout") or "")
    if "shared-rules.sh" not in command and LAYER_MARK not in body:
        return None
    hidden = body.lstrip().startswith("<persisted-output>")
    return tuple(HEADING_RE.findall(body)), hidden


def private_dir(path):
    """The output directory, readable by this user only — the chunks hold
    people's names and other projects' words. None names a fresh one under the
    temp dir (random suffix, mode 0700). A given path is created 0700, or, if it
    exists, must be a real directory of this user; it is then closed to others.
    → the path, or None with the reason printed."""
    if path is None:
        return tempfile.mkdtemp(prefix="vdm-retro-")
    try:
        os.makedirs(path, mode=0o700, exist_ok=True)
        st = os.lstat(path)
    except OSError as e:
        print("retro-corpus: cannot create --out: %s" % e, file=sys.stderr)
        return None
    if not os.path.isdir(path) or os.path.islink(path) or st.st_uid != os.getuid():
        print("retro-corpus: --out %s is not a directory of this user" % path, file=sys.stderr)
        return None
    os.chmod(path, 0o700)
    return path


def write_private(path, text):
    """Write a file only this user can read, never through a symlink."""
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | getattr(os, "O_NOFOLLOW", 0), 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write(text)
    os.chmod(path, 0o600)


def read_session(path, since, assistant_cap, turn_cap):
    """→ ([turn dict], launches passed over: 0 or 1) for one transcript, in order."""
    turns, layer, last_assistant, project, n = [], None, "", None, 0
    launch, launch_turn = Launch(), None
    level, answered = (UNKNOWN, UNKNOWN), False
    try:
        for rec in records(path):
            if rec.get("isSidechain"):
                continue
            cwd = rec.get("cwd")
            if project is None and isinstance(cwd, str) and cwd.strip("/"):
                project = os.path.basename(cwd.rstrip("/"))
            raw = typed_text(rec)
            is_first = launch.see(rec, raw)
            level = request_level(rec) or level
            kind = rec.get("type")
            if kind == "attachment":
                got = layer_of(rec.get("attachment"))
                if got is not None:
                    layer = got
            elif kind == "assistant":
                answered = True
                said = text_of((rec.get("message") or {}).get("content")).strip()
                if said:
                    last_assistant = said
            said = owner_words(raw) if raw else ""
            if not said:
                continue
            n += 1
            stamp = str(rec.get("timestamp") or "")
            if since and stamp[:10] < since:
                continue
            if len(said) > turn_cap:
                said = said[:turn_cap] + " […cut at %d chars]" % turn_cap
            before = last_assistant
            if assistant_cap <= 0:
                before = ""
            elif len(before) > assistant_cap:
                before = "[…] " + before[-assistant_cap:]
            session = str(rec.get("sessionId") or os.path.splitext(os.path.basename(path))[0])
            turns.append({
                "id": "%s.%d" % (session[:8], n),
                "project": project or os.path.basename(os.path.dirname(path)),
                "session": session,
                "date": stamp[:10],
                "layer": layer,
                "model": level[0],
                "effort": level[1],
                "answered": answered,
                "assistant": before,
                "owner": said,
            })
            if is_first:
                launch_turn = turns[-1]
    except OSError:
        return [], 0
    if launch_turn is not None and launch.typed_by_nobody():
        turns.remove(launch_turn)
        return turns, 1
    return turns, 0


def main(argv):
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("--projects-dir", default=os.path.expanduser("~/.claude/projects"))
    ap.add_argument("--out")
    ap.add_argument("--since")
    ap.add_argument("--only", help="a file naming the turn ids to keep")
    ap.add_argument("--chunk-bytes", type=int, default=200000)
    ap.add_argument("--assistant-cap", type=int, default=1000)
    ap.add_argument("--turn-cap", type=int, default=4000)
    args = ap.parse_args(argv)
    if args.since and not re.fullmatch(r"\d{4}-\d{2}-\d{2}", args.since):
        print("retro-corpus: --since wants YYYY-MM-DD", file=sys.stderr)
        return 2
    only = None
    if args.only:
        try:
            only = set(ID_RE.findall(open(args.only, encoding="utf-8").read()))
        except OSError as e:
            print("retro-corpus: cannot read --only: %s" % e, file=sys.stderr)
            return 2
        if not only:
            print("retro-corpus: no turn ids in %s" % args.only, file=sys.stderr)
            return 2
    files = sorted(glob.glob(os.path.join(args.projects_dir, "*", "*.jsonl")))
    if not files:
        print("retro-corpus: no transcripts under %s" % args.projects_dir, file=sys.stderr)
        return 2

    turns, launches = [], 0
    for path in files:
        got, launched = read_session(path, args.since, args.assistant_cap, args.turn_cap)
        turns.extend(got)
        launches += launched
    # The denominator is counted before --only narrows the turns: a pick is
    # read against every session that could have produced it.
    sessions = collections.defaultdict(set)
    turns_with = collections.Counter()
    for t in turns:
        if t["layer"] is not None:
            for h in t["layer"][0]:
                # Whole, and by level: a session that changed its level belongs to
                # each of them, so the whole is counted apart, not summed.
                for key in (h, (h, t["effort"])):
                    sessions[key].add(t["session"])
                    turns_with[key] += 1
    total = turns
    levels = sorted({t["effort"] for t in total}, key=highest_first)
    if only is not None:
        turns = [t for t in turns if t["id"] in only]
    if not turns:
        print("retro-corpus: no turns typed by a person in %d transcript(s)%s"
              % (len(files), " match --only" if only is not None else ""), file=sys.stderr)
        return 2
    turns.sort(key=lambda t: (t["date"], t["project"], t["session"]))

    out = private_dir(args.out)
    if out is None:
        return 2

    # Layers by id, in order of first appearance. L0 is "no layer in this
    # session", a fact of its own (a harness or a project without the hook),
    # not a gap in the data.
    ids, layers = {}, []
    for t in total:
        if t["layer"] is not None and t["layer"] not in ids:
            ids[t["layer"]] = "L%d" % (len(layers) + 1)
            layers.append(t["layer"])
    doc = ["# Rule layers the sessions received\n\n", "L0 — no rules layer in the session.\n\n"]
    for layer in layers:
        heads, hidden = layer
        doc.append("## %s — %d rule(s)%s\n\n" % (
            ids[layer], len(heads), ", the harness showed only a preview" if hidden else ""))
        doc.append("".join("- %s\n" % h for h in heads) + "\n")
    files = [("layers.md", "".join(doc))]

    chunks, buf, n = [], [], 0
    for t in turns:
        # The owner's lines after the first are indented: a pasted `### ` must
        # not read as the next entry's heading.
        ran_on = "level unknown" if t["model"] == t["effort"] == UNKNOWN \
            else "%s %s" % (t["model"], t["effort"])
        entry = "### %s · %s · %s · %s · %s\n" % (t["id"], t["project"], t["date"],
                                                  ids.get(t["layer"], "L0"), ran_on)
        if args.assistant_cap > 0:
            entry += "ASSISTANT: %s\n" % (t["assistant"].replace("\n", " ") or "—")
        entry += "OWNER: %s\n\n" % t["owner"].replace("\n", "\n  ")
        size = len(entry.encode("utf-8"))
        if buf and n + size > args.chunk_bytes:
            chunks.append(buf)
            buf, n = [], 0
        buf.append(entry)
        n += size
    if buf:
        chunks.append(buf)
    files += [("chunk-%03d.md" % k, "".join(buf)) for k, buf in enumerate(chunks, 1)]
    for name, text in files:
        try:
            write_private(os.path.join(out, name), text)
        except OSError as e:
            # A symlink planted where a chunk goes ends here (O_NOFOLLOW).
            print("retro-corpus: cannot write %s: %s" % (os.path.join(out, name), e), file=sys.stderr)
            return 2

    print("retro-corpus: %d turn(s) by a person, %d session(s), %d project(s), %s → %s"
          % (len(total), len({t["session"] for t in total}), len({t["project"] for t in total}),
             min(t["date"] for t in total) or "?", max(t["date"] for t in total) or "?"))
    if launches:
        print("passed over: %d launch prompt(s) nobody typed" % launches)
    if only is not None:
        print("kept: %d of %d id(s) named in %s" % (len(turns), len(only), args.only))
        kept = collections.Counter(t["effort"] for t in turns)
        print("kept by level: %s" % ", ".join("%s %d" % (e, kept[e]) for e in levels if kept[e]))
    print("written: %s — layers.md and %d chunk(s)" % (out, len(chunks)))
    print("level of the reply each turn answers:")
    for effort in levels:
        at = [t for t in total if t["effort"] == effort]
        if effort == UNKNOWN:
            says = "%d before the first reply of the session" % sum(1 for t in at if not t["answered"])
        else:
            says = ", ".join("%s %d" % m for m in
                             collections.Counter(t["model"] for t in at).most_common())
        print("\t%s\t%d turn(s) — %s" % (effort, len(at), says))
    print("a level's column is sessions/turns; a session that changed its level is in each of its "
          "columns and once in `sessions`")
    print("\t".join(["delivered", "sessions", "turns"] + levels + ["rule"]))
    for h in sorted((h for h in sessions if isinstance(h, str)), key=lambda h: (-len(sessions[h]), h)):
        by_level = ["%d/%d" % (len(sessions.get((h, e), ())), turns_with[(h, e)]) for e in levels]
        print("\t".join(["", str(len(sessions[h])), str(turns_with[h])] + by_level + [h]))
    none = collections.Counter(t["effort"] for t in total if t["layer"] is None)
    if none:
        print("\t".join(["", "—", str(sum(none.values()))] + ["—/%d" % none[e] for e in levels]
                        + ["(no rules layer in the session)"]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
