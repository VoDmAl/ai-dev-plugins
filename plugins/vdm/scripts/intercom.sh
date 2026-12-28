#!/bin/bash
# intercom.sh — CLI dispatcher for the /vdm:intercom skill.
#
#   intercom identity                     print this repo's canonical identity
#   intercom whoami                       identity + names + aliases + registration status
#   intercom store                        print the resolved store root
#   intercom register [--name N]... [--describe D] [--role R]... [--same-project]
#                                         register this repo in the agent directory
#   intercom names [add|rm] [--for ID] <name>...
#                                         list / edit the human names of an agent
#   intercom roles [add|rm] [--for ID] <role>...
#                                         list / edit an agent's role (the one kept: access-layer)
#   intercom role <role> [--path]         which agent holds <role> — or its checkout on this machine
#   intercom directory [-v]               list every registered agent (aka: who, list, agents)
#   intercom resolve <name>               which agent does <name> address?
#   intercom check [--count|--all]        list (or count) pending messages; an intercom session gets its work list
#   intercom open-set [--json] [<agent>]  the letters open for an intercom session to take, waited-on first
#   intercom chain <slug>                 the relay chain behind a letter, and where each link lives
#   intercom send <to> <slug> [--title T] [--from-agent A] [--reply-to REF] [--body FILE] [--topic T] [--for-session ID] [--waits W] [--at TIME [--on MACHINE] [--done-by T] [--if-missed owner]] [--to ID] [--first-contact]
#   intercom claim <inbox> [--force]      move an unclaimed inbox addressed to one of your names home
#   intercom take <slug> [--force]        mark a letter taken by this session before working on it
#   intercom release <slug> [--note T] [--force]
#                                         give a taken letter back; with --note it waits, and check says for what
#   intercom pickup <slug> [--grow] [--force]
#                                         archive a message (or promote with --grow)
#   intercom reply <letter> (--done T [--link U]... --ball T | --body F) [--waits W]
#                                         close a letter you received with its outcome, to its sender
#   intercom ask <letter> --question Q [--option O]... [--slug S] [--force]
#   intercom step <letter> (--work TOPIC | --do T [--run L]) [--slug S] [--force]
#                                         a step for the user, not a question: the way of ask
#   intercom answer <question letter> --word W [--slug S] [--force]
#   intercom open-line '<topic>'          the line that opens a focused session here on that topic
#   intercom sent                         your letters still unpicked in other inboxes (aka: outbox)
#   intercom waits <letter> '<what>'      a deferred letter of yours is waited on after all: reach it now
#
# Routing is by CANONICAL IDENTITY (git remote slug), never directory basename
# (DL #4). The store lives outside all repos (DL #1). See skills/intercom/SKILL.md.
# Not mirrored to vdm-git — intercom ships in the vdm plugin only.

_INTERCOM_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "$_INTERCOM_SCRIPT_DIR/intercom-common.sh"

_INTERCOM_TEMPLATE="$_INTERCOM_SCRIPT_DIR/../templates/intercom-brief-template.md"

_ic_die() { printf 'intercom: %s\n' "$1" >&2; exit "${2:-1}"; }

# Output leaves the script only when the script ends — after the last change to
# the store. A reader that stops early (`reply … | head -2`) used to kill the
# script with SIGPIPE between two writes to the store: the outcome written, the
# brief not archived (field case, 2026-10-19). The trap that 2.52.1 put there
# kept the script alive, and that was worse: the line that failed stayed in
# bash's stdout buffer, and the next `$(…)` gave it back inside its value. On
# 2026-10-22 a brief was "archived" into a directory named after a wake line,
# two more such directories followed, and `check` offered the agent `claim` of
# its own inbox. A trap cannot win that race: it runs after the `$(…)` that
# picks the stale text up. So nothing is written to the caller while the work
# runs. stdout and stderr go to two files of this run, and the EXIT trap writes
# them out — stdout first — whatever the reader does by then. Without a
# writable TMPDIR the output goes straight out, as before.
_IC_OUT="${TMPDIR:-/tmp}"; _IC_OUT="${_IC_OUT%/}/intercom-out.$$.$RANDOM"
set -C
if { : > "$_IC_OUT" && : > "$_IC_OUT.err"; } 2>/dev/null; then
  set +C
  exec 8>&1 9>&2 >"$_IC_OUT" 2>"$_IC_OUT.err"
else
  set +C
  rm -f "$_IC_OUT" 2>/dev/null
  _IC_OUT=""
fi

# Write one buffered file out, by the shell itself: no process per run.
_ic_emit_file() {
  local l
  while IFS= read -r l || [ -n "$l" ]; do printf '%s\n' "$l"; done < "$1"
}

# The lines a filter must not cut (intercom-wake-bypasses-send, DL #2). Senders cut
# the output — `| tail -N`, `| head -N`, `| grep <labels> | head -N`: 344 calls of
# send and reply with a pipe in two projects' transcripts (17.12) — and lost the
# two lines they act on: `staged message`, by which the access layer confirms a
# letter carrying the owner's word went, and the command that starts the
# recipient's intercom session (03.12: two answers with the owner's word lay 7½ h
# and the word expired). So the start, when there is one, is also the second line
# of the output and the one above the last, and `staged message` is the last line
# of the whole command — reply, ask, step and answer print their own lines after
# send's. Set where send prints them; written out by _ic_cleanup.
_IC_STAGED_LINE=""
_IC_START_LINE=""

# _ic_emit_out <buffered stdout> — the file, with the start line after the staged one.
_ic_emit_out() {
  local l top=""
  while IFS= read -r l || [ -n "$l" ]; do
    printf '%s\n' "$l"
    if [ -z "$top" ] && [ -n "$_IC_START_LINE" ] && [ "$l" = "$_IC_STAGED_LINE" ]; then
      printf '%s\n' "$_IC_START_LINE"; top=1
    fi
  done < "$1"
}

# _ic_last_lines — the start line and the staged line, last of everything.
_ic_last_lines() {
  [ -z "$_IC_START_LINE" ] || printf '%s\n' "$_IC_START_LINE"
  [ -z "$_IC_STAGED_LINE" ] || printf '%s\n' "$_IC_STAGED_LINE"
}

# Temporary files of one run — reply's rendered body, send's copy of --body —
# and the buffered output. One EXIT trap handles all of them: reply calls send
# in the same process, and a second `trap … EXIT` would replace the first.
# The last lines come after stderr too: under `2>&1 | tail -1` the staged line is
# the one left.
_ic_cleanup() {
  if [ -n "${_IC_OUT:-}" ]; then
    exec 1>&8 2>&9
    trap '' PIPE   # the reader may be gone; the work is done
    _ic_emit_out "$_IC_OUT" 2>/dev/null
    _ic_emit_file "$_IC_OUT.err" >&2 2>/dev/null
    _ic_last_lines 2>/dev/null
    rm -f "${_IC_REPLY_BODY:-}" "${_IC_BODY_COPY:-}" "$_IC_OUT" "$_IC_OUT.err"
  else
    _ic_last_lines 2>/dev/null
    rm -f "${_IC_REPLY_BODY:-}" "${_IC_BODY_COPY:-}"
  fi
}
trap _ic_cleanup EXIT

# Sanitize a user-supplied slug into a safe filename: lowercase, spaces→dash,
# keep [a-z0-9._-], collapse repeats, trim leading/trailing dashes.
_ic_sanitize_slug() {
  printf '%s' "$1" \
    | tr '[:upper:]' '[:lower:]' \
    | tr ' ' '-' \
    | tr -cd 'a-z0-9._-' \
    | sed -E 's/-+/-/g; s/^-+//; s/-+$//'
}

# _ic_no_flag <command> <word> <where it stands> <usage> — a flag in the place of a name
# is a flag, not a name: sanitized, `--help` became the letter `help`
# (tooling-false-signals, #5). Asked before anything is written.
_ic_no_flag() {
  case "$2" in -*) _ic_die "$1: unknown option '$2' where $3 goes — nothing written. $4" ;; esac
}

# _ic_brief_went_to_others <sender> <slug> <own identity> — the sender's letter
# under <slug> also lies in another agent's inbox or archive: one brief, several
# recipients. The store is shared, so every inbox is visible from here.
_ic_brief_went_to_others() {
  local store d f
  store="$(intercom_store_root)"
  for d in "$store"/*/; do
    d="${d%/}"
    case "${d##*/}" in _*|"$3") continue ;; esac
    for f in "$d/$2.md" "$d/_done/$2.md"; do
      [ -f "$f" ] && [ "$(intercom_fm_field "$f" from)" = "$1" ] && return 0
    done
  done
  return 1
}

# Comma-join a jq array field of this identity's registry entry.
_ic_reg_list() { intercom_registry_get "$1" "($2 // []) | join(\", \")"; }

cmd_identity() { intercom_identity; printf '\n'; }

cmd_store() { intercom_store_root; printf '\n'; }

cmd_whoami() {
  local id src names aliases desc remotes roles missing n mismatch
  id="$(intercom_identity)"
  src="$(intercom_identity_source)"
  printf '🪪 intercom whoami\n'
  printf '   identity:     %s   (from: %s)\n' "$id" "$src"
  if ! command -v jq >/dev/null 2>&1; then
    printf '   registry:     unavailable (jq not installed) — routing by canonical identity only\n'
    return 0
  fi
  if [ ! -f "$(intercom_registry_file "$id")" ]; then
    printf '   registration: ✗ NOT REGISTERED — run: intercom register --name '"'"'<how the user calls this project>'"'"' --describe '"'"'<one-liner>'"'"'\n'
    return 0
  fi
  names="$(_ic_reg_list "$id" .names)"
  aliases="$(_ic_reg_list "$id" .aliases)"
  desc="$(intercom_registry_get "$id" '.description // ""')"
  remotes="$(_ic_reg_list "$id" .remotes)"
  roles="$(_ic_reg_list "$id" .roles)"
  printf '   names:        %s\n' "${names:-(none)}"
  printf '   aliases:      %s\n' "${aliases:-(none)}"
  printf '   description:  %s\n' "${desc:-(none)}"
  [ -n "$roles" ] && printf '   roles:        %s\n' "$roles"
  printf '   remotes:      %s\n' "${remotes:-(none)}"
  n="$(intercom_pending_count "$id")"; [ -n "$n" ] || n=0
  printf '   inbox:        %s   (%s pending)\n' "$(intercom_inbox_dir "$id")" "$n"
  missing="$(intercom_registration_missing "$id")"
  if [ -z "$missing" ]; then
    # Deduplicated: `names` and `aliases` routinely contain an entry that folds
    # to the identity itself (a repo whose directory basename IS its slug), and
    # printing it three times in the one line that answers "what am I called?"
    # is the opposite of what the line is for. Fold via the shared helper — the
    # comparison rule has one home (_intercom_fold), and restating it here would
    # be a second copy of it.
    printf '   registration: ✓ complete — other agents can address you as: %s' "$id"
    _seen="$(_intercom_fold "$id")"
    _print_unique() {
      local raw folded
      raw="$1"
      [ -n "$raw" ] || return 0
      while IFS= read -r n; do
        [ -n "$n" ] || continue
        folded="$(_intercom_fold "$n")"
        case "
$_seen
" in *"
$folded
"*) continue ;; esac
        _seen="$_seen
$folded"
        printf ', %s' "$n"
      done <<<"$(printf '%s' "$raw" | tr ',' '\n' | sed 's/^ *//; s/ *$//')"
    }
    _print_unique "$names"
    _print_unique "$aliases"
    printf '\n'
  else
    printf '   registration: ⚠ INCOMPLETE — missing: %s\n' "$missing"
    printf '                 fix: intercom register --name '"'"'<name>'"'"' [--name '"'"'<another>'"'"'] --describe '"'"'<one-liner>'"'"'\n'
  fi
  mismatch="$(intercom_remote_mismatch "$id" 2>/dev/null || true)"
  if [ -n "$mismatch" ]; then
    printf '   remote:       ⚠ this clone (%s) is not confirmed for `%s` (registered: %s)\n' "$(intercom_remote_url)" "$id" "$mismatch"
    printf '                 same project → intercom register --same-project · different project → intercom identity <distinct-name>\n'
  fi
  _ic_print_unclaimed "$id" "   "
}

# Unclaimed inboxes addressed to one of this agent's names (see intercom_orphans_matching).
_ic_print_unclaimed() {
  local id="$1" indent="${2:-}" o n
  intercom_orphans_matching "$id" | while IFS= read -r o; do
    [ -n "$o" ] || continue
    n="$(intercom_inbox_count "$o")"; [ -n "$n" ] || n=0
    printf '%s📥 unclaimed inbox `%s` (%s message(s)) matches one of your names — claim it: intercom claim %s\n' "$indent" "$o" "$n" "$o"
  done
}

# _ic_need_store <command> — a store that is not there is not an empty one: said before
# the command looks, exit 6, nothing on stdout (`check --count`, `open-set --json` are read
# by code). One gate for every command, so none can take the silence of the store for an
# answer — `close` ended an intercom session on it with letters in the inbox
# (crystal vdm-store-unreachable).
_ic_need_store() {
  local why
  why="$(intercom_store_down "$(intercom_identity)")" || return 0
  {
    printf 'intercom: ✗ %s: not done — the letter store is unavailable: %s.\n' "$1" "$why"
    printf '   Nothing was read or written, so nothing is known: not that the inbox is empty, not that an agent is unknown,\n'
    printf '   not that this project is unregistered. Its volume may still be coming up: run the same command again in a minute.\n'
    printf '   Do not make the folder or move the store yourself.\n'
    if intercom_mail_session && ! intercom_stays_session; then
      printf '   This intercom session is not done: letters may wait there. Do not end it — no `vdx ai --close`. Try for up to ten\n'
      printf '   minutes; still unavailable — say so with the path above as your last message and leave the session open.\n'
    else
      printf '   Still unavailable then — tell the user: what was not done, and the path above.\n'
    fi
  } >&2
  exit 6
}

cmd_register() {
  command -v jq >/dev/null 2>&1 || _ic_die "register: nothing written — the directory is JSON and needs jq."
  intercom_register --explicit "$@" || exit 1
  local id missing
  id="$(intercom_identity)"
  printf 'registered: %s → %s\n' "$id" "$(intercom_inbox_dir "$id")"
  if command -v jq >/dev/null 2>&1; then
    printf '   names:       %s\n' "$(_ic_reg_list "$id" .names)"
    printf '   aliases:     %s\n' "$(_ic_reg_list "$id" .aliases)"
    printf '   description: %s\n' "$(intercom_registry_get "$id" '.description // ""')"
    missing="$(intercom_registration_missing "$id")"
    if [ -n "$missing" ]; then
      printf '   ⚠ still missing: %s — add with: intercom register --name '"'"'<name>'"'"' --describe '"'"'<one-liner>'"'"'\n' "$missing"
    fi
  fi
}

cmd_names() {
  local op="${1:-}"
  case "$op" in
    add|rm)
      shift
      intercom_names_edit "$op" "$@" || exit 1
      local id="$_INTERCOM_EDITED"
      printf 'names of %s: %s\n' "$id" "$(_ic_reg_list "$id" .names)"
      ;;
    ""|list)
      local id
      id="$(intercom_identity)"
      printf 'names of %s: %s\n' "$id" "$(_ic_reg_list "$id" .names)"
      ;;
    *)
      _ic_die "names: unknown op '$op'. Usage: intercom names [add|rm] [--for <identity>] <name>..."
      ;;
  esac
}

cmd_roles() {
  local op="${1:-}" id=""
  case "$op" in
    add|rm)
      shift
      intercom_roles_edit "$op" "$@" || exit 1
      id="$_INTERCOM_EDITED"
      ;;
    ""|list) ;;
    *) _ic_die "roles: unknown op '$op'. Usage: intercom roles [add|rm] [--for <identity>] <role>..." ;;
  esac
  [ -n "$id" ] || id="$(intercom_identity)"
  id="$(_intercom_fold "$id")"
  local roles
  roles="$(_ic_reg_list "$id" .roles)"
  printf 'roles of %s: %s\n' "$id" "${roles:-(none)}"
}

# `role <role> [--path]` — the one agent holding <role>, or with --path its
# checkout on this machine. The question a consumer asks before calling the
# access layer: a name or a path written into the caller instead would be a
# second copy of this answer, true on one machine.
cmd_role() {
  local role="" want_path=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --path) want_path=1; shift ;;
      -*)     _ic_die "role: unknown option '$1'. Usage: intercom role <role> [--path]" ;;
      *)      [ -z "$role" ] && role="$1"; shift ;;
    esac
  done
  [ -n "$role" ] || _ic_die "role: which role? Usage: intercom role <role> [--path]"
  command -v jq >/dev/null 2>&1 || _ic_die "role needs jq (registry is JSON)."
  _intercom_role_check "$role" || exit 1
  local holder rc
  holder="$(intercom_role_resolve "$role")"; rc=$?
  case "$rc" in
    2) printf 'intercom: ✗ no agent in the directory declares the role %s.\n' "$role" >&2
       printf '   The agent that holds it declares it: intercom register --role %s — or, from any session: intercom roles add --for <identity> %s\n' "$role" "$role" >&2
       exit 2 ;;
    3) printf 'intercom: ✗ several agents declare the role %s: %s — a role has one holder.\n' "$role" "$(printf '%s' "$holder" | paste -sd ',' - | sed 's/,/, /g')" >&2
       printf '   Drop it from all but one: intercom roles rm --for <identity> %s\n' "$role" >&2
       exit 3 ;;
  esac
  if [ "$want_path" -eq 0 ]; then
    printf '%s\n' "$holder"
    return 0
  fi
  local found
  found="$(intercom_checkouts "$holder" | sed -n 1p)"
  if [ -z "$found" ]; then
    printf 'intercom: ✗ `%s` holds the role %s, but none of its checkouts is on this machine: %s\n' \
      "$holder" "$role" "$(_ic_reg_list "$holder" "$_INTERCOM_JQ_PATHS abs_paths")" >&2
    exit 1
  fi
  printf '%s\n' "$found"
}

cmd_describe() {
  case "${1:-}" in
    ""|list)
      local id
      id="$(intercom_identity)"
      printf 'description of %s: %s\n' "$id" "$(intercom_registry_get "$id" '.description // ""')"
      ;;
    *)
      intercom_describe_edit "$@" || exit 1
      local id="$_INTERCOM_EDITED"
      printf 'description of %s: %s\n' "$id" "$(intercom_registry_get "$id" '.description // ""')"
      ;;
  esac
}

cmd_unregister() {
  intercom_unregister "$@" || exit 1
}

cmd_directory() {
  local verbose=0
  case "${1:-}" in -v|--verbose) verbose=1 ;; esac
  command -v jq >/dev/null 2>&1 || _ic_die "directory needs jq (registry is JSON)."
  local ids n total=0 id count line
  ids="$(intercom_registry_ids)"
  [ -n "$ids" ] && total="$(printf '%s\n' "$ids" | grep -c '.' 2>/dev/null || echo 0)"
  printf '📇 intercom directory — %s agent(s)   store: %s\n' "$total" "$(intercom_store_root)"
  [ "$total" -gt 0 ] || { printf '   (empty — every repo registers itself at session start or on `intercom check`)\n'; return 0; }
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    line="$(intercom_directory_line "$id")"
    count="$(intercom_pending_count "$id")"; [ -n "$count" ] || count=0
    if [ "$count" -gt 0 ]; then
      printf '%s   [📬 %s pending]\n' "$line" "$count"
    else
      printf '%s\n' "$line"
    fi
    if [ "$verbose" -eq 1 ]; then
      printf '      remotes: %s\n' "$(_ic_reg_list "$id" .remotes)"
      printf '      paths:   %s\n' "$(_ic_reg_list "$id" "$_INTERCOM_JQ_PATHS abs_paths")"
    fi
  done <<<"$ids"
  local orphans
  orphans="$(intercom_orphan_inboxes)"
  if [ -n "$orphans" ]; then
    printf '\n⚠ inboxes with NO registered agent (first-contact sends nobody has claimed — the recipient may live under another name):\n'
    while IFS= read -r id; do
      [ -n "$id" ] || continue
      count="$(intercom_inbox_count "$id")"; [ -n "$count" ] || count=0
      printf '  • %s   [%s pending]   → in that repo: intercom identity (if it differs, set intercom.identity or resend)\n' "$id" "$count"
    done <<<"$orphans"
  fi
  printf '\nAddress any agent by identity, alias or name: intercom send <name> <slug>. ⚠ unnamed = that repo has not yet registered how the user calls it.\n'
}

# _ic_limited <seconds> <command> [<arg>…] — another tool's stdout, for no longer than that:
# 0 it answered, 1 it failed, 124 stopped. The call has a process group of its own, so
# what it started goes with it: a child left holding the pipe would keep this waiting past
# the limit. Needs perl; the caller checks.
_ic_limited() {
  perl -e '
    my $limit = shift; my $pid = fork; exit 1 unless defined $pid;
    if (!$pid) { setpgrp(0, 0); exec { $ARGV[0] } @ARGV; exit 127 }
    setpgrp($pid, $pid);
    my $stop = sub { kill "KILL", -$pid; waitpid $pid, 0; exit 124 };
    $SIG{$_} = $stop for qw(ALRM INT TERM HUP);
    alarm $limit; waitpid $pid, 0; exit($? ? 1 : 0);
  ' "$@" 2>/dev/null </dev/null
}

# _ic_sync_cmd — the command that answers for the sync of the store; fails where there is
# none, or it is switched off: one machine, or nobody to ask.
_ic_sync_cmd() {
  local cmd="${VDM_INTERCOM_SYNC_CHECK:-}" gcfg="$HOME/.claude/vdm-plugins.json"
  command -v jq >/dev/null 2>&1 || return 1
  [ -n "$cmd" ] || [ ! -f "$gcfg" ] || cmd="$(jq -r '.intercom["sync-check"] // empty' "$gcfg" 2>/dev/null)"
  [ -n "$cmd" ] || cmd=syncthing-caught-up
  [ "$cmd" != off ] && command -v "$cmd" >/dev/null 2>&1 || return 1
  printf '%s' "$cmd"
}

# _ic_sync_ask <identity> [<letter>…] — what Syncthing is still bringing of those letters
# (intercom-take-race, DL #5), in two variables:
#   _IC_SYNC_COMING  "<path>TAB<epoch it was changed, or 0>TAB<machine>" a line, for each
#                    letter whose newer version is announced and not here yet
#   _IC_SYNC_OLD     why the whole inbox may be old, or nothing
# Asked of the letters by name, never of the folder: a folder is nearly always waiting for
# somebody's file. One call for all of them, 0.2 s. The agent's own directory entry goes
# with them, so an empty inbox has something to ask about. The command is the machines
# agent's, not this plugin's: none on PATH, one that hangs, fails or answers no JSON —
# nothing is said. What it cannot see is a mark its own machine has not announced.
_ic_sync_ask() {
  local id="$1" cmd out
  shift
  _IC_SYNC_COMING=""; _IC_SYNC_OLD=""
  command -v perl >/dev/null 2>&1 && cmd="$(_ic_sync_cmd)" || return 0
  out="$(_ic_limited "$_IC_SYNC_LIMIT" "$cmd" --json "$(intercom_store_root)/_registry/$id.json" "$@")"
  [ -n "$out" ] || return 0
  # `unknown` of a file is a file it has not indexed yet; of anything else — a folder
  # paused, in error, or a request that failed.
  out="$(printf '%s' "$out" | jq -r '
    def epoch: capture("^(?<d>[0-9-]{10}T[0-9:]{8})([.][0-9]+)?(?<z>Z|[+-][0-9]{2}:[0-9]{2})$")
      | (.d + "Z" | fromdateiso8601)
        - (if .z == "Z" then 0 else ((.z[1:3] | tonumber) * 3600 + (.z[4:6] | tonumber) * 60)
             * (if .z[0:1] == "-" then -1 else 1 end) end);
    (.paths // []) as $p | [$p[] | (.peers // [])[]] as $peers
    | (if .error or any($p[]; .verdict == "unknown" and .kind != "file") then "old\tdown"
       elif ($peers | length) > 0 and all($peers[]; .connected == false) then "old\talone"
       else empty end),
      ($p[] | select(.verdict == "incoming")
        | ["coming", .path, ((first((.modified // "") | epoch) // 0) | tostring), (.modifiedBy // "")] | @tsv)' 2>/dev/null)" || return 0
  case "$out" in
    *$'old\tdown'*)  _IC_SYNC_OLD="Syncthing cannot tell here (it does not answer, or the folder is paused or in error)" ;;
    *$'old\talone'*) _IC_SYNC_OLD="Syncthing here is connected to no other machine" ;;
  esac
  _IC_SYNC_COMING="$(printf '%s\n' "$out" | sed -n $'s/^coming\t//p')"
}
_IC_SYNC_COMING=""; _IC_SYNC_OLD=""
# Seconds that call may take: check is the first turn of every intercom session.
_IC_SYNC_LIMIT=5
# How long a newer version on its way holds a letter back, counted from when it was made
# on the other machine: longer than the arrivals measured (4–82 s), and an end — a letter
# somebody waits on must not hang on a sync that never finishes.
_IC_SYNC_HOLD_MIN=15

# _ic_sync_coming <letter> — is a newer version of it on its way? 1 no; 0 yes, with
#   _IC_SYNC_WHAT   that version, in words, and
#   _IC_SYNC_UNTIL  the time it holds the letter until; empty once that has passed, or when
#                   the time it was made is unknown or in the future.
_ic_sync_coming() {
  local p at by now
  _IC_SYNC_WHAT=""; _IC_SYNC_UNTIL=""
  while IFS=$'\t' read -r p at by; do
    [ "$p" = "$1" ] || continue
    if intercom_plain_name "$by"; then by="\`$by\`"; else by="another machine"; fi
    now="$(_intercom_now)"
    case "$at" in ''|*[!0-9]*) at=0 ;; esac
    if [ "$at" -gt 0 ]; then
      _IC_SYNC_WHAT="changed on $by at $(_intercom_iso_utc "$at")"
      [ "$at" -gt $((now + 60)) ] || [ $((at + _IC_SYNC_HOLD_MIN * 60)) -le "$now" ] \
        || _IC_SYNC_UNTIL="$(_intercom_iso_utc $((at + _IC_SYNC_HOLD_MIN * 60)))"
    else
      _IC_SYNC_WHAT="changed on $by"
    fi
    return 0
  done <<<"$_IC_SYNC_COMING"
  return 1
}

# _ic_sync_old_line <indent> — the inbox may be old: said once a call, with what to do.
_ic_sync_old_line() {
  [ -n "$_IC_SYNC_OLD" ] || return 0
  printf '%s⚠ %s: this inbox may be old — a letter taken or closed on another machine still looks open here, and a new one may be missing.\n' "$1" "$_IC_SYNC_OLD"
  printf '%s  Work as usual, except what cannot be undone (a payment, a letter to a person): that waits for the sync or for the user'"'"'s word. Name it in your outcome.\n' "$1"
}

# _ic_topic_keepers <words> — whose subject <words> is, by the access layer (`echelon hq
# --topic`): `<identity>TAB<its HQ, for a hand; else ->TAB<what matched>` a line. Silent on
# anything but an answer — no access layer, one without the flag, an error, nothing found,
# a call past its time: then the caller's text is what it was. The words go as one
# argument after `=`, so a leading dash is no option. A keeper the directory does not know
# is no address, and the path of the HQ's file is not repeated
# (letters-whose-topic-step, DL #1).
_ic_topic_keepers() {
  local holder path out line who hq what id
  local re='^([^ ]+)( \(рука ([^ )]+)\))? — (.+)$'
  holder="$(intercom_role_resolve access-layer 2>/dev/null)" || return 0
  path="$(intercom_checkouts "$holder" | sed -n 1p)"
  [ -n "$path" ] && [ -x "$path/bin/echelon" ] && command -v perl >/dev/null 2>&1 || return 0
  out="$(_ic_limited "$_IC_TOPIC_LIMIT" "$path/bin/echelon" hq "--topic=$1")" || return 0
  while IFS= read -r line; do
    [[ "$line" =~ $re ]] || continue
    who="${BASH_REMATCH[1]}"; hq="${BASH_REMATCH[3]}"; what="${BASH_REMATCH[4]}"
    case "$what" in *': /'*) what="${what%%: /*}" ;; *) continue ;; esac
    id="$(intercom_resolve_target "$who" 2>/dev/null)" || continue
    printf '%s\t%s\t%s\n' "$id" "${hq:--}" "$what"   # `read` folds two tabs into one
  done <<<"$out"
}
# Seconds one such call may take: it answers in 0.3, a loaded machine is ten times slower.
_IC_TOPIC_LIMIT=5

# _ic_print_keepers <words> <rows> — the keepers as the refusals of `resolve` and `send` list them.
_ic_print_keepers() {
  local id hq what self
  self="$(intercom_identity)"
  printf '   The access layer knows "%s" as a subject, and keeps it with:\n' "$1"
  while IFS=$'\t' read -r id hq what; do
    if [ "$id" = "$self" ]; then hq=" (this project)"; elif [ "$hq" = - ]; then hq=""; else hq=" ($hq is its HQ)"; fi
    printf '  • %s%s — %s\n' "$id" "$hq" "$what"
  done <<<"$2"
}

cmd_resolve() {
  local input="${1:-}"
  [ -n "$input" ] || _ic_die "resolve: missing <name>. Usage: intercom resolve <name>"
  local canon rc
  canon="$(intercom_resolve_target "$input")"; rc=$?
  case "$rc" in
    0)
      printf '%s\n' "$canon"
      ;;
    3)
      printf 'intercom: ✗ "%s" is ambiguous — several agents claim it:\n' "$input" >&2
      intercom_suggest "$input" >&2
      printf '   Address one by its identity, or fix the directory (intercom names rm --for <identity> %s).\n' "$(intercom_sq "$input")" >&2
      exit 3
      ;;
    *)
      printf 'intercom: ✗ no agent is registered as "%s".\n' "$input" >&2
      local sugg
      sugg="$(intercom_suggest "$input")"
      if [ -n "$sugg" ]; then
        printf '   Did you mean:\n%s\n' "$sugg" >&2
      else
        printf '   Nothing similar in the directory — see: intercom directory\n' >&2
      fi
      local keepers
      keepers="$(_ic_topic_keepers "$input")"
      [ -z "$keepers" ] || _ic_print_keepers "$input" "$keepers" >&2
      exit 2
      ;;
  esac
}

cmd_check() {
  local count_only=0 all=0
  case "${1:-}" in
    --count) count_only=1 ;;
    --all)   all=1 ;;
  esac
  intercom_register --implicit 2>/dev/null   # checking your inbox is the natural "I exist" moment
  local id n
  id="$(intercom_identity)"
  if [ "$count_only" -eq 1 ]; then
    intercom_pending_count "$id"
    return 0
  fi
  n="$(intercom_inbox_count "$id")"; [ -n "$n" ] || n=0
  if [ "$n" -eq 0 ]; then
    printf '📭 intercom: no pending messages for `%s`.\n' "$id"
    _ic_sync_ask "$id"
    _ic_sync_old_line "   "
    _ic_print_unclaimed "$id" "   "
    return 0
  fi
  _ic_print_unclaimed "$id" "   "
  # An intercom session gets its work list (intercom-work-list-and-deferral, DL #2):
  # what it was started or woken for first, every letter only with --all.
  if [ "$all" -eq 0 ] && intercom_mail_session; then
    _ic_stays_line
    _ic_work_list "$id" "$n"
    return 0
  fi
  local waiting left=""
  waiting="$(intercom_pending_count "$id")"
  [ "$waiting" -eq "$n" ] || left=", and $((n - waiting)) closed already, to clear"
  printf '📬 intercom: %s pending message(s) for `%s`%s\n   inbox: %s\n\n' "$waiting" "$id" "$left" "$(intercom_inbox_dir "$id")"
  _ic_stays_line
  local f hq=""
  local -a files=()
  while IFS= read -r f; do [ -z "$f" ] || files+=("$f"); done < <(intercom_inbox_list "$id")
  _ic_sync_ask "$id" "${files[@]}"
  [ -z "$_IC_SYNC_OLD" ] || { _ic_sync_old_line "   "; printf '\n'; }
  intercom_hq_session && hq=1
  _IC_MINE=""
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    _ic_check_entry "$f" "$id" "$hq"
  done < <(intercom_inbox_list "$id")
  # Last, below a list that may be long: what this session may not leave behind.
  _ic_mine_line "$_IC_MINE"
}

# _ic_stays_line — the owner may join an intercom session after its start line said
# nobody sits at it (intercom-session-stays, DL #5): said by check, where it is asked anew.
_ic_stays_line() {
  if intercom_stays_session; then
    printf '   👤 The user started or joined this intercom session (@vdx_stays): a question goes to them here, in a plain message, and close leaves the session waiting.\n\n'
  fi
}

