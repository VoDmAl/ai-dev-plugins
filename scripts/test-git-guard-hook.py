#!/usr/bin/env python3
"""The case table for the command matcher in git-guard-hook.py.

Dev-only — not shipped to user plugin installs (scripts/ is repo-root, hooks
load only plugins/X/scripts/). Run by tests/git-guard-hook.test.sh and
tests/shellwords.test.sh, so a change to the guard or to the reader it shares
runs every case. Until 2026-09-26 it was run by hand only, and no gate called
it. Run on its own:

    python3 scripts/test-git-guard-hook.py

Covers the false-positive class that motivated the v2.3.0 hook rewrite (substring
match against `git\\s+commit` triggered on quoted strings, comments, heredoc
bodies — see PROJECT_CHANGELOG 2026-05-07).
"""
import importlib.util
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
HOOK = os.path.join(HERE, "..", "plugins", "vdm-git", "scripts", "git-guard-hook.py")

spec = importlib.util.spec_from_file_location("ggh", HOOK)
ggh = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ggh)


CASES = [
    # (should_block, description, command)

    # --- SUBCOMMAND PREFIXES (must NOT block) ---
    # `\b` sits between a word char and a non-word one, and `-` is non-word, so
    # `git\s+commit\b` matched `git commit-tree`. The matcher was reading a
    # string prefix where it meant to read a subcommand: it blocked plumbing that
    # moves no ref, while `git update-ref` — which does — was never listed.
    # Found 2026-08-25 when `git commit-tree` was blocked while building a test
    # fixture in a throwaway repo.
    (False, "commit-tree is plumbing",   'git commit-tree $tree -m x'),
    (False, "commit-graph is a cache",   'git commit-graph write'),
    (False, "commit-tree after &&",      'cd /r && git commit-tree $t'),
    (False, "push prefix is not push",   'git push-hook-thing'),
    # …and the real thing must still block, or the fix has simply disarmed it.
    (True,  "commit still blocks",       'git commit -m x'),
    (True,  "commit -- pathspec blocks", "git commit -F /tmp/m.txt -- 'a' 'b'"),

    # --- TRUE POSITIVES (must block) ---
    (True,  "direct commit",          'git commit -m foo'),
    (True,  "commit with -F",         "git commit -F /tmp/msg.txt"),
    (True,  "chained &&",             "cd /repo && git commit -m foo"),
    (True,  "chained ;",              "cd /repo; git commit"),
    (True,  "subshell $()",           'echo $(git commit -m foo)'),
    (True,  "backtick subshell",      'X=`git commit`'),
    (True,  "if-block",               'if git commit; then echo done; fi'),
    (True,  "tab whitespace",         "git\tcommit"),
    (True,  "leading whitespace",     "   git commit -m foo"),
    (True,  "newline-separated",      "echo hi\ngit commit"),
    (True,  "push direct",            "git push origin master"),
    (True,  "push chained",           "git status && git push"),
    (True,  "after pipe",             'echo foo | git commit'),
    (True,  "after ||",               'false || git commit'),

    # --- FALSE POSITIVES (must NOT block) ---
    (False, "grep arg dq",            'grep "git commit" file'),
    (False, "grep arg sq",            "grep 'git commit' file"),
    (False, "echo dq",                'echo "git commit"'),
    (False, "echo sq",                "echo 'git commit'"),
    (False, "comment after space",    'ls # git commit'),
    (False, "comment line",           '# git commit triggers here'),
    (False, "heredoc body",           'cat <<EOF\ngit commit -m foo\nEOF'),
    (False, "heredoc-quoted marker",  "cat <<'EOF'\ngit commit\nEOF"),
    (False, "indented heredoc",       'cat <<-EOF\n\tgit commit\n\tEOF'),
    (False, "var assignment quoted",  'X="git commit"'),
    (False, "json payload",           '{"command":"git commit -m foo"}'),
    (False, "gitk (longer name)",     'gitk commit'),
    (False, "ls",                     'ls -la'),
    (False, "git status (allowed)",   'git status'),
    (False, "git diff (allowed)",     'git diff --cached'),
    (False, "literal in path arg",    'cat /var/log/git-commit.log'),
    (False, "in URL string",          'curl https://example.com/git/commit'),

    # --- READ AS THE SHELL READS IT (Sidetrack #18, crystal-wake) ---
    # The matcher cut "inert" text with regexes that did not follow the quoting.
    # A `<<` that no line closes was taken for a heredoc to the end of the
    # command, a `#` inside quotes for a comment, and an apostrophe inside "…"
    # paired with the next '…'. Each threw away the commit that came after it.
    (True,  "after a here-string",          'cat <<<"msg" > /tmp/m && git commit -F /tmp/m'),
    (True,  "after an arithmetic shift",    'echo $((1<<2)); git commit -m x'),
    (True,  "after << inside quotes",       'echo "a <<b" && git commit -m x'),
    (True,  "after # inside quotes",        'echo "step #1" && git commit -m x'),
    (True,  "after an apostrophe in \"…\"",  'echo "it\'s" && git commit -m \'x\''),
    (True,  "through a line continuation",  'git \\\ncommit -m x'),
    (True,  "a heredoc no line closes is read, not cut", 'cat <<EOF\ngit commit -m x'),
    (True,  "after a closed heredoc",       "cat <<'EOF'\nbody\nEOF\ngit commit -m x"),
    (True,  "a # inside a word is no comment", 'curl http://x/#frag && git commit -m x'),
    (True,  "quotes that never close",      'git commit -m "unclosed'),
    # git's own options stand between `git` and the subcommand, and the program
    # is git however the shell is asked for it.
    (True,  "git -C <dir> commit",          'git -C /repo commit -m x'),
    (True,  "git -c k=v commit",            'git -c user.name=x commit -m x'),
    (True,  "git --no-pager commit",        'git --no-pager commit -m x'),
    (True,  "git --git-dir=… commit",       'git --git-dir=/r/.git commit -m x'),
    (True,  "git -C <dir> push",            'git -C /repo push'),
    (True,  "\\git",                         '\\git commit -m x'),
    (True,  "'git' in quotes",              "'git' commit -m x"),
    (True,  "\"commit\" in quotes",          'git "commit" -m x'),
    (True,  "/usr/bin/git",                 '/usr/bin/git commit -m x'),
    # Command text the shell runs from inside a command.
    (True,  "bash -c '…'",                  "bash -c 'git commit -m x'"),
    (True,  "sh -c \"…\"",                   'sh -c "git commit"'),
    (True,  "bash -lc with cd",             "bash -lc 'cd /r && git commit -m x'"),
    (True,  "bash -o pipefail -c",          "bash -o pipefail -c 'git commit -m x'"),
    (True,  "eval",                         'eval "git commit -m x"'),
    (True,  "$( ) inside \"…\"",             'echo "$(git commit -m x)"'),
    (True,  "backticks inside \"…\"",        'echo "`git commit`"'),
    # …and the same reading lets through what it always let through.
    (False, "git -C <dir> status",          'git -C /repo status'),
    (False, "git -c k=v log",               'git -c color.ui=never log'),
    (False, "--no-pager log --grep commit", 'git --no-pager log --grep commit'),
    (False, "commit inside a --grep value", 'git log --grep="fix commit"'),
    (False, "bash -c with status",          "bash -c 'git status'"),
    (False, "$( ) with status",             'echo "$(git status)"'),
    (False, "quotes that never close, no git", 'echo "unclosed'),

    # --- GIT-GUARD'S SHORT CALL, on this machine: it is a commit ---
    (True,  "short call",                    "sh /u/.local/state/vdm-git/sh/1700000000-1.sh"),
    (True,  "short call, piped, then a log", "sh ~/.local/state/vdm-git/sh/1700000000-1.sh 2>&1 | tail -4; git log -1"),
    (True,  "short call run by its path",    "cd /x && ~/.local/state/vdm-git/sh/1700000000-1.sh"),
    (True,  "short call inside bash -c",     "bash -c 'sh ~/.local/state/vdm-git/sh/1700000000-1.sh'"),
    # Found by the security review of the push of 2.36.0, 2026-12-24.
    (True,  "short call sourced with a dot", ". ~/.local/state/vdm-git/sh/1700000000-1.sh"),
    (True,  "short call sourced",            "source ~/.local/state/vdm-git/sh/1700000000-1.sh"),
    (True,  "short call on stdin",           "sh < ~/.local/state/vdm-git/sh/1700000000-1.sh"),
    (True,  "short call on stdin, quoted, -s", 'bash -s <"/u/.local/state/vdm-git/sh/1700000000-1.sh"'),
    (True,  "short call from its directory", "cd ~/.local/state/vdm-git/sh && sh ./1700000000-1.sh"),
    (True,  "short call, unreadable",        "echo $'it\\'s'; sh ~/.local/state/vdm-git/sh/1700000000-1.sh"),
    (True,  "short call by its path, unreadable", "echo $'it\\'s' && ~/.local/state/vdm-git/sh/1700000000-1.sh"),
    (False, "reading a short call, unreadable", "echo $'it\\'s'; cat ~/.local/state/vdm-git/sh/1700000000-1.sh"),
    (False, "a short call in a letter's escaped backquotes, unreadable",
        'reply --done "ready: \\`sh /u/.local/state/vdm-git/sh/1700000000-1.sh\\`. Done'),
    (False, "…and in one that can be read",
        'reply --done "ready: \\`sh /u/.local/state/vdm-git/sh/1700000000-1.sh\\`. Done"'),
    (True,  "short call in live backquotes in quotes",
        'reply --done "ready: `sh /u/.local/state/vdm-git/sh/1700000000-1.sh`. Done"'),
    (True,  "short call in live backquotes, unreadable", "echo `sh ~/.local/state/vdm-git/sh/1700000000-1.sh` 'x"),
    (False, "a short call read on stdin",    "head -3 < ~/.local/state/vdm-git/sh/1700000000-1.sh"),
    (False, "listing its directory",         "cd ~/.local/state/vdm-git/sh && sh /x/list.sh"),
    (True,  "short call named with its machine", "sh ~/.local/state/vdm-git/sh/1700000000-1.run-on-one.sh"),
    (True,  "…from its directory",           "cd ~/.local/state/vdm-git/sh && sh ./1700000000-1.run-on-imac-one.sh"),
    (False, "reading a short call",          "cat ~/.local/state/vdm-git/sh/1700000000-1.sh | head -30"),
    (False, "a short call as text",          "echo 'sh ~/.local/state/vdm-git/sh/1700000000-1.sh'"),
    (False, "a short call in a letter",      "cat > r.md <<'E'\nsh ~/.local/state/vdm-git/sh/1700000000-1.sh\nE"),
    (False, "another script named so",       "sh /x/sh/1700000000-1.sh"),

    # --- A DOT IS PART OF THE WORD, in a command that cannot be read ---
    # Only a mention is left to go on there. A site's repository lay under a
    # directory named like `git.example.org`, the command wrote a script with
    # `rules.push(...)`, and that was a blocked push (2026-11-11).
    (False, "dotted directory and .push(",   "cd /x/git.example.org/p && node -e 'rules.push(1)"),
    (False, "dotted directory and .commit(", "cd /x/git.example.org/p && node -e 'tx.commit(1)"),
    (False, "the word git and .push(",       "echo git; node -e 'rules.push(1)"),
    (False, "dotted directory and the word push", "cd /x/git.example.org/p && echo 'push it"),
    (False, "a config key, push.default",    "git config push.default 'simple"),
    (True,  "real push after a dotted directory",   "cd /x/git.example.org/p && git push origin 'x"),
    (True,  "real commit after a dotted directory", "cd /x/git.example.org/p && git commit -m 'x"),
    (True,  "git by its path, unreadable",   "/usr/bin/git push 'x"),
    (True,  "git -C . push, unreadable",     "git -C . push 'x"),
    (True,  "push ended by a semicolon, unreadable", "git push; echo 'x"),
    # A newline ends a command (Sidetrack #19): `git` and `commit` on two lines
    # are two commands, and neither of them commits.
    (True,  "commit on the line after cd",  'cd /repo\ngit commit -m x'),
    (False, "git and commit on two lines",  'git\ncommit'),
    # A script a shell reads from its input is run, unlike a body `cat` reads.
    (True,  "env -S",                       "env -S 'git commit -m x'"),
    (True,  "$( ) inside env -S \"…\"",      'env -S "echo $(git push)"'),
    (True,  "a torn $( in env -S does not loop", "env -S '-i$( -S'; git push"),
    (False, "env -S with status",           "env -S 'git status'"),
    (True,  "bash <<EOF",                   'bash <<EOF\ncd /r\ngit commit -m x\nEOF'),
    (True,  "bash -s <<'EOF'",              "bash -s -- a <<'EOF'\ngit push\nEOF"),
    (True,  "bash <<< here-string",         "bash <<< 'git commit -m x'"),
    (False, "a script file, the body is its data", 'bash x.sh <<EOF\ngit commit\nEOF'),
    (False, "bash -c, the body is its data", "bash -c 'cat > f' <<EOF\ngit commit\nEOF"),
]


