#!/bin/bash
# shellwords.test.sh — RED TESTS for the reader three guards share,
# plugins/{vdm,vdm-git,vdm-comms}/lib/shellwords.py (Sidetrack #18,
# docs/tasks/crystal-wake/workitem.md; the vdm copy since vdm 2.100.0, for
# kill-guard — docs/tasks/bash-kill-guard/workitem.md).
#
# The reader promises the shell's own reading of a command, as far as a guard
# needs it:
#   * text the shell does not read as words is cut — a heredoc body, a comment;
#   * a heredoc is cut only when a line closes it, or `$((1<<2))` would hide
#     everything after it;
#   * `<<` and `#` inside quotes stay text, and a `#` inside a word is no comment;
#   * a line continuation is joined, as the shell joins it;
#   * a newline outside quotes ends a simple command, as `;` does;
#   * the command splits into simple commands with the quotes removed, and
#     redirections stay where a guard can read them;
#   * a command whose quotes do not close is not guessed at: ValueError.
#
# The cases run against every copy of the file. check-lib-sync keeps the copies
# byte-identical; this suite says what the bytes must do. It also runs
# git-guard's case table, the reader's heaviest user, and kill-guard's suite:
# a change to the reader alone runs this suite and not theirs.
#
# Run: bash tests/shellwords.test.sh   (exit 0 = all pass)
set -u

# No git in here, but the isolation suite requires the scrub of every harness
# (tests/gates-harness-isolation.test.sh) — a rule with an exception is a rule
# someone has to remember.
unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY \
      GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE \
      GIT_PREFIX GIT_CEILING_DIRECTORIES GIT_INDEX_VERSION \
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE \
      GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR \
      VDX_FOCUSED VDX_INTERCOM VDX_HQ CLAUDE_CODE_SESSION_ID 2>/dev/null || true

# Nor the machine's git config: git 2.54 runs a hook declared there
# (`hook.<name>.command`) on every commit, a fixture's included — the case is
# in tests/gates.test.sh.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t shellwords)
trap 'rm -rf "$TMP"' EXIT

# Written to a file, not run from $( ): a heredoc inside $( ) is where bash
# 3.2's own parser trips over an apostrophe.
cat > "$TMP/cases.py" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
from shellwords import shell_text, simple_commands
import shellwords

TEXT = [  # (what, command, what the shell reads as words)
    ("a heredoc body is cut",
     "cat <<'PY'\nx = \"it's\"\nPY\necho done", "cat <<'PY'\necho done"),
    ("<<- ends at a tab-indented delimiter",
     "cat <<-EOF\n\tit's\n\tEOF\necho done", "cat <<-EOF\necho done"),
    ("a << that no line closes cuts nothing",
     "echo $((1<<2))\ncp a b", "echo $((1<<2))\ncp a b"),
    ("two heredocs on one line are read in turn",
     "cat <<A <<B\na\nA\nb\nB\nnext", "cat <<A <<B\nnext"),
    ("a here-string is no heredoc",
     "cat <<<\"it's\" > f\nnext", "cat <<<\"it's\" > f\nnext"),
    ("<< inside quotes is text, even with a line that would close it",
     "echo \"a <<b\"\nb\nnext", "echo \"a <<b\"\nb\nnext"),
    ("a comment is cut to the end of its line",
     "ls # it's\nnext", "ls \nnext"),
    ("# inside a word is no comment", "curl http://x/#frag", "curl http://x/#frag"),
    ("# inside quotes is no comment", "echo \"step #1\"", "echo \"step #1\""),
    ("$# is no comment", "echo $#", "echo $#"),
    ("a line continuation is joined", "git \\\ncommit", "git commit"),
    ("…inside double quotes too", "echo \"a\\\nb\"", "echo \"ab\""),
    ("…but not inside single quotes", "echo 'a\\\nb'", "echo 'a\\\nb'"),
]
CMDS = [  # (what, command, the simple commands)
    ("separators end a simple command",
     "a; b && c | d || e & f", [["a"], ["b"], ["c"], ["d"], ["e"], ["f"]]),
    ("( ) and $( ) open commands of their own",
     "echo $(git status) (cd x)", [["echo", "$"], ["git", "status"], ["cd", "x"]]),
    ("backticks open a command of their own",
     "x=`git status`", [["x="], ["git", "status"]]),
    ("redirections stay in the argv",
     "cat > f 2>&1", [["cat", ">", "f", "2", ">&", "1"]]),
    ("quotes come off",
     "'git' \"commit\" -m 'a b'", [["git", "commit", "-m", "a b"]]),
    ("a newline outside quotes ends a simple command",
     "a\nb", [["a"], ["b"]]),
    ("…inside quotes it is text",
     "echo 'a\nb'", [["echo", "a\nb"]]),
    ("…a continuation joins lines, it does not end a command",
     "cp a \\\nb", [["cp", "a", "b"]]),
    ("…after a heredoc body the next line is a command of its own",
     "cat <<'E'\nx\nE\nnext", [["cat", "<<", "E"], ["next"]]),
    ("a separator right before a redirection still ends the command",
     "a;>f b\n<g c &>h", [["a"], [">", "f", "b"], ["<", "g", "c", "&>", "h"]]),
    ("…and a newline after | or && belongs to the operator",
     "a |\nb &&\nc", [["a"], ["b"], ["c"]]),
]

