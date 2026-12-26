#!/usr/bin/env python3
"""
Pre-Tool-Use Hook: Block dangerous git operations.

When `git commit` is intercepted, also detect the project's commit message
convention (commit.template, .gitmessage, commitlint config, CONTRIBUTING.md /
CLAUDE.md sections, or pattern-detection from `git log`) and emit instructions
asking the assistant to compose a ready-to-paste command using its session
context.

Part of vdm-git:guard skill.
"""
import json
import os
import re
import shlex
import subprocess
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib"))

from shellwords import (  # noqa: E402
    SHELLS, command_word, inner_scripts, read_commands, shell_source, simple_commands, ssh_call)


BLOCKED_OPERATIONS = [
    ("commit", "git commit", "modifies history"),
    ("push",   "git push",   "affects remote"),
]

# The helper of this version. Every refusal that names it gives this path too: in some
# sessions the harness has not put the plugin's bin/ on PATH, and the hook cannot see
# that PATH (docs/tasks/git-guard-helper-path-unmounted, DL #1).
HELPER = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "bin", "git-guard-prepare")
HELPER_AT = f"If the shell answers `command not found`, the helper is: {shlex.quote(HELPER)}"

# Every harness tool whose `command` is handed to a shell. Monitor runs its
# command "in the same shell environment as Bash", so a commit sent there is the
# same string by another door — not an indirection the guard cannot see, only a
# door it was not watching (Sidetrack #1, docs/tasks/hook-timeout-fail-open).
# The matcher in hooks.json and the fail-closed grep in git-guard-hook.sh name
# the same tools; tests/hook-commands.test.sh and tests/hook-fail-closed.test.sh
# read this tuple and hold both to it.
SHELL_TOOLS = ("Bash", "Monitor")


# git's own options that take the next word as their value: `git -C <dir> commit`.
_GIT_OPTS_WITH_VALUE = {"-C", "-c", "--git-dir", "--work-tree", "--namespace",
                        "--config-env", "--super-prefix", "--attr-source"}
_MAX_DEPTH = 4


def _git_subcommands(argv, only=None):
    """The subcommand after every `git` in one simple command. `git`, `\\git`,
    `'git'` and `/usr/bin/git` are the same program to the shell, and git's own
    options (`-C <dir>`, `-c k=v`, `--no-pager`) stand before the subcommand.
    Every position is looked at, not only the first, so `sudo git commit`,
    `if git commit` and `xargs git commit` are read the same way. `only` names
    the one position to look at."""
    for i, word in enumerate(argv):
        if os.path.basename(word) != "git" or only not in (None, i):
            continue
        j = i + 1
        while j < len(argv) and argv[j].startswith("-"):
            j += 2 if argv[j] in _GIT_OPTS_WITH_VALUE else 1
        if j < len(argv):
            yield argv[j]


# git-guard-prepare's short call: a script that is a commit, known by its path.
_SHORT_CALL = re.compile(r"(?:^|/)vdm-git/sh/[^/]+\.sh$")
# The same script named from its own directory (`cd …/vdm-git/sh && sh ./<token>.sh`),
# fed to a shell on stdin, and run in a command that cannot be read: there the path
# has to stand where a command does, or after a shell, `.` or `source`. An escaped
# backquote opens no command: a letter names a short call that way.
_SHORT_NAME = re.compile(r"(?:^|/)\d{9,11}-\d+(?:-\d+)?(?:\.run-on-[\w-]+)?\.sh$")
_SHORT_STDIN = re.compile(r"<\s*[\"']?[^\s\"'<>|;&]*vdm-git/sh/[^\s/\"']+\.sh")
_SHORT_RAW = re.compile(r"(?:^|[;&|(\n]|(?<!\\)`(?:(?:sh|bash|zsh|dash|ksh)\s)?|(?<![\w./`-])(?:sh|bash|zsh|dash|ksh|\.|source)\s)"
                        r"\s*[\"']?[^\s\"';&|]*vdm-git/sh/[^\s/\"']+\.sh")


def _runs_short_call(argv, k, command):
    """True when the command at `argv[k]` runs git-guard's short call. A script
    piped into a shell (`cat … | sh`) is not seen, here as for any other script."""
    name = os.path.basename(argv[k])
    if name in (".", "source"):
        run = ("file", argv[k + 1] if k + 1 < len(argv) else "")
    else:
        run = shell_source(argv, k) if name in SHELLS else ("file", argv[k])
    if run[0] == "stdin":
        return _SHORT_STDIN.search(command) is not None
    return run[0] == "file" and bool(
        _SHORT_CALL.search(run[1]) or ("vdm-git/sh" in command and _SHORT_NAME.search(run[1])))


def _mentions(command, op_subcommand):
    """`git` followed somewhere by the subcommand, as words: what is left to go
    on when the command cannot be read. A dot is part of a word on every side: a
    directory `git.example.org`, a call `rules.push(…)` and the key
    `push.default` name neither git nor its subcommand
    (docs/tasks/git-guard-fallback-dotted-word)."""
    op = re.escape(op_subcommand)
    return re.search(rf"(?<![\w.-])git(?![\w.-])[\s\S]*?(?<![\w.-]){op}(?![\w.-])",
                     command) is not None


