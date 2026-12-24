"""What `comms-letter.py` (vdm-comms 0.50.0) reads from the outgoing letters of a project.

    python3 reader_field.py <plugins/vdm-comms/scripts> <project root>...

Read-only, in-process. Per project, over every `*-out.md` in a `comms/` directory: how many
are read; among mail letters (`channel:` email or mail) — a subject found, a recipient in the
frontmatter, what each recipient value is (an address, a slug with one address, with several,
with a profile that has none, with no profile in the project's people directory, free text);
the problems the reader names, for all letters and for unsent ones.

The people directory is asked once per project (`comms_people.locate`), not per letter.
Crystal comms-letter-file-reader, DL #3 and #4; run 2026-12-24. The output names projects by
their folder and is not kept — the counts are retold in the crystal by role."""
import collections, os, sys

sys.path.insert(0, sys.argv[1])
import comms_config as cfgmod       # noqa: E402
import comms_letter as letter       # noqa: E402
import comms_people                 # noqa: E402

LOCATE = comms_people.locate
KINDS = (("recipients line names", "a recipient only in the line of the body"),
         ("no separator between the service lines", "service lines and no separator"),
         ("the subject is «", "subject differs between the frontmatter and the line"),
         ("several subject lines", "several subject lines"),
         ("name different files", "attachments: and 📎 differ"),
         ("has no `## 📎", "attachments: with no 📎 section"),
         ("has no `- [ ]`", "📎 section with no items"),
         ("which does not exist", "a 📎 item with no file"), ("which is a folder", "a 📎 item leading to a folder"),
         ("is not a link", "a 📎 item that is not a link"),
         ("placeholder", "the scaffold's placeholder for a text"), ("no text to send", "no text"),
         ("cannot be read", "a frontmatter key that cannot be read"))
SKIP = {".git", ".stversions", "node_modules"}

for root in sys.argv[2:]:
    root = os.path.realpath(os.path.expanduser(root))
    cfg, _err = cfgmod.load(root)
    try:
        where = LOCATE(root, cfg)
    except comms_people.Unresolved:
        where = None
    if where:
        comms_people.locate = lambda _root, _cfg, w=where: w
    c, problems, unsent_problems = collections.Counter(), collections.Counter(), collections.Counter()
    c["letters"] = 0
    for dp, dn, fn in os.walk(root):
        dn[:] = [d for d in dn if d not in SKIP]
        if os.path.basename(dp) != "comms":
            continue
        for f in fn:
            if not f.endswith("-out.md"):
                continue
            c["letters"] += 1
            try:
                d = letter.read(os.path.join(dp, f), root, cfg)
            except letter.NotALetter:
                c["not a letter's file (no frontmatter)"] += 1
                continue
            unsent = d["draft"] and d["sent"] in (None, False)
            c["unsent"] += unsent
            c["unsent with a problem"] += bool(unsent and d["problems"])
            for p in d["problems"]:
                kind = next((k for s, k in KINDS if s in p), "other")   # a kind, never the letter's words
                problems[kind] += 1
                unsent_problems[kind] += unsent
            if d["channel"] not in ("email", "mail"):
                continue
            c["mail"] += 1
            c["mail, unsent"] += unsent
            c["mail: subject found"] += d["subject"] is not None
            c["mail: no recipient in the frontmatter"] += not d["to"]
            for r in d["to"] + d["cc"] + d["bcc"]:
                c["mail: recipient values"] += 1
                c["mail: recipient — " + (
                    "an address" if r["slug"] is None and r["address"] else
                    "slug, one address" if r["slug"] and r["address"] else
                    "slug, several addresses" if r["slug"] and r["addresses"] else
                    "slug, profile with no address" if r["profile"] else
                    "slug, no profile in the people directory" if r["slug"] else "free text")] += 1
    print(os.path.basename(root))
    for k in sorted(c):
        print("   %-52s %d" % (k, c[k]))
    for k, v in problems.most_common():
        print("      problem: %4d (in unsent letters %d)  %s" % (v, unsent_problems[k], k))