# The remote command of `ssh` (Sidetrack #2, docs/tasks/bash-kill-guard/workitem.md):
# until vdm-git 2.35.0 `ssh <host> 'git commit …'` went past the guard. The third
# column is where the guard must say it runs: the grant and the usual advice hold
# for this machine only. None — nothing to stop.
H = "ssh box.example.com"
SSH_CASES = [
    # (where, description, command)
    (H, "quoted",                      "ssh box.example.com 'cd /x && git commit -m y'"),
    (H, "double-quoted",               'ssh box.example.com "cd /x && git push"'),
    (H, "bare words",                  'ssh box.example.com git push origin master'),
    (H, "git -C in bare words",        'ssh box.example.com git -C /x push'),
    # A quoted separator is a separator to the reader too, so this one is stopped
    # as a push from here.
    ("", "a quoted && among the words", "ssh box.example.com cd /x '&&' git push"),
    (H, "-o with a value",             "ssh -o BatchMode=yes box.example.com 'git push'"),
    (H, "-oValue glued",               "ssh -oBatchMode=yes box.example.com 'git push'"),
    (H, "-p with a value",             "ssh -p 2222 box.example.com 'git push'"),
    (H, "-i with a value",             "ssh -i ~/.ssh/k box.example.com 'git push'"),
    (H, "a cluster whose last letter takes a value", "ssh -tp 2222 box.example.com 'git push'"),
    (H, "options after the host",      "ssh box.example.com -p 2222 -t git push"),
    (H, "-- after the host",           "ssh box.example.com -- git push"),
    (H, "bare words behind an unknown wrapper", "ssh box.example.com docker exec c git push"),
    (H, "in a quoted assignment there", "ssh box.example.com bash <<'EOF'\nout=\"$(git push)\"\nEOF"),
    (H, "sudo --user there",           "ssh box.example.com 'sudo --user bob git push'"),
    (H, "sudo --user=… there",         "ssh box.example.com 'sudo --user=bob --login git push'"),
    (H, "timeout --kill-after there",  "ssh box.example.com 'timeout --kill-after 5 60 git push'"),
    (H, "sudo --user on this side",    "sudo --user bob ssh box.example.com 'git push'"),
    (H, "env -S there",                "ssh box.example.com \"env -S 'git push'\""),
    (H, "env - there",                 "ssh box.example.com 'env - git push'"),
    (H, "env --split-string=… there",  "ssh box.example.com \"env --split-string='git push' origin\""),
    (H, "options inside env -S",       "ssh box.example.com \"env -S '-i git push'\""),
    (H, "options after env -",         "ssh box.example.com 'env - -u X git push'"),
    (H, "env - -S",                    "ssh box.example.com \"env - -S 'git push'\""),
    (H, "a shell behind env -S, fed a script", "ssh box.example.com \"env -S 'bash -s'\" <<EOF\ngit push\nEOF"),
    (H, "a user named env",            "ssh -l env -S ctl box.example.com 'git push'"),
    (H, "env -S on this side",         "env -S 'ssh box.example.com' 'git push'"),
    (H, "bash -lc inside",             "ssh box.example.com \"bash -lc 'cd /x && git commit -m y'\""),
    (H, "bash -lc in bare words",      "ssh box.example.com bash -lc 'cd /x && git push'"),
    (H, "sudo on this side",           "sudo ssh box.example.com 'git push'"),
    (H, "sudo on that side",           "ssh box.example.com 'sudo -u bob git push'"),
    (H, "sudo with a glued cluster",   "ssh box.example.com 'sudo -iu bob git push'"),
    (H, "timeout before ssh",          "timeout 20 ssh box.example.com 'git push'"),
    (H, "/usr/bin/ssh",                "/usr/bin/ssh box.example.com 'git push'"),
    (H, "after a local command",       "git status && ssh box.example.com 'git push'"),
    (H, "piped into tail",             "ssh box.example.com 'cd /x && git push' 2>&1 | tail -3"),
    (H, "in a substitution",           'out="$(ssh box.example.com \'git push\')"'),
    ("ssh $h", "in a loop over hosts", 'for h in a b; do ssh $h "cd /x && git push"; done'),
    ("ssh b.example.com", "a host behind a host", "ssh box.example.com \"ssh b.example.com 'git push'\""),
    (H, "a script on stdin",           "ssh box.example.com bash <<'EOF'\ncd /x\ngit commit -m y\nEOF"),
    (H, "bash -s on stdin",            "ssh box.example.com 'bash -s' <<EOF\ngit push\nEOF"),
    (H, "no command: the login shell reads stdin", "ssh box.example.com <<EOF\ngit push\nEOF"),
    (H, "a here-string",               "ssh box.example.com bash <<< 'git push'"),
    (H, "a heredoc inside the remote command", "ssh box.example.com 'bash <<EOF\ngit push\nEOF'"),
    (H, "git-guard's short call",      "ssh box.example.com 'sh ~/.local/state/vdm-git/sh/1700000000-1.sh'"),
    (H, "the field case: short call, then push",
        "ssh box.example.com 'sh /u/.local/state/vdm-git/sh/1700000000-1.sh && cd /x && git push'"),
    ("", "a local push beside a remote read", "git push && ssh box.example.com 'git status'"),

    (None, "status",                   "ssh box.example.com 'cd /x && git status --short'"),
    (None, "log",                      "ssh box.example.com git -C /x log --oneline -3"),
    (None, "ls-remote",                "ssh box.example.com 'git -C /x ls-remote origin'"),
    (None, "log --grep commit",        "ssh box.example.com 'git log --grep commit'"),
    (None, "pull",                     "ssh box.example.com 'cd /x && git pull --ff-only'"),
    (None, "grep for the words, quoted", "ssh box.example.com 'grep -rn \"git commit\" /x'"),
    (None, "grep for the words, quotes lost on the way", 'ssh box.example.com grep -rn "git commit" /x'),
    (None, "a pattern that starts with git", "ssh box.example.com 'grep -n git push.log'"),
    (None, "a heredoc cat reads",      "ssh box.example.com 'cat > /x/f' <<EOF\ngit commit\nEOF"),
    (None, "a heredoc python reads",   "ssh box.example.com python3 - <<EOF\n# git push\nprint(1)\nEOF"),
    (None, "ssh as an argument",       'grep -rn ssh docs "git commit"'),
    (None, "ssh as a value",           "rsync -e ssh a 'git push'"),
    (None, "ssh with no command",      'ssh -N -L 1:b:2 box.example.com'),
    (None, "reading a short call",     "ssh box.example.com 'cat ~/.local/state/vdm-git/sh/1700000000-1.sh'"),
    # Found by running the reading over a month of transcripts before release.
    (None, "…as the last word of a bash -c text",
        "ssh box.example.com \"zsh -lc 'git status; sed -n 2p ~/.local/state/vdm-git/sh/1700000000-1.sh'\""),
]