def _operations(command, where="", depth=0, seen=None):
    r"""What `command` would run, as a set of (blocked subcommand, where) —
    `where` is "" for this machine and `ssh <host>` for another. The command is
    read the way the shell reads it (lib/shellwords.py): split into simple
    commands, quotes removed, heredoc bodies and comments cut. Blocks

        git commit -m foo · cd /repo && git commit · if git commit; then …
        $(git commit) · git -C /repo commit · \git commit · bash -c 'git commit'
        ssh host 'cd /repo && git push' · bash <<EOF … git commit … EOF

    and lets through `git commit` as data:

        grep "git commit" file · echo 'git commit' · # git commit
        cat <<EOF … git commit … EOF · ssh host grep "git commit" file

    The subcommand is compared as a whole word, so `git commit-tree` (writes an
    object, moves no ref) and `git commit-graph` are not `git commit`. The old
    `\b` boundary matched them: it read a string prefix where it meant to read
    a subcommand (v2.7.2).

    On another machine git counts only as the command that is run. ssh joins its
    words with spaces, so `ssh host grep "git commit" f` arrives there as `grep
    git commit f`, and looking at every position would stop a search. The short
    call is stopped there and here: it is a commit, and its path says so. The
    helper's own run of it under a grant is no tool call and never comes here.

    Until vdm-git 2.15.10 the matcher cut "inert" text with regexes that did not
    follow the quoting, and each cut could throw away the commit after it: a
    `<<` no line closes (`<<<"msg"`, `$((1<<2))`), a `#` inside quotes, an
    apostrophe inside "…" pairing with the next '…'. `git -C <dir> commit`,
    `'git' commit` and `bash -c 'git commit'` were never matched at all
    (Sidetrack #18, docs/tasks/crystal-wake/workitem.md). A command whose quotes
    do not close cannot be split into words; then a mention is enough to stop,
    and ("unread", <subcommand>) goes into `seen`, a set, when the caller gives
    one. A short call run here goes there as ("short", "commit").
    """
    ops = [op for op, _, _ in BLOCKED_OPERATIONS]
    try:
        commands = read_commands(command) if depth <= _MAX_DEPTH else None
    except ValueError:
        commands = None
    if commands is None:
        mentioned = {op for op in ops if _mentions(command, op)}
        # A text between two escaped backquotes comes here cut out as a script, the
        # second one's backslash at its end: it names a short call, runs none.
        quoted = depth > 0 and command.endswith("\\")
        if _SHORT_RAW.search(command) and not quoted:
            mentioned.add("commit")
            if seen is not None and not where:
                seen.add(("short", "commit"))
        if seen is not None:
            seen |= {("unread", op) for op in mentioned}
        return {(op, where) for op in mentioned}
    found = set()
    for argv, fed in commands:
        k = command_word(argv)[0]
        # None: assignments alone, their substitutions are read below
        if k is not None and _runs_short_call(argv, k, command):
            found.add(("commit", where))
            if seen is not None and not where:
                seen.add(("short", "commit"))
        if where:
            at = where
            subcommands = set() if k is None else set(_git_subcommands(argv, only=k))
        else:
            # Bare words after the host are read at every position, as here: none
            # of them has lost its quotes yet. The joined text is read below.
            call = ssh_call(argv)
            at = "ssh " + call[0] if call else where
            subcommands = set(_git_subcommands(call[1] if call else argv))
        found |= {(op, at) for op in ops if op in subcommands}
        for script, there in inner_scripts(argv, fed):
            found |= _operations(script, there or where, depth + 1, seen)
    return found


def _invocations(command, op_subcommand):
    """Where `command` would run `git <op_subcommand>` — see _operations."""
    return {where for op, where in _operations(command) if op == op_subcommand}


def _command_invokes(command, op_subcommand):
    """True iff `command` would run `git <op_subcommand>` anywhere."""
    return bool(_invocations(command, op_subcommand))


# Every git call in this hook is a read, and a read must not rewrite
# .git/index: `git status` refreshes stat data and writes the index back, and
# on a repo Syncthing carries between two machines that write is a conflict
# copy (vdx, 2026-09-30). Does NOT cover `git diff` without a revision — see
# tests/hook-index-writes.test.sh.
_GIT_ENV = dict(os.environ)
_GIT_ENV["GIT_OPTIONAL_LOCKS"] = "0"


def run_git(args, cwd=None):
    """Run a git command quickly; return stdout on success, '' on failure.

    Uses rstrip rather than strip so that callers parsing column-aligned output
    (e.g. `git status --porcelain` where status XY is in the first two columns
    and the worktree-modified flag lives at column 1, prefixed by a space) see
    the leading whitespace intact.
    """
    try:
        # UTF-8 with replacement, not the locale's codec in strict mode: paths
        # come back raw now (-z below), and one name that is not UTF-8 — a git
        # index can hold such names, APFS cannot — raised here and was caught
        # as "no output", emptying the whole list.
        r = subprocess.run(
            ["git"] + args,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=2,
            cwd=cwd,
            env=_GIT_ENV,
        )
        return r.stdout.rstrip("\n") if r.returncode == 0 else ""
    except Exception:
        return ""


