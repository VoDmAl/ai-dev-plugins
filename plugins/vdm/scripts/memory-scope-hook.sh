#!/bin/bash
# memory-scope-hook.sh — PostToolUse (Write|Edit|MultiEdit): a memory record
# written without a valid `scope:` gets one reminder, as additionalContext.
#
# A reminder, not a gate: it never blocks, and it fails open — without python3
# it says nothing (a missed nudge costs one nudge). Old records are not touched:
# only the record just written is read. The logic and its reasons live in
# memory-scope.py.
#
# With --bash: PostToolUse (Bash). Most lessons added to a record lifted earlier
# are written by a shell command, and so are half of the new records; the first
# form never sees them. Every command
# in every project comes here, so one that names no memory record is dropped
# before any process starts; what the command printed is not looked at.
#
# @see plugins/vdm/scripts/memory-scope.py
# @see docs/tasks/hq-lessons-up/workitem.md — DL #3, DL #4
# @see docs/tasks/hq-lessons-core/workitem.md — DL #10-#12, #15

set -u
mode="hook"
if [ "${1:-}" = "--bash" ]; then
  mode="bash-hook"
  payload=$(cat)
  asked="$payload"
  case "$payload" in *'"tool_input"'*'"tool_response"'*) asked="${payload%%\"tool_response\"*}" ;; esac
  case "$asked" in *memory*.md*) ;; *) exit 0 ;; esac
fi
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "$SELF_DIR/../lib/config-read.sh" 2>/dev/null || true
if command -v vdm_is_enabled >/dev/null 2>&1; then
  vdm_is_enabled "learn" || { cat >/dev/null 2>&1; exit 0; }
fi
command -v python3 >/dev/null 2>&1 || { cat >/dev/null 2>&1; exit 0; }
if [ "$mode" = "bash-hook" ]; then
  printf '%s' "$payload" | python3 "$SELF_DIR/memory-scope.py" bash-hook 2>/dev/null
else
  python3 "$SELF_DIR/memory-scope.py" hook 2>/dev/null
fi
exit 0
