#!/bin/bash
# comms-pending.sh — the pending-item contract linter, as a PostToolUse hook
# and as a CLI.
#
#   comms-pending.sh --hook          read a hook payload on stdin (PostToolUse):
#                                    Write, Edit, MultiEdit — the new items, and what
#                                    the write closed; Bash — only the second, since
#                                    most items are closed by a shell command
#                                    (crystal pending-hand-over-on-close, DL #2)
#   comms-pending.sh                 the summary
#   comms-pending.sh --owner|--all|--json|--brief
#   comms-pending.sh --lint [files]  violations
#   comms-pending.sh --print-contract
#
# Exit: 0 clean / 1 violations (CLI) / 2 violations or NOT CHECKED (hook — the
# harness returns stderr to the assistant as feedback on 2, and on nothing else).
#
# Fail-closed: when the linter cannot run, this hook says so and blocks instead
# of exiting 0. "The check failed" and "the check did not run" are different
# events, and only the first is what exit 0 means — see lib/gate-guard.sh.

set -u

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck disable=SC1091
. "$SELF_DIR/../lib/config-read.sh" 2>/dev/null || true
# shellcheck disable=SC1091
. "$SELF_DIR/../lib/gate-guard.sh" 2>/dev/null || true

LINTER="$SELF_DIR/comms-pending.py"

if command -v vdm_is_enabled >/dev/null 2>&1; then
  vdm_is_enabled "comms" || exit 0
fi

if [ "${1:-}" != "--hook" ]; then
  command -v python3 >/dev/null 2>&1 || {
    echo "comms-pending: needs python3 (the linter is a python script, stdlib only)" >&2
    exit 1
  }
  exec python3 "$LINTER" "$@"
fi

payload=$(cat)
[ -z "$payload" ] && exit 0

# A shell command that writes no closed checkbox and no `filed:` is not ours —
# nearly every one, dropped here before any process starts.
is_bash=""
case "$payload" in
  *'"tool_name":"Bash"'*|*'"tool_name": "Bash"'*)
    is_bash="yes"
    case "$payload" in
      *'[x]'*|*'[X]'*|*'[-]'*|*'filed:'*) ;;
      *) exit 0 ;;
    esac ;;
esac

# Dependency-free scope prefilter, and the one place this hook differs from its
# sibling. `comms-lint` can prefilter on a literal (`/meetings/`); here the
# scope is `comms.pending-paths`, which is JSON and therefore unreadable in the
# very situation the prefilter exists for — no parser. So the fallback question
# is not "is this file in scope" but "could this write have touched an
# obligation at all": a markdown write whose payload carries a checkbox or a due
# marker. It over-triggers, and only in a broken environment, which is exactly
# where a loud failure is the correct one.
pending_in_scope() {
  if [ -n "$is_bash" ]; then
    printf '%s' "$payload" | grep -q '\.md' 2>/dev/null || return 1
    printf '%s' "$payload" | grep -qE -- '- \[[xX-]\]|filed:' 2>/dev/null || return 1
    return 0
  fi
  printf '%s' "$payload" | grep -qE '"tool_name"[[:space:]]*:[[:space:]]*"(Write|Edit|MultiEdit)"' 2>/dev/null || return 1
  printf '%s' "$payload" | grep -q '\.md' 2>/dev/null || return 1
  printf '%s' "$payload" | grep -qE '⏰|\(due:|\[due::|- \[[^]xX-]\]' 2>/dev/null || return 1
  return 0
}

pending_unverified() {
  pending_in_scope || exit 0
  if command -v vdm_gate_unverified >/dev/null 2>&1; then
    local how="${2:-}"
    [ -n "$how" ] || how=$(vdm_gate_how_python "install python3 (stdlib is enough — the plugin brings no dependencies), then re-run: \"\${CLAUDE_PLUGIN_ROOT}/scripts/comms-pending.sh\" --lint <file>, or")
    vdm_gate_unverified "comms-pending" "$1" \
      "a markdown file carrying open items was just written — whether its new items name an owner and a date was never checked" \
      "$how" \
      "check it against \"\${CLAUDE_PLUGIN_ROOT}/scripts/comms-pending.sh\" --print-contract by hand"
  else
    printf '\n[comms-pending] NOT CHECKED — %s\n  A file with open items was written and the contract check could not run.\n\n' "$1" >&2
  fi
  exit 2
}

