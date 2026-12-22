#!/bin/bash
# kill-guard-hook.sh — the PreToolUse(Bash|Monitor) entry point for kill-guard.
#
# The guard itself is kill-guard.py: it refuses `pkill`/`killall` with an
# option after the pattern, and `pkill -f` with its two neighbours (`kill
# $(pgrep -f …)`, `pgrep -f … | xargs kill`). Why, and the case behind it: the
# guard's docstring and docs/tasks/bash-kill-guard/workitem.md.
#
# Cost. This hook runs on every Bash and Monitor call of every project, so a
# command that names neither pkill nor killall, nor pgrep beside kill, must
# cost no interpreter: the payload is read by the `read` builtin (no `cat`) and
# tested by one `case` — no process beyond the shell that runs this file.
# Measured 2026-12-22, numbers in the workitem (DL #3). A command that passes
# the test starts python3 once.
#
# Fail-closed, as lib/gate-guard.sh lays down: python3 absent, the guard
# missing or crashing — and the payload still looks like a kill by pattern —
# blocks with NOT CHECKED. Out of that scope it stays out of the way. The
# prefilter is that scope: it errs toward checking (a description that names
# pkill starts the interpreter too), never toward skipping.
#
# Hook protocol (Claude Code):
#   stdin   JSON {"tool_name": "...", "tool_input": {...}, "cwd": "..."}
#   exit 0  allow
#   exit 2  block; stderr is returned to the assistant as feedback

set -u

IFS= read -r -d '' payload || true
[ -z "$payload" ] && exit 0

case "$payload" in
  *pkill*|*killall*|*pgrep*kill*|*kill*pgrep*) ;;
  *) exit 0 ;;
esac

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck disable=SC1091
. "$SELF_DIR/../lib/gate-guard.sh" 2>/dev/null || true

GUARD="$SELF_DIR/kill-guard.py"

guard_unverified() {
  if command -v vdm_gate_unverified >/dev/null 2>&1; then
    local how="${2:-}"
    [ -n "$how" ] || how=$(vdm_gate_how_python "install python3 — the guard is a python script — and try again, or")
    vdm_gate_unverified "kill-guard" "$1" \
      "a command that names pkill or killall, or kill beside pgrep — whether it signals processes a pattern chose was never decided" \
      "$how" \
      "list first and kill by pid: \`pgrep -fl <pattern>\`, then \`kill <pid>\` for the line you checked"
  else
    printf '\n[kill-guard] NOT CHECKED — %s\n  A kill-by-pattern-shaped command arrived and the guard could not run.\n\n' "$1" >&2
  fi
  exit 2
}

command -v python3 >/dev/null 2>&1 || guard_unverified "python3 is not on PATH"
[ -f "$GUARD" ] || guard_unverified "guard not found at $GUARD" "reinstall the plugin, or"

printf '%s' "$payload" | python3 "$GUARD"
rc=$?

# The guard returns 0 (allow) or 2 (block). Anything else — a crash, a payload
# it could not parse, a killed process — is not a verdict.
case "$rc" in
  0|2) exit "$rc" ;;
  *)   guard_unverified "the guard exited $rc without reaching a verdict" \
         "$(vdm_gate_how_failed "install python3 — the guard is a python script — and try again, or" 2>/dev/null)" ;;
esac