# Backquotes and $( ) inside single quotes are text (vdm-git 2.40.0). The four
# rows of the letter that asked for it (2026-12-24), then the doors beside them.
W = "git push"
QUOTE_CASES = [
    (False, "the letter: backquotes in single quotes", f"printf '… `{W}` …' >> f.md"),
    (False, "the letter: the words alone",             f"printf '… {W} …' >> f.md"),
    (False, "the letter: echo to a file",              f"echo 'run {W} later' > f.md"),
    (True,  "the letter: backquotes in double quotes", f'echo "run `{W}` later" > f.md'),
    (False, "$( ) in single quotes",                   f"printf '$({W})' >> f.md"),
    (False, "a search for the words in code style",    "grep -n 'Do not run `git commit`' file"),
    (False, "a letter's body, then the send",
        f"printf '**Ball:** `{W}`\\n' >> \"$F\" && intercom.sh reply x --body \"$F\""),
    (True,  "single quotes inside double ones",        f"echo \"'`{W}`'\""),
    (True,  "inside ${ / }",                           f"echo ${{v/x/'`{W}`'}}"),
    (True,  "after $'…' with an escaped quote",        f"echo $'\\'' `{W}` \\'"),
    (True,  "sh -c",                                   f"sh -c 'echo `{W}`'"),
    (True,  "bash -c",                                 f"bash -c 'echo $({W})'"),
    (True,  "eval",                                    f"eval 'echo `{W}`'"),
    (True,  "ssh",                                     f"ssh box.example.com 'echo `{W}`'"),
    (True,  "piped into a shell",                      f"echo 'echo `{W}`' | bash"),
    (True,  "a variable eval reads",                   f"v='`{W}`'; eval \"$v\""),
    (True,  "a bare heredoc fed to a shell",           f"bash <<E\necho '`{W}`'\nE"),
    (True,  "a bare heredoc a reader is fed",         f"cat > f <<E\n`{W}`\nE"),
    (False, "…a quoted one",                          f"cat > f <<'E'\n`{W}`\nE"),
    (True,  "in the target of a redirection",          f'echo x > "$({W})"'),
    # The security review of 2.40.0: a list of what runs its text had gaps.
    (True,  "expanded again by ${v@P}",               f"v='`{W}`'; echo ${{v@P}}"),
    (True,  "git submodule foreach",                  f"git submodule foreach '`{W}`'"),
    (True,  "python -c, the code glued to it",        f"python3 -c'`{W}`'"),
    (True,  "a shell named by a pattern",             f"/bin/ba?h -c '`{W}`'"),
    (True,  "a script written, then run",             f"echo '`{W}`' > intercom.sh; bash intercom.sh"),
    (True,  "written into a shell",                   f"echo '`{W}`' > >(sh)"),
    (True,  "a program the guard does not know",      f"frobnicate '`{W}`'"),
    (True,  "a real one beside the text",              f"printf '`{W}`' >> f.md && {W}"),
]
CASES += QUOTE_CASES


