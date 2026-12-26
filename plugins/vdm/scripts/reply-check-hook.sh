#!/bin/bash
# reply-check-hook.sh — Stop hook: the assistant's final reply, read for what its
# reader cannot make out with nothing else open. The checks are in reply-check.py;
# the first is `ticket-keys`: a task named by its bare number, its key known.
#
# One hook for every check of the reply's text, so a turn costs one process and the
# assistant gets one message (docs/tasks/bare-ticket-number-in-reply/workitem.md, DL #3).
#
# Speaks through `hookSpecificOutput.additionalContext`: the conversation goes on
# and the assistant adds the line itself. Silent when:
#   - `stop_hook_active` — its own continuation, or another hook's: no second round;
#   - the session is a program's (`claude -p`, an SDK): there the last message IS the
#     result, and a one-line correction would take its place;
#   - the check is off: `reply-check.enabled: false`, or `reply-check.ticket-keys: false`.
#
# Cost. It runs at the end of every turn of every project, and most replies hold no
# key: the payload is read by the `read` builtin and tested by one `case`, with no
# process beyond this shell. The transcript is never read. The config is read only
# once there is something to say. Without python3 or jq it fails open: advice, not a gate.

set -u
LC_ALL=C

IFS= read -r -d '' payload || true

# Something shaped like a key, in the reply itself: the ids and paths around it do not count.
case "${payload#*\"last_assistant_message\"}" in
  *[0-9A-Z][0-9A-Z]-[0-9][0-9][0-9]*) ;;
  *) exit 0 ;;
esac
case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk*) exit 0 ;; esac

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
command -v python3 >/dev/null 2>&1 || exit 0
out=$(printf '%s' "$payload" | python3 -I "$SELF_DIR/reply-check.py" ticket-keys 2>/dev/null) || exit 0
[ -n "$out" ] || exit 0

# shellcheck disable=SC1091
. "$SELF_DIR/../lib/config-read.sh" 2>/dev/null || true
if command -v vdm_is_enabled >/dev/null 2>&1; then
  vdm_is_enabled "reply-check" || exit 0
  [ "$(vdm_config_read "reply-check" "ticket-keys" "true")" = "false" ] && exit 0
fi

printf '%s\n' "$out"
exit 0
