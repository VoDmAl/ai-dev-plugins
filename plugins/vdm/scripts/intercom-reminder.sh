#!/bin/bash
# intercom reminder — receiver-side "you have pending messages" nudge.
#
# Two parts. ARRIVALS, on by default: a letter that came in while this session
# was open is named once, in the context of the owner's next message — the
# sender did not wake the session because the owner may be at it
# (docs/tasks/intercom-wake-timing, DL #3; see the section below). The general
# REMINDER, everything after that section, stays as it was:
#
# OFF BY DEFAULT (DL #10). Auto-watching for incoming mail is the wrong model:
# a message arriving mid-session is almost always meant for a NEW session, and a
# "you have mail" nudge interrupts active work. Checking is an explicit action
# (`/vdm:intercom check`); opt into the reminder with `/vdm:intercom on`.
#
# Behavior once enabled, governed by .claude/vdm-plugins.json → intercom:
#   enabled=false (default) → never fires
#   mode=silent             → never fires
#   mode=conditional|quiet  → fires whenever the inbox is non-empty (no throttle)
#   mode=smart              → fires when inbox non-empty AND throttle window elapsed
#   mode=proactive          → fires every prompt while inbox non-empty (no throttle)
# Default (no config): enabled=false; when enabled, mode=smart.
#
# The store is a machine-level mailbox OUTSIDE all repos; "inbox" = this repo's
# canonical-identity dir under the store (DL #1, #4). The reminder is inherently
# low-noise: it stays silent whenever the inbox is empty, regardless of mode.
#
# Throttle window: intercom.throttle (seconds), default 600 (10 min). Per-session
# state under ${TMPDIR:-/tmp}/vdm-reminder-throttle/intercom-<session_id>.
# Not mirrored to vdm-git — intercom ships in the vdm plugin only.

# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/config-read.sh"
# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/reminder-throttle.sh" 2>/dev/null || true
# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/intercom-common.sh" 2>/dev/null || true

# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/reminder-emit.sh" 2>/dev/null \
  || _vdm_reminder_emit() { printf '{\n  "hookSpecificOutput": {\n    "hookEventName": "UserPromptSubmit",\n    "additionalContext": "%s"\n  }\n}\n' "$4"; }
command -v _vdm_json_escape >/dev/null 2>&1 \
  || _vdm_json_escape() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | awk 'NR > 1 { printf "\\n" } { printf "%s", $0 }'; }

payload=$(cat 2>/dev/null || true)

# intercom-common must be present to know the inbox; fail open (silent) if not.
command -v intercom_pending_count >/dev/null 2>&1 || exit 0

# ---------------------------------------------------------------------------
# Arrivals — ON BY DEFAULT, unlike the reminder further down
# (docs/tasks/intercom-wake-timing, DL #3). A sender no longer wakes a session
# the owner may be at — idle under INTERCOM_WAKE_QUIET_MIN, busy, waiting on a
# question — and such a letter must not lie until the next session. It reaches
# the session here instead: as context of the owner's next message, with no
# turn of its own. Only letters that arrived after this session started (the
# ones before it were named by the session-start line), each once per session,
# and none that a session has taken. `intercom.arrival-line: false` turns it off.
# ---------------------------------------------------------------------------

