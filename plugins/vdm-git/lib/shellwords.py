# -*- coding: utf-8 -*-
# shellwords.py — a Bash command read the way the shell reads it.
#
# MIRRORED FILE — must stay byte-identical with plugins/vdm-comms/lib/shellwords.py.
# The mirror is checked by scripts/check-lib-sync.sh in the dev repo; any change
# here MUST be applied to the vdm-comms copy in the same commit.
"""Split a Bash command into the simple commands the shell will run.

Two guards decide from a command's text what it will do: `git-guard` looks for
`git commit` and `git push`, `comms-eml-guard` for a raw `.eml` copied into
comms/. Each used to read the command its own way, and each way had holes the
shell does not have:

  * text the shell does not read as words — a heredoc body, a comment — was
    read as words, and an apostrophe in it broke the whole reading;
  * a `<<` that no line closes (`$((1<<2))`, `<<<"msg"`) was taken for a
    heredoc, and everything after it was thrown away unread;
  * quotes were stripped by patterns that did not follow them, so an
    apostrophe inside "…" paired with the next '…';
  * a newline was read as a space, so `cd gaps/alpha⏎cp x.eml comms/` was one
    command — `cd` with four arguments — and the copy was never looked at.

What a reader does with text it could not classify decides which way its guard
errs: throwing the text away lets through whatever stood after it. So a heredoc
is cut only when a line closes it, and a command whose quotes do not close
raises ValueError rather than being guessed at — each guard decides what "could
not read" means for it.

A command also carries commands: `bash -c '…'`, `eval`, `$( … )` in a quoted
word, a script fed to a shell by a heredoc, the remote command of `ssh`.
inner_scripts() gives their text, each guard reads it again. git-guard and
kill-guard had a copy each until vdm-git 2.35.0, and only one of them knew `ssh`
(docs/tasks/bash-kill-guard/workitem.md, Sidetrack #2).

A single-quoted string is text, and the backquotes and `$(` in it run nothing:
`printf '`git push`' >> letter.md` writes a letter (a project's agent, 2026-12-24).
They are passed over only where that is certain: no form in the command whose
quotes this reader does not follow (_DOUBT), and every command of the call known
to take text for data (_only_text). Otherwise the string is read as before,
substitutions and all. The list names what is safe, not what is dangerous: a
program nobody thought of leaves a needless stop, not a missed command.

Not modelled: `$'…'` quoting, aliases and functions; a script that reaches a
shell through a pipe or a file (`echo … | bash`, `bash < f`, `bash f`) — the
separators are dropped and files are not opened; ssh's own `-o RemoteCommand=`;
the escapes of `env -S` (`\\_`, `\\c`, `${X}`); a number right before a
redirection (`timeout 5 </dev/null x`) is taken for its fd.
"""
import os
import re
import shlex

# Tokens that end a simple command. Redirections (`>`, `<`, `<<`) do not: they
# stay in the argv, where a guard can read them.
_SEPARATORS = set(";&|()`")
_REDIR = re.compile(r"^(\d*)(>>?|<<?<?|>&|<&|&>>?|>\||<>)$")

_GLUED = re.compile(r"(?:[;|()`]|&&|&(?!>))+((?:&>|[<>])[<>&|(]*)$")

SHELLS = {"sh", "bash", "zsh", "dash", "ksh"}
# Words that stand before the command they run, each with its options that take
# a value: the letters, then the long names. A long option GNU gives a value
# only through `=` (`--replace`, `--max-lines`) is not here.
_PREFIX = {
    "sudo": "ughpCDrtTURa user group host prompt close-from chdir role type command-timeout other-user chroot",
    "env": "uCP unset chdir",  # -S: _split_env
    "nice": "n adjustment",
    "ionice": "cnp class classdata pid",
    "stdbuf": "ioe input output error",
    "time": "fo format output",
    "xargs": "IJLnPRSsdEa max-args max-procs max-chars delimiter arg-file process-slot-var",
    "timeout": "sk signal kill-after",
    "gtimeout": "sk signal kill-after",
    "flock": "wE timeout wait conflict-exit-code",
    "watch": "n interval",
    "doas": "uC", "exec": "a", "caffeinate": "tw", "sshpass": "pfdP",
    "nohup": "", "command": "", "setsid": "", "!": "", "then": "", "do": "", "else": "",
    "elif": "", "if": "", "while": "", "until": "", "{": "",
}
_PREFIX_OPERAND = {"timeout", "gtimeout", "flock"}  # one word of their own first
_SSH_VALUE = "BbcDEeFIiJLlmOoPpQRSWw"