# _ic_check_entry <letter> <identity> <hq: 1|""> — one letter of `check`: who wrote
# it, what it is to this session, and the command for it.
_ic_check_entry() {
  local f="$1" id="$2" hq="$3"
  local from created slug title prev taken deferred waits tstate ttopic tname trest tmins fstate fa fb fc owner_word mst mby mat mx my ask back
  from="$(intercom_fm_field "$f" from)"
  created="$(intercom_fm_field "$f" created)"
  slug="$(intercom_fm_field "$f" slug)"
  [ -n "$slug" ] || slug="$(basename "$f" .md)"
  title="$(grep -m1 '^# ' "$f" 2>/dev/null | sed 's/^# //')"
  [ -n "$title" ] || title="$slug"
  printf '  • %s\n    from: %s   created: %s\n    file: %s\n' \
    "$title" "${from:-?}" "${created:-?}" "$f"
  # Two files of one letter (intercom-take-race): closed already, or taken twice.
  local closed copies base
  closed="$(intercom_done_copy "$f")"
  if [ -n "$closed" ]; then
    printf '    🧹 closed already — %s. This file is a copy sync brought back: no work in it. Clear it: /vdm:intercom pickup %s\n\n' "$(_ic_closed_by "$closed")" "$(basename "$f" .md)"
    return 0
  fi
  _ic_earlier_lines "$f" "    "
  copies="$(intercom_letter_copies "$f")"
  taken="$(intercom_letter_mark "$f")"
  if [ -n "$copies" ]; then
    base="$(_intercom_letter_base "$f")"
    if [ "$(_ic_marks_of "$f" "$copies" | grep -c .)" -gt 1 ]; then
      printf '    ⚔ one letter, two marks — taken on two machines before sync met: %s. The earlier one keeps it.\n' \
        "$(_ic_marks_of "$f" "$copies" | paste -sd ';' - | sed 's/;/; /g')"
    else
      printf '    one letter in two files — Syncthing kept a second one of `%s`\n' "$base"
    fi
    if [ "${f##*/}" != "$base.md" ] && [ -f "${f%/*}/$base.md" ]; then
      printf '    nothing to do with this file: it goes when `%s` is closed\n\n' "$base"
      return 0
    fi
  fi
  # What an HQ session leaves alone (hq-session-active, DL #1). No pickup offered:
  # archived here, the note never reaches the session it was written for.
  if [ -n "$hq" ] && [ "$from" = "$id" ]; then
    local forsid fromsid otopic
    forsid="$(intercom_fm_field "$f" for-session)"; fromsid="$(intercom_fm_field "$f" from-session)"
    if _intercom_note_fields "$from" "$(intercom_fm_field "$f" session)" "$(intercom_fm_field "$f" ask)" "$id" "$forsid" "$fromsid"; then
      printf '    a note this project left for its next working session, not for this HQ session: leave it untaken\n\n'
      return 0
    fi
    if [ -n "$(intercom_fm_field "$f" owner-word)" ] && intercom_own_answer "$from" "$id" "$forsid" && [ "$fromsid" = "${CLAUDE_CODE_SESSION_ID:-}" ]; then
      printf '    the user'"'"'s word this session sent to the project'"'"'s intercom session, which had asked: leave it untaken\n\n'
      return 0
    fi
    # To another session of this project that is not there, and its author sees to it
    # (intercom-reply-own-project-session, DL #4). A holder of the letter is named below.
    if [ -n "$fromsid" ] && [ -z "$taken" ] && [ -z "$(_ic_letter_owner "$f")" ]; then
      otopic="$(_intercom_topic_clean "$(intercom_fm_field "$f" topic)")"
      if intercom_author_holds "$from" "$id" "$fromsid" "$forsid" "$otopic"; then
        if [ -n "$forsid" ]; then
          printf '    this session wrote it, for a session of this project that is gone: the next one takes it — leave it untaken\n\n'
        elif [ "$fromsid" = "${CLAUDE_CODE_SESSION_ID:-}" ]; then
          printf '    this session wrote it, for a focused session on «%s» that is not open: leave it untaken for that one\n\n' "$otopic"
        else
          printf '    for a focused session on «%s» that is not open; the session that wrote it is still there: leave it untaken\n\n' "$otopic"
        fi
        return 0
      fi
    fi
  fi
  # A question its project took back (intercom-ask-route-and-withdraw, DL #10): nothing in
  # it is to be put, and it goes with the letter that says so.
  ask="$(intercom_fm_field "$f" ask)"
  if [ -n "$ask" ] && back="$(intercom_withdrawn "$f")" && [ -z "$(_ic_letter_owner "$f")" ]; then
    printf '    🚫 taken back at %s by `%s`, who asked — %s. Do not put it to the user; already on their screen: one line that it is settled, and how\n' \
      "$(intercom_fm_field "$back" created)" "$from" "$(_ic_decided "$back")"
    printf '    pickup: /vdm:intercom pickup %s\n\n' "$(basename "$f" .md)"
    return 0
  fi
  # And what it takes: a note the last HQ session left for this one
  # (intercom-work-list-and-deferral, DL #9).
  if [ -n "$hq" ] && [ "$from" = "$id" ] && [ "$(intercom_fm_field "$f" session)" = hq ]; then
    printf '    a note the last HQ session of this project left for the next one — yours\n'
  fi
  if [ "$from" = "$id" ] && intercom_program_letter "$f"; then
    printf '    a program of this project wrote it, nobody sat at it: work, not a note. No answer goes back — done with it, pickup\n'
  fi
  local wake_at wkind=""
  wake_at="$(intercom_fm_field "$f" wake-at)"
  if [ -n "$wake_at" ]; then
    wkind="$(intercom_letter_kind "$f" "$id")"
    intercom_wake_here "$wake_at" "$(intercom_fm_field "$f" wake-on)" "$(intercom_fm_field "$f" standby-at)"
  fi
  deferred="$(intercom_fm_field "$f" deferred)"
  if [ -n "$deferred" ]; then
    printf '    deferred at %s — %s\n' "${deferred%% *}" "${deferred#* }"
    # What became of the question it waits on: put away with no answer, it would wait for
    # good (intercom-ask-route-and-withdraw, DL #11).
    case "${deferred#* }" in "the user's answer to "*)
      back="${deferred#* the user\'s answer to }"
      mx="$(intercom_find_letter "$back" | sed -n 1p)"
      [ -z "$mx" ] || mx="$(_ic_question_state "$mx")"
      [ -z "$mx" ] || printf '    ❓ that question: %s\n' "$mx" ;;
    esac
  fi
  # By its topic (intercom-focused-topic, DL #4): a letter on the topic of a
  # live focused session here is that session's, as a taken one is.
  IFS=$'\037' read -r tstate ttopic tname trest <<<"$(intercom_letter_topic "$f")"
  case "$tstate" in
    self) printf '    on this session'"'"'s topic «%s» — yours. Not on it after all? Give it back: /vdm:intercom topic %s --miss '"'"'<why>'"'"'\n' \
            "$ttopic" "$(basename "$f" .md)" ;;
    held) printf '    on the topic «%s» of the focused session %s, live here — leave it to that session\n' "$ttopic" "$tname" ;;
    away) IFS=$'\037' read -r _ tmins <<<"$trest"
          printf '    on the topic «%s» of a focused session on `%s`, active %s ago — not checked from here; leave it to that session\n' "$ttopic" "$tname" "$(_intercom_ago "$tmins")" ;;
    free) printf '    topic «%s» — no live focused session here is on it: an ordinary letter\n' "$ttopic" ;;
  esac
  # By the session it answers (intercom-hitl-via-initiator, DL #4).
  IFS=$'\037' read -r fstate fa fb fc <<<"$(intercom_letter_for "$f")"
  local fwhat="for"
  [ -z "$fstate" ] || ! intercom_is_answer "$f" || fwhat="the answer to a letter of"
  case "$fstate" in
    self) printf '    %s this session — yours\n' "$fwhat" ;;
    live) printf '    %s the session %s, live here — leave it to that session\n' "$fwhat" "$fa" ;;
    away) printf '    %s a session on `%s`, active %s ago — not checked from here; leave it to that session\n' "$fwhat" "$fa" "$(_intercom_ago "$fb")" ;;
    gone) printf '    %s a session that is gone — an ordinary letter\n' "$fwhat" ;;
  esac
  # A question for the owner, and the owner's word back (intercom-hitl-via-initiator, DL #5).
  local askgone=""
  [ "$fstate" = self ] || askgone=", and the session it went to is gone"
  if [ "$ask" = step ] && [ "$fstate" != live ] && [ "$fstate" != away ]; then
    if intercom_nobody_here; then
      printf '    👣 a step for the user%s. Nobody sits here: one line on their list at HQ with the step and its line (the access layer'"'"'s `hq <project root> --obligations`), then /vdm:intercom pickup %s --forwarded '"'"'<identity>/<slug of the letter there, or the file with the line>'"'"'\n' "$askgone" "$(basename "$f" .md)"
    else
      printf '    👣 a step for the user: tell them now, its line on a line of its own, ready to paste; nothing goes back — then /vdm:intercom pickup %s\n' "$(basename "$f" .md)"
    fi
  elif [ -n "$ask" ] && [ "$fstate" != live ] && [ "$fstate" != away ]; then
    if intercom_nobody_here; then
      printf '    ❓ a question for the user%s. Nobody sits here: one line on their list at HQ, naming this letter (the access layer'"'"'s `hq <project root> --obligations`), then /vdm:intercom pickup %s --forwarded '"'"'<identity>/<slug of the letter there, or the file with the line>'"'"'\n' "$askgone" "$(basename "$f" .md)"
    else
      printf '    ❓ a question for the user: put it to them now, as written, in a plain message, options too; then /vdm:intercom answer %s --word '"'"'<their words, verbatim>'"'"'\n' "$(basename "$f" .md)"
    fi
  fi
  back="$(intercom_fm_field "$f" withdraws)"
  if [ -z "$back" ]; then :
  elif intercom_withdraws "$f" >/dev/null; then
    printf '    🚫 takes back the question `%s` — %s. Do not put it to the user; already on their screen: one line that it is settled, and how. The pickup below puts both away\n' \
      "$back" "$(_ic_decided "$f")"
  else
    printf '    ⚠ says it takes back `%s`, but `%s` asked no such question here: it closes nothing\n' "$back" "$from"
  fi
  owner_word="$(intercom_fm_field "$f" owner-word)"
  [ -z "$owner_word" ] || _ic_word_line "$f" "$owner_word"
  if [ -n "$taken" ]; then
    # Checked against the sessions live here: a mark outlives its session
    # (intercom-taken-by-gone-session, DL #3).
    mst="$(intercom_mark_state "$taken")"; mby="${taken%% *}"; mat="$(intercom_mark_time "$taken")"
    case "$mst" in
      self)      printf '    taken by %s at %s — this session\n' "$mby" "$mat"
                 # A question this session put to the user is answered from here, whoever
                 # it was addressed to (intercom-ask-route-and-withdraw, Sidetrack #2).
                 mx=""; [ "$ask" = owner ] || mx="$(_ic_letter_owner "$f")"
                 [ -z "$mx" ] || printf '    ↩ no longer yours — it %s. Give it back before any work: /vdm:intercom release %s\n' \
                   "${mx#*$'\037'}" "$(basename "$f" .md)"
                 [ -n "$mx" ] || _IC_MINE="${_IC_MINE:+$_IC_MINE, }$(basename "$f" .md)" ;;
      gone)      printf '    taken by %s at %s — that session is gone: take it over with /vdm:intercom take %s --force\n' \
                   "$mby" "$mat" "$(basename "$f" .md)" ;;
      unchecked) printf '    taken by %s at %s — not checked from here; leave it to that session\n' "$mby" "$mat" ;;
      # A mark with no session id, and no session by its name here: one resumed
      # since carries another name (intercom-session-by-id, DL #3).
      unsure)    printf '    taken by %s at %s — no live session by that name here, and the mark carries no session id: a session resumed since goes by another name. Not checked from here: look at its transcript before taking the letter over\n' "$mby" "$mat" ;;
      away*)     IFS=$'\037' read -r _ mx my <<<"$mst"
                 printf '    taken by %s at %s — that session is on `%s`, active %s ago; leave it to that session\n' "$mby" "$mat" "$mx" "$(_intercom_ago "$my")" ;;
      *)         mx="${mst#live}"; mx="${mx#$'\037'}"
                 if [ -n "$mx" ] && [ "$mby" != "${mby%%/*}/$mx" ]; then
                   printf '    taken by %s at %s — live here as %s; leave it to that session\n' "$mby" "$mat" "$mx"
                 else
                   printf '    taken by %s at %s — leave it to that session\n' "$mby" "$mat"
                 fi ;;
    esac
  elif [ -n "$deferred" ]; then
    printf '    when the wait is over: /vdm:intercom take %s\n' "$(basename "$f" .md)"
  elif [ "$tstate" = held ] || [ "$tstate" = away ] || [ "$fstate" = live ] || [ "$fstate" = away ] || [ "$wkind" = elsewhere ]; then
    :
  else
    # The mark from the other machine arrives about a minute after it is set,
    # so this list can be older than the letter's state. Field case (echelon,
    # 2026-10-21): a session read the list, worked a letter later without
    # `take`, and learned at `reply` that a session on the other machine had
    # taken it — two works, six Syncthing conflicts. `take` refuses a letter
    # whose mark has arrived, and one whose newer version is announced and not here
    # yet; a mark not announced either, intercom-midturn.sh names when it comes.
    if ! _ic_sync_coming "$f"; then
      printf '    take before work: /vdm:intercom take %s\n' "$(basename "$f" .md)"
    elif [ -n "$_IC_SYNC_UNTIL" ]; then
      printf '    ⏳ not work yet: a newer version of this letter is on its way here, %s — taken or closed there, or its text added to. The other letters first, then: /vdm:intercom take %s\n' \
        "$_IC_SYNC_WHAT" "$(basename "$f" .md)"
    else
      printf '    ⏳ a newer version of this letter, %s, has not arrived and is waited for no longer: it may be taken or closed there. Take before work, and mind the warning: /vdm:intercom take %s\n' \
        "$_IC_SYNC_WHAT" "$(basename "$f" .md)"
    fi
  fi
  # A relay letter is only half a message without what it continues, and the
  # chain is derived here rather than written into the letter so that picking
  # a link up (inbox → _done/) cannot make a stored path lie.
  prev="$(intercom_fm_field "$f" reply-to)"
  if [ -n "$prev" ]; then
    printf '    continues:\n'
    _ic_print_chain "$prev" "      "
  fi
  # pickup finds a letter by its file name, and a file name is not always the
  # envelope's slug: two letters given one name on two machines leave
  # Syncthing's copy of the second, `<slug>.sync-conflict-…`, carrying the
  # same envelope. Offered the envelope's slug, pickup finds the first
  # letter, or nothing once that is archived, and the copy stays for good.
  case "${f##*/}" in
    *.sync-conflict-*) [ -n "$copies" ] || \
      printf '    a second letter that got the name `%s` on another machine — Syncthing kept it under its own name\n' "$slug" ;;
  esac
  # A letter for a time (DL #10): when it is due, or since when.
  if [ -n "$wake_at" ]; then
    if [ "$wkind" = scheduled ]; then
      printf '    ⏰ for %s — nobody'"'"'s until then\n' "$wake_at"
    elif [ "$wkind" = elsewhere ]; then
      printf '    ⏰ due since %s, for %s, not this machine: leave it to that one; untaken there, it is work here from %s\n' \
        "$wake_at" "$(_ic_on_name "$f")" "$_IC_WAKE_HERE"
    else
      printf '    ⏰ due since %s — waited on\n' "$wake_at"
    fi
    [ "$wkind" != urgent ] || _ic_standby_lines "$f" "$id" "    "
    _ic_missed_lines "$(intercom_fm_field "$f" done-by)" "$(intercom_fm_field "$f" if-missed)" "    "
  fi
  # What of its sender's work waits on it (intercom-work-list-and-deferral, DL #2).
  waits="$(intercom_fm_field "$f" waits)"
  [ -z "$waits" ] || printf '    ⏱ waited on: %s\n' "$waits"
  printf '    pickup: /vdm:intercom pickup %s\n\n' "$(basename "$f" .md)"
}

# _ic_earlier_lines <letter> <indent> — the letter was closed once and came back with new
# text (letter-back-after-archive, DL #1): what closed it, and the line that shows what
# was added. Silent for any other.
_ic_earlier_lines() {
  local old
  old="$(intercom_done_earlier "$1")"
  [ -n "$old" ] || return 0
  printf '%s🔁 came back with new text: an earlier text of this letter was closed — %s. What it asked is done;\n' "$2" "$(_ic_closed_by "$old")"
  printf '%s   the work is what was added since, and it is written nowhere else: diff %s %s\n' "$2" "$(intercom_sq "$old")" "$(intercom_sq "$1")"
}

# _ic_on_name <letter> — the machine it names, as printed: an envelope may be written
# by hand, and a line for the assistant carries a plain name or none.
_ic_on_name() {
  local on
  on="$(intercom_fm_field "$1" wake-on)"
  if intercom_plain_name "$on"; then printf '`%s`' "$on"; else printf 'another machine'; fi
}

# _ic_standby_lines <letter> <identity> <indent> — work here only because nobody took
# it on the machine it names (DL #11): what can be done anywhere is done here, and
# what needs that machine is passed on to it by a letter for a later time, so the
# work never waits on a machine that sleeps with nobody watching.
_ic_standby_lines() {
  local on slug
  intercom_wake_here "$(intercom_fm_field "$1" wake-at)" "$(intercom_fm_field "$1" wake-on)" "$(intercom_fm_field "$1" standby-at)"
  [ -n "$_IC_ELSEWHERE" ] || return 0
  on="$(intercom_fm_field "$1" wake-on)"; slug="$(basename "$1" .md)"
  printf '%s⚠ written for %s, not this machine: nobody there took it by %s, so it is work here too.\n' "$3" "$(_ic_on_name "$1")" "$_IC_WAKE_HERE"
  intercom_plain_name "$on" && intercom_plain_name "$slug" || return 0
  printf '%s  What needs that machine you do not try here: pass it on, its own --done-by and --if-missed with it, then pickup this one —\n' "$3"
  printf '%s  intercom send %s %s-later --at <YYYY-MM-DDTHH:MMZ> --on %s --reply-to %s/%s --body <file>\n' "$3" "$2" "$slug" "$on" "$2" "$slug"
}

# _ic_marks_of <letter> <copies> — each mark on the files of one letter, earliest
# first: "<who> at <time>".
_ic_marks_of() {
  local f m
  while IFS= read -r f; do
    m="$(intercom_fm_field "$f" taken)"
    [ -z "$m" ] || printf '%s\t%s at %s\n' "$m" "$(_ic_mark_who "$m")" "$(intercom_mark_time "$m")"
  done <<<"$1"$'\n'"$2" | awk -F '\t' '{ n = split($1, w, " "); print w[n] "\t" $0 }' | LC_ALL=C sort -u | cut -f3
}

# _ic_passed_line <letter> <its owner, as _ic_letter_owner prints it> — a letter this
# session took that is another's now, with the command that gives it back.
_ic_passed_line() {
  local slug
  slug="$(basename "$1" .md)"
  printf '     • `%s` %s: intercom release %s' "$slug" "${2#*$'\037'}" "$slug"
}

# _ic_mine_line <slugs> — the letters this session took and has not closed, said once: a
# mark outlives its session, and the next one reads «taken by a session that is gone»
# with no word of why it lies there (wrap-skill, Sidetrack #5).
_ic_mine_line() {
  [ -z "$1" ] || printf '✋ Taken by this session: %s — reply or pickup each, or release it with a note.\n\n' "$1"
}

# _ic_work_list <identity> <letters in the inbox> — `check` in an intercom session
# (intercom-work-list-and-deferral, DL #2). The owner, 2026-12-01: «зачем мы раз за
# разом трогаем сообщения которые ждут чего-то». Measured that day: an intercom
# session of the access layer was listed some 60 letters, 24 thousand characters,
# at every start, and one spent half a minute grepping its own listing for the two
# it was started for. So the letters its sender's work waits on come first — what
# the session was started or woken for — then the open ones, each in full; the
# rest of the inbox is one count line, and `check --all` lists every letter.
_ic_work_list() {
  local id="$1" total="$2" kind f k c rest="" set_aside="" n_aside=0 mine="" passed="" residue=""
  local -a urg=() opn=()
  while IFS=$'\t' read -r kind _ f; do
    [ -n "$f" ] || continue
    case "$kind" in
      urgent) urg+=("$f") ;;
      open)   opn+=("$f") ;;
      mine)   k="$(_ic_letter_owner "$f")"
              if [ -n "$k" ]; then passed="${passed}$(_ic_passed_line "$f" "$k")"$'\n'
              else mine="${mine:+$mine, }$(basename "$f" .md)"; fi ;;
      residue) residue="${residue}   /vdm:intercom pickup $(basename "$f" .md)"$'\n' ;;
      *)      rest="${rest}${kind}"$'\n'; n_aside=$((n_aside + 1)) ;;
    esac
  done < <(intercom_inbox_kinds "$id")
  printf '📬 intercom: the work list of this intercom session — %s open of %s letter(s) in the inbox of `%s`\n   inbox: %s\n\n' \
    "$(( ${#urg[@]} + ${#opn[@]} ))" "$total" "$id" "$(intercom_inbox_dir "$id")"
  _ic_sync_ask "$id" ${urg[@]+"${urg[@]}"} ${opn[@]+"${opn[@]}"}
  [ -z "$_IC_SYNC_OLD" ] || { _ic_sync_old_line "   "; printf '\n'; }
  if [ "${#urg[@]}" -gt 0 ]; then
    printf '⏱ Waited on — its sender'"'"'s work stops until it is answered; what this session was started or woken for (%s):\n\n' "${#urg[@]}"
    for f in "${urg[@]}"; do _ic_check_entry "$f" "$id" ""; done
  fi
  if [ "${#opn[@]}" -gt 0 ]; then
    printf '📨 Open — nobody waits on it; take it after those (%s):\n\n' "${#opn[@]}"
    for f in "${opn[@]}"; do _ic_check_entry "$f" "$id" ""; done
  fi
  _ic_mine_line "$mine"
  [ -z "$passed" ] || printf '↩ Taken by this session, another'"'"'s now — do no work on it, give each back:\n%s\n' "$passed"
  [ -z "$residue" ] || printf '🧹 Closed already — copies sync brought back, no work in them; clear each:\n%s\n' "$residue"
  if [ "$n_aside" -gt 0 ]; then
    for k in copy scheduled elsewhere deferred step answer topic withdrawn note taken left; do
      c="$(printf '%s' "$rest" | grep -cx "$k")"
      [ "$c" -eq 0 ] || set_aside="${set_aside:+$set_aside, }$(intercom_kind_label "$k" "$c")"
    done
    printf '⋯ Not for this session to take now (%s): %s. Every letter: /vdm:intercom check --all\n' "$n_aside" "$set_aside"
  fi
  if [ $(( ${#urg[@]} + ${#opn[@]} )) -eq 0 ]; then
    printf '\n   Nothing open here. Once what you took is handled: /vdm:intercom close\n'
  fi
}

# `open-set [--json] [<agent>]` — the open set of an inbox, for code that wakes an
# intercom session (intercom-work-list-and-deferral, DL #3): the owner, 2026-12-01,
# «будильник echelon будит сессию intercom только на открытые письма и берёт их
# список у intercom одной командой». The letters close would not let the session
# leave untaken, waited-on ones first, each oldest first. Taken ones are not in it,
# this session's included: a wake is for a letter nobody has. Plain: one slug per
# line. --json: one object, the letters in that order and a count of the rest by kind.
cmd_open_set() {
  local json=0 agent="" id kind f n=0 k
  local usage='Usage: intercom open-set [--json] [<agent>]'
  while [ $# -gt 0 ]; do
    case "$1" in
      --json) json=1; shift ;;
      -*)     _ic_die "open-set: unknown option '$1'. $usage" 2 ;;
      *)      [ -z "$agent" ] || _ic_die "open-set: one agent at most. $usage" 2
              agent="$1"; shift ;;
    esac
  done
  if [ -n "$agent" ]; then
    id="$(intercom_resolve_target "$agent" 2>/dev/null)" || _ic_die "open-set: \"$agent\" does not resolve to exactly one registered agent — /vdm:intercom resolve \"$agent\" names the nearest." 2
  else
    id="$(intercom_identity)"
  fi
  if [ "$json" -eq 0 ]; then
    while IFS=$'\t' read -r kind _ f; do
      case "$kind" in urgent|open) printf '%s\n' "$(basename "$f" .md)" ;; esac
    done < <(intercom_inbox_kinds "$id")
    return 0
  fi
  command -v jq >/dev/null 2>&1 || _ic_die "open-set: --json needs jq." 1
  # A letter for a time is listed again under `dated`, whatever its kind
  # (crystal intercom-dated-letter-if-missed): after `take` its deed is still due,
  # and one taken by a session that died stays `left` — not open again, since a
  # second session would do a payment twice (the owner, 2026-12-04) — so the clock
  # that tells a deed not done needs every one of them, not the open ones only.
  # Its own fields are read only where `wake-at:` is: this runs per letter.
  local wa im db tk on sb
  intercom_inbox_kinds "$id" | while IFS=$'\t' read -r kind _ f; do
    [ -n "$f" ] || continue
    wa="$(intercom_fm_field "$f" wake-at)"; im=""; db=""; tk=""; on=""; sb=""
    if [ -n "$wa" ]; then
      im="$(intercom_fm_field "$f" if-missed)"; db="$(intercom_fm_field "$f" done-by)"; tk="$(intercom_fm_field "$f" taken)"
      on="$(intercom_fm_field "$f" wake-on)"; [ -z "$on" ] || sb="$(intercom_fm_field "$f" standby-at)"
    fi
    jq -cn --arg kind "$kind" --arg file "$f" --arg slug "$(basename "$f" .md)" \
      --arg from "$(intercom_fm_field "$f" from)" --arg created "$(intercom_fm_field "$f" created)" \
      --arg waits "$(intercom_fm_field "$f" waits)" --arg fs "$(intercom_fm_field "$f" from-session)" \
      --arg rt "$(intercom_fm_field "$f" reply-to)" --arg title "$(grep -m1 '^# ' "$f" 2>/dev/null | sed 's/^# //')" \
      --arg wa "$wa" --arg im "$im" --arg db "$db" --arg tk "$tk" --arg on "$on" --arg sb "$sb" \
      '{kind: $kind, slug: $slug, file: $file, from: $from, created: $created, title: $title,
        waits: $waits, from_session: $fs, reply_to: $rt, wake_at: $wa,
        if_missed: $im, done_by: $db, taken: $tk, wake_on: $on, standby_at: $sb}'
  done | jq -cs --arg id "$id" --arg inbox "$(intercom_inbox_dir "$id")" \
              --arg now "$(_intercom_iso_utc "$(_intercom_now)")" '
    def nul: if . == "" then null else . end;
    { identity: $id, inbox: $inbox,
      open: [ .[] | select(.kind == "urgent" or .kind == "open")
              | {slug, file, from, created, title, urgent: (.kind == "urgent"),
                 waits: (.waits | nul), from_session: (.from_session | nul),
                 reply_to: (.reply_to | nul), wake_at: (.wake_at | nul),
                 if_missed: (.if_missed | nul), done_by: (.done_by | nul),
                 wake_on: (.wake_on | nul), standby_at: (.standby_at | nul)} ],
      set_aside: (map(select(.kind != "urgent" and .kind != "open")) | group_by(.kind)
                  | map({key: .[0].kind, value: length}) | from_entries),
      dated: ([ .[] | select(.wake_at != "")
                | {slug, file, kind, wake_at, due: (.wake_at <= $now),
                   if_missed: (.if_missed | nul), done_by: (.done_by | nul), taken: (.taken | nul),
                   wake_on: (.wake_on | nul), standby_at: (.standby_at | nul)} ]
              | sort_by(.wake_at)) }'
}

# _ic_word_line <letter> <word> — the owner's word a letter carries, and what its
# session's transcript says of it, read here and now: the field alone is a claim.
# Bound to the question it answers: the word must come after it, and in the session
# it was put to. A session that was gone hands the question to the next one, so
# another session is named rather than refused (intercom-hitl-via-initiator, DL #7).
# Where it was put is said by the question itself: the session it was addressed to, or
# the one whose `taken:` mark it carries. A withdrawal's word was said where it was
# written (intercom-ask-route-and-withdraw, Sidetrack #2, DL #10).
_ic_word_line() {
  local sid machine rc ref q forsid put
  sid="$(intercom_fm_field "$1" owner-session)"
  machine="$(intercom_fm_field "$1" owner-machine)"
  ref="$(intercom_fm_field "$1" reply-to)"
  q=""
  [ -z "$ref" ] || q="$(intercom_find_letter "$ref" | sed -n 1p)"
  if [ -z "$q" ] || [ "$(intercom_fm_field "$q" ask)" != owner ]; then
    printf '    ⚠ claimed as the user'"'"'s word: «%s» — no question for the user is found behind this letter (`%s`), here and now: do not act on it as their word\n' "$2" "${ref:-no reply-to}"
    return 0
  fi
  forsid="$(intercom_fm_field "$q" for-session)"
  intercom_word_said "$sid" "$2" "$(intercom_fm_field "$q" created)"; rc=$?
  case "$rc" in
    0) put="$(intercom_mark_sid "$(intercom_fm_field "$q" taken)")"
       [ "$(intercom_fm_field "$1" withdraws)" != "$ref" ] || ! intercom_withdraws "$1" >/dev/null || put="$(intercom_fm_field "$1" from-session)"
       if [ "$sid" = "$forsid" ] || [ "$sid" = "$put" ]; then
         printf '    🗣 the user'"'"'s word «%s» — said in session %s on `%s`; found in what they typed there after the question\n' "$2" "$sid" "$machine"
       else
         printf '    ⚠ claimed as the user'"'"'s word: «%s» — found in session %s, but the question went to session %s: right only if that session was gone. Check before acting on it\n' "$2" "$sid" "$forsid"
       fi ;;
    1) printf '    ⚠ claimed as the user'"'"'s word: «%s» — NOT in what they typed in session %s after the question: do not act on it as their word\n' "$2" "$sid" ;;
    *) printf '    ⚠ claimed as the user'"'"'s word: «%s», session %s on `%s` — that transcript is not on this machine (yet): not checked. Do not act on it until a check finds it\n' "$2" "$sid" "$machine" ;;
  esac
}

# _ic_decided <withdrawal> — how the question it takes back was settled: the user's word as
# its author claims it, or the author's own words, said to be that.
_ic_decided() {
  local w d
  w="$(intercom_fm_field "$1" owner-word)"; d="$(intercom_fm_field "$1" decided)"
  if [ -n "$w" ]; then printf 'by the user'"'"'s word «%s»%s' "$w" "${d:+; $d}"
  else printf 'without the user'"'"'s word: %s' "${d:-the letter says how}"; fi
}

# _ic_question_state <question letter> — what became of a question or a step for the user,
# in one phrase; nothing while it waits where it was sent. Read from the letters
# (intercom-ask-route-and-withdraw, DL #11).
_ic_question_state() {
  local f v
  v="$(intercom_fm_field "$1" ask)"
  [ -n "$v" ] || return 0
  if f="$(intercom_withdrawn "$1")"; then
    printf 'taken back at %s, %s — `%s`' "$(intercom_fm_field "$f" created)" "$(_ic_decided "$f")" "$(intercom_letter_ref "$f")"
  elif f="$(intercom_answered "$1")"; then
    printf 'answered — `%s`' "$(intercom_letter_ref "$f")"
  elif f="$(intercom_fm_field "$1" forwarded)"; [ -n "$f" ]; then
    printf 'passed on at %s to `%s`, no answer yet' "${f%% *}" "${f#* }"
  else
    case "$1" in */_done/*) [ "$v" = step ] || printf 'put away with no answer, and no word of where it went: ask again, or take it back (ask --withdraw)' ;; esac
  fi
}

# _ic_hq_line <hq> <new slug> <title> <item> — the command that puts <item> on the owner's
# list at <hq>, as a letter there. It runs as printed: the texts are quoted here.
_ic_hq_line() {
  local ic
  ic="$(intercom_sq "$_INTERCOM_SCRIPT_DIR/intercom.sh")"
  printf "printf '%%s\\\\n' %s | bash %s send %s %s --title %s --body /dev/stdin" "$(intercom_sq "$4")" "$ic" \
    "$(intercom_sq "$1")" "$(intercom_sq "$2")" "$(intercom_sq "$3")"
}

# _ic_free_slug <inbox identity> <slug> — <slug>, or <slug>-2, -3 … : the first one free
# in that inbox and its archive.
_ic_free_slug() {
  local in s="$2" n=2
  in="$(intercom_inbox_dir "$1")"
  while [ -e "$in/$s.md" ] || [ -e "$in/_done/$s.md" ]; do s="$2-$n"; n=$((n + 1)); done
  printf '%s' "$s"
}

# _ic_hq_way <letter ref> [<ask|step> <item> [archived]] — where a question or a step for
# the owner goes when no session of theirs can put it, and the line that does it:
# <item> into a letter to that HQ, and the letter here released with a note `close`
# counts as left for them — only once the first has gone. Printed, not run: the owner
# reads it at HQ, with what the session knows added. No <item>: the way alone.
_ic_hq_way() {
  local what="the question the owner has to answer" here="" id hq slug name new title note free=""
  [ "${2:-}" != step ] || what="the step below, its line too"
  ! intercom_stays_session || here="The user joined this intercom session"
  ! intercom_hq_session || here="You are the HQ session"
  if [ -n "$here" ]; then
    printf '   %s and the user sits here: put it to them in this session, in words, with your\n' "$here"
    printf '   recommendation, and go on with `%s` by what they decide.\n' "$1"
    return 0
  fi
  # Its own HQ: a letter there would be a letter to itself (intercom-ask-route-and-withdraw, DL #4).
  id="$(intercom_identity)"; hq="$(_ic_own_hq)"; slug="${1##*/}"
  if [ "${2:-}" = step ]; then name=step; title="A step for the user: $slug"; else name=ask; title="Question for the user: $slug"; fi
  note="for the user: ${3:-}"
  [ -z "${3:-}" ] || [ -n "${4:-}" ] || free="bash $(intercom_sq "$_INTERCOM_SCRIPT_DIR/intercom.sh") release $(intercom_sq "$slug") --note"
  if [ "$hq" = "$id" ]; then
    printf '   Put it to the owner instead: the HQ that keeps their list is this project, `%s`, so no letter —\n' "$id"
    printf '   one line on their list at HQ, in the file where this project keeps it, naming `%s`, with %s.\n' "$1" "$what"
    [ -z "$free" ] || printf '   Then release the letter, so that close counts it as left for them:\n     %s %s\n' "$free" "$(intercom_sq "$note")"
    printf '   Then take your next letter.\n'
    return 0
  fi
  printf '   Put it to the owner instead: one line on their list at HQ — the access layer'"'"'s `hq <project root>\n'
  printf '   --obligations` names the HQ (the access layer: intercom role access-layer) — a new letter there, naming\n'
  printf '   `%s`, with %s. Then take your next letter.\n' "$1" "$what"
  if [ -n "$hq" ] && [ -n "${3:-}" ]; then
    new="$(_ic_free_slug "$hq" "$slug-$name")"
    [ -z "$free" ] || free=" && $free $(intercom_sq "$note — on their list at $hq, $hq/$new")"
    printf '   That HQ is `%s`. Run this, the item worded for a reader who knows nothing of it:\n     %s%s\n' "$hq" \
      "$(_ic_hq_line "$hq" "$new" "$title" "- [ ] the user — $3 (the letter $1 waits on it)")" "$free"
  elif [ -n "$free" ]; then
    printf '   Once it is there, release the letter, so that close counts it as left for them:\n     %s %s\n' "$free" "$(intercom_sq "$note")"
  fi
}

_ic_print_chain() {
  # <ref> <indent> — one line per hop, oldest last. Nothing is printed for a
  # letter that starts no chain.
  local ref="${1:-}" pad="${2:-}" n=0 r path title state
  [ -n "$ref" ] || return 0
  while IFS="$(printf '\t')" read -r r path title; do
    [ -n "$r" ] || continue
    n=$((n + 1))
    if [ -n "$path" ]; then
      printf '%s↩ %s — %s\n%s   %s\n' "$pad" "$r" "$title" "$pad" "$path"
      state="$(_ic_question_state "$path")"
      [ -z "$state" ] || printf '%s   ❓ %s\n' "$pad" "$state"
    else
      printf '%s↩ %s %s\n' "$pad" "$r" "$title"
    fi
  done < <(intercom_chain "$ref")
  [ "$n" -gt 0 ]
}

cmd_chain() {
  local input="${1:-}"
  [ -n "$input" ] || _ic_die "chain: missing <slug>. Usage: intercom chain <slug | identity/slug>"
  local n path ref prev
  n="$(intercom_find_letter "$input" | wc -l | tr -d ' ')"
  if [ "$n" -eq 0 ]; then
    printf 'intercom: ✗ no letter matches "%s".\n' "$input" >&2
    printf '   A reference is `<identity>/<slug>`, or a bare `<slug>` when it is unique.\n' >&2
    exit 2
  fi
  if [ "$n" -gt 1 ]; then
    printf 'intercom: ✗ "%s" is ambiguous — %s letters carry that slug:\n' "$input" "$n" >&2
    intercom_find_letter "$input" | while IFS= read -r p; do
      printf '     %s\n' "$(intercom_letter_ref "$p")"
    done >&2
    exit 3
  fi
  path="$(intercom_find_letter "$input" | sed -n 1p)"
  ref="$(intercom_letter_ref "$path")"
  printf '%s — %s\n   %s\n' "$ref" "$(grep -m1 '^# ' "$path" 2>/dev/null | sed 's/^# //')" "$path"
  prev="$(_ic_question_state "$path")"
  [ -z "$prev" ] || printf '   ❓ %s\n' "$prev"
  prev="$(intercom_fm_field "$path" reply-to)"
  if [ -z "$prev" ]; then
    printf '   (starts the chain — no reply-to)\n'
    return 0
  fi
  _ic_print_chain "$prev" "   "
}

# The first line of the template's placeholder comment. The one place that
# knows it — a sender using --body never has to.
_IC_PLACEHOLDER_MARK='<!-- Write the brief below.'

# _ic_splice_body <rendered> <body-file> — replace the placeholder comment in
# <rendered> with the file's bytes, then prove it: the slice of the result where
# the body went must compare equal to the file. The body never passes through
# the token substitution above, so `{{TITLE}}`, `&` or `\` in it stay as written.
_ic_splice_body() {
  local rendered="$1" body="$2" start end offset len out="$1.body"
  start="$(grep -n -m1 -F "$_IC_PLACEHOLDER_MARK" "$rendered" | cut -d: -f1)"
  if [ -z "$start" ]; then
    printf 'intercom: send: the letter template has no placeholder to put the body in — not sending.\n' >&2
    return 1
  fi
  end="$(awk -v s="$start" 'NR >= s && /-->/ { print NR; exit }' "$rendered")"
  if [ -z "$end" ]; then
    printf 'intercom: send: the template placeholder is never closed — not sending.\n' >&2
    return 1
  fi
  head -n $((start - 1)) "$rendered" > "$out"
  offset="$(wc -c < "$out" | tr -d ' ')"
  cat "$body" >> "$out"
  tail -n +$((end + 1)) "$rendered" >> "$out"
  len="$(wc -c < "$body" | tr -d ' ')"
  if ! tail -c +$((offset + 1)) "$out" | head -c "$len" | cmp -s - "$body"; then
    rm -f "$out"
    printf 'intercom: send: the written body differs from %s — not sending.\n' "$body" >&2
    return 1
  fi
  mv -f "$out" "$rendered"
}

