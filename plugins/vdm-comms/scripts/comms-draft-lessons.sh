#!/bin/bash
# comms-draft-lessons.sh — PreToolUse (Write): a new outgoing draft gets what the
# owner already corrected in letters to its recipients (comms_lessons.py).
#
# Beside comms-draft-guard.sh, not inside it: the guard already hands over the
# checklist, about 9 000 characters, and the harness puts one output past about
# 10 000 into a file — the lessons would have cost the session the checklist.
#
# A reminder, not a gate: it never blocks, and whatever fails is silence.

set -u

payload=$(cat)

# Dependency-free fast path: nearly every Write names no outgoing letter.
case "$payload" in
  *-out.md*) ;;
  *) exit 0 ;;
esac

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck disable=SC1091
. "$SELF_DIR/../lib/config-read.sh" 2>/dev/null || true

if command -v vdm_is_enabled >/dev/null 2>&1; then
  vdm_is_enabled "comms" || exit 0
fi

command -v python3 >/dev/null 2>&1 || exit 0
printf '%s' "$payload" | python3 "$SELF_DIR/comms_lessons.py" 2>/dev/null
exit 0