# Inside single quotes the characters that start a substitution are carried to
# the reader's end as these, which no command holds; a command that does hold one
# gets no such reading.
_TEXT = {"`": "\x01", "$": "\x02"}
_LIVE = str.maketrans({mark: c for c, mark in _TEXT.items()})
# With one of these anywhere in the command nothing marked holds: the words are
# not what they look like, or a text kept earlier runs. Outside quotes it is any
# parenthesis, brace, pattern or backquote: a shell reading the text (`>(sh)`), a
# function, arithmetic, `{-vF,%s}`, zsh's `*(e:'…':)`. No sorting them by harm: each
# try left a form out. Of `$` the safe forms are named (`$v`, `${v}`, `$?`); zsh has
# `$=v`, `$v:h`, `${(e)v}`, bash `${v@P}`, and `$'…'` has an escaped quote.
_PLAIN = r"(\?|\w+|\{\w+\})(?![\w:\[])"
_DOUBT = {None: re.compile(r"\$(?!%s)|(?<!\$)[{?]|[`(*\[]" % _PLAIN),
          '"': re.compile(r"`|\$(?!%s)" % _PLAIN)}
# Commands that take a string for data, and those that may stand beside them.
# Short on purpose: none of them runs a program or writes a file by an option, as
# `git log`, `sed`, `tee` and `uniq` do. A word added here is a door until proven.
_TAKES_TEXT = {"echo", "printf", "cat", "grep", "egrep", "fgrep", "intercom.sh"}
_BESIDE = _TAKES_TEXT | {"cd", "ls", "head", "tail", "wc", "cut", "tr", "mkdir", "date", "pwd", "true", "false",
                         "exit", "fi", "done"}
# Where such a call may write: files nobody runs, sources or reads for settings.
# The name itself is literal: zsh's `$F:r.md` is another name than it looks.
_DATA_FILE = re.compile(r"(/dev/null|&?\d+|-|(.*/)?[\w. -]+\.(md|txt|log))$", re.S)
# Names a call may set beside such a string: no shell and no program reads these.
# `PATH`, `GIT_PAGER`, zsh's `path` change what runs.
_PLAIN_NAME = re.compile(r"([A-Za-z]\d?|OUT|FILE|DIR|BODY|MSG)=")
_KEYWORDS = {"if", "then", "else", "elif", "do", "while", "until", "!"}


class _Word(str):
    """A word that holds text in single quotes: itself, with `live` for what
    substitutions() may look for in it. Cut or joined it is a plain string again,
    and everything in it counts as live."""


def _word(token):
    word = token.translate(_LIVE)
    if word != token:
        word = _Word(word)
        word.live = token
    return word


def _heredoc_word(command, j):
    """The delimiter that follows `<<` at `j`: (index past it, word, tabs
    stripped?). Quotes and backslashes come off, as the shell takes them off."""
    n = len(command)
    strip = command.startswith("-", j)
    if strip:
        j += 1
    while j < n and command[j] in " \t":
        j += 1
    word, quote = [], None
    while j < n:
        c = command[j]
        if quote:
            if c == quote:
                quote = None
            else:
                word.append(c)
        elif c in "'\"":
            quote = c
        elif c == "\\" and j + 1 < n:
            j += 1
            word.append(command[j])
        elif c in " \t\n;&|()<>":
            break
        else:
            word.append(c)
        j += 1
    return j, "".join(word), strip


