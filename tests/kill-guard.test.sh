#!/bin/bash
# kill-guard.test.sh — RED TESTS for the Bash kill guard,
# plugins/vdm/scripts/kill-guard-hook.sh + kill-guard.py.
#
# The case (2026-12-17): `pkill -f "<script>" -n` on macOS took `-n` for a second
# pattern and sent SIGTERM to about 30 terminal tabs, Syncthing, supervisord and
# three live agents. The guard refuses, and this suite holds it to:
#
#   LATE       pkill/killall with a word starting with `-` after the first
#              pattern — refused, the reason and the reordered command named;
#   PATTERN    pkill -f, `kill $(pgrep -f …)`, `pgrep -f … | xargs kill` —
#              refused, with `pgrep -fl <same arguments>` and `kill <pid>`;
#   READS      pgrep is never refused, `kill -0` neither; text is not a command
#              (`echo "pkill -f x -n"`, a heredoc body, a comment, a commit
#              message); wrappers are read (sudo, timeout, bash -c, ssh, &&,
#              a newline);
#   COST       a command with no pkill/killall starts no process at all past
#              the hook's own shell — counted with PATH shims, not timed;
#              one with pkill starts python3 exactly once;
#   CLOSED     no python3, or a python3 that crashes: a kill-shaped command is
#              refused NOT CHECKED, an ordinary one passes;
#   WIRED      hooks.json runs the hook on every tool in the guard's SHELL_TOOLS,
#              with the ceiling every guard has.
#
# KILL_GUARD_PLUGIN points the suite at another copy of plugins/vdm — how a
# mutant was shown red before this file was trusted (workitem, DL #3).
#
# Run: bash tests/kill-guard.test.sh   (exit 0 = all pass)
#
# @see docs/tasks/bash-kill-guard/workitem.md

set -u

# No git in here, but the isolation suite requires the scrub of every harness
# (tests/gates-harness-isolation.test.sh).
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
PLUGIN="${KILL_GUARD_PLUGIN:-$REPO_ROOT/plugins/vdm}"
HOOK="$PLUGIN/scripts/kill-guard-hook.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ✓ %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  ✗ %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t killguard)
trap 'rm -rf "$TMP"' EXIT

[ -f "$HOOK" ] || { bad "the hook exists" "$HOOK"; printf '\nkill-guard: %s passed, %s failed\n' "$PASS" "$FAIL"; exit 1; }

# payload <command> [tool] — the JSON the harness sends.
payload() {
  python3 -c 'import json,sys; print(json.dumps({"hook_event_name": "PreToolUse", "tool_name": sys.argv[2], "tool_input": {"command": sys.argv[1]}, "session_id": "t", "cwd": "/"}))' "$1" "${2:-Bash}"
}

# run <command> [tool] — sets RC and ERR.
run() {
  payload "$1" "${2:-Bash}" > "$TMP/p.json"
  ERR=$(bash "$HOOK" < "$TMP/p.json" 2>&1 >/dev/null); RC=$?
}

refused() {  # refused <what> <command> [needle]...
  local what=$1 cmd=$2 n; shift 2
  run "$cmd"
  if [ "$RC" != 2 ]; then bad "$what" "exit $RC, expected 2 — \`$cmd\`"; return; fi
  for n in "$@"; do
    case "$ERR" in *"$n"*) ;; *) bad "$what" "refusal does not say: $n"; return ;; esac
  done
  ok "$what"
}
allowed() {  # allowed <what> <command> [tool]
  run "$2" "${3:-Bash}"
  if [ "$RC" = 0 ] && [ -z "$ERR" ]; then ok "$1"; else bad "$1" "exit $RC — \`$2\`: $(printf '%s' "$ERR" | head -3)"; fi
}
not_says() {  # not_says <what> <command> <needle> — refused, and without that reason
  run "$2"
  if [ "$RC" != 2 ]; then bad "$1" "exit $RC, expected 2"; return; fi
  case "$ERR" in *"$3"*) bad "$1" "says: $3" ;; *) ok "$1" ;; esac
}

echo "== LATE: an option after the pattern =="
refused "pkill -f \"x.py\" -n: refused, -n named as another pattern" 'pkill -f "x.py" -n' \
  '`-n` stands after the pattern' 'another pattern'