cmd_send() {
  local to="" slug="" title="" title_given=0 from_agent="" first_contact=0 deliver_to="" reply_to=""
  local body_file="" body_set=0 topic="" topic_set=0 waits="" waits_set=0 at="" at_set=0
  local done_by="" done_by_set=0 if_missed="" if_missed_set=0 on="" on_set=0 standby="" for_key="" for_set=0 program=0
  local usage="Usage: intercom send <target> <slug> [--title T] [--from-agent A] [--reply-to <ref>] [--body <file>] [--topic '<topic>'] [--for-session <id>] [--from-program] [--waits '<what of yours waits on it>'] [--at <YYYY-MM-DDTHH:MMZ> [--on <machine>] [--done-by <time|span>] [--if-missed owner]] [--to <identity>] [--first-contact]"
  to="${1:-}"; [ $# -gt 0 ] && shift
  slug="${1:-}"; [ $# -gt 0 ] && shift
  # An agent whose name does begin with a dash is addressed by its identity.
  _ic_no_flag send "$to" "<target>" "$usage"
  _ic_no_flag send "$slug" "the letter's <slug>" "$usage"
  while [ $# -gt 0 ]; do
    case "$1" in
      --title|--from-agent|--to|--reply-to|--body|--topic|--for-session|--waits|--at|--on|--done-by|--if-missed)
                        _intercom_need_value "$1" $# || exit 2 ;;
    esac
    case "$1" in
      --at)             at="$2"; at_set=1; shift 2 ;;
      --at=*)           at="${1#--at=}"; at_set=1; shift ;;
      --on)             on="$2"; on_set=1; shift 2 ;;
      --on=*)           on="${1#--on=}"; on_set=1; shift ;;
      --done-by)        done_by="$2"; done_by_set=1; shift 2 ;;
      --done-by=*)      done_by="${1#--done-by=}"; done_by_set=1; shift ;;
      --if-missed)      if_missed="$2"; if_missed_set=1; shift 2 ;;
      --if-missed=*)    if_missed="${1#--if-missed=}"; if_missed_set=1; shift ;;
      --title)          title="$2"; title_given=1; shift 2 ;;
      --title=*)        title="${1#--title=}"; title_given=1; shift ;;
      --from-agent)     from_agent="$2"; shift 2 ;;
      --from-agent=*)   from_agent="${1#--from-agent=}"; shift ;;
      --to)             deliver_to="$2"; shift 2 ;;
      --to=*)           deliver_to="${1#--to=}"; shift ;;
      --reply-to)       reply_to="$2"; shift 2 ;;
      --reply-to=*)     reply_to="${1#--reply-to=}"; shift ;;
      --body)           body_file="$2"; body_set=1; shift 2 ;;
      --body=*)         body_file="${1#--body=}"; body_set=1; shift ;;
      --topic)          topic="$2"; topic_set=1; shift 2 ;;
      --topic=*)        topic="${1#--topic=}"; topic_set=1; shift ;;
      --for-session)    for_key="$2"; for_set=1; shift 2 ;;
      --for-session=*)  for_key="${1#--for-session=}"; for_set=1; shift ;;
      --waits)          waits="$2"; waits_set=1; shift 2 ;;
      --waits=*)        waits="${1#--waits=}"; waits_set=1; shift ;;
      --first-contact)  first_contact=1; shift ;;
      --from-program)   program=1; shift ;;
      # An unknown flag used to be shifted past in silence, so a typo
      # (`--reply-too`) produced a letter with no chain and no complaint —
      # the same shape as every other defect this suite hunts: silence that
      # reads as success. Caught on the first real use of `--reply-to`, against
      # an installed version that predated the flag.
      -*)               _ic_die "send: unknown option '$1'. $usage" ;;
      # A stray word after <slug> is almost always a value whose flag was
      # forgotten — a title without --title — and dropping it sends a letter
      # that is not the one the sender wrote.
      *)                _ic_die "send: unexpected argument '$1' — after <target> <slug> every value takes a flag. $usage" ;;
    esac
  done
  [ -n "$to" ]   || _ic_die "send: missing <target>. $usage"
  [ -n "$slug" ] || _ic_die "send: missing <slug>."
  slug="$(_ic_sanitize_slug "$slug")"
  [ -n "$slug" ] || _ic_die "send: slug is empty after sanitization."
  # A letter a program wrote, with no agent session behind it
  # (intercom-work-list-and-deferral, DL #12). An agent's letter may not pass for one:
  # the chain limit counts what intercom sessions write. Exit 6, as for --for-session:
  # the key is refused, and a script started from a session sends the letter without it.
  if [ "$program" -eq 1 ] && { [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] || [ "${!INTERCOM_MAIL_ENV:-}" = 1 ]; }; then
    _ic_die "send: --from-program is for a program with no agent session behind it, and an agent session runs this (CLAUDE_CODE_SESSION_ID or $INTERCOM_MAIL_ENV is set). Not sending. Your own letter: the same command without --from-program." 6
  fi
  # The sender judges whether a letter is on a focused session's topic: the
  # letter is at hand here, and its topic is compared whole on the other side
  # (intercom-focused-topic, DL #2).
  if [ "$topic_set" -eq 1 ]; then
    topic="$(_intercom_topic_clean "$topic")"
    [ -n "$topic" ] || _ic_die "send: --topic is empty — name the topic, as \`intercom topics $to\` prints it, or leave --topic out." 2
  fi
  # Someone's work waits on this letter: the sender says so, and only then is the
  # recipient woken or its intercom session started (intercom-start-only-for-
  # orchestration, DL #3). One line, no double quote, so the envelope stays a
  # field per line.
  if [ "$waits_set" -eq 1 ]; then
    waits="$(_intercom_topic_clean "$waits" | tr '"' "'")"
    [ -n "$waits" ] || _ic_die "send: --waits is empty — say what of yours waits on the answer, or leave --waits out and the letter is deferred." 2
  fi
  # A letter for a time (intercom-work-list-and-deferral, DL #10): nobody's until
  # then, waited on from then, by the comparison of `wake-at:` with the clock —
  # nothing rewrites the letter. The access layer's clock starts the recipient's
  # intercom session when it is due.
  if [ "$at_set" -eq 1 ]; then
    local at_e
    at="$(_ic_norm_at "$at")" || _ic_die "send: --at takes a UTC time, YYYY-MM-DDTHH:MMZ (seconds may follow the minutes) — not '${at}'." 2
    [ "$waits_set" -eq 0 ] || _ic_die "send: --at and --waits together — a letter for a time is waited on from that time by itself; leave --waits out." 2
    at_e="$(_intercom_epoch_utc "$at")"
    [ "$at_e" -gt "$(_intercom_now)" ] || _ic_die "send: --at $at is not in the future — a letter due now goes with --waits." 2
  fi
  # What a letter for a time is owed when its deed is not done, and by when it is
  # to be done (crystal intercom-dated-letter-if-missed). The owner, 2026-12-04:
  # the author of the letter decides both — a week's wait harms 142 notes of the
  # vault, not a payment. The access layer's clock reads them. A typo here is the
  # very silence the fields are for, so anything it cannot read is refused, never
  # taken for "no".
  if [ "$if_missed_set" -eq 1 ]; then
    [ "$at_set" -eq 1 ] || _ic_die "send: --if-missed belongs to a letter for a time — add --at <YYYY-MM-DDTHH:MMZ>, or leave it out." 2
    [ "$if_missed" = owner ] || _ic_die "send: --if-missed takes one value, owner — not '${if_missed}'. Leave it out and nobody is woken when the deed is not done." 2
  fi
  if [ "$done_by_set" -eq 1 ]; then
    [ "$at_set" -eq 1 ] || _ic_die "send: --done-by belongs to a letter for a time — add --at <YYYY-MM-DDTHH:MMZ>, or leave it out." 2
    done_by="$(_ic_norm_done_by "$done_by" "$at")" || _ic_die "send: --done-by takes a UTC time, YYYY-MM-DDTHH:MMZ, or a span after --at — <n>m, <n>h, <n>d — not '${done_by}'." 2
    [ "$(_intercom_epoch_utc "$done_by")" -gt "$at_e" ] || _ic_die "send: --done-by $done_by is not after --at $at — the deed cannot be done before its time." 2
  fi

  # The machine whose work it is, only when the sender names one (DL #11): the owner,
  # 2026-12-17, on tying letters for a time to a machine: «Не закреплять». A name no
  # machine here answers to is refused: the letter would lie an hour for nobody.
  if [ "$on_set" -eq 1 ]; then
    [ "$at_set" -eq 1 ] || _ic_die "send: --on belongs to a letter for a time — add --at <YYYY-MM-DDTHH:MMZ>, or leave it out." 2
    intercom_machine_note
    if [ "$on" = any ]; then
      on=""
    else
      local on_in="$on"
      on="$(intercom_machine_of "$on_in")"
      [ -n "$on" ] || _ic_die "send: --on takes one machine known here, or any — not '${on_in}'. Known: $(intercom_machines | awk -F '\t' '{ printf "%s%s", (n++ ? ", " : ""), ($2 == "" ? $1 : $2 " (" $1 ")") }'). A machine is known once a session of this plugin (vdm 2.105 or later) has started on it." 2
      standby="$(intercom_standby_at "$at" "$done_by")"
    fi
  fi

  # The sender side of the envelope gets the same law as the recipient side: a
  # letter nobody can answer is as broken as a letter to nobody. Outside a
  # project the identity falls back to the directory's name, and unless that
  # directory was registered on purpose no agent answers to it. Field case
  # (echelon, 2026-09-29/30): two letters signed `from: letters`, run from a
  # directory of that name outside the checkout; `reply` had nowhere to go.
  local sender_id
  sender_id="$(intercom_identity)"
  if [ "$(intercom_identity_source)" = "cwd" ] && [ ! -f "$(intercom_registry_file "$sender_id")" ]; then
    printf 'intercom: ✗ send: %s is not a project — the letter would be signed `%s`, a name no agent answers to, so no reply could come back. Not sending.\n' "$PWD" "$sender_id" >&2
    printf '   Send from the project'"'"'s checkout, or make this directory a project: intercom register --name '"'"'<how the user calls it>'"'"' --describe '"'"'<one-liner>'"'"'\n' >&2
    exit 2
  fi

  # record_hint: 0 = nothing to learn, 1 = record <to> as a name of the
  # recipient after delivery, 2 = <to> routes to a DIFFERENT agent (deliver as
  # told, warn, do not touch the directory).
  local canon rc from created inbox outfile record_hint=0 hint_canon hint_rc
  if [ -n "$deliver_to" ]; then
    # The negative scenario, closed: the user has just said which agent they
    # meant. <to> stays the hint (to_input in the envelope); --to is where it
    # goes; and the hint becomes that agent's name so next time it resolves
    # directly. This is the one command that records a name at send time.
    canon="$(intercom_resolve_target "$deliver_to")"; rc=$?
    if [ "$rc" -ne 0 ]; then
      _ic_die "send: --to \"$deliver_to\" does not resolve to exactly one registered agent — --to takes an identity, alias or name from the directory (intercom directory)."
    fi
    hint_canon="$(intercom_resolve_target "$to")"; hint_rc=$?
    if [ "$hint_rc" -eq 0 ] && [ "$hint_canon" = "$canon" ]; then
      record_hint=0
    elif [ "$hint_rc" -eq 0 ]; then
      record_hint=2
    else
      record_hint=1
    fi
  else
    canon="$(intercom_resolve_target "$to")"; rc=$?

    # A message that lands in the wrong inbox is indistinguishable from one that
    # was never sent. So an unresolved target is a hard stop, not a fresh inbox —
    # unless the sender says explicitly that this is first contact.
    if [ "$rc" -eq 3 ]; then
      printf 'intercom: ✗ "%s" is ambiguous — several agents claim that name:\n' "$to" >&2
      intercom_suggest "$to" >&2
      printf '   Next step: ask the user which one they mean, then\n' >&2
      printf '     intercom send %s %s --to <identity>     (delivers there; the name stays ambiguous until fixed)\n' "$(intercom_sq "$to")" "$slug" >&2
      printf '   Fix the directory so it stops being ambiguous: intercom names rm --for <other-identity> %s\n' "$(intercom_sq "$to")" >&2
      exit 3
    fi
    if [ "$rc" -ne 0 ] && [ "$first_contact" -eq 0 ]; then
      printf 'intercom: ✗ no agent is registered as "%s" — not sending.\n' "$to" >&2
      local sugg keepers others
      # A subject is not a name: its keeper is written to by identity alone, and only the
      # form below, for what the user calls an agent, records the word.
      keepers="$(_ic_topic_keepers "$to")"
      if [ -n "$keepers" ]; then
        _ic_print_keepers "$to" "$keepers" >&2
        others="$(printf '%s\n' "$keepers" | cut -f1 | grep -vxF -- "$(intercom_identity)" | sort -u)"
        case "$others" in
          '')     printf '   If the letter is about that subject, it is this project'"'"'s own: no letter to itself.\n' >&2 ;;
          *$'\n'*) printf '   If the letter is about that subject, send it to the one whose part it is — not clear which, ask the user:\n     intercom send <one of them> %s\n' "$slug" >&2 ;;
          *)      printf '   If the letter is about that subject, send it there, by the identity alone — a subject is not a name to record:\n     intercom send %s %s\n' "$others" "$slug" >&2 ;;
        esac
        printf '   If "%s" is what the user calls an agent:\n' "$to" >&2
      fi
      sugg="$(intercom_suggest "$to")"
      if [ -n "$sugg" ]; then
        printf '   Did you mean one of these?\n%s\n' "$sugg" >&2
        printf '   Next step: if one of them is clearly the one the user means, resend as\n' >&2
      else
        printf '   Nothing similar in the directory. Show it (intercom directory), ask the user which agent they mean, then resend as\n' >&2
      fi
      printf '     intercom send %s %s --to <identity>\n' "$(intercom_sq "$to")" "$slug" >&2
      printf '   → delivers there AND records "%s" as that agent'"'"'s name, so next time it resolves directly.\n' "$to" >&2
      printf '   Not sure which agent? Ask the user — never guess a recipient. Hint too circumstantial to be a name\n' >&2
      printf '   ("the one from yesterday")? Resend with the identity alone: intercom send <identity> %s\n' "$slug" >&2
      printf '   Recipient has genuinely never registered (brand-new repo)? → add --first-contact to create inbox `%s`;\n' "$canon" >&2
      printf '   they see it once their canonical identity equals "%s" (intercom identity, run there).\n' "$canon" >&2
      exit 2
    fi
  fi

  # The line `topics` prints, copied whole, is the topic it names.
  local rows="" rows_read=0
  if [ -n "$topic" ]; then
    rows="$(_intercom_session_rows "$canon")"; rows_read=1
    _ic_topic_read "$canon" "$topic" "$rows"
    topic="$_IC_TOPIC"
  fi

  # A chain link that points at nothing reads exactly like a chain that was
  # never broken, so an unresolvable --reply-to is a hard stop, the same law
  # that governs an unresolvable recipient. Resolved BEFORE the file is written:
  # a letter on disk naming a letter that is not is worse than no letter.
  local reply_ref="" reply_path="" reply_title="" n_hits
  if [ -n "$reply_to" ]; then
    n_hits="$(intercom_find_letter "$reply_to" | wc -l | tr -d " ")"
    if [ "$n_hits" -eq 0 ]; then
      printf 'intercom: ✗ --reply-to "%s" matches no letter in the store — not sending.\n' "$reply_to" >&2
      printf '   A reference is `<identity>/<slug>`, or a bare `<slug>` when it is unique.\n' >&2
      printf '   Both the inbox and its _done/ archive are searched, so a picked-up letter still resolves.\n' >&2
      printf '   Store: %s\n' "$(intercom_store_root)" >&2
      exit 2
    fi
    if [ "$n_hits" -gt 1 ]; then
      printf 'intercom: ✗ --reply-to "%s" is ambiguous — %s letters carry that slug:\n' "$reply_to" "$n_hits" >&2
      intercom_find_letter "$reply_to" | while IFS= read -r _p; do
        printf '     %s\n' "$(intercom_letter_ref "$_p")"
      done >&2
      if [ "$(intercom_find_letter "$reply_to" | while IFS= read -r _p; do intercom_letter_ref "$_p"; done | sort -u | wc -l | tr -d ' ')" -eq 1 ]; then
        # Same reference twice: a letter in the inbox and its namesake in _done/.
        # Qualifying cannot tell them apart; picking the inbox one up can — a
        # clash in _done/ gives it a name of its own.
        printf '   Both are one reference — a letter in that inbox and its namesake in the archive.\n' >&2
        printf '   Once the inbox one is picked up it gets a name of its own (<slug>.<time>); use that.\n' >&2
      else
        printf '   Qualify it: --reply-to <identity>/<slug>\n' >&2
      fi
      exit 3
    fi
    reply_path="$(intercom_find_letter "$reply_to" | sed -n 1p)"
    reply_ref="$(intercom_letter_ref "$reply_path")"
    reply_title="$(grep -m1 "^# " "$reply_path" 2>/dev/null | sed "s/^# //")"
  fi

  # The session the letter is for (`for-session:`), settled before a byte is written.
  # An answer goes back to the session that wrote the letter answered
  # (intercom-hitl-via-initiator, DL #3); a letter continuing the sender's OWN letter in
  # that inbox goes to the session that one was for — it carried no id before, and the
  # thread lost its session (intercom-send-for-session, Sidetrack #4). Inside one
  # project both letters are from it, and the author's id tells the two apart; there the
  # inherited id may be this very session's, and a letter to oneself names nobody
  # (intercom-reply-own-project-session, DL #5).
  local for_session="" for_warn=""
  if [ -n "$reply_path" ]; then
    if [ "$(intercom_fm_field "$reply_path" from)" = "$canon" ]; then
      for_session="$(intercom_fm_field "$reply_path" from-session)"
      if [ "$canon" = "$sender_id" ] && [ "$for_session" = "${CLAUDE_CODE_SESSION_ID:-}" ]; then
        for_session="$(intercom_fm_field "$reply_path" for-session)"
        [ "$for_session" != "${CLAUDE_CODE_SESSION_ID:-}" ] || for_session=""
      fi
    elif [ "$canon" != "$sender_id" ] && [ "${reply_ref%%/*}" = "$canon" ] \
         && [ "$(intercom_fm_field "$reply_path" from)" = "$sender_id" ]; then
      for_session="$(intercom_fm_field "$reply_path" for-session)"
    fi
  fi
  # --for-session: the same field by the sender's word, for a letter that answers none
  # (the access layer telling a session that the letter it drafted went out). Refused
  # where the mistake is known, exit 6 — a code of its own, so a script can send the
  # letter without the key instead of repeating it; written with a warning where this
  # machine cannot tell (intercom-send-for-session, DL #2, #3).
  if [ "$for_set" -eq 1 ]; then
    case "$for_key" in ''|*[!A-Za-z0-9_-]*)
      _ic_die "send: --for-session takes a session id — letters, digits, - and _ — not '${for_key}'. Not sending." 6 ;;
    esac
    [ "$for_key" != "${CLAUDE_CODE_SESSION_ID:-}" ] \
      || _ic_die "send: --for-session $for_key is this very session — a letter to yourself in the same conversation. Not sending." 6
    # `ask` and `step` settled whose it is by where the user sits (_ic_ask_way): inside one
    # project the letter answered names its author, and that is who they are not put to.
    case "${_IC_ASK:-}" in ask|step) for_session="" ;; esac
    if [ -n "$for_session" ] && [ "$for_key" != "$for_session" ]; then
      _ic_die "send: --for-session $for_key, but --reply-to $reply_ref takes the letter to the session $for_session. Leave --for-session out, or send it without --reply-to. Not sending." 6
    fi
    if [ -z "$for_session" ]; then
      local for_of
      for_of="$(intercom_session_agent "$for_key" "$canon")"
      case "$for_of" in
        no*)     _ic_die "send: --for-session $for_key is a session of \`${for_of#no$'\037'}\`, not of \`$canon\` — in that inbox nobody would take the letter while it lives. Not sending." 6 ;;
        absent)  for_warn="no transcript of session $for_key on this machine — whose it is was not checked; the letter names it all the same" ;;
        unknown) for_warn="session $for_key: its project cannot be told from here — not checked; the letter names it all the same" ;;
      esac
      for_session="$for_key"
    fi
  fi

  # Settled by `ask --withdraw`: whoever holds the question now, which may be neither the
  # session it was addressed to nor anybody (intercom-ask-route-and-withdraw, DL #10).
  [ -z "${_IC_FOR+x}" ] || for_session="$_IC_FOR"

  # An intercom session continuing a chain whose last links were all written by
  # intercom sessions: agents answering each other with nobody's move in between. Past
  # the limit the link is not written, and the question goes to the owner
  # (intercom-session-wake, item 4). Refused before a byte is written, like an
  # unresolvable link; `reply` archives only after its `send`, so the brief
  # stays in the inbox.
  if [ -n "$reply_ref" ] && intercom_mail_session; then
    local run
    run="$(intercom_mail_run "$reply_ref")"
    if [ "$run" -ge "$INTERCOM_CHAIN_LIMIT" ]; then
      {
        printf 'intercom: ✗ the last %s links of this chain were written by intercom sessions — agents answering each other\n' "$run"
        printf '   with no move of the owner'"'"'s (/vdm:intercom chain %s). Not sending: past %s links in a row they may be\n' "$reply_ref" "$INTERCOM_CHAIN_LIMIT"
        printf '   agreeing on what is the owner'"'"'s to decide.\n'
        _ic_hq_way "$reply_ref"
        printf '   The chain goes on from a session the owner works in.\n'
      } >&2
      exit 4
    fi
  fi

  # --body: the letter's body IS this file, byte for byte. Field request
  # (executor, 2026-09-24): a sender keeps a copy of every letter
  # in its repo and audits against it, and splicing the copy in by hand meant
  # knowing where this template's placeholder begins and ends. Everything that
  # would produce a letter that only LOOKS sent is refused before a byte is
  # written — an empty body, an unreadable one, or one that is itself an
  # unfilled scaffold.
  #
  # The body is read ONCE, into a private copy, and everything after works from
  # the copy. `--body /dev/stdin` is why (executor, 2026-10-04): the check
  # read the stream, the splice read it again, and on macOS a second open of
  # /dev/stdin shares the offset with the first — the letter landed with no
  # body, and the after-write comparison compared nothing with nothing. A pipe,
  # not being a regular file, was refused outright. One read makes a heredoc, a
  # pipe and `<(…)` the same thing as a file.
  local body_label=""
  if [ "$body_set" -eq 1 ]; then
    [ -n "$body_file" ] || _ic_die "send: --body needs a file path." 2
    if [ -d "$body_file" ] || [ ! -r "$body_file" ]; then
      _ic_die "send: cannot read body file '$body_file' — not sending." 2
    fi
    _IC_BODY_COPY="$(mktemp "${TMPDIR:-/tmp}/intercom-body.XXXXXX" 2>/dev/null)" \
      || _ic_die "send: cannot make a temporary copy of the body — not sending." 2
    trap _ic_cleanup EXIT
    cat -- "$body_file" > "$_IC_BODY_COPY" 2>/dev/null \
      || _ic_die "send: cannot read body file '$body_file' — not sending." 2
    body_label="$body_file"
    body_file="$_IC_BODY_COPY"
    # An outgoing text kept the vdm-comms way — frontmatter declaring
    # `channel:`, a service header, a `---` line, the letter — is sent as what
    # lies below the line: that is the text the line marks as "goes out as it
    # stands". Field case (HQ, 2026-10-07): a brief sent from such a file
    # arrived with its frontmatter and its notes-to-self on top, and was fixed
    # by hand before it was read. Any other file is still taken byte for byte.
    # Its own status variable: `rc` still holds the recipient's resolution, and
    # the first-contact notice below reads it (2.45.1 shared it: every plain
    # body was announced as first contact, and a real one with an outgoing
    # text was not).
    local below body_rc
    below="$(mktemp "${TMPDIR:-/tmp}/intercom-body.XXXXXX" 2>/dev/null)" \
      || _ic_die "send: cannot make a temporary copy of the body — not sending." 2
    awk '
      NR == 1 { if ($0 != "---") { rc = 1; exit } fm = 1; opened = 1; next }
      fm && /^---[[:space:]]*$/ { fm = 0; if (!ch) { rc = 1; exit } next }
      fm { if ($0 ~ /^channel:[[:space:]]*[^[:space:]]/) ch = 1; next }
      !sep && /^---[[:space:]]*$/ { sep = 1; next }
      sep { print }
      END { if (rc) exit rc; if (!opened || fm) exit 1; if (!sep) exit 2 }
    ' "$body_file" > "$below" 2>/dev/null
    body_rc=$?
    case "$body_rc" in
      0) mv -f "$below" "$body_file"; _IC_BODY_BELOW=1 ;;
      2) rm -f "$below"
         _ic_die "send: body '$body_label' declares \`channel:\` but has no \`---\` line below its header — nothing marks where the letter starts. Put the line above the text to send. Not sending." 2 ;;
      *) rm -f "$below" ;;
    esac
    grep -q '[^[:space:]]' "$body_file" 2>/dev/null \
      || _ic_die "send: body '$body_label' is empty — not sending (a letter without a body looks sent)." 2
    if grep -qF "$_IC_PLACEHOLDER_MARK" "$body_file" 2>/dev/null; then
      _ic_die "send: body '$body_label' still holds the template placeholder — it is an unfilled scaffold, not a body. Not sending." 2
    fi
  fi

  # An answer to a letter of this inbox, sent by `send --reply-to` instead of `reply`,
  # is an outcome all the same. `reply` has asked already, and asks again for nothing;
  # a question and a step for the user (_IC_ASK) are the telling itself.
  if [ "$body_set" -eq 1 ] && [ -n "$reply_path" ] && [ -z "${_IC_ASK:-}" ] && [ -z "${_IC_BODY_LABEL:-}" ] \
     && [ "${reply_ref%%/*}" = "$sender_id" ] && [ "$(intercom_fm_field "$reply_path" from)" = "$canon" ]; then
    _ic_refuse_main_ball send "$reply_path" "$sender_id" "$canon" "$body_file"
  fi

  # A body that opens with its own `# heading` is the letter's heading: the
  # template's `# {{TITLE}}` is not written above it. A sender's kept copy
  # usually starts with one, and measured 2026-09-30, 142 of the 344 letters
  # sent since --body appeared carried two headings in a row. The body itself is
  # untouched — the byte-for-byte promise is about the body, and the line that
  # goes is the template's.
  local body_h1=""
  if [ "$body_set" -eq 1 ]; then
    body_h1="$(awk 'NF { if (/^# /) { sub(/^# /, ""); print } exit }' "$body_file" 2>/dev/null)"
  fi

  from="$(intercom_identity)"
  created="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date +%Y-%m-%d)"
  [ -n "$title" ] || title="$slug"

  inbox="$(intercom_inbox_dir "$canon")"
  mkdir -p "$inbox" 2>/dev/null || _ic_die "send: cannot create inbox dir $inbox"
  outfile="$inbox/$slug.md"
  if [ -e "$outfile" ]; then
    _ic_die "send: a pending message '$slug' already exists at $outfile (use a different slug, or have the recipient pick up the existing one first)."
  fi
  # The archive too. A reference is `<identity>/<slug>` and is resolved in the
  # inbox AND _done/, so a second letter of an archived letter's name makes the
  # reference name both — and a reply to the new one is refused as ambiguous,
  # with nothing to qualify it by (echelon, 2026-10-06).
  if [ -e "$inbox/_done/$slug.md" ]; then
    local free="$slug-2" n_free=3 seen_title seen_at
    while [ -e "$inbox/$free.md" ] || [ -e "$inbox/_done/$free.md" ]; do
      free="$slug-$n_free"; n_free=$((n_free + 1))
    done
    seen_title="$(grep -m1 '^# ' "$inbox/_done/$slug.md" 2>/dev/null | sed 's/^# //')"
    seen_at="$(intercom_fm_field "$inbox/_done/$slug.md" created)"
    {
      printf 'intercom: ✗ "%s" already names a letter in %s'"'"'s archive (%s, "%s") — not sending.\n' \
        "$slug" "$canon" "${seen_at:-?}" "${seen_title:-$slug}"
      printf '   A second letter of that name would make `%s/%s` name two letters, and a reply to\n' "$canon" "$slug"
      printf '   either could not say which. Another slug: intercom send %s %s …\n' "$to" "$free"
      printf '   If this letter continues that one, add: --reply-to %s/%s\n' "$canon" "$slug"
    } >&2
    exit 1
  fi
  [ -f "$_INTERCOM_TEMPLATE" ] || _ic_die "send: template not found at $_INTERCOM_TEMPLATE"
  # Rendered beside the letter and moved into place only when complete, so the
  # recipient can never read a letter whose body is still the placeholder.
  local render="$inbox/.$slug.md.render.$$"

  local from_agent_suffix=""
  [ -n "$from_agent" ] && from_agent_suffix=" ($from_agent)"

  # Both tokens expand to nothing for an ordinary letter, and the line they sit
  # on is then dropped entirely: an envelope field claiming an empty chain is a
  # claim, and the envelope is the machine-readable truth.
  # A letter written in an intercom session says so: the chain limit counts these.
  # Which session wrote it, and which session it answers (intercom-hitl-via-initiator,
  # DL #3). An intercom session's letter is answered by the project's intercom
  # session, whichever that is by then; a note to the project itself by nobody.
  # Whose the letter is by `for-session` was settled above, before anything was written.
  #
  # A letter to this project is a note unless it is addressed: to a session by its id,
  # or to a focused one by its topic. An addressed one names its author, and the answer
  # comes back; a note does not, or `reply` on it would find somebody to answer
  # (intercom-reply-own-project-session, DL #2). One for a time is a note, topic or no:
  # by then its author is not there.
  local session_line="" names_author=""
  # The user's word sent to this project's own intercom session is an answer, not a note.
  if [ "$canon" != "$from" ] || [ -n "$for_session" ] || [ -n "${_IC_HOME:-}" ] || { [ -n "$topic" ] && [ -z "$at" ]; }; then names_author=1; fi
  if [ "$program" -eq 1 ]; then
    session_line="session: program"
  elif intercom_mail_session; then
    session_line="session: mail"
    # The owner sits at one they started or joined: an answer or a question finds it
    # while it lives, and the link still counts as one between agents (DL #5).
    if intercom_stays_session && [ -n "$names_author" ] && [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
      session_line="$session_line"$'\n'"from-session: $CLAUDE_CODE_SESSION_ID"
    fi
  elif [ -z "$names_author" ] && intercom_hq_session; then
    # A note an HQ session leaves its own project is for the next HQ session, and
    # that one takes it (intercom-work-list-and-deferral, DL #9). Unmarked, it read
    # as a note for the next working session, and in an HQ project the next session
    # is an HQ session: measured 2026-12-01, notes of /vdm:wrap in HQ sessions lay
    # up to 26 days in the inboxes of HQ projects.
    session_line="session: hq"
  elif [ -n "$names_author" ] && [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
    session_line="from-session: $CLAUDE_CODE_SESSION_ID"
  fi
  [ -z "$for_session" ] || session_line="${session_line:+$session_line$'\n'}for-session: $for_session"
  # A question for the owner and the owner's word: set by `ask` and `answer` (DL #5).
  [ -z "${_IC_ENVELOPE_EXTRA:-}" ] || session_line="${session_line:+$session_line$'\n'}$_IC_ENVELOPE_EXTRA"
  [ -z "$waits" ] || session_line="${session_line:+$session_line$'\n'}waits: \"$waits\""
  [ -z "$at" ] || session_line="${session_line:+$session_line$'\n'}wake-at: $at"
  [ -z "$on" ] || session_line="$session_line"$'\n'"wake-on: $on"$'\n'"standby-at: $standby"
  [ -z "$done_by" ] || session_line="${session_line:+$session_line$'\n'}done-by: $done_by"
  [ -z "$if_missed" ] || session_line="${session_line:+$session_line$'\n'}if-missed: $if_missed"
  local topic_line=""
  [ -z "$topic" ] || topic_line="topic: \"$topic\""

  local reply_line="" reply_banner=""
  if [ -n "$reply_ref" ]; then
    reply_line="reply-to: $reply_ref"
    reply_banner="> ↩ **CONTINUES:** \`$reply_ref\`"
    [ -n "$reply_title" ] && reply_banner="$reply_banner — $reply_title"
    reply_banner="$reply_banner
>    Whole chain, and where each link lives now: \`/vdm:intercom chain $slug\`"
  fi

  # Literal token substitution (bash ${//}, not sed/awk) so free-text values
  # containing & \ / cannot corrupt the output.
  local line raw skip_blank=0
  while IFS= read -r line || [ -n "$line" ]; do
    raw="$line"
    if [ -n "$body_h1" ]; then
      # The template's heading goes, and the blank line under it with it —
      # otherwise the body's heading sits under two blank lines.
      if [ "$raw" = '# {{TITLE}}' ]; then skip_blank=1; continue; fi
      if [ "$skip_blank" -eq 1 ]; then
        skip_blank=0
        [ -z "$raw" ] && continue
      fi
    fi
    line="${line//'{{REPLY_TO_LINE}}'/$reply_line}"
    line="${line//'{{REPLY_TO_BANNER}}'/$reply_banner}"
    line="${line//'{{SESSION_LINE}}'/$session_line}"
    line="${line//'{{TOPIC_LINE}}'/$topic_line}"
    # A token line that expanded to nothing leaves no blank line behind.
    case "$raw" in
      *'{{REPLY_TO_'*|*'{{SESSION_LINE}}'*|*'{{TOPIC_LINE}}'*) [ -z "$line" ] && continue ;;
    esac
    line="${line//'{{FROM}}'/$from}"
    line="${line//'{{FROM_AGENT}}'/$from_agent}"
    line="${line//'{{FROM_AGENT_SUFFIX}}'/$from_agent_suffix}"
    line="${line//'{{TO}}'/$canon}"
    line="${line//'{{TO_INPUT}}'/$to}"
    line="${line//'{{CREATED}}'/$created}"
    line="${line//'{{SLUG}}'/$slug}"
    line="${line//'{{TITLE}}'/$title}"
    printf '%s\n' "$line"
  done < "$_INTERCOM_TEMPLATE" > "$render"

  if [ "$body_set" -eq 1 ]; then
    _ic_splice_body "$render" "$body_file" || { rm -f "$render"; exit 1; }
  fi
  mv -f "$render" "$outfile" || { rm -f "$render"; _ic_die "send: cannot write $outfile"; }
  # A note of this session's: named a topic afterwards, it becomes a letter with an author.
  [ -n "$names_author" ] || [ -n "$at" ] || intercom_mail_session || intercom_own_note add "$slug"

  intercom_register --implicit 2>/dev/null   # so the recipient (or a reply) can resolve us by alias

  _IC_STAGED_LINE="✉️  intercom: staged message → $outfile"
  printf '%s\n' "$_IC_STAGED_LINE"
  if [ "$to" != "$canon" ]; then
    printf '    from: %s   to: %s (resolved from "%s")\n' "$from" "$canon" "$to"
  else
    printf '    from: %s   to: %s\n' "$from" "$canon"
  fi
  case "$record_hint" in
    1)
      if intercom_names_edit add --for "$canon" "$to" 2>/dev/null; then
        printf '    📇 recorded "%s" as a name of `%s` — next time it resolves directly.\n' "$to" "$canon"
      else
        printf '    ⚠️  could not record "%s" as a name of `%s` (try: intercom names add --for %s %s).\n' "$to" "$canon" "$canon" "$(intercom_sq "$to")"
      fi
      ;;
    2)
      printf '    ⚠️  "%s" currently routes to `%s`, not `%s` — delivered as told, name NOT recorded.\n' "$to" "$hint_canon" "$canon"
      printf '        If the directory is wrong, move the name: intercom names rm --for %s %s && intercom names add --for %s %s\n' "$hint_canon" "$(intercom_sq "$to")" "$canon" "$(intercom_sq "$to")"
      ;;
  esac
  if [ "$rc" -ne 0 ]; then
    printf '    ⚠️  first contact: no project is registered as "%s" — created a fresh inbox `%s`.\n' "$to" "$canon"
    printf '        The recipient sees it only if their canonical identity == "%s"\n' "$canon"
    printf '        (verify there with: intercom identity). If it differs, set intercom.identity\n'
    printf '        in their .claude/vdm-plugins.json, or resend to the correct slug. Once they register\n'
    printf '        a name that matches "%s", their session-start check offers `intercom claim %s`.\n' "$canon" "$canon"
  fi
  if [ "$body_set" -eq 1 ] && [ -n "${_IC_BODY_LABEL:-}" ]; then
    # A body `reply` rendered from its flags: the temporary file's path would
    # name a file that is gone by the time anyone reads this line.
    printf '    body: %s — %s bytes, compared after writing.\n' \
      "$_IC_BODY_LABEL" "$(wc -c < "$body_file" | tr -d ' ')"
  elif [ "$body_set" -eq 1 ] && [ -n "${_IC_BODY_BELOW:-}" ]; then
    printf '    body: %s — the text below its `---` line (an outgoing text with `channel:`), %s bytes, compared after writing.\n' \
      "$body_label" "$(wc -c < "$body_file" | tr -d ' ')"
  elif [ "$body_set" -eq 1 ]; then
    printf '    body: %s — %s bytes, identical to what was read (compared after writing).\n' \
      "$body_label" "$(wc -c < "$body_file" | tr -d ' ')"
  else
    printf '    → now write the brief body into that file (replace the placeholder comment).\n'
  fi
  if [ -n "$body_h1" ] && [ "$title_given" -eq 1 ] && [ "$body_h1" != "$title" ]; then
    printf '    heading: the body'"'"'s own — "%s"; the title "%s" is not written above it.\n' "$body_h1" "$title"
  fi

  [ -z "$topic" ] || _ic_topic_said "$canon/$slug"

  # Delivery is not receipt: a letter in an inbox is read only when somebody
  # runs `check`. If the recipient has a session alive on this machine right
  # now, say so and hand over the pointer — the assistant sends it; nothing here
  # writes to another session. With a scaffold the pointer must wait for the
  # body, or the recipient reads a placeholder.
  # One session is woken, the one where the owner typed last (wake-one-machine
  # DL #3); `intercom_wake_choice` says which, or that it lives elsewhere.
  #
  # An answer to a letter of a session that is still there is that session's
  # (intercom-hitl-via-initiator, DL #4): it alone is woken, by the rule of any
  # session the owner may sit at, and no intercom session is started for it.
  if [ -n "$at" ]; then
    printf '    ⏰ for %s: until then nobody'"'"'s — no wake, no start, and no session lists it as open; from then it is\n' "$at"
    printf '       waited on: the access layer'"'"'s clock starts the intercom session of `%s` where it has a checkout,\n' "$canon"
    printf '       and its check lists the letter first.\n'
    [ -z "$on" ] || printf '       Its machine is `%s`: another leaves it alone until %s, and takes it from then if nobody has.\n' "$on" "$standby"
    # A note to the project itself is most often this session's last step, and the
    # session is not what it wakes: two focused sessions gave theirs to such a letter
    # and hung, "the letter will wake me", until the owner noticed (wrap-skill DL #18,
    # 2026-12-18). An intercom session has `close` for its end.
    if [ "$canon" = "$from" ] && [ "$program" -eq 0 ] && ! intercom_mail_session; then
      printf '       A crystal item it checks names it: `when: …; check: …; letter: %s`.\n' "$slug"
      printf '    🚪 It starts a new session and never wakes this one. Nothing else left here: offer /vdm:wrap, and tell the user this session can be closed.\n'
    fi
    _ic_missed_lines "$done_by" "$if_missed" "       "
    return 0
  fi
  # Taking a question back wakes nobody: not put yet, it is named no more; on the screen
  # already, the user's next message there brings this letter.
  if [ "${_IC_ASK:-}" = withdraw ]; then
    printf '    ↩ wake nobody for it: from now on no session of `%s` is told to put that question, and this letter\n' "$canon"
    printf '       comes to the one that holds it as a line with the user'"'"'s next message there, or at its next `check`.\n'
    return 0
  fi
  if [ -n "$for_session" ]; then
    local fstate fa fb fc fengaged fwhat="for" fwhy="the session the letter is for" fmode=for fwaited=""
    [ -z "$for_warn" ] || printf '    ⚠️  %s.\n' "$for_warn"
    # Only the wait of the letter ANSWERED is that session's own; a letter of ours that
    # this one continues holds our wait, and lifts no quiet window there.
    if intercom_is_answer "$outfile"; then
      fwhat="the answer to a letter of"; fwhy="the session that wrote the letter this answers"
      fmode=reply; fwaited="$(intercom_fm_field "$reply_path" waits)"
    fi
    IFS=$'\037' read -r fstate fa fb fc <<<"$(intercom_session_state "$for_session")"
    case "$fstate" in
      live)
        printf '    ↩ %s the session %s of `%s` — the letter is that session'"'"'s alone.\n' "$fwhat" "$fa" "$canon"
        # The letter answered waits on this one, or nobody sits at that session: the
        # quiet window does not hold it (intercom-hq-wakes-focused, DL #2).
        if fengaged="$(_intercom_hold "$fb" "$fc" "$for_session" "$fwaited" "$canon")"; then
          _ic_held_line "$fa" "$fengaged" "$outfile"
        else
          _ic_wake_lines "$(_ic_addr "$fa" "$for_session")" "$fwhy${fengaged:+ — $fengaged}" "$slug" "$from" "$title" "${_IC_ASK:-$fmode}" "$body_set"
        fi
        return 0 ;;
      away)
        printf '    ↩ %s a session of `%s` on `%s`, active %s ago — the letter is that session'"'"'s;\n' "$fwhat" "$canon" "$fa" "$(_intercom_ago "$fb")"
        printf '       it cannot be woken from here: the letter reaches it as one line with the next message there, or at its next `check`.\n'
        return 0 ;;
      gone)
        printf '    ↩ %s is gone — an ordinary letter.\n' "$fwhy" ;;
    esac
  fi
  local live wlive start choice verdict wname wstatus why wmode wsid
  [ "$rows_read" -eq 1 ] || rows="$(_intercom_session_rows "$canon")"
  live="$(intercom_live_sessions "$canon" "$rows")"
  # A letter on the topic of a live focused session here is that session's
  # (intercom-focused-topic, DL #4): it alone is woken, by the rule of any
  # session the owner may sit at, and no intercom session is started for it.
  if [ -n "$topic" ]; then
    local holder hname hstatus hsid hupd engaged
    holder="$(intercom_topic_holder "$canon" "$topic" "$rows")"
    if [ -n "$holder" ]; then
      IFS=$'\037' read -r hname hstatus hsid hupd <<<"$holder"
      printf '    🎯 on the topic of the focused session %s of `%s`, «%s» — the letter is that session'"'"'s alone.\n' "$hname" "$canon" "$topic"
      if engaged="$(_intercom_hold "$hstatus" "$hupd" "$hsid" "" "$canon")"; then
        _ic_held_line "$hname" "$engaged" "$outfile"
      else
        _ic_wake_lines "$(_ic_addr "$hname" "$hsid")" "the focused session on «${topic}»${engaged:+ — $engaged}" "$slug" "$from" "$title" topic "$body_set" "$topic"
      fi
      return 0
    fi
    holder="$(intercom_topic_away "$canon" "$topic")"
    if [ -n "$holder" ]; then
      _ic_topic_away_lines "$canon" "$topic" "$holder"
      return 0
    fi
    ! _ic_waits_for_topic "$outfile" "$canon" "$topic" "    🎯 " || return 0
    printf '    🎯 topic «%s»: no live focused session of `%s` on this machine is on it, and none was active on another in the last %s h — an ordinary letter.\n' "$topic" "$canon" "$INTERCOM_PRESENCE_WINDOW_H"
  else
    # The sender who did not name a topic is shown the ones there are, before
    # any wake: a letter on one of them goes to that session alone (DL #2).
    local topics
    topics="$(intercom_focused_sessions "$canon" "$rows" | awk -F '\037' '$5 != "" { printf "%s%s «%s»", (n++ ? ", " : ""), $1, $5 }')"
    if [ -n "$topics" ]; then
      printf '    🎯 focused session(s) of `%s` here, by topic: %s.\n' "$canon" "$topics"
      printf '       If this letter is on one of those topics, say so before any wake — it then goes to that session alone:\n'
      printf '         intercom topic %s/%s '"'"'<topic>'"'"'\n' "$canon" "$slug"
    fi
  fi
  # Nobody waits on it by its envelope: deferred. It wakes nobody and starts no
  # intercom session, and the sender is told so with the one command that changes
  # it (intercom-start-only-for-orchestration, DL #3). A note to the project
  # itself keeps its own rules below; one a program wrote there is no note, and goes
  # by the rules of any letter (intercom-work-list-and-deferral, DL #12).
  local note_from="$from"
  [ "$program" -eq 0 ] && [ -z "${_IC_HOME:-}" ] || note_from=""
  if [ "$canon" != "$note_from" ] && [ -z "$waits" ]; then
    [ -z "$live" ] || printf '    📣 live session(s) of `%s` on this machine: %s\n' "$canon" "$(_ic_live_list "$live")"
    _ic_deferred_lines "$canon" "$slug" "$body_set" "$live"
    [ -z "$topic" ] || _ic_open_lines "$canon" "$topic"
    return 0
  fi
  start="$(intercom_mail_route "$canon" "$live" "$note_from")"
  [ -z "$live" ] || printf '    📣 live session(s) of `%s` on this machine: %s\n' "$canon" "$(_ic_live_list "$live")"
  if [ "${start%%$'\037'*}" = elsewhere ]; then
    _ic_elsewhere_lines "$canon" "$start" "$body_set"
  elif [ "${start%%$'\037'*}" = start ]; then
    # No intercom session of it is live here: the sender starts one — in any
    # project with a checkout here, no key (intercom-session-no-key) — and it
    # takes the letter on its first turn — so nobody else is woken
    # (intercom-session-wake, DL #11). After a scaffold the start waits for the
    # body, as a wake does.
    # The command on the line of the 📮 label, which a filter by the label keeps
    # (DL #2 of intercom-wake-bypasses-send), and again second and last but one.
    local scmd
    scmd="$(intercom_mail_start_cmd "${start#start$'\037'}")"
    if [ "$body_set" -eq 1 ]; then
      printf '    📮 no intercom session of `%s` is live here — start it with your shell tool now: %s\n' "$canon" "$scmd"
      _IC_START_LINE="📮 start the intercom session of \`$canon\` now, with your shell tool, and wake no session (exit 5: queued, no error): $scmd"
    else
      printf '    📮 no intercom session of `%s` is live here — start it with your shell tool once the body is written — not before, or it reads a placeholder: %s\n' "$canon" "$scmd"
      _IC_START_LINE="📮 once the body is written, start the intercom session of \`$canon\` with your shell tool, and wake no session: $scmd"
    fi
    printf '       One intercom session per project and machine, so a second start does nothing; its first turn is\n'
    printf '       /vdm:intercom check, so no wake follows the start'
    if [ -n "$live" ]; then printf ', and no other session is woken.\n'; else printf '.\n'; fi
    # vdx, 2026-11-03: exit 4 is "the start was not confirmed": the agent did not
    # come up, whatever stopped it, and the text of its pane follows. One such case
    # has a move of its own (vdx, 2026-10-23): in a folder Claude Code has not
    # trusted on this machine a detached start starts nothing, and vdx prints the
    # command to run at a terminal. Whether it is trusted is the harness's own
    # record, read by vdx, not here.
    printf '       Exit 4: the agent did not start, whatever stopped it, and vdx prints why; the letter waits.\n'
    # vdx 0.63.0: at most N intercom sessions live per machine, the rest queued —
    # the brake the project key used to be (intercom-session-no-key, DL #2).
    printf '       Exit 5 is no error: the machine has its intercom sessions in full, vdx prints its `⏸ queued:` line\n'
    printf '       and starts this one when another closes; the letter waits in the inbox — nothing more to do.\n'
    printf '       In a checkout Claude Code does not trust yet it prints a command —\n'
    printf '       hand it to the user, who runs it once at a terminal and answers the trust prompt.\n'
  elif [ -n "$live" ]; then
    [ -z "$start" ] || printf '    %s.\n' "$(_ic_novdx_line "$canon" "$start")"
    # A letter to this project's own inbox is a note for its next session, not
    # mail: its intercom session is not woken for it (intercom-session-wake, DL #12),
    # and while an HQ session lives nobody is: that one takes no notes, and the
    # ordinary ones are not woken (hq-session-quiet, DL #4). Unless an intercom
    # session wrote it: nobody sat there to ask, and the HQ session is where the
    # owner sits, so that one is woken (hq-session-active, DL #1).
    wlive="$live"
    if [ "$canon" = "$note_from" ]; then
      # The answer to a session that is gone is the live HQ session's, as that one is.
      if { intercom_mail_session || [ -n "$for_session" ]; } && printf '%s\n' "$live" | awk -F '\t' '$4 == "hq" { f = 1 } END { exit !f }'; then
        wlive="$(printf '%s\n' "$live" | awk -F '\t' '$4 == "hq"')"
      elif [ "${!VDM_HQ_ENV:-}" = 1 ] || printf '%s\n' "$live" | awk -F '\t' '$4 == "hq" { f = 1 } END { exit !f }'; then
        wlive=""
      else
        wlive="$(printf '%s\n' "$live" | awk -F '\t' 'NF && $4 != "mail" && $4 != "stays"')"
      fi
    fi
    if [ -n "$wlive" ]; then
      choice="$(intercom_wake_choice "$canon" "$wlive")"
    else
      choice=$'wait\037\037\037a letter to your own project is a note for its next session, not mail for its intercom or HQ session'
    fi
    IFS=$'\037' read -r verdict wname wstatus why wmode wsid <<<"$choice"
    if [ "$verdict" = "wake" ]; then
      _ic_wake_lines "$(_ic_addr "$wname" "$wsid")" "$why" "$slug" "$from" "$title" "$wmode" "$body_set"
    else
      printf '       → do not wake here: %s.\n' "$why"
    fi
  else
    [ -z "$start" ] || printf '    %s.\n' "$(_ic_novdx_line "$canon" "$start")"
    # None live here is not none anywhere: a session on the owner's other
    # machine is named, with how long ago it was active (intercom-session-wake).
    local seen
    seen="$(intercom_seen_elsewhere "$canon")"
    [ -z "$seen" ] || printf '    📣 %s.\n' "$(intercom_elsewhere_line "$canon" "$seen")"
    # Waited on, and nothing to start here: the move if nobody takes it, on the
    # machine where the recipient works (intercom-work-list-and-deferral, DL #6).
    [ "$canon" = "$note_from" ] || _ic_remote_start_lines "$canon" 0 "    "
  fi
}

# _ic_norm_at <time> — YYYY-MM-DDTHH:MM[:SS]Z as YYYY-MM-DDTHH:MM:SSZ, the form
# _intercom_epoch_utc reads; fails on anything else, or on a time that does not exist.
_ic_norm_at() {
  local t="$1"
  case "$t" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]Z) t="${t%Z}:00Z" ;;
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z) ;;
    *) return 1 ;;
  esac
  [ "$(_intercom_iso_utc "$(_intercom_epoch_utc "$t" 2>/dev/null)" 2>/dev/null)" = "$t" ] || return 1
  printf '%s' "$t"
}

# _ic_norm_done_by <value> <wake-at> — when the deed of a letter for a time is to
# be done, in the form of `wake-at:`: a UTC time as --at takes it, or a span after
# the letter's time — <n>m, <n>h, <n>d. A span is the safer form for an author: a
# UTC time written by hand is where a local date slips in. Fails on anything else.
_ic_norm_done_by() {
  local v="$1" n e
  case "$v" in
    *[0-9][mhd])
      n="${v%?}"
      case "$n" in ''|*[!0-9]*) return 1 ;; esac
      n=$((10#$n))
      case "$v" in *m) n=$((n * 60)) ;; *h) n=$((n * 3600)) ;; *d) n=$((n * 86400)) ;; esac
      e="$(_intercom_epoch_utc "$2")"
      [ -n "$e" ] || return 1
      _intercom_iso_utc "$((e + n))" ;;
    *) _ic_norm_at "$v" ;;
  esac
}

# _ic_missed_lines <done-by> <if-missed> <indent> — what a letter for a time is
# owed when its deed is not done: said by send to its author and by check to the
# session that does it. The rule that counts the deed as not done is the access
# layer's (its clock reads both fields), so the time it uses without done-by is
# not restated here.
_ic_missed_lines() {
  local by="$1" im="$2" ind="$3" when
  if [ -n "$by" ]; then when="by $by"; else when="by the access layer's default time"; fi
  if [ "$im" = owner ]; then
    printf '%s⌛ to be closed %s — pickup, reply, or release --note; not closed, the deed is not done, and the owner is woken (if-missed: owner)\n' "$ind" "$when"
  elif [ -n "$by" ]; then
    printf '%s⌛ to be closed %s — pickup, reply, or release --note; not closed, the deed is not done: nobody is woken (no --if-missed)\n' "$ind" "$when"
  fi
}

# _ic_remote_start_lines <identity> <minutes since the letter was written> <indent>
# — a waited-on letter whose recipient has no intercom session to start or wake
# here: the line that starts one on the machine where it works. The owner,
# 2026-11-30 (Q3): the sender sees nobody took an urgent letter and raises the
# recipient itself, here or with `vdx ai@<machine>`; the user gets the command
# only when the start failed (exit 4) or the machine is full (exit 5). The 15
# minutes are the quiet window intercom keeps for sessions a person may sit at.
# Nothing when no transcript of the recipient on another machine names its vdx
# host (intercom_remote_start).
_ic_remote_start_lines() {
  local rs rh rc rm
  rs="$(intercom_remote_start "$1")"
  [ -n "$rs" ] || return 0
  IFS=$'\037' read -r rh rc rm <<<"$rs"
  if [ "${2:-0}" -ge 15 ]; then
    printf '%s⏱ waited on and untaken for %s: start its intercom session on `%s` with your shell tool:\n' "$3" "$(_intercom_ago "$2")" "$rm"
  else
    printf '%s⏱ waited on: if nobody takes it within 15 min, start its intercom session on `%s` with your shell tool:\n' "$3" "$rm"
  fi
  printf '%s    %s\n' "$3" "$(intercom_remote_start_cmd "$rh" "$rc")"
  printf '%s  Exit 4 (it did not start) or 5 (that machine is full, the start is queued): only then hand the user that line.\n' "$3"
}

# _ic_elsewhere_lines <identity> <intercom_mail_route line> <body written: 1|0> — an
# intercom session of the recipient is at work on another machine: no second one is
# started here, and the letter is not left to a transcript's word that it still is.
_ic_elsewhere_lines() {
  local clone mins m host cwd cmd when="now"
  IFS=$'\037' read -r _ clone mins m host cwd <<<"$2"
  cmd="$(intercom_elsewhere_cmd "$host" "$cwd" "$clone")"
  [ "$3" -eq 1 ] || when="once the body is written, not before"
  printf '    📮 the intercom session of `%s` was active %s ago on `%s` — no second one is started here; with your shell tool, %s: %s\n' \
    "$1" "$(_intercom_ago "$mins")" "$m" "$when" "$cmd"
  printf '       It leaves that session at work, starts one there if it has closed, and starts one here only when that\n'
  printf '       machine does not answer. Wake no other session. Untaken after 15 min: intercom sent.\n'
  _IC_START_LINE="📮 the intercom session of \`$1\` works on \`$m\`: run this with your shell tool, $when, and start or wake nothing else: $cmd"
}

# _ic_novdx_line <identity> <novdx line of intercom_mail_start> — why its
# intercom session is not started from here: the vdx here holds no machine limit.
_ic_novdx_line() {
  local kind clone ver
  IFS=$'\037' read -r kind clone ver <<<"$2"
  printf '📮 no intercom session of `%s` is started from here (%s): vdx here is %s, and only %s or later keeps them to a limit per machine; the letter goes as without it' \
    "$1" "$clone" "$ver" "$INTERCOM_VDX_MIN"
}

# "name (status), name (status, mail), name (status, mail, stays), name (status, hq)"
# from intercom_live_sessions lines.
_ic_live_list() {
  printf '%s\n' "$1" | awk -F '\t' '{ printf "%s%s (%s%s)", (NR > 1 ? ", " : ""), $1, $2, ($4 == "mail" ? ", mail" : ($4 == "stays" ? ", mail, stays" : ($4 == "hq" ? ", hq" : ""))) }'
}

# _ic_addr <name> <session id> — the session as the cross-session message tool
# addresses it (intercom-session-by-id, Sidetrack #1). The harness derives a
# session's name, and two live sessions here may share it; the tool then wants the
# name with the row's ref, `<name> [ref]`, which only its own listing shows — the
# ref is in no file here. The listing shows each row's tmux pane too, and that the
# session file carries: named, it picks the row. One live session by that name:
# the name alone, as ever. Session files are read only where the name matches.
_ic_addr() {
  local name="$1" sid="$2" dir f pid fsid tmux started n=0 row=""
  [ -n "$name" ] || return 0
  dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions"
  if [ -d "$dir" ] && command -v jq >/dev/null 2>&1; then
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      case "${f##*/}" in *.sync-conflict-*) continue ;; esac
      IFS=$'\037' read -r pid fsid tmux started < <(
        jq -r --arg n "$name" 'select(.name == $n)
          | [(.pid // "" | tostring), (.sessionId // ""), (.tmux // ""), ((.startedAt // "") | tostring)] | join("\u001f")' "$f" 2>/dev/null
      ) || continue
      case "$pid" in ''|*[!0-9]*) continue ;; esac
      kill -0 "$pid" 2>/dev/null || continue
      n=$((n + 1))
      [ -n "$sid" ] && [ "$fsid" = "$sid" ] || continue
      if [ -n "$tmux" ]; then
        row="the row with tmux $tmux"
      else
        case "$started" in
          ''|*[!0-9]*) ;;
          *) row="the row started $(_intercom_ago $(( ($(_intercom_now) - started / 1000) / 60 ))) ago" ;;
        esac
      fi
    done < <(grep -lF -e "\"name\":\"$name\"" -e "\"name\": \"$name\"" "$dir"/*.json 2>/dev/null)
  fi
  if [ "$n" -lt 2 ]; then printf '%s' "$name"; return 0; fi
  printf '%s [ref] (%s live sessions here go by %s, and the bare name does not say which: the ref is in %s of your agent listing — Claude Code: ListAgents)' \
    "$name" "$n" "$name" "${row:-the row of that session — not found from here; ask the user which}"
}

# _ic_wake_lines <address> <why> <slug> <from> <title> <mode> <body set> [<topic>]
# — the lines of `send` that wake one session: which, when, and the pointer.
_ic_wake_lines() {
  printf '       → wake one: %s — %s.\n' "$1" "$2"
  if [ "$7" -eq 1 ]; then
    printf '         Wake it now with your cross-session message tool (Claude Code: SendMessage).\n'
  else
    printf '         Wake it once the body is written — not before, or it reads a placeholder —\n'
    printf '         with your cross-session message tool (Claude Code: SendMessage).\n'
  fi
  printf '         It is a pointer; the inbox stays the truth. Text, first line self-contained:\n'
  printf '         %s\n' "$(_ic_pointer "$3" "$4" "$5" "$6" "${8:-}")"
}

# _ic_topic_away_lines <identity> <topic> <intercom_topic_away line> — the letter is on the
# topic of a focused session on another machine: nobody is woken or started here for it
# (intercom-topic-other-machine, DL #2).
_ic_topic_away_lines() {
  local m sid mins
  IFS=$'\037' read -r m sid mins <<<"$3"
  printf '    🎯 on the topic «%s» of a focused session of `%s` on `%s`, active %s ago — the letter is that session'"'"'s alone;\n' "$2" "$1" "$m" "$(_intercom_ago "$mins")"
  printf '       it cannot be woken from here: the letter reaches it as one line with the next message there, or at its next `check`.\n'
}

# _ic_held_line <session> <reason> <letter> — why the one session a letter is for is not
# woken, and how the letter reaches it all the same (_intercom_hold, which words the
# reason). With the owner there: their next message. In a session nobody sits at that
# message never comes, and the line used to promise it (intercom-hq-wakes-focused,
# Sidetrack #6): there it is the turn already running. A letter the window holds is
# noted, and the owner's next message here has this session wake that one (DL #5).
_ic_held_line() {
  case "$2" in
    midturn*)
      printf '       → no wake needed: %s is %s — nobody types there. The letter reaches it in that turn, after a tool call, as one line with its take.\n' "$1" "${2#midturn$'\037'}"
      printf '         Should it end first, the letter stays untaken in the inbox: intercom sent shows it.\n' ;;
    *)
      printf '       → do not wake here: %s is %s — you are likely at it; the letter reaches it as one line with your next message there.\n' "$1" "$2"
      ! intercom_held_note "$3" || printf '         Should the user'"'"'s next message here come first, a line with it tells you to wake that session then.\n' ;;
  esac
}
_ic_held_short() {
  case "$1" in
    midturn*) printf 'no wake needed: it is %s; it hears of the letter in that turn, after a tool call' "${1#midturn$'\037'}" ;;
    *)        printf 'do not wake here: it is %s' "$1" ;;
  esac
}

# _ic_deferred_lines <identity> <slug> [<body written: 1|0>] [<live>] — what the
# sender of a letter nobody waits on is told: that it is deferred, who takes it
# and when, and the one command that marks it waited on and reaches the recipient
# now. The owner (2026-11-28): such a letter is deferred, "but the agent that sent
# it has to understand it is deferred — let it decide whether that suits it".
# Measured the same day: of 714 intercom sessions in twelve days, 46 to 120
# handled only letters nobody waited on (intercom-start-only-for-orchestration,
# DL #2, #3). And it is told the price for this letter, not in general (the owner,
# 2026-11-30: «важно знает ли агент ключ --waits и цену отсутствия этого
# параметра»): whether an intercom session of the recipient is there to take it,
# and if none, where and when the recipient was last active
# (intercom-work-list-and-deferral, DL #7). <live> is the caller's own
# intercom_live_sessions output when it has it.
_ic_deferred_lines() {
  local id="$1" slug="$2" body="${3:-1}" live mrow mname mstatus seen mins m mode lastly
  if [ $# -ge 4 ]; then live="$4"; else live="$(intercom_live_sessions "$id")"; fi
  printf '    ⏸ deferred: nothing in its envelope says your work waits on this letter, so no intercom session is\n'
  printf '       started for it and you wake nobody.\n'
  mrow="$(printf '%s\n' "$live" | awk -F '\t' '$4 == "mail" || $4 == "stays" { print; exit }')"
  if [ -n "$mrow" ]; then
    IFS=$'\t' read -r mname mstatus _ <<<"$mrow"
    printf '       Its intercom session %s is live on this machine (%s): the letter is its work, and it takes it at its\n' "$mname" "$mstatus"
    printf '       next wake or check — busy, at once; idle, when something wakes it. No flag needed for that.\n'
  else
    seen="$(intercom_seen_elsewhere "$id" mail)"
    if [ -n "$seen" ]; then
      IFS=$'\037' read -r mins m mode <<<"$seen"
      printf '       On `%s` its intercom session was active %s ago: open there, it takes the letter at its next wake or\n' "$m" "$(_intercom_ago "$mins")"
      printf '       check; closed, the letter waits for the next one.\n'
    else
      if [ -n "$live" ]; then
        lastly="its sessions live here — $(_ic_live_list "$live") — hear of it as one line with the user's next message there"
      else
        seen="$(intercom_seen_elsewhere "$id")"
        if [ -n "$seen" ]; then
          IFS=$'\037' read -r mins m mode <<<"$seen"
          if [ -n "$m" ]; then lastly="it was last active $(_intercom_ago "$mins") ago on \`$m\`"
          else lastly="a session of it wrote its transcript $(_intercom_ago "$mins") ago (its machine is not recorded)"; fi
        else
          lastly="no session of it was active here or elsewhere in the last ${INTERCOM_PRESENCE_WINDOW_H} h"
        fi
      fi
      printf '       No intercom session of `%s` is live here or seen elsewhere; %s.\n' "$id" "$lastly"
      printf '       Without --waits the letter lies until its next session — one started for a letter that is waited on,\n'
      printf '       or one the user opens — and `sent` offers to wake it once it is 3 days old.\n'
    fi
  fi
  printf '       If your work waits on its answer (it blocks you, or has a hard deadline), say so'
  [ "$body" = 1 ] && printf ' now' || printf ' once the body is written'
  printf ', and it reaches the recipient at once:\n'
  printf '         intercom waits %s/%s '"'"'<what of yours waits on it>'"'"'\n' "$id" "$slug"
}

# _ic_focused_line <checkout> <topic> — the line that opens a focused session there on that
# topic: the one place it is written. The topic is that session's first prompt and what
# letters are compared with, so a task does not go into it (wrap-focused-start, DL #4).
_ic_focused_line() { printf 'vdx ai %s --focused %s' "$(intercom_sq "$1")" "$(intercom_sq "$2")"; }

# _ic_open_lines <identity> <topic> — for the sender of a deferred letter on a topic no
# session is on: the line for the user, should they be the one to open that session. Field
# case (2026-12-24): a sender put the whole task into the topic of such a line, and the
# owner had expected it in the letter. Silent with no checkout here, and to the recipient
# who names a topic: the line is the sender's to hand over. Whether this shell has vdx is
# not asked: the line is for the user's, and a topic is named only where vdx gives them
# (an eval, 2026-12-25: with no vdx on the agent's PATH it wrote the line itself).
_ic_open_lines() {
  local clone
  [ "$1" != "$(intercom_identity)" ] || return 0
  clone="$(_intercom_mail_clone "$1")"
  [ -n "$clone" ] || return 0
  printf '       If the user is to open a session of `%s` for it — not otherwise, the letter needs none — hand them this line\n' "$1"
  printf '       as it is: the task stays in the letter, and that session finds it by the topic:\n'
  printf '         %s\n' "$(_ic_focused_line "$clone" "$2")"
}

# _ic_topic_read <identity> <value> [<rows>] — sets _IC_TOPIC to the topic to write for
# what the sender gave, and _IC_TOPIC_READ to what they are told of it (_ic_topic_said).
_ic_topic_read() {
  _IC_TOPIC="$2"
  if [ $# -ge 3 ]; then _IC_TOPIC_READ="$(intercom_topic_read "$1" "$2" "$3")"
  else _IC_TOPIC_READ="$(intercom_topic_read "$1" "$2")"; fi
  case "$_IC_TOPIC_READ" in one$'\037'*) _IC_TOPIC="${_IC_TOPIC_READ#one$'\037'}" ;; esac
}
_ic_topic_said() {   # _ic_topic_said <identity>/<slug>
  local rest t
  case "${_IC_TOPIC_READ:-}" in
    one$'\037'*)
      printf '    🎯 the topic came with its session'"'"'s name or quotes: written as «%s», the topic alone.\n' "$_IC_TOPIC" ;;
    near$'\037'*)
      printf '    🎯 the topic is written as given, and it is not the topic of a live session, though it holds one. The letter is on it? Then:\n'
      rest="${_IC_TOPIC_READ#near$'\037'}"$'\037'
      while [ -n "$rest" ]; do
        t="${rest%%$'\037'*}"; rest="${rest#*$'\037'}"
        printf '         intercom topic %s %s\n' "$1" "$(intercom_sq "$t")"
      done ;;
  esac
}

# _ic_pointer <slug> <from> <title> <mode> [<topic>] — the wake text. Into a mail
# session it says what to do: the inbox is that session's work, and there are
# no steps of the user's in it to come first (intercom-session-wake, DL #4).
# Into an HQ session too, and the user sits there: their word only for a decision
# (hq-session-active).
# An intercom session is told the letter itself — `take <slug>`, not `check`: its
# inbox was handled already, and the wake is for this one letter
# (intercom-work-list-and-deferral, DL #2).
# Into a focused session (mode `topic`) it names the topic: that is why the
# session hears of this letter at all (intercom-focused-topic, DL #4). An answer
# (mode `reply`) says whose it is, for the same reason.
_ic_pointer() {
  if [ "$4" = mail ]; then
    printf '📬 intercom: `%s` from `%s` — %s. You are the intercom session: take it and handle it — /vdm:intercom take %s' "$1" "$2" "$3" "$1"
  elif [ "$4" = stays ]; then
    printf '📬 intercom: `%s` from `%s` — %s. You are the intercom session, and the user started or joined it: take it and handle it now — /vdm:intercom take %s; ask them here where the answer needs their decision' "$1" "$2" "$3" "$1"
  elif [ "$4" = hq ]; then
    printf '📬 intercom: `%s` from `%s` — %s. You are the HQ session: take it and handle it now — /vdm:intercom check; ask the user only where the answer needs their decision, in words, with your recommendation' "$1" "$2" "$3"
  elif [ "$4" = topic ]; then
    printf '📬 intercom: `%s` from `%s` — %s. On your topic «%s»: /vdm:intercom check — not urgent: the user'"'"'s pending steps come first' "$1" "$2" "$3" "$5"
  elif [ "$4" = reply ]; then
    printf '📬 intercom: `%s` from `%s` — %s. The answer to a letter of this session: /vdm:intercom check — not urgent: the user'"'"'s pending steps come first' "$1" "$2" "$3"
  elif [ "$4" = for ]; then
    printf '📬 intercom: `%s` from `%s` — %s. For this session: /vdm:intercom check — not urgent: the user'"'"'s pending steps come first' "$1" "$2" "$3"
  elif [ "$4" = ask ]; then
    printf '❓ intercom: `%s` from `%s` — %s. A question for the user on a letter of this session: /vdm:intercom check, then put it to them as written, in a plain message; a letter waits on the answer' "$1" "$2" "$3"
  elif [ "$4" = step ]; then
    printf '👣 intercom: `%s` from `%s` — %s. A step for the user on a letter of this session: /vdm:intercom check, then tell them, its line ready to paste; a letter waits on it' "$1" "$2" "$3"
  else
    printf '📬 intercom: `%s` from `%s` — %s. Read: /vdm:intercom check — not urgent: the user'"'"'s pending steps come first' "$1" "$2" "$3"
  fi
}

# `sent` — the sender's half of "delivery is not receipt": every letter this
# agent wrote that is still lying in somebody's inbox, oldest first, and
# whether its recipient has a session alive to be woken right now.
cmd_sent() {
  local id list n
  id="$(intercom_identity)"
  list="$(intercom_sent_list "$id")"
  if [ -z "$list" ]; then
    printf '📤 intercom: nothing from `%s` is waiting — every letter it sent has been picked up.\n' "$id"
    return 0
  fi
  n="$(printf '%s\n' "$list" | wc -l | tr -d ' ')"
  local nd
  nd="$(printf '%s\n' "$list" | awk -F '\t' '$7 != ""' | wc -l | tr -d ' ')"
  if [ "$nd" -gt 0 ]; then
    printf '📤 intercom: %s letter(s) from `%s` not picked up yet (oldest first); %s of them read and deferred by the recipient — nobody to wake for those:\n\n' "$n" "$id" "$nd"
  else
    printf '📤 intercom: %s letter(s) from `%s` not picked up yet (oldest first):\n\n' "$n" "$id"
  fi
  local age inbox slug title file deferred live lines choice start verdict wname wstatus why wmode wsid taken seen="" cache=""
  local rc hclone hmins hm hhost hcwd
  local ts tstate ttopic hname hstatus hsid hupd engaged fstate fa fb fc wake now
  now="$(_intercom_iso_utc "$(_intercom_now)")"
  while IFS=$'\t' read -r age inbox slug title file wake deferred; do
    [ -n "$inbox" ] || continue
    printf '  • %sd  %s/%s — %s\n' "$age" "$inbox" "$slug" "$title"
    # Read and released with a note (`release --note`, `step`): the recipient has
    # said what the letter waits for, and a wake or a started intercom session
    # does not end that wait — it finds the letter deferred and closes with
    # nothing done (intercom-sent-ignores-deferred, DL #1, #3, #7). The envelope's
    # `status:` stays `pending` all the while, so this line is where the sender
    # learns it (DL #4).
    if [ -n "$deferred" ]; then
      case "${deferred#* }" in
        "for the user:"*)
          printf '      read, and deferred by the recipient at %s until its user takes a step — %s: nobody to wake or start\n' \
            "${deferred%% *}" "${deferred#* for the user: }" ;;
        *)
          printf '      read, and deferred by the recipient at %s — %s: it waits on that, so nobody is woken or started\n' \
            "${deferred%% *}" "${deferred#* }" ;;
      esac
      continue
    fi
    if [ -n "$(intercom_fm_field "$file" ask)" ] && why="$(intercom_withdrawn "$file")"; then
      printf '      taken back at %s: nobody to wake\n' "$(intercom_fm_field "$why" created)"
      continue
    fi
    # A letter for a time not come yet is nobody's, however old: the access layer's
    # clock raises the recipient's intercom session at its time, and a wake offered
    # at three days old would raise it before (crystal intercom-dated-letter-if-missed).
    [ "$wake" != "-" ] || wake=""
    if intercom_not_yet "$wake" "$now"; then
      printf '      ⏰ for %s: nobody'"'"'s until then — the access layer'"'"'s clock raises its intercom session at that time; nobody to wake or start now\n' "$wake"
      continue
    fi
    intercom_wake_here "$wake" "$(intercom_fm_field "$file" wake-on)" "$(intercom_fm_field "$file" standby-at)"
    if intercom_not_yet "$_IC_WAKE_HERE" "$now" && [ -z "$(intercom_fm_field "$file" taken)" ]; then
      printf '      ⏰ due since %s, for %s: the access layer'"'"'s clock raises its intercom session there, and here only from %s; nobody to wake or start now\n' \
        "$wake" "$(_ic_on_name "$file")" "$_IC_WAKE_HERE"
      continue
    fi
    taken="$(intercom_letter_mark "$file")"
    if [ -n "$taken" ]; then
      # A letter whose session is gone waits for nobody: the wake below goes on,
      # and the session it reaches takes the letter over.
      case "$(intercom_mark_state "$taken")" in
        gone)      printf '      taken by %s at %s — that session is gone: the session there takes it over with take --force\n' \
                     "${taken%% *}" "$(intercom_mark_time "$taken")" ;;
        unchecked) printf '      taken by %s at %s — not checked from here, nobody to wake\n' "${taken%% *}" "$(intercom_mark_time "$taken")"
                   continue ;;
        # No session id, and no session by that name: one resumed since goes by
        # another name, so this is no ground for a wake (intercom-session-by-id, DL #3).
        unsure)    printf '      taken by %s at %s — no session by that name there, and the mark carries no session id: not checked from here, nobody to wake\n' \
                     "${taken%% *}" "$(intercom_mark_time "$taken")"
                   continue ;;
        *)         printf '      taken by %s at %s — in work, nobody to wake\n' "${taken%% *}" "$(intercom_mark_time "$taken")"
                   continue ;;
      esac
    fi
    # The answer to a letter of a session still there: that session's, as in
    # `send` (intercom-hitl-via-initiator, DL #4). One that is gone: ordinary.
    IFS=$'\037' read -r fstate fa fb fc <<<"$(intercom_letter_for "$file")"
    local fwhat="for" fmode=for
    if [ -n "$fstate" ] && intercom_is_answer "$file"; then fwhat="the answer to a letter of"; fmode=reply; fi
    case "$fstate" in
      live)
        local fref="" fwaited=""
        [ "$fmode" != reply ] || fref="$(intercom_fm_field "$file" reply-to)"
        [ -z "$fref" ] || fwaited="$(intercom_fm_field "$(intercom_find_letter "$fref" | sed -n 1p)" waits)"
        if engaged="$(_intercom_hold "$fb" "$fc" "$(intercom_fm_field "$file" for-session)" "$fwaited" "$inbox")"; then
          case "$engaged" in midturn*) ;; *) intercom_held_note "$file" ;; esac
          printf '      %s the session %s — %s\n' "$fwhat" "$fa" "$(_ic_held_short "$engaged")"
        else
          case "$(intercom_fm_field "$file" ask)" in
            '')   ;;
            step) fmode=step ;;
            *)    fmode=ask ;;
          esac
          printf '      %s the session %s%s → wake it with SendMessage: %s\n' \
            "$fwhat" "$(_ic_addr "$fa" "$(intercom_fm_field "$file" for-session)")" "${engaged:+ ($engaged)}" "$(_ic_pointer "$slug" "$id" "$title" "$fmode")"
        fi
        continue ;;
      away)
        printf '      %s a session on `%s`, active %s ago — it cannot be woken from here\n' "$fwhat" "$fa" "$(_intercom_ago "$fb")"
        continue ;;
    esac
    # On the topic of a live focused session here: that session alone is
    # woken, and no intercom session is started (intercom-focused-topic, DL #4).
    ts="$(intercom_letter_topic "$file")"
    case "${ts%%$'\037'*}" in
      held)
        IFS=$'\037' read -r tstate ttopic hname hstatus hsid hupd <<<"$ts"
        if engaged="$(_intercom_hold "$hstatus" "$hupd" "$hsid" "" "$inbox")"; then
          case "$engaged" in midturn*) ;; *) intercom_held_note "$file" ;; esac
          printf '      on the topic «%s» of the focused session %s — %s\n' "$ttopic" "$hname" "$(_ic_held_short "$engaged")"
        else
          printf '      on the topic «%s» of the focused session %s%s → wake it with SendMessage: %s\n' \
            "$ttopic" "$(_ic_addr "$hname" "$hsid")" "${engaged:+ ($engaged)}" "$(_ic_pointer "$slug" "$id" "$title" topic "$ttopic")"
        fi
        continue ;;
      away)
        IFS=$'\037' read -r tstate ttopic hname hsid hupd <<<"$ts"
        printf '      on the topic «%s» of a focused session on `%s`, active %s ago — it cannot be woken from here\n' "$ttopic" "$hname" "$(_intercom_ago "$hupd")"
        continue ;;
      free)
        printf '      topic «%s» — no live focused session here is on it: an ordinary letter\n' "${ts#free$'\037'}" ;;
    esac
    # Nobody waits on it, and it is under 3 days old: deferred, as `send` said, and
    # nobody is woken. Past that it is offered a wake below, so a deferred letter
    # does not lie in a project nobody opens (DL #3).
    if [ "$inbox" != "$id" ] && [ "${age:-0}" -lt 3 ] && [ -z "$(intercom_fm_field "$file" waits)" ]; then
      printf '      deferred — nothing says your work waits on it, so nobody is woken; past 3 days a wake is offered here. If it does: intercom waits %s/%s '"'"'<what waits on it>'"'"'\n' "$inbox" "$slug"
      continue
    fi
    # One lookup per recipient, not per letter — bash 3.2 has no maps, so a
    # plain "<inbox>=<live>\x1e<choice>\x1e<start>" list stands in for one.
    case "$seen" in
      *"|$inbox|"*) live="$(printf '%s\n' "$cache" | awk -F '=' -v k="$inbox" '$1 == k { sub(/^[^=]*=/, ""); print; exit }')" ;;
      *) lines="$(intercom_live_sessions "$inbox")"
         live="$(printf '%s' "$lines" | cut -f1 | paste -sd ',' - | sed 's/,/, /g')"
         start="$(intercom_mail_route "$inbox" "$lines" "$id")"
         case "$start" in start$'\037'*|elsewhere$'\037'*) rc=0 ;; *) rc=1 ;; esac
         if [ "$rc" -eq 0 ]; then
           live="${live}"$'\036'     # the start replaces the wake (DL #11): no choice to make
         elif [ -n "$live" ]; then
           live="${live}"$'\036'"$(intercom_wake_choice "$inbox" "$lines")"
         else
           # Kept as "=<line>": an empty live list, and what can be said instead.
           live=$'\036'"$(intercom_elsewhere_line "$inbox")"
         fi
         live="${live}"$'\036'"${start}"
         seen="${seen}|$inbox|"; cache="${cache}${inbox}=${live}
" ;;
    esac
    start="${live##*$'\036'}"; live="${live%$'\036'*}"
    choice="${live#*$'\036'}"; live="${live%%$'\036'*}"
    if [ "${start%%$'\037'*}" = elsewhere ]; then
      IFS=$'\037' read -r _ hclone hmins hm hhost hcwd <<<"$start"
      printf '      its intercom session was active %s ago on `%s` → no second one here; with your shell tool: %s\n' \
        "$(_intercom_ago "$hmins")" "$hm" "$(intercom_elsewhere_cmd "$hhost" "$hcwd" "$hclone")"
      continue
    fi
    if [ "${start%%$'\037'*}" = start ]; then
      printf '      no intercom session of it is live here → start it with your shell tool (exit 5: queued, no error): %s\n' \
        "$(intercom_mail_start_cmd "${start#start$'\037'}")"
      continue
    fi
    [ -z "$start" ] || printf '      %s\n' "$(_ic_novdx_line "$inbox" "$start")"
    if [ -n "$live" ]; then
      IFS=$'\037' read -r verdict wname wstatus why wmode wsid <<<"$choice"
      if [ "$verdict" = "wake" ]; then
        printf '      live now: %s → wake one: %s (%s) with SendMessage: %s\n' \
          "$live" "$(_ic_addr "$wname" "$wsid")" "$why" "$(_ic_pointer "$slug" "$id" "$title" "$wmode")"
      else
        printf '      live now: %s — do not wake here: %s\n' "$live" "$why"
      fi
    else
      printf '      %s\n' "$choice"
      # Waited on, nobody to start or wake here (intercom-work-list-and-deferral, DL #6).
      if [ "$inbox" != "$id" ] && [ -n "$(intercom_fm_field "$file" waits)" ]; then
        _ic_remote_start_lines "$inbox" "$(_ic_letter_minutes "$file")" "      "
      fi
    fi
  done <<<"$list"
}

# _ic_letter_minutes <letter> — minutes since its `created:`; 0 when unreadable.
_ic_letter_minutes() {
  local c e m
  c="$(intercom_fm_field "$1" created)"; c="${c%%.*}"; c="${c%Z}Z"
  e="$(_intercom_epoch_utc "$c")"
  [ -n "$e" ] || { printf '0'; return 0; }
  m=$(( ($(_intercom_now) - e) / 60 )); [ "$m" -ge 0 ] || m=0
  printf '%s' "$m"
}

# _ic_own_notes <top> — the notes this session wrote that have no commit, one
# path per line, relative to the work tree's <top> (notes-ride-unnamed-commit,
# DL #3). A note is what lib/crystal-path.sh calls one (vdm_note_filter: a
# crystal's files, .claude/memory/). "Wrote" is what this session's transcript
# says: a Write, Edit, MultiEdit or NotebookEdit call on the file, or a Bash call
# that names it and writes — write_text, .write(, sed -i, perl -i, tee, a
# redirect into it, mv/cp/rm/touch (seven of nine sessions wrote their workitem
# through Bash: late-grow DL #6). A file another session changed is not named:
# committing it would sweep that session's work in under this one's message.
# Exit 2: no transcript of this session here, so nothing can be said.
_ic_own_notes() {
  local top="$1" sid="${CLAUDE_CODE_SESSION_ID:-}" tf="" f lib dirty rtop p kind w pre esc own=""
  case "$sid" in ''|*[!A-Za-z0-9_-]*) return 2 ;; esac
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"/*/"$sid".jsonl; do
    [ -f "$f" ] && { tf="$f"; break; }
  done
  [ -n "$tf" ] || return 2
  lib="$_INTERCOM_LIB_DIR/../lib/crystal-path.sh"
  [ -f "$lib" ] || return 0
  # --no-optional-locks: a read must not write the index back (a Syncthing-carried
  # repository makes that write a conflict copy). The flag, not the variable: this
  # runs when the assistant calls close, never from a hook, and
  # tests/hook-index-writes.test.sh vouches only for guards a hook reaches.
  dirty="$( cd "$top" 2>/dev/null && . "$lib" 2>/dev/null \
            && git --no-optional-locks status --porcelain -z --no-renames --untracked-files=all 2>/dev/null \
               | LC_ALL=C tr '\0' '\n' | LC_ALL=C cut -c4- | vdm_note_filter "$top" )"
  [ -n "$dirty" ] || return 0
  rtop="$(cd "$top" 2>/dev/null && pwd -P)"
  local writes
  writes="$(jq -rR 'fromjson? | select(.type == "assistant") | .message.content[]? | select(.type? == "tool_use")
    | if (.name | test("^(Write|Edit|MultiEdit|NotebookEdit)$")) then "F\t" + ((.input.file_path // .input.notebook_path // "") | tostring)
      elif .name == "Bash" then "B\t" + ((.input.command // "") | tostring | gsub("[\n\t]"; " "))
      else empty end' "$tf" 2>/dev/null)"
  [ -n "$writes" ] || return 0
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    esc="$(printf '%s' "$p" | sed 's/[][\.*^$+?(){}|]/\\&/g')"
    while IFS=$'\t' read -r kind w; do
      case "$kind" in
        F) case "$w" in */"$p") ;; *) continue ;; esac
           pre="${w%/"$p"}"
           [ "$pre" = "$top" ] || [ "$(cd "$pre" 2>/dev/null && pwd -P)" = "$rtop" ] || continue ;;
        B) case "$w" in *"$p"*) ;; *) continue ;; esac
           printf '%s' "$w" | grep -qE "write_text|\.write\(|sed -i|perl -[a-z]*i|(^|[ ;&|(])(mv|cp|rm|touch|git mv|git rm) |(>|tee )[^|;&]*$esc" || continue ;;
        *) continue ;;
      esac
      own="${own}${p}"$'\n'; break
    done <<<"$writes"
  done <<<"$dirty"
  printf '%s' "$own"
}

# _ic_commit_helper — how this session calls git-guard-prepare: by name where PATH has it,
# else by its path. PATH is built once a session, and a build cut short leaves plugins'
# bin/ out (git-guard-helper-path-unmounted, sidetrack #1), so «not on PATH» is not «no
# vdm-git»: 3 of the 439 sessions that ran close in December 2026. Which version: the one
# this session loaded — the harness marks its folder with .in_use/<pid of the session> —
# and only without a mark the installed one, which may be newer than the session's hooks
# (DL #1 there). Exit 1: vdm-git is not installed. Exit 2: it is, and the helper is not there.
_ic_commit_helper() {
  local plugins="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins" pid="${CLAUDE_PID:-}" root known=""
  if command -v git-guard-prepare >/dev/null 2>&1; then printf 'git-guard-prepare\n'; return 0; fi
  case "$pid" in *[!0-9]*) pid="" ;; esac
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    known=1
    [ -f "$root/bin/git-guard-prepare" ] && [ -x "$root/bin/git-guard-prepare" ] || continue
    printf '%s\n' "$root/bin/git-guard-prepare"; return 0
  done < <(
    [ -z "$pid" ] || for root in "$plugins"/cache/*/vdm-git/*/.in_use/"$pid"; do
      [ -e "$root" ] && printf '%s\n' "${root%/.in_use/*}"
    done
    jq -r '.plugins | to_entries[] | select(.key | startswith("vdm-git@")) | .value[]?.installPath // empty' \
      "$plugins/installed_plugins.json" 2>/dev/null
  )
  [ -z "$known" ] || return 2
  return 1
}

# _ic_config_grant — «commit» when the committed config of this project names it under
# git-guard.assistant. The grant has one reader, the helper (git-commit-privilege, DL #2);
# this one is asked only when there is no helper to ask, and it lets nobody commit: it
# decides whether a line is said.
_ic_config_grant() {
  local top cfg
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  cfg="$(. "$_INTERCOM_LIB_DIR/../lib/config-path.sh" 2>/dev/null && resolve_config_path)"
  [ "${cfg#"$top"/}" != "$cfg" ] || return 0
  git -C "$top" show "HEAD:${cfg#"$top"/}" 2>/dev/null \
    | jq -r '.["git-guard"].assistant | if type == "array" then .[] else . end | select(. == "commit")' 2>/dev/null
  return 0
}

# _ic_close_notes <why> — where the project lets the assistant commit, the notes
# this session wrote are committed before it ends (notes-ride-unnamed-commit,
# DL #3). Field case (the machines agent, 2026-12-17): 142 lines in two crystals
# waited up to 20 days, left by ten sessions, nine of them intercom sessions that
# ended on «the main session will commit»; the main session's next commit names
# its own paths and takes none of them. So close keeps the session open, like a
# letter nobody took: a call printed as the session ends is a call nobody runs.
# <why> non-empty (--leave-notes): the session closes and the notes are named with
# it. No grant: nothing here — the session start names notes a day old.
# vdm-git installed and its helper nowhere: there is nothing to commit with, so the
# session closes, and one line names the notes.
_ic_close_notes() {
  local leave="$1" helper call grant top own rc paths="" cdp="" p
  helper="$(_ic_commit_helper)"; rc=$?
  [ "$rc" -ne 1 ] || return 0
  if [ -n "$helper" ]; then grant="$("$helper" --grant 2>/dev/null)"; else grant="$(_ic_config_grant)"; fi
  case $'\n'"$grant"$'\n' in *$'\n'commit$'\n'*) ;; *) return 0 ;; esac
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  own="$(_ic_own_notes "$top")"; rc=$?
  if [ "$rc" -eq 2 ]; then
    printf 'intercom: ⚠ no transcript of this session here — which notes it wrote is not known, none is checked for a commit\n' >&2
    return 0
  fi
  [ -n "$own" ] || return 0
  if [ -n "$leave" ]; then
    printf '📝 intercom: notes this session wrote stay without a commit — %s:\n' "$leave"
    printf '%s\n' "$own" | sed 's/^/     • /'
    return 0
  fi
  if [ -z "$helper" ]; then
    printf 'intercom: ⚠ notes this session wrote stay without a commit: the project lets the assistant commit, vdm-git is installed, and its git-guard-prepare was not found — %s\n' \
      "$(printf '%s\n' "$own" | awk 'NF { printf "%s%s", (n++ ? ", " : ""), $0 }')" >&2
    return 0
  fi
  call="$helper"
  case "$call" in *[!A-Za-z0-9/._-]*) call="$(intercom_sq "$call")" ;; esac
  while IFS= read -r p; do
    [ -n "$p" ] && paths="$paths $(intercom_sq "$p")"
  done <<<"$own"
  [ "$(pwd -P)" = "$(cd "$top" && pwd -P)" ] || cdp="cd $(intercom_sq "$top") && "
  {
    printf 'intercom: ✗ not closing — notes this session wrote have no commit, and this project lets the assistant commit:\n'
    printf '%s\n' "$own" | sed 's/^/     • /'
    printf '   No later commit takes them: each names its own paths. Commit these now, on their own:\n'
    printf '     %sgit add --%s && %s '"'<subject in the commit format of the project>'"' --%s\n' "$cdp" "$paths" "$call" "$paths"
    printf '   then close again. If a check or a hook refuses and you cannot fix it: close --leave-notes '"'"'<why>'"'"'.\n'
  } >&2
  return 1
}

# _ic_close_await <identity> — a session about to close that took no letter at all: the one
# it was started for may still be on its way from the machine that wrote it. 0: a file of
# the inbox came or changed, look again; 1: nothing to wait for, or nothing came.
# Field case (2026-12-09): a letter with a hard deadline was written on one machine and the
# session started on the other in the same command; it closed 38 s after the letter was
# written, never saw it, and the letter lay for 37 min. By transcripts of 2026-12-06…26:
# 270 letters waited on and written within 5 min before a start, 4 the session never saw,
# all written on another machine (intercom-mass-mail, DL #3). The wait is this command's,
# not a line for the agent. No longer than 90 s: arrivals measured take 4–82 s, and a
# shell tool stops a call at 2 min; one deadline a call, whatever comes meanwhile. Not
# where the store does not travel.
_IC_CLOSE_AWAIT=90; _IC_CLOSE_UNTIL=""
_ic_close_await() {
  local dir was sid="${CLAUDE_CODE_SESSION_ID:-}" step=3
  _intercom_sid_ok "$sid" && [ ! -e "$(intercom_taken_list "$sid")" ] || return 1
  _ic_sync_cmd >/dev/null || return 1
  case "${VDM_INTERCOM_CLOSE_AWAIT:-}" in ''|*[!0-9]*) ;; *) _IC_CLOSE_AWAIT="$VDM_INTERCOM_CLOSE_AWAIT"; step=1 ;; esac
  dir="$(intercom_inbox_dir "$1")"
  [ -n "$_IC_CLOSE_UNTIL" ] || _IC_CLOSE_UNTIL=$((SECONDS + _IC_CLOSE_AWAIT))
  was="$(ls -ln "$dir" 2>/dev/null)"
  while [ "$SECONDS" -lt "$_IC_CLOSE_UNTIL" ]; do
    sleep "$step"
    [ "$(ls -ln "$dir" 2>/dev/null)" = "$was" ] || return 0
  done
  return 1
}

# `close` — the intercom session ends itself once its inbox is handled
# (intercom-session-wake, DL #13): `vdx ai --close --waiting <n>`, n being the
# letters it took and leaves in the inbox for the owner — read from `taken:`,
# kept nowhere. A letter nobody took is a letter nobody handled, possibly one
# that came in after the last check: close refuses and names it. A letter from
# the project itself is a note for its next session and is left alone (DL #12).
# vdx finds the session to close among this process's ancestors, so it is run
# from here rather than handed back — as a child, not by `exec`: the output of
# this run is written out by the EXIT trap, which `exec` would skip.
cmd_close() {
  local leave=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --leave-notes) _intercom_need_value "$1" $# || exit 2; leave="$2"; shift 2 ;;
      *) _ic_die "close: unknown argument '$1'. Usage: intercom close [--leave-notes '<why>']" ;;
    esac
  done
  intercom_mail_session || _ic_die "close: this is not an intercom session (vdx ai --intercom) — nothing to close here."
  local id f kind from owner n=0 open="" passed=""
  id="$(intercom_identity)"
  # The open set is one function (intercom_letter_kind), read here, by check and
  # by open-set. Left for the owner and counted: taken by this session or by one
  # of this machine that is gone (intercom-taken-by-gone-session, DL #4; an old
  # mark nobody can check counts as gone — a count only shows the owner a letter,
  # a miss would hide one, intercom-session-by-id, DL #4), and released for a step
  # of theirs (intercom-owner-step-and-own-arrival, DL #3). Not open and not
  # counted: taken on the other machine, released with a note, the answer to a
  # session still there, on a focused session's topic, a note to itself.
  # Nothing open: the look is repeated while a letter may still be on its way.
  while :; do
    n=0; open=""; passed=""
    while IFS=$'\t' read -r kind _ f; do
      [ -n "$f" ] || continue
      case "$kind" in
        # Its own mark on a letter that became another session's: not the owner's, and
        # left on, it would refuse that session its letter (intercom-release-own-mark).
        mine)           owner="$(_ic_letter_owner "$f")"
                        if [ -z "$owner" ]; then n=$((n + 1)); else passed="${passed}$(_ic_passed_line "$f" "$owner")"$'\n'; fi ;;
        left|step)      n=$((n + 1)) ;;
        urgent|open)    from="$(intercom_fm_field "$f" from)"
                        open="${open}     • $(basename "$f" .md) — from ${from:-?}"$'\n' ;;
      esac
    done < <(intercom_inbox_kinds "$id")
    [ -z "$open$passed" ] || break
    _ic_close_await "$id" || break
  done
  if [ -n "$open" ]; then
    printf 'intercom: ✗ not closing — letters nobody has taken are in the inbox:\n%s' "$open" >&2
    printf '   Handle each (take it, then reply or pickup), take it and leave it for the owner, or release it\n' >&2
    printf '   with --note '"'"'<what it waits for>'"'"'; then close again.\n' >&2
    exit 1
  fi
  if [ -n "$passed" ]; then
    printf 'intercom: ✗ not closing — your mark is on letters that are another session'"'"'s now. Give each back, then close again:\n%s' "$passed" >&2
    exit 1
  fi
  _ic_close_notes "$leave" || exit 1
  command -v vdx >/dev/null 2>&1 || _ic_die "close: no vdx on PATH — the intercom session is vdx's to close."
  if intercom_stays_session; then
    # vdx leaves a session the owner started or joined open, and marks the count
    # (intercom-session-stays, DL #1): nothing here promises an end.
    printf '📮 intercom: inbox handled — %s letter(s) left for the owner; this session stays, the user started or joined it: vdx ai --close --waiting %s\n' "$n" "$n"
  else
    printf '📮 intercom: inbox handled — %s letter(s) left for the owner: vdx ai --close --waiting %s\n' "$n" "$n"
  fi
  vdx ai --close --waiting "$n"
  exit $?
}

# ---------------------------------------------------------------------------
# Topics (docs/tasks/intercom-focused-topic, DL #2, #5). The sender names the
# topic, `topics` shows what there is to name, `topic` names it afterwards or
# corrects it, and a correction is a miss — written into the letter, where the
# judgement was made, and counted by `topic-misses` for the review with vdx.
# ---------------------------------------------------------------------------

# `topics [<agent>]` — the topics of that agent's live focused sessions on this
# machine (this repository's without an argument, this session included), and of those
# active on another one.
cmd_topics() {
  [ $# -le 1 ] || _ic_die "topics: one agent at most. Usage: intercom topics [<agent>]"
  local canon rc lines own="" far m sid mins topic
  if [ -n "${1:-}" ]; then
    canon="$(intercom_resolve_target "$1")"; rc=$?
    [ "$rc" -eq 0 ] || _ic_die "topics: \"$1\" does not resolve to exactly one registered agent (intercom directory)."
  else
    canon="$(intercom_identity)"
    own="$(intercom_own_topic)"
  fi
  lines="$(intercom_focused_sessions "$canon")"
  far="$(intercom_topics_elsewhere "$canon")"
  if [ -z "$lines" ] && [ -z "$own" ] && [ -z "$far" ]; then
    printf '🎯 intercom: no live focused session of `%s` on this machine — a letter to it goes as an ordinary one here.\n' "$canon"
    return 0
  fi
  printf '🎯 intercom: focused sessions of `%s`, by topic:\n' "$canon"
  if [ -n "$own" ]; then printf '  • this session — «%s»\n' "$own"; _ic_topic_copy "$own"; fi
  local name status upd
  while IFS=$'\037' read -r name status sid upd topic; do
    [ -n "$name" ] || continue
    if [ -z "$topic" ]; then printf '  • %s — no topic: deaf to every letter\n' "$name"; continue; fi
    printf '  • %s — «%s»\n' "$name" "$topic"; _ic_topic_copy "$topic"
  done <<<"$lines"
  while IFS=$'\037' read -r m sid mins topic; do
    [ -n "$m" ] || continue
    printf '  • on `%s`, active %s ago — «%s»; it cannot be woken from here\n' "$m" "$(_intercom_ago "$mins")" "$topic"; _ic_topic_copy "$topic"
  done <<<"$far"
  printf '   A topic is compared whole, without the session'"'"'s name: copy the --topic line into send, or afterwards: intercom topic <letter> '"'"'<topic>'"'"'\n'
}
_ic_topic_copy() { printf '      --topic %s\n' "$(intercom_sq "$1")"; }

# `open-line '<topic>'` — the line that opens a focused session of this project on that
# topic, for a session leaving for one (/vdm:wrap). It prints and starts nothing: run by
# the agent itself, `vdx ai --focused` would change its own topic.
cmd_open_line() {
  local usage="Usage: intercom open-line '<topic>'" topic top
  [ $# -eq 1 ] || _ic_die "open-line: one topic, quoted. $usage" 2
  topic="$(_intercom_topic_clean "$1")"
  [ -n "$topic" ] || _ic_die "open-line: the topic is empty. $usage" 2
  _ic_no_flag open-line "$topic" "the topic" "$usage"
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || top="$PWD"
  printf '%s\n' "$(_ic_focused_line "$top" "$topic")"
}

# _ic_topic_letter <verb> <ref> — the one letter a reference names: this
# repository's inbox first for a bare slug, then the whole store; a letter
# still in an inbox before its archived namesake.
_ic_topic_letter() {
  local hits n
  case "$2" in
    */*) hits="$(intercom_find_letter "$2")" ;;
    *)   hits="$(intercom_find_letter "$(intercom_identity)/$2")"
         [ -n "$hits" ] || hits="$(intercom_find_letter "$2")" ;;
  esac
  [ -n "$hits" ] || _ic_die "$1: no letter '$2' in the store — a reference is <identity>/<slug>, or a bare <slug>."
  n="$(printf '%s\n' "$hits" | wc -l | tr -d ' ')"
  if [ "$n" -gt 1 ]; then
    local live
    live="$(printf '%s\n' "$hits" | grep -v '/_done/')"
    if [ "$(printf '%s' "$live" | grep -c .)" -eq 1 ]; then hits="$live"
    else _ic_die "$1: '$2' names $n letters — qualify it: <identity>/<slug>."
    fi
  fi
  # Closed there, and sync brought the file back: nothing to route, nobody to reach.
  ! intercom_leftover "$hits" || _ic_die "$1: '$2' is closed already — $(_ic_closed_by "$_IC_DONE_SAME"). The file in the inbox is a copy sync brought back."
  printf '%s' "$hits"
}

# _ic_waits_for_topic <letter> <inbox> <topic> <indent> — the letter one session of a
# project wrote to a focused session of it that has not opened yet: nobody else is woken,
# since another session here would take it from the one it is for; its author sees to it
# (intercom-reply-own-project-session, DL #4). Fails for any other letter.
_ic_waits_for_topic() {
  [ "$(intercom_fm_field "$1" from)" = "$2" ] && [ -n "$(intercom_fm_field "$1" from-session)" ] || return 1
  printf '%stopic «%s»: no focused session of `%s` is on it yet — the letter waits for one, whose start line names it. Wake nobody.\n' "$4" "$3" "$2"
}

# _ic_topic_route <letter> — after a letter's topic changed: whose it is now,
# and how it reaches that session.
_ic_topic_route() {
  local f="$1" slug from title id ts tstate ttopic hname hstatus hsid hupd engaged
  slug="$(basename "$f" .md)"
  from="$(intercom_fm_field "$f" from)"
  title="$(grep -m1 '^# ' "$f" 2>/dev/null | sed 's/^# //')"; [ -n "$title" ] || title="$slug"
  id="${f%/*}"; id="${id##*/}"
  ts="$(intercom_letter_topic "$f")"
  case "${ts%%$'\037'*}" in
    self)
      printf '    this session is on «%s» — the letter is yours: /vdm:intercom take %s\n' "${ts#self$'\037'}" "$slug"
      return 0 ;;
    held)
      IFS=$'\037' read -r tstate ttopic hname hstatus hsid hupd <<<"$ts"
      printf '    🎯 the focused session %s of `%s` is on «%s» — the letter is that session'"'"'s alone.\n' "$hname" "$id" "$ttopic"
      if engaged="$(_intercom_hold "$hstatus" "$hupd" "$hsid" "" "$id")"; then
        _ic_held_line "$hname" "$engaged" "$f"
      else
        _ic_wake_lines "$(_ic_addr "$hname" "$hsid")" "the focused session on «${ttopic}»${engaged:+ — $engaged}" "$slug" "$from" "$title" topic 1 "$ttopic"
      fi
      return 0 ;;
    away)
      IFS=$'\037' read -r tstate ttopic hname <<<"$ts"
      _ic_topic_away_lines "$id" "$ttopic" "$hname"
      return 0 ;;
    free)
      ! _ic_waits_for_topic "$f" "$id" "${ts#free$'\037'}" "    " || return 0
      printf '    topic «%s»: no live focused session of `%s` on this machine is on it, and none was active on another in the last %s h — an ordinary letter.\n' \
        "${ts#free$'\037'}" "$id" "$INTERCOM_PRESENCE_WINDOW_H" ;;
  esac
  local live start choice verdict wname wstatus why wmode wsid note_from="$from"
  ! intercom_program_letter "$f" || note_from=""
  # An ordinary letter nobody waits on is deferred here as in `send` (DL #3).
  if [ "$id" != "$note_from" ] && [ -z "$(intercom_fm_field "$f" waits)" ]; then
    _ic_deferred_lines "$id" "$slug" 1
    [ -z "$ts" ] || _ic_open_lines "$id" "${ts#free$'\037'}"
    return 0
  fi
  live="$(intercom_live_sessions "$id")"
  start="$(intercom_mail_route "$id" "$live" "$note_from")"
  if [ "${start%%$'\037'*}" = elsewhere ]; then
    _ic_elsewhere_lines "$id" "$start" 1
  elif [ "${start%%$'\037'*}" = start ]; then
    local scmd
    scmd="$(intercom_mail_start_cmd "${start#start$'\037'}")"
    printf '    📮 no intercom session of `%s` is live here — start it with your shell tool (exit 5: queued, no error): %s\n' "$id" "$scmd"
    _IC_START_LINE="📮 start the intercom session of \`$id\` now, with your shell tool, and wake no session (exit 5: queued, no error): $scmd"
  elif [ -n "$live" ]; then
    choice="$(intercom_wake_choice "$id" "$live")"
    IFS=$'\037' read -r verdict wname wstatus why wmode wsid <<<"$choice"
    if [ "$verdict" = wake ]; then
      _ic_wake_lines "$(_ic_addr "$wname" "$wsid")" "$why" "$slug" "$from" "$title" "$wmode" 1
    else
      printf '       → do not wake here: %s.\n' "$why"
    fi
  else
    printf '    no other live session of `%s` here — the letter waits for its next check.\n' "$id"
  fi
}

# `topic <letter> '<topic>'` — name the topic afterwards: the sender on a letter
# of its own in another inbox, or the recipient on one in its own (an intercom
# session handing a letter to the focused session it is for).
# `topic <letter> --miss '<why>'` — the recipient gives a letter back: it is not
# on the topic it carries. The field goes, `topic-miss:` stays, and the letter is
# ordinary again.
# `topic <letter> --missed '<topic>' '<why>'` — a letter on a topic went past it.
# `topic-missed:` is written in the inbox or the archive; a letter still in the
# inbox and taken by nobody is handed over too.
cmd_topic() {
  local usage="Usage: intercom topic <letter> '<topic>' | intercom topic <letter> --miss '<why>' | intercom topic <letter> --missed '<topic>' '<why>'"
  local ref="${1:-}" mode=set value="" why=""
  [ $# -gt 0 ] && shift
  case "$ref" in ''|-*) _ic_die "topic: the first argument is the letter. $usage" ;; esac
  case "${1:-}" in
    --miss)   [ $# -eq 2 ] || _ic_die "topic: --miss takes the reason, one quoted argument. $usage"
              mode=miss; why="$2" ;;
    --missed) [ $# -eq 3 ] || _ic_die "topic: --missed takes the topic and the reason. $usage"
              mode=missed; value="$2"; why="$3" ;;
    -*)       _ic_die "topic: unknown option '$1'. $usage" ;;
    *)        [ $# -eq 1 ] || _ic_die "topic: one topic, quoted. $usage"
              value="$1" ;;
  esac
  value="$(_intercom_topic_clean "$value")"
  why="$(_intercom_topic_clean "$why")"
  [ "$mode" = miss ] || [ -n "$value" ] || _ic_die "topic: the topic is empty. $usage"
  [ "$mode" = set ] || [ -n "$why" ] || _ic_die "topic: say why — the reason is what the review of misses reads. $usage"

  local id f inbox_id from in_done=0 old taken who now
  id="$(intercom_identity)"
  f="$(_ic_topic_letter topic "$ref")" || exit 1
  case "$f" in */_done/*) in_done=1; inbox_id="${f%/_done/*}" ;; *) inbox_id="${f%/*}" ;; esac
  inbox_id="${inbox_id##*/}"
  from="$(intercom_fm_field "$f" from)"
  old="$(_intercom_topic_clean "$(intercom_fm_field "$f" topic)")"
  who="$(_intercom_taker)"
  now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  if [ "$mode" != miss ]; then _ic_topic_read "$inbox_id" "$value"; value="$_IC_TOPIC"; fi

  case "$mode" in
    set)
      [ "$in_done" -eq 0 ] || _ic_die "topic: '$ref' is archived — a topic routes a letter still in an inbox. One that went past its topic: intercom topic $ref --missed '<topic>' '<why>'"
      [ "$from" = "$id" ] || [ "$inbox_id" = "$id" ] \
        || _ic_die "topic: '$ref' is neither yours to send nor in your inbox — the topic is named by its sender, or by its recipient handing it on."
      _intercom_fm_put "$f" topic "\"$value\"" || _ic_die "topic: could not write the topic into $f"
      # A note this session wrote is addressed now: it names its author, as send --topic does.
      if [ "$from" = "$id" ] && [ "$inbox_id" = "$id" ] && [ -z "$(intercom_fm_field "$f" from-session)" ] \
         && intercom_own_note has "$(basename "$f" .md)"; then
        _intercom_fm_put "$f" session "" && _intercom_fm_put "$f" from-session "$CLAUDE_CODE_SESSION_ID" \
          || printf 'intercom: ⚠ could not write its author into %s: an answer will not come back here\n' "$f" >&2
      fi
      printf '🎯 intercom: %s/%s — topic «%s»%s.\n' "$inbox_id" "$(basename "$f" .md)" "$value" "${old:+ (was «${old}»)}"
      _ic_topic_said "$inbox_id/$(basename "$f" .md)"
      ;;
    miss)
      [ "$in_done" -eq 0 ] || _ic_die "topic: '$ref' is archived — --miss gives back a letter still in the inbox. A miss noticed afterwards: intercom topic $ref --missed '<topic>' '<why>'"
      [ "$inbox_id" = "$id" ] || _ic_die "topic: '$ref' is not in your inbox — --miss is the recipient's, for a letter given to it off its topic."
      [ -n "$old" ] || _ic_die "topic: '$ref' carries no topic — nothing to give back."
      _intercom_fm_put "$f" topic "" && _intercom_fm_put "$f" topic-miss "$who $now «${old}» — $why" append \
        || _ic_die "topic: could not rewrite the envelope of $f"
      printf '↩  intercom: %s given back — not on «%s»: %s. Recorded as a miss (intercom topic-misses); an ordinary letter now.\n' \
        "$(basename "$f" .md)" "$old" "$why"
      ;;
    missed)
      [ "$from" = "$id" ] || [ "$inbox_id" = "$id" ] \
        || _ic_die "topic: '$ref' is neither yours nor in your inbox — a miss is recorded by its sender or its recipient."
      _intercom_fm_put "$f" topic-missed "$who $now «${value}» — $why" append \
        || _ic_die "topic: could not write the miss into $f"
      printf '🎯 intercom: %s/%s — recorded: on «%s», and it went past (%s).\n' "$inbox_id" "$(basename "$f" .md)" "$value" "$why"
      _ic_topic_said "$inbox_id/$(basename "$f" .md)"
      taken="$(intercom_fm_field "$f" taken)"
      if [ "$in_done" -eq 1 ]; then
        printf '    archived already — the record is for the count: intercom topic-misses\n'
        return 0
      fi
      if [ -n "$taken" ] && ! intercom_mark_mine "$taken"; then
        printf '    taken by %s — the letter stays with that session; the record is for the count.\n' "${taken%% *}"
        return 0
      fi
      _intercom_fm_put "$f" topic "\"$value\"" || _ic_die "topic: could not write the topic into $f"
      ;;
  esac
  # A letter this session had taken and now hands on, or gives back, is not
  # held by it any more.
  taken="$(intercom_fm_field "$f" taken)"
  if [ -n "$taken" ] && intercom_mark_mine "$taken"; then
    intercom_release "$f" || printf 'intercom: ⚠ could not drop this session'"'"'s mark from %s\n' "$f" >&2
  fi
  _ic_topic_route "$f"
  # Handed to a live focused session, the letter is that session's now: a sentence
  # about it elsewhere has gone stale. It carries no mark until that session takes
  # it, and the `take` then reaches whoever is engaged now.
  if [ "$mode" = set ]; then
    local holder hsid
    holder="$(intercom_topic_holder "$inbox_id" "$value")"
    IFS=$'\037' read -r _ _ hsid _ <<<"$holder"
    [ -z "$holder" ] || _ic_stale_lines "$inbox_id" "$(basename "$f" .md)" "was handed to the focused session on «${value}»" "$hsid" idle-only
  fi
}

# `waits <letter> '<what waits on it>'` — the sender of a deferred letter decides
# that its work does wait on it after all (the owner, 2026-11-28: let the agent
# decide whether the deferral suits it). `waits:` goes into the envelope, and the
# letter is routed as a waited-on one now: its focused session, a live session to
# wake, or the intercom session to start (intercom-start-only-for-orchestration,
# DL #3). Only the sender's, only a letter still lying untaken in an inbox.
cmd_waits() {
  local usage="Usage: intercom waits <letter> '<what of yours waits on it>'"
  local ref="${1:-}" what="${2:-}" id f inbox_id from taken
  case "$ref" in ''|-*) _ic_die "waits: the first argument is the letter. $usage" ;; esac
  [ $# -eq 2 ] || _ic_die "waits: the letter and what waits on it, one quoted argument. $usage"
  what="$(_intercom_topic_clean "$what" | tr '"' "'")"
  [ -n "$what" ] || _ic_die "waits: say what of yours waits on the answer. $usage"
  id="$(intercom_identity)"
  f="$(_ic_topic_letter waits "$ref")" || exit 1
  case "$f" in */_done/*) _ic_die "waits: '$ref' is archived — it has been picked up, nothing to reach any more." ;; esac
  inbox_id="${f%/*}"; inbox_id="${inbox_id##*/}"
  from="$(intercom_fm_field "$f" from)"
  [ "$from" = "$id" ] || _ic_die "waits: '$ref' is not yours — whether a letter is waited on is said by its sender."
  [ "$inbox_id" != "$id" ] || intercom_program_letter "$f" || _ic_die "waits: '$ref' is a note to your own project — it is read by its next session, and nobody is woken for it."
  taken="$(intercom_fm_field "$f" taken)"
  [ -z "$taken" ] || _ic_die "waits: '$ref' is taken already (${taken%% *}) — it is in work there."
  # Read and released with a note: routed now, it started an intercom session
  # that found the letter deferred and closed (intercom-sent-ignores-deferred).
  local deferred
  deferred="$(intercom_fm_field "$f" deferred)"
  [ -z "$deferred" ] || _ic_die "waits: '$ref' was read by its recipient and deferred at ${deferred%% *} — ${deferred#* }. A wake does not end that wait, so nobody is woken. If your work cannot wait for it, tell the user what the note says."
  _intercom_fm_put "$f" waits "\"$what\"" || _ic_die "waits: could not write into $f"
  printf '⏩ intercom: %s/%s — waited on: %s.\n' "$inbox_id" "$(basename "$f" .md)" "$what"
  _ic_topic_route "$f"
}

# `topic-misses [--since <YYYY-MM-DD>]` — every miss recorded in the store,
# inboxes and archives, with the count of letters routed by a topic beside it:
# a zero means something only next to how many could have missed.
cmd_topic_misses() {
  local since=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --since)   [ $# -ge 2 ] || _ic_die "topic-misses: --since needs a date, YYYY-MM-DD."
                 since="$2"; shift 2 ;;
      --since=*) since="${1#--since=}"; shift ;;
      *)         _ic_die "topic-misses: unknown argument '$1'. Usage: intercom topic-misses [--since YYYY-MM-DD]" ;;
    esac
  done
  case "$since" in ''|[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]*) ;; *) _ic_die "topic-misses: --since takes YYYY-MM-DD, not '$since'." ;; esac
  local root d f files=()
  root="$(intercom_store_root)"
  for d in "$root"/*/; do
    d="${d%/}"
    case "${d##*/}" in _*) continue ;; esac
    for f in "$d"/*.md "$d"/_done/*.md; do [ -f "$f" ] && files+=("$f"); done
  done
  local report=""
  [ ${#files[@]} -eq 0 ] || report="$(awk -v since="$since" '
    function ref(file,   n, p) { n = split(file, p, "/"); sub(/\.md$/, "", p[n]); return (p[n - 1] == "_done" ? p[n - 2] : p[n - 1]) "/" p[n] }
    BEGIN {
      for (i = 1; i < ARGC; i++) {
        f = ARGV[i]; first = 1; infm = 0; routed = 0
        while ((getline line < f) > 0) {
          if (first) { first = 0; infm = (line == "---"); if (!infm) break; continue }
          if (line == "---") break
          if (line ~ /^topic:/) routed = 1
          if (line ~ /^topic-miss(ed)?:/) {
            routed = 1
            kind = (line ~ /^topic-missed:/) ? "missed" : "miss"
            v = line; sub(/^topic-miss(ed)?:[ \t]*/, "", v)
            split(v, w, " ")
            if (since != "" && w[2] < since) continue
            printf "%s\t%s\t%s\n", kind, ref(f), v
          }
        }
        close(f)
        if (routed) n_routed++
      }
      printf "routed\t%d\n", n_routed
      exit
    }' "${files[@]}")"
  local routed n_miss n_missed scope=""
  routed="$(printf '%s\n' "$report" | awk -F '\t' '$1 == "routed" { print $2 }')"
  n_miss="$(printf '%s\n' "$report" | awk -F '\t' '$1 == "miss" { n++ } END { print n + 0 }')"
  n_missed="$(printf '%s\n' "$report" | awk -F '\t' '$1 == "missed" { n++ } END { print n + 0 }')"
  [ -z "$since" ] || scope=" since $since"
  printf '🎯 intercom: topic misses%s — %s given to a session off its topic, %s on a topic that went past; %s letter(s) in the store were routed by a topic (all time).\n' \
    "$scope" "$n_miss" "$n_missed" "${routed:-0}"
  if [ "$n_miss" -gt 0 ]; then
    printf '  given off its topic (topic-miss):\n'
    printf '%s\n' "$report" | awk -F '\t' '$1 == "miss" { printf "    • %s — %s\n", $2, $3 }'
  fi
  if [ "$n_missed" -gt 0 ]; then
    printf '  went past its topic (topic-missed):\n'
    printf '%s\n' "$report" | awk -F '\t' '$1 == "missed" { printf "    • %s — %s\n", $2, $3 }'
  fi
}

# `ball-home <letter> '<where>'` — the balls a picked-up letter left here live
# somewhere the session-start check does not read (an HQ's tracks, another
# project's file): say where, in the letter's own envelope, and it is named no
# more (held-ball-after-pickup, DL #2).
cmd_ball_home() {
  local ref="${1:-}" where="${2:-}" id f
  [ -n "$ref" ] && [ -n "$(printf '%s' "$where" | tr -d '[:space:]')" ] && [ $# -eq 2 ] \
    || _ic_die "ball-home: Usage: intercom ball-home <letter> '<where its balls live>'"
  id="$(intercom_identity)"
  ref="${ref#"$id"/}"; ref="${ref%.md}"
  f="$(intercom_inbox_dir "$id")/_done/$ref.md"
  [ -f "$f" ] || f="$(intercom_inbox_dir "$id")/$ref.md"
  [ -f "$f" ] || _ic_die "ball-home: no letter '$ref' in your inbox or its archive."
  _intercom_fm_put "$f" ball-home "$(_intercom_topic_clean "$where") ($(_intercom_today))" \
    || _ic_die "ball-home: could not write into $f"
  printf '↪ intercom: %s — its balls live in %s; the session-start check names them no more.\n' "$ref" "$(_intercom_topic_clean "$where")"
}

cmd_claim() {
  local inbox="" force=0
  inbox="${1:-}"; [ $# -gt 0 ] && shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --force) force=1; shift ;;
      *)       _ic_die "claim: unknown argument '$1'. Usage: intercom claim <inbox> [--force]" ;;
    esac
  done
  [ -n "$inbox" ] || _ic_die "claim: missing <inbox>. Usage: intercom claim <inbox> [--force]"
  inbox="$(_intercom_fold "$inbox")"
  local id src dst
  id="$(intercom_identity)"
  [ "$inbox" != "$id" ] || _ic_die "claim: \`$inbox\` is already your own inbox."
  src="$(intercom_store_root)/$inbox"
  if [ -f "$(intercom_registry_file "$inbox")" ]; then
    _ic_die "claim: \`$inbox\` belongs to a registered agent — not an unclaimed inbox. Send them a message instead."
  fi
  [ -d "$src" ] || _ic_die "claim: no inbox \`$inbox\` in the store ($(intercom_store_root))."
  if [ "$force" -eq 0 ]; then
    if ! grep -qxF -- "$inbox" <<<"$(intercom_orphans_matching "$id")"; then
      _ic_die "claim: \`$inbox\` matches none of your names/aliases (intercom whoami). If it really is yours: intercom claim $inbox --force"
    fi
  fi
  intercom_register --implicit >/dev/null 2>&1
  dst="$(intercom_inbox_dir "$id")"
  mkdir -p "$dst/_done" 2>/dev/null || _ic_die "claim: cannot create $dst"

  # Move every message home, rewriting the envelope's `to:` to the canonical
  # identity (to_input keeps the name it was addressed under — that is the trace).
  local moved=0 f base dest tmp
  for f in "$src"/*.md; do
    [ -e "$f" ] || continue
    base="$(basename "$f")"
    dest="$dst/$base"
    [ -e "$dest" ] && dest="$dst/${base%.md}.$(date +%s).md"
    tmp="$(_intercom_beside "$dest" || true)"
    if [ -n "$tmp" ] && awk -v old="to: $inbox" -v new="to: $id" 'NR<=20 && $0==old { print new; next } { print }' "$f" > "$tmp" 2>/dev/null; then
      if mv "$tmp" "$dest" 2>/dev/null; then rm -f "$f" 2>/dev/null; else rm -f "$tmp" 2>/dev/null; fi
    else
      rm -f "$tmp" 2>/dev/null
      mv "$f" "$dest" 2>/dev/null
    fi
    [ -e "$f" ] || moved=$((moved+1))
  done
  for f in "$src"/_done/*.md; do
    [ -e "$f" ] || continue
    base="$(basename "$f")"
    dest="$dst/_done/$base"
    [ -e "$dest" ] && dest="$dst/_done/${base%.md}.$(date +%s).md"
    mv "$f" "$dest" 2>/dev/null
  done
  rmdir "$src/_done" 2>/dev/null || true
  rmdir "$src" 2>/dev/null || true

  local learned=""
  if intercom_names_edit add "$inbox" >/dev/null 2>&1; then
    learned="; \"$inbox\" recorded as your name"
  fi
  printf '📥 intercom: claimed inbox `%s` → `%s` (%s message(s) moved%s)\n' "$inbox" "$id" "$moved" "$learned"
  [ -d "$src" ] && printf '    ⚠️  %s could not be removed (non-message files left inside).\n' "$src"
  printf '    → intercom check\n'
}

# _ic_settle <letter> — one letter in two files becomes one again: the mark it belongs
# to is written into the letter, its copies go (intercom-take-race, DL #4). Called only
# past the refusal, so by the session the letter belongs to, or by one with --force.
# The mark keeps its time: a newer one could lose to a copy still on its way.
_ic_settle() {
  local copies f m
  copies="$(intercom_letter_copies "$1")"
  [ -n "$copies" ] || return 0
  m="$(intercom_letter_mark "$1")"
  if [ -n "$m" ] && [ "$m" != "$(intercom_fm_field "$1" taken)" ]; then
    _intercom_mark "$1" "$m" "" || return 0
  fi
  while IFS= read -r f; do rm -f "$f"; done <<<"$copies"
}

# _ic_main_slug <inbox> <slug> — the letter a name leads to: Syncthing's second file of
# a letter that lies here leads to that letter. The name is the file's own, capitals
# included: a slug is lowercased on its way here and Syncthing's suffix is not, and
# Syncthing, asked about a name in another case, knows no such file.
_ic_main_slug() {
  local f="$1/$2.md" main g
  shopt -s nocaseglob
  for g in "$1/$2".[m]d; do [ ! -f "$g" ] || f="$g"; done
  shopt -u nocaseglob
  set -- "$1" "$(basename "$f" .md)"
  main="$1/$(_intercom_letter_base "$f").md"
  if [ -f "$f" ] && [ -f "$main" ] && intercom_same_letter "$f" "$main"; then
    basename "$main" .md
  else
    printf '%s\n' "$2"
  fi
}

# _ic_closed_by <archived letter> — who closed it, by its mark.
_ic_closed_by() {
  local m
  m="$(intercom_fm_field "$1" taken)"
  if [ -z "$m" ]; then printf 'archived in %s' "$1"
  elif intercom_mark_mine "$m"; then printf 'by this session, archived in %s' "$1"
  else printf 'by %s, taken %s, archived in %s' "$(_ic_mark_who "$m")" "$(intercom_mark_time "$m")" "$1"; fi
}

# Move a pending letter to `_done/`, flipping `status: pending` → `done`.
# Prints the archived path. Shared by `pickup` and by `reply`, which archives a
# brief still lying in the inbox when its outcome goes out.
_ic_archive() {
  local msg="$1" inbox donedir dest tmp slug
  _ic_settle "$msg"
  intercom_taken_note rm "$(intercom_letter_ref "$msg")"
  inbox="$(dirname "$msg")"
  slug="$(basename "$msg" .md)"
  donedir="$inbox/_done"
  mkdir -p "$donedir" 2>/dev/null || _ic_die "cannot create $donedir"
  tmp="$(_intercom_beside "$msg" || true)"
  if [ -n "$tmp" ]; then
    # In the envelope only: a line of the body changed here made the archived text differ
    # from a copy sync brought back.
    if awk 'NR == 1 && $0 == "---" { infm = 1; print; next }
            infm && $0 == "---" { infm = 0 }
            infm && $0 == "status: pending" { $0 = "status: done" }
            { print }' "$msg" > "$tmp" 2>/dev/null; then
      mv "$tmp" "$msg" 2>/dev/null || rm -f "$tmp" 2>/dev/null
    else
      rm -f "$tmp" 2>/dev/null
    fi
  fi
  dest="$donedir/$slug.md"
  if [ -e "$dest" ]; then
    dest="$donedir/$slug.$(date +%s).md"
  fi
  mv "$msg" "$dest" 2>/dev/null || _ic_die "failed to archive $msg"
  printf '%s\n' "$dest"
}

# _ic_archive_pair <archived letter> <identity> — a question taken back and the
# letter that takes it back are one matter: with one put away, so is the other, unless
# another session holds it (intercom-ask-route-and-withdraw, DL #10).
_ic_archive_pair() {
  local f="" other
  if [ -n "$(intercom_fm_field "$1" ask)" ]; then f="$(intercom_withdrawn "$1")" || return 0
  else f="$(intercom_withdraws "$1")" || return 0; fi
  case "$f" in */_done/*) return 0 ;; esac
  other="$(basename "$f" .md)"
  if [ -n "$(intercom_taken_elsewhere "$f")" ] && [ "$(intercom_mark_state "$(intercom_taken_elsewhere "$f")")" != gone ]; then
    printf '   `%s` goes with it, and another session holds that one: it puts it away itself.\n' "$other"
    return 0
  fi
  _ic_mark_before_archive "$f" "$2" "$other"
  f="$(_ic_archive "$f")" && printf '✅ intercom: archived with it → %s\n' "$f"
}

# Has an outcome of brief <slug> gone back to <sender>? Yes when any letter
# from <me> in the sender's inbox or archive names the slug — in `reply-to:` or
# in its text. Text counts because an answer often closes several briefs and
# `reply-to:` holds one: measured 2026-09-29, 22 of the 60 briefs no `reply-to:`
# pointed at had been answered that way. The slug must stand alone, so
# `ask-one` is not found inside `ask-one-extra`.
_ic_outcome_sent() { intercom_outcome_sent "$@"; }

# The command that closes a brief, printed wherever intercom sees a brief being
# taken without it.
_ic_reply_hint() {
  printf 'intercom reply %s --done '"'"'<what was done>'"'"' --link <url> --ball '"'"'<who holds the ball — what ⏰ date>'"'"'' "$1"
}

# _ic_letter_owner <letter> — the session a letter belongs to by the letter it answers or
# by its topic, other than this one: "<way><US><what the letter is to it>", the way being
# `live` (on this machine), `away` (another one) or `held` (a focused session here, by its
# topic). Nothing for a letter that is anybody's. The one place that says so, for the
# refusal below and for `release`, `check` and `close` (intercom-release-own-mark).
_ic_letter_owner() {
  local ts fstate fa fb fc fwhat="is for"
  IFS=$'\037' read -r fstate fa fb fc <<<"$(intercom_letter_for "$1")"
  case "$fstate" in live|away) ! intercom_is_answer "$1" || fwhat="answers a letter of" ;; esac
  case "$fstate" in
    live) printf 'live\037%s the session %s, live here' "$fwhat" "$fa"; return 0 ;;
    away) printf 'away\037%s a session on `%s`, active %s ago' "$fwhat" "$fa" "$(_intercom_ago "$fb")"; return 0 ;;
  esac
  ts="$(intercom_letter_topic "$1")"
  IFS=$'\037' read -r fstate fa fb _ fc <<<"$ts"
  case "$fstate" in
    held) printf 'held\037is on the topic «%s» of the focused session %s, live here' "$fa" "$fb" ;;
    # Taken here before that session came to the topic: the work is under way in this one.
    away) [ -n "$(intercom_letter_mark "$1")" ] \
            || printf 'away\037is on the topic «%s» of a focused session on `%s`, active %s ago' "$fa" "$fb" "$(_intercom_ago "$fc")" ;;
  esac
}

# _ic_own_note <letter> <identity> — a letter of this project nobody can be answered on:
# a note, which names no author, or one this very session wrote. A letter another session
# of the project wrote names that session, and is answered like any (DL #2, #3 of
# intercom-reply-own-project-session). One predicate for reply, ask, step and pickup.
_ic_own_note() {
  local fs
  [ "$(intercom_fm_field "$1" from)" = "$2" ] || return 1
  fs="$(intercom_fm_field "$1" from-session)"
  [ -z "$fs" ] || [ "$fs" = "${CLAUDE_CODE_SESSION_ID:-}" ]
}

# _ic_own_mark <letter> — this session's mark holds the letter.
_ic_own_mark() {
  local m
  m="$(intercom_letter_mark "$1")"
  [ -n "$m" ] && intercom_mark_mine "$m"
}

# _ic_refuse_if_taken <verb> <letter> <slug> — stop when another session has
# taken the letter (wake-one-machine DL #3); `--force` is the way past it, for a
# session that is gone — said outright when it is a session of this machine
# that is not live (intercom-taken-by-gone-session, DL #3).
#
# A letter on the topic of a live focused session here is that session's the
# same way, though no mark says so (intercom-focused-topic, DL #4), and so is the
# answer to a letter of a session still there (intercom-hitl-via-initiator, DL #4).
# This session's own mark does not change that — the session came back after the
# take — but it comes off, and the refusal says how (intercom-release-own-mark, DL #3).
_ic_refuse_if_taken() {
  local mark way what back="" fa fb
  mark="$(intercom_taken_elsewhere "$2")"
  if [ -z "$mark" ]; then
    IFS=$'\037' read -r way what <<<"$(_ic_letter_owner "$2")"
    [ -n "$way" ] || return 0
    # The user answered it here: taken first, the answer passes, and `check` of whoever
    # asked finds the word where the mark says it was put (Sidetrack #2 of
    # intercom-ask-route-and-withdraw).
    [ "$1" != answer ] || _ic_die "answer: '$3' $what — the letter is that session's. The question was put and answered in this one? Take it first, then the same answer again: intercom take $3 --force"
    ! _ic_own_mark "$2" || back=" Your mark on it comes off with: intercom release $3 (no --note)."
    case "$way" in
      live) _ic_die "$1: '$3' $what — the letter is that session's.$back Past it only on the owner's word: intercom $1 $3 --force" ;;
      away) _ic_die "$1: '$3' $what — the letter is that session's.$back If that session is over: intercom $1 $3 --force" ;;
      *)    _ic_die "$1: '$3' $what — the letter is that session's.$back Not on that topic? That session gives it back: intercom topic $3 --miss '<why>'. Past it only on the owner's word: intercom $1 $3 --force" ;;
    esac
  fi
  local st by at
  st="$(intercom_mark_state "$mark")"; by="${mark%% *}"; at="$(intercom_mark_time "$mark")"
  case "$st" in
    gone)   _ic_die "$1: '$3' is taken by $by at $at, and that session is gone — it is not live here. Take it over: intercom $1 $3 --force" ;;
    live*)  fa="${st#live}"; fa="${fa#$'\037'}"
            if [ -n "$fa" ] && [ "$by" != "${by%%/*}/$fa" ]; then fa=" as $fa"; else fa=""; fi
            _ic_die "$1: '$3' is taken by $by at $at — that session is live here$fa, and the letter is its." ;;
    away*)  IFS=$'\037' read -r _ fa fb <<<"$st"
            _ic_die "$1: '$3' is taken by $by at $at — that session is on \`$fa\`, active $(_intercom_ago "$fb") ago, and the letter is its. If that session is over: intercom $1 $3 --force" ;;
    # No ready --force here: the session may be live under a new name (intercom-session-by-id, DL #3).
    unsure) _ic_die "$1: '$3' is taken by $by at $at — no live session by that name here, but the mark carries no session id, and a session resumed since goes by another name. Look at its transcript; --force only once it shows that session ended." ;;
  esac
  _ic_die "$1: '$3' is taken by $by at $at — it is that session's. If that session is gone: intercom $1 $3 --force"
}

# `take <slug>` — mark a letter in your inbox as taken by this session before
# you start on it, so a session elsewhere that finds it leaves it alone.
cmd_take() {
  local slug="" force=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --force) force=1; shift ;;
      -*)      _ic_die "take: unknown argument '$1'. Usage: intercom take <slug> [--force]" ;;
      *)       [ -z "$slug" ] && slug="$1"; shift ;;
    esac
  done
  [ -n "$slug" ] || _ic_die "take: missing <slug>. Usage: intercom take <slug> [--force]"
  slug="$(_ic_sanitize_slug "${slug%.md}")"
  local id msg
  id="$(intercom_identity)"
  slug="$(_ic_main_slug "$(intercom_inbox_dir "$id")" "$slug")"
  msg="$(intercom_inbox_dir "$id")/$slug.md"
  [ -f "$msg" ] || _ic_die "take: no pending message '$slug' in your inbox ($(intercom_inbox_dir "$id"))."
  if [ "$force" -eq 0 ]; then
    local closed
    closed="$(intercom_done_copy "$msg")"
    [ -z "$closed" ] || _ic_die "take: '$slug' is closed already — $(_ic_closed_by "$closed"). The file here is a copy sync brought back: do no work on it, clear it with: intercom pickup $slug"
    _ic_refuse_if_taken "take" "$msg" "$slug"
    # For another machine, whose hour is not over (DL #11). `pickup` stays open: that
    # is how a letter for a time is called off, from any machine.
    if [ "$(intercom_letter_kind "$msg" "$id")" = elsewhere ]; then
      intercom_wake_here "$(intercom_fm_field "$msg" wake-at)" "$(intercom_fm_field "$msg" wake-on)" "$(intercom_fm_field "$msg" standby-at)"
      _ic_die "take: '$slug' is for $(_ic_on_name "$msg"), not this machine — leave it: the clock raises a session there. Untaken there, it may be taken here from $_IC_WAKE_HERE. Before that only on the owner's word: intercom take $slug --force"
    fi
  fi
  # What sync is still bringing of this very letter (DL #5). Refused, not warned of: the
  # work done before that version is here is done twice, or by a text already changed.
  local coming=""
  if ! _ic_own_mark "$msg"; then
    _ic_sync_ask "$id" "$msg"
    if _ic_sync_coming "$msg"; then
      [ "$force" -eq 1 ] || [ -z "$_IC_SYNC_UNTIL" ] || _ic_die "take: not yet — a newer version of '$slug' is on its way here, $_IC_SYNC_WHAT: taken or closed there, or its text added to. Do no work on it yet. Do the other letters, or wait a minute (sleep 60), then run it again: intercom take $slug. It answers by what arrived; nothing by $_IC_SYNC_UNTIL — it passes, with a warning. Sooner only on the owner's word: intercom take $slug --force"
      coming="   ⚠ a newer version of this letter, $_IC_SYNC_WHAT, has not arrived: it may be taken or closed there, and this take does not prove you are alone. Before a step that cannot be undone, run check again; not arrived still — the user's word."$'\n'
    fi
  fi
  # A note another session released it with goes with the mark: said here, or it is
  # lost (intercom-take-race, Sidetrack #4).
  local note f notes=""
  while IFS= read -r f; do
    note="$(intercom_fm_field "$f" deferred)"
    [ -z "$note" ] || notes="${notes}   ⏸ it was released at ${note%% *} with a note — ${note#* }"$'\n'
  done <<<"$msg"$'\n'"$(intercom_letter_copies "$msg")"
  _ic_settle "$msg"
  # Its own mark is kept, unless it came back with a letter it closed: that one is spent.
  if [ "$force" -eq 1 ] || [ -z "$(intercom_letter_mark "$msg")" ] || ! intercom_mark_mine "$(intercom_fm_field "$msg" taken)"; then
    intercom_take "$msg" || _ic_die "take: could not write the mark into $msg"
  fi
  intercom_taken_note add "$id/$slug"
  printf '✋ intercom: %s taken by %s — work on it, then reply or pickup.\n   file: %s\n' "$slug" "$(intercom_fm_field "$msg" taken)" "$msg"
  printf '%s' "$coming"
  _ic_sync_old_line "   "
  printf '%s' "$notes"
  _ic_earlier_lines "$msg" "   "
  _ic_standby_lines "$msg" "$id" "   "
  _ic_continues_lines "$id" "$msg"
  _ic_continuation_lines "$id" "$slug" "$msg"
  _ic_stale_lines "$id" "$slug" "was taken by $(_intercom_taker)"
}

# _ic_continues_lines <identity> <letter> — the letter just taken continues one that
# lies here too: a correction makes no sense without its brief. Named, not refused
# (intercom-continuation-seen, DL #2): the pair may rightly be worked one by one, and
# the brief may be another session's.
_ic_continues_lines() {
  local ref prev mark slug
  ref="$(intercom_fm_field "$2" reply-to)"
  case "$ref" in "$1"/*) prev="$(intercom_inbox_dir "$1")/${ref##*/}.md" ;; *) return 0 ;; esac
  [ -f "$prev" ] && ! intercom_leftover "$prev" || return 0
  mark="$(intercom_letter_mark "$prev")"
  slug="${ref##*/}"
  if ! intercom_plain_name "$slug"; then
    printf '   ⛓ it continues a letter that lies here, whose name is not in the usual form: intercom check\n'
  elif [ -z "$mark" ]; then
    printf '   ⛓ it continues `%s`, which lies here taken by nobody: one piece of work — take both before you start: intercom take %s\n' "$slug" "$slug"
  elif ! intercom_mark_mine "$mark"; then
    printf '   ⛓ it continues `%s`, which %s took: that session works on what this letter changes — settle with it who does the work, before you start.\n' "$slug" "$(_ic_mark_who "$mark")"
  fi
}

# _ic_mark_who <mark> — <machine>/<name> of a `taken:` mark, or "another session" when
# it is not two plain names.
_ic_mark_who() {
  local who="${1%% *}"
  if intercom_plain_name "${who%%/*}" && intercom_plain_name "${who#*/}"; then printf '%s' "$who"; else printf 'another session'; fi
}

# _ic_continuation_lines <identity> <slug> <letter> — what already continues this
# letter: letters that came in on it, with who holds each, and this project's own on
# it from another session. This session's own share is not news to it.
_ic_continuation_lines() {
  local kind slug who mark sid
  while IFS=$'\037' read -r kind slug who mark sid; do
    if ! intercom_plain_name "$slug"; then
      printf '   ⛓ `%s` is continued by a letter whose name is not in the usual form: intercom check\n' "$2"
      continue
    fi
    intercom_plain_name "$who" || who="a sender whose name is not in the usual form"
    case "$kind" in
      in)
        if [ -z "$mark" ]; then
          printf '   ⛓ `%s` is continued by `%s` from `%s`, taken by nobody — read it before you act on this one: intercom take %s\n' "$2" "$slug" "$who" "$slug"
        elif ! intercom_mark_mine "$mark"; then
          printf '   ⛓ `%s` is continued by `%s` from `%s`, taken by %s — it may change this one: settle with that session who does the work.\n' "$2" "$slug" "$who" "$(_ic_mark_who "$mark")"
        fi ;;
      out)
        [ -z "$sid" ] || [ "$sid" != "${CLAUDE_CODE_SESSION_ID:-}" ] || continue
        printf '   ⛓ this project already wrote on `%s`: `%s` to `%s` — read it, unless it is yours: intercom chain %s/%s\n' "$2" "$slug" "$who" "$who" "$slug"
        mark="$(intercom_find_letter "$who/$slug" | sed -n 1p)"
        [ -z "$mark" ] || mark="$(_ic_question_state "$mark")"
        [ -z "$mark" ] || printf '      ❓ %s\n' "$mark" ;;
    esac
  done < <(intercom_continuations "$1" "$2" "$(intercom_fm_field "$3" from)")
}

# _ic_stale_lines <identity> <slug> <what happened to it> [<session id to skip>] [idle-only] —
# the sessions whose last answer named this letter before now, and the pointer to each
# (docs/tasks/intercom-stale-mention). Sent whatever its quiet window (DL #2): the
# window keeps someone else's letter off the owner's screen, and here the sentence is
# on that screen already. One that is engaged hears through intercom-reminder.sh, once
# the letter carries a mark; `idle-only` is for a letter that has none yet.
_ic_stale_lines() {
  local id="$1" slug="$2" what="$3" skip="${4:-}" idle_only="${5:-}" name status sid now
  now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  while IFS=$'\037' read -r name status sid; do
    [ -n "$name" ] || continue
    case "$status" in
      idle|shell|''|'?')
        printf '    🗣 the last answer of %s names `%s`, and may stand on the user'"'"'s screen as an open question.\n' "$(_ic_addr "$name" "$sid")" "$slug"
        printf '       → tell it now with your cross-session message tool (Claude Code: SendMessage), quiet window or not:\n'
        printf '         🗣 intercom: `%s`, named in your last answer, %s — it is no longer yours. Say so to the user in one line, nothing more.\n' "$slug" "$what" ;;
      *)
        [ -z "$idle_only" ] || continue
        printf '    🗣 the last answer of %s names `%s`. Do not wake it: %s — it hears of this as one line with the next message there.\n' "$name" "$slug" "$status" ;;
    esac
  done < <(intercom_stale_sessions "$id" "$slug" "$now" "$skip")
}

# _ic_mark_before_archive <letter> <identity> <slug> — a letter archived with no
# `take` before it is taken all the same: the mark says who and when, in the archive
# too, and that is what a session on the other machine compares its last answer with.
_ic_mark_before_archive() {
  [ -z "$(intercom_letter_mark "$1")" ] || return 0
  intercom_take "$1" 2>/dev/null || return 0
  _ic_stale_lines "$2" "$3" "was taken by $(_intercom_taker)"
}

# `release <slug> [--note '<what it waits for>']` — the reverse of take. A
# letter taken, looked at, and found waiting for something outside the inbox
# goes back with its reason, so the next session reads why instead of a refusal
# (`taken by another session`) for a session long gone. Without a note it is
# simply given back, and counts as nobody's again. That passes for this session's
# own mark whatever the letter became since (intercom-release-own-mark): the session
# it belongs to would otherwise find it held by a mark nobody can take off. A note
# is an act on the letter, so on another session's it is refused.
cmd_release() {
  local slug="" force=0 note="" note_set=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --force) force=1; shift ;;
      --note)  [ $# -ge 2 ] || _ic_die "release: --note needs a value. Usage: intercom release <slug> [--note '<what it waits for>'] [--force]"
               note="$2"; note_set=1; shift 2 ;;
      -*)      _ic_die "release: unknown argument '$1'. Usage: intercom release <slug> [--note '<what it waits for>'] [--force]" ;;
      *)       [ -z "$slug" ] && slug="$1"; shift ;;
    esac
  done
  [ -n "$slug" ] || _ic_die "release: missing <slug>. Usage: intercom release <slug> [--note '<what it waits for>'] [--force]"
  [ "$note_set" -eq 0 ] || [ -n "$(printf '%s' "$note" | tr -d '[:space:]')" ] \
    || _ic_die "release: an empty --note says nothing to the next session — name what the letter waits for, or leave --note out."
  slug="$(_ic_sanitize_slug "${slug%.md}")"
  local id msg taken owner
  id="$(intercom_identity)"
  slug="$(_ic_main_slug "$(intercom_inbox_dir "$id")" "$slug")"
  msg="$(intercom_inbox_dir "$id")/$slug.md"
  [ -f "$msg" ] || _ic_die "release: no pending message '$slug' in your inbox ($(intercom_inbox_dir "$id"))."
  if [ "$force" -eq 0 ] && { [ "$note_set" -eq 1 ] || ! _ic_own_mark "$msg"; }; then
    _ic_refuse_if_taken "release" "$msg" "$slug"
  fi
  _ic_settle "$msg"
  intercom_taken_note rm "$id/$slug"
  taken="$(intercom_fm_field "$msg" taken)"
  if [ -z "$taken" ] && [ "$note_set" -eq 0 ]; then
    printf 'intercom: %s is not taken — nothing to release.\n' "$slug"
    return 0
  fi
  intercom_release "$msg" "$note" || _ic_die "release: could not rewrite the marks in $msg"
  if [ "$note_set" -eq 1 ]; then
    printf '⏸  intercom: %s released, deferred — %s\n' "$slug" "${note}"
    printf '    check shows the note beside it; take it again when the wait is over.\n'
  else
    owner="$(_ic_letter_owner "$msg")"
    if [ -n "$owner" ]; then
      printf '↩  intercom: %s released — it %s: that session'"'"'s to take, leave it.\n' "$slug" "${owner#*$'\037'}"
    else
      printf '↩  intercom: %s released — nobody'"'"'s again; the next session takes it.\n' "$slug"
    fi
  fi
}

cmd_pickup() {
  local slug="" grow=0 force=0 passed="" passed_set=0 ask=""
  slug="${1:-}"; [ $# -gt 0 ] && shift
  _ic_no_flag pickup "$slug" "the letter's <slug>" "Usage: intercom pickup <slug> [--grow] [--forwarded '<where the question went>'] [--force]"
  while [ $# -gt 0 ]; do
    case "$1" in
      --grow) grow=1; shift ;;
      --forwarded) _intercom_need_value "$1" $# || exit 2; passed="$2"; passed_set=1; shift 2 ;;
      --force) force=1; shift ;;
      # Refused before anything moves: an unknown flag here used to archive the
      # letter and drop whatever the flag carried (field case: `pickup <slug>
      # --done '…'`, product, 2026-09-29). The outcome has its own verb.
      *)      _ic_die "pickup: unknown argument '$1' — nothing archived. Usage: intercom pickup <slug> [--grow] [--force]. An outcome goes back with: intercom reply <slug> --done … --ball …" ;;
    esac
  done
  [ -n "$slug" ] || _ic_die "pickup: missing <slug>. Usage: intercom pickup <slug> [--grow]"
  slug="$(_ic_sanitize_slug "$slug")"
  local id inbox msg sender
  id="$(intercom_identity)"
  inbox="$(intercom_inbox_dir "$id")"
  slug="$(_ic_main_slug "$inbox" "$slug")"
  msg="$inbox/$slug.md"
  [ -f "$msg" ] || _ic_die "pickup: no pending message '$slug' in your inbox ($inbox)."
  # The same letter is in the archive: this file is what sync brought back, and whose
  # mark or session it names decides nothing any more (intercom-take-race, DL #2).
  local closed
  closed="$(intercom_done_copy "$msg")"
  if [ -n "$closed" ]; then
    [ "$grow" -eq 0 ] || _ic_die "pickup: '$slug' is closed already — $(_ic_closed_by "$closed"). Nothing to grow; clear the copy here with: intercom pickup $slug"
    rm -f "$msg" || _ic_die "pickup: could not remove $msg"
    printf '🧹 intercom: %s was closed already — %s. The copy sync brought back is removed; there is no work in it.\n' "$slug" "$(_ic_closed_by "$closed")"
    intercom_taken_note rm "$id/$slug"
    return 0
  fi
  sender="$(intercom_fm_field "$msg" from)"
  [ "$force" -eq 1 ] || _ic_refuse_if_taken "pickup" "$msg" "$slug"
  ask="$(intercom_fm_field "$msg" ask)"
  if [ "$passed_set" -eq 1 ]; then
    [ -n "$ask" ] || _ic_die "pickup: '$slug' is no question or step for the user — --forwarded is for those alone. Nothing archived."
    [ "$grow" -eq 0 ] || _ic_die "pickup: --forwarded and --grow together — nothing archived. One or the other."
    passed="$(_intercom_topic_clean "$passed")"
    [ -n "$passed" ] || _ic_die "pickup: say where it went — --forwarded '<identity>/<slug of the letter there, or the file with the line>'. Nothing archived."
    # A letter named and not there would send whoever asks to nothing.
    case "$passed" in
      *[!A-Za-z0-9._/-]*|*/*/*|*/) ;;
      */*) [ ! -d "$(intercom_inbox_dir "${passed%%/*}")" ] || [ -n "$(intercom_find_letter "$passed")" ] \
             || _ic_die "pickup: no letter \`$passed\` in the store — nothing archived. Send it first, then name it as send printed it." ;;
    esac
  elif [ "$ask" = owner ] && [ "$grow" -eq 0 ] && [ "$force" -eq 0 ] && [ -z "$(intercom_fm_field "$msg" forwarded)" ] \
       && ! intercom_withdrawn "$msg" >/dev/null && ! intercom_answered "$msg" >/dev/null; then
    {
      printf 'intercom: ✗ pickup: `%s` is a question for the user, and nothing says what became of it — not archived: `%s` waits for the answer.\n' "$slug" "$sender"
      printf '   They answered in this session:\n     intercom answer %s --word '"'"'<their words, verbatim>'"'"'\n' "$slug"
      if [ "$sender" = "$id" ]; then
        printf '   Settled another way, or needed no more:\n     intercom ask --withdraw %s/%s --why '"'"'<how it was decided>'"'"'\n' "$id" "$slug"
      else
        printf '   Settled another way, or needed no more:\n     intercom reply %s --done '"'"'<how it was decided, by whom>'"'"' --ball '"'"'nobody — closed'"'"'\n' "$slug"
      fi
      printf '   Put on their list at HQ, for nobody sits here or its session is gone:\n     intercom pickup %s --forwarded '"'"'<identity>/<slug of the letter there, or the file with the line>'"'"'\n' "$slug"
      printf '   Not put to them yet: do that first.\n'
    } >&2
    exit 1
  fi

  if [ "$grow" -eq 1 ]; then
    # The brief stays in the inbox while the crystal is grown: mark it taken,
    # so a session elsewhere does not start on it meanwhile.
    _ic_settle "$msg"
    intercom_take "$msg" || printf 'intercom: ⚠ could not mark %s taken\n' "$slug" >&2
    intercom_taken_note add "$id/$slug"
    printf '🌱 intercom: promote message → workitem\n'
    _ic_stale_lines "$id" "$slug" "was taken by $(_intercom_taker)"
    printf '    message: %s   (taken: %s)\n' "$msg" "$(_intercom_taker)"
    _ic_continuation_lines "$id" "$slug" "$msg"
    printf '    next: run /vdm:crystal-grow %s, seed the workitem from the body above,\n' "$slug"
    # The outcome is owed after the work, and the brief is archived before it
    # starts. Named as a Next action, the promise is held by the crystal-cut
    # gate instead of by anyone's memory.
    if [ -n "$sender" ] && ! _ic_own_note "$msg" "$id"; then
      printf '          add the outcome you owe the sender to its Next actions:\n'
      printf '            - [ ] Outcome to `%s`: %s\n' "$sender" "$(_ic_reply_hint "$slug")"
    fi
    printf '          then archive with: /vdm:intercom pickup %s\n' "$slug"
    return 0
  fi

  # Said before it moves, and both texts stay: this one gets a name of its own there.
  _ic_earlier_lines "$msg" ""
  _ic_mark_before_archive "$msg" "$id" "$slug"
  if [ "$passed_set" -eq 1 ]; then
    _intercom_fm_put "$msg" forwarded "$(date -u +%Y-%m-%dT%H:%M:%SZ) $passed" \
      || _ic_die "pickup: could not write into $msg where it went — nothing archived."
  fi
  local dest
  dest="$(_ic_archive "$msg")" || exit 1
  printf '✅ intercom: archived → %s\n' "$dest"
  [ "$passed_set" -eq 0 ] || printf '   ↪ passed on to %s: chain and check say so to whoever asked.\n' "$passed"
  _ic_archive_pair "$dest" "$id"
  _ic_continuation_lines "$id" "$slug" "$dest"

  # A ball this letter leaves here, written nowhere at home yet, is named at the
  # moment of the act (held-ball-after-pickup, DL #2), as `reply` does for an
  # outcome it sends. Later sessions see it at their start until it is written.
  if [ -n "$sender" ] && [ "$sender" != "$id" ] && grep -q '^- \[ \] ' "$dest" 2>/dev/null; then
    local balls
    local hf
    hf="$(_intercom_mktemp 2>/dev/null)" && _intercom_home_lines > "$hf"
    balls="$(intercom_letter_balls "$dest" "$id" "${hf:-/dev/null}" "$(_intercom_my_names "$id")")"
    rm -f "${hf:-}"
    if [ -n "$balls" ]; then
      printf '↪ intercom: your ball in this letter — written in no crystal or pending file here:\n'
      printf '%s\n' "$balls" | sed 's/^/    - [ ] /'
      printf '   Write it where this project keeps its open items now (/vdm:crystal-bud); one that lives elsewhere:\n'
      printf '   intercom ball-home %s '"'"'<where it lives>'"'"'\n' "$(basename "$dest" .md)"
    fi
  fi

  # A note to yourself is read against the clock. It is written for "the next
  # session", and the next session may open four minutes later: on 2026-10-21 a
  # note "first — the sheet for 22.10" was written at 22:11 for the morning,
  # picked up at 22:15, and the sheet for tomorrow was proposed on the evening
  # before. The local time is printed here, at the moment the note is taken, so
  # a move bound to a later time is named deferred instead.
  #
  # Only a later time. A due date is a deadline, and a move bound to an event is
  # due once the event happened: on 2026-10-24 a note read with this line at
  # 18:38 had items "by 25.10" and "by 26.10"; all were called deferred and the
  # owner was told "nothing today" — one was bound to an event that had happened
  # at 16:35, the others carried `due:` and could be done at once (echelon).
  if [ -n "$sender" ] && _ic_own_note "$dest" "$id" && ! intercom_program_letter "$dest"; then
    printf '    🕐 local time: %s — a move this note binds to a later time («с утра», «завтра») is deferred, not proposed;\n' \
      "$(date '+%Y-%m-%d %H:%M %Z')"
    printf '       a due date is a deadline, not a start; a move bound to an event — check whether it has happened.\n'
  fi

  # The receipt: a letter its sender's work waits on (`waits:`) was read. It starts a
  # turn in the sender's session, so for any other letter nothing is offered, the
  # sender's sessions included — a name printed here is written to. The outcome comes
  # as a letter, and `sent` shows the rest (docs/tasks/intercom-wake-bypasses-send, DL #3).
  # Offered only while the sender has a live session to tell.
  local live choice verdict wname wstatus why wmode wsid
  if [ -n "$sender" ] && [ "$sender" != "$id" ] && [ -n "$(intercom_fm_field "$dest" waits)" ]; then
    live="$(intercom_live_sessions "$sender")"
    if [ -n "$live" ]; then
      printf '    📣 the sender `%s` has live session(s) on this machine: %s\n' "$sender" "$(_ic_live_list "$live")"
      choice="$(intercom_wake_choice "$sender" "$live")"
      IFS=$'\037' read -r verdict wname wstatus why wmode wsid <<<"$choice"
      if [ "$verdict" = "wake" ]; then
        printf '       → send a receipt to one: %s — %s — with your cross-session message tool (Claude Code: SendMessage):\n' "$(_ic_addr "$wname" "$wsid")" "$why"
        printf '         ✅ intercom: `%s` picked up by `%s`.\n' "$slug" "$id"
      else
        printf '       → no receipt here: %s.\n' "$why"
      fi
    fi
  fi

  # "Received" is not "done". A brief — a letter from someone else that is not
  # itself an answer — owes its sender an outcome, and until a letter back names
  # it, every pickup says so with the command that closes it.
  if [ -n "$sender" ] && ! _ic_own_note "$dest" "$id" \
     && [ -z "$(intercom_fm_field "$dest" reply-to)" ] \
     && ! _ic_outcome_sent "$id" "$sender" "$slug"; then
    printf '    ↩ no outcome has gone back to `%s` yet. Once this brief'"'"'s items are closed — even if it asks for nothing back:\n' "$sender"
    printf '         %s\n' "$(_ic_reply_hint "$slug")"
  fi
}

# _ic_own_balls <body-file> <identity> <name>… — the open items of an outcome whose ball
# this agent holds and that no open item of a crystal here holds yet, as lines
# to write down. Field case (the machine agent, 2026-10-23): a reply named its
# sender as the holder, the promise was written nowhere else, and it was found
# undone two weeks later when the fault came back. The letter goes to the
# sender's store; nothing in this repository reminds. An item reads
# "<who> — <what>", and <who> is resolved through the directory, so any of this
# agent's names counts. The open items of the crystals are the pair: a promise
# already written down is not named, so the line appears only when it is owed.
# Written down: an open item has the ball's text, or names the letter answered by one
# of its <name>s — its slug, its file's name — as `pickup` reads a home. Open items
# only: a ticked one is done, and this ball is new (intercom-reply-own-ball-by-slug).
# "<who> — nothing" is no item (_IC_AWK_NOTHING).
_ic_own_balls() {
  local body="$1" id="$2" item who what core r open="" lib
  shift 2
  lib="$_INTERCOM_SCRIPT_DIR/../lib/crystal-path.sh"
  if [ -f "$lib" ]; then
    open="$( . "$lib" 2>/dev/null || exit 0
             find_workitems 2>/dev/null | while IFS= read -r w; do _unchecked_lines "$w"; done )"
  fi
  ! _intercom_names_any "$open" "$@" || return 0
  while IFS= read -r item; do
    item="${item#- \[ \] }"
    case "$item" in
      *" — "*) who="${item%%" — "*}"; what="${item#*" — "}" ;;
      *" – "*) who="${item%%" – "*}"; what="${item#*" – "}" ;;
      *" - "*) who="${item%%" - "*}"; what="${item#*" - "}" ;;
      *) continue ;;
    esac
    r="$(intercom_resolve_target "$who" 2>/dev/null)" && [ "$r" = "$id" ] || continue
    core="${what%%⏰*}"; core="${core%"${core##*[![:space:]]}"}"
    [ -n "$core" ] || core="$what"
    grep -qF -- "$core" <<<"$open" && continue
    printf '%s\n' "$what"
  done < <(LC_ALL=C awk "$_IC_AWK_NOTHING"'/^- \[ \] / && !nothing(ball_what(substr($0, 7)))' "$body" 2>/dev/null)
}

# ---------------------------------------------------------------------------
# A ball left to this project's own main session (intercom-main-session-ball-unseen).
# Only the user opens that session, and an outcome goes to the brief's sender: six
# reports left "to the main session, no date" were seen by nobody until the user asked
# a day later why (field case, 2026-12-20). The rule "a step in the same turn" stood in
# the skill; of 38 such balls since it did, 7 had their step. So an intercom session
# nobody sits at does not send such an outcome until the user has been told, or their
# list at HQ. That a crystal names the brief frees nothing: in the field case one did.
# ---------------------------------------------------------------------------

# _ic_main_balls <body file> <names> — "<item>\t<topic>" for every open item whose ball
# lies with the main session of the agent <names> are of: the holder is that agent (or
# nobody but the session) and a main or working session is named; or the agent's name
# stands right after it, whoever holds the item ("the owner — open a working session of
# X"). An item may hold several balls, parted by "; ". One that names a queue is passed
# over: a project with a queue raises its work itself (DL #3).
_ic_main_balls() {
  _IC_NAMES="$2" LC_ALL=C awk "$_IC_AWK_NOTHING"'
    function fold(s) { s = tolower(s); gsub(/[ \t_]+/, "-", s); sub(/^-+/, "", s); sub(/-+$/, "", s); return s }
    # The earliest separator of "<who> — <what>": where it starts; SEPLEN is its length.
    function sep(s,   i, k, best) {
      best = 0
      for (i = 1; i <= nsep; i++) if ((k = index(s, seps[i])) && (!best || k < best)) { best = k; SEPLEN = length(seps[i]) }
      return best
    }
    function ours(s,   k, who, c) {
      if (!match(s, MARK)) return 0
      k = sep(s); who = k ? substr(s, 1, k - 1) : s
      if (match(who, MARK)) who = substr(who, 1, RSTART - 1)
      if ((c = match(who, /[,(]/))) who = substr(who, 1, c - 1)
      gsub(/[*`]/, "", who); who = fold(who)
      if (who == "") return match(s, MARK) && (!k || RSTART < k)
      return (who in mine)
    }
    function named_after(s,   n, re, rest) {
      while (match(s, MARK)) {
        s = substr(s, RSTART + RLENGTH); rest = tolower(s); sub(/^([ `(]|\302\253|of )+/, "", rest)
        for (n in mine) {
          # A whole name: "hop-w-2" and "hop-w.example" are others, "hop-w." ends a sentence.
          re = n; gsub(/[.]/, "[.]", re); gsub(/-/, "[ _-]+", re)
          if (rest ~ ("^" re "($|[.]?($|[^A-Za-z0-9._\200-\377-]|\302\273))")) return 1
        }
      }
      return 0
    }
    function after_sep(s,   k) { k = sep(s); return k ? substr(s, k + SEPLEN) : s }
    function topic(s,   n, w, i, out) {
      s = after_sep(s)
      sub(/[ \t]*\342\217\260.*$/, "", s); n = split(s, w, /[ \t]+/); out = ""
      for (i = 1; i <= n; i++) { if (length(out) + length(w[i]) > 110) break; out = out (out == "" ? "" : " ") w[i] }
      return out
    }
    BEGIN {
      n = split(ENVIRON["_IC_NAMES"], a, "\n"); for (i = 1; i <= n; i++) if (a[i] != "") mine[a[i]] = 1
      nsep = split(" \342\200\224 | \342\200\223 | - |: ", seps, "|")
      MARK = "((О|о)сновн|(Р|р)абоч)[^ ]* +сесси[^] `.,;:()]*( +владельца)?" \
             "|(в |\\()сесси[^ ]* +владельца|сессией +владельца" \
             "|([Mm]ain|[Ww]orking|[Oo]wner\047s|[Uu]ser\047s|(^|[^A-Za-z])[Ww]ork) +session"
    }
    /^- \[ \] / {
      item = substr($0, 7)
      if (item ~ /(О|о)черед|[Qq]ueue/) next
      n = split(item, seg, /; /); hit = ""
      for (i = 1; i <= n && hit == ""; i++) if ((ours(seg[i]) || named_after(seg[i])) && !nothing(after_sep(seg[i]))) hit = seg[i]
      if (hit == "" && ours(item) && !nothing(after_sep(item))) hit = item
      if (hit != "") printf "%s\t%s\n", item, topic(hit)
    }' "$1" 2>/dev/null
}

# _ic_dated_here <name>… — an open item of a crystal here names the letter by one of
# these and has a date: the session start names it once the date has come.
_ic_dated_here() {
  local lib="$_INTERCOM_SCRIPT_DIR/../lib/crystal-path.sh" dated
  [ -f "$lib" ] || return 1
  dated="$( . "$lib" 2>/dev/null || exit 0
            find_workitems 2>/dev/null | _unchecked_lines_batch | cut -f2- | _IC_RE="$_VDM_DUE_RE" awk '$0 ~ ENVIRON["_IC_RE"]' )"
  [ -n "$dated" ] && _intercom_names_any "$dated" "$@"
}

# _ic_own_hq — the HQ that keeps the user's list for this project, as the access layer
# names it; nothing when there is no access layer here, or it names no known agent.
_ic_own_hq() {
  local holder path top hq
  holder="$(intercom_role_resolve access-layer 2>/dev/null)" || return 0
  path="$(intercom_checkouts "$holder" | sed -n 1p)"
  [ -n "$path" ] && [ -x "$path/bin/echelon" ] || return 0
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || top="$PWD"
  hq="$("$path/bin/echelon" hq "$top" --obligations 2>/dev/null </dev/null | head -n 1)"
  [ -n "$hq" ] || return 0
  intercom_resolve_target "$hq" 2>/dev/null || true
}

# _ic_user_told <identity> <sender> <hq> <body> <name>… — the user, or their list at HQ,
# has heard of the letter called <name>: a step handed on it; a letter to the HQ that
# names it, an answer to the HQ's own brief only with the line that opens the session; or this very outcome, when it goes to the HQ and
# holds the line that opens the session. No HQ known: the outcome is the one way left.
_ic_user_told() {
  local id="$1" sender="$2" hq="$3" body="$4" n f mine rc=1
  shift 4
  if [ -z "$hq" ] || [ "$hq" = "$sender" ]; then
    ! grep -qE 'vdx ai .*--focused' "$body" 2>/dev/null || return 0
  fi
  mine="$(_intercom_mktemp 2>/dev/null)" || return 1
  { _intercom_mine_in "$id" "$sender"
    # A step handed to this project's own HQ session lies in its own inbox.
    [ "$hq" = "$id" ] || _intercom_mine_in "$id" "$id"
    [ -z "$hq" ] || [ "$hq" = "$sender" ] || _intercom_mine_in "$id" "$hq"; } > "$mine"
  for n in "$@"; do
    while IFS= read -r f; do
      if [ "$(intercom_fm_field "$f" reply-to)" = "$id/$n" ]; then
        # To the sender it is a step, or an answer — which tells nobody, unless the
        # sender is the HQ and the line is in it. To another HQ it is the telling.
        if [ "$(intercom_fm_field "$f" ask)" = step ]; then rc=0; break 2; fi
        [ "$hq" != "$sender" ] || grep -qE 'vdx ai .*--focused' "$f" 2>/dev/null || continue
      fi
      case "$f" in "$(intercom_inbox_dir "$hq")"/*) rc=0; break 2 ;; esac
    done < <(_intercom_named_in "$n" "$mine")
  done
  rm -f "$mine"
  return "$rc"
}

# _ic_refuse_main_ball <verb> <letter> <identity> <sender> <body> — exits 5, before a
# byte is written, when the outcome <body> leaves a ball to the main session here and
# the user has not been told. The remedy is one line that runs as printed.
_ic_refuse_main_ball() {
  local verb="$1" msg="$2" id="$3" sender="$4" body="$5"
  intercom_mail_session && ! intercom_stays_session || return 0
  local balls slug name topic top hq ic run text step
  balls="$(_ic_main_balls "$body" "$(_intercom_my_names "$id")")"
  [ -n "$balls" ] || return 0
  name="$(basename "$msg" .md)"; slug="$(intercom_fm_field "$msg" slug)"; slug="${slug:-$name}"
  ! _ic_dated_here "$name" "$slug" || return 0
  hq="$(_ic_own_hq)"
  ! _ic_user_told "$id" "$sender" "$hq" "$body" "$name" "$slug" || return 0

  topic="$(printf '%s\n' "$balls" | head -n 1 | cut -f2)"
  topic="$(_intercom_topic_clean "$name: $topic")"
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || top="$PWD"
  run="$(_ic_focused_line "$top" "$topic")"
  ic="$(intercom_sq "$_INTERCOM_SCRIPT_DIR/intercom.sh")"
  {
    printf 'intercom: ✗ %s: this leaves a ball to the main session of `%s`, and the user has not been told — nothing sent, nothing archived.\n' "$verb" "$id"
    printf '%s\n' "$balls" | cut -f1 | sed 's/^/    - [ ] /'
    printf '   Only the user opens that session, and this letter goes to `%s`. ' "$sender"
    _ic_ask_way "$msg" "$id" "$sender"
    if [ -z "$_IC_WAY_WHY" ]; then
      printf 'Hand them the step, then run the same %s again:\n' "$verb"
      printf '     bash %s step %s --work %s\n' "$ic" "$(intercom_sq "$name")" "$(intercom_sq "$topic")"
    elif [ -n "$hq" ] && [ "$hq" != "$sender" ]; then
      step="$(_ic_free_slug "$hq" "$name-step")"
      text="- [ ] the user — open a working session of \`$id\`; the letter $id/$name waits on it: $run"
      printf 'Put the step on their list at HQ, then run the same %s again:\n' "$verb"
      printf '     %s\n' "$(_ic_hq_line "$hq" "$step" "A step for the user: a working session of $id" "$text")"
    else
      text="the user — open a working session of $id: $run"
      if [ "$verb" = reply ]; then
        printf 'Say the step in it: run the same reply with this added (in a --body file: the text as an item, `- [ ] …`):\n'
      else
        printf 'Say the step in it: add this to the body as an item, `- [ ] …`, and send again:\n'
      fi
      printf '     --ball %s\n' "$(intercom_sq "$text")"
    fi
    printf '   Not needed when an open item of a crystal here names `%s` and has a date, (due: YYYY-MM-DD): the session start raises it then.\n' "$name"
  } >&2
  exit 5
}

# `reply` — close a letter you received with its outcome: what was done, where,
# and whose ball it is now. The recipient and the chain link come from the
# letter's own envelope, so there is nothing to remember and nothing to mistype;
# the letter may still be in the inbox (archived here, in the same step) or
# already in `_done/` (the crystal path: picked up when the work started).
cmd_reply() {
  local ref="" title="" from_agent="" slug_out="" body_file="" body_set=0 force=0 waits="" waits_set=0
  local dones=() links=() balls=()
  local usage="Usage: intercom reply <letter> (--done '<what>' [--link <url>]... --ball '<who — what ⏰ date>' | --body <file>) [--title T] [--slug S] [--from-agent A] [--waits '<what of yours waits on it>'] [--force]"
  ref="${1:-}"; [ $# -gt 0 ] && shift
  case "$ref" in -*) _ic_die "reply: the first argument is the letter you answer. $usage" ;; esac
  while [ $# -gt 0 ]; do
    case "$1" in
      --done|--link|--ball|--body|--title|--slug|--from-agent|--waits)
                      _intercom_need_value "$1" $# || exit 2 ;;
    esac
    case "$1" in
      --done)         dones+=("$2"); shift 2 ;;
      --done=*)       dones+=("${1#--done=}"); shift ;;
      --link)         links+=("$2"); shift 2 ;;
      --link=*)       links+=("${1#--link=}"); shift ;;
      --ball)         balls+=("$2"); shift 2 ;;
      --ball=*)       balls+=("${1#--ball=}"); shift ;;
      --body)         body_file="$2"; body_set=1; shift 2 ;;
      --body=*)       body_file="${1#--body=}"; body_set=1; shift ;;
      --title)        title="$2"; shift 2 ;;
      --title=*)      title="${1#--title=}"; shift ;;
      --slug)         slug_out="$2"; shift 2 ;;
      --slug=*)       slug_out="${1#--slug=}"; shift ;;
      --from-agent)   from_agent="$2"; shift 2 ;;
      --from-agent=*) from_agent="${1#--from-agent=}"; shift ;;
      --waits)        waits="$2"; waits_set=1; shift 2 ;;
      --waits=*)      waits="${1#--waits=}"; waits_set=1; shift ;;
      --force)        force=1; shift ;;
      *)              _ic_die "reply: unknown argument '$1' — nothing sent. $usage" ;;
    esac
  done
  _ic_no_flag reply "$slug_out" "the new letter's <slug>" "$usage"
  [ -n "$ref" ] || _ic_die "reply: missing <letter>. $usage"

  # What goes back is decided before anything is looked up: an outcome is
  # either written (--body) or stated (--done + --ball), and "whose ball" is the
  # half that is forgotten — so it is required, even when the answer is "nobody".
  if [ "$body_set" -eq 1 ] && [ ${#dones[@]} -gt 0 -o ${#links[@]} -gt 0 -o ${#balls[@]} -gt 0 ]; then
    _ic_die "reply: --body, or --done/--link/--ball — not both. $usage"
  fi
  if [ "$body_set" -eq 0 ]; then
    [ ${#dones[@]} -gt 0 ] || _ic_die "reply: say what was done — --done '<what>' (and --ball), or --body <file>. $usage"
    [ ${#balls[@]} -gt 0 ] || _ic_die "reply: whose ball is it now? --ball '<who — what ⏰ date>'; when nothing is left: --ball 'nobody — closed'. $usage"
  fi

  # The letter answered is one YOU received: its sender is who gets the reply.
  # Continuing someone else's letter is a relay, and that is `send --reply-to`.
  local id inbox slug msg
  id="$(intercom_identity)"
  case "$ref" in
    */*) [ "${ref%%/*}" = "$id" ] \
           || _ic_die "reply: \`$ref\` is not a letter you received — reply answers your own inbox. To continue someone else's letter: intercom send <to> <slug> --reply-to $ref"
         slug="${ref##*/}" ;;
    *)   slug="$ref" ;;
  esac
  slug="$(_ic_sanitize_slug "${slug%.md}")"
  inbox="$(intercom_inbox_dir "$id")"
  slug="$(_ic_main_slug "$inbox" "$slug")"
  # Taken here, and closed by another session meanwhile: that one's outcome stands.
  local lost
  lost=""
  if [ "$force" -eq 0 ] && grep -qxF -- "$id/$slug" "$(intercom_taken_list "${CLAUDE_CODE_SESSION_ID:-none}")" 2>/dev/null; then
    lost="$(intercom_lost "$id/$slug")"
  fi
  case "$lost" in closed*)
    _ic_die "reply: '$slug' was closed by $(_ic_mark_who "${lost#*$'\037'}") while you had it — nothing sent. Its outcome is with the sender: intercom chain $id/$slug. Something of yours it does not say: intercom reply $slug … --force" ;;
  esac
  msg=""
  if [ -f "$inbox/$slug.md" ] && [ -n "$(intercom_done_copy "$inbox/$slug.md")" ] && [ "$force" -eq 0 ]; then
    # Closed already, and the file in the inbox is a copy sync brought back: the
    # letter answered is the archived one.
    msg="$(intercom_done_copy "$inbox/$slug.md")"
    rm -f "$inbox/$slug.md"
    slug="$(basename "$msg" .md)"
  elif [ -f "$inbox/$slug.md" ]; then
    msg="$inbox/$slug.md"
  elif [ -f "$inbox/_done/$slug.md" ]; then
    msg="$inbox/_done/$slug.md"
  fi
  [ -n "$msg" ] || _ic_die "reply: no letter '$slug' in your inbox or its archive ($inbox)."
  if [ "$force" -eq 0 ] && [ "$msg" = "$inbox/$slug.md" ]; then
    _ic_refuse_if_taken "reply" "$msg" "$slug"
  fi
  local sender envslug
  envslug="$(intercom_fm_field "$msg" slug)"
  sender="$(intercom_fm_field "$msg" from)"
  [ -n "$sender" ] || _ic_die "reply: '$slug' names no sender in its envelope — nothing to reply to."
  if _ic_own_note "$msg" "$id" && intercom_program_letter "$msg"; then
    _ic_die "reply: a program of this project wrote '$slug' — there is nobody to send an outcome to. Done with it: intercom pickup $slug. Something in it is the user's to do or to answer: intercom step or ask on it."
  fi
  if _ic_own_note "$msg" "$id" && [ -n "$(intercom_fm_field "$msg" ask)" ]; then
    _ic_die "reply: this project's own intercom session asked '$slug' of the user — nothing goes to another agent. Their answer: intercom answer $slug --word '<their words, verbatim>'. Settled another way: intercom ask --withdraw $id/$slug --why '<how it was decided>'."
  fi
  ! _ic_own_note "$msg" "$id" || _ic_die "reply: '$slug' is a note from yourself — there is nobody to send an outcome to. Done with it: intercom pickup $slug. Something in it is the user's to do or to answer: intercom step or ask on it."
  # Checked here, not left to send: send's refusal is written for a recipient
  # the sender typed, and its advice (--to, --first-contact) does not fit an
  # answer to a letter whose envelope is wrong.
  if ! intercom_resolve_target "$sender" >/dev/null 2>&1; then
    _ic_die "reply: '$slug' names \`$sender\` as its sender, and no agent answers to that name — nothing sent, nothing archived. Such a letter was sent from outside its project, so the envelope carries a directory's name. Once you know who wrote it: intercom send <identity> $slug-outcome --reply-to $id/$slug --body <file>" 2
  fi

  # A slug that is free in the recipient's inbox AND archive: a second outcome
  # of the same brief is normal (items close at different times), and a slug
  # taken in `_done/` would make the reference to it ambiguous later.
  # Free HERE is not free: the check above sees this machine only. One brief
  # sent to several agents gets one answer from each, and each answer would be
  # `<slug>-outcome` — field case (reported 2026-10-13): echelon sent one
  # brief to several agents, two of them answered from two machines 46 s
  # apart, and Syncthing turned the second answer into a conflict copy. So when
  # the sender's letter under this slug lies in another agent's inbox or
  # archive too, the answer carries the answerer's identity: two answerers, two
  # names, whatever either machine has seen yet.
  local rinbox base n
  rinbox="$(intercom_inbox_dir "$sender")"
  if [ -z "$slug_out" ]; then
    base="$slug-outcome"
    _ic_brief_went_to_others "$sender" "$slug" "$id" && base="$slug-outcome-$id"
    slug_out="$base"; n=2
    while [ -e "$rinbox/$slug_out.md" ] || [ -e "$rinbox/_done/$slug_out.md" ]; do
      slug_out="$base-$n"; n=$((n + 1))
    done
  fi
  if [ -z "$title" ]; then
    title="$(grep -m1 '^# ' "$msg" 2>/dev/null | sed 's/^# //')"
    title="Outcome: ${title:-$slug}"
  fi

  # Global, not local: the EXIT trap runs after this function has returned —
  # or from inside `cmd_send`, which exits on a refusal — and a local would be
  # gone by then, leaving the file behind.
  if [ "$body_set" -eq 0 ]; then
    # An explicit template: a bare `mktemp` on macOS ignores $TMPDIR.
    local tmpdir="${TMPDIR:-/tmp}"
    _IC_REPLY_BODY="$(mktemp "${tmpdir%/}/intercom-reply.XXXXXX" 2>/dev/null)" \
      || _ic_die "reply: cannot create a temporary body."
    _IC_BODY_LABEL="rendered from --done/--link/--ball"
    trap _ic_cleanup EXIT
    {
      printf '## Done\n\n'
      local x
      for x in "${dones[@]}"; do printf -- '- %s\n' "$x"; done
      for x in "${links[@]+"${links[@]}"}"; do printf -- '- %s\n' "$x"; done
      printf '\n## Ball\n\n'
      for x in "${balls[@]}"; do printf -- '- [ ] %s\n' "$x"; done
    } > "$_IC_REPLY_BODY"
    body_file="$_IC_REPLY_BODY"
  fi

  # A stream is read once, here: the checks below and `send` read the copy.
  if [ "$body_set" -eq 1 ] && [ -n "$body_file" ] && [ ! -f "$body_file" ] && [ ! -d "$body_file" ] && [ -r "$body_file" ]; then
    _IC_REPLY_BODY="$(mktemp "${TMPDIR:-/tmp}/intercom-reply.XXXXXX" 2>/dev/null)" \
      || _ic_die "reply: cannot create a temporary body."
    cat -- "$body_file" > "$_IC_REPLY_BODY" 2>/dev/null || _ic_die "reply: cannot read body '$body_file' — nothing sent."
    _IC_BODY_LABEL="$body_file"
    body_file="$_IC_REPLY_BODY"
  fi
  _ic_refuse_main_ball reply "$msg" "$id" "$sender" "$body_file"

  # Before the outcome goes, not after: it may be the second one on this letter.
  _ic_continuation_lines "$id" "$slug" "$msg"

  # A clash already on disk — an older version, or a sender on another machine
  # that has not updated, wrote this slug while its namesake lay in _done/. Then
  # `<id>/<slug>` names both letters, so the brief is archived FIRST: a clash in
  # _done/ gives it a name of its own, and the reply links to that name.
  local reply_ref="$id/$slug"
  [ "$msg" != "$inbox/$slug.md" ] || _ic_mark_before_archive "$msg" "$id" "$slug"
  if [ "$msg" = "$inbox/$slug.md" ] && [ -e "$inbox/_done/$slug.md" ]; then
    msg="$(_ic_archive "$msg")" || exit 1
    reply_ref="$(intercom_letter_ref "$msg")"
    printf '✅ intercom: archived first, as %s — `%s/%s` also names an older letter in your archive.\n' "$msg" "$id" "$slug"
    printf '   Should the reply below fail, answer it as: intercom reply %s …\n' "${reply_ref#*/}"
  fi

  local args=("$sender" "$slug_out" --title "$title" --reply-to "$reply_ref" --body "$body_file")
  [ -n "$from_agent" ] && args+=(--from-agent "$from_agent")
  [ "$waits_set" -eq 0 ] || args+=(--waits "$waits")
  cmd_send "${args[@]}"

  if [ "$msg" = "$inbox/$slug.md" ]; then
    local dest
    dest="$(_ic_archive "$msg")" || exit 1
    printf '✅ intercom: the brief is archived → %s\n' "$dest"
  fi

  local own
  own="$(_ic_own_balls "$body_file" "$id" "$slug" "$envslug")"
  if [ -n "$own" ]; then
    if [ "$sender" = "$id" ]; then
      printf '↪ intercom: a ball of this project — once the letter is read, nothing here will remind anyone of it:\n'
    else
      printf '↪ intercom: your own ball — the letter leaves this repository, and nothing here will remind you of it:\n'
    fi
    printf '%s\n' "$own" | sed 's/^/    - [ ] /'
    printf '   Write it into your crystal'"'"'s Next actions now (/vdm:crystal-bud); a step bound to an event: — when: <the event>.\n'
  fi
}

