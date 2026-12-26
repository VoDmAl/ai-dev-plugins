"""Two versions of the letter reader over the same letters: whose verdict changed, and why.

    python3 reader_compare.py <old plugins/vdm-comms/scripts> <new …/scripts> <project root>...

Read-only. Every `*-out.md` in a `comms/` directory is read by each version in a process of
its own; the people directory is asked once per project. Printed: counts, and for a changed
letter its path with the problems gained and lost and the other keys that differ — for the
eye of whoever runs it, not for the repository. Crystal comms-letter-file-reader, DL #6."""
import collections, json, os, subprocess, sys

SKIP = {".git", ".stversions", "node_modules"}


def dump(scripts, roots):
    sys.path.insert(0, scripts)
    import comms_config as cfgmod, comms_frontmatter as fm, comms_letter as letter, comms_people
    locate, out = comms_people.locate, {}
    for root in roots:
        cfg, _err = cfgmod.load(root)
        try:
            where = locate(root, cfg)
        except comms_people.Unresolved:
            where = None

        def pinned(*_a, w=where):
            if w is None:
                raise comms_people.Unresolved("no people directory")
            return w
        comms_people.locate = pinned
        for dp, dn, fn in os.walk(root):
            dn[:] = [d for d in dn if d not in SKIP]
            for f in fn if os.path.basename(dp) == "comms" else ():
                if not f.endswith("-out.md"):
                    continue
                path = os.path.join(dp, f)
                try:
                    out[path] = letter.read(path, root, cfg)
                except letter.NotALetter:
                    out[path] = None
                    continue
                if hasattr(fm, "claims_sent"):
                    with open(path, encoding="utf-8") as fh:
                        out[path]["_claims"] = fm.claims_sent(fm.split_frontmatter(fh.read())[0])
    json.dump(out, sys.stdout)


if sys.argv[1] == "--dump":
    dump(sys.argv[2], sys.argv[3:])
    sys.exit()
roots = [os.path.realpath(os.path.expanduser(r)) for r in sys.argv[3:]]
old, new = (json.loads(subprocess.run([sys.executable, "-B", __file__, "--dump", s] + roots,
                                      capture_output=True, text=True, check=True).stdout) for s in sys.argv[1:3])
c = collections.Counter({"letters": len(new)})
for path, b in new.items():
    a = old.get(path)
    if b is None or a is None:
        c["not a letter's file" if a is b else "changed: read by one only"] += 1
        continue
    claims, sent = b.pop("_claims"), a["sent"] not in (None, "", False)
    c["read"] += 1
    c["mail"] += a["channel"] in ("email", "mail")
    c["unsent"] += not sent
    c["with a 📎 item"] += bool(a["attachments"] or a["attachment_links"])
    c["with problems: old"] += bool(a["problems"])
    c["with problems: new"] += bool(b["problems"])
    c["`sent:` claimed in a form not read"] += claims and not sent
    if a != b:
        c["changed"] += 1
        c["changed verdict"] += bool(a["problems"]) != bool(b["problems"])
        print(path, "| sent" if sent else "| UNSENT", a["channel"])
        print("   +", [p for p in b["problems"] if p not in a["problems"]])
        print("   -", [p for p in a["problems"] if p not in b["problems"]], [k for k in b if a[k] != b[k]])
for k, v in c.items():
    print("%6d  %s" % (v, k))