refused "…and the list comes first, options before the pattern" 'pkill -f "x.py" -n' \
  'pgrep -fl -n x.py' 'kill <pid>'
refused "pkill by name, signal after: reordered" 'pkill python3 -9' 'pkill -9 python3'
refused "killall Finder -9: refused, the option never applied" 'killall Finder -9' \
  '`-9` stands after the pattern' 'never applied' 'killall -9 Finder'
refused "killall -m x -u nobody: -u is a regex, named" 'killall -m foo -u nobody' '`-u`'
refused "-- after the pattern is a pattern too" 'pkill python3 -- x' '`--`'
allowed "killall -9 Finder: options first pass" 'killall -9 Finder'
allowed "pkill -9 node: options first pass" 'pkill -9 node'
allowed "pkill -P <ppid>: by parent, no pattern" 'pkill -P 123'
not_says "pkill -n -f x: the option rule stays silent" 'pkill -n -f x' 'stands after the pattern'
allowed "pgrep -f x -n: a read, never refused" 'pgrep -f x -n'
allowed "pgrep -fl zz-probe -n: a read, never refused" 'pgrep -fl zz-probe -n'

echo "== PATTERN: pkill -f and its neighbours =="
refused "pkill -f x: refused with the two steps" 'pkill -f fuzz.py' \
  'pgrep -fl fuzz.py' 'kill <pid>' 'unseen'
refused "pkill -n -f x: refused for -f" 'pkill -n -f x' 'pgrep -n -fl x'
refused "pkill -fx: refused" 'pkill -fx "^python3 a.py$"'
refused "pkill -if: refused" 'pkill -if x'
refused "pkill -u vdm -f: an option with a value before -f" 'pkill -u vdm -f x' 'pgrep -u vdm -fl x'
refused "pkill -9 -f: the signal is left out of the pgrep" 'pkill -9 -f x' 'pgrep -fl x'
refused "a pattern with a space keeps its quotes in the step" 'pkill -f "sleep 25"' "pgrep -fl 'sleep 25'"
refused "kill \$(pgrep -f x)" 'kill $(pgrep -f x)' 'pgrep -fl x'
refused "kill \"\$(pgrep -f x)\"" 'kill "$(pgrep -f x)"' 'pgrep -fl x'
refused "kill -9 \`pgrep -f x\`" 'kill -9 `pgrep -f x`' 'pgrep -fl x'
refused "pgrep -f x | xargs kill" 'pgrep -f x | xargs kill' 'pgrep -fl x'
refused "pgrep -f x | xargs -n1 kill -9" 'pgrep -f x | xargs -n1 kill -9'
allowed "kill -0 \$(pgrep -f x): asks, sends nothing" 'kill -0 $(pgrep -f x)'
allowed "kill \$(pgrep x): by name, not -f" 'kill $(pgrep x)'
allowed "pgrep -fl x; kill 1234: list, then a pid" 'pgrep -fl x; kill 1234'
allowed "pgrep -f x | wc -l" 'pgrep -f x | wc -l'
allowed "kill 1234" 'kill 1234'

echo "== READS: text is not a command; wrappers are read =="
allowed 'echo "pkill -f x -n"' 'echo "pkill -f x -n"'
allowed "a heredoc body" $'cat <<EOF\npkill -f x -n\nkillall Finder -9\nEOF'
allowed "a quoted heredoc body with an apostrophe" $'cat > f <<\'PY\'\nit\'s pkill -f x -n\nPY'
allowed "a comment" '# pkill -f x -n'
allowed "a commit message" 'git commit -m "pkill -f x -n"'
allowed "grep for the words" 'grep -rn "pkill -f" .'
allowed "command -v pkill" 'command -v pkill'
refused "after &&" 'cd /tmp && pkill -f x'
refused "after a newline" $'ls\npkill -f x'
refused "with || true and a redirection" 'pkill -f x 2>/dev/null || true'
refused "under sudo" 'sudo pkill -f x'
refused "under sudo --user bob" 'sudo --user bob pkill -f x'
refused "env -S 'pkill -f x'" "env -S 'pkill -f x'"
refused "env as an argument is not split" 'pkill env -SIGTERM x' 'stands after the pattern'
refused "options inside env -S" "env -S '-i pkill -f x'"
refused "options after env -" 'env - -u X pkill -f x'
refused "env --split-string pkill -f x" 'env --split-string pkill -f x'
refused "under timeout" 'timeout 5 pkill -f x'
refused "inside bash -c" 'bash -c "pkill -f x"'
refused "inside ssh, steps run there" "ssh -o BatchMode=yes box.example.com 'pkill -f x'" \
  "ssh box.example.com 'pgrep -fl x'" "ssh box.example.com 'kill <pid>'"
