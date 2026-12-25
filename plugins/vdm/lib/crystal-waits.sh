#!/bin/bash
# crystal-waits.sh — the letter that watches a `when:` item. Sourced after
# crystal-path.sh, by crystal-hydrate.sh (the start of a session) and
# list-open-crystals.sh --waits (the snapshot of /vdm:wrap).
#
# An open item with `when:` waits for an event, and no session outlives the wait.
# A letter to the project itself for a time (`intercom send <this project> <slug>
# --at`) does: the access layer's clock starts a session when it is due. Field
# case, 2026-12-18: an HQ session promised the owner to write at once if a night
# job broke, left through /vdm:wrap --clear with the promise as a `when:` item, and
# nobody watched the night (wrap-skill DL #18).
#
# The item names its letter: `letter: <slug>`, after `when:` and `check:`. A slug in
# backticks, bare or as `<this project>/<slug>`, is read as well, but only while such
# a letter is still ahead: items written before the key name their letters so, and a
# backtick is as often a command, whose absence from the inbox says nothing.
#
# A crystal and an envelope are other people's data in a start line the assistant
# acts on. From a letter only its time is printed, and only when it is one; its name
# comes from the item and is printed only when it is a slug `send` could have written.
#
# @see docs/tasks/wrap-skill/workitem.md — DL #18, #19

_VDM_WAITS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# _waits_items — workitem paths on stdin; "<path>\t<item>" per open item with `when:`.
# One awk for the whole list.
_waits_items() { _unchecked_lines_batch | grep -E '(^|[[:space:]([])when:'; }

# _waits_store — finds the project's inbox once per shell: _W_INBOX, _W_ID, _W_NOW.
# Fails when the store cannot be read: then nothing is known about any letter, which
# is not the same as there being none.
_waits_store() {
  if [ -z "${_W_STORE:-}" ]; then
    _W_STORE=down
    # shellcheck disable=SC1091
    if . "$_VDM_WAITS_DIR/../scripts/intercom-common.sh" 2>/dev/null; then
      local root; root="$(intercom_store_root)"
      _W_ID="$(intercom_identity)"
      _W_NOW="$(_intercom_iso_utc "$(_intercom_now)")"
      _W_INBOX="$root/$_W_ID"
      # A store not made yet is no fault elsewhere (intercom_store_down); here an item
      # names a letter, so a store without a trace of it is not the one it was sent to.
      if [ -n "$_W_ID" ] && [ -n "$_W_NOW" ] && [ -d "$root" ] && ! intercom_store_down "$_W_ID" >/dev/null; then
        _W_STORE=up
      fi
    fi
  fi
  [ "$_W_STORE" = up ]
}

# _waits_slug <value> — the slug of a letter of this project, in _W_SLUG.
_waits_slug() {
  local v="$1"
  while [ "${v%.}" != "$v" ]; do v="${v%.}"; done
  case "$v" in */*) [ "${v%%/*}" = "${_W_ID:-}" ] || return 1; v="${v#*/}" ;; esac
  [ "${#v}" -le 100 ] || return 1
  case "$v" in ''|[!a-z0-9]*|*[!abcdefghijklmnopqrstuvwxyz0123456789._-]*) return 1 ;; esac
  _W_SLUG="$v"
}

# _waits_at <letter> — its `wake-at:` in _W_AT, empty when it is not a time. Read by
# the shell itself: the start of a session asks it per letter named.
_waits_at() {
  local line n=0
  _W_AT=""
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    if [ "$line" = --- ]; then [ "$n" -eq 1 ] && continue; break; fi
    [ "$n" -gt 1 ] || break
    case "$line" in
      wake-at:*) _W_AT="${line#wake-at:}"; _W_AT="${_W_AT//[[:space:]\"]/}"; break ;;
    esac
  done < "$1"
  case "$_W_AT" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z) ;;
    *) _W_AT="" ;;
  esac
}

