# -*- coding: utf-8 -*-
# shared_tree.py — a command that takes the whole working tree, and who else is in it.
"""`git stash` and a reset of the whole tree, while another session works there.

Several sessions of one project share a checkout, and none of them sees what the
others have not committed. A bare `git stash` typed for a look at the list hid 118
changed files of two neighbours for a minute (2026-11-26). The user's decision: such a
command is refused only while another session of the project lives in that tree; a
session alone in it is stopped by nothing here
(docs/tasks/git-guard-shared-tree-discards/workitem.md, DL #2, #3).

Two questions, no process started for either: which trees the command would take
(discards), and which live sessions stand in one (neighbours). The session files are
opened only when the first has an answer.

A session is live as plugins/vdm/lib/hq-session.sh has it: not a sync conflict, its
socket exists, its pid answers. Another machine's sessions are not seen.
"""
import glob
import json
import os
import re
import stat

from shellwords import command_word, inner_scripts, read_commands

_WORDS = re.compile(r"stash|reset|checkout|restore")
_GIT_VALUED = {"-C", "-c", "--git-dir", "--work-tree", "--namespace",
               "--config-env", "--super-prefix", "--attr-source"}
_MAX_DEPTH = 4
# The key of `values` for a GIT_WORK_TREE git would see: exported, or given to a shell.
# One only set stays under its own name, for `$GIT_WORK_TREE`. No variable holds a space.
_SEEN_TREE = "exported GIT_WORK_TREE"
# `pop` and `apply` bring work back: refused, they would lock in what is already
# hidden, a neighbour's included. git itself stops them where they would overwrite.
_STASH_PASSES = {"list", "show", "pop", "apply"}


def tree_of(path):
    """The working tree `path` is in: the nearest directory up with a `.git`, a file in
    a worktree. None outside any."""
    path = os.path.realpath(path)
    while not os.path.exists(os.path.join(path, ".git")):
        up = os.path.dirname(path)
        if up == path:
            return None
        path = up
    return path


def _expand(word, values):
    """`word` with `~` and the variables this call itself sets put in, or None when
    something in it only the shell can tell."""
    for _ in range(4):
        word = re.sub(r"\$(?:(\w+)|\{(\w+)\})",
                      lambda m: values.get(m[1] or m[2], m[0]), word)
    return None if "$" in word or "`" in word else os.path.expanduser(word)


def _goto(base, word, values):
    """The directory `word` names from `base`; None when it cannot be told. It need not
    be there: a copy or a clone the same call makes is a tree of its own, and where one
    is not there yet, tree_of answers by the place it would stand in."""
    word = _expand(word, values)
    if word is None or base is None and not os.path.isabs(word):
        return None
    return os.path.join(base or "/", word)


def _whole(specs, base, tree):
    """Do these pathspecs, read from `base`, take in the whole of `tree`?"""
    named = [s for s in specs if not re.match(r":[!^]|:\(exclude\)", s)]
    if not named:
        return bool(specs)  # everything but
    for spec in named:
        at, top = base, re.match(r":/|:\(top\)", spec)
        if top:
            at, spec = tree, spec[top.end():]
        if os.path.basename(spec) in ("*", "**"):
            spec = os.path.dirname(spec)
        path = os.path.realpath(os.path.join(at, spec))
        if (tree + os.sep).startswith(path.rstrip(os.sep) + os.sep):
            return True
    return False


def _takes_all(sub, args, base, tree, values):
    """What to call it when `git <sub> <args>` takes the whole tree, else None."""
    options = args[:args.index("--")] if "--" in args else args
    if sub == "stash":
        verb = args[0] if args and not args[0].startswith("-") else "push"
        asks = verb in _STASH_PASSES or args[:1] in (["-h"], ["--help"])
        return None if asks else "git stash" if verb == "push" else f"git stash {verb}"
    if sub == "reset":  # git takes a unique beginning of a long option
        hard = any(len(a) > 3 and "--hard".startswith(a) for a in options)
        return "git reset --hard" if hard else None
    if sub not in ("checkout", "restore"):
        return None
    if sub == "restore":
        short = "".join(a[1:].partition("s")[0] for a in options if re.match(r"-\w", a))  # -s<tree>
        index = "S" in short or any(len(a) > 3 and "--staged".startswith(a) for a in options)
        files = "W" in short or any(len(a) > 2 and "--worktree".startswith(a) for a in options)
        if index and not files:
            return None
    specs = args[len(options) + 1:] or [a for a in options if not a.startswith("-")]
    # One only the shell can tell is taken for a file by name, as most are.
    specs = [s for s in (_expand(s, values) for s in specs) if s]
    return f"git {sub} of the whole tree" if _whole(specs, base, tree) else None


