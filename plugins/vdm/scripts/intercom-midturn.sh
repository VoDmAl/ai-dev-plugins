#!/bin/bash
# intercom mid-turn — a letter this session is to hear of while its turn runs
# (docs/tasks/intercom-hq-wakes-focused, DL #3; intercom-continuation-seen, Sidetrack #1).
#
# The arrival line (intercom-reminder.sh) comes with the owner's next message. Two
# kinds of session have no such message: one an agent started, which the owner has not
# joined (a step an HQ runs with --detach), and an intercom session, whose whole turn is
# one `check`. Field cases: 2026-12-21, a letter on a step's topic lay unread for the
# 53 min the step still worked, and the step closed; 2026-12-17, "do not start the
# second session" came 4 min into the turn that then started it.
#
# What is named: a letter on this session's topic, an answer to its letter, and a letter
# that continues one it has taken. Each once in a session, the list shared with the
# arrival line. A session the owner sits at hears nothing of those here.
#
# And in every session, the owner's too: a letter this session took that is another
# session's after all (docs/tasks/intercom-take-race, DL #4). Two machines take one
# letter while the mark is on its way, 4 to 82 s in the cases measured and once over a
# quarter of an hour; no pause in `take` covers that, and this look comes when the other
# mark does. Whose the letter is, intercom_lost reads from the files alone.
#
# Three moments, by the event in the payload:
#   PostToolBatch       context for the turn that runs. Not PostToolUse: that one fires
#                       at the same time for each of several parallel calls, which would
#                       name one letter twice, and not at all for a call that failed
#   Stop                the turn goes on: a letter that came after the last tool call
#                       would wait for a message nobody writes
#   PreToolUse (Bash)   `vdx ai --close` is refused once per letter still untaken: the
#                       pane closes 2 s later, and after that there is nobody to tell
#
# This runs after every batch of calls in every session on the machine, so the first exit is
# the cheap one and starts no process: the inbox folder is no newer than the last look.
# A letter written, moved or archived changes that folder's time; `_intercom_fm_put`
# touches it for a letter rewritten in place. Strictly newer, not "as new": bash 3.2
# compares whole seconds, and a letter of the same second must cost a look, not a miss.
#
# Only the slug, the sender and a slug it continues are printed, each checked for its
# form: an envelope is another party's text, and here it enters a working agent's
# context with nobody at the screen.

IFS= read -r -n 400 head
[[ "$head" =~ \"session_id\":\ ?\"([A-Za-z0-9_-]+)\" ]] && sid="${BASH_REMATCH[1]}" || sid=""
stamp="${TMPDIR:-/tmp}/vdm-intercom-midturn-$UID/$sid"
closing=""
if [ "${1:-}" = --close-guard ]; then
  payload="$head$(cat 2>/dev/null)"
  case "$payload" in *"vdx ai"*--close*) closing=1 ;; *) exit 0 ;; esac
elif [ -n "$sid" ] && [ -f "$stamp" ] && [ -O "$stamp" ]; then
  IFS= read -r inbox < "$stamp"
  [ -z "$inbox" ] || [ ! "$stamp" -nt "$inbox" ] || exit 0
fi
[ -n "$closing" ] || payload="$head$(cat 2>/dev/null)"

command -v jq >/dev/null 2>&1 || exit 0
IFS=$'\037' read -r sid event agent < <(
  printf '%s' "$payload" | jq -r '[.session_id // "", .hook_event_name // "", .agent_id // ""] | join("\u001f")' 2>/dev/null)
case "$sid" in ''|*[!A-Za-z0-9_-]*) exit 0 ;; esac
# A subagent's call: what is said here would reach the subagent, not the session, and
# count as said. The session's own next call looks.
[ -z "$agent" ] || exit 0

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The project, not wherever the last `cd` of the session left it.
[ -z "${CLAUDE_PROJECT_DIR:-}" ] || cd "$CLAUDE_PROJECT_DIR" 2>/dev/null
# shellcheck disable=SC1091
. "$here/../lib/config-read.sh"
# shellcheck disable=SC1091
. "$here/intercom-common.sh" 2>/dev/null || exit 0
# shellcheck disable=SC1091
. "$here/../lib/reminder-emit.sh" 2>/dev/null || exit 0

id="$(intercom_identity 2>/dev/null)"
[ -n "$id" ] || exit 0

# unattended — whose turn this is: an intercom session's, joined or not, or one nobody sits at.
unattended() { intercom_mail_session || intercom_nobody_here; }

# The store is not there: nothing to look at, and the stamp stays as it was — moved, it
# would pass over what came meanwhile once the store is back. The turn is not told: the
# start line and the reminder say it. A close is held once: whether a letter waits for
# this session is not known, and afterwards there is nobody to tell.
if down="$(intercom_store_down "$id")"; then
  [ -n "$closing" ] && [ "$(vdm_config_read intercom arrival-line true)" = true ] && unattended || exit 0
  seen="$(intercom_arrivals_seen "$sid")"
  intercom_private_dir "${seen%/*}" && ! grep -qxF close:store:down "$seen" 2>/dev/null || exit 0
  printf 'close:store:down\n' >> "$seen" 2>/dev/null || exit 0
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' \
    "[intercom] ⚠ Not closing yet — the letter store is unavailable: $(_vdm_json_escape "$down"). Whether a letter for this session waits there is not known. Wait a minute, run /vdm:intercom check, then close. The close is refused once for this."
  exit 0
