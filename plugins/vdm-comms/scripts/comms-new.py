#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""comms-new — scaffold an outgoing draft for a channel.

    comms-new.py --channel <channel> --to <slug> --track <track path>
                 [--name <how the heading names them>] [--subject <text>]
                 [--project-root <dir>]

Writes `<track>/comms/<today>-<to>-out.md` and prints its path. The header is
the one the PROJECT's `comms.letter-form` asks of that channel — the same
reader the linter uses, so the scaffold and the check cannot disagree:

  * `draft: true` — the plugin's own draft marker;
  * `channel:` — declared at the one moment it is known;
  * `register:` — the project's `comms.register`, when declared; a letter to a
    different kind of reader changes it (skill `letters` § 6);
  * `goal:` — present and EMPTY. The goal is not something a scaffold can know;
    a project that switched on the `goal` element gets a reminder from the
    linter at the first edit, until the goal is written;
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
the heading addresses them (`--to kovalenko --name "Пётр Коваленко"`). The first
field try passed a Cyrillic name to `--to` and got a Cyrillic file name — a
repository that names its letters in latin now has one that sorts, greps and
lists differently from the rest.

After the checklist it prints what `people/` says about the recipient — `trust`,
the From pairs, the next step (`comms_people.py`). That is the moment a hand
finds out the letter is not its to write, before a word of it exists.

An existing file is never overwritten, and a track that is a FILE (it has no
`comms/`) is refused. Exit: 0 written, 1 refused, 2 bad arguments.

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
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import comms_config as cfgmod  # noqa: E402

SLUG_RE = re.compile(r"[^0-9a-z]+")


def slug_of(text):
    """`Anna Petrova` → `anna-petrova`; the file name, not the address. None when
    the text holds letters outside latin — those are a name, not a slug."""
    text = str(text).strip()
    if any(ch.isalpha() and not ch.isascii() for ch in text):
        return None
    return SLUG_RE.sub("-", text.lower()).strip("-")


def render(cfg, channel, to, subject):
    lab = cfgmod.labels(cfg)
    need = cfgmod.form_need(cfg, channel) or []
    lines = ["---", "draft: true", "channel: %s" % channel]
    if cfg.get("register") in cfgmod.REGISTERS:
        lines.append("register: %s" % cfg["register"])   # the project's; edit it for a different reader
    lines += ["goal:"]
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
    if "separator" in need:
        lines += ["---", "", lab["letter-text"], ""]
    return "\n".join(lines)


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
              "name for the heading in --name: --to <slug> --name \"%s\"" % args.to.strip(),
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

    name = "%s-%s-out.md" % (cfgmod.today().isoformat(), to)
    path = os.path.join(track_dir, "comms", name)
    if os.path.exists(path):
        print("✖ %s already exists — a letter is never overwritten; open it, or pick "
              "another --to" % os.path.relpath(path, root), file=sys.stderr)
        return 1
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(render(cfg, channel, args.name.strip() or args.to.strip(),
                        args.subject.strip()))
    print(os.path.relpath(path, root))
    # Created through Bash, so no Write hook fires: the checklist the guard
    # would have handed over is printed here instead.
    import comms_checklist  # noqa: E402 — same directory, already on sys.path
    import comms_people  # noqa: E402
    print("")
    print(comms_checklist.render(cfg))
    print("")
    print(comms_people.recipient_line(root, cfg, to))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
