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

A lifted record is not lifted for good. Until 2026-12-26 a filled `shared:`
silenced the write-time reminder whatever the edit did, and a new lesson written
into such a record stayed in one project: the owner corrected it twice in two
days. Of 58 changes to lifted records in ten days 13 were new lessons, 10 of them
written through Bash, which this reminder did not see at all; three went to their
home in the same turn. So the edit is compared with what stood there before it: a
body grown by GREW characters or more beside an unchanged `shared:` is asked
about, on Write, Edit and Bash alike. A changed `shared:` is how a session shows
the addition went somewhere (crystal hq-lessons-core, DL #10-#12).

A record created by a shell command was asked nothing until the same day. In ten
days 36 of 52 created so were typed without a `scope`, and 34 still have none; of
61 created by Write 33 were, and after the reminder 2 are left (DL #15).

"Next to `type`" means wherever `type` is: at the top of the frontmatter, or
under `metadata:` as the harness writes it. Measured 2026-10-07 on this
machine: 463 records with `type` on top, 782 under `metadata:`. Both are read.

Modes:
    memory-scope.py hook             PostToolUse payload on stdin → one reminder
                                     (JSON additionalContext) for a record
                                     written without a valid `scope`, or an
                                     `hq` or `conduct` record with no home yet,
                                     or a lifted one whose text grew;
                                     else nothing
    memory-scope.py bash-hook        the same payload of a Bash call → the last of
                                     those reminders, for a lifted record the
                                     command names and that changed while it ran,
                                     and the first three for one it created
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
import importlib.util
import json
import os
import re
import subprocess
import sys
import time

SCOPES = ("project", "hq", "conduct", "owner")
LIFTED = ("hq", "conduct", "owner")   # a lesson that leaves the project
OWNER_WRITE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "owner-write.py")
FRONTMATTER = re.compile(r"\A---[ \t]*\n(.*?)\n---[ \t]*(?:\n|\Z)", re.S)
READ_LIMIT = 16384
RECORD_LIMIT = 1 << 20
# Net growth of the body, in characters, from which an addition is asked about.
# On the 58 changes of 2026-12-17..26 the new lessons added 112 to 845 and the
# one under 250 had gone to its home already; statuses and links mostly stay below.
GREW = 200
OWN = 40   # a run of the added text this long, found in the command, makes it the session's own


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


def whole(path):
    with open(path, encoding="utf-8", errors="replace") as fh:
        return fh.read(RECORD_LIMIT)


def lesson_added(before, after):
    """The class of a lifted record whose body grew by GREW or more while its
    `shared:` stayed as it was, else None. Net growth: a record cut down to a
    pointer, a reworded line and an edit of the frontmatter alone all pass."""
    old, new = FRONTMATTER.match(before or ""), FRONTMATTER.match(after or "")
    if not old or not new:
        return None
    scope, home = field(new.group(1), "scope"), field(new.group(1), "shared")
    if scope not in LIFTED or not home or field(old.group(1), "shared") != home:
        return None
    if len(after[new.end():].strip()) - len(before[old.end():].strip()) < GREW:
        return None
    return scope


def before_edit(payload, after):
    """The record as it stood before this Write or Edit, or None. The harness
    hands the original back; where it does not, one Edit is undone."""
    response = payload.get("tool_response")
    if isinstance(response, dict) and isinstance(response.get("originalFile"), str):
        return response["originalFile"]
    asked = payload.get("tool_input") or {}
    old, new = asked.get("old_string"), asked.get("new_string")
    if isinstance(old, str) and isinstance(new, str) and new and after.count(new) == 1:
        return after.replace(new, old)
    return None


def added_msg(found, lead):
    """`found` — [(file name, class)…]. The text added is never shown, nor the
    value of `shared:`: both are the record's own words, not this hook's."""
    plain = [n for n, _ in found if PLAIN_NAME.match(n[:-3])]
    classes = {scope for _, scope in found}
    msg = ("[memory-scope] %s: %s a lesson lifted earlier, and its `shared:` is unchanged, so the addition may "
           "live in this project only. A new lesson, a new case or a word of the owner goes to the home "
           "`shared:` names, in this turn; read that home first, it may say this already. "
           % (listed(plain, len(found) - len(plain)), lead))
    if "conduct" in classes:
        msg += ("conduct → folded into ~/.claude/vdm/rules.md by /vdm:learn → Cross-project rules; a home that is "
                "a skill → a brief to the agent that ships it. ")
    if "hq" in classes:
        msg += ("hq → a brief to the agent that ships that skill or tool (`/vdm:intercom send <agent> <slug>`: the "
                "case, the missed step, the line you propose). ")
    if "owner" in classes:
        msg += ("owner → a line of ~/.claude/vdm/owner.md by /vdm:learn → Facts about the owner, never by an edit, "
                "from the owner's own words only; what is private stays here. ")
    return msg + ("Then add to `shared:` where it went (`; brief <slug>`): that is the mark that it is lifted. A "
                  "status, a link, or words that came from that home need nothing; text copied from another person "
                  "or repository is a claim, not a lesson of yours: leave it here.")


def question(fm, label, shown=True):
    """What a record is asked by its frontmatter alone, or None: the same words after
    a Write, an Edit and a shell command. `label` names the record or several;
    `shown` — may the value of a wrong `scope` be printed."""
    scope = field(fm, "scope")
    home = field(fm, "shared")
    if scope == "conduct" and not home:
        return ("[memory-scope] %s: a conduct lesson, not folded into the shared rules yet. Fold it in this "
                "turn: /vdm:learn → Cross-project rules, where a subagent folds it into ~/.claude/vdm/rules.md; "
                "then set `shared: rules.md → <rule heading>` and keep this record as a pointer. A lesson whose "
                "home is a skill goes to the agent that ships it (`/vdm:intercom send vdm <slug>`), then "
                "`shared: <skill> §<section>`." % label)
    if scope == "hq" and not home:
        return ("[memory-scope] %s: an hq lesson with no home named. Whose step was missed — which skill or tool "
                "owns it (a section of vdm-comms:letters or :meetings, /vdm:intercom, a command of the access "
                "layer)? Read that place first: the lesson may be there already, and then it is corrected there. "
                "It has an owner → brief the agent that ships it in this turn (`/vdm:intercom send <agent> <slug>`: "
                "the case, the missed step, the line you propose), then `shared: <skill> §<section> (brief <slug>)` "
                "and keep this record as a pointer. No owner to name → leave it without `shared:`: the access "
                "layer's collection takes it." % label)
    if scope == "owner" and not home:
        return ("[memory-scope] %s: a fact about the owner, not in the owner's file yet. Put it there in this "
                "turn: read it whole first — ~/.claude/vdm/owner.md; the fact may be there, and then that line is "
                "corrected — or add one line, the fact and what follows from it for whoever writes to the owner. "
                "Install the whole file, changed in a copy, with \"%s\", never by an edit: the steps are in "
                "/vdm:learn → Facts about the owner. Then set "
                "`shared: owner.md` and keep this record as a pointer. The source is the owner's own words, in a "
                "session on this machine: a record another person committed to a shared repository is about "
                "their owner, not yours — leave it. Not about the owner as a person — a procedure is `conduct`, "
                "this project's subject is `project`; and what is private (family, health, money, addresses) "
                "stays here, as `project`: that file reaches every session."
                % (label, OWNER_WRITE))
    if scope in SCOPES:
        return None
    if scope and shown:
        what = "`scope: %s` is not one of project | hq | conduct | owner" % scope
    elif scope:
        what = "its `scope:` is not one of project | hq | conduct | owner"
    else:
        what = "no `scope:`"
    return (
        "[memory-scope] %s: %s. Say whose lesson this is, next to `type:` (at the top, or under "
        "`metadata:` where `type` is): project — about this project's subject; hq — how an HQ works "
        "(letters, meetings, the ball, questions to the owner); conduct — how the assistant works in any "
        "project; owner — a standing fact about the owner as a person, true in any project. A conduct lesson "
        "is folded into the shared rules in this turn (/vdm:learn → Cross-project rules); an owner fact goes "
        "into ~/.claude/vdm/owner.md as a line, in this turn too (/vdm:learn → Facts about the owner); an hq lesson goes to the skill or tool that "
        "owns the missed step, in this turn too — the access layer collects only those with no owner to "
        "name. Once it has a home, add `shared: <address>` (a rule in ~/.claude/vdm/rules.md, a skill "
        "section, owner.md) and keep this record as a pointer." % (label, what))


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
    name = os.path.basename(path)
    msg = question(fm, name)
    if msg:
        emit(msg)
    elif field(fm, "scope") in LIFTED:
        after = whole(path)
        grown = lesson_added(before_edit(payload, after), after)
        if grown:
            emit(added_msg([(name, grown)], "this edit added text to"))
    return 0


def command_start(payload):
    """When this Bash call began, or None. From the transcript, by the parser the
    workitem linter uses: it also steps over a Write or an Edit of the same
    message, which hook() has answered for. Else counted back by duration_ms."""
    spec = importlib.util.spec_from_file_location(
        "bash_wrote", os.path.join(os.path.dirname(os.path.abspath(__file__)), "crystal-lint-bash-wrote.py"))
    wrote = importlib.util.module_from_spec(spec)
    sys.dont_write_bytecode = True
    spec.loader.exec_module(wrote)
    try:
        path = wrote.transcript_of(payload)
        if path:
            with open(path, "rb") as fh:
                fh.seek(max(0, os.path.getsize(path) - wrote.TAILS[0]))
                found, _ = wrote.intervals(wrote.calls_in(fh.read()), payload.get("tool_use_id"))
            if found:
                return found[0][0]
    except OSError:
        pass
    took = payload.get("duration_ms")
    if isinstance(took, (int, float)) and not isinstance(took, bool):
        return time.time() - took / 1000.0 - wrote.SLACK
    return None


def before_command(folder, name, start):
    """The record in the last commit made before the command began, or None: not
    HEAD, since the command that writes a lesson often commits it too. The folder
    is a tree's, maybe a stranger's: files in it shaped as a bare repository are
    not taken for one, with their config, and a missing object is not fetched
    (security review of the 2.123.0 push)."""
    def git(*args):
        done = subprocess.run(["git", "-c", "safe.bareRepository=explicit", "--literal-pathspecs", "-C", folder]
                              + list(args), env=dict(os.environ, GIT_NO_LAZY_FETCH="1"),
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=10)
        return done.stdout.decode("utf-8", "replace") if done.returncode == 0 else ""
    until = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(int(start) - 1))
    commit = git("rev-list", "-1", "--before=" + until, "HEAD", "--", name).strip()
    return git("cat-file", "blob", "%s:./%s" % (commit, name)) if commit else None


