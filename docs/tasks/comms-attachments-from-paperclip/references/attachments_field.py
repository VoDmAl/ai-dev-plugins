"""How outgoing letters attach files, and what the 📎 rules of vdm-comms 0.50.0 say about them.

    python3 attachments_field.py <plugins/vdm-comms/scripts> <project root>...

Read-only. Per project, over every `*-out.md` in a `comms/` directory — sent ones too, to see
how the field writes, though the linter itself looks only at letters not yet sent:

  * letters that attach (a 📎 section, or a non-empty `attachments:`), how many are unsent;
  * links per 📎 item, and how each wikilink resolves (letter's folder / project root, as
    written / with `.md`, a bare name, missing);
  * how a value of `attachments:` resolves (project root / letter's folder / missing);
  * the errors `comms_letter.attachments` gives, by kind, for all and for unsent letters.

Crystal comms-attachments-from-paperclip, DL #2–#4; run 2026-12-24. The output names projects
by their folder and is not kept — the counts are retold in the crystal by role."""
import collections, os, re, sys

sys.path.insert(0, sys.argv[1])
import comms_frontmatter as fm      # noqa: E402
import comms_letter as letter       # noqa: E402

KINDS = (("name different files", "attachments: and 📎 differ"), ("which does not exist — a wikilink", "wikilink: no file"),
         ("does not exist next to", "markdown link: no file"), ("which is a folder", "a folder"),
         ("has no `## 📎", "attachments: with no 📎 section"), ("is not a link", "item is not a link"),
         ("has no `- [ ]`", "section with no items"), ("cannot be read", "attachments: unreadable"))
WIKI = re.compile(r"\[\[([^\]]+)\]\]")
SKIP = {".git", ".stversions", "node_modules"}

for root in sys.argv[2:]:
    root = os.path.realpath(os.path.expanduser(root))
    c, kinds = collections.Counter(), collections.Counter()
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
                fmt, body = fm.split_frontmatter(open(os.path.join(dp, f), encoding="utf-8").read())
            except (fm.FrontmatterError, UnicodeDecodeError):
                c["unreadable"] += 1
                continue
            keys = fm.scalar_keys(fmt)
            unsent = fm.marks_unsent(keys) and keys.get("sent") in (None, "", False)
            c["unsent"] += unsent
            a = letter.attachments(fmt, body, dp, root)
            if not (a["section"] or a["declared"]):
                continue
            c["attach"] += 1
            c["attach, unsent"] += unsent
            c["attach: both lists"] += bool(a["section"] and a["declared"])
            for _checked, text in letter.attachment_section(body)[1]:
                links = list(letter.LINK_RE.finditer(text))
                c["items"] += 1
                c["items with %d link(s)" % len(links)] += 1
                for m in WIKI.finditer(text):
                    target = m.group(1).partition("|")[0].split("#", 1)[0].strip()
                    how = "missing"
                    for suffix, tag in (("", ""), (".md", " + .md")):
                        for base, name in ((dp, "letter's folder"), (root, "project root")):
                            if how == "missing" and os.path.isfile(os.path.join(base, target + suffix)):
                                how = name + tag
                    if how == "missing" and "/" not in target:
                        how = "bare name, not beside the letter or at the root"
                    c["wikilink: " + how] += 1
            for written in letter._declared(fmt)[0]:
                where = ("project root" if os.path.isfile(os.path.join(root, written)) else
                         "letter's folder" if os.path.isfile(os.path.join(dp, written)) else "missing")
                c["attachments: value from " + where] += 1
            if a["errors"]:
                c["attach: with an error"] += 1
                c["attach: with an error, unsent"] += unsent
                for msg in a["errors"]:
                    kinds[next((k for s, k in KINDS if s in msg), "other")] += 1
    print(os.path.basename(root))
    for k in sorted(c):
        print("   %-52s %d" % (k, c[k]))
    for k, v in kinds.most_common():
        print("      error: %-40s %d" % (k, v))