refused "inside ssh, unquoted" 'ssh box.example.com pkill -f x'
refused "inside ssh, an option after the host" 'ssh box.example.com -p 22 pkill -f x' "ssh box.example.com 'pgrep -fl x'"
refused "a script fed to a remote shell" $'ssh box.example.com bash <<EOF\npkill -f x\nEOF' "ssh box.example.com 'pgrep -fl x'"
refused "inside \$( )" 'out=$(pkill -f x)'
run 'pkill -f x'; ok_rc=$RC
payload 'pkill -f x' Monitor > "$TMP/p.json"; bash "$HOOK" < "$TMP/p.json" >/dev/null 2>&1; m_rc=$?
if [ "$ok_rc" = 2 ] && [ "$m_rc" = 2 ]; then ok "Monitor is read as Bash is"; else bad "Monitor is read as Bash is" "Bash $ok_rc, Monitor $m_rc"; fi
allowed "another tool is not read" 'pkill -f x' Edit

echo "== DOORS: the forms a review of 2.100.0 got through (vdm 2.100.1) =="
# Each passed 2.100.0 with exit 0; the review flagged the first, the second and
# the long option, the rest are their neighbours found while reproducing them.
refused "quotes unread, a path to pkill: still refused" '/usr/bin/pkill -f "x' 'could not be read'
refused "quotes unread, pgrep beside kill: still refused" 'kill $(pgrep -f "x)' 'could not be read'
refused "pgrep -f | sudo xargs kill" 'pgrep -f x | sudo xargs kill' 'pgrep -fl x'
refused "pgrep -f | grep -v grep | xargs kill: a stage between" 'pgrep -f x | grep -v grep | xargs kill' 'pgrep -fl x'
refused "pgrep -f | xargs -I{} sudo kill {}" 'pgrep -f x | xargs -I{} sudo kill {}'
refused "pkill --full: the long -f of procps" 'pkill --full x' 'unseen'
refused "pkill --signal 9 --full: refused for --full, signal left out of the pgrep" 'pkill --signal 9 --full x' 'pgrep --full -l x'
not_says "…and not taken for an option after the pattern" 'pkill --signal 9 --full x' 'stands after the pattern'
refused "pgrep --full | xargs kill" 'pgrep --full x | xargs kill'
refused "kill -s KILL \`pgrep -f x\`: the signal's value is no pid" 'kill -s KILL `pgrep -f x`'
allowed "unread quotes with no kill in them pass" 'echo "it'"'"'s'
allowed "pgrep -f x | grep y; echo done | xargs echo: no kill" 'pgrep -f x | grep y; echo done | xargs echo'