# A push under the project's grant (git-guard.assistant naming `push`) goes
# through only when it is plain — push_refusal() returns None. Pure: no git, no
# grant read; docs/tasks/git-commit-privilege, DL #2.
PUSH_CASES = [
    # (allowed, description, command)
    (True,  "plain push",                    'git push'),
    (True,  "remote and branch",             'git push origin master'),
    (True,  "set upstream",                  'git push -u origin feature-x'),
    (True,  "tags",                          'git push --tags'),
    (True,  "a refspec that only renames",   'git push origin HEAD:refs/heads/main'),
    (False, "stderr joined to stdout",       'git push origin master 2>&1'),
    (False, "a redirect onto the config",    'git push > .git/config'),
    # Alone in the call: what runs beside the push runs after the hook read the
    # repository (automated security review of 9a7b5c1, 2026-11-20).
    (False, "after a status, in sequence",   'git status --short && git push'),
    (False, "config changed in the same call", 'git config remote.origin.mirror true && git push'),
    (False, "GIT_DIR exported first",        'export GIT_DIR=/other/.git; git push'),
    (False, "piped into tail",               'git push 2>&1 | tail -3'),
    (False, ".git/config written first",     "printf x >> .git/config && git push"),
    (False, "--force",                       'git push --force'),
    (False, "-f",                            'git push -f origin master'),
    (False, "-f inside a cluster",           'git push -uf origin master'),
    (False, "--force-with-lease",            'git push --force-with-lease'),
    (False, "--force-with-lease=ref",        'git push --force-with-lease=main:abc origin main'),
    (False, "+refspec forces",               'git push origin +main'),
    (False, "--delete",                      'git push origin --delete old'),
    (False, ":branch deletes",               'git push origin :old'),
    (False, "--mirror",                      'git push --mirror'),
    (False, "--prune",                       'git push --prune origin'),
    (False, "--no-verify",                   'git push --no-verify'),
    (False, "cd elsewhere first",            'cd /other/repo && git push'),
    (False, "git -C elsewhere",              'git -C /other/repo push'),
    (False, "git -c before push",            'git -c core.hooksPath=/dev/null push'),
    (False, "env assignment in front",       'GIT_DIR=/other/.git git push'),
    (False, "inside bash -c",                "bash -c 'git push'"),
    (False, "inside a substitution",         'echo "$(git push)"'),
    (False, "a second push forces",          'git push && git push --force'),
    (False, "unclosed quote",                'git push "origin'),
    # git takes any unambiguous prefix of a long option: a deny-list let these
    # through (automated security review, 2026-11-20), the allow-list does not.
    (False, "--forc, a prefix of --force",   'git push --forc origin master'),
    (False, "--no-ver, a prefix of --no-verify", 'git push --no-ver'),
    (False, "--receive-pack runs a program", 'git push --receive-pack=x origin'),
    (False, "-o push option",                'git push -o ci.skip origin master'),
    (False, "a URL, not a remote name",      'git push https://example.com/r.git master'),
    (False, "a path, not a remote name",     'git push ../other master'),
    (False, "a pattern refspec",             "git push origin 'refs/heads/*:refs/heads/*'"),
    (True,  "-uq cluster",                   'git push -uq origin feature-x'),
    (True,  "--dry-run",                     'git push --dry-run origin master'),
    (True,  "tags after the branch",         'git push origin master --follow-tags'),
]