read_field() {
  if command -v vdm_json_field >/dev/null 2>&1; then
    vdm_json_field "$payload" "$1"
    return 0
  fi
  command -v python3 >/dev/null 2>&1 || return 0
  FIELD_PATH="$1" python3 -c '
import json, os, sys
try:
    data = json.loads(sys.stdin.read())
except Exception:
    sys.exit(0)
cur = data
for part in os.environ.get("FIELD_PATH", "").split("."):
    cur = cur.get(part) if isinstance(cur, dict) else None
    if cur is None:
        break
if cur is not None:
    print(cur)
' <<<"$payload" 2>/dev/null
}

tool_name=$(read_field "tool_name")
# `tool_name` is always present in a hook payload, so empty means the payload
# was not read — no parser, or one that is present and broken.
[ -z "$tool_name" ] && pending_unverified "could not read \`tool_name\` from the hook payload"

case "$tool_name" in
  Write|Edit|MultiEdit)
    file_path=$(read_field "tool_input.file_path")
    [ -z "$file_path" ] && exit 0
    case "$file_path" in
      *.md) ;;
      *) exit 0 ;;
    esac
    [ -f "$file_path" ] || exit 0 ;;
  Bash) file_path="" ;;
  *) exit 0 ;;
esac

command -v python3 >/dev/null 2>&1 || pending_unverified "python3 is not on PATH"
[ -f "$LINTER" ] || pending_unverified "linter not found at $LINTER" "reinstall the plugin, or"

# Only NEW lines. Every repository that keeps open items has a tail of old ones
# written before the contract existed; re-reporting them on every edit is how a
# linter becomes background noise, and the tail is a migration, not a hook's job.
out=$(printf '%s' "$payload" | python3 "$LINTER" --hook-payload 2>&1)
rc=$?
# Past the mark: who still needs the answer of an item this write closed.
reminder=""
case "$out" in
  *$'\x1e'*) reminder="${out#*$'\x1e'}"; out="${out%%$'\x1e'*}" ;;
esac

case "$rc" in
  0|1) ;;
  *)   last=$(printf '%s\n' "$out" | tail -n 1)
       pending_unverified "the linter exited $rc without reaching a verdict${last:+: $last}" \
         "$(vdm_gate_how_failed "install python3, then re-run the linter, or" 2>/dev/null)" ;;
esac

# The live now.md, when the project has one: is it behind what was just written?
# Said, never done — the plugin's hooks write no project files (workitem
# vdm-comms-live-now, DL #1, #9); the assistant runs the rebuild. A reminder, so
# it fails open: no builder, no line.
stale=""
if [ -n "$file_path" ] && [ -f "$SELF_DIR/comms-now.py" ]; then
  stale=$(python3 "$SELF_DIR/comms-now.py" --check --file "$file_path" 2>/dev/null)
fi

context="$stale"
if [ -n "$reminder" ]; then
  context="📤 comms-pending: an item was closed, and it names who else needs the answer:
$reminder
Give each of them the outcome in this turn: an agent — /vdm:intercom reply or send; a person — a letter or a message
draft; the owner — here or in the sheet. Already given — say so on the closed line («отдано <who>, <where>» / \"handed
over to …\"): the reminder then stays quiet.${stale:+

$stale}"
fi

if [ "$rc" -eq 1 ]; then
  {
    printf '🚫 comms-pending: open items outside the contract:\n'
    printf '%s\n' "$out"
    printf '\n'
    printf 'An item needs an owner and a date to be a signal rather than a note.\n'
    printf 'Print the contract with:\n'
    printf '  "${CLAUDE_PLUGIN_ROOT}/scripts/comms-pending.sh" --print-contract\n'
    [ -n "$context" ] && printf '\n%s\n' "$context"
  } >&2
  exit 2
fi

if [ -n "$context" ]; then
  printf '%s' "$context" | python3 -c '
import json, sys
print(json.dumps({"hookSpecificOutput": {"hookEventName": "PostToolUse",
    "additionalContext": sys.stdin.read()}}, ensure_ascii=False))
' 2>/dev/null || printf '%s\n' "$context" >&2
fi
exit 0