# _ic_arrivals <identity> <session id> [<own topic>] [<focused>] — one "`<file>`
# from `<sender>` — <title>" line per letter that arrived during this session and
# was not named in it yet; each one printed is recorded as named. The session's
# start comes from the harness's own session file; no file, no verdict, nothing
# printed. Topics (intercom-focused-topic, DL #4): in a focused session only
# letters on its topic are named, and one off it is looked at again on the next
# message, since its topic may be named afterwards (`intercom topic`); in any
# other session a letter on the topic of a live focused session here is that
# session's, and is not named. An answer to a letter of this session is named in
# any session; one to a letter of another session still there is that session's
# (intercom-hitl-via-initiator, DL #4). <hq>: an HQ session is not told of a note
# this project left for its next working session (hq-session-active, DL #1).
# Each line opens with its kind and a tab — `q` a question for the owner, `step` a
# step for the owner, `own` a letter on this session's topic or an answer to its
# letter, `mail` any other — since the caller says of each kind what it says of no
# other (intercom-owner-step-and-own-arrival, DL #2).
_ic_arrivals() {
  local id="$1" sid="$2" own="${3:-}" focused="${4:-}" hq="${5:-}" sdir sfile started seen f base
  case "$sid" in ''|default) return 0 ;; esac
  command -v jq >/dev/null 2>&1 || return 0
  sdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions"
  sfile="$(grep -l -F "\"$sid\"" "$sdir"/*.json 2>/dev/null | grep -v '\.sync-conflict-' | head -1)"
  [ -n "$sfile" ] || return 0
  started="$(jq -r '.startedAt // empty' "$sfile" 2>/dev/null)"
  case "$started" in ''|*[!0-9]*) return 0 ;; esac
  started="$(_intercom_iso_utc "$((started / 1000))")"
  [ -n "$started" ] || return 0
  # Every letter is looked at once per session, named or not: this runs on
  # every message the owner sends, and an inbox of old letters would otherwise
  # cost processes on each of them. The letters not looked at yet are read in
  # one pass.
  seen="$(intercom_arrivals_seen "$sid")"
  local known="" fresh=()
  intercom_private_dir "${seen%/*}" || return 0
  [ -f "$seen" ] && known="$(cat "$seen" 2>/dev/null)"
  while IFS= read -r f; do
    base="${f##*/}"; base="${base%.md}"
    case $'\n'"$known"$'\n' in *$'\n'"$base"$'\n'*) continue ;; esac
    fresh+=("$f")
  done < <(intercom_inbox_list "$id")
  [ ${#fresh[@]} -gt 0 ] || return 0
  local taken created from topic forsid fromsid ask sess title wake on standby word ts kind now
  now="$(_intercom_iso_utc "$(_intercom_now)")"
  while IFS=$'\037' read -r f taken created from topic forsid fromsid ask sess title wake on standby word; do
    [ -n "$f" ] || continue
    base="${f##*/}"; base="${base%.md}"
    # A letter for a time arrives at its time (intercom-work-list-and-deferral,
    # DL #10). Field case 2026-12-04, the vault's HQ: a letter for six days ahead
    # was named as this turn's work, and taken literally it would have spent the
    # weekly quota before the owner decided. Not come yet: passed over and not
    # marked seen, so the first message after its time names it; a time that came
    # before the session started, the start line counted.
    if [ -n "$wake" ]; then
      # One that names another machine: at its standby time (DL #11).
      intercom_wake_here "$wake" "$on" "$standby"
      ! intercom_not_yet "$_IC_WAKE_HERE" "$now" || continue
      created="$_IC_WAKE_HERE"
    fi
    # A question or a step for the owner is a kind of its own: the caller says of
    # it what it says of no other letter.
    case "$ask" in
      '')   kind=mail ;;
      step) kind=step ;;
      *)    kind=q ;;
    esac
    # Created before the session started (the start line named it), or with
    # no time to tell: never named.
    if [ -n "$taken" ] || [ -z "$created" ] || [ "$created" \< "$started" ]; then
      printf '%s\n' "$base" >> "$seen" 2>/dev/null
      continue
    fi
    # Closed already, and sync brought the file back: no arrival
    # (letter-back-after-archive, Sidetrack #1).
    if intercom_leftover "$f"; then
      printf '%s\n' "$base" >> "$seen" 2>/dev/null
      continue
    fi
    # Taken back by who asked: nobody is to put it, and the letter that says so is named
    # on its own (intercom-ask-route-and-withdraw, DL #10).
    if [ -n "$ask" ] && intercom_withdrawn "$f" >/dev/null; then
      printf '%s\n' "$base" >> "$seen" 2>/dev/null
      continue
    fi
    # The owner's word this project's HQ session sent its intercom session (DL #9 there).
    if [ -n "$word" ] && intercom_own_answer "$from" "$id" "$forsid"; then
      if [ "$fromsid" = "$sid" ]; then printf '%s\n' "$base" >> "$seen" 2>/dev/null; continue; fi
      sess=program
    fi
    if [ -n "$hq" ] && _intercom_note_fields "$from" "$sess" "$ask" "$id" "$forsid" "$fromsid"; then
      printf '%s\n' "$base" >> "$seen" 2>/dev/null
      continue
    fi
    if [ -n "$forsid" ] && [ "$forsid" = "$sid" ]; then
      printf '%s\n' "$base" >> "$seen" 2>/dev/null
      [ "$kind" != mail ] || kind=own
      printf '%s\t`%s` from `%s` — %s\n' "$kind" "$base" "$from" "${title:-$base}"
      continue
    fi
    if [ -n "$forsid" ]; then
      case "$(intercom_session_state "$forsid")" in
        live*|away*) printf '%s\n' "$base" >> "$seen" 2>/dev/null
                     continue ;;
      esac
    fi
    topic="$(_intercom_topic_clean "$topic")"
    if [ -n "$focused" ]; then
      [ -n "$own" ] && [ "$topic" = "$own" ] || continue
      [ "$kind" != mail ] || kind=own
    elif [ -n "$topic" ]; then
      ts="$(intercom_letter_topic "$f")"
      case "${ts%%$'\037'*}" in held|away)
        printf '%s\n' "$base" >> "$seen" 2>/dev/null
        continue ;;
      esac
    fi
    # A letter to another session of this project, not there now: no news to the session
    # that wrote it, nor to an HQ session while its author sees to it
    # (intercom-reply-own-project-session, DL #4).
    if { [ -n "$hq" ] || [ "$fromsid" = "$sid" ]; } \
       && intercom_author_holds "$from" "$id" "$fromsid" "$forsid" "$topic" "$sid"; then
      printf '%s\n' "$base" >> "$seen" 2>/dev/null
      continue
    fi
    # In an HQ session, a letter the intercom session takes is not named: send
    # gave it to that session, and naming it here starts a race for `take`
    # (crystal hq-arrival-intercom-letters). Asked once per message, and only
    # when a letter of that kind came.
    if [ -n "$hq" ] && intercom_mail_has "$id" "$from" "$sess" "$ask"; then
      printf '%s\n' "$base" >> "$seen" 2>/dev/null
      continue
    fi
    printf '%s\n' "$base" >> "$seen" 2>/dev/null
    printf '%s\t`%s` from `%s` — %s\n' "$kind" "$base" "$from" "${title:-$base}"
  done < <(awk '
    function val(line, n) { v = substr(line, n); gsub(/^[ \t]+|[ \t]+$/, "", v); gsub(/^"|"$/, "", v); return v }
    BEGIN {
      for (i = 1; i < ARGC; i++) {
        f = ARGV[i]; first = 1; infm = 0; taken = created = from = topic = forsid = fromsid = ask = sess = title = wake = on = standby = word = ""
        while ((getline line < f) > 0) {
          if (first) { first = 0; infm = (line == "---"); if (infm) continue }
          if (infm && line == "---") { infm = 0; continue }
          if (infm) {
            if (line ~ /^taken:/)   taken = val(line, 7)
            if (line ~ /^created:/) created = val(line, 9)
            if (line ~ /^from:/)    from = val(line, 6)
            if (line ~ /^topic:/)   topic = val(line, 7)
            if (line ~ /^for-session:/) forsid = val(line, 13)
            if (line ~ /^from-session:/) fromsid = val(line, 14)
            if (line ~ /^ask:/)     ask = val(line, 5)
            if (line ~ /^session:/) sess = val(line, 9)
            if (line ~ /^wake-at:/) wake = val(line, 9)
            if (line ~ /^wake-on:/) on = val(line, 9)
            if (line ~ /^standby-at:/) standby = val(line, 12)
            if (line ~ /^owner-word:/) word = 1
            continue
          }
          if (line ~ /^# /) { title = substr(line, 3); break }
        }
        close(f)
        if (!first) printf "%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\n", f, taken, created, from, topic, forsid, fromsid, ask, sess, title, wake, on, standby, word
      }
      exit
    }' "${fresh[@]}")
}

# _ic_stale <identity> <transcript> <session id> — one "`<slug>` — taken by <who>" per
# letter this session's last answer named before another session took it
# (docs/tasks/intercom-stale-mention, DL #1). The way for a session engaged at the
# take, or on the owner's other machine; once it answers, its answer is newer than
# the mark and this says nothing, with nothing stored. Archived letters too: a letter
# may be taken and closed before the owner's next message. Their files are read only
# for the last week, this runs on every message. Costs a transcript's tail only when
# some letter carries a mark.
_ic_stale() {
  local id="$1" t="$2" sid="$3" inbox cand reply when_reply text me="" slug who when msid f
  [ -f "$t" ] || return 0
  inbox="$(intercom_inbox_dir "$id")"
  [ -d "$inbox" ] || return 0
  local files=()
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    case "${f##*/}" in *.sync-conflict-*) continue ;; esac
    files+=("$f")
  done < <(intercom_inbox_list "$id"; find "$inbox/_done" -maxdepth 1 -name '*.md' -mtime -7 2>/dev/null)
  [ ${#files[@]} -gt 0 ] || return 0
  cand="$(awk '
    BEGIN {
      for (i = 1; i < ARGC; i++) {
        f = ARGV[i]; first = 1; infm = 0; slug = taken = ""
        while ((getline line < f) > 0) {
          if (first) { first = 0; infm = (line == "---"); if (infm) continue; break }
          if (line == "---") break
          if (line ~ /^slug:/)  { slug = substr(line, 6); gsub(/^[ \t"]+|[ \t"]+$/, "", slug) }
          if (line ~ /^taken:/) { taken = substr(line, 7); gsub(/^[ \t]+|[ \t]+$/, "", taken) }
        }
        close(f)
        if (slug != "" && taken ~ / /) {
          # `<who> [session:<id>] <time>` (intercom-session-by-id, DL #4).
          n = split(taken, p, " "); sid = ""
          for (k = 2; k < n; k++) if (p[k] ~ /^session:/) sid = substr(p[k], 9)
          printf "%s\037%s\037%s\037%s\n", slug, p[1], p[n], sid
        }
      }
      exit
    }' "${files[@]}")"
  [ -n "$cand" ] || return 0
  reply="$(intercom_last_reply "$t")"
  [ -n "$reply" ] || return 0
  when_reply="$(intercom_reply_time "$reply")"
  text="${reply#*$'\t'}"
  while IFS=$'\037' read -r slug who when msid; do
    [ -n "$slug" ] && [ "$when_reply" \< "$when" ] || continue
    intercom_reply_names "$text" "$slug" || continue
    # By the id where the mark carries one: a namesake's take is another session's.
    if [ -n "$msid" ]; then
      [ "$msid" != "${CLAUDE_CODE_SESSION_ID:-$sid}" ] || continue
    else
      [ -n "$me" ] || me="$(CLAUDE_CODE_SESSION_ID="${CLAUDE_CODE_SESSION_ID:-$sid}" _intercom_taker)"
      [ "$who" != "$me" ] || continue
    fi
    printf '`%s` — taken by %s\n' "$slug" "$who"
  done <<<"$cand"
}

arrival_on="$(vdm_config_read intercom arrival-line true)"
enabled="$(vdm_config_read intercom enabled false)"
[ "$arrival_on" = "true" ] || [ "$enabled" = "true" ] || exit 0

id="$(intercom_identity 2>/dev/null)"

# The store may go away under a session, or come back to one that started without it:
# each is said once, or the session goes on with what it was told last
# (crystal vdm-store-unreachable).
if [ "$arrival_on" = "true" ] && command -v intercom_store_down >/dev/null 2>&1; then
  down_sid="$(printf '%s' "$payload" | _vdm_reminder_session_id 2>/dev/null)"
  if down="$(intercom_store_down "$id")"; then
    if ! intercom_down_told "$down_sid" && intercom_down_note "$down_sid"; then
      _vdm_reminder_emit intercom 1 "⚠ intercom: the letter store is unavailable" \
        "[intercom] ⚠ The letter store is unavailable: $(_vdm_json_escape "$down"). Letters are NOT checked, which is not «no letters»; no letter can be sent, taken or closed until it is back. Answer the user's message; if mail bears on it, say this in one line."
    fi
    exit 0
  fi
  if intercom_down_told "$down_sid" forget; then
    _vdm_reminder_emit intercom 1 "intercom: the letter store is back" \
      "[intercom] The letter store can be read again: what this session was told of it being unavailable no longer holds. Answer the user's message first, then run /vdm:intercom check."
    exit 0
  fi
fi
count="$(intercom_pending_count "$id" 2>/dev/null)"
case "$count" in ''|*[!0-9]*) count=0 ;; esac

# A mention gone stale is not mail: it is this session's own sentence, so it is said
# in every session the owner may sit at, focused or quiet, and with an empty inbox.
stale_msg=""
if [ "$arrival_on" = "true" ] && { ! intercom_mail_session || intercom_stays_session; }; then
  stale_tr="$(printf '%s' "$payload" | jq -r '.transcript_path // empty' 2>/dev/null)"
  stale_sid="$(printf '%s' "$payload" | jq -r '.session_id // empty' 2>/dev/null)"
  [ -z "$stale_tr" ] || stale="$(_ic_stale "$id" "$stale_tr" "$stale_sid")"
  if [ -n "${stale:-}" ]; then
    stale_msg="[intercom] 🗣 Your last answer named a letter another session has taken since, and it may stand on the user's screen as an open question:\n$(_vdm_json_escape "$(printf '%s\n' "$stale" | sed 's/^/- /')")\nAnswer the user's message, then say in one line that it is no longer theirs. If your answer did not leave it open for them, say nothing."
  fi
fi
stale_short="🗣 intercom: a letter your last answer named has been taken by another session"

# A letter of this session's that the quiet window held back: the owner types here, so
# they are not in the session it is for (intercom-common.sh → "A letter the window held").
# Theirs alone: a message another session sent, a channel's or a background task's
# notice runs this hook too (measured 2026-12-27) and says nothing of where they are.
# The path is intercom_held_file's, written out: with nothing held this costs no process.
held_file="${TMPDIR:-/tmp}/vdm-intercom-held-$UID/${CLAUDE_CODE_SESSION_ID:-none}"
if [ "$arrival_on" = "true" ] && [ -s "$held_file" ]; then
  case "$(printf '%s' "$payload" | jq -r '.prompt // empty' 2>/dev/null)" in
    ''|'Another Claude session'*|'<cross-session-message'*|'<teammate-message'*|'<channel '*|'<task-notification>'*) ;;
    *)
      held=""
      intercom_nobody_here || held="$(intercom_held_due "$CLAUDE_CODE_SESSION_ID")"
      if [ -n "$held" ]; then
        stale_msg="${stale_msg:+${stale_msg}\n}[intercom] ⏰ A letter sent from here waits in a session the user has left — they are typing here, and nobody has woken that one:\n$(_vdm_json_escape "$(printf '%s\n' "$held" | sed 's/^/- `/; s/$/`/')")\nIn this same turn run /vdm:intercom sent and wake the session its line names for each. The user has nothing to do for it."
        stale_short="⏰ intercom: a letter you sent waits in a session the user has left → /vdm:intercom sent"
      fi ;;
  esac