# What takes the whole working tree while another session of the project lives in it
# (docs/tasks/git-guard-shared-tree-discards, DL #2, #3). Run through the shell entry
# with a session directory of the test's own; {r} is the tree the call is made from,
# {w} a worktree of it, {n} a repository nested in it, {o} another repository, {t} the
# directory they lie in, no repository itself.
TREE_CASES = [
    # (refused while a neighbour lives in {r}, description, command)
    (True,  "stash",                          "git stash"),
    (True,  "stash -q",                       "git stash -q"),
    (True,  "stash push -m",                  "git stash push -m x"),
    (True,  "stash -u",                       "git stash -u"),
    (True,  "stash save",                     "git stash save x"),
    (True,  "stash drop",                     "git stash drop"),
    (True,  "stash clear",                    "git stash clear"),
    (True,  "the field case",                 "git stash -q 2>/dev/null; echo 'no stash'"),
    (True,  "stash, then pop in one call",    "git stash && make test; git stash pop"),
    (False, "stash list",                     "git stash list"),
    (False, "stash show",                     "git stash show -p"),
    (False, "stash pop",                      "git stash pop"),
    (False, "stash apply",                    "git stash apply stash@{{0}}"),
    (False, "stash --help",                   "git stash --help"),
    (True,  "reset --hard",                   "git reset --hard"),
    (True,  "reset --hard <ref>",             "git reset --hard HEAD~1"),
    (True,  "reset <ref> --hard",             "git reset HEAD~1 --hard"),
    (True,  "reset --har, git takes a prefix", "git reset --har"),
    (False, "reset",                          "git reset"),
    (False, "reset --soft",                   "git reset --soft HEAD~1"),
    (True,  "checkout -- .",                  "git checkout -- ."),
    (True,  "checkout .",                     "git checkout ."),
    (True,  "checkout HEAD -- .",             "git checkout HEAD -- ."),
    (True,  "checkout -- :/",                 "git checkout -- :/"),
    (True,  "checkout -- '*'",                "git checkout -- '*'"),
    (True,  "checkout -- the tree's own path", "git checkout -- {r}"),
    (True,  "checkout -- everything but one", "git checkout -- ':!a'"),
    (True,  "checkout -- .. from a subdirectory", "cd sub && git checkout -- .."),
    (False, "checkout of a branch",           "git checkout main"),
    (False, "checkout -b",                    "git checkout -b x"),
    (False, "checkout by name",               "git checkout -- a sub/b"),
    (False, "checkout . inside a subdirectory", "cd sub && git checkout -- ."),
    (True,  "restore .",                      "git restore ."),
    (True,  "restore :/",                     "git restore :/"),
    (True,  "restore --staged --worktree .",  "git restore --staged --worktree ."),
    (True,  "restore -SW .",                  "git restore -SW ."),
    (True,  "restore --source",               "git restore --source HEAD~1 ."),
    (False, "restore --staged . touches the index only", "git restore --staged ."),
    (False, "restore -S .",                   "git restore -S ."),
    (False, "restore by name",                "git restore a"),
    # Not decided by the owner: they stay as they were (Sidetrack #2).
    (False, "clean -fd",                      "git clean -fd"),
    (False, "checkout -f",                    "git checkout -f"),
    (False, "switch --discard-changes",       "git switch --discard-changes main"),
    (False, "reset --merge",                  "git reset --merge"),
    # Which tree: the one the command acts on.
    (True,  "from a subdirectory",            "cd sub && git stash"),
    (True,  "-C the tree, from elsewhere",    "cd {o} && git -C {r} stash"),
    (True,  "--work-tree",                    "cd {o} && git --git-dir={r}/.git --work-tree {r} reset --hard"),
    (True,  "cd back into it",                "cd {o}; ls; cd {r}; git stash"),
    (True,  "a cd in a subshell ends with it", "(cd {o} && ls); git stash"),
    (True,  "a cd in $( ) ends with it",      "x=$(cd {o} && pwd); git stash"),
    (True,  "a cd in backquotes ends with it", "x=`cd {o} && pwd`; git stash"),
    (True,  "bash -c",                        "bash -c 'git stash'"),
    (True,  "bash -c with a cd",              "cd {o} && bash -c 'cd {r} && git stash'"),
    (True,  "a heredoc fed to a shell",       "bash <<'E'\ncd {r}\ngit stash\nE"),
    (True,  "in $( )",                        "echo \"$(git stash)\""),
    (True,  "sudo, if",                       "if sudo git stash; then ls; fi"),
    (True,  "a directory in a variable of the call", "D={r}; cd {o}; git -C \"$D\" stash"),
    (True,  "a directory that cannot be read counts as the session's", "cd \"$SOMEWHERE\" && git stash"),
    (True,  "a directory in it that is not there", "cd {r}/nowhere; git stash"),
    (False, "a clone the call itself makes",  "git clone -q {o} {t}/new && cd {t}/new && git reset --hard HEAD~1"),
    (False, "…in a subshell, by a relative path", "cd {t}; cp -R other copy; (cd copy && git checkout -- .)"),
    # From the security review of the push of 2.45.0, and a rereading after it.
    (True,  "an assignment before a command is that command's alone", "D={r}; D={o} true; git -C \"$D\" stash"),
    (True,  "GIT_WORK_TREE before another command", "GIT_WORK_TREE={o} true; git reset --hard"),
    (True,  "GIT_WORK_TREE before this one",  "cd {o}; GIT_WORK_TREE={r} git reset --hard"),
    (True,  "GIT_WORK_TREE set, not exported: git does not see it", "GIT_WORK_TREE={o}; git reset --hard"),
    (True,  "GIT_WORK_TREE exported",         "cd {o}; export GIT_WORK_TREE={r}; git reset --hard"),
    (True,  "…set first, exported after",     "cd {o}; GIT_WORK_TREE={r}; export GIT_WORK_TREE; git reset --hard"),
    (True,  "GIT_WORK_TREE before a shell",   "cd {o}; GIT_WORK_TREE={r} bash -c 'git reset --hard'"),
    (True,  "a variable before a shell",      "P=. bash -c 'git checkout -- \"$P\"'"),
    (False, "…a tree elsewhere in one",       "D={o} bash -c 'cd \"$D\" && git stash'"),
    (True,  "the whole tree in a variable",   "P=.; git checkout -- \"$P\""),
    (False, "a path nobody can tell is a path by name", "git checkout -- \"$SOMEWHERE\""),
    (True,  "--help as a message",            "git stash push -m --help"),
    (True,  "restore -s glued to a name with an S", "git restore -sSTABLE ."),
    (False, "restore -S beside -s",           "git restore -S -sHEAD ."),
    (False, "-C another repository",          "git -C {o} stash"),
    (False, "cd to another repository",       "cd {o} && git stash"),
    (False, "cd to it in a subshell",         "(cd {o} && git stash)"),
    (False, "another repository in a variable", "D={o}; cd \"$D\" && git reset --hard"),
    (False, "-C a worktree",                  "git -C {w} reset --hard"),
    (False, "cd to a worktree",               "cd {w} && git checkout -- ."),
    (False, "a repository nested in the tree", "cd {n} && git stash"),
    (False, "over ssh",                       "ssh box.example.com 'cd /x && git stash'"),
    # Text is no command.
    (False, "grep for the words",             "grep -rn 'git stash' ."),
    (False, "the words in a letter",          "printf 'run `git stash` later' >> f.md"),
    (False, "a heredoc cat reads",            "cat > f <<'E'\ngit reset --hard\nE"),
    (False, "a quote that never closes",      "echo 'git stash"),
]


