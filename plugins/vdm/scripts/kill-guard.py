#!/usr/bin/env python3
"""
kill-guard — PreToolUse on Bash and Monitor: refuse a signal sent to processes
that a pattern chose and nobody looked at.

The case (2026-12-17, a session of a neighbouring project). To stop its own test
run it ran `pkill -f "<script>" -n`. BSD pkill — the one macOS ships — reads its
options only before the first pattern, so `-n` became a second pattern, and
SIGTERM went to every process of the user whose command line holds `-n`: about
30 terminal tabs, browser processes, Syncthing, supervisord and three live
agents. The agents were hit by the first pattern as well: a session started
with a prompt shows that prompt in its command line, and the prompt named the
same script. The shared rule "aim a step that is hard to undo at the target you
identified" was loaded in that session and did not hold — so a gate.

Two refusals, and pgrep — a read — is never refused:

  1. pkill or killall with a word starting with `-` after the first pattern:
     that word is another pattern, not an option. On Linux procps reorders
     options and it would work; options first works everywhere.
  2. pkill -f, and the same act in its two neighbouring forms: `kill` given
     `$(pgrep -f …)` or `` `pgrep -f …` ``, and `pgrep -f … | xargs kill`. The
     pattern is matched against every full command line of the user — other
     sessions' prompts and the commands they are running included. A warning
     was not an option: a PreToolUse hook that lets the call through lets the
     signal go in the same call. Measured over a month of transcripts before
     deciding: 63 `pkill -f` calls, one of them the case above
     (docs/tasks/bash-kill-guard/workitem.md, DL #1). `kill -0` (is it alive?)
     sends nothing and passes.

The refusal names the cause and the move: options before the pattern; for -f,
`pgrep -fl` with the same arguments, then `kill <pid>` for the line checked.

The command is read the way the shell reads it (lib/shellwords.py): quotes,
heredoc bodies and comments are not commands, so `echo "pkill -f x -n"` and a
heredoc that mentions pkill pass. Read inside: `bash -c '…'`, `eval`, `$( … )`
and backticks in quoted words, and the remote command of `ssh` — a pkill on
the other machine hits the same kind of processes there.

The reader drops the separators, so a pipe is not told from `;`: after
`pgrep -f`, any later `xargs … kill` of the same command is read as the end of
its pipe. That errs toward refusing, inside the guard's scope. A command whose
quotes cannot be read is refused when it names what the hook's prefilter looks
for — pkill, killall, or pgrep with kill — and passes otherwise. procps long
options are read too: `--full` is -f. All three were open in 2.100.0 and found
by a review of its push (workitem, DL #4).

Not modelled: a loop over pgrep's output (`for p in $(pgrep -f x); do kill
$p; done`), aliases and functions.

Exit codes: 0 allow, 2 refuse (stderr goes to the assistant). Anything else is
read by kill-guard-hook.sh as "no verdict".

@see docs/tasks/bash-kill-guard/workitem.md
"""
import json
import os
import re
import shlex
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib"))

from shellwords import simple_commands  # noqa: E402

# Every harness tool whose `command` is handed to a shell — the same pair as
# git-guard's SHELL_TOOLS, and the matcher in hooks.json names both.
SHELL_TOOLS = ("Bash", "Monitor")

_SHELLS = {"sh", "bash", "zsh", "dash", "ksh"}
_MAX_DEPTH = 4

# BSD pgrep/pkill (macOS), option letters: without a value, and with one.
_PG_FLAGS = set("ILafilnoqvx")
_PG_VALUE = set("FGPUdgtu")
# procps (Linux) long options that take a value, and the one that means -f.
_PG_LONG_VALUE = {"signal", "delimiter", "pgroup", "group", "session", "terminal", "euid", "uid",
                  "parent", "pidfile", "older", "ns", "nslist", "runstates", "env", "cgroup"}
# BSD killall: options with a value.
_KA_VALUE = {"-u", "-t", "-c"}

# Words that stand before the command they run.
_PREFIX = {"sudo", "env", "nohup", "command", "exec", "time", "!", "nice", "then", "do",
           "else", "elif", "if", "while", "until", "{", "xargs", "caffeinate"}
_PREFIX_VALUE = {
    "sudo": {"-u", "-g", "-h", "-p", "-C", "-D", "-r", "-t", "-T", "-U"},
    "nice": {"-n"},
    "xargs": {"-I", "-J", "-L", "-n", "-P", "-R", "-S", "-s", "-d", "-E"},
    "env": {"-u", "-C", "-P", "-S"},
}
_SSH_VALUE = set("BbcDEeFIiJLlmOoPpQRSWw")
_REDIR = re.compile(r"^(\d*)(>>?|<<?<?|>&|<&|&>>?|>\||<>)$")