# read_commands: the argv without its redirections, and the text the command is
# fed — a heredoc body or a here-string.
FED = [
    ("redirections come off, a heredoc body is what the command is fed",
     "cat > f 2>&1 <<E\nx\nE\nnext a", [(["cat"], "x\n"), (["next", "a"], None)]),
    ("two heredocs: the last one is the input",
     "cat <<A <<B\na\nA\nb\nB", [(["cat"], "b\n")]),
    ("a here-string", "cat <<< 'a b'", [(["cat"], "a b")]),
    ("a << no line closes feeds nothing", "cat <<E\nx", [(["cat"], None), (["x"], None)]),
    ("env -S is split in place, as env splits it", "env -i -u A -S 'a b' c",
     [(["env", "-i", "-u", "A", "a", "b", "c"], None)]),
    ("env -vS glued", "env -vS'a b' c", [(["env", "a", "b", "c"], None)]),
    ("env --split=, after a lone -", "env - --split='-i a'", [(["env", "-", "-i", "a"], None)]),
    ("env without -S", "env -u S X=1 a", [(["env", "-u", "S", "X=1", "a"], None)]),
    ("a quoted << is a word", "echo '<<x' y", [(["echo", "<<x", "y"], None)]),
]
# inner_scripts: command text run from inside a command, and where it runs.
H = "ssh h"
INNER = [
    ("bash -c", "bash -lc 'a b'", [("a b", None)]),
    ("bash -o pipefail -c", "bash -o pipefail -c a", [("a", None)]),
    ("eval", "eval a 'b c'", [("a b c", None)]),
    ("$( ) and backticks in a quoted word", 'x "$(a $(b)) `c`"', [("a $(b)", None), ("c", None)]),
    ("ssh, quoted", "ssh h 'a && b'", [("a && b", H)]),
    ("ssh, bare words are joined", "ssh h a 'b c'", [("a b c", H)]),
    ("ssh, options with values", "ssh -o X=y -p2 -tp 22 -i k h a", [("a", H)]),
    ("ssh, options after the host", "ssh h -p 22 -t a", [("a", H)]),
    ("ssh behind sudo, an assignment, timeout", "X=1 sudo -u bob timeout 5 ssh h a", [("a", H)]),
    ("a long option with a value before ssh", "sudo --user bob nice --adj 5 ssh h a", [("a", H)]),
    ("a long option without one", "timeout --foreground 5 ssh h a", [("a", H)]),
    ("a shell behind env -S, fed a script", "env -S 'bash -s' <<E\na\nE", [("a\n", None)]),
    ("ssh in <( )", "diff <(ssh h a) f", [("a", H)]),
    ("ssh as an argument is no call", "grep ssh h a", []),
    ("a shell fed a script", "sudo bash -s x <<E\na\nE", [("a\n", None)]),
    ("ssh with a remote shell fed a script", "ssh h bash <<E\na\nE", [("bash", H), ("a\n", H)]),
    ("ssh with no command, fed a script", "ssh h <<E\na\nE", [("a\n", H)]),
    ("text fed to a reader is no script", "ssh h 'cat > f' <<E\na\nE", [("cat > f", H)]),
    ("a script file: the input is its data", "bash f <<E\na\nE", []),
]
# A single-quoted string is text: the shell runs nothing in it. Whatever makes
# that doubtful — a quote that is no quote, a call that runs what it is given —
# leaves the string read as before, substitutions and all. § is the string.
LIVE = [  # (what, command, are its substitutions read?)
    ("in an argument", "printf § >> f.md", False),
    ("glued to a word", "echo x§y", False),
    ("beside a double-quoted word", 'echo "b" §', False),
    ("after \\'", "echo it\\'s §", False),
    ("after a plain ${name}", 'echo "${F}" §', False),
    ("inside $( )", "echo $(printf §)", True),
    ("after a heredoc a line closes", "cat <<'E'\nit's\nE\necho §", False),
    ("as an argument of a script file", "bash x/intercom.sh --body §", False),
    ("a here-string of a reader", "cat <<< §", False),
    ("inside double quotes a ' is no quote", 'echo "§"', True),
    ("double quotes nested through $( )", 'echo "$(echo "§")"', True),
    ("inside ${ / }", "echo ${v/§/y}", True),
    ("inside a double-quoted ${ / }", 'echo "${v/§/y}"', True),
    ("after $'…'", "echo $'\\'' x `c` $(d) \\'", True),
    ("inside backticks", "echo `echo §`", True),
    ("inside $(( ))", "echo $((v[§]))", True),
    ("after a heredoc no line closes", "cat <<E\n§", True),
    ("before a heredoc whose delimiter holds a backquote", "echo § | sh <<'E'`x y`", True),
    ("piped into a shell, a redirection on the next line", "printf § | sh\n<<E", True),
    ("in a here-string no command reads", '<<< "§"', True),
    ("sh -c", "sh -c §", True),
    ("eval", "eval §", True),
    ("ssh", "ssh h §", True),
    ("find … -exec sh -c", "find . -exec sh -c § \\;", True),
    ("piped into a shell", "printf § | sh", True),
    ("a here-string of a shell", "bash <<< §", True),
    ("kept in a variable for eval", 'v=§; eval "$v"', True),
    ("written to a file the call runs", "printf § > x.sh && sh ./x.sh", True),
    ("…or runs by its path", "printf § > x.sh; chmod +x x.sh; ./x.sh", True),
    ("<( ) given to a shell", "bash <(printf §)", True),
    ("a shell named by a variable", "$SHELL -c §", True),
    ("perl, whose backticks run", "perl -e §", True),
    ("trap", "trap § EXIT", True),
    ("beside a redirection to \"`c`\"", 'printf § > "x`c`"', True),
    ("a bare heredoc fed to a shell: its quotes are text", "bash <<E\na §\nE", True),
    ("after an unquoted ${name}", "echo ${F} §", False),
    ("after backticks holding double quotes", "echo \"`b \"'x $(d)'\"`\"", True),
    ("inside a quoted ${ / }, in quotes of its own", 'echo "${v/"§"/y}"', True),
    ("inside a quoted $[ ], in quotes of its own", 'echo "$["§"]"', True),
    ("inside $(( )) alone", "echo $((§))", True),
    ("inside $[ ]", "echo $[ § ]", True),
    ("in a subscript", "v[§]=1", True),
    ("beside a character the reader marks with", "echo \x01 §", True),
    ("code for python -c", "python3 -c §", True),
    ("a command for git rebase --exec", "git rebase --exec § x", True),
    ("…while git log takes text", "git log --grep §", True),
    ("a shell reading /dev/stdin", "printf § | sh /dev/stdin", True),
    ("a command named by a substitution", "$(cat f) -c §", True),
    ("a shell named by a variable and more", "${v}sh -c §", True),
    ("a shell's name with a variable after it", "printf § | sh$v", True),
    ("a shell whose script came out empty", "printf § | sh $(cat f)", True),
    ("a script named under a variable directory, run by a shell", 'bash "$S/intercom.sh" --body §', False),
    ("a script named under a variable directory", '"$S/intercom.sh" --body §', False),
    ("zsh's =bash", "=bash -c §", True),
    ("a bare heredoc, the backquotes escaped", "cat <<E\na \\`c\\` \\$(d)\nE", False),
    ("…and the backslash escaped", "cat <<E\na \\\\`c` \\\\$(d)\nE", True),
    (". given <( )", ". <(printf §)", True),
    ("written to a file sudo runs", "printf § > x.sh; sudo ./x.sh", True),
    ("a bare heredoc a reader is fed", "cat <<E\na §\nE", True),
    ("…a quoted one", "cat <<'E'\na §\nE", False),
    ("kept, then expanded by ${v@P}", "v=§; echo ${v@P}", True),
    ("…written, then expanded by zsh's (e)", "echo § > f; echo ${(e)v}", True),
    ("…written, then read by arithmetic", "echo § > f; echo $((v))", True),
    ("…written, then run inside a quoted $( )", 'echo § > f; echo "$(sh g)"', True),
    ("kept in a variable", "v=§", True),
    ("…by printf -v", "printf -v v §", True),
    ("…in front of a command", "PAGER=§ git log", True),
    ("beside a variable set to something else", "v=1; echo §", False),
    ("beside a loop", "if true; then echo §; fi", False),
    ("beside sed -n", "sed -n 1,5p f; echo §", True),
    ("piped into another sed", "echo § | sed 's/x/y/e'", True),
    ("a script that has a known command's name", "bash cat §", True),
    ("beside a sed -n that may run its input", "sed -n 's/x/y/e' f; echo §", True),
    ("a program not on the list", "echo § | frobnicate", True),
    ("…given the text itself", "frobnicate §", True),
    ("one that stands beside, given the text", "date §", True),
    ("behind a prefix that runs a string", "watch echo §", True),
    ("git submodule foreach", "git submodule foreach §", True),
    ("python -c with its value glued", "python3 -c§", True),
    ("bash -O with a value", "bash -O extglob -c §", True),
    ("…before a known script", "bash --rcfile f x/intercom.sh §", True),
    ("a shell named by a pattern", "/bin/ba?h -c §", True),
    ("…by braces", "{/bin/bash,-c} §", True),
    ("…by a quoted substitution with a path after it", '"$(echo /bin)/bash" -c §', True),
    ("a known name, written by the call", "echo § > cat; ./cat", True),
    ("…and given to a shell", "echo § > intercom.sh; bash intercom.sh", True),
    ("…written through a variable", "F=intercom.sh; echo § > $F; bash intercom.sh", True),
    ("…its name put together", "a=inter; echo § > ${a}com.sh; bash intercom.sh", True),
    ("…written by tee", "echo § | tee inter*; bash intercom.sh", True),
    ("…written by git log", "echo §; git log --output=intercom.sh; bash intercom.sh", True),
    ("beside git log, which can write and run", "echo §; git log -1", True),
    ("…given the text", "git log --grep=§", True),
    ("beside sed, whose words may turn into options", "sed -n 1p {-e,x}; echo §", True),
    ("beside uniq, which writes its second word", "echo § | uniq - g", True),
    ("piped into tee", "echo § | tee x.md", True),
    ("written to a config", "echo § > .git/config", True),
    ("…to a script by its path", "echo § > lib/x.sh; x/intercom.sh check", True),
    ("…to a file with no extension", "echo § > f", True),
    ("…to a variable of the environment", "echo § > $BASH_ENV", True),
    ("…to a plain name never set here, so nowhere", 'echo § >> "$F"', False),
    ("…to one of two values", "F=x.md; F=x.sh; echo § > $F", True),
    ("…to a value replaced later", "F=x.sh; echo § > $F; F=x.md", True),
    ("beside a changed PATH, nothing written", "PATH=.; echo §; ls", True),
    ("…changed for one command", "PATH=. ls; echo §", True),
    ("beside a known name run by its path", "echo §; ./ls", True),
    ("in the path of a known script", "§/intercom.sh check", True),
    ("…to a name set by printf -v", "printf -vF %s x.sh; echo § > $F", True),
    ("…by an option from a variable", "printf $o %s x.sh; echo § > $F", True),
    ("…by a loop", "for F in x.sh; do echo § > $F; done", True),
    ("…by read", "read F; echo § > $F", True),
    ("…to a name zsh cuts", "echo § > $F:r.md", True),
    ("…to a name put together", "echo § > $F.md", True),
    ("…to a name set by an option in braces", "printf {-vF,%s} x.sh; echo § > $F", True),
    ("…to a directory zsh cuts", "echo § > $F:s/zz/x.md", True),
    ("…in double quotes", 'echo § > "${F}:s/zz/x.md"', True),
    ("…with a flag of zsh before the name", "echo § > $=F:s/zz/x.md", True),
    ("…another", "echo § > $~F/x.md", True),
    ("…in double quotes", 'echo § > "$^F/x.md"', True),
    ("beside a plain substitution", "echo $(date) §", True),
    ("beside a subscript in double quotes", 'echo "$v[w]" §', True),
    ("beside arithmetic", "((v)); echo §", True),
    ("inside arithmetic, after a known name", "(( echo § ))", True),
    ("in a subshell", "( echo § )", True),
    ("written to an exit code zsh cuts", "echo § > $?:s/0/x.md", True),
    ("beside a subscript of the exit code", 'echo "$?[w]" §', True),
    ("written over with >|", "echo § >| x.sh", True),
    ("…with >!", "echo § >! x.sh", True),
    ("…with both outputs", "echo § &> x.sh", True),
    ("…with both outputs, the other way", "echo § >& x.sh", True),
    ("…through a descriptor", "echo § 1<>x.sh", True),
    ("beside plain variables", 'echo "$a/${b}" $c §', False),
    ("beside a pattern, which may be an option", "ls *; echo §", True),
    ("…of one character", "ls ?; echo §", True),
    ("…of a set", "ls [a-z]; echo §", True),
    ("beside the last exit code", "echo §; echo $?", False),
    ("in a group", "{ echo §; }", True),
    ("written to a note", "echo § >> x.md", False),
    ("…through a variable", "F=/p/x.md; echo § >> ${F}", False),
    ("…with a word of a directory before it", 'echo § >> "$S/x.txt" 2>&1', False),
    ("…its errors dropped", "echo § 2>/dev/null", False),
    ("printf -v glued to its name", "printf -vv §", True),
    ("printf of a number, arithmetic in zsh", "printf %d §", True),
    ("…a width", "printf '%*s' § x", True),
    ("…a format from a variable", "printf $f §", True),
    ("printf of strings", "printf '%s\\n%-5s 100%%' § x", False),
    ("printf of the text alone", "printf § >> x.md", False),
    ("printf, options ended", "printf -- §", False),
    ("beside a sed with a second script", "sed -n 1p -e '1e sh' f; echo §", True),
    ("…a script in a file", "echo § > g; sed -n 1p -f g f", True),
    ("beside a changed PATH", "PATH=.; echo § > ls; ls", True),
    ("…zsh's path", "path=.; echo § > ls; ls", True),
    ("beside a pager set for one command", "GIT_PAGER=sh git log --format=§", True),
    ("written into a shell", "echo § > >(sh)", True),
    ("a glob qualifier that runs a string", "echo *(e:§:)", True),
    ("a subscript of a variable", "echo $v[1+§]", True),
    ("beside a function under a known name", "ls() { cat; }; echo §; ls", True),
]
def ran(cmd, depth=0):
    """Every command `cmd` would run, as the guards collect them."""
    found = set()
    for argv, fed in shellwords.read_commands(cmd):
        found.add(argv[0])
        for script, _ in shellwords.inner_scripts(argv, fed) if depth < 3 else ():
            found |= ran(script, depth + 1)
    return found