class Sessions:
    """A session directory and the trees its sessions stand in."""

    def __init__(self):
        # /tmp: a socket's path has to fit in 104 bytes on macOS.
        self.top = os.path.realpath(tempfile.mkdtemp(prefix="ggt", dir="/tmp"))
        self.at = {k: os.path.join(self.top, d) for k, d in
                   (("r", "tree"), ("w", "wt"), ("n", "tree/nested"), ("o", "other"))}
        for d in self.at.values():
            os.makedirs(d)
        for k in "rno":
            os.mkdir(os.path.join(self.at[k], ".git"))
        with open(os.path.join(self.at["w"], ".git"), "w") as f:
            f.write("gitdir: %s/.git/worktrees/wt\n" % self.at["r"])
        os.mkdir(os.path.join(self.at["r"], "sub"))
        self.at["t"] = self.top
        self.dir = os.path.join(self.top, "cfg", "sessions")
        os.makedirs(self.dir)
        self.sock = os.path.join(self.top, "s")
        self.server = socket.socket(socket.AF_UNIX)
        self.server.bind(self.sock)
        gone = subprocess.Popen(["true"])
        gone.wait()
        self.dead = gone.pid
        self.put("me", self.at["r"], "own")

    def put(self, sid, cwd, name="Correcting the invoices", pid=None, sock=None, file=None):
        with open(os.path.join(self.dir, file or sid + ".json"), "w") as f:
            json.dump({"pid": pid or os.getpid(), "sessionId": sid, "cwd": cwd, "name": name,
                       "messagingSocketPath": sock or self.sock}, f)

    def alone(self):
        for f in os.listdir(self.dir):
            if f != "me.json":
                os.unlink(os.path.join(self.dir, f))

    def run(self, command, cwd=None, path=None, **payload):
        env = {k: v for k, v in os.environ.items()
               if not k.startswith("GIT_") and k not in ("CLAUDE_CODE_SESSION_ID", "SOMEWHERE")}
        env["CLAUDE_CONFIG_DIR"] = os.path.dirname(self.dir)
        if path:
            env["PATH"] = path
        body = {"tool_name": "Bash", "tool_input": {"command": command.format(**self.at)},
                "cwd": cwd or self.at["r"], "session_id": "me", **payload}
        r = subprocess.run(["bash", HOOK[:-3] + ".sh"], input=json.dumps(body), capture_output=True,
                           text=True, env=env, cwd=self.top)
        return r.returncode, r.stderr

    def close(self):
        self.server.close()
        shutil.rmtree(self.top)