# `ask <letter> --question …` — a question for the owner on a letter you received
# goes to the session that wrote that letter (intercom-hitl-via-initiator, DL #5).
# The one place that decides the route: with no such session it refuses and names
# the list at HQ, so the fallback needs remembering by nobody. The letter stays
# here, released with what it waits for, and `close` counts it as handled.
cmd_ask() {
  local ref="" question="" slug_out="" force=0 options=()
  local usage="Usage: intercom ask <letter> --question '<as the user should read it>' [--option '<option>']... [--slug S] [--force] | intercom ask --withdraw <question letter> (--word '<their words, verbatim>' | --why '<how it was decided>')"
  ref="${1:-}"; [ $# -gt 0 ] && shift
  if [ "$ref" = --withdraw ]; then _ic_withdraw "$@"; return; fi
  case "$ref" in ''|-*) _ic_die "ask: the first argument is the letter the question is about. $usage" ;; esac
  while [ $# -gt 0 ]; do
    case "$1" in
      --question|--option|--slug) _intercom_need_value "$1" $# || exit 2 ;;
    esac
    case "$1" in
      --question) question="$2"; shift 2 ;;
      --option)   options+=("$2"); shift 2 ;;
      --slug)     slug_out="$2"; shift 2 ;;
      --force)    force=1; shift ;;
      *)          _ic_die "ask: unknown argument '$1' — nothing sent. $usage" ;;
    esac
  done
  _ic_no_flag ask "$slug_out" "the new letter's <slug>" "$usage"
  [ -n "$(printf '%s' "$question" | tr -d '[:space:]')" ] || _ic_die "ask: the question is what the user reads — --question '<it>'. $usage"
  local id inbox slug msg sender
  id="$(intercom_identity)"
  inbox="$(intercom_inbox_dir "$id")"
  slug="${ref##*/}"; slug="$(_ic_sanitize_slug "${slug%.md}")"
  msg="$inbox/$slug.md"
  [ -f "$msg" ] || _ic_die "ask: no pending message '$slug' in your inbox ($inbox). A question on no letter goes to the list at HQ."
  [ "$force" -eq 1 ] || _ic_refuse_if_taken "ask" "$msg" "$slug"
  sender="$(intercom_fm_field "$msg" from)"
  [ -n "$sender" ] || _ic_die "ask: '$slug' names no sender in its envelope — nobody to ask through."
  intercom_resolve_target "$sender" >/dev/null 2>&1 \
    || _ic_die "ask: '$slug' names \`$sender\` as its sender, and no agent answers to that name — nothing sent." 2

  _ic_ask_way "$msg" "$id" "$sender"
  if [ -n "$_IC_WAY_WHY" ]; then
    {
      printf 'intercom: ✗ %s on `%s/%s` — %s. Nothing sent.\n' "${_IC_WAY_HERE:-nobody to ask through}" "$id" "$slug" "$_IC_WAY_WHY"
      _ic_hq_way "$id/$slug" ask "answer: $question$(printf ' · %s' "${options[@]+"${options[@]}"}" | sed 's/^ · $//')"
    } >&2
    exit 3
  fi

  local rinbox base n title
  rinbox="$(intercom_inbox_dir "$_IC_WAY_TO")"
  if [ -z "$slug_out" ]; then
    base="$slug-ask"; slug_out="$base"; n=2
    while [ -e "$rinbox/$slug_out.md" ] || [ -e "$rinbox/_done/$slug_out.md" ]; do
      slug_out="$base-$n"; n=$((n + 1))
    done
  fi
  title="$(grep -m1 '^# ' "$msg" 2>/dev/null | sed 's/^# //')"
  title="Question for the user: ${title:-$slug}"

  local tmpdir="${TMPDIR:-/tmp}" x
  _IC_REPLY_BODY="$(mktemp "${tmpdir%/}/intercom-reply.XXXXXX" 2>/dev/null)" || _ic_die "ask: cannot create a temporary body."
  _IC_BODY_LABEL="rendered from --question/--option"
  trap _ic_cleanup EXIT
  {
    printf '## The question\n\n%s\n' "$question"
    if [ ${#options[@]} -gt 0 ]; then
      printf '\nOptions:\n\n'
      for x in "${options[@]}"; do printf -- '- %s\n' "$x"; done
    fi
    [ -z "$_IC_WAY_FOR" ] || printf '\nIt is on the letter `%s/%s` from `%s`, which waits in this project'"'"'s own inbox.\n' "$id" "$slug" "$sender"
    printf '\n## What it takes\n\n'
    printf 'Put it to the user as written, in a plain message, options too: only what they type counts as their word.\n'
    printf 'Their answer goes back with `intercom answer %s --word '"'"'<their words, verbatim>'"'"'`.\n' "$slug_out"
  } > "$_IC_REPLY_BODY"
  _IC_ENVELOPE_EXTRA="ask: owner"
  _IC_ASK=ask
  [ -z "$_IC_WAY_FOR" ] || { printf '%s\n' "$_IC_WAY_SAID"; set -- --for-session "$_IC_WAY_FOR"; }
  cmd_send "$_IC_WAY_TO" "$slug_out" --title "$title" --reply-to "$id/$slug" --body "$_IC_REPLY_BODY" "$@" \
    --waits "the letter $id/$slug, released until the user answers"
  intercom_release "$msg" "the user's answer to $_IC_WAY_TO/$slug_out" \
    || printf 'intercom: ⚠ could not write what %s waits for into its envelope\n' "$slug" >&2
  printf '⏸  intercom: %s waits for the user'"'"'s answer, and check says so; take it again when the answer comes. Take your next letter now.\n' "$slug"
}

# _ic_ask_way <letter> <identity> <sender> — where a question or a step for the user on it
# goes: _IC_WAY_TO is the inbox, _IC_WAY_FOR the session when it is not the letter's
# author, _IC_WAY_SAID the line that says so, _IC_WAY_WHY why there is nobody (then nothing
# is sent), _IC_WAY_HERE the opening of that refusal when the seat is this very session.
#
# `waits:` says whose matter the letter is. With it the sender's work stands still, and the
# user is asked where that work is: in the session that wrote it, unless they left it for
# this project's HQ session (_ic_ask_way_waits). Without it the letter
# brings something for this project, and its own HQ session is the place, when one is
# there (intercom-ask-route-and-withdraw, DL #9; field case 2026-12-02: a question and a
# step about one HQ's matter came to the user in the session that had only reported it).
# A letter one session of this project wrote to another goes back to its author as ever.
_ic_ask_way() {
  local kind a b c away
  _IC_WAY_TO="$3"; _IC_WAY_FOR=""; _IC_WAY_SAID=""; _IC_WAY_HERE=""
  _IC_WAY_WHY="$(_ic_owner_why "$1")"
  if [ -n "$(intercom_fm_field "$1" waits)" ]; then
    away="$(_ic_author_silent "$1")" || return 0
    _ic_ask_way_waits "$2" "$3" "$away"
    return 0
  fi
  [ "$3" != "$2" ] || [ -n "$_IC_WAY_WHY" ] || return 0
  if intercom_hq_session; then
    [ -n "$_IC_WAY_WHY" ] || _IC_WAY_WHY="it does not say its sender's work waits on it, so its question is this project's"
    _IC_WAY_HERE="no letter needed"
    return 0
  fi
  IFS=$'\037' read -r kind a b c <<<"$(intercom_hq_seat "$2")"
  case "$kind" in
    here) _IC_WAY_FOR="$b"; a="$a, live here" ;;
    away) _IC_WAY_FOR="$c"; a="on \`$a\`, where the user typed $(_intercom_ago "$b") ago" ;;
    *)    return 0 ;;
  esac
  _IC_WAY_TO="$2"; _IC_WAY_WHY=""
  _IC_WAY_SAID="👑 intercom: this goes to the user in this project's own HQ session, $a — not to \`$3\`: the letter does not say its sender's work waits on it."
}