def discards(command, cwd, depth=0, values=None):
    """[(what, tree, sure)] for every command in `command` that would take a whole
    working tree on this machine. The directory is followed through `cd`, `-C` and
    `--work-tree`; one that cannot be told counts as `cwd`, and `sure` is False: the
    refusal has a cheap way out, the loss has none."""
    if depth > _MAX_DEPTH or not _WORDS.search(re.sub(r"[\\'\"]", "", command)):
        return []
    values, scopes, found = dict(values or {}), [], []
    try:
        commands = read_commands(command, scopes)
    except ValueError:
        return []
    dirs = {0: cwd}  # by subshell: a `cd` in one ends with it
    for (argv, fed), scope in zip(commands, scopes):
        here = next(dirs[s] for s in reversed(scope) if s in dirs)
        k = command_word(argv)[0]
        given = dict(w.split("=", 1) for w in argv[:k] if "=" in w)
        if k is None:  # before a command they are that command's alone
            values.update(given)
        name = None if k is None else os.path.basename(argv[k])
        if name in ("cd", "pushd", "popd"):
            to = [a for a in argv[k + 1:] if a == "-" or not a.startswith("-")]
            dirs[scope[-1]] = _goto(here, to[0] if to else "~", values) if name != "popd" else None
        elif name in ("export", "local", "declare", "typeset", "readonly"):
            values.update(w.split("=", 1) for w in argv[k + 1:] if "=" in w)
            named = any(w.partition("=")[0] == "GIT_WORK_TREE" for w in argv[k + 1:])
            if named and "GIT_WORK_TREE" in values and (name == "export" or "-x" in argv):
                values[_SEEN_TREE] = values["GIT_WORK_TREE"]
        elif name == "git":
            found += _git(argv[k + 1:], here, cwd, values, given.get("GIT_WORK_TREE"))
        within = {**values, **given}
        if "GIT_WORK_TREE" in given:
            within[_SEEN_TREE] = given["GIT_WORK_TREE"]
        for script, where in inner_scripts(argv, fed):
            if not where:
                found += [(what, tree, sure and here is not None) for what, tree, sure in
                          discards(script, here or cwd, depth + 1, within)]
    return found


def _git(args, here, cwd, values, tree):
    """discards() for the words after one `git`; `tree` is its GIT_WORK_TREE."""
    i, tree = 0, tree or values.get(_SEEN_TREE)
    while i < len(args) and args[i].startswith("-"):
        option, eq, value = args[i].partition("=")
        if not eq and option in _GIT_VALUED:
            i += 1
            value = args[i] if i < len(args) else ""
        if option == "-C":
            here = _goto(here, value, values)
        elif option == "--work-tree":
            tree = value
        i += 1
    if i >= len(args):
        return []
    if tree:
        here = _goto(here, tree, values)
    root = tree_of(here or cwd)
    what = root and _takes_all(args[i], args[i + 1:], here or root, root, values)
    return [(what, root, here is not None)] if what else []


def neighbours(tree, own):
    """The live sessions other than `own` whose working directory is in `tree`, as
    [(name, pid, tmux)]. Without `own` nobody can be told from this session: none."""
    if not own:
        return []
    config = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
    found = []
    for path in sorted(glob.glob(os.path.join(glob.escape(config), "sessions", "*.json"))):
        if ".sync-conflict-" in path:
            continue
        try:
            with open(path, encoding="utf-8") as f:
                s = json.load(f)
            pid = int(s["pid"])
            if s["sessionId"] == own or pid <= 0:
                continue
            theirs = tree_of(s["cwd"])
            if not theirs or not os.path.samefile(theirs, tree):  # one tree, two spellings
                continue
            if not stat.S_ISSOCK(os.stat(s["messagingSocketPath"]).st_mode):
                continue
            os.kill(pid, 0)
        except (OSError, ValueError, KeyError, TypeError, OverflowError):
            continue
        found.append((str(s.get("name") or "no name"), pid, str(s.get("tmux") or "").split(":")[0]))
    return found
