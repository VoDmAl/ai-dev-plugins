#!/bin/bash
# comms-draft-checklist.sh — PreToolUse (Write): the second part of the checklist
# a new outgoing draft gets; the first comes from comms-draft-guard.sh.
#
# Two outputs, one list: the harness puts one output past about 10 000 characters
# into a file, and the session sees its first two thousand (comms_checklist.py).
#
# A reminder, not a gate: it never blocks, and whatever fails is silence — the
# first part says how many checks there are, so a missing rest is seen.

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
printf '%s' "$payload" | python3 "$SELF_DIR/comms_checklist.py" --rest 2>/dev/null
exit 0