# _ic_author_silent <letter> — the owner is not at the session that wrote it: why, in
# words. 1 when they typed there within the hour, or no transcript here says.
_ic_author_silent() {
  local ago
  if [ -n "$_IC_WAY_WHY" ]; then printf '%s' "$_IC_WAY_WHY"; return 0; fi
  ago="$(intercom_typed_ago "$(intercom_fm_field "$1" from-session)")" || return 1
  if [ "$ago" = never ]; then printf 'the user never typed in the session that wrote it'; return 0; fi
  [ "$ago" -ge "$INTERCOM_HQ_SEAT_MIN" ] || return 1
  printf 'the user last typed in the session that wrote it %s ago' "$(_intercom_ago "$ago")"
}

# _ic_ask_way_waits <identity> <sender> <why the owner is not at the author> — a letter its
# sender's work waits on, and nobody to ask at its author: to this project's HQ session, if
# the owner typed there within the hour (DL #15). The work stands either way, and the
# answer comes back to the letter here; `reply` closes it to the author as ever. No such
# session — nothing changes: the author, or the refusal _IC_WAY_WHY already holds.
_ic_ask_way_waits() {
  local kind a b c ago
  if intercom_hq_session; then
    [ -z "$_IC_WAY_WHY" ] || return 0   # refused already, and _ic_hq_way says: put it to them here
    ago="$(intercom_typed_ago "${CLAUDE_CODE_SESSION_ID:-}")" && [ "$ago" != never ] \
      && [ "$ago" -lt "$INTERCOM_HQ_SEAT_MIN" ] || return 0
    _IC_WAY_WHY="$3, and types here"; _IC_WAY_HERE="no letter needed"
    return 0
  fi
  IFS=$'\037' read -r kind a b c <<<"$(intercom_hq_seat "$1" recent)"
  case "$kind" in
    here) _IC_WAY_FOR="$b"; a="$a, live here, where the user typed $(_intercom_ago "$c") ago" ;;
    away) _IC_WAY_FOR="$c"; a="on \`$a\`, where the user typed $(_intercom_ago "$b") ago" ;;
    *)    return 0 ;;
  esac
  _IC_WAY_TO="$1"; _IC_WAY_WHY=""
  _IC_WAY_SAID="👑 intercom: this goes to the user in this project's own HQ session, $a. The work of \`$2\` waits on the letter, but $3."
}