def find_repo_root():
    return run_git(["rev-parse", "--show-toplevel"]) or os.getcwd()


def read_file(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def extract_commit_section(content):
    """Extract a 'Commit Message Format' / 'Commits' section from markdown."""
    headers = [
        r"##+\s+commit\s+message(?:s|\s+format)?",
        r"##+\s+commits?\b",
        r"##+\s+git\s+(?:workflow|commit)",
        r"##+\s+conventional\s+commits?",
    ]
    for pattern in headers:
        m = re.search(pattern, content, re.IGNORECASE)
        if not m:
            continue
        rest = content[m.end():]
        next_section = re.search(r"\n##+\s+", rest)
        end = next_section.start() if next_section else min(700, len(rest))
        section = rest[:end].strip()
        if section:
            return section
    return ""


def detect_prefixes(log):
    """Return a list of common prefixes seen in recent commit subjects."""
    counts = {}
    for line in log.split("\n"):
        if " " not in line:
            continue
        subject = line.split(" ", 1)[1]
        # Bracket prefixes: [+], [-], [*], [!], [?]
        m = re.match(r"^(\[[+\-*!?]\])", subject)
        if m:
            counts[m.group(1)] = counts.get(m.group(1), 0) + 1
            continue
        # Conventional Commits: feat:, fix:, chore(scope):, …
        m = re.match(
            r"^(feat|fix|chore|docs|style|refactor|test|build|ci|perf|revert)"
            r"(\([^)]+\))?:",
            subject,
        )
        if m:
            key = f"{m.group(1)}:"
            counts[key] = counts.get(key, 0) + 1
            continue
        # gitmoji: :sparkles:, :bug:
        m = re.match(r"^(:[a-z_]+:)", subject)
        if m:
            counts[m.group(1)] = counts.get(m.group(1), 0) + 1
    return [p for p, c in sorted(counts.items(), key=lambda x: -x[1]) if c >= 2]


def detect_format(repo_root):
    """Return {'rules': str, 'source': str} describing the project's commit format."""
    # 1. git config commit.template → file
    template_path = run_git(["config", "--get", "commit.template"], cwd=repo_root)
    if template_path:
        full = os.path.expanduser(template_path)
        if not os.path.isabs(full):
            full = os.path.join(repo_root, full)
        content = read_file(full)
        if content.strip():
            return {
                "rules": content.strip(),
                "source": f"git config commit.template ({template_path})",
            }

    # 2. .gitmessage and friends in repo root
    for name in (".gitmessage", ".gitmessage.txt", ".git-commit-template"):
        path = os.path.join(repo_root, name)
        if os.path.isfile(path):
            content = read_file(path)
            if content.strip():
                return {"rules": content.strip(), "source": name}

    # 3. commitlint config → signals Conventional Commits
    for name in (
        "commitlint.config.js",
        "commitlint.config.ts",
        "commitlint.config.cjs",
        "commitlint.config.mjs",
        ".commitlintrc",
        ".commitlintrc.json",
        ".commitlintrc.yaml",
        ".commitlintrc.yml",
        ".commitlintrc.js",
    ):
        if os.path.isfile(os.path.join(repo_root, name)):
            return {
                "rules": (
                    "Conventional Commits (commitlint config detected).\n"
                    "Format: <type>(<scope>): <subject>\n"
                    "Types: feat, fix, chore, docs, style, refactor, test, "
                    "build, ci, perf, revert.\n"
                    "Subject under 72 chars, imperative mood.\n"
                    "Body separated by a blank line; `BREAKING CHANGE:` "
                    "footer if applicable."
                ),
                "source": name,
            }

    # 4. Commit section in known docs. AI-harness context files first
    # (CLAUDE.md / QWEN.md / AGENTS.md / GEMINI.md), then generic dev docs.
    # Different harnesses load different files — scan them all so a project
    # only needs one declaration regardless of which harness the user runs.
    candidate_docs = (
        "CLAUDE.md",
        "QWEN.md",
        "AGENTS.md",
        "GEMINI.md",
        "CONTRIBUTING.md",
        "docs/CONTRIBUTING.md",
        "README.md",
    )
    for doc in candidate_docs:
        path = os.path.join(repo_root, doc)
        if not os.path.isfile(path):
            continue
        section = extract_commit_section(read_file(path))
        if section:
            return {"rules": section, "source": f"{doc} (Commit section)"}

    # 5. Pattern detection from recent log
    log = run_git(["log", "--oneline", "-30", "--no-merges"], cwd=repo_root)
    suggestion = (
        "\n\nNo `## Commit Message Format` section in any AI-context file "
        "(CLAUDE.md / QWEN.md / AGENTS.md / CONTRIBUTING.md). If commit-style "
        "mistakes recur, suggest the user add one — that's the durable fix."
    )
    if log:
        prefixes = detect_prefixes(log)
        examples = "\n".join(f"  {line}" for line in log.split("\n")[:5])
        if prefixes:
            return {
                "rules": (
                    f"Detected from `git log` — common prefixes: "
                    f"{', '.join(prefixes)}\n\nRecent examples:\n{examples}\n\n"
                    "Match the local style: if recent commits are subject-only "
                    "single-line, do NOT write a body."
                    + suggestion
                ),
                "source": "git log -30 (pattern detection)",
            }
        return {
            "rules": (
                "No prefix convention detected. Recent examples:\n"
                + examples
                + suggestion
            ),
            "source": "git log -30",
        }

    # 6. Generic fallback
    return {
        "rules": (
            "No project commit convention detected. "
            "Use a brief imperative subject (≤ 50 chars)."
            + suggestion
        ),
        "source": "fallback",
    }


def get_changed_files(repo_root):
    """Return ({"staged": [(status, path), ...], "unstaged": [...]}) split.

    `staged` is what `diff --cached` reports — what `git commit` would actually
    record. `unstaged` is everything else in the working tree (modified-but-not-
    staged, untracked) so the assistant can see what *could* be staged.
    """
    # Both lists are read with -z. In line form git quotes a path holding any
    # byte outside ASCII — `"docs/\320\227…"` — and the assistant was handed
    # that string as a path to stage, which `git add` refuses (Sidetrack #9,
    # cc-vdm-plugins → docs/tasks/crystal-wake/workitem.md).
    staged = []
    out = run_git(["diff", "--cached", "--name-status", "-z"], cwd=repo_root)
    # -z: STATUS\0PATH\0, and a rename or copy is STATUS\0OLD\0NEW\0 — keep
    # the destination.
    fields = out.split("\0")
    i = 0
    while i < len(fields):
        status = fields[i]
        if not status:
            i += 1
            continue
        if status[0] in "RC":
            path = fields[i + 2] if i + 2 < len(fields) else ""
            i += 3
        else:
            path = fields[i + 1] if i + 1 < len(fields) else ""
            i += 2
        if path:
            staged.append((status, path))

    unstaged = []
    out = run_git(["status", "--porcelain", "-z"], cwd=repo_root)
    # -z: `XY PATH\0`, and after a rename or copy the original path follows as
    # a field of its own.
    fields = out.split("\0")
    i = 0
    while i < len(fields):
        entry = fields[i]
        i += 1
        if len(entry) < 4:
            continue
        # Porcelain XY: X = index, Y = worktree. `??` = untracked.
        # Anything with X != ' ' is already counted in `staged` above.
        x, y, path = entry[0], entry[1], entry[3:]
        if x in "RC":
            i += 1
        if x == "?" and y == "?":
            unstaged.append(("??", path))
        elif x == " " and y != " ":
            unstaged.append((y, path))
    return {"staged": staged, "unstaged": unstaged}


def _push_nowhere(command, cwd):
    """Is this a plain `git push`, alone in its call, in a repository with no remote?
    A URL, a path, `--repo=…` or a `cd` before it leaves the question open
    (docs/tasks/git-guard-push-without-remote, DL #4)."""
    try:
        commands = simple_commands(command)
    except ValueError:
        return False
    return (len(commands) == 1 and commands[0][:2] == ["git", "push"]
            and all(a in _PUSH_LONG_OK or a[:1] == "-" and set(a[1:]) <= _PUSH_SHORT_OK for a in commands[0][2:])
            and run_git(["rev-parse", "--is-inside-work-tree"], cwd=cwd) == "true"
            and not run_git(["remote"], cwd=cwd))


def build_block_message(op_name, reason, command, cwd=None):
    """Compose the stderr message printed when a blocked command is intercepted."""
    repo_root = find_repo_root()
    is_commit = op_name == "git commit"

    lines = [
        "",
        f"git-guard: BLOCKED — {op_name} — {reason}",
        "",
        f"Command: {command}",
        "",
    ]
    if is_commit:
        lines.extend([
            "Switch to the prep-and-hand-off workflow below — do not retry the",
            "command and do not announce that git-guard is blocking. The user",
            "knows; saying it is noise.",
            "",
        ])
    elif _push_nowhere(command, cwd):
        lines.extend([
            "This repository has no remote: its commits stay local, and no push is needed.",
            "Hand the user nothing, and do not announce that git-guard is blocking.",
            "",
        ])
    else:
        lines.extend([
            "Hand the user the exact command to run themselves — do not retry",
            "from Bash and do not announce that git-guard is blocking.",
            "",
        ])

    if is_commit and repo_root:
        fmt = detect_format(repo_root)
        changes = get_changed_files(repo_root)
        staged = changes["staged"]
        unstaged = changes["unstaged"]

        lines.append("─" * 60)
        lines.append("PROJECT COMMIT FORMAT (detected)")
        lines.append(f"Source: {fmt['source']}")
        lines.append("")
        for raw in fmt["rules"].split("\n"):
            lines.append(f"  {raw}" if raw else "")
        lines.append("")

        if staged:
            shown = staged[:20]
            lines.append(f"STAGED ({len(staged)} file(s)) — these will be committed:")
            for status, path in shown:
                lines.append(f"  {status:<3} {path}")
            if len(staged) > len(shown):
                lines.append(f"  … and {len(staged) - len(shown)} more")
            lines.append("")
        else:
            lines.append(
                "STAGED: none — run `git add <file1> <file2>` (explicit list,"
            )
            lines.append("        never `-A` / `.`) before preparing.")
            lines.append("")

        if unstaged:
            shown = unstaged[:10]
            lines.append(
                f"UNSTAGED in working tree ({len(unstaged)} file(s)) — pick the"
            )
            lines.append("ones relevant to this task; leave others alone:")
            for status, path in shown:
                lines.append(f"  {status:<3} {path}")
            if len(unstaged) > len(shown):
                lines.append(f"  … and {len(unstaged) - len(shown)} more")
            lines.append("")

        lines.append("INSTRUCTIONS FOR THE ASSISTANT")
        lines.append(
            "  1. Stage explicit files only:  git add <file1> <file2> ..."
        )
        lines.append(
            "     Untracked files from other tasks must stay unstaged; report"
        )
        lines.append('     them under "not staged (other tickets)".')
        lines.append("")
        lines.append(
            "  2. Compose a subject that follows the PROJECT COMMIT FORMAT above."
        )
        lines.append("")
        lines.append(
            "  3. Write the message via the helper, the subject in single quotes:"
        )
        lines.append("")
        lines.append("       git-guard-prepare '<subject>' -- <file1> <file2> ...")
        lines.append("")
        lines.append(f"     {HELPER_AT}")
        lines.append("")
        lines.append(
            "     It writes a per-prep message file under ~/.local/state/vdm-git and"
        )
        lines.append(
            "     prints a single-line `git commit -F <path> -- <paths>`"
        )
        lines.append(
            "     command, opening with a check that its message file still"
        )
        lines.append(
            "     exists. The list keeps a parallel session's staged files out"
        )
        lines.append(
            "     of your commit: without one the prep takes everything staged"
        )
        lines.append(
            "     at that moment, theirs too. The check stops a dead line before any"
        )
        lines.append(
            "     hook runs, and the `git diff` check after it stops an edit"
        )
        lines.append(
            "     to those paths that nobody staged. Hand it off whole."
        )
        lines.append("")
        lines.append(
            "     One line per finished block. While a line you handed off is"
        )
        lines.append(
            "     still waiting, the helper refuses a new one: hand off nothing"
        )
        lines.append(
            "     new. Only if the user reported it failed, or the block changed"
        )
        lines.append(
            "     in substance, run it with --supersede — the earlier line then"
        )
        lines.append("     dies; tell the user it is void.")
        lines.append("")
        lines.append(
            "     It exits 1 if nothing is staged, or if the working tree"
        )
        lines.append(
            "     differs from the index on those paths — reconcile with"
        )
        lines.append(
            "     `git add` / `git checkout --` and re-run. Do not work around"
        )
        lines.append("     it; the refusal is preventing a wrong commit.")
        lines.append("")
        lines.append(
            "     A body, an apostrophe or a git command in the subject? On stdin:"
        )
        lines.append("       git-guard-prepare - -- <file1> <file2> ... <<'EOF'")
        lines.append("       <subject>")
        lines.append("       EOF")
        lines.append("")
        lines.append(
            "  4. Hand off to the user. Your message should contain:"
        )
        lines.append("       - what was staged;")
        lines.append("       - what is intentionally not staged (other tickets);")
        lines.append(
            "       - the `git commit -F <path> -- <paths>` line as INLINE CODE"
        )
        lines.append(
            "         verbatim — never trim the pathspec off it (single"
        )
        lines.append(
            "         backticks), on its own line — never inside a fenced (```)"
        )
        lines.append("         block, never as a heredoc, never with -m.")
        lines.append("")
        lines.append(
            "  5. Amending? `git commit --amend` WITHOUT `-- <paths>` takes the"
        )
        lines.append(
            "     whole index and sweeps in whatever a neighbouring session"
        )
        lines.append(
            "     staged. Name the paths explicitly, every time:"
        )
        lines.append("")
        lines.append(
            "       git commit --amend -F <path> -- <path1> <path2> ..."
        )
        lines.append("")
        lines.append(
            "  6. One commit per turn. For several commits, repeat steps 1-4"
        )
        lines.append(
            "     sequentially — stage, prepare, hand off, WAIT for the user —"
        )
        lines.append(
            "     rather than stacking them into one recipe. Skipping the wait"
        )
        lines.append(
            "     is how a superseded line ends up next to a current one."
        )
        lines.append("")
        lines.append(
            "  7. Do not execute `git commit` yourself. The user runs it."
        )
        lines.append("")
        lines.append(
            "  Forbidden framings: \"git-guard blocks me\", \"say 'commit' and"
        )
        lines.append(
            "  I will…\", \"permission to commit?\". Just prepare and hand off."
        )
        lines.append("─" * 60)
        lines.append("")

    lines.append("Allowed git ops: status, diff, log, show, branch, add, fetch")
    lines.append("")

    return "\n".join(lines)


# ---------------------------------------------------------------- the grant
#
# A project may let the assistant commit or push itself: `git-guard.assistant`
# in its vdm-plugins.json, read from the COMMITTED file by the helper — one
# reader for the hook, the reminder and the prep alike (git-guard-prepare
# --grant; docs/tasks/git-commit-privilege, DL #2, #3). A raw `git commit` stays
# blocked even then: the commit goes through the prep, whose checks are the
# point. A push under the grant goes through when it is a plain one.
GRANT_WORDS = ("commit", "push")


def committed_grant(cwd):
    """What the project lets the assistant do itself, as a set. Any failure — no
    helper, no bash, a slow git — is no grant: the guard stays where it stood."""
    try:
        r = subprocess.run(["bash", HELPER, "--grant"], capture_output=True, text=True,
                           encoding="utf-8", errors="replace", timeout=10, cwd=cwd or None,
                           env=_GIT_ENV)
    except Exception:
        return set()
    if r.returncode != 0:
        return set()
    return {w.strip() for w in r.stdout.splitlines()} & set(GRANT_WORDS)


# What a granted push may carry — a list of what is allowed, not of what is
# not: git takes any unambiguous prefix of a long option, so a deny-list of
# `--force` let `--forc` through (automated security review, 2026-11-20).
_PUSH_LONG_OK = {"--set-upstream", "--tags", "--follow-tags", "--quiet", "--verbose",
                 "--dry-run", "--atomic", "--porcelain", "--progress"}
_PUSH_SHORT_OK = set("uqvn")
_REMOTE_NAME = re.compile(r"[A-Za-z0-9._-]+")
_REFSPEC_OK = re.compile(r"[A-Za-z0-9._/@^~-]+(:[A-Za-z0-9._/-]+)?")


def _push_positional(argv):
    """The words of `git push …` that are not options: remote, then refspecs."""
    return [a for a in argv[2:] if not (a.startswith("-") and len(a) > 1)]


def push_refusal(command):
    """Why this push cannot go under the grant, or None when it can. Allowed: a
    plain `git push [remote] [refspec…]` as the ONLY command of the call, run in
    the directory the session is in — the one the grant was read for: options
    from a short list, a remote by name (checked against the configured ones by
    push_target_refusal), refspecs that neither force (+), delete (:x) nor match
    by pattern. Alone, because whatever runs beside it in the same call — `git
    config remote.x.mirror true`, an `export GIT_DIR=…`, a write to .git/config —
    runs after the hook has read the repository and before the push
    (automated security review of 9a7b5c1, 2026-11-20)."""
    try:
        commands = simple_commands(command)
    except ValueError:
        return "the command cannot be read word by word"
    if len(commands) != 1:
        return "a granted push goes as the only command of the call — nothing before, after or piped beside it"
    argv = commands[0]
    for script, _ in inner_scripts(argv):
        if _command_invokes(script, "push"):
            return "the push runs inside a nested shell or a substitution"
    if "push" not in _git_subcommands(argv):
        return "no push to check"
    if os.path.basename(argv[0]) != "git":
        return f"`{argv[0]}` stands in front of git — only a push run as its own command goes under the grant"
    if len(argv) < 2 or argv[1] != "push":
        return f"`{argv[1]}` stands between git and push — options of git itself can point it elsewhere"
    # The reader leaves redirections in as words (`>`, `>&`, `<`). The shell
    # opens them before git starts: `git push > .git/config` rewrites the config
    # the hook has just read. The harness keeps both streams anyway.
    redirect = next((a for a in argv[2:] if a[:1] in "<>" or a.startswith("&>")), None)
    if redirect:
        return f"the redirection `{redirect}` runs before the push — push without one"
    for a in argv[2:]:
        if a.startswith("--"):
            if a not in _PUSH_LONG_OK:
                return f"`{a}` is not among the options a granted push may carry"
        elif a.startswith("-") and len(a) > 1:
            if not set(a[1:]) <= _PUSH_SHORT_OK:
                return f"`{a}` is not among the options a granted push may carry"
    positional = _push_positional(argv)
    if positional and not _REMOTE_NAME.fullmatch(positional[0]):
        return f"`{positional[0]}` is not a remote's name — a push to a URL or a path is the user's"
    for ref in positional[1:]:
        if ref.startswith("+"):
            return f"the refspec `{ref}` forces"
        if ref.startswith(":"):
            return f"the refspec `{ref}` deletes a remote branch"
        if not _REFSPEC_OK.fullmatch(ref):
            return f"the refspec `{ref}` is not a plain one"
    return None


# Variables that point git at another repository or feed it config, inherited
# from the harness by the shell the push runs in.
_PUSH_ENV_DENIED = ("GIT_DIR", "GIT_WORK_TREE", "GIT_CONFIG_PARAMETERS", "GIT_CONFIG_COUNT")


def push_target_refusal(command, cwd):
    """Why the push's target is not one the grant covers, or None. A word that
    looks like a name is a path to git when no remote has it (`git push ..
    main`), so the remote must be a configured one; and git must not be pointed
    elsewhere by the environment."""
    env = [k for k in _PUSH_ENV_DENIED if os.environ.get(k)]
    if env:
        return f"`{env[0]}` is set in the environment and can point git elsewhere"
    try:
        argv = simple_commands(command)[0]
    except (ValueError, IndexError):
        return "the command cannot be read word by word"
    positional = _push_positional(argv)
    if positional:
        remotes = set(run_git(["remote"], cwd=cwd).split())
        if positional[0] not in remotes:
            return f"`{positional[0]}` is not a configured remote of this repository"
    return None


def push_config_refusal(cwd):
    """Why the repository's own config would make even a plain push force or
    delete, or None. `remote.<x>.mirror` pushes every ref and removes the rest;
    a configured push refspec with `+` forces whatever the command line says."""
    out = run_git(["config", "--get-regexp", r"^remote\..*\.(push|mirror)$"], cwd=cwd)
    for line in out.splitlines():
        key, _, value = line.partition(" ")
        if key.endswith(".mirror") and value.strip().lower() in ("true", "yes", "on", "1"):
            return f"`{key}` is set: every push from here mirrors and deletes"
        if key.endswith(".push") and value.strip().startswith(("+", ":")):
            return f"`{key} = {value.strip()}` forces or deletes on every push"
    return None


def build_commit_granted(command):
    return "\n".join([
        "",
        "git-guard: `git commit` goes through the helper — this project lets the assistant commit",
        "(`git-guard.assistant` in the committed vdm-plugins.json).",
        "",
        f"Command: {command}",
        "",
        "Stage the block and run the prep; it runs its checks and commits itself, and there is",
        "no line to hand off:",
        "",
        "    git add <files> && git-guard-prepare '<subject>' -- <files>",
        "",
        HELPER_AT,
        "",
        "Name your own files: the index is shared, and what another session staged stays there.",
        "A merge or a cherry-pick takes the whole index: git-guard-prepare --whole-index '<subject>'.",
        "",
        "Do not retry `git commit`, and never with --no-verify.",
        "",
    ])


def build_short_refusal(granted, command):
    """For git-guard's short call run by the assistant on this machine: it is the
    commit the line was handed off for. Under a grant too — the prep commits
    itself, and a line it left for the user changes the grant, or was left by a
    prep that was cut short: field case 2026-12-20, twice, `git-guard-prepare … |
    head` ended the helper before its commit, and the session ran the short call
    (docs/tasks/bash-kill-guard, DL #13)."""
    move = ([
        "This project lets the assistant commit, and the prep makes that commit itself. A line is",
        "left waiting when the prep was cut short — its output piped into `head` ends it before the",
        "commit. Run it again, whole, with no pipe after it:",
        "",
        "    git-guard-prepare --supersede '<subject>' -- <paths>",
        "",
        HELPER_AT,
        "",
        "If it says the commit changes the grant, the line is the user's to run: hand it off.",
    ] if granted else [
        "A short call is the commit the user was handed: they run it, not the assistant. End the",
        "turn with it, on a line of its own, and wait.",
    ])
    return "\n".join(["", "git-guard: BLOCKED — git-guard's short call is a `git commit`.", "",
                      f"Command: {command}", "", *move, ""])


def build_push_refusal(why, command):
    return "\n".join([
        "",
        f"git-guard: BLOCKED — git push — {why}.",
        "",
        f"Command: {command}",
        "",
        "This project lets the assistant push, but only a plain push from the repository the",
        "session is in: `git push [remote] [branch]` as its own command, a remote by name, options",
        "only from -u/--set-upstream, --tags, --follow-tags, -q, -v, -n/--dry-run, --atomic,",
        "--porcelain, --progress — no force, no deletion, a configured remote, the push as the only",
        "command of the call, and not from a repository whose config mirrors or forces. Push",
        "plainly, or hand the user the command.",
        "",
    ])


def build_ssh_refusal(op_name, where, command):
    """For a commit or a push on another machine. The grant and the project's
    commit format were read from this session's repository, so neither is offered
    for that one (docs/tasks/bash-kill-guard, DL #5)."""
    here = ("stage the files and run `git-guard-prepare '<subject>' -- <files>` in this machine's clone"
            if op_name == "git commit" else
            "push from this machine's clone, as you would without ssh")
    return "\n".join([
        "",
        f"git-guard: BLOCKED — {op_name} over `{where}`.",
        "",
        f"Command: {command}",
        "",
        "Do not retry it and do not announce that git-guard is blocking.",
        "",
        f"Commits and pushes are made from the machine this session runs on: {here}.",
        "If the repository is not on this machine, hand the user the command to run themselves,",
        "and name the machine it is for.",
        "",
        *([HELPER_AT, ""] if op_name == "git commit" else []),
        "A project's grant (`git-guard.assistant`) does not reach another machine: it is read",
        "from the repository of this session, and the one over there cannot be seen from here.",
        "",
        "Reading over ssh passes: git status, log, diff, show, ls-remote, fetch.",
        "",
    ])


def unread_note(op):
    """The way out when the words alone stopped the command: they may be text in
    an argument, and nothing here can tell — `bash -c` runs what is quoted
    (docs/tasks/git-guard-fallback-dotted-word, DL #2)."""
    return "\n".join([
        "This command could not be read as the shell reads it (a quote that never closes, or too",
        f"deep a nesting), so it was stopped by what it names: `git {op}`, or a short call. If that is only",
        "text — a message, a letter, a note — write the text to a file and pass the file, so the",
        "command does not carry the words; or close the quote.",
        "",
    ])


def subject_note(command, op):
    """The way out when the words stand in a commit's subject. In single quotes they are
    text to the shell, but the helper is not among the commands the reader trusts with
    such text: under a grant it makes the commit, and one more name on that list is one
    more door (docs/tasks/git-guard-subject-quotes, DL #2). On stdin they pass."""
    if "git-guard-prepare" not in command:
        return ""
    return "\n".join([
        f"If `git {op}` is only text in the commit's subject, pass the subject on stdin:",
        "",
        "    git-guard-prepare - -- <files> <<'EOF'",
        "    <subject>",
        "    EOF",
        "",
    ])


def build_tree_refusal(what, tree, sure, others, command):
    """For a command that takes the whole working tree while others work in it."""
    return "\n".join([
        "",
        f"git-guard: BLOCKED — `{what}` in a tree where another live session works.",
        "",
        f"Command: {command}",
        "",
        f"Beside this session, in {tree}:",
        *(f"  «{name}» — pid {pid}" + (f", tmux {tmux}" if tmux else "") for name, pid, tmux in others),
        "",
        "Uncommitted files here may be theirs, and they are not told: their work would vanish from",
        "disk while they go on writing. Instead:",
        "",
        "  - the committed text of a file:       git show HEAD:<path> > <scratch>/<name>",
        "  - your own change, set aside:         cp <path> <scratch>/, then git checkout -- <path>",
        "    (only files nobody but you has changed, each by its name)",
        "  - a clean tree to test or build in:   git worktree add --detach <scratch>/<name> HEAD",
        "",
        *([] if sure else [
            "The directory could not be read from the command, so this session's own tree was taken.",
            "If it is another one, write the path literally: `git -C <path> …`.",
            "",
        ]),
        "`git stash list`, `show`, `pop` and `apply` pass, and so does a reset of files by name.",
        "Do not end the other session for this, and do not retry.",
        "",
    ])


def tree_refusal(command, cwd, own):
    """The refusal when `command` takes a whole tree another live session stands in, or
    None. A reminder of a risk, not the gate on commits: whatever fails in here lets the
    command through, as it went before (docs/tasks/git-guard-shared-tree-discards, DL #3)."""
    try:
        from shared_tree import discards, neighbours
        for what, tree, sure in discards(command, cwd or os.getcwd()):
            others = neighbours(tree, own)
            if others:
                return build_tree_refusal(what, tree, sure, others, command)
    except Exception:
        pass
    return None


def main():
    try:
        input_data = json.load(sys.stdin)
    except json.JSONDecodeError:
        print("Error: Invalid JSON input", file=sys.stderr)
        sys.exit(1)

    tool_name = input_data.get("tool_name", "")
    tool_input = input_data.get("tool_input", {})

    if tool_name not in SHELL_TOOLS:
        sys.exit(0)

    # Monitor may carry a WebSocket instead of a command — nothing to parse then.
    command = tool_input.get("command") or ""
    cwd = input_data.get("cwd") or ""
    if not os.path.isdir(cwd):
        cwd = None

    grant = None  # asked only when a commit or a push is in the command
    seen = set()
    operations = _operations(command, seen=seen)
    for op_subcommand, op_name, reason in BLOCKED_OPERATIONS:
        wheres = {where for op, where in operations if op == op_subcommand}
        if not wheres:
            continue
        note = unread_note(op_subcommand) if ("unread", op_subcommand) in seen else ""
        note += subject_note(command, op_subcommand)
        if any(wheres):
            print(build_ssh_refusal(op_name, max(wheres), command) + note, file=sys.stderr)
            sys.exit(2)
        if grant is None:
            grant = committed_grant(cwd)
        if op_subcommand == "push" and "push" in grant:
            why = push_refusal(command) or push_target_refusal(command, cwd) or push_config_refusal(cwd)
            if why is None:
                continue
            print(build_push_refusal(why, command) + note, file=sys.stderr)
            sys.exit(2)
        if op_subcommand == "commit" and ("short", "commit") in seen:
            print(build_short_refusal("commit" in grant, command) + note, file=sys.stderr)
            sys.exit(2)
        if op_subcommand == "commit" and "commit" in grant:
            print(build_commit_granted(command) + note, file=sys.stderr)
            sys.exit(2)
        print(build_block_message(op_name, reason, command, cwd) + note, file=sys.stderr)
        sys.exit(2)

    refusal = tree_refusal(command, cwd, input_data.get("session_id"))
    if refusal:
        print(refusal, file=sys.stderr)
        sys.exit(2)

    sys.exit(0)


if __name__ == "__main__":
    main()