# What a command whose quotes could not be read is still refused for: the
# scope of the hook's prefilter — pkill, killall, or pgrep and kill together —
# as words, a path before them allowed (`/usr/bin/pkill`). 2.100.0 left the
# path and the pair out, and let both through unread (review of the push).
_W = r"(?<![\w.-]){}(?![\w-])"
_UNREAD = re.compile("|".join([
    _W.format("(?:pkill|killall)"),
    _W.format("pgrep") + r"[\s\S]*" + _W.format("kill"),
    _W.format("kill") + r"[\s\S]*" + _W.format("pgrep"),
]))


def _strip_redirections(argv):
    """argv without its redirections: `2>/dev/null` reaches here as `2`, `>`,
    `/dev/null`, and the `2` is not a second pattern."""
    out, i = [], 0
    while i < len(argv):
        m = _REDIR.match(argv[i])
        if m:
            if out and out[-1].isdigit():
                out.pop()
            i += 2
            continue
        out.append(argv[i])
        i += 1
    return out


def _command_word(argv):
    """Index of the word the shell runs: past assignments (`X=1`) and the
    prefixes that run the word after them (`sudo`, `timeout 5`, `xargs -n1`)."""
    return _walk(argv)[0]


def _through_xargs(argv):
    """The command word, when `xargs` stands among the prefixes before it — `xargs
    kill`, `sudo xargs kill`, `xargs -I{} sudo kill {}` — else None."""
    k, passed = _walk(argv)
    return k if k is not None and "xargs" in passed else None


def _walk(argv):
    """(index of the command word or None, the prefixes passed on the way)."""
    k, passed = 0, set()
    while k < len(argv):
        w = argv[k]
        if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", w):
            k += 1
            continue
        base = os.path.basename(w)
        if base in _PREFIX or base == "timeout":
            passed.add(base)
            values = _PREFIX_VALUE.get(base, set())
            k += 1
            while k < len(argv) and argv[k].startswith("-") and argv[k] != "-":
                k += 2 if argv[k] in values else 1
            if base == "timeout" and k < len(argv):
                k += 1  # the duration
            continue
        return k, passed
    return None, passed


def _substitutions(word):
    """Command text inside `$( … )` and backticks in one quoted word. Unquoted,
    the reader has split them into commands of their own already."""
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


def _inner_scripts(argv):
    """Command text this command will run: `bash -c '…'` (`-lc`, `-ec`, `-o
    pipefail -c`), the words of `eval`, the remote command of `ssh`, and
    substitutions inside quoted words. Yields (script, where) — `where` names the
    wrapper for the refusal."""
    for i, word in enumerate(argv):
        base = os.path.basename(word)
        if base in _SHELLS:
            j = i + 1
            while j < len(argv) and argv[j][:1] in "-+" and argv[j] not in ("-", "--"):
                flag = argv[j]
                if flag in ("-o", "+o"):
                    j += 2
                    continue
                if not flag.startswith("--") and "c" in flag[1:]:
                    if j + 1 < len(argv):
                        yield argv[j + 1], None
                    break
                j += 1
        elif base == "ssh":
            j = i + 1
            while j < len(argv) and argv[j].startswith("-") and argv[j] != "-":
                flag = argv[j]
                j += 2 if len(flag) == 2 and flag[1] in _SSH_VALUE else 1
            if j + 1 < len(argv):
                yield " ".join(argv[j + 1:]), "ssh " + argv[j]
        elif word == "eval":
            yield " ".join(argv[i + 1:]), None
        for script in _substitutions(word):
            yield script, None


def _is_signal(word):
    """`-9`, `-TERM`, `-SIGKILL`, `-HUP`: pkill and killall take the signal as
    an option word of its own."""
    body = word[1:]
    return body.isdigit() or (len(body) > 1 and body.isalpha() and body.isupper())


def _read_options(tool, args):
    """(options, patterns, late): the options before the first pattern, every
    pattern word, and the words starting with `-` that stand after the first
    pattern — another pattern each, on BSD."""
    opts, pats, late = [], [], []
    i, ended = 0, False
    while i < len(args):
        w = args[i]
        if pats:
            if w.startswith("-") and not ended:
                late.append(w)
            pats.append(w)
            i += 1
            continue
        if ended or not w.startswith("-") or w == "-":
            pats.append(w)
            i += 1
            continue
        if w == "--":
            ended = True
            i += 1
            continue
        opts.append(w)
        if w.startswith("--"):
            if "=" not in w and w[2:] in _PG_LONG_VALUE and i + 1 < len(args):
                opts.append(args[i + 1])
                i += 1
        elif tool == "killall":
            if w in _KA_VALUE and i + 1 < len(args):
                opts.append(args[i + 1])
                i += 1
        elif not _is_signal(w):
            body = w[1:]
            for n, c in enumerate(body):
                if c in _PG_VALUE:
                    if n == len(body) - 1 and i + 1 < len(args):
                        opts.append(args[i + 1])
                        i += 1
                    break
        i += 1
    return opts, pats, late