for what, cmd, want in LIVE:
    # each form alone: one found must not stand for the other
    got = [ran(cmd.replace("§", t)) & {"c", "d"} for t in ("'x `c`'", "'x $(d)'")]
    ok = [bool(g) for g in got] == [want, want]
    print(("ok\t" if ok else "bad\t") + "RED: "*(not want) + "single quotes, %s: %s" % (what, "a doubt, read on" if want else "text") + ("" if ok else "\tgot %r" % (got,)))
got = [a for a, _ in shellwords.read_commands("a 'x `c` $(d)'")] if hasattr(shellwords, "read_commands") else None
print("ok\tthe word itself is whole" if got == [["a", "x `c` $(d)"]] else "bad\tthe word itself is whole\tgot %r" % (got,))

for what, cmd, want in FED:
    try: got = shellwords.read_commands(cmd)
    except AttributeError as e: got = e
    print("ok\t" + what if got == want else "bad\t%s\tgot %r" % (what, got))
for what, cmd, want in INNER:
    try: got = [s for a, fed in shellwords.read_commands(cmd) for s in shellwords.inner_scripts(a, fed)]
    except AttributeError as e: got = e
    print("ok\t" + what if got == want else "bad\t%s\tgot %r" % (what, got))

for what, cmd, want in TEXT:
    got = shell_text(cmd)
    print("ok\t" + what if got == want else "bad\t%s\tgot %r" % (what, got))