fi
_ic_emit_stale() {
  [ -n "$stale_msg" ] || return 0
  _vdm_reminder_emit intercom 1 "$stale_short" "$stale_msg"
}

# Receiver-side condition: only ever fire when the inbox is non-empty.
[ "$count" -gt 0 ] || { _ic_emit_stale; exit 0; }
# A focused session is not called to its inbox (intercom-common.sh → "Focused
# sessions") — except by a letter on its topic, which a sender may wake it with
# and so it hears of here (intercom-focused-topic, DL #4), and by an answer to a
# letter of its own (intercom-hitl-via-initiator, DL #4). An ordinary session with
# a live HQ session of its project here hears the same (hq-session-quiet, DL #2):
# asked at every message, since that session may start or close at any time, and a
# letter not named while it lived is named on the first message after it closes.
own_topic=""
focused=""
if intercom_focused; then
  [ "$arrival_on" = "true" ] || exit 0
  focused=1
  own_topic="$(intercom_own_topic)"
elif command -v vdm_hq_quiet >/dev/null 2>&1 && vdm_hq_quiet; then
  [ "$arrival_on" = "true" ] || exit 0
  focused=1
fi

sid=$(printf '%s' "$payload" | _vdm_reminder_session_id 2>/dev/null || printf 'default')