# wait_letter <item> — what is known of the letter that watches it, in _W_STATE:
#   none       the item names no letter
#   ahead      it lies in the inbox, its time (_W_AT) is still to come
#   came       its time has come, and it is not closed
#   closed     archived after its time
#   withdrawn  archived before its time: it will wake nobody
#   notime     a letter without a time
#   absent     no such letter, neither in the inbox nor in the archive
#   badslug    `letter:` holds what is no letter's name
#   unchecked  the store did not open, or the letter cannot be read
wait_letter() {
  local item="$1" rest tok f key='(^|[[:space:];,(])letter:[[:space:]]*`?([^][:space:]`;,()]+)'
  _W_STATE=none; _W_SLUG=""; _W_AT=""
  if [[ "$item" =~ $key ]]; then
    tok="${BASH_REMATCH[2]}"
    _waits_store || { _W_STATE=unchecked; return 0; }
    _waits_slug "$tok" || { _W_STATE=badslug; return 0; }
    f="$_W_INBOX/$_W_SLUG.md"
    if [ -f "$f" ]; then
      [ -r "$f" ] || { _W_STATE=unchecked; return 0; }
      _waits_at "$f"
      if [ -z "$_W_AT" ]; then _W_STATE=notime
      elif intercom_not_yet "$_W_AT" "$_W_NOW"; then _W_STATE=ahead
      else _W_STATE=came; fi
      return 0
    fi
    f="$_W_INBOX/_done/$_W_SLUG.md"
    if [ -f "$f" ]; then
      _waits_at "$f"; _W_STATE=closed
      if [ -n "$_W_AT" ] && intercom_not_yet "$_W_AT" "$_W_NOW"; then _W_STATE=withdrawn; fi
      return 0
    fi
    _W_STATE=absent
    return 0
  fi
  rest="$item"
  while [[ "$rest" == *'`'*'`'* ]]; do
    rest="${rest#*\`}"; tok="${rest%%\`*}"; rest="${rest#*\`}"
    case "$tok" in *-*) ;; *) continue ;; esac   # one word is a command or a field
    case "$tok" in *[!abcdefghijklmnopqrstuvwxyz0123456789._/-]*) continue ;; esac
    _waits_store || return 0
    _waits_slug "$tok" || continue
    f="$_W_INBOX/$_W_SLUG.md"
    [ -f "$f" ] && [ -r "$f" ] || continue
    _waits_at "$f"
    if [ -n "$_W_AT" ] && intercom_not_yet "$_W_AT" "$_W_NOW"; then _W_STATE=ahead; return 0; fi
  done
  _W_SLUG=""; _W_AT=""
}

# _waits_local <UTC time> — the same moment on this machine's clock, with its zone, in
# _W_LOCAL. The last answer is kept: items watched by one letter stand together.
_waits_local() {
  [ "$1" != "${_W_LOCAL_OF:-}" ] || return 0
  local e; e="$(_intercom_epoch_utc "$1")"
  _W_LOCAL="$1"; _W_LOCAL_OF="$1"
  [ -n "$e" ] || return 0
  _W_LOCAL="$(date -r "$e" '+%Y-%m-%d %H:%M %Z' 2>/dev/null || date -d "@$e" '+%Y-%m-%d %H:%M %Z' 2>/dev/null || printf '%s' "$1")"
}

# _waits_why — the state in words, for an item no letter watches, in _W_WHY; empty for
# `none`.
_waits_why() {
  _W_WHY=""
  case "$_W_STATE" in
    came)      _waits_local "$_W_AT"; _W_WHY="[letter \`$_W_SLUG\` came due $_W_LOCAL and is not closed] " ;;
    closed)    _W_WHY="[letter \`$_W_SLUG\` is closed: it checks nothing any more] " ;;
    withdrawn) _W_WHY="[letter \`$_W_SLUG\` was closed before its time: it will wake nobody] " ;;
    notime)    _W_WHY="[letter \`$_W_SLUG\` has no time: it wakes nobody] " ;;
    absent)    _W_WHY="[no letter \`$_W_SLUG\` in this project's inbox or its archive] " ;;
    badslug)   _W_WHY="[its \`letter:\` is not a letter's name] " ;;
  esac
}

# crystal_waits_text — active workitem paths on stdin; the block of the start line,
# nothing when no item waits. A letter's state stands before the item's own text, so
# nothing written in the item can pass for it.
crystal_waits_text() {
  local f w slug bare="" ahead="" unchecked="" roots root_count
  roots="$(resolve_crystal_roots)"; root_count="$(printf '%s\n' "$roots" | grep -c '.')"
  while IFS=$'\t' read -r f w; do
    [ -n "$w" ] || continue
    w=${w#*"- [ ] "}; w=${w//$'\t'/ }
    _slug_into "$f" "$roots" "$root_count"; slug="$_VDM_SLUG"
    wait_letter "$w"
    case "$_W_STATE" in
      ahead)     _waits_local "$_W_AT"; ahead="${ahead}  ⏰ ${slug} [letter \`${_W_SLUG}\`, ${_W_LOCAL}]: ${w}"$'\n' ;;
      unchecked) unchecked="${unchecked}  ❔ ${slug}: ${w}"$'\n' ;;
      *)         _waits_why; bare="${bare}  ⏳ ${slug}: ${_W_WHY}${w}"$'\n' ;;
    esac
  done < <(_waits_items)
  [ -z "$bare" ] || printf '\nWaiting for an event — nothing watches it. Check the event first, before the step behind it:\n%s' "$bare"
  [ -z "$ahead" ] || printf '\nWaiting for an event — a letter to this project checks it at the time named:\n%s' "$ahead"
  [ -z "$unchecked" ] || printf '\nWaiting for an event — the letter each one names was NOT checked, the intercom store did not open. Look at the letter first:\n%s' "$unchecked"
}