for what, cmd, want in CMDS:
    got = simple_commands(cmd)
    print("ok\t" + what if got == want else "bad\t%s\tgot %r" % (what, got))
try:
    simple_commands("echo \"unclosed")
    print("bad\tquotes that never close raise ValueError\tnothing raised")
except ValueError:
    print("ok\tquotes that never close raise ValueError")
PY

copies=0
for lib in "$REPO_ROOT"/plugins/*/lib; do
  [ -f "$lib/shellwords.py" ] || continue
  copies=$((copies + 1))
  plugin=${lib%/lib}; plugin=${plugin##*/}
  echo "== $plugin/lib/shellwords.py =="
  ran=0
  while IFS=$'\t' read -r verdict what detail; do
    ran=$((ran + 1))
    if [ "$verdict" = ok ]; then ok "$what"; else bad "$verdict $what" "${detail:-}"; fi
  done < <(python3 "$TMP/cases.py" "$lib" 2>&1)
  if [ "$ran" -ge 210 ]; then ok "canary: all $ran cases ran"
  else bad "canary: all cases ran" "only $ran — the cases were cut or the reader did not load"; fi
done
if [ "$copies" = 3 ]; then ok "canary: all three copies were read (vdm, vdm-git, vdm-comms)"
else bad "canary: all three copies were read" "found $copies"; fi

echo ""
echo "== git-guard's case table, the reader's heaviest user =="
CASES_OUT=$(python3 "$REPO_ROOT/scripts/test-git-guard-hook.py" 2>&1); RC=$?
if [ "$RC" = 0 ]; then ok "every case holds ($(printf '%s\n' "$CASES_OUT" | tail -1))"
else bad "every case holds" "$(printf '%s\n' "$CASES_OUT" | grep -A1 '✗' | head -20)"; fi

echo ""
echo "== kill-guard's suite, the reader's newest user =="
KG_OUT=$(bash "$REPO_ROOT/tests/kill-guard.test.sh" 2>&1); RC=$?
if [ "$RC" = 0 ]; then ok "kill-guard holds ($(printf '%s\n' "$KG_OUT" | tail -1))"
else bad "kill-guard holds" "$(printf '%s\n' "$KG_OUT" | grep '✗' | head -20)"; fi

printf '\nshellwords: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