hq=""
intercom_hq_session && hq=1

if [ "$arrival_on" = "true" ]; then
  arrived="$(_ic_arrivals "$id" "$sid" "$own_topic" "$focused" "$hq")"
  if [ -n "$arrived" ]; then
    n="$(printf '%s\n' "$arrived" | wc -l | tr -d ' ')"
    # _ic_arrivals_kind <kind> [<mark>] — the lines of that kind, as a list.
    _ic_arrivals_kind() { printf '%s\n' "$arrived" | awk -F '\t' -v k="$1" -v m="${2:-}" '$1 == k { sub(/^[^\t]*\t/, ""); print "- " m $0 }'; }
    questions="$(_ic_arrivals_kind q '❓ ')"
    steps="$(_ic_arrivals_kind step '👣 ')"
    mine="$(_ic_arrivals_kind own)"
    others="$(_ic_arrivals_kind mail)"
    if [ -n "$own_topic" ]; then
      lead="Arrived on this session's topic «$(_vdm_json_escape "$own_topic")» or in answer to its letters while the user was in it"
    else
      lead="Arrived in answer to this session's letters while the user was in it"
    fi
    hqlead="$lead"; [ -n "$focused" ] || hqlead="Arrived while the user was in this session"
    msg=""
    # In an HQ session letters are the work (hq-session-active): the session that
    # was told to name one in a line handed the owner a command and kept the questions.
    if [ -n "$hq" ]; then
      letters="$(printf '%s\n%s\n' "$mine" "$others" | grep -v '^$')"
      [ -z "$letters" ] || msg="[intercom] 📬 ${hqlead} — letters are this HQ session's work, not a reminder:\n$(_vdm_json_escape "$letters")\nAnswer the user's message first, then in this same turn take each one and handle it (/vdm:intercom check). Ask the user only where the answer needs their decision: in words, with your recommendation, never a command for them to run. /vdm:intercom check in your answer to them means the work was not done."
    else
      # A letter on this session's topic and an answer to its letter are what it
      # waits on by construction: another agent did its share for this session, and
      # the user, here now, waits for the rest (intercom-owner-step-and-own-arrival,
      # DL #2; field case 2026-11-30: «Почему ты не чешешься?»).
      [ -z "$mine" ] || msg="[intercom] 📬 ${lead} — this session's own work, not mail that waits:\n$(_vdm_json_escape "$mine")\nAnswer the user's message first, then in this same turn take each one (/vdm:intercom check) and do your part: another agent did its share for this session. Ask the user only where the next step needs their decision."
      [ -z "$others" ] || msg="${msg:+${msg}\n}[intercom] 📬 Arrived while the user was in this session — not urgent, and no turn of its own:\n$(_vdm_json_escape "$others")\nAnswer the user's message first. At the end, one line that it waits (/vdm:intercom check); do not retell the mail. What the user has not answered or done yet stays in your answer, a line each."
    fi
    # A question for the owner is not mail that waits behind their steps: another
    # agent holds a letter open on it, and this message is the moment they are here.
    # Nobody is here to be asked in a session an agent started (intercom-ask-route-and-withdraw,
    # DL #5): `check` says where each goes.
    if [ -n "$questions$steps" ] && intercom_nobody_here; then
      msg="${msg:+${msg}\n}[intercom] ❓ For the user, on letters of this session:\n$(_vdm_json_escape "$(printf '%s\n%s\n' "$questions" "$steps" | grep -v '^$')")\nNobody sits at this session, so do not ask here: /vdm:intercom check says where each goes."
      questions="" steps=""
    fi
    if [ -n "$questions" ]; then
      msg="${msg:+${msg}\n}[intercom] ❓ A question for the user on a letter of this session, and another agent waits on it:\n$(_vdm_json_escape "$questions")\nAnswer the user's message, then in this same turn read it (/vdm:intercom check) and put it to them as written, in a plain message, options too: a question dialog does not do, only what they type counts as their word. Their answer goes back with /vdm:intercom answer <slug> --word '<their words, verbatim>'."
    fi
    # A step for the owner (`intercom step`): a letter waits on something only the
    # user does, most often opening the project's working session.
    if [ -n "$steps" ]; then
      msg="${msg:+${msg}\n}[intercom] 👣 A step for the user on a letter of this session — another agent's letter waits on it:\n$(_vdm_json_escape "$steps")\nAnswer the user's message, then read it (/vdm:intercom check) and tell them the step in this same turn, its command on a line of its own, ready to paste. It asks nothing, so no answer goes back: /vdm:intercom pickup <slug> once they have it."
    fi
    msg="${msg}${stale_msg:+\n${stale_msg}}"
    _vdm_reminder_emit intercom 1 "📬 intercom: ${n} arrived during this session → /vdm:intercom check" "$msg"
    exit 0
  fi
