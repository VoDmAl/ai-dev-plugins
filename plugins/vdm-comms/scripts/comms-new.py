#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""comms-new — scaffold an outgoing draft for a channel.

    comms-new.py --channel <channel> --to <slug> --track <track path>
                 [--name <how the heading names them>] [--subject <text>]
                 [--goal <text>] [--cc <slug or address>]...
                 [--initiative <why we write>]
                 [--text <text> | --body <file, or - for stdin>]
                 [--project-root <dir>]

Writes `<track>/comms/<today>-<to>-out.md` and prints its path. The header is
the one the PROJECT's `comms.letter-form` asks of that channel — the same
reader the linter uses, so the scaffold and the check cannot disagree:

  * `draft: true` — the plugin's own draft marker;
  * `drafted-by: <project>/<session id>` — the session that runs this call, when
    there is one (`comms_author.py`); run by a person, the letter has no such line;
  * `initiative: <today> — <why>` — only with `--initiative`: the owner did not ask
    for this letter, and decides whether it goes (`comms_initiative.py`);
  * `channel:` — declared at the one moment it is known;
  * `register:` — the project's `comms.register`, when declared; a letter to a
    different kind of reader changes it (skill `letters` § 6);
  * `to:` — the recipient's slug, and `cc:` for every `--cc`: where a reader of
    the file (`comms-letter.py`) finds whom the letter goes to;
  * `goal:` — present and EMPTY unless `--goal` gives it. The goal is not
    something a scaffold can know; a project that switched on the `goal`
    element gets a reminder from the linter at the first edit, until the goal
    is written;
  * a subject line, when the channel owes one (`--subject` fills it);
  * the recipients line with its blind-copy segment, when the project asks for
    `recipients` — every segment `—` until it is filled;
  * an empty `reviewed:` and an empty `**Rests on:**` line, when the project
    asks for `reviewed` / `rests-on` — the linter names both until they are
    filled (skill `letters` § 15);
  * the separator, when the project asks for one.

Why it exists (field report, program, 2026-09-26): with no scaffold, an
SMS draft was made by copying a neighbouring letter's header, and the copy
carried that letter's habits along. A neighbour is evidence of what someone
once wrote, not of what the project asks for.

`--to` is the file-name slug, in latin letters as in `people/`; `--name` is how
the heading addresses them (`--to kovalenko --name 'Пётр Коваленко'`). The first
field try passed a Cyrillic name to `--to` and got a Cyrillic file name — a
repository that names its letters in latin now has one that sorts, greps and
lists differently from the rest.

After the checklist it prints what `people/` says about the recipient — `trust`,
the From pairs, the next step (`comms_people.py`). That is the moment a hand
finds out the letter is not its to write, before a word of it exists.