def tree_checks():
    """(ok, description, what came) for every case and state of the neighbour."""
    s = Sessions()
    refused = "where another live session works"

    def check(expected, desc, command, want=(), **how):
        rc, err = s.run(command, **how)
        ok = (rc == 2 and refused in err) if expected else (rc == 0 and not err)
        ok = ok and all(w in err for w in want)
        return ok, desc, f"rc={rc} {err.strip()[:300]!r}"

    try:
        # Each case only reads the fixture, so a few go at once.
        pool = ThreadPoolExecutor(4)
        yield from pool.map(lambda c: check(False, "alone: " + c[1], c[2]), TREE_CASES)
        yield check(False, "alone, a subagent: the session is the same", "git stash", agent_id="a1")
        s.put("them", s.at["r"])
        yield from pool.map(lambda c: check(c[0], "with a neighbour: " + c[1], c[2]), TREE_CASES)
        yield check(True, "the refusal names the session, its tree and the ways out", "git stash",
                    want=("«Correcting the invoices»", s.at["r"], "git show HEAD:", "git worktree add"))
        yield check(True, "…and an unread directory is said to be one", "cd \"$SOMEWHERE\" && git stash",
                    want=("write the path",))
        yield check(True, "Monitor", "git stash", tool_name="Monitor")
        yield check(True, "the call is made from a subdirectory", "git stash", cwd=s.at["r"] + "/sub")
        yield check(False, "no session id: nobody can be told from this one", "git stash", session_id="")
        rc, err = s.run("git stash; git push")
        yield rc == 2 and "git push" in err and refused not in err, "a push beside it is refused as a push", err[:200]
        s.alone()
        s.put("them", s.at["r"] + "/sub")
        yield check(True, "a neighbour in a subdirectory", "git stash")
        if os.path.exists(s.at["r"].replace("tree", "TREE")):  # a filesystem that does not tell case apart
            yield check(True, "the tree spelled in another case", "git -C " + s.at["r"].replace("tree", "TREE") + " stash")
        s.alone()
        for desc, how in (("with a dead pid", {"pid": s.dead}), ("with no socket", {"sock": s.top + "/none"}),
                          ("in a worktree", {"cwd": s.at["w"]}), ("in a nested repository", {"cwd": s.at["n"]}),
                          ("in another repository", {"cwd": s.at["o"]}),
                          ("that is a sync conflict", {"file": "them.sync-conflict-1.json"})):
            s.put("them", how.pop("cwd", s.at["r"]), **how)
            yield check(False, "a neighbour " + desc, "git stash")
            s.alone()
        s.put("them", s.at["w"])
        yield check(True, "a neighbour in the worktree the command names", "git -C {w} reset --hard")
        yield check(True, "…and in the one it goes to", "cd {w} && git stash")
        s.alone()
        for body in ("", "{", "[]", "null", '{"pid": "x", "sessionId": 1, "cwd": 2}'):
            with open(os.path.join(s.dir, "them.json"), "w") as f:
                f.write(body)
            yield check(False, f"a session file that reads {body!r}", "git stash")
        rc, err = s.run("git commit -m x")
        yield rc == 2 and "git commit" in err, "…and a commit is refused all the same", err[:200]
        s.put("zthem", s.at["r"])
        yield check(True, "…and hides no neighbour beside it", "git stash")
        shutil.rmtree(s.dir)
        yield check(False, "no session files at all", "git stash")
    finally:
        s.close()