# crystal_waits_week [today] — workitem paths on stdin; the open `when:` items with a
# day of the coming week, today included, that no letter ahead watches. The day is
# read from the condition itself (`when:` up to `check:`) and from the item's due
# date; a date elsewhere in the item is most often its history. YYYY-MM-DD, DD.MM
# and DD.MM.YYYY. Call _load_status_aliases in the calling shell first.
crystal_waits_week() {
  local f w day slug out="" unchecked="" today="${1:-}" roots root_count
  roots="$(resolve_crystal_roots)"; root_count="$(printf '%s\n' "$roots" | grep -c '.')"
  [ -n "$today" ] || today="$(_vdm_today)"
  while IFS=$'\t' read -r day f w; do
    [ -n "$w" ] || continue
    # Asked per item found, and those are few: a closed crystal waits for nothing.
    case "$(derive_status_tier "$(extract_frontmatter_field "$f" status)")" in
      active|pre-work|paused) ;; *) continue ;;
    esac
    w=${w#*"- [ ] "}
    wait_letter "$w"
    [ "$_W_STATE" != ahead ] || continue
    _slug_into "$f" "$roots" "$root_count"; slug="$_VDM_SLUG"
    if [ "$_W_STATE" = unchecked ]; then unchecked="${unchecked}  ❔ ${slug}, ${day}: ${w}"$'\n'
    else _waits_why; out="${out}  ⏳ ${slug}, ${day}: ${_W_WHY}${w}"$'\n'; fi
  done < <(_waits_items | awk -F '\t' -v OFS='\t' -v today="$today" '
    function pad(n) { return (n < 10 ? "0" : "") n }
    # The day named in s, one of the eight, or "".
    function named(s,   i, p, rest, before, after) {
      for (i = 0; i < 8; i++) {
        if (index(s, iso[i])) return iso[i]
        rest = s; before = " "
        while ((p = index(rest, dm[i])) > 0) {
          if (p > 1) before = substr(rest, p - 1, 1)
          after = substr(rest, p + 5)
          # Not a piece of a version or a longer number; a year after it is its own.
          if (before !~ /[0-9.]/ && after !~ /^[0-9]/ && (after !~ /^\.[0-9]/ || substr(after, 1, 5) == "." substr(iso[i], 1, 4)))
            return iso[i]
          before = substr(rest, p + 4, 1); rest = after
        }
      }
      return ""
    }
    BEGIN {
      y = substr(today, 1, 4) + 0; m = substr(today, 6, 2) + 0; d = substr(today, 9, 2) + 0
      split("31 28 31 30 31 30 31 31 30 31 30 31", len, " ")
      for (i = 0; i < 8; i++) {
        iso[i] = y "-" pad(m) "-" pad(d); dm[i] = pad(d) "." pad(m)
        last = len[m] + (m == 2 && (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)))
        if (++d > last) { d = 1; if (++m > 12) { m = 1; y++ } }
      }
    }
    {
      item = $0; sub(/^[^\t]*\t/, "", item); gsub(/\t/, " ", item)
      cond = item; if (match(cond, /[[:space:](\[]when:/)) cond = substr(cond, RSTART + RLENGTH)
      p = index(cond, "check:"); if (p) cond = substr(cond, 1, p - 1)
      day = named(cond)
      if (day == "" && match(item, /(\(due:|\[due::|⏰)[ \t]*[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/))
        day = named(substr(item, RSTART, RLENGTH))
      if (day != "") print day, $1, item
    }' | sort)
  [ -z "$out" ] || printf '⏳ Waits with a day in the coming week and no letter ahead — nobody checks them on that day:\n%s' "$out"
  [ -z "$unchecked" ] || printf '❔ Waits with a day in the coming week, their letters NOT checked — the intercom store did not open:\n%s' "$unchecked"
}
