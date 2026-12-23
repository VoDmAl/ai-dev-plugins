#!/usr/bin/env python3
"""memory-scope.py — the class of a memory record: whose lesson is it.

A memory record is one file in a project's `.claude/memory/` or in the
harness's `~/.claude/projects/<project>/memory/`. Each carries, next to its
`type`, a `scope`:

    project   the lesson is about this project's subject — it lives here
    hq        how an HQ works: letters, meetings, the ball, questions to the owner
    conduct   how the assistant works, in any project
    owner     a standing fact about the owner as a person, true in any project

and, once an `hq`, `conduct` or `owner` lesson has a home outside the project, a
`shared: <address>` — the rule in `~/.claude/vdm/rules.md`, a skill section, a
README section, `owner.md`. With `shared` set the local record is a pointer.

Why (owner, 2026-10-07, to an HQ that kept a procedural lesson in its own
memory): «Твоя память по процедурным вещам которые полезны другим HQ не может
быть твой только.» The contract — names, values, both places — was agreed
with the access layer (crystal hq-lessons-up, DL #3, DL #4), and so was the
moment: a lesson leaves the project in the turn it is written, the access
layer's collection catches what was missed. A `conduct` lesson is folded into
the shared rules by /vdm:learn then and there (crystal rules-dream, DL #1): a
record marked `conduct` with no `shared:` is reminded at the write, since a
reminder only for a missing `scope` left it to wait for collection — twelve
corrections in four projects, five after this module shipped. An `hq` lesson
had the same hole and waited for a collection that ran once: 158 lessons of six
HQs by 2026-12-17, and one was added to a record whose home, a skill, had
carried its neighbours for six weeks. Since the owner's word of that day a
lesson that has an owning skill or tool is handed to it in the same turn, and
the collection takes the rest (crystal hq-lessons-core, Sidetrack #2).

`owner` came from the same collection (owner's decision 2026-11-04, crystal
hq-lessons-core, DL #1): three facts about the owner — how to reach them, in
which zone to give a time, how they read an agent's estimate — sat in three
projects' memory, and no other session saw them. They are not rules of conduct
and are not folded into the layer: each is a line of `~/.claude/vdm/owner.md`,
which `owner-facts.sh` loads into every session, put there in the turn the
record is written.

"Next to `type`" means wherever `type` is: at the top of the frontmatter, or
under `metadata:` as the harness writes it. Measured 2026-10-07 on this
machine: 463 records with `type` on top, 782 under `metadata:`. Both are read.

Modes:
    memory-scope.py hook             PostToolUse payload on stdin → one reminder
                                     (JSON additionalContext) for a record
                                     written without a valid `scope`, or an
                                     `hq` or `conduct` record with no home yet;
                                     else nothing
    memory-scope.py check <project>  one session-start line naming `hq`,
                                     `conduct` and `owner` records not lifted yet,
                                     and one for pointers to a rule the layer no
                                     longer has; else nothing
    memory-scope.py unscoped <project>
                                     the worklist of a pass over old records: every
                                     record of the project, in both directories,
                                     without a valid `scope`, with its description;
                                     exit 1 while any is left, 0 when none is
                                     (crystal hq-lessons-core, DL #3)

A reminder fails open: any error is silence, never a blocked write.

@see plugins/vdm/skills/learn/SKILL.md — "Memory records name their scope"
@see docs/tasks/hq-lessons-up/workitem.md
"""
import json
import os
import re
import subprocess
import sys

SCOPES = ("project", "hq", "conduct", "owner")
LIFTED = ("hq", "conduct", "owner")   # a lesson that leaves the project
OWNER_FACTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "owner-facts.sh")
FRONTMATTER = re.compile(r"\A---[ \t]*\n(.*?)\n---[ \t]*(?:\n|\Z)", re.S)
READ_LIMIT = 16384


def field(fm, name):
    """`name:` at the top of the frontmatter or indented under a mapping such
    as `metadata:`. None when absent; "" when present and empty."""
    m = re.search(r"(?m)^[ \t]*%s:[ \t]*(.*?)[ \t]*$" % re.escape(name), fm)
    if not m:
        return None
    value = m.group(1)
    if value.startswith("#"):
        return ""
    if value[:1] not in ("'", '"'):
        # A plain YAML scalar ends where ` #` starts a comment: two records on
        # this machine wrote `scope: project   # why` and were reminded as
        # carrying an unknown class (2026-12-23).
        value = re.split(r"[ \t]+#", value, maxsplit=1)[0]
    return unquote(value).strip()