def _past_bodies(command, i, heredocs):
    """(where the bodies of `heredocs` end, the bodies), read one after another
    from `i`, as the shell reads them. A body that no line closes cuts nothing:
    `$((1<<2))` looks like a heredoc, and taking the rest of the command for its
    body would hide every command after it."""
    n, j, bodies = len(command), i, []
    for word, strip in heredocs:
        start = j
        while True:
            if j >= n:
                return i, []
            at = j
            k = command.find("\n", j)
            line = command[j:] if k < 0 else command[j:k]
            j = n if k < 0 else k + 1
            if (line.lstrip("\t") if strip else line) == word:
                bodies.append(command[start:at])
                break
    return j, bodies


def _body(text, quoted):
    """A heredoc body: under a quoted delimiter the shell expands nothing in it,
    under a bare one everything but what a backslash holds, quotes being text."""
    text = _Word(text)
    text.live = "" if quoted else re.sub(r"\\[\\`$]", "", text)
    return text


def shell_text(command):
    """`command` without what the shell does not read as words: heredoc bodies
    and comments. A line continuation (backslash-newline) is joined, outside
    quotes and inside double quotes, as the shell joins it. Quoting is followed,
    so a `<<` or a `#` inside quotes stays text, and a `#` starts a comment only
    where a word would start."""
    return _read(command, "\n")


def _read(command, newline, bodies=None, mark=False):
    """shell_text, with every newline outside quotes written as `newline`:
    itself for shell_text, `;` for simple_commands — the shell ends a command
    there, and shlex would take it for a space. Given a list for `bodies`, it
    fills it with the heredoc bodies (None for one no line closes) and writes
    each delimiter as NUL and the body's index — no command can hold a NUL. With
    `mark`, what starts a substitution is written as _TEXT has it inside single
    quotes, unless the command holds something of _DOUBT."""
    doubt = False
    mark = mark and not any(m in command for m in _TEXT.values())
    out, heredocs = [], []
    i, n, quoted = 0, len(command), []
    quote, word_start = None, True
    while i < n:
        c = command[i]
        if mark and quote != "'" and _DOUBT[quote].match(command, i):
            mark, doubt = False, True
        if quote:
            if c == "\\" and quote == '"' and i + 1 < n:
                if command[i + 1] != "\n":
                    out.append(command[i:i + 2])
                i += 2
                continue
            if c == quote:
                quote = None
            out.append(_TEXT.get(c, c) if mark and quote == "'" else c)
            i += 1
            continue
        if c == "\\" and i + 1 < n:
            if command[i + 1] != "\n":
                out.append(command[i:i + 2])
                word_start = False
            i += 2
            continue
        if c == "#" and word_start:
            k = command.find("\n", i)
            i = n if k < 0 else k
            continue
        if command.startswith("<<", i):
            j, word, strip = _heredoc_word(command, i + 2)
            doubt = doubt or "`" in command[i:j]  # the shell reads on to the closing one
            if word:
                heredocs.append((word, strip))
            if word and bodies is not None:
                out.append("<< \0%d" % len(bodies))
                bodies.append(None)
                quoted.append(any(q in command[i:j] for q in "'\"\\"))
            else:
                out.append(command[i:j])
            i, word_start = j, False
            continue
        if c in "'\"":
            quote = c
        out.append(newline if c == "\n" else c)
        i += 1
        if c == "\n" and heredocs:
            i, read = _past_bodies(command, i, heredocs)
            doubt = doubt or not read  # what follows may be a body, where quotes are text
            if read and bodies is not None:
                bodies[len(bodies) - len(read):] = [
                    _body(text, q) for text, q in zip(read, quoted[len(bodies) - len(read):])]
            heredocs = []
        word_start = quote is None and c in " \t\n;&|()<>`"
    text = "".join(out)
    return text.translate(_LIVE) if doubt else text


def simple_commands(command):
    """The simple commands in `command`, each as its argv, quotes removed.
    A newline outside quotes ends a command, as `;` does. Redirection operators
    stay in the argv. Raises ValueError when the quotes do not close — nothing
    can be said then about where one word ends."""
    return _split(_read(command, ";"))