echo "== COST: no interpreter on an ordinary command =="
# Shims count launches. Each is built inside bash with `type -P`, so it names
# the real tool and cannot call itself; `rm` would be skipped (the harness's
# rm-guard), and none is shimmed here.
SHIMS="$TMP/shims"; LOG="$TMP/launches"; mkdir -p "$SHIMS"; : > "$LOG"
for t in python3 cat dirname grep sed awk jq tr head; do
  real=$(type -P "$t" 2>/dev/null) || continue
  case "$real" in /*) ;; *) continue ;; esac
  printf '#!/bin/bash\necho %s >> "%s"\nexec "%s" "$@"\n' "$t" "$LOG" "$real" > "$SHIMS/$t"
  chmod +x "$SHIMS/$t"
done
count() {  # count <command> — launches of the shimmed tools during one hook run
  payload "$1" > "$TMP/p.json"; : > "$LOG"
  PATH="$SHIMS:$PATH" bash "$HOOK" < "$TMP/p.json" >/dev/null 2>&1
  wc -l < "$LOG" | tr -d ' '
}
n=$(count 'ls -la /tmp && git status')
if [ "$n" = 0 ]; then ok "ls && git status: no process past the hook's shell"; else bad "ls && git status: no process past the hook's shell" "$n launch(es): $(tr '\n' ' ' < "$LOG")"; fi
n=$(count 'pgrep -fl x')
if [ "$n" = 0 ]; then ok "pgrep alone: no process"; else bad "pgrep alone: no process" "$n launch(es): $(tr '\n' ' ' < "$LOG")"; fi
count 'pkill -f x' >/dev/null
py=$(grep -c '^python3$' "$LOG")
if [ "$py" = 1 ]; then ok "pkill -f x: python3 once"; else bad "pkill -f x: python3 once" "python3 started $py time(s)"; fi

echo "== CLOSED: a guard that cannot run blocks a kill and passes the rest =="
NOPY="$TMP/nopy"; mkdir -p "$NOPY"
for d in /bin /usr/bin; do
  for f in "$d"/*; do
    b=${f##*/}
    case "$b" in python3*|python) continue ;; esac
    [ -e "$NOPY/$b" ] || ln -s "$f" "$NOPY/$b" 2>/dev/null
  done
done
payload 'pkill -f x' > "$TMP/kill.json"; payload 'ls' > "$TMP/ls.json"
ERR=$(PATH="$NOPY" /bin/bash "$HOOK" < "$TMP/kill.json" 2>&1 >/dev/null); RC=$?
if [ "$RC" = 2 ] && case "$ERR" in *"NOT CHECKED"*) true ;; *) false ;; esac; then ok "no python3: pkill -f refused NOT CHECKED"
else bad "no python3: pkill -f refused NOT CHECKED" "exit $RC: $(printf '%s' "$ERR" | head -2)"; fi
PATH="$NOPY" /bin/bash "$HOOK" < "$TMP/ls.json" >/dev/null 2>&1; RC=$?
if [ "$RC" = 0 ]; then ok "no python3: ls passes"; else bad "no python3: ls passes" "exit $RC"; fi
CRASH="$TMP/crash"; mkdir -p "$CRASH"
printf '#!/bin/bash\necho "Traceback (most recent call last): boom" >&2\nexit 1\n' > "$CRASH/python3"; chmod +x "$CRASH/python3"
ERR=$(PATH="$CRASH:$PATH" bash "$HOOK" < "$TMP/kill.json" 2>&1 >/dev/null); RC=$?
if [ "$RC" = 2 ] && case "$ERR" in *"NOT CHECKED"*) true ;; *) false ;; esac; then ok "crashing python3: pkill -f refused NOT CHECKED"
else bad "crashing python3: pkill -f refused NOT CHECKED" "exit $RC"; fi

echo "== WIRED: hooks.json =="
tools=$(python3 - "$PLUGIN/scripts/kill-guard.py" 2>/dev/null <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("kill_guard", sys.argv[1])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
print(" ".join(m.SHELL_TOOLS))
PY
)
wired=$(python3 - "$PLUGIN/hooks/hooks.json" <<'PY'
import json, sys
for g in json.load(open(sys.argv[1]))["hooks"].get("PreToolUse", []):
    for h in g.get("hooks", []):
        if "kill-guard-hook.sh" in h.get("command", ""):
            print(g.get("matcher", ""), h.get("timeout", 0))
PY
)
matcher=${wired% *}; ceiling=${wired##* }
for t in Bash Monitor; do
  case " $tools " in *" $t "*) ;; *) bad "the guard reads $t" "SHELL_TOOLS: \"$tools\""; continue ;; esac
  case "|$matcher|" in *"|$t|"*) ok "hooks.json runs the guard on $t" ;; *) bad "hooks.json runs the guard on $t" "matcher: \"$matcher\"" ;; esac
done
if [ -n "$ceiling" ] && [ "$ceiling" -ge 60 ] 2>/dev/null; then ok "ceiling ${ceiling}s ≥ 60s"; else bad "ceiling ≥ 60s" "\"$wired\""; fi

printf '\nkill-guard: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