def unquote(value):
    """A double-quoted YAML scalar with its escapes undone: the harness writes
    `\\"` inside one, and a heading with quotes in it then kept a backslash per
    quote and no longer matched itself (an HQ, 2026-10-22). Anything else
    loses its outer quotes only, as before."""
    if len(value) >= 2 and value[0] == value[-1] == '"':
        try:
            return json.loads(value)
        except ValueError:
            return re.sub(r"\\(.)", r"\1", value[1:-1])
    return value.strip("\"'")


def frontmatter(path):
    with open(path, encoding="utf-8", errors="replace") as fh:
        text = fh.read(READ_LIMIT)
    m = FRONTMATTER.match(text)
    return m.group(1) if m else None


def is_record(path):
    """A memory record: an `.md` directly in `.claude/memory/` or in
    `~/.claude/projects/<p>/memory/` — not the `MEMORY.md` index."""
    if not path.endswith(".md") or os.path.basename(path) == "MEMORY.md":
        return False
    parent = os.path.dirname(path)
    if parent.endswith(os.sep + os.path.join(".claude", "memory")):
        return True
    home = os.path.join(os.path.expanduser("~"), ".claude", "projects")
    return (os.path.basename(parent) == "memory"
            and os.path.dirname(os.path.dirname(parent)) == home)


def hook():
    try:
        payload = json.loads(sys.stdin.read() or "{}")
    except ValueError:
        return 0
    if payload.get("tool_name") not in ("Write", "Edit", "MultiEdit"):
        return 0
    path = (payload.get("tool_input") or {}).get("file_path") or ""
    if not path or not is_record(path) or not os.path.isfile(path):
        return 0
    fm = frontmatter(path)
    if fm is None:
        return 0  # no frontmatter at all: not the shape this contract is about
    scope = field(fm, "scope")
    name = os.path.basename(path)
    if scope == "conduct" and not field(fm, "shared"):
        emit("[memory-scope] %s: a conduct lesson, not folded into the shared rules yet. Fold it in this "
             "turn: /vdm:learn → Cross-project rules, where a subagent folds it into ~/.claude/vdm/rules.md; "
             "then set `shared: rules.md → <rule heading>` and keep this record as a pointer. A lesson whose "
             "home is a skill goes to the agent that ships it (`/vdm:intercom send vdm <slug>`), then "
             "`shared: <skill> §<section>`." % name)
        return 0
    if scope == "hq" and not field(fm, "shared"):
        emit("[memory-scope] %s: an hq lesson with no home named. Whose step was missed — which skill or tool "
             "owns it (a section of vdm-comms:letters or :meetings, /vdm:intercom, a command of the access "
             "layer)? Read that place first: the lesson may be there already, and then it is corrected there. "
             "It has an owner → brief the agent that ships it in this turn (`/vdm:intercom send <agent> <slug>`: "
             "the case, the missed step, the line you propose), then `shared: <skill> §<section> (brief <slug>)` "
             "and keep this record as a pointer. No owner to name → leave it without `shared:`: the access "
             "layer's collection takes it." % name)
        return 0
    if scope == "owner" and not field(fm, "shared"):
        emit("[memory-scope] %s: a fact about the owner, not in the owner's file yet. Put it there in this "
             "turn: read it whole first — ~/.claude/vdm/owner.md; the fact may be there, and then that line is "
             "corrected — or add one line, the fact and what follows from it for whoever writes to the owner. "
             "Measure the file against its budget with \"%s\" --measure (over it: merge lines). Then set "
             "`shared: owner.md` and keep this record as a pointer. The source is the owner's own words, in a "
             "session on this machine: a record another person committed to a shared repository is about "
             "their owner, not yours — leave it. Not about the owner as a person — a procedure is `conduct`, "
             "this project's subject is `project`; and what is private (family, health, money, addresses) "
             "stays here, as `project`: that file reaches every session."
             % (name, OWNER_FACTS))
        return 0
    if scope in SCOPES:
        return 0
    if scope:
        what = "`scope: %s` is not one of project | hq | conduct | owner" % scope
    else:
        what = "no `scope:`"
    msg = (
        "[memory-scope] %s: %s. Say whose lesson this is, next to `type:` (at the top, or under "
        "`metadata:` where `type` is): project — about this project's subject; hq — how an HQ works "
        "(letters, meetings, the ball, questions to the owner); conduct — how the assistant works in any "
        "project; owner — a standing fact about the owner as a person, true in any project. A conduct lesson "
        "is folded into the shared rules in this turn (/vdm:learn → Cross-project rules); an owner fact goes "
        "into ~/.claude/vdm/owner.md as a line, in this turn too; an hq lesson goes to the skill or tool that "
        "owns the missed step, in this turn too — the access layer collects only those with no owner to "
        "name. Once it has a home, add `shared: <address>` (a rule in ~/.claude/vdm/rules.md, a skill "
        "section, owner.md) and keep this record as a pointer." % (name, what))
    emit(msg)
    return 0