# `ask --withdraw <question letter>` — a question for the user this project asked was
# settled elsewhere, and whoever holds it is not to put it any more. The other inbox is
# not touched: a letter that names the question closes it for everyone who reads both
# (intercom-ask-route-and-withdraw, DL #10; field cases 2026-11-12, 2026-12-17: taken back
# by an ordinary letter, a question went on being named, and the user was asked again).
_ic_withdraw() {
  local ref="" word="" words=0 why="" slug_out="" f hits="" n=0 not_mine=""
  local usage="Usage: intercom ask --withdraw <question letter> (--word '<their words, verbatim>' | --why '<how it was decided>') [--slug S]"
  ref="${1:-}"; [ $# -gt 0 ] && shift
  case "$ref" in ''|-*) _ic_die "ask --withdraw: the first argument is the question letter you sent. $usage" ;; esac
  while [ $# -gt 0 ]; do
    case "$1" in --word|--why|--slug) _intercom_need_value "$1" $# || exit 2 ;; esac
    case "$1" in
      --word) word="$2"; words=$((words + 1)); shift 2 ;;
      --why)  why="$2"; shift 2 ;;
      --slug) slug_out="$2"; shift 2 ;;
      *)      _ic_die "ask --withdraw: unknown argument '$1' — nothing sent. $usage" ;;
    esac
  done
  _ic_no_flag ask "$slug_out" "the new letter's <slug>" "$usage"
  word="$(_intercom_topic_clean "$word" | tr '"' "'")"; why="$(_intercom_topic_clean "$why" | tr '"' "'")"
  [ -n "$word$why" ] || _ic_die "ask --withdraw: whoever holds the question tells the user how it was settled — --word '<their words, verbatim>' or --why '<how it was decided>'. Nothing sent. $usage"
  [ "$words" -le 1 ] || _ic_die "ask --withdraw: --word is given $words times, and the letter carries one — nothing sent. The one that decides goes as --word, the rest in --why."
  local id to slug
  id="$(intercom_identity)"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if [ "$(intercom_fm_field "$f" from)" != "$id" ]; then not_mine="its author is \`$(intercom_fm_field "$f" from)\`, and only the project that asked takes a question back"; continue; fi
    if [ -z "$(intercom_fm_field "$f" ask)" ]; then not_mine="it is no question or step for the user: what changes an ordinary letter goes with intercom send … --reply-to $ref"; continue; fi
    n=$((n + 1)); hits="$hits$f"$'\n'
  done < <(intercom_find_letter "$ref")
  [ "$n" -gt 0 ] || _ic_die "ask --withdraw: ${not_mine:-no letter '$ref' in the store}${not_mine:+ (\`$ref\`)}. Nothing sent. The name is in the note of the letter that waits on it: intercom check --all"
  if [ "$n" -gt 1 ]; then
    _ic_die "ask --withdraw: '$ref' names $n of your questions — nothing sent. Say which: $(printf '%s' "$hits" | while IFS= read -r f; do printf '%s ' "$(intercom_letter_ref "$f")"; done)"
  fi
  f="${hits%$'\n'}"; ref="$(intercom_letter_ref "$f")"; to="${ref%%/*}"; slug="${ref##*/}"
  local prev sid
  if prev="$(intercom_withdrawn "$f")"; then
    _ic_die "ask --withdraw: \`$ref\` is taken back already, at $(intercom_fm_field "$prev" created), $(_ic_decided "$prev") — \`$(intercom_letter_ref "$prev")\`. Nothing sent."
  fi
  prev="$(intercom_answered "$f" || true)"
  if [ -n "$prev" ] && [ -n "$(intercom_fm_field "$prev" owner-word)" ]; then
    _ic_die "ask --withdraw: the user has answered \`$ref\` — \`$(intercom_letter_ref "$prev")\`. Nothing to take back: read the answer."
  fi
  sid="${CLAUDE_CODE_SESSION_ID:-}"
  if [ -n "$word" ]; then
    [ -n "$sid" ] && intercom_word_said "$sid" "$word" "$(intercom_fm_field "$f" created)" \
      || _ic_die "ask --withdraw: those words are not in what the user typed in this session after the question went — nothing sent. Typed here: copy them verbatim, from one message, as whole words. Said elsewhere, or before it, or not in words: --why '<how it was decided>', and the letter says it is without their word." 2
  fi

  # Whoever has put it holds it now; else the session it was addressed to.
  local holder target
  target="$(intercom_fm_field "$f" for-session)"
  case "$f" in */_done/*) ;; *)
    holder="$(intercom_mark_sid "$(intercom_fm_field "$f" taken)")"
    if [ -n "$holder" ]; then case "$(intercom_session_state "$holder")" in gone) ;; *) target="$holder" ;; esac; fi ;;
  esac
  [ -z "$sid" ] || [ "$target" != "$sid" ] || target=""

  local title tmpdir="${TMPDIR:-/tmp}" machine
  [ -n "$slug_out" ] || slug_out="$(_ic_free_slug "$to" "$slug-withdrawn")"
  title="$(grep -m1 '^# ' "$f" 2>/dev/null | sed 's/^# //')"
  title="Taken back, do not ask: ${title#Question for the user: }"
  machine="$(_intercom_machine_name)"
  _IC_REPLY_BODY="$(mktemp "${tmpdir%/}/intercom-reply.XXXXXX" 2>/dev/null)" || _ic_die "ask --withdraw: cannot create a temporary body."
  _IC_BODY_LABEL="rendered from --word/--why"
  trap _ic_cleanup EXIT
  {
    printf '## Taken back\n\nThe question `%s` is settled: do not put it to the user. Already on their screen — one line that it is\nsettled, and how.\n\n' "$ref"
    if [ -n "$word" ]; then
      printf 'The user'"'"'s word, typed in session `%s` on `%s`:\n\n> %s\n' "$sid" "$machine" "$word"
      [ -z "$why" ] || printf '\n%s\n' "$why"
    else
      printf 'How it was decided — without the user'"'"'s word, as `%s` tells it: %s\n' "$id" "$why"
    fi
    printf '\n## What it takes\n\n`intercom pickup %s` puts this letter and the question away. Is the question still in the inbox after it:\n`intercom pickup %s`.\n' "$slug_out" "$slug"
  } > "$_IC_REPLY_BODY"
  _IC_ENVELOPE_EXTRA="withdraws: $ref"
  [ -z "$why" ] || _IC_ENVELOPE_EXTRA="$_IC_ENVELOPE_EXTRA"$'\n'"decided: \"$why\""
  [ -z "$word" ] || _IC_ENVELOPE_EXTRA="$_IC_ENVELOPE_EXTRA"$'\n'"owner-word: \"$word\""$'\n'"owner-session: $sid"$'\n'"owner-machine: $machine"
  _IC_ASK=withdraw
  _IC_FOR="$target"
  cmd_send "$to" "$slug_out" --title "$title" --reply-to "$ref" --body "$_IC_REPLY_BODY"
  if [ -n "$word" ]; then
    printf '🚫 intercom: `%s` is taken back, by the user'"'"'s word «%s», found in what they typed here.\n' "$ref" "$word"
  else
    printf '🚫 intercom: `%s` is taken back WITHOUT the user'"'"'s word, and the letter says so: %s\n' "$ref" "$why"
  fi
  prev="$(intercom_fm_field "$f" forwarded)"
  if [ -n "$prev" ]; then
    printf '   ↪ `%s` had passed it on to `%s`: it stands there too, and a letter there says it is settled.\n' "$to" "${prev#* }"
  fi

  # The letter that waited on it is work again: its note named an answer that will not come.
  local brief note
  brief="$(intercom_fm_field "$f" reply-to)"
  [ "${brief%%/*}" = "$id" ] && intercom_plain_name "${brief##*/}" || return 0
  brief="$(intercom_inbox_dir "$id")/${brief##*/}.md"
  [ -f "$brief" ] || return 0
  note="$(intercom_fm_field "$brief" deferred)"
  case "$(intercom_fm_field "$f" ask):${note#* }" in
    "owner:the user's answer to $ref"|step:"for the user: "*) ;;
    *) return 0 ;;
  esac
  intercom_release "$brief" || { printf 'intercom: ⚠ could not take the note off %s: it still waits for the answer\n' "$brief" >&2; return 0; }
  printf '▶  intercom: `%s` waited on it and is open again. Go on with it by what was decided, or leave it to this project'"'"'s intercom session: intercom take %s\n' \
    "$(basename "$brief" .md)" "$(basename "$brief" .md)"
}