def _letters(opts):
    """Option letters of pgrep/pkill as given, up to a letter that takes a value."""
    out = set()
    for w in opts:
        if w.startswith("--"):
            name = w[2:].split("=", 1)[0]
            if name and "full".startswith(name):
                out.add("f")
            continue
        if not w.startswith("-") or _is_signal(w):
            continue
        for c in w[1:]:
            out.add(c)
            if c in _PG_VALUE:
                break
    return out


def _signal_zero(argv):
    """`kill -0 …` / `kill -s 0 …`: asks whether a process lives, sends nothing."""
    for i, w in enumerate(argv[1:], 1):
        if w in ("-0", "-SIG0"):
            return True
        if w in ("-s", "-n") and i + 1 < len(argv) and argv[i + 1] in ("0", "SIG0"):
            return True
        if not w.startswith("-"):
            break
    return False


def _pgrep_line(opts, pats, late):
    """The read that comes first: pgrep with the same choice of processes, -l
    to see each command line, options before the patterns."""
    keep, words, i = [], opts + late, 0
    while i < len(words):
        w = words[i]
        if w.startswith("--signal"):
            i += 1 if "=" in w else 2
            continue
        if w.startswith("-") and (_is_signal(w) or w == "-I"):
            i += 1
            continue
        keep.append(w)
        i += 1
    if "l" not in _letters(keep):
        keep = ["-fl" if w == "-f" else w for w in keep]
        if "l" not in _letters(keep):
            keep.append("-l")
    patterns = [p for p in pats if p not in late]
    words = ["pgrep"] + keep + (["--"] if any(p.startswith("-") for p in patterns) else []) + patterns
    return shlex.join(words)


def _reordered(tool, opts, pats, late):
    patterns = [p for p in pats if p not in late]
    return shlex.join([tool] + opts + late + patterns)


def _there(where, line):
    """A step for the other machine is written to run there."""
    if not where:
        return line
    if "'" in line and not any(c in line for c in '"$`\\'):
        return f'{where} "{line}"'
    return f"{where} {shlex.quote(line)}"


def _findings(command, where=None, depth=0):
    """Every refusal `command` earns, as (kind, detail) — kind is `late`,
    `pattern` or `unread`."""
    if depth > _MAX_DEPTH:
        return []
    try:
        commands = [_strip_redirections(a) for a in simple_commands(command)]
    except ValueError:
        if _UNREAD.search(command):
            return [("unread", {"command": command, "where": where})]
        return []
    found = []
    for n, argv in enumerate(commands):
        k = _command_word(argv)
        if k is not None:
            tool = os.path.basename(argv[k])
            run = argv[k:]
            nxt = commands[n + 1] if n + 1 < len(commands) else []
            nk = _command_word(nxt) if nxt else None
            nxt_run = nxt[nk:] if nk is not None else []
            if tool in ("pkill", "killall"):
                opts, pats, late = _read_options(tool, run[1:])
                info = {"tool": tool, "opts": opts, "pats": pats, "late": late,
                        "command": shlex.join(run), "where": where}
                if late:
                    found.append(("late", info))
                if tool == "pkill" and "f" in _letters(opts):
                    found.append(("pattern", info))
            elif tool == "kill" and not _signal_zero(run):
                # `kill $(pgrep -f x)`: unquoted, the reader ends kill's words
                # at `$` and gives pgrep's its own; with backticks kill is left
                # with no pid at all. Quoted, the substitution stays in a word.
                operands, j = [], 1
                while j < len(run):
                    if run[j] in ("-s", "-n"):
                        j += 2
                        continue
                    if not run[j].startswith("-"):
                        operands.append(run[j])
                    j += 1
                scripts = []
                if (not operands or operands[-1].endswith("$")) and nxt_run \
                        and os.path.basename(nxt_run[0]) == "pgrep":
                    scripts.append(nxt_run)
                for w in run[1:]:
                    for s in _substitutions(w):
                        try:
                            for a in simple_commands(s):
                                a = _strip_redirections(a)
                                ak = _command_word(a)
                                if ak is not None and os.path.basename(a[ak]) == "pgrep":
                                    scripts.append(a[ak:])
                        except ValueError:
                            pass
                for pg in scripts:
                    opts, pats, late = _read_options("pgrep", pg[1:])
                    if "f" in _letters(opts):
                        found.append(("pattern", {"tool": "kill $(pgrep -f …)", "opts": opts,
                                                  "pats": pats, "late": late,
                                                  "command": shlex.join([w for w in run if w != "$"]) + " $(" + shlex.join(pg) + ")",
                                                  "where": where}))
            elif tool == "pgrep":
                # `pgrep -f x | … | xargs kill`: a pipe is a separator to the
                # reader, so any later `xargs … kill` of the same command is
                # read as its end — a stage between (`grep -v grep`) and a
                # prefix (`sudo xargs`) included. Errs toward refusing: a later
                # `xargs kill` fed from elsewhere is refused too.
                opts, pats, late = _read_options("pgrep", run[1:])
                if "f" in _letters(opts):
                    for later in commands[n + 1:]:
                        xk = _through_xargs(later)
                        if xk is not None and os.path.basename(later[xk]) == "kill" \
                                and not _signal_zero(later[xk:]):
                            found.append(("pattern", {"tool": "pgrep -f … | xargs kill", "opts": opts,
                                                      "pats": pats, "late": late,
                                                      "command": shlex.join(run) + " | … " + shlex.join(later),
                                                      "where": where}))
                            break
        for script, inner_where in _inner_scripts(argv):
            found.extend(_findings(script, inner_where or where, depth + 1))
    return found