def _split(text, scopes=None):
    """The simple commands of a text _read has gone over. Given a list for `scopes`, it
    gets for each command the subshells it stands in, outermost first, as numbers: 0 is
    the call itself, and every `( … )`, `$( … )`, `<( … )` and pair of backquotes has
    one of its own. A `cd` in it holds to its end."""
    lex = shlex.shlex(text, posix=True, punctuation_chars=";&|()<>`")
    lex.whitespace_split = True
    lex.commenters = ""
    cmds, cur, inside, ticks, count = [], [], [0], set(), 0
    for tok in lex:
        # `sh⏎<<E` and `a;>f` come as one token: a separator, then a redirection
        glued = _GLUED.match(tok)
        ends = glued or tok and set(tok) <= _SEPARATORS
        if ends and cur:
            cmds.append(cur)
            if scopes is not None:
                scopes.append(tuple(inside))
        for c in tok if ends or tok in ("<(", ">(") else "":
            if c == "(" or c == "`" and inside[-1] not in ticks:
                count += 1
                inside.append(count)
                if c == "`":
                    ticks.add(count)
            elif c in ")`" and len(inside) > 1:
                inside.pop()
        if ends:
            cur = [glued.group(1)] if glued else []
        else:
            cur.append(tok)
    if cur:
        cmds.append(cur)
        if scopes is not None:
            scopes.append(tuple(inside))
    return cmds


def read_commands(command, scopes=None):
    """simple_commands without the redirections, each argv paired with the text
    fed to it: a heredoc body, a here-string, or None. `2>/dev/null` reaches the
    argv as `2`, `>`, `/dev/null`, and none of them is an argument. A target with a
    substitution in it comes last, as a command of that one word. A list given for
    `scopes` gets the subshells of each pair, as _split has them."""
    bodies, pairs, targets, inside = [], [], [], []
    for n, argv in enumerate(_split(_read(command, ";", bodies, mark=True), inside)):
        argv = [_word(w) for w in argv]
        out, fed, i = [], None, 0
        while i < len(argv):
            m = _REDIR.match(argv[i])
            if not m:
                out.append(argv[i])
                i += 1
                continue
            if out and out[-1].isdigit():
                out.pop()
            word = argv[i + 1] if i + 1 < len(argv) else ""
            if m.group(2) == "<<<":
                fed = word
            elif m.group(2) == "<<" and word.startswith("\0"):
                fed = bodies[int(word[1:])]
            else:
                targets.append(word)
            i += 2
        if out:
            pairs.append((_split_env(out), fed))
            if scopes is not None:
                scopes.append(inside[n])
        elif fed:  # `<<< "$(cmd)"` with no command: expanded all the same
            targets.append(fed)
    # `> "$(cmd)"`: no argument, but the shell runs it.
    pairs += [([t], None) for t in targets if substitutions(t)]
    if scopes is not None:
        scopes += [(0,)] * (len(pairs) - len(scopes))
    if any(isinstance(w, _Word) for argv, _ in pairs for w in argv) and not _only_text(pairs, targets):
        pairs = [([str(w) for w in argv], fed) for argv, fed in pairs]
    return pairs


def _only_text(pairs, targets):
    """Is every command of the call one that takes a string for data (_TAKES_TEXT),
    or stands beside such a one (_BESIDE) with no such string of its own, and does
    the call write to data files alone (_DATA_FILE)?"""
    values = {}
    for argv, _ in pairs:
        marked = [i for i, w in enumerate(argv) if isinstance(w, _Word)]
        for start in _starts(argv):
            k, passed = command_word(argv, start)
            if not passed <= _KEYWORDS:
                return False
            if k is None:  # assignments alone
                if marked or not all(w in _KEYWORDS or _PLAIN_NAME.match(w) for w in argv[start:]):
                    return False
                for name, _, value in (w.partition("=") for w in argv[start:]):
                    values.setdefault(name, []).append(value)
                continue
            if any("=" in w for w in argv[start:k]):
                return False
            if argv[k] in SHELLS and os.path.basename((argv + [""])[k + 1]) == "intercom.sh":
                k += 1  # `bash x/intercom.sh`, no option between
            name = os.path.basename(argv[k])
            if name not in _BESIDE or "/" in argv[k] and name != "intercom.sh":
                return False
            first = (argv + [""])[k + 1]
            if name == "printf" and re.match(r"-(?!-$)|\$", getattr(first, "live", first)):
                return False  # `-vF` sets a variable, the name of a file to write too
            if marked and (marked[0] <= k or name not in _TAKES_TEXT
                           or name == "printf" and not _plain_printf(argv[k + 1:], marked[-1] - k - 1)):
                return False
    for target in targets:
        whole = re.match(r"\$(\w+|\{\w+\})$", target)
        name = whole[1].strip("{}") if whole else ""
        # a plain name the call never sets is empty: the shell refuses to write
        if not (whole and name not in values and _PLAIN_NAME.match(name + "=")) and not all(
                map(_DATA_FILE.match, values.get(name, [target]))):
            return False
    return True