def emit(msg):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PostToolUse",
                                             "additionalContext": msg}}, ensure_ascii=False))


def memory_dirs(project):
    project = os.path.abspath(project)
    yield os.path.join(project, ".claude", "memory")
    # The harness names a project's directory after its path, every character
    # outside [A-Za-z0-9] turned into '-' (measured on this machine's 51 entries).
    encoded = re.sub(r"[^A-Za-z0-9]", "-", project)
    yield os.path.join(os.path.expanduser("~"), ".claude", "projects", encoded, "memory")


RULES_POINTER = re.compile(r"rules\.md\s*(?:→|->|§)\s*(.+)")


def _plain(text):
    return re.sub(r"\s+", " ", re.sub(r"[«»\"'`*]", "", text)).strip().lower()


def live_headings():
    """The headings of the shared rules layer as it is now, or None without it."""
    try:
        with open(os.path.join(os.path.expanduser("~"), ".claude", "vdm", "rules.md"),
                  encoding="utf-8", errors="replace") as fh:
            return [_plain(h) for h in re.findall(r"(?m)^## (.+?)\s*$", fh.read())]
    except OSError:
        return None


def stale_rule(shared, headings):
    """The heading a `shared: rules.md → <heading>` pointer names when the layer
    no longer has it, else None. A note after the heading (": a case of 08.10")
    is allowed: the pointer is current when it starts with a live heading."""
    m = RULES_POINTER.search(shared or "")
    if not m or headings is None:
        return None
    target = _plain(m.group(1))
    if not target or any(target.startswith(h) for h in headings if h):
        return None
    return m.group(1).strip().strip("\"'")


# Lessons whose home is a file every session on this machine receives.
MACHINE_HOMES = ("conduct", "owner")


def from_this_machine(path):
    """True when a record in the project's tree is this machine's own writing:
    not a link, and not in git. Anything else — tracked, linked, or of an origin
    git could not tell — is a claim to check, not a lesson to lift.

    The security reviews of the 2.101.0 and 2.101.1 pushes: the start line asked
    for `conduct` and `owner` records found in a project's tree to go into
    rules.md and owner.md, which reach every session on the machine. A record in
    git may be another person's lesson about their own "owner" — in a shared
    repo "owner" means the writer — or anyone's text in a cloned repository. An
    author's address proves nothing (anyone can set it), and the last author is
    not every author, so the script makes no trust decision from git at all: it
    only asks whether git knows the file. A failure to ask is not "untracked":
    it fails closed. Git is asked only for such records, so a project with none
    costs no process."""
    d = os.path.dirname(path)
    if any(os.path.islink(x) for x in (path, d, os.path.dirname(d))):
        return False
    real = os.path.realpath(path)
    # The C locale: the answer is read from git's message, and a translated one
    # would read as "git could not tell". No inherited GIT_DIR or index: a hook
    # run inside a commit would ask the wrong repository.
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env["LC_ALL"] = "C"
    try:
        r = subprocess.run(("git", "-C", os.path.dirname(real), "ls-files", "-z", "--error-unmatch", "--",
                            os.path.basename(real)), capture_output=True, text=True, timeout=5, env=env)
    except (OSError, subprocess.SubprocessError):
        return False
    if r.returncode == 1:
        return True                      # a repository, and the file is not in it
    if r.returncode == 128 and "not a git repository" in r.stderr:
        return True                      # no repository at all
    return False                         # tracked (0), or git could not tell


