#!/bin/bash
# reminders.sh — the ONE UserPromptSubmit registration of the vdm plugin.
#
# Until 2.32.0 the six vdm reminders were six independent registrations. The
# harness runs matching hooks in parallel, so none of them could see the others,
# and measured over every local transcript (2026-09-22) they never spoke alone:
# learn, changelog and docs-sync appeared in company 100% of the time, crystal
# 99.9%. In interactive sessions 48% of the turns on which anything spoke carried
# four or five blocks at once (3.6–4.6 KB), all in the same tone and none saying
# which one mattered. "Five reminders of equal weight are zero priorities."
#
# Only something that sees all of them can rank them, so this script runs the
# six as children and composes one section:
#
#   * nobody spoke           → silence
#   * exactly one spoke      → its own text, unchanged — never longer than before
#   * two or more spoke      → a one-line header, then every reminder that
#                              MEASURED something this turn (tier 1), in a fixed
#                              order, then the standing habit prompts (tier 2)
#                              folded into a single line
#
# Each child keeps everything that was its own: its mode, its trigger, its
# throttle, its config keys, and its direct JSON output when run by hand. It
# only learns, through VDM_REMINDER_FRAGMENT, to leave its text in a file
# instead of printing it — see lib/reminder-emit.sh.
#
# THE PRICE, named rather than hidden. One registration is one point of
# failure: if this script dies, all six go quiet together. That is acceptable
# for reminders and would not be for gates — the suite's own rule is that a
# reminder may fail open and a gate may not (docs/model/suite.md, the fourth
# limit), and silence IS a reminder's failure mode. What is NOT acceptable is
# the slowest child taking the others down with it, so the children run in
# parallel under a deadline shorter than this hook's own timeout: a child that
# is still walking the tree when the deadline passes is killed and the rest are
# delivered. Before, a slow crystal-capture lost only itself; after, it still
# loses only itself.
#
# Silent inside a plugin cache. 9 587 of 9 652 headless sessions on this machine
# were a third-party plugin's backend running `claude` with its own cache
# directory as the working directory; each received changelog + learn on its
# only turn, ~5.8 MB in total into somebody else's model calls. A plugin cache
# is never a project — the same reasoning as "$HOME is not a project" in
# intercom — and the throttle cannot help there, because every such session is
# a fresh session on its first turn.

set -u

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Every text this script prints comes from a child, and one malformed text used
# to make the whole section unparseable — the harness then dropped every
# reminder of the turn, not only the broken one (command-center, 2026-09-25).
# The children check their texts as they hand them over; this checks them again
# as they arrive, because a child killed by the watchdog mid-write can leave a
# fragment cut inside an escape. Without the lib the texts pass unchecked, as
# before — a reminder may fail open.
# shellcheck disable=SC1091
. "$SELF_DIR/../lib/reminder-emit.sh" 2>/dev/null || {
  _vdm_reminder_text_guard() { printf '%s' "$2"; }
  _vdm_json_text_ok() { return 0; }
  _vdm_json_escape() { printf '%s' "$1"; }
}
CHILD_DIR="${VDM_REMINDERS_DIR:-$SELF_DIR}"
DEADLINE="${VDM_REMINDERS_DEADLINE:-25}"
case "$DEADLINE" in ''|*[!0-9]*) DEADLINE=25 ;; esac

# Tier-1 order is the order of consequence: a workitem losing its capture before
# the next compaction is lost for good; a synthesis behind its inputs, docs
# behind the code and unread mail are all recoverable later.
TIER1_ORDER="crystal-capture docs-distill docs-sync intercom"
TIER2_ORDER="changelog learn"

payload=$(cat 2>/dev/null || true)