def _plain_printf(args, last):
    """Does this printf only print? A number (`%d`, a `*` width) is arithmetic in
    zsh, which runs `a[$(…)]`. `last` is the index of the last string that matters:
    none past the format, nothing to ask."""
    at = 1 if args[0] == "--" else 0
    return last <= at or not re.search(r"[%$]", re.sub(r"%(-?\d*[sbq]|%)", "", args[at]))


def _past_options(argv, i, valued):
    """The index past the options that start at `i`, read as getopt reads them: a
    letter in `valued` takes the rest of its word, or the next word (`-p 22`,
    `-p22`, `-tp 22`). Long names follow the letters in `valued`; a unique
    beginning of one stands for it, as getopt_long has it."""
    while i < len(argv) and argv[i].startswith("-") and argv[i] != "-":
        if argv[i] == "--":
            return i + 1
        i += _option_width(argv[i], valued)
    return i


def _option_width(word, valued):
    """2 when the option `word` takes the next word for its value, else 1."""
    letters, *names = valued.split(" ")
    if word.startswith("--"):
        return 2 if "=" not in word and any(name.startswith(word[2:]) for name in names) else 1
    for n, c in enumerate(word[1:], 2):
        if c in letters:
            return 2 if n == len(word) else 1
    return 1


def _starts(argv):
    """Where a command begins in `argv`: at 0, and after `<(` or `>(`, which the
    reader leaves inside the argv of the command they feed."""
    return [0] + [i + 1 for i, w in enumerate(argv) if w in ("<(", ">(")]


def _past_prefix(argv, k):
    """The index past the assignment or the prefix word at `k`, with its options
    and operand, or None when `k` is the command itself."""
    if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", argv[k]):
        return k + 1
    base = os.path.basename(argv[k])
    if base not in _PREFIX:
        return None
    k = _past_options(argv, k + 1, _PREFIX[base])
    while base == "env" and argv[k:k + 1] == ["-"]:  # `env - x`: the same as -i
        k = _past_options(argv, k + 1, _PREFIX[base])
    return k + 1 if base in _PREFIX_OPERAND else k


def _split_env(argv):
    """argv with the word of `env -S 'a b'` (`-vS'a b'`, `--split-string='a b'`)
    split in place, as env itself does before it reads the rest of its options.
    Only where env is run: in `pkill env -SIGTERM x` it is a pattern."""
    whole = []
    for start in reversed(_starts(argv)):
        k = start
        while k is not None and k < len(argv):
            if os.path.basename(argv[k]) == "env":
                argv = _split_at(argv, k, whole)
            k = _past_prefix(argv, k)
    return argv + whole


def _split_at(argv, k, whole):
    """_split_env for the `env` at `k`. A word with a substitution, which ran
    before env did, goes whole into `whole` for inner_scripts: the split tears it.
    It must not go back into argv here — its own `-S` would be split again, for
    ever. Without it every split leaves argv shorter, so the loop ends."""
    j = k + 1
    while j < len(argv) and argv[j].startswith("-") and argv[j] != "--":
        word = argv[j]
        if word.startswith("--"):
            name, _, text = word[2:].partition("=")
            found = "split-string".startswith(name)
        else:
            before, found, text = word[1:].partition("S")
            found = found and not set(before) & set("uCP")
        if not found:
            j += _option_width(word, _PREFIX["env"])
            continue
        rest = argv[j + 1:]
        if not text and rest:
            text, rest = rest[0], rest[1:]
        try:
            words = shlex.split(text)
        except ValueError:
            words = text.split()
        if "$(" in text or "`" in text:
            whole.append(text)
        argv = argv[:j] + words + rest
    return argv