fi
# Said alone, on a message with no arrivals; the general reminder has the next one.
[ -z "$stale_msg" ] || { _ic_emit_stale; exit 0; }
# A focused session hears of nothing but its topic and the answers to its letters.
[ -z "$focused" ] || exit 0

# ---------------------------------------------------------------------------
# The general reminder — OFF BY DEFAULT (opt-in): read enabled with default
# "false", not vdm_is_enabled (which defaults true). See header — auto-watching
# is off by design.
# ---------------------------------------------------------------------------
[ "$enabled" = "true" ] || exit 0
mode=$(vdm_get_mode "intercom" "smart")
[ "$mode" = "silent" ] && exit 0

case "$mode" in
  conditional|quiet) ;;   # fire, no throttle
  proactive)         ;;   # fire, no throttle
  smart|*)
    throttle=$(vdm_config_read "intercom" "throttle" "600")
    if command -v _vdm_reminder_throttle_check >/dev/null 2>&1; then
      if _vdm_reminder_throttle_check "intercom" "$throttle" "$sid"; then
        exit 0
      fi
      _vdm_reminder_throttle_touch "intercom" "$sid"
    fi
    ;;
esac

# JSON-escape the identity (backslash + double-quote) for safe embedding.
id_esc=$(printf '%s' "$id" | sed 's/\\/\\\\/g; s/"/\\"/g')

msg="[intercom] 📬 ${count} pending message(s) for \`${id_esc}\` — not urgent: the user's pending steps come first.\n- Review: /vdm:intercom check\n- Pick up: /vdm:intercom pickup <slug>  (add --grow to promote into a workitem)"

_vdm_reminder_emit intercom 1 \
  "📬 intercom: ${count} pending → /vdm:intercom check" "$msg"