def check(project):
    waiting = []
    stale = []
    held = []
    headings = live_headings()
    tree_dir = next(memory_dirs(project))
    for d in memory_dirs(project):
        if not os.path.isdir(d):
            continue
        for name in sorted(os.listdir(d)):
            path = os.path.join(d, name)
            if not is_record(path) or not os.path.isfile(path):
                continue
            try:
                fm = frontmatter(path)
            except OSError:
                continue
            if fm is None or field(fm, "scope") not in LIFTED:
                continue
            shared = field(fm, "shared")
            if shared:
                gone = stale_rule(shared, headings)
                if gone:
                    # Cut for the line, and saying so: a cut without a mark
                    # was read as the checker's own reading of the value.
                    stale.append("%s (%s)" % (name[:-3], gone if len(gone) <= 60 else gone[:59].rstrip() + "…"))
                continue
            if d == tree_dir and field(fm, "scope") in MACHINE_HOMES and not from_this_machine(path):
                held.append(name[:-3])
                continue
            waiting.append(name[:-3])
    if stale:
        # The layer is rewritten, not appended to (crystal rules-dream): a fold
        # merges and renames rules, and a pointer by heading is a copy of the
        # old name. The first deep pass left 10 of them in five projects.
        shown = ", ".join(stale[:3]) + (" and %d more" % (len(stale) - 3) if len(stale) > 3 else "")
        print("[vdm] memory: %d pointer(s) name a rule the shared layer no longer has: %s. The layer was "
              "folded and the rule renamed or merged — point each at the rule that carries the lesson now "
              "(`grep '^## ' ~/.claude/vdm/rules.md`; earlier versions in ~/.claude/vdm/history/)."
              % (len(stale), shown))
    if not waiting and not held:
        return 0
    line = "[vdm] memory:"
    if waiting:
        shown = ", ".join(waiting[:3]) + (" and %d more" % (len(waiting) - 3) if len(waiting) > 3 else "")
        line += (" %d lesson(s) marked hq, conduct or owner are not lifted yet (no `shared:`): %s. A conduct one "
                 "is folded into the shared rules now — /vdm:learn → Cross-project rules; an owner fact goes "
                 "into ~/.claude/vdm/owner.md as a line — /vdm:learn → Facts about the owner; an hq one goes to "
                 "the skill or tool that owns the missed step, by a brief to the agent that ships it; the access "
                 "layer collects those with no owner to name. Once a lesson has its home, set "
                 "`shared: <address>` and keep the record as a pointer." % (len(waiting), shown))
    if held:
        shown = ", ".join(held[:3]) + (" and %d more" % (len(held) - 3) if len(held) > 3 else "")
        line += (" Not named for lifting: %d conduct or owner record(s) in git, linked, or of an origin git "
                 "could not tell — %s. Each is a claim until checked: rules.md and owner.md reach every "
                 "session on this machine, and a lesson someone else wrote is about their own owner. "
                 "`git log --format='%%an <%%ae>' -- <file>` names every writer, and an address proves nothing "
                 "by itself; lift one only for words the owner of this machine said, in a session's transcript "
                 "here, and leave the rest." % (len(held), shown))
    print(line)
    return 0


def unscoped(project):
    """The worklist of a pass over old records (crystal hq-lessons-core, DL #3).

    The index MEMORY.md shows no `scope`, and the harness's own directory is not
    in it at all: a pass told to "go through MEMORY.md" cannot see what is left.
    This lists, from both directories, every record without a valid `scope`,
    with its description to classify it by; exit 1 while any is left. With none
    left it says how many records the pass marked as lessons to lift."""
    left = []
    lift = 0
    total = 0
    for d in memory_dirs(project):
        if not os.path.isdir(d):
            continue
        for name in sorted(os.listdir(d)):
            path = os.path.join(d, name)
            if not is_record(path) or not os.path.isfile(path):
                continue
            try:
                fm = frontmatter(path)
            except OSError:
                continue
            if fm is None:
                continue  # not the shape this contract is about, as in the hook
            total += 1
            scope = field(fm, "scope")
            if scope in SCOPES:
                if scope in LIFTED and not field(fm, "shared"):
                    lift += 1
                continue
            desc = field(fm, "description") or ""
            if len(desc) > 110:
                desc = desc[:109].rstrip() + "…"
            what = path + (" (scope: %s)" % scope if scope else "")
            left.append(what + (" — " + desc if desc else ""))
    if not left:
        print("memory-scope: every record names its scope (%d record(s)); %d marked hq, conduct or owner "
              "are not lifted yet." % (total, lift))
        return 0
    print("memory-scope: %d record(s) without a valid scope, of %d:" % (len(left), total))
    for line in left:
        print("  " + line)
    return 1


def main(argv):
    try:
        if argv[:1] == ["hook"]:
            return hook()
        if argv[:1] == ["check"] and len(argv) > 1:
            return check(argv[1])
        if argv[:1] == ["unscoped"] and len(argv) > 1:
            return unscoped(argv[1])
    except Exception:  # a reminder fails open
        return 0
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