project="${CLAUDE_PROJECT_DIR:-$PWD}"
case "$project/" in
  */.claude/plugins/cache/*) exit 0 ;;
esac

work=$(mktemp -d 2>/dev/null) || exit 0
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/out"

# The payload goes to the children from a file rather than through a pipe: each
# child is then this script's own direct child, and the pid in hand is the one
# to stop — no subshell in between whose children have to be hunted down.
printf '%s' "$payload" > "$work/payload"

# Each child in a process group of its own (`set -m`), so the deadline stops
# the whole of it. A child is rarely one process: the docs-sync reminder is a
# `$(…)` subshell, python and `git grep`. Killed by pid, only the child died —
# the rest went on for minutes under launchd, and all of it sat in the caller's
# group, which a kill of the group as it was would have taken the harness with
# (docs/tasks/docs-pairs-runaway, DL #3). macOS has no `setsid`; `set -m` is in
# bash 3.2. The price: a child outlives this script if the harness kills it
# first — the hook's timeout sits above DEADLINE for that, and TERM, INT and HUP
# here pass the kill on to every group.
#
# Under `set -m` both this shell and the process it forks put that process into its group,
# and when the two calls meet macOS refuses the second: `child setpgid (N to N): Operation
# not permitted`, from the fork, before the child's own redirections. The group is set all
# the same — by the first (2026-12-26: about one launch in a thousand; it turned this
# script's suite red now and then). So what this shell says while launching is kept aside
# and passed on below without that one line: a fork that failed is still heard.
set -m
pids=""
kids=""
t0=$SECONDS
{ for name in $TIER1_ORDER $TIER2_ORDER; do
  child="$CHILD_DIR/$name-reminder.sh"
  [ -f "$child" ] || continue
  VDM_REMINDER_FRAGMENT="$work/out" bash "$child" <"$work/payload" >/dev/null 2>&1 &
  pids="$pids $!"
  kids="$kids $!:$name"
done; } 2>"$work/launch.err"
_stop_groups() { local p; for p in "$@"; do kill -TERM -- "-$p" 2>/dev/null || kill "$p" 2>/dev/null; done; }
# shellcheck disable=SC2086
trap '_stop_groups $pids; exit 0' TERM INT HUP

# _journal_timeout <child> <seconds> — one line per child the deadline stopped.
# The harness writes nothing of its own timeouts into the transcript, so without
# this there is nothing to count them by (the infrastructure HQ, 2026-12-02).
# Written only on this path: a turn that met its deadline costs nothing. One
# file per machine, because ~/.claude is synced between the user's machines and
# two writers of one file make conflict copies.
_journal_timeout() {
  local dir m
  dir="${VDM_HOOK_JOURNAL_DIR:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/vdm/hook-timeouts}"
  mkdir -p "$dir" 2>/dev/null || return 0
  m=""
  command -v scutil >/dev/null 2>&1 && m="$(scutil --get LocalHostName 2>/dev/null || true)"
  [ -n "$m" ] || m="$(hostname -s 2>/dev/null || true)"
  m="$(printf '%s' "${m:-localhost}" | LC_ALL=C tr '[:upper:]' '[:lower:]' | sed 's|[^a-z0-9._-]|-|g')"
  printf '%s\tUserPromptSubmit reminders.sh\t%s\t%ss\t%s\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "$project" >> "$dir/$m.log" 2>/dev/null || true
}

# Wait for the children, not for the clock. This used to poll — `$(jobs -rp)`
# and a `sleep 0.1` every tick — so a slow child cost the dispatcher a process
# per 100 ms on top of its own, and the prompt waited up to 100 ms after the
# last child had already finished. `wait` returns the moment the last one does.
# The deadline is ONE sleep in a watchdog that speaks only if it runs out: it
# interrupts the `wait` with USR1, and the stragglers are stopped here, from
# this shell's own job table — the one place that knows which pids are still
# its children. When the children finish first, the watchdog is stopped and
# takes its sleep with it. No children, no wait: a bare `wait` would wait for
# the watchdog too.
if [ -n "$pids" ]; then
  timed_out=0
  trap 'timed_out=1' USR1
  { (
    s=""
    trap 'kill "$s" 2>/dev/null; exit 0' TERM
    sleep "$DEADLINE" & s=$!
    wait "$s" && kill -USR1 $$
  ) >/dev/null 2>&1 & } 2>>"$work/launch.err"
  watchdog=$!
  # shellcheck disable=SC2086
  wait $pids 2>/dev/null
  kill "$watchdog" 2>/dev/null
  # Reaped here: stopped before its trap was set, it is a job killed by a signal, and
  # under `set -m` this shell reports that on stderr at its next command.
  wait "$watchdog" 2>/dev/null
  if [ "$timed_out" = 1 ]; then
    for pid in $(jobs -rp); do
      _stop_groups "$pid"
      for kv in $kids; do
        [ "${kv%%:*}" = "$pid" ] && _journal_timeout "${kv#*:}" "$((SECONDS - t0))"
      done
    done
  fi
fi
trap - TERM INT HUP

# Job control was for the children alone: left on, every command below was launched as a
# job too, each with the race described at the launch.
set +m
if [ -s "$work/launch.err" ]; then grep -v ': child setpgid (' "$work/launch.err" >&2; fi

# Compose.
n=0
tier1=""
tier2=""
only_full=""
for name in $TIER1_ORDER $TIER2_ORDER; do
  f="$work/out/$name"
  [ -s "$f" ] || continue
  tier=$(sed -n '1p' "$f")
  short=$(sed -n '2p' "$f")
  full=$(sed -n '3,$p' "$f")
  [ -n "$full" ] || continue
  full=$(_vdm_reminder_text_guard "$name" "$full")
  _vdm_json_text_ok "$short" || short=$(_vdm_json_escape "$short")
  n=$((n + 1))
  only_full="$full"
  if [ "$tier" = "1" ]; then
    if [ -z "$tier1" ]; then tier1="$full"; else tier1="${tier1}\\n\\n${full}"; fi
  else
    if [ -z "$tier2" ]; then tier2="$short"; else tier2="${tier2} · ${short}"; fi
  fi
done

[ "$n" -gt 0 ] || exit 0

if [ "$n" -eq 1 ]; then
  ctx="$only_full"
else
  ctx="[vdm] ${n} reminders this turn — the ones that measured something first."
  [ -n "$tier1" ] && ctx="${ctx}\\n\\n${tier1}"
  [ -n "$tier2" ] && ctx="${ctx}\\n\\n· Standing habits: ${tier2}"
fi

printf '{\n  "hookSpecificOutput": {\n    "hookEventName": "UserPromptSubmit",\n    "additionalContext": "%s"\n  }\n}\n' "$ctx"
exit 0