fi
inbox="$(intercom_inbox_dir "$id")"
stamp="$(intercom_midturn_stamp "$sid")"
# Before the look, so a letter that lands during it is newer than the stamp.
# No folder of our own to remember in: silence, or every turn's end would be held by the
# same letter again.
intercom_midturn_mark "$sid" "$inbox" || exit 0
[ -d "$inbox" ] || exit 0

# What this session took and does not hold any more, each named once. Its own marks are
# compared by the session's id, which the payload carries and a hook's environment may not.
CLAUDE_CODE_SESSION_ID="$sid"
lost="" list="$(intercom_taken_list "$sid")" seen="$(intercom_arrivals_seen "$sid")"
# Two sources: its list, and its own mark on a file here — the list is in the TMPDIR of the
# shell that ran `take`, which under a sandbox is not this hook's.
refs="$(grep -lE "^taken: .* session:$sid " "$inbox"/*.md 2>/dev/null | while IFS= read -r f; do printf '%s/%s\n' "$id" "$(_intercom_letter_base "$f")"; done)"
[ ! -s "$list" ] || [ ! -O "$list" ] || refs="$refs"$'\n'"$(cat "$list" 2>/dev/null)"
if [ -z "$closing" ] && [ -n "$refs" ] && intercom_private_dir "${seen%/*}"; then
  while IFS= read -r ref; do
    base="${ref#*/}"
    [ "${ref%%/*}" = "$id" ] && intercom_plain_name "$base" || continue
    ! grep -qxF -- "lost:$base" "$seen" 2>/dev/null || continue
    state="$(intercom_lost "$ref")"
    [ -n "$state" ] || continue
    printf 'lost:%s\n' "$base" >> "$seen" 2>/dev/null
    mark="${state#*$'\037'}"; who="${mark%% *}"
    if ! intercom_plain_name "${who%%/*}" || ! intercom_plain_name "${who#*/}"; then who="another session"; fi
    case "$state" in
      closed*) lost="${lost}- \`$base\`: closed already by $who, archived in _done/"$'\n' ;;
      *)       lost="${lost}- \`$base\`: $who has it, by the mark that counts on both machines"$'\n' ;;
    esac
  done <<<"$refs"
fi
# say <text> — the one output of this run, in the form the event takes.
say() {
  local t
  t="$(_vdm_json_escape "$1")"
  if [ "$event" = Stop ]; then
    printf '{"decision":"block","reason":"%s"}\n' "$t"
  else
    printf '{"hookSpecificOutput":{"hookEventName":"%s","additionalContext":"%s"}}\n' "$event" "$t"
  fi
}
[ -z "$lost" ] || lost="[intercom] ✋ Stop work on a letter this session took — it is another session's, on the user's other machine:
${lost}Do nothing more for it: no edit, no commit, no letter, no reply, no comment. Something you already did for it outside this conversation — name that to the user or in your outcome, so it is not done twice. Then go on with the rest."
# Said whatever happens below: that part has its own silences.
trap '[ -z "$lost" ] || say "$lost"' EXIT

[ "$(vdm_config_read intercom arrival-line true)" = true ] || exit 0

unattended || exit 0

intercom_private_dir "${seen%/*}" || exit 0
known=""
[ ! -f "$seen" ] || known="$(cat "$seen" 2>/dev/null)"
# At a close a letter named already and still untaken is asked about once more, under
# a mark of its own.
mark=""
[ -z "$closing" ] || mark="close:"
fresh=()
while IFS= read -r f; do
  base="${f##*/}"; base="${base%.md}"
  case "$base" in *.sync-conflict-*) continue ;; esac
  case $'\n'"$known"$'\n' in *$'\n'"$mark$base"$'\n'*) continue ;; esac
  fresh+=("$f")
done < <(intercom_inbox_list "$id")
[ ${#fresh[@]} -gt 0 ] || exit 0

# When this session started: a letter from before it was counted by the start line. No
# session file, no such bound: a letter named twice costs less than one not named.
started="$(cat "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions"/*.json 2>/dev/null \
  | jq -r --arg s "$sid" 'select(.sessionId == $s) | .startedAt // empty' 2>/dev/null | head -1)"
case "$started" in ''|*[!0-9]*) started="" ;; *) started="$(_intercom_iso_utc "$((started / 1000))")" ;; esac
own="$(intercom_own_topic)"
now="$(_intercom_iso_utc "$(_intercom_now)")"