WITH A TEXT the letter is written whole in one call (the access layer,
2026-11-03, with the owner's word of 2026-10-29: a «Thanks, received» took
three steps — this scaffold, an edit by hand, the mail draft; the file is made
by the tool, and the friction of a short reply is the template's to take):

    comms-new.py --channel email --to <slug> --track <track> --subject 'RE: …' \
                 --goal '<what changes once it is read>' --text 'Thanks, received.'

  * `--text` is the text itself, for one line; `--body <file>` takes several
    paragraphs from a file as they stand, `--body -` from stdin — the flag
    `intercom send` takes a text by;
  * the text goes below a separator WHETHER OR NOT the project's form asks for
    one: without it the heading and the subject line would be part of what is
    sent (`comms_unwrap.outgoing` — the whole body when there is no separator);
  * the linter then reads the file, and its verdict is printed with the path —
    a file made through Bash meets no Write hook, so this call is the one
    moment the check is free. Exit 3 says the file is written and the form
    still owes something (a goal, a subject); the lines above say what.

An existing file is never overwritten, and a track that is a FILE (it has no
`comms/`) is refused. Exit: 0 written, 1 refused, 2 bad arguments, 3 written
with a text and the linter still names something.

    comms-new.py --in <letter from the intercom store> (--track <track> | --dir <dir>)

Files an incoming letter from another agent as it came: `<date>-<slug>-in.md`
in the track's `comms/` (or in `--dir`, a project's own folder for agents'
correspondence), the date the letter's own, a `# ← <from>` heading and one
service line, and below them the letter's body byte for byte — compared after
the write, and refused if it differs. The envelope and the store's banner are
not the letter and stay out. Why (the parse-practice survey, 2026-10): two
projects keep agents' letters in their own files, one with a script of its own,
one by a step in its instructions; a letter not filed there read later as
"they never answered". Mail is not taken here — skill `meetings`, *Incoming
mail*.
"""
from __future__ import annotations

import argparse
import os
import re
import shlex
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import comms_author  # noqa: E402
import comms_config as cfgmod  # noqa: E402
import comms_initiative as initiativemod  # noqa: E402

SLUG_RE = re.compile(r"[^0-9a-z]+")


def slug_of(text):
    """`Anna Petrova` → `anna-petrova`; the file name, not the address. None when
    the text holds letters outside latin — those are a name, not a slug."""
    text = str(text).strip()
    if any(ch.isalpha() and not ch.isascii() for ch in text):
        return None
    return SLUG_RE.sub("-", text.lower()).strip("-")


PLAIN_RE = re.compile(r"^[^\W_][\w .,;!?()/@+«»—–'-]*$")
NOT_PLAIN = ("null", "~", "true", "false", "yes", "no")


def yaml_lines(key, value):
    """`key: value` as frontmatter lines every reader takes back word for word:
    on one line when the text is plain, a `|-` block otherwise. A colon, a `#`
    or a quote inside a one-line scalar is where the vendored reader and a full
    YAML parser stop agreeing; a block is read the same by both."""
    value = " ".join(str(value).split())
    if not value:
        return ["%s:" % key]
    if PLAIN_RE.match(value) and value.lower() not in NOT_PLAIN and not value.endswith(" "):
        return ["%s: %s" % (key, value)]
    return ["%s: |-" % key, "  " + value]


def render(cfg, channel, to, subject, slug=None, goal="", cc=(), text=None, author=None,
           initiative=None):
    lab = cfgmod.labels(cfg)
    need = cfgmod.form_need(cfg, channel) or []
    # One line each, whatever was passed: a subject is often the one of a letter
    # that came, and a line break in it would open a line of its own in the file
    # — a second separator, a 📎 section, a recipients line.
    to, subject = " ".join(str(to).split()), " ".join(str(subject or "").split())
    lines = ["---", "draft: true"]
    if author:
        lines += yaml_lines("drafted-by", author)
    if initiative:
        lines += yaml_lines(initiativemod.KEY, initiative)
    lines.append("channel: %s" % channel)
    if slug:
        lines.append("to: %s" % slug)   # where a reader of the file finds the recipient
    if cc:
        lines += ["cc:"] + ["  - %s" % c for c in cc]
    if cfg.get("register") in cfgmod.REGISTERS:
        lines.append("register: %s" % cfg["register"])   # the project's; edit it for a different reader
    lines += yaml_lines("goal", goal)
    if "reviewed" in need:
        lines.append("reviewed:")   # empty until the second reader went through it (letters § 15)
    lines += ["---", "", "# → %s" % to, ""]
    if "subject" in need:
        lines += ["**%s**: %s" % (lab["letter-subject"], subject or ""), ""]
    if "recipients" in need:
        # The blind copy is written out, `—` until decided (skill `letters` § 5).
        lines += ["**%s:** — · **%s:** — · **%s:** —" % (lab["letter-to"], lab["letter-cc"], lab["letter-bcc"]), ""]
    if "rests-on" in need:
        # Empty: what the claim rests on is the one thing a scaffold cannot know.
        lines += ["**%s:**" % lab["letter-rests-on"], ""]
    if text is not None:
        # A text is always set off: with no separator the whole body is what goes out.
        lines += ["---", "", text, ""]
    elif "separator" in need:
        lines += ["---", "", lab["letter-text"], ""]
    return "\n".join(lines)


def text_of(args):
    """(text, error) from `--text` / `--body`; (None, None) when neither is given."""
    if args.text is not None and args.body is not None:
        return None, "--text or --body, not both"
    if args.text is None and args.body is None:
        return None, None
    if args.text is not None:
        raw = args.text
    else:
        try:
            if args.body == "-":
                raw = sys.stdin.read()
            else:
                with open(args.body, encoding="utf-8") as fh:
                    raw = fh.read()
        except (OSError, UnicodeDecodeError) as exc:
            return None, "cannot read the text from %s (%s)" % (args.body, exc)
    lines = raw.replace("\r\n", "\n").split("\n")
    while lines and not lines[0].strip():
        lines.pop(0)
    while lines and not lines[-1].strip():
        lines.pop()
    if not lines:
        return None, "the text is empty — a letter with a text needs one; drop the flag for a bare scaffold"
    return "\n".join(lines), None


ENVELOPE_RE = re.compile(r"\A---\n(.*?)\n---\n", re.S)
ENVELOPE_KEY_RE = re.compile(r'^([A-Za-z][\w-]*):[ \t]*"?(.*?)"?[ \t]*$', re.M)


def incoming_from_store(text):
    """(fields, body) of a letter from the intercom store, or None when the
    text is not one. The body is what follows the envelope and the store's
    `> 📤 **FROM:**` banner, as it stands — nothing is re-encoded or stripped
    at its end."""
    m = ENVELOPE_RE.match(text)
    if not m:
        return None
    fields = dict(ENVELOPE_KEY_RE.findall(m.group(1)))
    if not fields.get("intercom") or not fields.get("from") or not fields.get("slug"):
        return None
    rest = text[m.end():]
    lines = rest.split("\n")
    i = 0
    while i < len(lines) and not lines[i].strip():
        i += 1
    if i < len(lines) and lines[i].startswith(">") and "FROM:" in lines[i]:
        while i < len(lines) and lines[i].startswith(">"):
            i += 1
        while i < len(lines) and not lines[i].strip():
            i += 1
    return fields, "\n".join(lines[i:])


def letter_date(created):
    """The letter's own date, on this machine's calendar: `created:` is UTC, and
    after 20:00 in the Americas its UTC date is already tomorrow."""
    import datetime
    try:
        moment = datetime.datetime.fromisoformat(str(created).strip().replace("Z", "+00:00"))
    except ValueError:
        return None
    if moment.tzinfo is not None:
        moment = moment.astimezone()
    return moment.date()


def file_incoming(root, args):
    try:
        with open(args.incoming, encoding="utf-8") as fh:
            text = fh.read()
    except (OSError, UnicodeDecodeError) as exc:
        print("✖ cannot read %s (%s)" % (args.incoming, exc), file=sys.stderr)
        return 1
    parsed = incoming_from_store(text)
    if parsed is None:
        print("✖ %s is not a letter from the intercom store (no envelope with `intercom:`, `from:`, "
              "`slug:`); mail goes by skill `meetings`, *Incoming mail*" % args.incoming, file=sys.stderr)
        return 1
    fields, body = parsed
    if args.track and args.dir:
        print("✖ --track or --dir, not both", file=sys.stderr)
        return 2
    if args.track:
        track = args.track.strip().strip("/")
        track_dir = os.path.join(root, track)
        if not os.path.isdir(track_dir):
            why = ("is a file track — it has no comms/ to hold a letter"
                   if os.path.isfile(track_dir + ".md") else "does not exist")
            print("✖ track `%s` %s" % (track, why), file=sys.stderr)
            return 1
        folder = os.path.join(track_dir, "comms")
    elif args.dir:
        folder = os.path.join(root, args.dir.strip())
    else:
        print("✖ --in needs --track <track> or --dir <folder>", file=sys.stderr)
        return 2
    day = letter_date(fields.get("created", "")) or cfgmod.today()
    slug = slug_of(fields["slug"]) or "letter"
    path = os.path.join(folder, "%s-%s-in.md" % (day.isoformat(), slug))
    if os.path.exists(path):
        print("✖ %s already exists — a letter is never overwritten" % os.path.relpath(path, root),
              file=sys.stderr)
        return 1
    head = ["---", "channel: intercom", "from: %s" % fields["from"], "intercom-slug: %s" % fields["slug"]]
    if fields.get("created"):
        head.append("received: %s" % fields["created"])
    if fields.get("reply-to"):
        head.append("reply-to: %s" % fields["reply-to"])
    head += ["---", "", "# ← %s" % fields["from"], "",
             "> Incoming, intercom `%s`%s. The text below is as it came." % (
                 fields["slug"], (", sent %s" % fields["created"]) if fields.get("created") else ""),
             "", ""]
    os.makedirs(folder, exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="") as fh:
        fh.write("\n".join(head) + body)
    with open(path, encoding="utf-8", newline="") as fh:
        written = fh.read()
    if not written.endswith(body):
        os.remove(path)
        print("✖ the body did not survive the write as it came — nothing is left behind",
              file=sys.stderr)
        return 1
    print(os.path.relpath(path, root))
    print("body: %d bytes, as it came (compared after writing)" % len(body.encode("utf-8")))
    return 0


def main(argv):
    ap = argparse.ArgumentParser(prog="comms-new", add_help=True)
    ap.add_argument("--in", dest="incoming", default=None)
    ap.add_argument("--dir", default=None)
    ap.add_argument("--channel", default=None)
    ap.add_argument("--to", default=None)
    ap.add_argument("--track", default=None)
    ap.add_argument("--name", default="")
    ap.add_argument("--subject", default="")
    ap.add_argument("--goal", default="")
    ap.add_argument("--cc", action="append", default=[])
    ap.add_argument("--initiative", default=None)
    ap.add_argument("--text", default=None)
    ap.add_argument("--body", default=None)
    ap.add_argument("--project-root", default=None)
    args = ap.parse_args(argv)

    root = os.path.abspath(args.project_root or cfgmod.project_root_of(os.getcwd()))
    cfg, cfg_err = cfgmod.load(root)
    if cfg_err:
        print("✖ %s" % cfg_err, file=sys.stderr)
        return 1
    if args.incoming:
        return file_incoming(root, args)
    if not args.channel or not args.to or not args.track:
        print("✖ a draft needs --channel, --to and --track (or --in <letter> to file one that came)",
              file=sys.stderr)
        return 2

    channel = cfgmod.channel_of(args.channel)
    to = slug_of(args.to)
    if to is None:
        print("✖ --to is the file-name slug, in latin letters as in people/; put the "
              "name for the heading in --name: --to <slug> --name %s" % shlex.quote(args.to.strip()),
              file=sys.stderr)
        return 2
    if not channel or not to:
        print("✖ --channel and --to need a word each", file=sys.stderr)
        return 2
    track = args.track.strip().strip("/")
    track_dir = os.path.join(root, track)
    if not os.path.isdir(track_dir):
        why = ("is a file track — it has no comms/ to hold a letter"
               if os.path.isfile(track_dir + ".md") else "does not exist")
        print("✖ track `%s` %s" % (track, why), file=sys.stderr)
        return 1

    text, text_err = text_of(args)
    if text_err:
        print("✖ %s" % text_err, file=sys.stderr)
        return 2
    initiative = None
    if args.initiative is not None:
        if not initiativemod.why(args.initiative):
            print("✖ --initiative says why we write a letter the owner did not ask for, and the owner decides "
                  "by it whether the letter goes; for one the owner asked for drop the flag", file=sys.stderr)
            return 2
        initiative = initiativemod.dated(args.initiative, cfgmod.today())
    cc = [c.strip() for c in args.cc if c.strip()]
    bad_cc = [c for c in cc if not re.match(r"^[\w.@+-]+$", c)]
    if bad_cc:
        print("✖ --cc takes a slug from people/ or an address, one per flag: %s"
              % ", ".join(repr(c) for c in bad_cc), file=sys.stderr)
        return 2

    name = "%s-%s-out.md" % (cfgmod.today().isoformat(), to)
    path = os.path.join(track_dir, "comms", name)
    if os.path.exists(path):
        print("✖ %s already exists — a letter is never overwritten; open it, or pick "
              "another --to" % os.path.relpath(path, root), file=sys.stderr)
        return 1
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(render(cfg, channel, args.name.strip() or args.to.strip(),
                        args.subject.strip(), slug=to, goal=args.goal, cc=cc, text=text,
                        author=comms_author.drafted_by(root, os.getcwd()), initiative=initiative))
    print(os.path.relpath(path, root))
    verdict = 0
    if text is not None:
        # The letter is whole, and no Write hook will read it: the linter's
        # verdict comes with the path, in this call.
        import subprocess
        lint = os.path.join(os.path.dirname(os.path.abspath(__file__)), "comms-lint.py")
        # `--dates`: the days the text names are checked here too (comms_day.py).
        run = subprocess.run([sys.executable, lint, "--dates", "--project-root", root, path],
                             capture_output=True, text=True)
        print((run.stdout + run.stderr).rstrip("\n"))
        verdict = 3 if run.returncode else 0
    # Created through Bash, so no Write hook fires: the checklist the guard
    # would have handed over is printed here instead.
    import comms_checklist  # noqa: E402 — same directory, already on sys.path
    import comms_people  # noqa: E402
    print("")
    print(comms_checklist.render(cfg))
    print("")
    print(comms_people.recipient_line(root, cfg, to))
    import comms_lessons  # noqa: E402
    lessons = comms_lessons.block(root, cfg, [to])
    if lessons:
        print(lessons)
    return verdict


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