CASE = ("Why a refusal and not a warning: the signal would go in this very call. On 2026-12-17\n"
        "  `pkill -f \"<script>\" -n` sent SIGTERM to about 30 terminal tabs, Syncthing, supervisord\n"
        "  and three live agents.")


def _message(findings):
    lines = []
    for kind, f in findings:
        where = f.get("where")
        on = f" (inside `{where} …`)" if where else ""
        if kind == "unread":
            lines += [
                f"[kill-guard] Refused: a command that names pkill, killall, or pgrep beside kill, and its",
                f"  quotes could not be read{on}. Whether it signals processes a pattern chose could not be",
                "  told. Write it with plain quotes ('…' or \"…\", not $'…'), or give the kill a call of its own.",
                "",
            ]
            continue
        shown = f["command"]
        if kind == "late":
            words = ", ".join(f"`{w}`" for w in f["late"])
            lines.append(f"[kill-guard] Refused: `{shown}`{on} — {words} stands after the pattern.")
            if f["tool"] == "killall":
                lines += [
                    "  BSD killall (macOS) reads options only before the first name: here " + words + " is",
                    "  another process name — with -m a regex, which finds every process whose name holds it —",
                    "  and the option itself is never applied.",
                    "  Do: options before the name —",
                    "    " + _there(where, _reordered(f["tool"], f["opts"], f["pats"], f["late"])),
                    "",
                ]
            elif "f" not in _letters(f["opts"]):
                lines += [
                    "  BSD pkill (macOS) reads options only before the first pattern: here " + words + " is",
                    "  another pattern, and the signal goes to every process of yours whose name holds it.",
                    "  Do: options before the pattern —",
                    "    " + _there(where, _reordered(f["tool"], f["opts"], f["pats"], f["late"])),
                    "",
                ]
            else:
                lines += [
                    "  BSD pkill (macOS) reads options only before the first pattern: here " + words + " is",
                    "  another pattern, and with -f the signal goes to every process of yours whose command",
                    "  line holds it. Options go before the pattern — and this is -f, so see the next refusal.",
                    "",
                ]
            continue
        lines += [
            f"[kill-guard] Refused: `{shown}`{on} signals whatever its pattern finds in any full",
            "  command line of yours, unseen. Other sessions' command lines hold their prompts and the",
            "  commands they are running, so a file name from shared work finds them too.",
            "  Do, as two calls:",
            "    1. " + _there(where, _pgrep_line(f["opts"], f["pats"], f["late"])) + "    — the same choice, as a list",
            "    2. " + _there(where, "kill <pid>") + "    — only for a line you checked is yours",
            "  A background task this session started: stop it through the harness's own task stop.",
            "",
        ]
    lines.append("  " + CASE)
    return "\n".join(lines) + "\n"


def main():
    raw = sys.stdin.read()
    try:
        payload = json.loads(raw)
    except ValueError:
        sys.exit(3)
    if not isinstance(payload, dict) or not payload.get("tool_name"):
        sys.exit(3)
    if payload.get("tool_name") not in SHELL_TOOLS:
        sys.exit(0)
    command = (payload.get("tool_input") or {}).get("command")
    if not isinstance(command, str) or not command:
        sys.exit(0)
    findings = _findings(command)
    if not findings:
        sys.exit(0)
    seen, unique = set(), []
    for kind, f in findings:
        key = (kind, f.get("command"), f.get("where"))
        if key not in seen:
            seen.add(key)
            unique.append((kind, f))
    sys.stderr.write("\n" + _message(unique))
    sys.exit(2)


if __name__ == "__main__":
    main()