# _ic_owner_why <letter> — why no session of the owner's can be handed something on
# this letter; nothing when the session that wrote it can. Shared by ask, step and the
# refusal of an outcome (_ic_refuse_main_ball). A session an agent started and the owner
# has not joined has nobody to put it to (intercom-ask-route-and-withdraw, DL #2).
_ic_owner_why() {
  local fsid state machine why
  # A note for a time raises an intercom session, and what is left for the owner in it had
  # no way out: `step` refused with exit 1 and no next move (intercom-own-note-step).
  if intercom_program_letter "$1"; then printf 'a program wrote it, with no session behind it'; return 0; fi
  if _ic_own_note "$1" "$(intercom_identity)"; then printf 'it is a note from yourself, with no other session behind it'; return 0; fi
  fsid="$(intercom_fm_field "$1" from-session)"
  if [ -n "$fsid" ]; then
    state="$(intercom_session_state "$fsid")"
    case "$state" in
      gone)  printf 'the session that wrote it is gone' ;;
      live*) ! why="$(_intercom_unattended "$fsid")" || printf 'nobody sits at the session that wrote it: %s' "$why" ;;
      away*) IFS=$'\037' read -r _ machine _ <<<"$state"
             ! why="$(_intercom_unattended_away "$fsid")" || printf 'nobody sits at the session that wrote it, on `%s`: %s' "$machine" "$why" ;;
    esac
  elif [ "$(intercom_fm_field "$1" session)" = mail ]; then
    printf 'it was written in an intercom session, where nobody sits'
  else
    printf 'it names no session: older than vdm 2.70.0, or from a harness that names none'
  fi
}