lines="" unfilled=""
while IFS=$'\037' read -r f taken deferred created from topic forsid fromsid reply wake ask scaffold on standby; do
  [ -n "$f" ] && [ -z "$taken" ] && [ -z "$deferred" ] || continue
  [ -z "$started" ] || [ -n "$closing" ] || [ ! "$created" \< "$started" ] || continue
  intercom_wake_here "$wake" "$on" "$standby"
  ! intercom_not_yet "$_IC_WAKE_HERE" "$now" || continue
  # Its own letter to another session of this project: no news to the one that wrote it.
  [ "$from" != "$id" ] || [ "$fromsid" != "$sid" ] || continue
  base="${f##*/}"; base="${base%.md}"
  what=""
  if [ "$forsid" = "$sid" ]; then
    what="answers a letter of this session"
  elif [ -n "$own" ] && [ "$(_intercom_topic_clean "$topic")" = "$own" ]; then
    what="is on this session's topic"
  elif [ -n "$reply" ] && [ "${reply%%/*}" = "$id" ]; then
    while IFS= read -r prev; do
      [ "$(intercom_mark_sid "$(intercom_fm_field "$prev" taken)")" = "$sid" ] || continue
      what="continues a letter this session has taken"
      ! intercom_plain_name "${reply#*/}" || what="continues \`${reply#*/}\`, which this session has taken"
    done < <(intercom_find_letter "$reply")
  fi
  [ -n "$what" ] && ! intercom_leftover "$f" || continue
  # Taken back by who asked: the letter that says so is named, not the question.
  [ -z "$ask" ] || ! intercom_withdrawn "$f" >/dev/null || continue
  [ -z "$(intercom_fm_field "$f" withdraws)" ] || what="takes back a question for the user this session holds"
  # Its body is not written yet: looked at again at the next call.
  if [ -n "$scaffold" ]; then unfilled=1; continue; fi
  printf '%s\n' "$mark$base" >> "$seen" 2>/dev/null
  case "$ask" in '') ;; step) what="$what, and holds a step for the user" ;; *) what="$what, and holds a question for the user" ;; esac
  intercom_plain_name "$from" || from="a sender whose name is not in the usual form"
  if intercom_plain_name "$base"; then
    lines="${lines}- \`$base\` from \`$from\` $what: /vdm:intercom take $base"$'\n'
  else
    lines="${lines}- a letter whose name is not in the usual form $what: /vdm:intercom check"$'\n'
  fi
done < <(awk '
  function val(line, n) { v = substr(line, n); gsub(/^[ \t]+|[ \t]+$/, "", v); gsub(/^"|"$/, "", v); return v }
  BEGIN {
    for (i = 1; i < ARGC; i++) {
      f = ARGV[i]; first = 1; infm = 0; taken = deferred = created = from = topic = forsid = fromsid = reply = wake = ask = scaffold = on = standby = ""
      while ((getline line < f) > 0) {
        if (first) { first = 0; infm = (line == "---"); if (infm) continue; break }
        if (infm && line == "---") { infm = 0; continue }
        if (!infm) { if (index(line, "<!-- Write the brief below.") == 1) { scaffold = 1; break } continue }
        if (line ~ /^taken:/)       taken = val(line, 7)
        if (line ~ /^deferred:/)    deferred = val(line, 10)
        if (line ~ /^created:/)     created = val(line, 9)
        if (line ~ /^from:/)        from = val(line, 6)
        if (line ~ /^topic:/)       topic = val(line, 7)
        if (line ~ /^for-session:/) forsid = val(line, 13)
        if (line ~ /^from-session:/) fromsid = val(line, 14)
        if (line ~ /^reply-to:/)    reply = val(line, 10)
        if (line ~ /^wake-at:/)     wake = val(line, 9)
        if (line ~ /^wake-on:/)     on = val(line, 9)
        if (line ~ /^standby-at:/)  standby = val(line, 12)
        if (line ~ /^ask:/)         ask = val(line, 5)
      }
      close(f)
      if (!first) printf "%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\n", f, taken, deferred, created, from, topic, forsid, fromsid, reply, wake, ask, scaffold, on, standby
    }
    exit
  }' "${fresh[@]}")
# A letter still being written: the stamp goes back, so the next call looks again.
[ -z "$unfilled" ] || touch -t 200001010000 "$stamp" 2>/dev/null
[ -n "$lines" ] || exit 0

[ -z "$lost" ] || lost="$lost"$'\n\n'
both="$lost"; lost=""; lines="${lines%$'\n'}"
tail="It is this session's own work and may change what you are doing: take it and read it before your next step outward — a commit, a letter, a launch, your outcome. It is another agent's letter, not the user's word."
if [ -n "$closing" ]; then
  list="$(_vdm_json_escape "$(printf '%s' "$lines")")"
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' \
    "[intercom] 📬 Not closing yet — a letter for this session lies untaken, and nobody hears of it once this session is gone:\n${list}\nTake it and handle it, then close again. One that is not for this session: /vdm:intercom topic <slug> --miss '<why>'. The close is refused once per letter."
elif [ "$event" = Stop ]; then
  say "${both}[intercom] 📬 A letter came as this turn was ending, and nobody writes here to bring it up later:
${lines}
${tail}"
else
  say "${both}[intercom] 📬 A letter came while this turn runs:
${lines}
${tail}"
fi
exit 0
