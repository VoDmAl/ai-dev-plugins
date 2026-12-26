#!/bin/bash
# reply-check-hook.sh — Stop hook: the assistant's final reply, read for what its
# reader cannot make out with nothing else open. The checks are in reply-check.py:
#   ticket-keys — a task named by its bare number, its key known;
#   owner-asks  — a list of what waits for the user's word, its items mere labels.
#
# One hook for every check of the reply's text, so a turn costs one process and the
# assistant gets one message (docs/tasks/bare-ticket-number-in-reply/workitem.md, DL #3).
#
# Speaks through `hookSpecificOutput.additionalContext`: the conversation goes on
# and the assistant adds the line itself. Silent when:
#   - `stop_hook_active` — its own continuation, or another hook's: no second round;
#   - the session is a program's (`claude -p`, an SDK): there the last message IS the
#     result, and a one-line correction would take its place;
#   - the check is off: `reply-check.enabled: false`, or `reply-check.<its name>: false`.
#
# Cost. It runs at the end of every turn of every project, and most replies hold neither
# a key nor an ask: the payload is read by the `read` builtin, and each check has a sign
# of its own, tested by the shell with no process beyond it. The transcript is never read.
# The config is read only once there is something to say. Without python3 or jq it fails
# open: advice, not a gate.

set -u
LC_ALL=C

IFS= read -r -d '' payload || true

# The reply itself: the ids and paths before it do not count.
reply="${payload#*\"last_assistant_message\"}"
checks=()

# Something shaped like a key.
case "$reply" in
  *[0-9A-Z][0-9A-Z]-[0-9][0-9][0-9]*) checks+=(ticket-keys) ;;
esac

# "Waits … you" in one sentence, either way round, and then a list or a colon. Stems, and
# wider than the check: the words themselves are WAITING and ADDRESSED in reply-check.py,
# and the test walks both lists through this line. Bytes, not letters (LC_ALL=C): a
# capital is an alternative, never a bracket. After the ask a date or a time may stand.
wait='(Жд|жд|Нуж|нуж|Треб|треб|[Ww]ait|[Nn]eed)'
you='(Теб|теб|Тоб|тоб|Тво|тво|Вас|вас|Вам|вам|Ваш|ваш|[Yy]ou)'
ask="($wait[^.!?:]*$you|$you[^.!?:]*$wait|(З|з)а (тобой|вами)|(Ж|ж)ду (слова|ответ|решени))"
list='([^.!?:]|[.:][0-9])*(: |:?[*_]*(\\n)+ *([-*]|•|[0-9]))'
[[ $reply =~ $ask$list ]] && checks+=(owner-asks)

[ "${#checks[@]}" -gt 0 ] || exit 0
case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk*) exit 0 ;; esac

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
command -v python3 >/dev/null 2>&1 || exit 0
out=$(printf '%s' "$payload" | python3 -I "$SELF_DIR/reply-check.py" "${checks[@]}" 2>/dev/null) || exit 0
[ -n "$out" ] || exit 0

# shellcheck disable=SC1091
. "$SELF_DIR/../lib/config-read.sh" 2>/dev/null || true
if command -v vdm_is_enabled >/dev/null 2>&1; then
  vdm_is_enabled "reply-check" || exit 0
  on=()
  for check in "${checks[@]}"; do
    [ "$(vdm_config_read "reply-check" "$check" "true")" = "false" ] || on+=("$check")
  done
  [ "${#on[@]}" -gt 0 ] || exit 0
  if [ "${#on[@]}" -lt "${#checks[@]}" ]; then
    out=$(printf '%s' "$payload" | python3 -I "$SELF_DIR/reply-check.py" "${on[@]}" 2>/dev/null) || exit 0
    [ -n "$out" ] || exit 0
  fi
fi

printf '%s\n' "$out"
exit 0