def command_word(argv, start=0):
    """(index of the word the shell runs, or None; the prefixes passed on the
    way): past assignments (`X=1`) and the words that run the word after them
    (`sudo`, `timeout 5`, `xargs -n1`)."""
    k, passed = start, set()
    while k < len(argv):
        after = _past_prefix(argv, k)
        if after is None:
            return k, passed
        if "=" not in argv[k]:
            passed.add(os.path.basename(argv[k]))
        k = after
    return None, passed


def ssh_call(argv, start=0):
    """(host, the words of the remote command) when `argv` runs ssh, else None.
    ssh reads options after the host too."""
    k, _ = command_word(argv, start)
    if k is None or os.path.basename(argv[k]) != "ssh":
        return None
    k = _past_options(argv, k + 1, _SSH_VALUE)
    if k >= len(argv):
        return None
    return argv[k], argv[_past_options(argv, k + 1, _SSH_VALUE):]


def shell_source(argv, i):
    """Where the shell at `argv[i]` takes its script from: ("-c", the text),
    ("file", the path) or ("stdin", None)."""
    j, stdin = i + 1, False
    while j < len(argv) and argv[j][:1] in ("-", "+") and argv[j] not in ("-", "--"):
        if not argv[j].startswith("--"):
            if "c" in argv[j][1:]:
                return "-c", argv[j + 1] if j + 1 < len(argv) else ""
            stdin = stdin or "s" in argv[j][1:]
        j += 2 if argv[j] in ("-o", "+o") else 1
    if j < len(argv) and argv[j] == "--":
        j += 1
    if stdin or j >= len(argv) or argv[j] == "-":
        return "stdin", None
    return "file", argv[j]


def _takes_script(argv):
    """Does this command run what it is fed: a shell with no script of its own
    (`bash`, `bash -s x`), or ssh whose remote side is one."""
    call = ssh_call(argv)
    if call:
        try:
            return not call[1] or any(_takes_script(a) for a, _ in read_commands(" ".join(call[1])))
        except ValueError:
            return False
    k, _ = command_word(argv)
    return k is not None and os.path.basename(argv[k]) in SHELLS and shell_source(argv, k)[0] == "stdin"


def substitutions(word):
    """Command text inside `$( … )` and backticks in one quoted word. Unquoted,
    the reader has split them into commands of their own already; inside "…"
    they are still one word, and the shell runs them all the same. What stood in
    single quotes is passed over where read_commands was sure of it."""
    word = getattr(word, "live", word)
    found, i = [], 0
    while True:
        k = word.find("$(", i)
        if k < 0:
            break
        depth, j = 1, k + 2
        while j < len(word) and depth:
            depth += {"(": 1, ")": -1}.get(word[j], 0)
            j += 1
        found.append(word[k + 2:j - 1] if depth == 0 else word[k + 2:])
        i = j
    found.extend(word.split("`")[1::2])
    return found


def inner_scripts(argv, fed=None):
    """Command text this command will run: `bash -c '…'` (`-lc`, `-ec`, `-o
    pipefail -c`), the words of `eval`, the remote command of `ssh`, the text
    `fed` to a shell (read_commands gives it), and substitutions in quoted words.
    Yields (script, where): `ssh <host>` for what runs there, None for what runs
    where the command itself does.

    The remote command is the words after the host joined with spaces, as ssh
    joins them: quotes around one of them are gone on the other side. `ssh` counts
    only as the command that is run, or `rsync -e ssh a b` would be a call."""
    where = None
    for start in _starts(argv):
        call = ssh_call(argv, start)
        if call:
            where = "ssh " + call[0]
            if call[1]:
                yield " ".join(call[1]), where
    if fed and _takes_script(argv):
        yield fed, where
    for script in substitutions(fed or ""):  # a bare heredoc's run whoever reads it
        yield script, None
    for i, word in enumerate(argv):
        if os.path.basename(word) in SHELLS:
            kind, text = shell_source(argv, i)
            if kind == "-c":
                yield text, where
        elif word == "eval":
            yield " ".join(argv[i + 1:]), where
        for script in substitutions(word):
            yield script, None
