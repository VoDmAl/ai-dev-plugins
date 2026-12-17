#!/usr/bin/env python3
"""memory-scope.py — the class of a memory record: whose lesson is it.

A memory record is one file in a project's `.claude/memory/` or in the
harness's `~/.claude/projects/<project>/memory/`. Each carries, next to its
`type`, a `scope`:

    project   the lesson is about this project's subject — it lives here
    hq        how an HQ works: letters, meetings, the ball, questions to the owner
    conduct   how the assistant works, in any project

and, once an `hq` or `conduct` lesson has a home outside the project, a
`shared: <address>` — the rule in `~/.claude/vdm/rules.md`, a skill section, a
README section. With `shared` set the local record is a pointer.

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

"Next to `type`" means wherever `type` is: at the top of the frontmatter, or
under `metadata:` as the harness writes it. Measured 2026-10-07 on this
machine: 463 records with `type` on top, 782 under `metadata:`. Both are read.

Modes:
    memory-scope.py hook             PostToolUse payload on stdin → one reminder
                                     (JSON additionalContext) for a record
                                     written without a valid `scope`, or an
                                     `hq` or `conduct` record with no home yet;
                                     else nothing
    memory-scope.py check <project>  one session-start line naming `hq` and
                                     `conduct` records not lifted yet, and one for
                                     pointers to a rule the layer no longer has;
                                     else nothing

A reminder fails open: any error is silence, never a blocked write.

@see plugins/vdm/skills/learn/SKILL.md — "Memory records name their scope"
@see docs/tasks/hq-lessons-up/workitem.md
"""
import json
import os
import re
import sys

SCOPES = ("project", "hq", "conduct")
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
    if scope in SCOPES:
        return 0
    if scope:
        what = "`scope: %s` is not one of project | hq | conduct" % scope
    else:
        what = "no `scope:`"
    msg = (
        "[memory-scope] %s: %s. Say whose lesson this is, next to `type:` (at the top, or under "
        "`metadata:` where `type` is): project — about this project's subject; hq — how an HQ works "
        "(letters, meetings, the ball, questions to the owner); conduct — how the assistant works in any "
        "project. A conduct lesson is folded into the shared rules in this turn (/vdm:learn → Cross-project "
        "rules); an hq lesson goes to the skill or tool that owns the missed step, in this turn too — the "
        "access layer collects only those with no owner to name. Once it has a home, add "
        "`shared: <address>` (a rule in ~/.claude/vdm/rules.md, a skill section) and keep this record as a "
        "pointer." % (name, what))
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


def check(project):
    waiting = []
    stale = []
    headings = live_headings()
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
            if fm is None or field(fm, "scope") not in ("hq", "conduct"):
                continue
            shared = field(fm, "shared")
            if shared:
                gone = stale_rule(shared, headings)
                if gone:
                    # Cut for the line, and saying so: a cut without a mark
                    # was read as the checker's own reading of the value.
                    stale.append("%s (%s)" % (name[:-3], gone if len(gone) <= 60 else gone[:59].rstrip() + "…"))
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
    if not waiting:
        return 0
    shown = ", ".join(waiting[:3]) + (" and %d more" % (len(waiting) - 3) if len(waiting) > 3 else "")
    print("[vdm] memory: %d lesson(s) marked hq or conduct are not lifted yet (no `shared:`): %s. A "
          "conduct one is folded into the shared rules now — /vdm:learn → Cross-project rules; an hq one "
          "goes to the skill or tool that owns the missed step, by a brief to the agent that ships it; the "
          "access layer collects those with no owner to name. Once a lesson has its home, set "
          "`shared: <address>` and keep the record as a pointer." % (len(waiting), shown))
    return 0


def main(argv):
    try:
        if argv[:1] == ["hook"]:
            return hook()
        if argv[:1] == ["check"] and len(argv) > 1:
            return check(argv[1])
    except Exception:  # a reminder fails open
        return 0
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