def main():
    fails = 0
    for expected, desc, cmd in CASES:
        got = ggh._command_invokes(cmd, "commit") or ggh._command_invokes(cmd, "push")
        ok = "✓" if got == expected else "✗"
        if got != expected:
            fails += 1
        print(f"  {ok} expect={'BLOCK' if expected else 'PASS '}  "
              f"got={'BLOCK' if got else 'PASS '}  {desc}")
        if got != expected:
            print(f"      cmd={cmd!r}")
    for allowed, desc, cmd in PUSH_CASES:
        why = ggh.push_refusal(cmd)
        got = why is None
        ok = "✓" if got == allowed else "✗"
        if got != allowed:
            fails += 1
        print(f"  {ok} expect={'GRANT' if allowed else 'BLOCK'}  "
              f"got={'GRANT' if got else 'BLOCK'}  push: {desc}")
        if got != allowed:
            print(f"      cmd={cmd!r}  why={why!r}")
    for expected, desc, cmd in SSH_CASES:
        try:
            wheres = ggh._invocations(cmd, "commit") | ggh._invocations(cmd, "push")
        except AttributeError:  # a guard older than 2.35.0: it can only say yes
            wheres = {""} if ggh._command_invokes(cmd, "commit") or ggh._command_invokes(cmd, "push") else set()
        ok = "✓" if wheres == (set() if expected is None else {expected}) else "✗"
        if ok == "✗":
            fails += 1
        print(f"  {ok} expect={expected!r}  got={sorted(wheres)!r}  ssh: {desc}")
        if ok == "✗":
            print(f"      cmd={cmd!r}")
    trees = 0
    for ok, desc, came in tree_checks():
        trees += 1
        fails += not ok
        print(f"  {'✓' if ok else '✗'} tree: {desc}")
        if not ok:
            print(f"      {came}")
    total = len(CASES) + len(PUSH_CASES) + len(SSH_CASES) + trees
    print()
    if fails:
        print(f"FAIL: {fails}/{total} cases")
        return 1
    print(f"OK: {total}/{total} cases")
    return 0


if __name__ == "__main__":
    sys.exit(main())
