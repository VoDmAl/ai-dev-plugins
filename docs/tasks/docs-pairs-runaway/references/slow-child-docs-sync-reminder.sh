#!/bin/bash
# Stand-in for the docs-sync reminder: a command substitution whose child runs
# long and has a child of its own, as docs-pairs.py has `git grep`.
pairs=$(PYTHONIOENCODING=utf-8 python3 -c 'import subprocess; subprocess.run(["sleep", "37"])' 2>/dev/null) || exit 0
echo "$pairs"