# `step <letter> (--work '<topic>' | --do '<what>' [--run '<line>'])` — a step for
# the owner that is not a question, by the way of ask: to the session that wrote the
# letter, or, with none, the way to their list at HQ; the letter is released with a
# note `close` counts as left for the owner (intercom-owner-step-and-own-arrival,
# DL #3). Field case, 2026-11-30: an intercom session left a brief's code to the
# project's working session, which only the owner opens; close said 0 letters were
# left for them, and four hours later they asked why nobody had told them.
cmd_step() {
  local ref="" work="" what="" run="" slug_out="" force=0
  local usage="Usage: intercom step <letter> (--work '<topic of the working session>' | --do '<what the user does>' [--run '<the line they paste>']) [--slug S] [--force]"
  ref="${1:-}"; [ $# -gt 0 ] && shift
  case "$ref" in ''|-*) _ic_die "step: the first argument is the letter the step is about. $usage" ;; esac
  while [ $# -gt 0 ]; do
    case "$1" in
      --work|--do|--run|--slug) _intercom_need_value "$1" $# || exit 2 ;;
    esac
    case "$1" in
      --work)  work="$2"; shift 2 ;;
      --do)    what="$2"; shift 2 ;;
      --run)   run="$2"; shift 2 ;;
      --slug)  slug_out="$2"; shift 2 ;;
      --force) force=1; shift ;;
      *)       _ic_die "step: unknown argument '$1' — nothing sent. $usage" ;;
    esac
  done
  _ic_no_flag step "$slug_out" "the new letter's <slug>" "$usage"
  work="$(_intercom_topic_clean "$work")"; what="$(_intercom_topic_clean "$what")"; run="$(_intercom_topic_clean "$run")"
  [ -z "$work" ] || [ -z "$what" ] || _ic_die "step: one step at a time — --work or --do, not both. Nothing sent. $usage"
  [ -n "$work" ] || [ -n "$what" ] || _ic_die "step: name what the user does — --work '<topic>' or --do '<it>'. Nothing sent. $usage"
  [ -z "$run" ] || [ -n "$what" ] || _ic_die "step: --run goes beside --do; --work writes its own line. Nothing sent. $usage"
  local id inbox slug msg sender
  id="$(intercom_identity)"
  inbox="$(intercom_inbox_dir "$id")"
  slug="${ref##*/}"; slug="$(_ic_sanitize_slug "${slug%.md}")"
  msg="$inbox/$slug.md"
  # Archived already: a second outcome of the same brief may leave the step too. Nothing
  # is released then — the letter waits nowhere.
  local archived=0
  if [ ! -f "$msg" ] && [ -f "$inbox/_done/$slug.md" ]; then msg="$inbox/_done/$slug.md"; archived=1; fi
  [ -f "$msg" ] || _ic_die "step: no message '$slug' in your inbox or its archive ($inbox). A step on no letter goes to the list at HQ."
  [ "$force" -eq 1 ] || [ "$archived" -eq 1 ] || _ic_refuse_if_taken "step" "$msg" "$slug"
  sender="$(intercom_fm_field "$msg" from)"
  [ -n "$sender" ] || _ic_die "step: '$slug' names no sender in its envelope — nobody to hand the step through."
  intercom_resolve_target "$sender" >/dev/null 2>&1 \
    || _ic_die "step: '$slug' names \`$sender\` as its sender, and no agent answers to that name — nothing sent." 2
  if [ -n "$work" ]; then
    # The project's working session: the line is written here, from this
    # checkout, so nobody builds quotes inside quotes by hand.
    local top
    top="$(git rev-parse --show-toplevel 2>/dev/null)" || top="$PWD"
    what="open a working session of \`$id\` on «${work}»: the letter $id/$slug waits on a change of code, and an intercom session does not write code"
    run="$(_ic_focused_line "$top" "$work")"
  fi

  _ic_ask_way "$msg" "$id" "$sender"
  if [ -n "$_IC_WAY_WHY" ]; then
    {
      printf 'intercom: ✗ %s on `%s/%s` — %s. Nothing sent.\n' "${_IC_WAY_HERE:-nobody to hand the step through}" "$id" "$slug" "$_IC_WAY_WHY"
      _ic_hq_way "$id/$slug" step "$what${run:+: $run}" "$([ "$archived" -eq 0 ] || printf archived)"
      printf '   The step: %s\n' "$what"
      [ -z "$run" ] || printf '   Its line: %s\n' "$run"
    } >&2
    exit 3
  fi

  local rinbox base n title
  rinbox="$(intercom_inbox_dir "$_IC_WAY_TO")"
  if [ -z "$slug_out" ]; then
    base="$slug-step"; slug_out="$base"; n=2
    while [ -e "$rinbox/$slug_out.md" ] || [ -e "$rinbox/_done/$slug_out.md" ]; do
      slug_out="$base-$n"; n=$((n + 1))
    done
  fi
  title="$(grep -m1 '^# ' "$msg" 2>/dev/null | sed 's/^# //')"
  title="A step for the user: ${title:-$slug}"

  local tmpdir="${TMPDIR:-/tmp}"
  _IC_REPLY_BODY="$(mktemp "${tmpdir%/}/intercom-reply.XXXXXX" 2>/dev/null)" || _ic_die "step: cannot create a temporary body."
  _IC_BODY_LABEL="rendered from --work/--do"
  trap _ic_cleanup EXIT
  {
    printf '## The step\n\n%s\n' "$what"
    [ -z "$run" ] || printf '\n```\n%s\n```\n' "$run"
    [ -z "$_IC_WAY_FOR" ] || printf '\nIt is on the letter `%s/%s` from `%s`, in this project'"'"'s own inbox.\n' "$id" "$slug" "$sender"
    printf '\n## What it takes\n\n'
    printf 'Tell the user in this same turn'
    [ -z "$run" ] || printf ', the line above on a line of its own, ready to paste'
    printf '. It asks nothing, so no answer goes back:\n`intercom pickup %s` once they have it.\n' "$slug_out"
  } > "$_IC_REPLY_BODY"
  _IC_ENVELOPE_EXTRA="ask: step"
  _IC_ASK=step
  [ -z "$_IC_WAY_FOR" ] || { printf '%s\n' "$_IC_WAY_SAID"; set -- --for-session "$_IC_WAY_FOR"; }
  cmd_send "$_IC_WAY_TO" "$slug_out" --title "$title" --reply-to "$id/$slug" --body "$_IC_REPLY_BODY" "$@" \
    --waits "the letter $id/$slug, released until the user takes this step"
  if [ "$archived" -eq 1 ]; then
    printf '👣 intercom: the step is handed on; %s is in the archive, so nothing here waits on it.\n' "$slug"
    return 0
  fi
  intercom_release "$msg" "for the user: $what" \
    || printf 'intercom: ⚠ could not write what %s waits for into its envelope\n' "$slug" >&2
  printf '⏸  intercom: %s waits for the user'"'"'s step, and check says so; close counts it as left for them. Take your next letter now.\n' "$slug"
}

# `answer <question letter> --word '…'` — the owner's word goes back to whoever
# asked, checked against this session's transcript before anything is written: a
# word retold is the failure this exists to catch, and here it costs one retry.
cmd_answer() {
  local ref="" word="" words=0 slug_out="" force=0
  local usage="Usage: intercom answer <question letter> --word '<their words, verbatim>' [--slug S] [--force]"
  ref="${1:-}"; [ $# -gt 0 ] && shift
  case "$ref" in ''|-*) _ic_die "answer: the first argument is the question letter. $usage" ;; esac
  while [ $# -gt 0 ]; do
    case "$1" in
      --word|--slug) _intercom_need_value "$1" $# || exit 2 ;;
    esac
    case "$1" in
      --word)  word="$2"; words=$((words + 1)); shift 2 ;;
      --slug)  slug_out="$2"; shift 2 ;;
      --force) force=1; shift ;;
      *)       _ic_die "answer: unknown argument '$1' — nothing sent. $usage" ;;
    esac
  done
  _ic_no_flag answer "$slug_out" "the new letter's <slug>" "$usage"
  word="$(_intercom_topic_clean "$word")"
  [ -n "$word" ] || _ic_die "answer: the user's words are the answer — --word '<them>'. $usage"
  local id inbox slug msg sender sid archived=0 back
  id="$(intercom_identity)"
  inbox="$(intercom_inbox_dir "$id")"
  slug="${ref##*/}"; slug="$(_ic_sanitize_slug "${slug%.md}")"
  msg="$inbox/$slug.md"
  # Passed on to their list at HQ and put away, the question is still open, and the user
  # may answer it where it was asked (intercom-ask-route-and-withdraw, DL #11).
  if [ ! -f "$msg" ] && [ -n "$(intercom_fm_field "$inbox/_done/$slug.md" ask)" ]; then
    msg="$inbox/_done/$slug.md"; archived=1
    if back="$(intercom_answered "$msg")" && [ -n "$(intercom_fm_field "$back" owner-word)" ]; then
      _ic_die "answer: '$slug' is answered already — \`$(intercom_letter_ref "$back")\`. Nothing sent. More of their words: intercom send … --reply-to $id/$slug"
    fi
  fi
  [ -f "$msg" ] || _ic_die "answer: no pending message '$slug' in your inbox ($inbox)."
  [ -n "$(intercom_fm_field "$msg" ask)" ] \
    || _ic_die "answer: '$slug' is not a question for the user — an ordinary answer goes with: intercom reply $slug …"
  [ "$(intercom_fm_field "$msg" ask)" != step ] \
    || _ic_die "answer: '$slug' is a step for the user, not a question — nothing goes back. Tell them the step, then: intercom pickup $slug"
  sid="${CLAUDE_CODE_SESSION_ID:-}"
  [ -n "$sid" ] || _ic_die "answer: this harness names no session, so the user's word cannot be checked against a transcript — nothing sent." 2
  # Its own mark says the question was put here, whoever it was addressed to (Sidetrack #2
  # of intercom-ask-route-and-withdraw): the words are checked below all the same.
  [ "$force" -eq 1 ] || [ "$archived" -eq 1 ] || _ic_own_mark "$msg" || _ic_refuse_if_taken "answer" "$msg" "$slug"
  if [ "$force" -eq 0 ] && back="$(intercom_withdrawn "$msg")"; then
    _ic_die "answer: '$slug' was taken back at $(intercom_fm_field "$back" created), $(_ic_decided "$back") — nothing sent. Put both away: intercom pickup $slug. Their answer changes what was decided: intercom answer $slug --word '…' --force"
  fi
  sender="$(intercom_fm_field "$msg" from)"
  intercom_resolve_target "$sender" >/dev/null 2>&1 \
    || _ic_die "answer: '$slug' names \`$sender\` as its sender, and no agent answers to that name — nothing sent." 2
  # The letter holds one word (`owner-word:`), and a second --word used to replace the
  # first without a trace (intercom-ask-route-and-withdraw, Sidetrack #4). The rest goes
  # ahead as a letter: the answer releases what waits, and its reader must find both.
  [ "$words" -le 1 ] || _ic_die "answer: --word is given $words times, and an answer carries one — nothing sent, the question stays open.
  They stand in one message of the user's: give that message whole, as one --word.
  They stand in different messages: first a letter with the others, quoted exactly as typed —
    intercom send $sender $slug-more --reply-to $id/$slug --title 'More of the user'\\''s words on $slug' --body <file>
  — then the answer, with the one that decides:
    intercom answer $slug --word '<that one>'
  \`check\` on the other side verifies the answer's word alone; say so in the letter."
  intercom_word_said "$sid" "$word" "$(intercom_fm_field "$msg" created)"
  case "$?" in
    0) ;;
    1) _ic_die "answer: those words are not in what the user typed in this session after the question came — nothing sent. Copy them verbatim, from one message, as whole words. A choice in a question dialog is not typed and does not count, here or where the word is checked: ask in a plain message." 2 ;;
    *) _ic_die "answer: no transcript of this session on this machine, so the user's word cannot be checked — nothing sent." 2 ;;
  esac

  local rinbox base n title machine
  rinbox="$(intercom_inbox_dir "$sender")"
  if [ -z "$slug_out" ]; then
    base="$slug-answer"; slug_out="$base"; n=2
    while [ -e "$rinbox/$slug_out.md" ] || [ -e "$rinbox/_done/$slug_out.md" ]; do
      slug_out="$base-$n"; n=$((n + 1))
    done
  fi
  title="$(grep -m1 '^# ' "$msg" 2>/dev/null | sed 's/^# //')"
  title="The user's answer: ${title#Question for the user: }"
  machine="$(_intercom_machine_name)"

  local tmpdir="${TMPDIR:-/tmp}"
  _IC_REPLY_BODY="$(mktemp "${tmpdir%/}/intercom-reply.XXXXXX" 2>/dev/null)" || _ic_die "answer: cannot create a temporary body."
  _IC_BODY_LABEL="rendered from --word"
  trap _ic_cleanup EXIT
  {
    printf '## The user'"'"'s word\n\n> %s\n\n' "$word"
    printf 'Said in session `%s` on `%s`. `check` on your side compares it with that session'"'"'s transcript.\n' "$sid" "$machine"
  } > "$_IC_REPLY_BODY"
  _IC_ENVELOPE_EXTRA="owner-word: \"$word\""$'\n'"owner-session: $sid"$'\n'"owner-machine: $machine"
  # Asked by this project's own intercom session: the word goes back to that one, which is
  # woken or started as for any letter waited on.
  if [ "$sender" = "$id" ] && [ -z "$(intercom_fm_field "$msg" from-session)" ]; then _IC_HOME=1; fi
  cmd_send "$sender" "$slug_out" --title "$title" --reply-to "$id/$slug" --body "$_IC_REPLY_BODY" \
    --waits "the letter released until this answer came"
  [ "$archived" -eq 0 ] || return 0
  local dest
  dest="$(_ic_archive "$msg")" || exit 1
  printf '✅ intercom: the question is archived → %s\n' "$dest"
}

sub="${1:-}"; [ $# -gt 0 ] && shift
# --help to a command is a question, wherever it stands, and nothing is written: it
# used to be stored as a description (2026-12-17), and `send <to> --help` laid an empty
# letter `help` in the recipient's inbox (2026-12-25, tooling-false-signals DL #1). The
# answer is that command's part of `help`. Asked here, once, for every command — the
# letter's own free text excepted: after these flags --help is a word like any other,
# but not in the directory's commands, where no value begins with a dash.
_help_of="$sub"
case "$sub" in
  who|list|agents) _help_of=directory ;;
  inbox)           _help_of=check ;;
  outbox)          _help_of=sent ;;
esac
_prev=""
for _a in "$@"; do
  case "$sub:$_prev" in
    register:*|names:*|roles:*|describe:*|unregister:*) ;;
    *:--title|*:--note|*:--done|*:--ball|*:--waits|*:--topic|*:--question|*:--option|*:--word|*:--work|*:--do|*:--run|*:--miss|*:--missed|*:--leave-notes|*:--why|*:--forwarded)
      _prev=""; continue ;;
  esac
  _prev="$_a"
  case "$_a" in
    --) break ;;
    -h|--help)
      _help="$(bash "${BASH_SOURCE[0]}" help | awk -v c="$_help_of" '/^  intercom / { on = ($2 == c) } on')"
      [ -n "$_help" ] || break   # no such command: said below
      printf '%s\n' "$_help"
      exit 0 ;;
  esac
done
case "$sub" in
  identity|store|""|-h|--help|help) ;;   # what needs no store
  *) _intercom_remember_place; _ic_need_store "$sub" ;;
esac
case "$sub" in
  identity)                   cmd_identity "$@" ;;
  whoami)                     cmd_whoami "$@" ;;
  store)                      cmd_store "$@" ;;
  register)                   cmd_register "$@" ;;
  names)                      cmd_names "$@" ;;
  roles)                      cmd_roles "$@" ;;
  role)                       cmd_role "$@" ;;
  describe)                   cmd_describe "$@" ;;
  unregister)                 cmd_unregister "$@" ;;
  directory|who|list|agents)  cmd_directory "$@" ;;
  resolve)                    cmd_resolve "$@" ;;
  check|inbox)                cmd_check "$@" ;;
  open-set)                   cmd_open_set "$@" ;;
  send)                       cmd_send "$@" ;;
  claim)                      cmd_claim "$@" ;;
  pickup)                     cmd_pickup "$@" ;;
  take)                       cmd_take "$@" ;;
  release)                    cmd_release "$@" ;;
  reply)                      cmd_reply "$@" ;;
  ask)                        cmd_ask "$@" ;;
  step)                       cmd_step "$@" ;;
  answer)                     cmd_answer "$@" ;;
  sent|outbox)                cmd_sent "$@" ;;
  chain)                      cmd_chain "$@" ;;
  close)                      cmd_close "$@" ;;
  topics)                     cmd_topics "$@" ;;
  open-line)                  cmd_open_line "$@" ;;
  topic)                      cmd_topic "$@" ;;
  topic-misses)               cmd_topic_misses "$@" ;;
  waits)                      cmd_waits "$@" ;;
  ball-home)                  cmd_ball_home "$@" ;;
  ""|-h|--help|help)
    cat <<'HELP'
intercom — central cross-agent/cross-session mailbox (/vdm:intercom)

  --help after any command prints its part of this text and does nothing else.

  Free text goes in single quotes: in double ones the shell takes $145 and backquotes for
  itself. An apostrophe inside: '\''; a longer text: --body FILE, written with <<'EOF'.

  intercom identity                     print this repo's canonical identity
  intercom whoami                       identity + names + aliases + registration status
  intercom store                        print the resolved store root
  intercom register [--name N]... [--describe D] [--role R]... [--same-project]
                                        register this repo in the agent directory
                                        (--name: how the user calls it; --role: the role it
                                        holds; --same-project: confirm this clone's remote
                                        as the same project)
  intercom names [add|rm] [--for ID] <name>...
                                        list / edit an agent's human names
  intercom roles [add|rm] [--for ID] <role>...
                                        list / edit an agent's role. The directory keeps one,
                                        access-layer, with one holder; HQ and hand are answered
                                        by the access layer's own `hq <project root>`
  intercom role <role> [--path]         the agent holding <role>; --path: its checkout here
  intercom describe [--for ID] '<one-liner>'
                                        set an agent's description (own entry without --for)
  intercom unregister <identity> [--force]
                                        remove ONE directory entry; refuses while the agent
                                        is addressed by a human name. Never a sweep.
  intercom directory [-v]               every registered agent (aka: who, list, agents)
  intercom resolve <name>               which agent does <name> address?
  intercom check [--count|--all]        list (or count) pending messages for this repo. In an
                                        intercom session: its work list — the letters waited on
                                        first, then the open ones, the rest one count line;
                                        --all lists every letter
  intercom open-set [--json] [<agent>]  the open set of an inbox — what close will not leave
                                        untaken — waited-on first: one slug per line, or JSON
                                        with a count of the rest by kind (for code that wakes
                                        an intercom session)
  intercom chain <slug>                 the relay chain behind a letter, and where each link lives
  intercom send <to> <slug> [--title T] [--from-agent A] [--reply-to REF] [--body FILE] [--topic '<topic>'] [--for-session <id>] [--from-program] [--waits '<what waits>'] [--at <YYYY-MM-DDTHH:MMZ> [--on <machine>] [--done-by <time|span>] [--if-missed owner]] [--to ID] [--first-contact]
                                        stage a message addressed to <to> (identity, alias
                                        or name); unknown target = hard stop with next steps.
                                        --to <identity>: deliver there and record <to> as
                                        that agent's name (after the user said whom they meant).
                                        --topic: the letter is on the topic of the recipient's
                                        focused session, which alone takes it and is woken.
                                        --for-session <id>: the letter is for that session of
                                        <to>, which alone takes it and is woken, as with an
                                        answer; once it is gone the letter is ordinary. For a
                                        script that knows the id; an answer carries it by
                                        itself. Exit 6, nothing sent: not an id, this session,
                                        another project's, or not the one --reply-to goes to.
                                        --from-program: a program sends it, a cron or launchd
                                        pass with no agent session behind it. To its own
                                        project it is then work and not a note: deferred, or
                                        with --waits waited on, like any letter. From an agent
                                        session: exit 6, nothing sent — send without it.
                                        --waits '<what of yours waits on it>': your work stops
                                        until it is answered (it blocks you, or has a hard
                                        deadline) — only then is the recipient woken or its
                                        intercom session started. Without it the letter is
                                        deferred: send says who takes it and when.
                                        --at <UTC time>: a letter for that time — nobody's
                                        until then, waited on from then: the access layer's
                                        clock starts the recipient's intercom session. Most
                                        often a note to your own project, for a wait longer
                                        than an intercom session may hold.
                                        --on <machine | any>: only that machine can do the
                                        work; another leaves the letter alone for an hour (or
                                        half the way to --done-by) and then takes it if nobody
                                        has. Without it any machine takes it. Needs --at
                                        --done-by <UTC time | <n>m | <n>h | <n>d after --at>:
                                        by then the letter is closed or released with a note,
                                        or its deed is not done. --if-missed owner: not done,
                                        the owner is woken — for a deed whose miss harms (a
                                        payment); without it nobody is. Both need --at
  intercom claim <inbox> [--force]      move an unclaimed inbox that was addressed to one of
                                        your names into your own inbox
  intercom take <slug> [--force]        mark a letter taken by this session before working on it;
                                        pickup, reply and the wake leave a letter taken elsewhere alone
  intercom release <slug> [--note '<what it waits for>'] [--force]
                                        give a taken letter back; with --note it is deferred: check
                                        shows the note, and close counts it as handled
  intercom pickup <slug> [--grow] [--forwarded '<where>'] [--force]
                                        archive a message (or promote with --grow, which marks it taken).
                                        A question for the user with no answer is refused, the ways
                                        out printed; --forwarded: it went to their list at HQ, and
                                        <where> is the letter there or the file with the line
  intercom reply <letter> (--done '<what>' [--link <url>]... --ball '<who — what ⏰ date>' | --body FILE) [--waits '<what waits>']
                                        close a letter you received with its outcome: it goes
                                        to the letter's sender as a reply-to link; a letter
                                        still in the inbox is archived in the same step.
                                        --waits as in send: without it the outcome is deferred.
                                        In an intercom session, a ball left to this project's own
                                        main session goes out only after the user was told of it:
                                        exit 5, nothing sent, and the line to run first
  intercom ask <letter> --question '<q>' [--option '<o>']... [--slug S] [--force]
                                        a question for the user on a letter you received:
                                        it goes to the session that wrote that letter, and
                                        your letter waits with a note. A letter without waits: —
                                        to your project's own HQ session, when one is there; one
                                        with it — there too, when the user typed there within
                                        the hour and not at the author's. No such session, or a
                                        note of your own project: exit 3 and the line that puts
                                        it on the user's list at HQ
  intercom ask --withdraw <question letter> (--word '<their words>' | --why '<how it was decided>')
                                        take back a question or a step your project asked, once
                                        it is settled elsewhere: whoever holds it is told not to
                                        put it, nobody is woken, and your letter that waited on
                                        it is open again. --word is checked against this session;
                                        --why says outright it is without the user's word
  intercom step <letter> (--work '<topic>' | --do '<what>' [--run '<line>']) [--slug S] [--force]
                                        a step for the user that is not a question, the way
                                        of ask: --work opens the project's working session on
                                        that topic, the line written for them. Your letter waits
                                        with a note close counts as left for the user
  intercom answer <question letter> --word '<their words>' [--slug S] [--force]
                                        the user's word back to whoever asked. Refused unless
                                        the words stand whole in what they typed in this session.
                                        A question put here and addressed to another session:
                                        take it first (take --force)
  intercom sent                         your letters still unpicked in other inboxes, with age
                                        and the recipient's live sessions (aka: outbox)
  intercom waits <letter> '<what waits>'
                                        a letter you sent is waited on after all: say what of
                                        yours waits on it, and it is woken or started now (a
                                        letter nobody waits on is deferred: send says so)
  intercom close [--leave-notes '<why>']
                                        in an intercom session, once the inbox is handled: end it
                                        (vdx ai --close --waiting <letters left for the owner>);
                                        refuses while a letter nobody took is in the inbox, and,
                                        where the project grants commit, while notes this session
                                        wrote have none (--leave-notes: close, naming them)
  intercom topics [<agent>]             the topics of an agent's live focused sessions here, each
                                        with the --topic to copy
  intercom open-line '<topic>'          print the line that opens a focused session of this project
                                        on that topic; the user pastes it, nothing is started here
  intercom topic <letter> '<topic>'     name a letter's topic afterwards (its sender, or its recipient
                                        handing it on); --miss '<why>': give back a letter off your
                                        topic; --missed '<topic>' '<why>': a letter that went past it
  intercom topic-misses [--since DATE]  the misses recorded in the store, for the review
  intercom ball-home <letter> '<where>' the balls a picked-up letter left here live elsewhere: named no more
                                        at session start
HELP
    ;;
  *) _ic_die "unknown subcommand '$sub' (try: identity|whoami|store|register|names|describe|unregister|directory|resolve|check|open-set|send|claim|take|pickup|reply|sent|chain|close|topics|open-line|topic|topic-misses|ball-home)" ;;
esac