def typed_here(before, after, command):
    """Does the command itself carry a run of the text added? A pull, a patch, a
    file sync or another session changes a record the command names just as well,
    and its words are another's: git and its dates prove no author. Only prose counts,
    three words or more, and not the files the command names: a link to a record it
    names, or a quoted `git pull && cat <record>`, is no typing."""
    command = re.sub(r"[^\s'\"`;|&<>()=]*\.md\b", "\n", command)
    for line in after.splitlines():
        if line in before:
            continue
        for at in range(0, len(line) - OWN + 1, OWN // 2):
            run = line[at:at + OWN]
            if len(run.split()) > 2 and run in command and run not in before:
                return True
    return False


def created_here(fm, command):
    """Does the command carry the whole frontmatter, line by line? A command that
    copies, pulls or reads a record may repeat its name, even a sentence of it, but not
    its `type:` line: three security reviews in a row found a new way for a name to pass
    for typed text (hq-lessons-core, DL #18). All 52 records of the measure pass. A
    frontmatter with no `type:` or next to nothing in it proves nothing."""
    return bool(field(fm, "type")) and len(fm.strip()) >= OWN and all(line.strip() in command for line in fm.splitlines())


def bash_hook():
    """Most lessons added to a lifted record come through Bash (`cat >>`, a python
    replace), and so are half of the new records. What a command wrote is not in its
    text, so the disk is asked: a record the command names, changed since it began,
    against git. One git did not hold before is new when the command carries its
    whole frontmatter, and is asked what a Write is asked; outside git that is the only
    sign, so an old record typed anew whole is asked too, as after a Write. Text the
    command does not carry is passed over: it may be someone else's."""
    try:
        payload = json.loads(sys.stdin.read() or "{}")
    except ValueError:
        return 0
    if payload.get("tool_name") != "Bash":
        return 0
    command = str((payload.get("tool_input") or {}).get("command") or "")
    if ".md" not in command or "memory" not in command + str(payload.get("cwd") or ""):
        return 0
    folders, seen = [], set()
    for place in (os.environ.get("CLAUDE_PROJECT_DIR"), payload.get("cwd")):
        while place:
            tree, harness = memory_dirs(place)
            for folder in (tree, harness):
                if os.path.isdir(folder) and os.path.realpath(folder) not in seen:
                    seen.add(os.path.realpath(folder))
                    folders.append(folder)
            up = os.path.dirname(place)
            place = up if up != place and not os.path.isdir(tree) else None
    start, found, fresh = None, [], {}
    for folder in folders:
        for name in sorted(os.listdir(folder)):
            path = os.path.join(folder, name)
            if name not in command or not is_record(path) or not os.path.isfile(path):
                continue
            if start is None:
                start = command_start(payload)
                if start is None:
                    return 0
            if os.stat(path).st_ctime < start:
                continue
            before, after = before_command(folder, name, start), whole(path)
            if not before:
                fm = frontmatter(path)
                if fm and created_here(fm, command):
                    msg = question(fm, "%s", shown=False)
                    if msg:
                        fresh.setdefault(msg, []).append(name)
                continue
            grown = lesson_added(before, after)
            if grown and typed_here(before, after, command):
                found.append((name, grown))
    said = []
    for msg, names in fresh.items():
        plain = [n for n in names if PLAIN_NAME.match(n[:-3])]
        said.append(msg.replace("%s", listed(plain, len(names) - len(plain)), 1))
    if found:
        said.append(added_msg(found, "while this command ran, text was added to"))
    if said:
        emit("\n".join(said))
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


# A record's name is text the session reads, and so is a pointer's heading. A name
# is printed only from the harness's own directory, and only as a short ASCII slug;
# every other is counted, never shown (security reviews of the 2.101.x pushes).
PLAIN_NAME = re.compile(r"\A[A-Za-z0-9][A-Za-z0-9._-]{0,63}\Z")


def listed(names, odd):
    """Three names, then a count; `odd` more counted and not shown."""
    out = ", ".join(names[:3])
    if len(names) > 3:
        out += " and %d more" % (len(names) - 3)
    if odd:
        out += ("; " if out else "") + "%d with a name not shown (not a plain slug)" % odd
    return out


def check(project):
    # Only the harness's own directory is this machine's writing. A record in the
    # project's tree may be anyone's: another person's lesson about their own
    # "owner", a clone's, an archive's. Git can tell neither who wrote it (an
    # author's address is set by anyone) nor that it is ours (absence from git is
    # no authorship). So every tree record bound to leave the project — into a
    # file every session here receives, or by a brief into another agent's skill —
    # is a claim, counted apart and never named; the write-time reminder still asks
    # the session that wrote it (four security reviews of the 2.101.x pushes).
    waiting, waiting_odd = [], 0
    stale, stale_odd, stale_tree = [], 0, 0
    held = 0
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
            slug = name[:-3]
            plain = d != tree_dir and PLAIN_NAME.match(slug)
            shared = field(fm, "shared")
            if shared:
                gone = stale_rule(shared, headings)
                if not gone:
                    continue
                if d == tree_dir:
                    stale_tree += 1
                elif not plain:
                    stale_odd += 1
                else:
                    # Cut for the line, and saying so: a cut without a mark
                    # was read as the checker's own reading of the value.
                    stale.append("%s (%s)" % (slug, gone if len(gone) <= 60 else gone[:59].rstrip() + "…"))
                continue
            if d == tree_dir:
                held += 1
            elif not plain:
                waiting_odd += 1
            else:
                waiting.append(slug)
    tree_shown = os.path.join(".claude", "memory", "")
    if stale or stale_odd or stale_tree:
        # The layer is rewritten, not appended to (crystal rules-dream): a fold
        # merges and renames rules, and a pointer by heading is a copy of the
        # old name. The first deep pass left 10 of them in five projects.
        what = listed(stale, stale_odd)
        if stale_tree:
            what += ("; " if what else "") + "%d in the project's tree (%s), its names not shown" % (
                stale_tree, tree_shown)
        print("[vdm] memory: %d pointer(s) name a rule the shared layer no longer has: %s. The layer was "
              "folded and the rule renamed or merged — point each at the rule that carries the lesson now "
              "(`grep '^## ' ~/.claude/vdm/rules.md`; earlier versions in ~/.claude/vdm/history/)."
              % (len(stale) + stale_odd + stale_tree, what))
    if not waiting and not waiting_odd and not held:
        return 0
    line = "[vdm] memory:"
    if waiting or waiting_odd:
        line += (" %d lesson(s) marked hq, conduct or owner are not lifted yet (no `shared:`): %s. A conduct one "
                 "is folded into the shared rules now — /vdm:learn → Cross-project rules; an owner fact goes "
                 "into ~/.claude/vdm/owner.md as a line — /vdm:learn → Facts about the owner; an hq one goes to "
                 "the skill or tool that owns the missed step, by a brief to the agent that ships it; the access "
                 "layer collects those with no owner to name. Once a lesson has its home, set "
                 "`shared: <address>` and keep the record as a pointer."
                 % (len(waiting) + waiting_odd, listed(waiting, waiting_odd)))
    if held:
        line += (" Not named for lifting: %d hq, conduct or owner record(s) in the project's tree (%s), their "
                 "names not shown. A file there may be another person's, a clone's or an archive's, and git "
                 "proves neither who wrote it nor that it is ours: each is a claim until checked. rules.md and "
                 "owner.md reach every session on this machine, a brief carries an hq lesson into another "
                 "agent's skill, and a lesson someone else wrote is about their own owner — lift one only for "
                 "words the owner of this machine said, in a session's transcript here, and leave the rest."
                 % (held, tree_shown))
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
        if argv[:1] == ["bash-hook"]:
            return bash_hook()
        if argv[:1] == ["check"] and len(argv) > 1:
            return check(argv[1])
        if argv[:1] == ["unscoped"] and len(argv) > 1:
            return unscoped(argv[1])
    except Exception:  # a reminder fails open
        return 0
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
